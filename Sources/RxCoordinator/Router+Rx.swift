import Foundation
import RxCocoa
public import RxSwift
public import SwiftCoordinator
#if canImport(AppKit) && !targetEnvironment(macCatalyst)
public import AppKitCoordinator
#elseif canImport(UIKit)
public import UIKitCoordinator
#endif

@MainActor
public struct ReactiveRouter<Route: Routable> {
    // MARK: Stored Properties

    public let base: any Router<Route>

    // MARK: Initialization

    public init(_ base: any Router<Route>) {
        self.base = base
    }
}

extension Router {
    /// Use this to access the reactive extensions of `Router` objects.
    public var rx: ReactiveRouter<Route> {
        // swiftlint:disable:previous identifier_name
        ReactiveRouter(self)
    }
}

extension ReactiveRouter {
    ///
    /// A binder that triggers every route it receives on the router.
    ///
    /// Like RxCocoa's other UI binders, it triggers synchronously when the event
    /// arrives on the main thread, and hops to the main queue otherwise. The router is
    /// held weakly.
    ///
    public func trigger() -> Binder<Route> {
        Self.makeBinder(targeting: base) { targetRouter, route in
            targetRouter.trigger(route)
        }
    }

    ///
    /// A binder that triggers `route` on every event it receives, with the same timing
    /// as `trigger()`.
    ///
    public func trigger(_ route: Route) -> Binder<Void> {
        Self.makeBinder(targeting: base) { (targetRouter, _: Void) in
            targetRouter.trigger(route)
        }
    }

    ///
    /// Builds a binder that holds the router weakly and runs `binding` on the main
    /// thread.
    ///
    /// `Binder` needs its target as a concrete class type, and `any Router<Route>` is
    /// not one. Passing `base` to this generic function opens the existential, so the
    /// binder targets the router's concrete type.
    ///
    private static func makeBinder<ConcreteRouter: Router, Value: Sendable>(
        targeting router: ConcreteRouter,
        binding: @escaping @MainActor (ConcreteRouter, Value) -> Void
    ) -> Binder<Value> where ConcreteRouter.Route == Route {
        Binder(router) { targetRouter, value in
            // Binder's default scheduler delivers on the main thread.
            MainActor.assumeIsolated {
                binding(targetRouter, value)
            }
        }
    }
}

///
/// The reactive extensions of a coordinator, the same on both platforms: the router's
/// `trigger` binders, and the routes the coordinator finishes.
///
@MainActor
public struct ReactiveCoordinator<Route: Routable> {
    // MARK: Stored Properties

    /// The coordinator as a router, which knows its route type.
    private let router: any Router<Route>

    /// The same coordinator as a node of the coordinator tree, which reports its
    /// finished routes.
    private let node: CoordinatorNode

    // MARK: Initialization

    public init<ConcreteCoordinator: CoordinatorNode & Router>(_ base: ConcreteCoordinator) where ConcreteCoordinator.Route == Route {
        self.router = base
        self.node = base
    }
}

// Both entry points are class extensions on purpose. Coordinators are `NSObject`s, which
// RxSwift gives an `rx` of its own through a protocol extension, and `Router` has one above.
// A member of the class itself always takes precedence over both.

#if canImport(AppKit) && !targetEnvironment(macCatalyst)

extension Coordinator {
    /// Use this to access the reactive extensions of coordinators. It also offers the
    /// router's `trigger` binders, which a coordinator's `rx` would otherwise hide.
    public var rx: ReactiveCoordinator<Route> {
        ReactiveCoordinator(self)
    }
}

#elseif canImport(UIKit)

extension ViewCoordinator {
    /// Use this to access the reactive extensions of coordinators. It also offers the
    /// router's `trigger` binders, which a coordinator's `rx` would otherwise hide.
    public var rx: ReactiveCoordinator<Route> {
        ReactiveCoordinator(self)
    }
}

#endif

extension ReactiveCoordinator {
    /// A binder that triggers every route it receives on the coordinator; see
    /// `ReactiveRouter.trigger()`.
    public func trigger() -> Binder<Route> {
        ReactiveRouter(router).trigger()
    }

    /// A binder that triggers `route` on every event it receives; see
    /// `ReactiveRouter.trigger(_:)`.
    public func trigger(_ route: Route) -> Binder<Void> {
        ReactiveRouter(router).trigger(route)
    }

    ///
    /// The routes the coordinator finishes, each emitted after `completeTransition(for:)`
    /// runs, whether or not an override of it calls `super`. Emits on the main thread.
    ///
    public var completedRoutes: Observable<Route> {
        node.completedRouteRelay(of: Route.self).asObservable()
    }
}

// Only its address is used, as the association key; it is never read or written.
nonisolated(unsafe) private var completedRouteRelayAssociationKey: UInt8 = 0

extension CoordinatorNode {
    /// One relay per coordinator, fed by its completed-route observers, which no
    /// override of `completeTransition(for:)` can bypass. `routeType` is the
    /// coordinator's own route type.
    fileprivate func completedRouteRelay<Route: Routable>(of routeType: Route.Type) -> PublishRelay<Route> {
        if let relay = objc_getAssociatedObject(self, &completedRouteRelayAssociationKey) as? PublishRelay<Route> {
            return relay
        }
        let relay = PublishRelay<Route>()
        _ = addTypeErasedCompletedRouteObserver { route in
            // Only this coordinator reports to its own observers, and it only ever
            // reports its own route type.
            guard let typedRoute = route as? Route else {
                assertionFailure("\(String(describing: type(of: route))) reported to an observer of \(String(describing: Route.self)).")
                return
            }
            relay.accept(typedRoute)
        }
        objc_setAssociatedObject(self, &completedRouteRelayAssociationKey, relay, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return relay
    }
}
