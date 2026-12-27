#if canImport(UIKit)

import OSLog
import SwiftCoordinator
import CoordinatorSupport

///
/// The base class of every UIKit coordinator: it turns routes into transitions and performs
/// them.
///
/// Subclass `ViewCoordinator`, one of its subclasses, `SceneCoordinator` or `AppCoordinator`
/// instead of this class. What a coordinator performs its transitions on is up to them, so the
/// initializer here is not public.
///
@MainActor
open class Coordinator<Route: Routable, Transition: TransitionProtocol>: CoordinatorNode, Coordinating, PresentationObserving {
    ///
    /// The object the coordinator performs its transitions on. Every direct subclass overrides
    /// it.
    ///
    /// It is read for each transition, the initial one included, and has to be available as
    /// soon as `init()` has returned. `nil` once it is gone for good, as a scene is after it has
    /// disconnected: transitions then complete without being performed.
    ///
    var transitionTarget: Transition.Target? {
        fatalError("\(type(of: self)) does not say what it performs its transitions on.")
    }

    override init() {
        super.init()
    }

    // MARK: Initial route

    ///
    /// Triggers `initialRoute`, if there is one, without animation.
    ///
    /// For the initializers of the subclasses, once everything the transition needs is in
    /// place. It is not part of `init()`, because that runs before a subclass can set up what
    /// depends on `self`.
    ///
    func performInitialRoute(_ initialRoute: Route?) {
        guard let initialRoute else { return }
        let initialTransition = prepareTransition(for: initialRoute)
        performTransition(initialTransition, with: TransitionOptions(animated: false)) {
            self.finishTransition(for: initialRoute)
        }
    }

    /// Performs `initialTransition`, if there is one, without animation. See
    /// `performInitialRoute(_:)`.
    func performInitialTransition(_ initialTransition: Transition?) {
        guard let initialTransition else { return }
        performTransition(initialTransition, with: TransitionOptions(animated: false))
    }

    // MARK: Routes and transitions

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
    /// Performs `transition` on the object the coordinator works on: for a `ViewCoordinator`,
    /// its root view controller, for a `SceneCoordinator` its window scene, for an `AppCoordinator`
    /// the application. Once it has finished, prunes the children of this coordinator and of every
    /// coordinator above it, then calls `completion`.
    ///
    /// The scene of a `SceneCoordinator` can have disconnected. Then this logs a warning, shows
    /// nothing, adds no children, and ends in the same way, before it returns.
    ///
    open func performTransition(_ transition: Transition, with options: TransitionOptions = .default, completion: PresentationHandler? = nil) {
        guard let target = transitionTarget else {
            logger.warning("Couldn't perform a transition of \(String(describing: self), privacy: .public): its scene has disconnected.")
            removeChildrenIfNeededUpToRoot()
            completion?()
            return
        }
        let childHold = holdChildren(
            of: transition.presentables,
            takingOver: WindowContent.presentables(of: transition, shownOn: target)
        )
        // Strong on purpose: after a coordinator dismisses itself, pruning makes its parent
        // drop it, and the parent is often the only one retaining it. The rest of the
        // completion still has to run.
        transition.perform(on: target, with: options) {
            childHold.end()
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

extension Coordinator {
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
