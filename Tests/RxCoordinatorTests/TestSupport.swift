#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
import AppKitCoordinator
#elseif canImport(UIKit)
import UIKit
import UIKitCoordinator
#endif
import RxCoordinator

// Nothing in this target may create a UIWindow: outside a host application that brings the
// test process down.

enum RxTestRoute: Routable, Equatable {
    case first
    case second
}

/// A router that records the routes it is asked to trigger, and on which thread.
@MainActor
final class RecordingRouter: Router {
    private(set) var triggeredRoutes: [RxTestRoute] = []
    private(set) var triggeredOnMainThread: [Bool] = []
    var onTrigger: () -> Void = {}

    func trigger(_ route: RxTestRoute, with options: TransitionOptions, completion: PresentationHandler?) {
        triggeredRoutes.append(route)
        triggeredOnMainThread.append(Thread.isMainThread)
        onTrigger()
        completion?()
    }
}

#if canImport(AppKit) && !targetEnvironment(macCatalyst)

final class RxTestViewController: NSViewController {
    override func loadView() {
        view = NSView()
    }
}

#elseif canImport(UIKit)

final class RxTestViewController: UIViewController {}

#endif

/// A coordinator whose `completeTransition(for:)` override, like most app overrides,
/// never calls `super`.
@MainActor
final class RxTestCoordinator: ViewCoordinator<RxTestRoute, BasicViewTransition> {
    private(set) var hookRoutes: [RxTestRoute] = []

    init() {
        super.init(rootViewController: RxTestViewController(), initialRoute: nil)
    }

    override func prepareTransition(for route: RxTestRoute) -> BasicViewTransition {
        .none()
    }

    override func completeTransition(for route: RxTestRoute) {
        hookRoutes.append(route)
    }
}

/// A coordinator that is not a `ViewCoordinator`.
///
/// It finishes every transition without performing it: in these tests there is no application,
/// and reading `UIApplication.shared` outside of one is not safe.
@MainActor
final class RxTestAppCoordinator: AppCoordinator<RxTestRoute> {
    private(set) var hookRoutes: [RxTestRoute] = []

    init() {
        super.init(initialRoute: nil)
    }

    override func prepareTransition(for route: RxTestRoute) -> AppTransition {
        .none()
    }

    override func performTransition(_ transition: AppTransition, with options: TransitionOptions = .default, completion: PresentationHandler? = nil) {
        completion?()
    }

    override func completeTransition(for route: RxTestRoute) {
        hookRoutes.append(route)
    }
}

/// Never called, only compiled: a scene coordinator has the same `rx`. On UIKit none can be
/// created here, because only the system creates scenes.
@MainActor
func reactiveExtensions<SceneTransitionType>(
    of sceneCoordinator: SceneCoordinator<RxTestRoute, SceneTransitionType>
) -> ReactiveCoordinator<RxTestRoute> {
    sceneCoordinator.rx
}
