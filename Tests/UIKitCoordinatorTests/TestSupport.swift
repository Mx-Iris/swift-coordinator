#if canImport(UIKit)

import UIKit
import UIKitCoordinator

// Nothing in this target may create a UIWindow: outside a host application that brings the
// test process down. Behavior that needs a window is tested in TestHost.

enum TestRoute: Routable, Equatable {
    case initial
    case next
}

/// Routes of a child module, mapped onto `TestRoute` by a redirection router.
enum ChildTestRoute: Routable, Equatable {
    case detail
}

@MainActor
final class TestViewCoordinator: ViewCoordinator<TestRoute, BasicViewTransition> {
    private let transitionProvider: @MainActor (TestRoute) -> BasicViewTransition

    init(
        rootViewController: UIViewController? = nil,
        initialRoute: TestRoute? = nil,
        transitionProvider: @escaping @MainActor (TestRoute) -> BasicViewTransition = { _ in .none() }
    ) {
        self.transitionProvider = transitionProvider
        super.init(rootViewController: rootViewController ?? UIViewController(), initialRoute: initialRoute)
    }

    override func prepareTransition(for route: TestRoute) -> BasicViewTransition {
        transitionProvider(route)
    }
}

/// Produces a transition whose completion is captured and fired manually,
/// for asserting on completion ordering.
@MainActor
final class ManualTransitionDriver {
    private(set) var pendingCompletion: PresentationHandler?

    func makeTransition<ViewController>(
        presenting presentables: [any Presentable] = []
    ) -> Transition<ViewController> {
        Transition(presentables: presentables) { _, completion in
            self.pendingCompletion = completion
        }
    }

    func finish() {
        let completion = pendingCompletion
        pendingCompletion = nil
        completion?()
    }
}

/// A router that implements only the protocol's one requirement.
@MainActor
final class TriggerOnlyRouter: Router {
    private(set) var triggeredRoutes: [TestRoute] = []

    func trigger(_ route: TestRoute, with options: TransitionOptions, completion: PresentationHandler?) {
        triggeredRoutes.append(route)
        completion?()
    }
}

/// A view coordinator whose `completeTransition(for:)` override records the route
/// and, like most app overrides, never calls `super`.
@MainActor
final class HookRecordingViewCoordinator: ViewCoordinator<TestRoute, BasicViewTransition> {
    private(set) var hookRoutes: [TestRoute] = []

    /// Called from the hook, so a test can record when the hook ran relative to
    /// other observers.
    var onHook: (TestRoute) -> Void = { _ in }

    init(initialRoute: TestRoute? = nil) {
        super.init(rootViewController: UIViewController(), initialRoute: initialRoute)
    }

    override func prepareTransition(for route: TestRoute) -> BasicViewTransition {
        .none()
    }

    override func completeTransition(for route: TestRoute) {
        hookRoutes.append(route)
        onHook(route)
    }
}

/// A view coordinator that asks to stay in the tree even when its content is off
/// screen — the shape of a coordinator whose view is hidden for reuse.
@MainActor
final class KeptViewCoordinator: ViewCoordinator<TestRoute, BasicViewTransition> {
    init() {
        super.init(rootViewController: UIViewController(), initialRoute: nil)
    }

    override var isRemovableFromParent: Bool {
        false
    }

    override func prepareTransition(for route: TestRoute) -> BasicViewTransition {
        .none()
    }
}

// MARK: - Presentation callback recorders

/// Types that record the presentation callback, so that delivery to a subclass
/// implementation can be asserted rather than assumed.

final class PresentationRecordingViewController: UIViewController, PresentationObserving {
    private(set) var presentationCallbackCount = 0
    private(set) var lastPresentationContext: (any Presentable)?

    func presented(from presentable: (any Presentable)?) {
        presentationCallbackCount += 1
        lastPresentationContext = presentable
    }
}

@MainActor
final class PresentationRecordingViewCoordinator: ViewCoordinator<TestRoute, BasicViewTransition> {
    private(set) var presentationCallbackCount = 0
    private(set) var lastPresentationContext: (any Presentable)?

    /// Called from the callback, so a test can record when it was delivered.
    var onPresented: () -> Void = {}

    init(rootViewController: UIViewController? = nil) {
        super.init(rootViewController: rootViewController ?? UIViewController(), initialRoute: nil)
    }

    override func prepareTransition(for route: TestRoute) -> BasicViewTransition {
        .none()
    }

    override func presented(from presentable: (any Presentable)?) {
        presentationCallbackCount += 1
        lastPresentationContext = presentable
        onPresented()
    }
}

// MARK: - Completion violations

/// Runs `body` with completion violations recorded instead of asserting. `body` is
/// synchronous, so no other test can run on the main actor in the meantime.
@MainActor
func recordingViolations(_ body: () -> Void) -> [CompletionGuard.Violation] {
    var recordedViolations: [CompletionGuard.Violation] = []
    let originalHandler = CompletionGuard.violationHandler
    defer { CompletionGuard.violationHandler = originalHandler }
    CompletionGuard.violationHandler = { violation, _ in recordedViolations.append(violation) }
    body()
    return recordedViolations
}

// MARK: - Waiting

/// Gives work queued on the main actor the chance to run, until `condition` holds. For
/// completions that follow on a later turn of the main actor.
@MainActor
func yieldToMainActor(until condition: () -> Bool) async {
    for _ in 0 ..< 1000 where !condition() {
        await Task.yield()
    }
}

/// Like `yieldToMainActor(until:)`, for completions that follow only after a few turns of the run
/// loop.
@MainActor
func waitOnMainActor(until condition: () -> Bool) async {
    for _ in 0 ..< 500 where !condition() {
        try? await Task.sleep(nanoseconds: 10_000_000)
    }
}

// MARK: - UIKit stand-ins

///
/// A view controller whose presentations are kept by the test instead of UIKit, which
/// refuses every presentation outside a window.
///
/// `present` and `dismiss` take effect at once, as in UIKit, and keep the completion
/// handler until `finishTransition()` is called. TestHost covers the same transitions with
/// UIKit's own presentations.
///
final class SimulatedPresentationViewController: UIViewController {
    /// What a call to `present` leads to.
    enum PresentationOutcome {
        case accepted
        /// Nothing is presented, and the completion handler is released without being called.
        case refused
        /// The presentation is accepted once the transition in progress has ended.
        case postponed
        /// The completion handler is kept until the transition in progress has ended, and the
        /// presentation refused then.
        case refusedAfterPostponing
    }

    var presentationOutcome = PresentationOutcome.accepted

    /// The transition this view controller reports to be in progress.
    var simulatedTransitionCoordinator: SimulatedTransitionCoordinator?

    private(set) var requestedAnimations: [Bool] = []
    private weak var simulatedPresentingViewController: SimulatedPresentationViewController?
    private var simulatedPresentedViewController: UIViewController?
    private var isSimulatingDismissal = false
    private var pendingCompletion: (() -> Void)?

    override var presentingViewController: UIViewController? { simulatedPresentingViewController }
    override var presentedViewController: UIViewController? { simulatedPresentedViewController }
    override var isBeingDismissed: Bool { isSimulatingDismissal }
    override var transitionCoordinator: (any UIViewControllerTransitionCoordinator)? { simulatedTransitionCoordinator }

    override func present(_ viewControllerToPresent: UIViewController, animated flag: Bool, completion: (() -> Void)? = nil) {
        requestedAnimations.append(flag)
        switch presentationOutcome {
        case .accepted:
            beginPresentation(of: viewControllerToPresent, completion: completion)
        case .refused:
            break
        case .postponed:
            simulatedTransitionCoordinator?.animate(alongsideTransition: nil) { _ in
                self.beginPresentation(of: viewControllerToPresent, completion: completion)
            }
        case .refusedAfterPostponing:
            simulatedTransitionCoordinator?.animate(alongsideTransition: nil) { _ in
                withExtendedLifetime(completion) {}
            }
        }
    }

    /// Like UIKit, dismisses what this view controller presented, or else itself.
    override func dismiss(animated flag: Bool, completion: (() -> Void)? = nil) {
        if let dismissedViewController = simulatedPresentedViewController as? SimulatedPresentationViewController {
            requestedAnimations.append(flag)
            dismissedViewController.isSimulatingDismissal = true
            pendingCompletion = {
                dismissedViewController.isSimulatingDismissal = false
                dismissedViewController.simulatedPresentingViewController = nil
                self.simulatedPresentedViewController = nil
                completion?()
            }
        } else {
            simulatedPresentingViewController?.dismiss(animated: flag, completion: completion)
        }
    }

    /// Ends the presentation or dismissal that this view controller is the presenting side of.
    func finishTransition() {
        let completion = pendingCompletion
        pendingCompletion = nil
        completion?()
    }

    private func beginPresentation(of viewController: UIViewController, completion: (() -> Void)?) {
        simulatedPresentedViewController = viewController
        (viewController as? SimulatedPresentationViewController)?.simulatedPresentingViewController = self
        pendingCompletion = completion
    }
}

/// A transition in progress that ends when the test says so.
final class SimulatedTransitionCoordinator: NSObject, UIViewControllerTransitionCoordinator {
    private var completions: [(any UIViewControllerTransitionCoordinatorContext) -> Void] = []

    let initiallyInteractive: Bool
    let isInteractive: Bool

    init(isInteractive: Bool = false) {
        self.initiallyInteractive = isInteractive
        self.isInteractive = isInteractive
        super.init()
    }

    func finish() {
        let pendingCompletions = completions
        completions = []
        pendingCompletions.forEach { $0(self) }
    }

    @discardableResult
    func animate(
        alongsideTransition animation: ((any UIViewControllerTransitionCoordinatorContext) -> Void)?,
        completion: ((any UIViewControllerTransitionCoordinatorContext) -> Void)? = nil
    ) -> Bool {
        if let completion {
            completions.append(completion)
        }
        return true
    }

    func animateAlongsideTransition(
        in view: UIView?,
        animation: ((any UIViewControllerTransitionCoordinatorContext) -> Void)?,
        completion: ((any UIViewControllerTransitionCoordinatorContext) -> Void)? = nil
    ) -> Bool {
        animate(alongsideTransition: animation, completion: completion)
    }

    #if !os(visionOS)
    func notifyWhenInteractionEnds(_ handler: @escaping (any UIViewControllerTransitionCoordinatorContext) -> Void) {}
    #endif

    func notifyWhenInteractionChanges(_ handler: @escaping (any UIViewControllerTransitionCoordinatorContext) -> Void) {}

    let isAnimated = true
    let presentationStyle = UIModalPresentationStyle.none
    let isInterruptible = false
    let isCancelled = false
    let transitionDuration: TimeInterval = 0
    let percentComplete: CGFloat = 0
    let completionVelocity: CGFloat = 1
    let completionCurve = UIView.AnimationCurve.linear
    let containerView = UIView()
    let targetTransform = CGAffineTransform.identity

    func viewController(forKey key: UITransitionContextViewControllerKey) -> UIViewController? { nil }
    func view(forKey key: UITransitionContextViewKey) -> UIView? { nil }
}

/// An animation that only has an identity.
final class TestTransitionAnimation: NSObject, TransitionAnimation {
    let interactionController: (any PercentDrivenInteractionController)? = nil

    func start() {}
    func cleanup() {}
    func transitionDuration(using transitionContext: (any UIViewControllerContextTransitioning)?) -> TimeInterval { 0 }
    func animateTransition(using transitionContext: any UIViewControllerContextTransitioning) {}
}

#endif
