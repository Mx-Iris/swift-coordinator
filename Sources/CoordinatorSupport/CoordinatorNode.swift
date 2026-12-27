#if canImport(AppKit) && !targetEnvironment(macCatalyst)
public import AppKit

/// What a coordinator inherits from. On macOS a coordinator is a responder, so it can take
/// part in the responder chain.
public typealias CoordinatorSuperclass = NSResponder
#else
public import Foundation

/// What a coordinator inherits from.
public typealias CoordinatorSuperclass = NSObject
#endif

import OSLog
package import SwiftCoordinator

///
/// The non-generic base class of every coordinator.
///
/// It owns the coordinator tree, so the tree's rules hold for every coordinator
/// whatever its route and transition types: a coordinator has one parent at a time and
/// gets it the moment it is added, and every removal path clears the removed
/// coordinator's own subtree and then its parent.
///
/// Subclass one of the platform module's coordinators, such as `ViewCoordinator`,
/// instead of this class. Its initializer is not public on purpose, so the tree only
/// ever holds coordinators, and `Coordinating` can only be adopted by them.
///
/// `Sendable` is spelled out although main-actor isolation implies it: other modules do
/// not see the implied conformance, and `Router` requires it of the coordinators there.
///
@MainActor
open class CoordinatorNode: CoordinatorSuperclass, Sendable {
    /// The coordinator this one is a child of, if any.
    public private(set) weak var parent: CoordinatorNode?

    /// The coordinators this one manages, in the order they were added.
    public private(set) var children: [CoordinatorNode] = []

    private struct HoldReference {
        weak var hold: ChildHold?
    }

    /// The holds on this coordinator. Kept here rather than in the parent, because every
    /// parent has to respect them, whichever coordinator's transition they belong to.
    private var holdReferences: [HoldReference] = []

    /// Observers told about every route this coordinator finishes, in registration
    /// order. Kept here rather than on `Coordinator`, so that reporting does not depend
    /// on anything a subclass overrides.
    private var completedRouteObservers: [(identifier: Int, observer: @MainActor (any Routable) -> Void)] = []

    private var nextCompletedRouteObserverIdentifier = 0

    /// A debugging label. Children are compared by identity, never by this label.
    public var identifier: String {
        String(describing: type(of: self))
    }

    ///
    /// Whether the parent may drop this coordinator when it prunes its children.
    ///
    /// The parent prunes after each of its transitions, and a scene coordinator also
    /// detaches itself when its root window closes, or on UIKit when its scene disconnects.
    /// Pruning releases the coordinator unless something else retains it.
    ///
    /// The default is `false`: a coordinator that shows nothing stays until it is
    /// removed explicitly. `ViewCoordinator` returns `true` once its root view
    /// controller is neither presented, presenting, a child, nor in a window.
    /// `SceneCoordinator` returns `true` once its root window is neither visible,
    /// miniaturized, nor attached as a sheet, or on UIKit once its scene has disconnected.
    ///
    /// A coordinator that a transition in progress is about to show is kept whatever
    /// this returns, until that transition completes.
    ///
    /// Override to keep a coordinator whose content is off screen on purpose — a
    /// window hidden for reuse, a document window waiting for its document to approve
    /// closing — and return `super.isRemovableFromParent` otherwise. The override must
    /// have no side effects: never load a view or a window to answer.
    ///
    open var isRemovableFromParent: Bool {
        false
    }

    package override init() {
        super.init()
    }

    #if canImport(AppKit) && !targetEnvironment(macCatalyst)
    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    #endif

    // MARK: Adding children

    ///
    /// Adds `coordinator` as a child and makes this coordinator its parent.
    ///
    /// A coordinator has one parent. One that is the child of another coordinator moves
    /// here, together with its own children.
    ///
    /// Adding a coordinator that is already a child does nothing; children are
    /// compared by identity. Neither this coordinator nor one above it can become a
    /// child: that logs a warning and changes nothing.
    ///
    public func addChild(_ coordinator: CoordinatorNode) {
        guard coordinator.parent !== self else { return }
        guard !isSelfOrAncestor(coordinator) else {
            logger.warning("Couldn't add coordinator: \(String(describing: coordinator)). It is this coordinator or one above it.")
            return
        }
        // Not a removal: the coordinator keeps its subtree and its holds.
        coordinator.parent?.children.removeAll { $0 === coordinator }
        children.append(coordinator)
        coordinator.parent = self
    }

    private func isSelfOrAncestor(_ coordinator: CoordinatorNode) -> Bool {
        var currentCoordinator: CoordinatorNode? = self
        while let candidate = currentCoordinator {
            if candidate === coordinator { return true }
            currentCoordinator = candidate.parent
        }
        return false
    }

    // MARK: Holding children during a transition

    ///
    /// Holds the coordinators among `presentables`, and adds those without a parent as
    /// children: `removeChildrenIfNeeded()` keeps a held coordinator whatever its
    /// `isRemovableFromParent` says.
    ///
    /// Call it before a transition starts, keep the result, and end it when that
    /// transition completes. Until then the coordinators the transition has yet to show
    /// are not on screen, so another route finishing in the meantime would otherwise
    /// prune them.
    ///
    /// A coordinator that has a parent stays with it: a transition does not take
    /// coordinators away from others. The exception is `windowContents`, what the transition
    /// makes the content of this coordinator's own window. Those move here as with
    /// `addChild(_:)`, also from a parent. That can be the coordinator of the previous content,
    /// which presented the new one. It leaves the screen now and is pruned, and its subtree
    /// goes with it.
    ///
    /// Skips this coordinator and those above it. A transition can hand over to one of
    /// them with `.route(_:on:)`, and it must not become a child of its own descendant.
    ///
    package func holdChildren(of presentables: [any Presentable], takingOver windowContents: [any Presentable] = []) -> ChildHold {
        let coordinators = presentables.compactMap { $0 as? CoordinatorNode }.filter { !isSelfOrAncestor($0) }
        let windowContentCoordinators = windowContents.compactMap { $0 as? CoordinatorNode }
        for coordinator in coordinators where coordinator.parent == nil || windowContentCoordinators.contains(where: { $0 === coordinator }) {
            addChild(coordinator)
        }
        return ChildHold(on: coordinators)
    }

    /// Whether anything holds this coordinator, for example a transition in progress that
    /// is about to show it.
    package var isHeld: Bool {
        holdReferences.contains { $0.hold != nil }
    }

    fileprivate func addHold(_ hold: ChildHold) {
        holdReferences.removeAll { $0.hold == nil }
        holdReferences.append(HoldReference(hold: hold))
    }

    fileprivate func removeHold(_ hold: ChildHold) {
        holdReferences.removeAll { $0.hold == nil || $0.hold === hold }
    }

    // MARK: Removing children

    /// Removes `coordinator` from the children, together with its own subtree.
    public func removeChild(_ coordinator: CoordinatorNode) {
        guard let childIndex = children.firstIndex(where: { $0 === coordinator }) else {
            logger.warning("Couldn't remove coordinator: \(String(describing: coordinator)). It's not a child coordinator.")
            return
        }
        let removedChild = children.remove(at: childIndex)
        detach(removedChild)
    }

    /// Removes every child that is an instance of `type`, together with its subtree.
    public func removeAllChildren<CoordinatorType>(of type: CoordinatorType.Type) {
        let removedChildren = children.filter { $0 is CoordinatorType }
        children.removeAll { $0 is CoordinatorType }
        removedChildren.forEach(detach)
    }

    /// Removes every child, together with its subtree.
    public func removeAllChildren() {
        let removedChildren = children
        children.removeAll()
        removedChildren.forEach(detach)
    }

    /// Removes this coordinator from its parent's children.
    public func removeFromParent() {
        parent?.removeChild(self)
    }

    ///
    /// Removes every child whose `isRemovableFromParent` is `true`, except those that are
    /// held, for example because a transition in progress is about to show them.
    ///
    /// Coordinators call this when each of their transitions completes, and on AppKit a
    /// scene coordinator also calls it when its root window closes.
    ///
    public func removeChildrenIfNeeded() {
        var retainedChildren: [CoordinatorNode] = []
        var removedChildren: [CoordinatorNode] = []
        for child in children {
            if !child.isHeld, child.isRemovableFromParent {
                removedChildren.append(child)
            } else {
                retainedChildren.append(child)
            }
        }
        children = retainedChildren
        removedChildren.forEach(detach)
    }

    /// Tears down a coordinator that has just been taken out of `children`: its holds
    /// end, its own subtree goes, then its parent reference is cleared. Every removal
    /// path funnels through here so the tree cannot be left holding a stale parent.
    private func detach(_ coordinator: CoordinatorNode) {
        guard coordinator.parent === self else { return }
        coordinator.holdReferences.removeAll()
        coordinator.removeAllChildren()
        coordinator.parent = nil
    }

    // MARK: Completed routes

    /// Registers `observer` to be called with every route this coordinator finishes.
    /// Returns the identifier that removes it again.
    package func addTypeErasedCompletedRouteObserver(_ observer: @escaping @MainActor (any Routable) -> Void) -> Int {
        let identifier = nextCompletedRouteObserverIdentifier
        nextCompletedRouteObserverIdentifier += 1
        completedRouteObservers.append((identifier: identifier, observer: observer))
        return identifier
    }

    /// Stops calling the observer registered under `identifier`.
    package func removeCompletedRouteObserver(withIdentifier identifier: Int) {
        completedRouteObservers.removeAll { $0.identifier == identifier }
    }

    /// Tells every completed-route observer about `route`. Not overridable, so no
    /// subclass can cut the observers off.
    package func reportCompletedRoute(_ route: any Routable) {
        for (_, observer) in completedRouteObservers {
            observer(route)
        }
    }
}

///
/// Keeps coordinators from being pruned while something still needs them, such as a
/// transition that is about to show them.
///
/// Each hold is on its own: ending one says nothing about the others on the same
/// coordinator. It lasts until `end()`, until the hold object is released, so that a
/// transition that is dropped cannot hold a coordinator forever, or until the coordinator
/// is removed from its parent explicitly. It does not keep the coordinators alive.
///
@MainActor
package final class ChildHold {
    private struct CoordinatorReference {
        weak var coordinator: CoordinatorNode?
    }

    private var coordinatorReferences: [CoordinatorReference]

    package init(on coordinators: [CoordinatorNode]) {
        coordinatorReferences = coordinators.map { CoordinatorReference(coordinator: $0) }
        for coordinator in coordinators {
            coordinator.addHold(self)
        }
    }

    ///
    /// Ends the hold, and lets the parents of the coordinators prune.
    ///
    /// Those need not include the coordinator that has just finished a transition, and may
    /// never finish one of their own again.
    ///
    package func end() {
        let coordinators = coordinatorReferences.compactMap { $0.coordinator }
        coordinatorReferences.removeAll()
        for coordinator in coordinators {
            coordinator.removeHold(self)
        }
        for coordinator in coordinators {
            coordinator.parent?.removeChildrenIfNeeded()
        }
    }
}
