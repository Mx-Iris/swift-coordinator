//
//  BaseCoordinator.swift
//  XCoordinator
//
//  Created by Paul Kraft on 27.07.18.
//  Copyright © 2018 QuickBird Studios. All rights reserved.
//

#if canImport(UIKit)

public import UIKit
import SwiftCoordinator
import CoordinatorSupport

///
/// The base class of every UIKit coordinator: it turns routes into transitions and
/// performs them on its root view controller.
///
/// Subclass it and override `prepareTransition(for:)`.
///
@MainActor
open class ViewCoordinator<Route: Routable, Transition: TransitionProtocol>: CoordinatorNode, Coordinating, ViewPresentable, PresentationObserving {
    /// The view controller the coordinator performs its transitions on.
    public let rootViewController: Transition.ViewController

    /// See `registerInteractiveTransition(for:triggeredBy:handler:completion:)`.
    var interactiveTransitionTargets: [InteractiveTransitionTarget] = []

    ///
    /// Creates a coordinator and triggers `initialRoute`, without animation, before the
    /// initializer returns.
    ///
    /// The root view controller is not in a window yet, so an initial route cannot present:
    /// UIKit refuses. Trigger such a route once the window is visible.
    ///
    public init(rootViewController: Transition.ViewController, initialRoute: Route?) {
        self.rootViewController = rootViewController
        super.init()
        if let initialRoute {
            let initialTransition = prepareTransition(for: initialRoute)
            performTransition(initialTransition, with: TransitionOptions(animated: false)) {
                self.finishTransition(for: initialRoute)
            }
        }
    }

    ///
    /// Creates a coordinator and performs `initialTransition`, without animation, before the
    /// initializer returns. See `init(rootViewController:initialRoute:)` for what it cannot do.
    ///
    public init(rootViewController: Transition.ViewController, initialTransition: Transition?) {
        self.rootViewController = rootViewController
        super.init()
        if let initialTransition {
            performTransition(initialTransition, with: TransitionOptions(animated: false))
        }
    }

    /// ViewPresentable conformance. Returns the type-erased rootViewController.
    public var viewController: UIViewController {
        return rootViewController
    }

    /// `true` once the root view controller is neither presented, presenting, a
    /// child, nor in a window. Never loads its view.
    open override var isRemovableFromParent: Bool {
        !rootViewController.isInViewHierarchy
    }

    ///
    /// Triggers `route`: prepares its transition, performs it, and once it has
    /// finished calls `completion`, then reports the route to `completeTransition(for:)`
    /// and to the observers of `completedRoutes()`.
    ///
    open func trigger(_ route: Route, with options: TransitionOptions, completion: PresentationHandler?) {
        let transition = prepareTransition(for: route)
        // Strong on purpose, see `performTransition(_:with:completion:)`.
        performTransition(transition, with: options) {
            completion?()
            self.finishTransition(for: route)
        }
    }

    open func prepareTransition(for route: Route) -> Transition {
        fatalError("Please override the \(#function) method.")
    }

    ///
    /// Performs `transition` on the root view controller. Once it has finished, prunes the
    /// children of this coordinator and of every coordinator above it, then calls
    /// `completion`.
    ///
    open func performTransition(_ transition: Transition, with options: TransitionOptions = .default, completion: PresentationHandler? = nil) {
        // A transition can hand over to a coordinator above this one, with
        // `.route(_:on:)`. That one must not become a child of its own descendant.
        let shownPresentables = transition.presentables.filter { !isSelfOrAncestor($0) }
        let heldChildren = holdChildren(of: shownPresentables)
        // Strong on purpose: after a coordinator dismisses itself, pruning makes its parent
        // drop it, and the parent is often the only one retaining it. The rest of the
        // completion still has to run.
        transition.perform(on: rootViewController, with: options) {
            self.releaseChildren(heldChildren)
            self.removeChildrenIfNeededUpToRoot()
            completion?()
        }
    }

    ///
    /// Called after a route's transition has finished. Does nothing by default;
    /// override to react to it. Calling `super` is not required: observers of
    /// `completedRoutes()` are told either way.
    ///
    open func completeTransition(for route: Route) {}

    ///
    /// Called whenever the coordinator is shown to the user by a transition, with the
    /// context it is shown in — another view controller, a window, a coordinator — or
    /// `nil` when the context cannot be determined. Override to react to it.
    ///
    /// - Note:
    ///     This member must stay in the class body, and the `PresentationObserving`
    ///     conformance on the class declaration. The conformance's witness is this
    ///     method, and a class-body method dispatches through the vtable, so a
    ///     subclass `override` is what runs. Moved into an extension, the method could
    ///     no longer be overridden; without the conformance, transitions would never
    ///     find it.
    ///
    open func presented(from presentable: (any Presentable)?) {}

    private func isSelfOrAncestor(_ presentable: any Presentable) -> Bool {
        guard let coordinator = presentable as? CoordinatorNode else { return false }
        var currentCoordinator: CoordinatorNode? = self
        while let candidate = currentCoordinator {
            if candidate === coordinator { return true }
            currentCoordinator = candidate.parent
        }
        return false
    }
}

extension CoordinatorNode {
    ///
    /// Prunes the children of this coordinator, then those of its parent, and so on up to
    /// the root.
    ///
    /// A coordinator that dismisses itself, or that the user pops with a swipe, leaves the
    /// screen without its parent performing a transition, so the parent has to be asked to
    /// prune. Call it whenever content may have left the screen: after each transition, and
    /// after a navigation controller has shown another view controller.
    ///
    func removeChildrenIfNeededUpToRoot() {
        var currentCoordinator: CoordinatorNode? = self
        while let coordinator = currentCoordinator {
            coordinator.removeChildrenIfNeeded()
            currentCoordinator = coordinator.parent
        }
    }
}

extension ViewCoordinator {
    ///
    /// Returns an asynchronous sequence of the routes this coordinator finishes from
    /// now on, in the order their transitions complete.
    ///
    /// A route is reported after `completeTransition(for:)` runs, whether or not an
    /// override of it calls `super`. Each call returns an independent sequence; the
    /// coordinator stops feeding it once the consuming task ends or is cancelled.
    /// The initial route usually finishes before any caller can subscribe, so it does not
    /// appear here.
    ///
    public func completedRoutes() -> AsyncStream<Route> {
        let (routeStream, routeContinuation) = AsyncStream.makeStream(of: Route.self)
        let observerIdentifier = addCompletedRouteObserver { route in
            routeContinuation.yield(route)
        }
        routeContinuation.onTermination = { [weak self] _ in
            Task { @MainActor in
                self?.removeCompletedRouteObserver(withIdentifier: observerIdentifier)
            }
        }
        return routeStream
    }

    ///
    /// Registers `observer` to be called with every route this coordinator finishes,
    /// after `completeTransition(for:)` runs. Returns the identifier that
    /// `removeCompletedRouteObserver(withIdentifier:)` takes.
    ///
    package func addCompletedRouteObserver(_ observer: @escaping @MainActor (Route) -> Void) -> Int {
        addTypeErasedCompletedRouteObserver { route in
            // Only this coordinator reports to its own observers, and it only ever
            // reports its own route type.
            guard let typedRoute = route as? Route else {
                assertionFailure("\(String(describing: type(of: route))) reported to an observer of \(String(describing: Route.self)).")
                return
            }
            observer(typedRoute)
        }
    }
}

#endif
