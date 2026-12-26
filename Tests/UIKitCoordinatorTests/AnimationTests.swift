#if canImport(UIKit)

import Testing
import UIKit
import UIKitCoordinator

// MARK: - Animations

@MainActor
@Suite("Transition animations")
struct TransitionAnimationTests {
    @Test("a static animation performs its closure and is never interactive")
    func staticAnimation() {
        let transitionContext = SimulatedTransitionContext()
        var animatedContexts: [ObjectIdentifier] = []
        let animation = StaticTransitionAnimation(duration: 0.4) { animatedContexts.append(ObjectIdentifier($0)) }

        animation.start()
        animation.animateTransition(using: transitionContext)

        #expect(animation.transitionDuration(using: transitionContext) == 0.4)
        #expect(animatedContexts == [ObjectIdentifier(transitionContext)])
        #expect(animation.interactionController == nil)
    }

    @Test("an interactive animation has an interaction controller from start to cleanup, a new one each time")
    func interactionControllerLifetime() {
        let animation = InteractiveTransitionAnimation(duration: 0.4) { _ in }
        #expect(animation.interactionController == nil)

        animation.start()
        let firstInteractionController = animation.interactionController
        #expect(firstInteractionController is UIPercentDrivenInteractiveTransition)
        #expect(animation.interactionController === firstInteractionController)

        animation.cleanup()
        #expect(animation.interactionController == nil)

        animation.start()
        #expect(animation.interactionController != nil)
        #expect(animation.interactionController !== firstInteractionController)
    }

    @Test("a static animation can be made interactive")
    func interactiveAnimationFromAStaticOne() {
        let interactionController = UIPercentDrivenInteractiveTransition()
        var animationCount = 0
        let staticAnimation = StaticTransitionAnimation(duration: 0.4) { _ in animationCount += 1 }
        let animation = InteractiveTransitionAnimation(staticAnimation) { interactionController }

        animation.start()
        animation.animateTransition(using: SimulatedTransitionContext())

        #expect(animation.transitionDuration(using: nil) == 0.4)
        #expect(animationCount == 1)
        #expect(animation.interactionController === interactionController)
    }

    @Test("an interruptible animation gives UIKit one animator for the whole transition")
    func interruptibleAnimatorIsKept() {
        let animator = RecordingAnimator()
        var creationCount = 0
        let animation = InterruptibleTransitionAnimation(duration: 0.4, makeInterruptibleAnimator: { _ in
            creationCount += 1
            return animator
        })
        let transitionContext = SimulatedTransitionContext()

        // Through the protocol, the way UIKit finds the method.
        let animatedTransitioning: any UIViewControllerAnimatedTransitioning = animation
        let interruptibleAnimator = animatedTransitioning.interruptibleAnimator?(using: transitionContext)
        animatedTransitioning.animateTransition(using: transitionContext)

        #expect(interruptibleAnimator === animator)
        #expect(creationCount == 1)
        #expect(animator.startCount == 1)
    }

    @Test("every transition gets an animator of its own, even when the previous one never finished", arguments: [true, false])
    func nextTransitionGetsANewAnimator(finishesFirstAnimator: Bool) {
        let animation = InterruptibleTransitionAnimation(duration: 0.4, makeInterruptibleAnimator: { _ in RecordingAnimator() })
        let firstTransitionContext = SimulatedTransitionContext()
        let secondTransitionContext = SimulatedTransitionContext()

        let firstAnimator = animation.interruptibleAnimator(using: firstTransitionContext)
        if finishesFirstAnimator {
            firstAnimator.finishAnimation(at: .current)
        }
        let secondAnimator = animation.interruptibleAnimator(using: secondTransitionContext)

        #expect(secondAnimator !== firstAnimator)
        #expect(animation.interruptibleAnimator(using: secondTransitionContext) === secondAnimator)
    }

    @Test("an animator that has finished is released")
    func finishedAnimatorIsReleased() {
        let animation = InterruptibleTransitionAnimation(duration: 0.4, makeInterruptibleAnimator: { _ in RecordingAnimator() })
        let transitionContext = SimulatedTransitionContext()
        weak var releasedAnimator: RecordingAnimator?
        func animateAndFinish() {
            let animator = animation.interruptibleAnimator(using: transitionContext) as? RecordingAnimator
            releasedAnimator = animator
            #expect(animator != nil)
            animator?.finishAnimation(at: .end)
        }

        autoreleasepool { animateAndFinish() }

        #expect(releasedAnimator == nil)
    }

    @Test("a push uses the given animation, the pop its dismissal animation, and default resets both")
    func navigationUsesTheGivenAnimation() throws {
        let presentationAnimation = StaticTransitionAnimation(duration: 0) { _ in }
        let dismissalAnimation = StaticTransitionAnimation(duration: 0) { _ in }
        let animation = ViewControllerAnimation(presentation: presentationAnimation, dismissal: dismissalAnimation)
        let coordinator = NavigationCoordinator<TestRoute>()
        let bottomViewController = UIViewController()
        let pushedViewController = UIViewController()
        let withoutAnimating = TransitionOptions(animated: false)
        coordinator.performTransition(.push(bottomViewController), with: withoutAnimating)
        coordinator.performTransition(.push(pushedViewController, animation: animation), with: withoutAnimating)
        let navigationDelegate = try #require(coordinator.rootViewController.delegate)

        func animationController(for operation: UINavigationController.Operation) -> (any UIViewControllerAnimatedTransitioning)? {
            let isPush = operation == .push
            return navigationDelegate.navigationController?(
                coordinator.rootViewController,
                animationControllerFor: operation,
                from: isPush ? bottomViewController : pushedViewController,
                to: isPush ? pushedViewController : bottomViewController
            )
        }
        #expect(animationController(for: .push) === presentationAnimation)
        #expect(animationController(for: .pop) === dismissalAnimation)

        coordinator.performTransition(.set([bottomViewController, pushedViewController], animation: .default), with: withoutAnimating)
        #expect(animationController(for: .push) == nil)
        #expect(animationController(for: .pop) == nil)
    }
}

// MARK: - Interactive transitions

@MainActor
@Suite("Interactive transitions")
struct InteractiveTransitionTests {
    ///
    /// A coordinator whose route shows a child coordinator with an interactive animation.
    ///
    /// Its container stands in for UIKit, which only animates in a window: the transition is in
    /// progress until `finishTransition()`, and is taken back when the interaction controller
    /// has cancelled it.
    ///
    @MainActor
    private final class Fixture {
        let coordinator = InteractiveTestCoordinator()
        let gestureRecognizer = SimulatedGestureRecognizer()
        let shownCoordinator = TestViewCoordinator()
        private(set) var interactionEvents: [String] = []
        private(set) lazy var animation = LifecycleRecordingAnimation(
            duration: 0,
            performAnimation: { _ in },
            makeInteractionController: { [weak self] in self?.makeInteractionController() }
        )

        var container: SimulatedContainerViewController { coordinator.container }
        var isShown: Bool { container.children.contains(shownCoordinator.rootViewController) }

        init() {
            coordinator.transitionProvider = { [unowned self] _ in container.makeTransition(showing: shownCoordinator, animation: animation) }
        }

        func registerGesture(shouldFinish: Bool = true, completion: PresentationHandler? = nil) {
            coordinator.registerInteractiveTransition(
                for: .next,
                triggeredBy: gestureRecognizer,
                progress: { $0.simulatedProgress },
                shouldFinish: { _ in shouldFinish },
                completion: completion
            )
        }

        private func makeInteractionController() -> RecordingInteractionController {
            let interactionController = RecordingInteractionController()
            interactionController.onEvent = { [weak self] event in
                self?.interactionEvents.append(event)
                guard event == "finish" || event == "cancel" else { return }
                self?.container.transitionInProgress?.endInteraction(isCancelled: event == "cancel")
            }
            return interactionController
        }
    }

    @Test("a gesture performs the route, drives its animation and finishes it")
    func gestureDrivesTheTransition() {
        let fixture = Fixture()
        var completionCount = 0
        fixture.registerGesture { completionCount += 1 }

        fixture.gestureRecognizer.send(.began)
        #expect(fixture.isShown)
        fixture.gestureRecognizer.send(.changed, progress: 0.25)
        fixture.gestureRecognizer.send(.ended, progress: 0.75)

        #expect(fixture.interactionEvents == ["update 0.25", "finish"])
        #expect(completionCount == 0)
        fixture.container.finishTransition()
        #expect(completionCount == 1)
        #expect(fixture.isShown)
    }

    @Test("the route is reported once, when its transition has finished")
    func finishedRouteIsReported() {
        let fixture = Fixture()
        fixture.registerGesture()
        var observedRoutes: [TestRoute] = []
        _ = fixture.coordinator.addCompletedRouteObserver { observedRoutes.append($0) }

        fixture.gestureRecognizer.send(.began)
        fixture.gestureRecognizer.send(.ended)
        #expect(observedRoutes.isEmpty)
        fixture.container.finishTransition()

        #expect(observedRoutes == [.next])
        #expect(fixture.coordinator.hookRoutes == [.next])
    }

    @Test("a cancelled transition calls the completion but does not report the route", arguments: [UIGestureRecognizer.State.ended, .cancelled])
    func cancelledRouteIsNotReported(finalState: UIGestureRecognizer.State) {
        let fixture = Fixture()
        var completionCount = 0
        // A gesture the system cancels does not ask whether to finish.
        fixture.registerGesture(shouldFinish: finalState == .cancelled) { completionCount += 1 }
        var observedRoutes: [TestRoute] = []
        _ = fixture.coordinator.addCompletedRouteObserver { observedRoutes.append($0) }

        fixture.gestureRecognizer.send(.began)
        fixture.gestureRecognizer.send(finalState)
        fixture.container.finishTransition()

        #expect(fixture.interactionEvents == ["cancel"])
        #expect(completionCount == 1)
        #expect(observedRoutes.isEmpty)
        #expect(fixture.coordinator.hookRoutes.isEmpty)
        #expect(fixture.coordinator.children.isEmpty)
    }

    @Test("a route whose transition starts only after the gesture began is not reported when it is cancelled")
    func laterTransitionIsFollowed() {
        let fixture = Fixture()
        let driver = ManualTransitionDriver()
        let makeTransition = fixture.coordinator.transitionProvider
        fixture.coordinator.transitionProvider = { route in .multiple(driver.makeTransition(), makeTransition(route)) }
        fixture.registerGesture(shouldFinish: false)

        fixture.gestureRecognizer.send(.began)
        #expect(!fixture.isShown)
        driver.finish()
        #expect(fixture.isShown)
        fixture.gestureRecognizer.send(.ended)
        fixture.container.finishTransition()

        #expect(fixture.interactionEvents == ["cancel"])
        #expect(fixture.coordinator.hookRoutes.isEmpty)
    }

    @Test("a gesture that ends after its animation was started again leaves the new transition alone", arguments: [true, false])
    func endedGestureLeavesAnotherTransitionAlone(shouldFinish: Bool) {
        let fixture = Fixture()
        fixture.registerGesture(shouldFinish: shouldFinish)
        fixture.gestureRecognizer.send(.began)
        fixture.container.finishTransition()
        fixture.animation.start()

        fixture.gestureRecognizer.send(.changed, progress: 0.5)
        fixture.gestureRecognizer.send(.ended)

        #expect(fixture.interactionEvents.isEmpty)
        #expect(fixture.animation.interactionController != nil)
    }

    /// The transition takes place in a view controller that only the last coordinator knows.
    @Test("a cancelled transition is noticed behind two coordinators it was handed over to")
    func cancelledTransitionOfARoutedCoordinatorIsNotReported() {
        let fixture = Fixture()
        let middleCoordinator = TestViewCoordinator { _ in .route(.next, on: fixture.coordinator) }
        let coordinator = InteractiveTestCoordinator()
        coordinator.transitionProvider = { _ in .route(.next, on: middleCoordinator) }
        let gestureRecognizer = SimulatedGestureRecognizer()
        coordinator.registerInteractiveTransition(for: .next, triggeredBy: gestureRecognizer, progress: { _ in 0 }, shouldFinish: { _ in false })

        gestureRecognizer.send(.began)
        #expect(fixture.isShown)
        gestureRecognizer.send(.ended)
        fixture.container.finishTransition()

        #expect(fixture.interactionEvents == ["cancel"])
        #expect(coordinator.hookRoutes.isEmpty)
    }

    @Test("a cancelled transition performed on another view controller is noticed")
    func cancelledTransitionOnAnotherViewControllerIsNotReported() {
        let fixture = Fixture()
        let coordinator = InteractiveTestCoordinator()
        coordinator.transitionProvider = { _ in
            // Shows nothing, like a pop.
            let transition = BasicViewTransition(animation: fixture.animation) { _, completion in
                fixture.container.makeTransition(showing: UIViewController(), animation: fixture.animation)
                    .perform(on: fixture.container, with: .default, completion: completion)
            }
            return .perform(transition, on: fixture.container)
        }
        let gestureRecognizer = SimulatedGestureRecognizer()
        coordinator.registerInteractiveTransition(for: .next, triggeredBy: gestureRecognizer, progress: { _ in 0 }, shouldFinish: { _ in false })

        gestureRecognizer.send(.began)
        gestureRecognizer.send(.ended)
        fixture.container.finishTransition()

        #expect(fixture.interactionEvents == ["cancel"])
        #expect(coordinator.hookRoutes.isEmpty)
    }

    @Test("a transition without an interactive animation is performed once and reported")
    func plainTransitionIsPerformed() {
        let coordinator = InteractiveTestCoordinator()
        let shownViewController = UIViewController()
        coordinator.transitionProvider = { [container = coordinator.container] _ in container.makeTransition(showing: shownViewController, animation: nil) }
        let gestureRecognizer = SimulatedGestureRecognizer()
        coordinator.registerInteractiveTransition(for: .next, triggeredBy: gestureRecognizer, progress: { _ in 0 }, shouldFinish: { _ in false })

        gestureRecognizer.send(.began)
        gestureRecognizer.send(.changed)
        gestureRecognizer.send(.ended)
        coordinator.container.finishTransition()

        #expect(coordinator.container.children == [shownViewController])
        #expect(coordinator.hookRoutes == [.next])
    }

    @Test("after a cancelled transition, the next gesture starts afresh")
    func gestureAfterACancelledOne() {
        let fixture = Fixture()
        fixture.registerGesture(shouldFinish: true)

        fixture.gestureRecognizer.send(.began)
        fixture.gestureRecognizer.send(.cancelled)
        fixture.container.finishTransition()
        fixture.gestureRecognizer.send(.began)
        fixture.gestureRecognizer.send(.ended)
        fixture.container.finishTransition()

        #expect(fixture.interactionEvents == ["cancel", "finish"])
        #expect(fixture.animation.lifecycleEvents == ["start", "cleanup", "start", "cleanup"])
        #expect(fixture.isShown)
        #expect(fixture.coordinator.hookRoutes == [.next])
    }

    /// Real UIKit, no stand-ins: outside a window it neither animates a push nor presents. The
    /// push has ended when the gesture handler returns, a refused presentation shortly after.
    @Test("a transition that ends as soon as the gesture begins is reported once and leaves nothing to drive", arguments: ImmediateTransition.allCases)
    func immediatelyEndedTransition(immediateTransition: ImmediateTransition) async {
        let interactionController = RecordingInteractionController()
        var interactionEvents: [String] = []
        interactionController.onEvent = { interactionEvents.append($0) }
        let transitionAnimation = LifecycleRecordingAnimation(duration: 0, performAnimation: { _ in }, makeInteractionController: { interactionController })
        let animation = ViewControllerAnimation(presentation: transitionAnimation, dismissal: nil)
        let coordinator = ImmediateNavigationCoordinator(immediateTransition: immediateTransition, animation: animation)
        let gestureRecognizer = SimulatedGestureRecognizer()
        var completionCount = 0
        coordinator.registerInteractiveTransition(
            for: .next,
            triggeredBy: gestureRecognizer,
            progress: { _ in 0.5 },
            shouldFinish: { _ in false },
            completion: { completionCount += 1 }
        )
        var observedRoutes: [TestRoute] = []
        _ = coordinator.addCompletedRouteObserver { observedRoutes.append($0) }

        gestureRecognizer.send(.began)
        await yieldToMainActor { completionCount == 1 }
        #expect(completionCount == 1)
        gestureRecognizer.send(.changed)
        gestureRecognizer.send(.ended)

        #expect(interactionEvents.isEmpty)
        #expect(transitionAnimation.lifecycleEvents == ["start", "cleanup"])
        #expect(completionCount == 1)
        #expect(observedRoutes == [.next])

        gestureRecognizer.send(.began)
        await yieldToMainActor { completionCount == 2 }
        gestureRecognizer.send(.cancelled)

        #expect(interactionEvents.isEmpty)
        #expect(transitionAnimation.lifecycleEvents == ["start", "cleanup", "start", "cleanup"])
        #expect(completionCount == 2)
        #expect(observedRoutes == [.next, .next])
    }

    @Test("a handler decides when the transition starts, and drives the animation it gets")
    func handlerDrivesTheTransition() {
        let fixture = Fixture()
        var animation: (any TransitionAnimation)?
        fixture.coordinator.registerInteractiveTransition(for: .next, triggeredBy: fixture.gestureRecognizer, handler: { recognizer, startTransition in
            guard recognizer.state == .changed else { return }
            if let animation {
                animation.interactionController?.finish()
            } else if recognizer.simulatedProgress > 0.1 {
                animation = startTransition()
            }
        })

        fixture.gestureRecognizer.send(.began)
        fixture.gestureRecognizer.send(.changed, progress: 0.05)
        #expect(!fixture.isShown)
        fixture.gestureRecognizer.send(.changed, progress: 0.2)
        #expect(fixture.isShown)
        #expect(animation === fixture.animation)
        fixture.gestureRecognizer.send(.changed, progress: 0.3)
        fixture.container.finishTransition()

        #expect(fixture.interactionEvents == ["finish"])
        #expect(fixture.coordinator.hookRoutes == [.next])
        // The handler never cleaned up. Left behind, the interaction controller would make the
        // next transition with this animation wait for a gesture.
        #expect(fixture.animation.interactionController == nil)
    }

    // MARK: Unregistering

    @Test("once unregistered, a gesture no longer performs the route")
    func unregisteredGestureDoesNothing() {
        let fixture = Fixture()
        fixture.registerGesture()
        fixture.registerGesture()
        let otherGestureRecognizer = SimulatedGestureRecognizer()
        fixture.coordinator.registerInteractiveTransition(for: .next, triggeredBy: otherGestureRecognizer, progress: { _ in 0 }, shouldFinish: { _ in true })
        #expect(fixture.gestureRecognizer.targetCount == 2)

        fixture.coordinator.unregisterInteractiveTransitions(triggeredBy: fixture.gestureRecognizer)
        fixture.gestureRecognizer.send(.began)

        #expect(fixture.gestureRecognizer.targetCount == 0)
        #expect(!fixture.isShown)

        otherGestureRecognizer.send(.began)
        #expect(fixture.isShown)
        fixture.container.finishTransition()
    }

    @Test("unregistering keeps the targets of other owners")
    func unregisteringKeepsOtherTargets() {
        let fixture = Fixture()
        let otherCoordinator = InteractiveTestCoordinator()
        otherCoordinator.registerInteractiveTransition(for: .next, triggeredBy: fixture.gestureRecognizer, progress: { _ in 0 }, shouldFinish: { _ in true })
        fixture.registerGesture()

        fixture.coordinator.unregisterInteractiveTransitions(triggeredBy: fixture.gestureRecognizer)

        #expect(fixture.gestureRecognizer.targetCount == 1)
        otherCoordinator.unregisterInteractiveTransitions(triggeredBy: fixture.gestureRecognizer)
        #expect(fixture.gestureRecognizer.targetCount == 0)
    }

    @Test("unregistering during a gesture cancels the transition it drives")
    func unregisteringCancelsTheInteraction() {
        let fixture = Fixture()
        fixture.registerGesture()
        fixture.gestureRecognizer.send(.began)

        fixture.coordinator.unregisterInteractiveTransitions(triggeredBy: fixture.gestureRecognizer)
        fixture.container.finishTransition()

        #expect(fixture.interactionEvents == ["cancel"])
        #expect(!fixture.isShown)
        #expect(fixture.coordinator.hookRoutes.isEmpty)
    }

    @Test("unregistering after a gesture leaves the transition it finished alone")
    func unregisteringKeepsAFinishedInteraction() {
        let fixture = Fixture()
        fixture.registerGesture()
        fixture.gestureRecognizer.send(.began)
        fixture.gestureRecognizer.send(.ended)

        fixture.coordinator.unregisterInteractiveTransitions(triggeredBy: fixture.gestureRecognizer)
        fixture.container.finishTransition()

        #expect(fixture.interactionEvents == ["finish"])
        #expect(fixture.coordinator.hookRoutes == [.next])
    }

    @Test("a registration does not keep the coordinator alive, and its gesture does nothing afterwards")
    func registrationDoesNotRetainTheCoordinator() {
        let gestureRecognizer = SimulatedGestureRecognizer()
        weak var releasedCoordinator: TestViewCoordinator?
        var performedCount = 0
        func registerAndRelease() {
            let coordinator = TestViewCoordinator { _ in
                performedCount += 1
                return .none()
            }
            coordinator.registerInteractiveTransition(for: .next, triggeredBy: gestureRecognizer, progress: { _ in 0 }, shouldFinish: { _ in true })
            releasedCoordinator = coordinator
            gestureRecognizer.send(.began)
            gestureRecognizer.send(.ended)
        }

        autoreleasepool { registerAndRelease() }
        #expect(performedCount == 1)
        #expect(releasedCoordinator == nil)

        gestureRecognizer.send(.began)
        #expect(performedCount == 1)
    }
}

// MARK: - Stand-ins

/// What makes a transition with an interactive animation end at once.
enum ImmediateTransition: CaseIterable {
    case pushOutsideAWindow
    case refusedPresentation
}

private final class ImmediateNavigationCoordinator: NavigationCoordinator<TestRoute> {
    private let immediateTransition: ImmediateTransition
    private let animation: ViewControllerAnimation

    init(immediateTransition: ImmediateTransition, animation: ViewControllerAnimation) {
        self.immediateTransition = immediateTransition
        self.animation = animation
        super.init(rootViewController: UINavigationController(), initialRoute: nil)
    }

    override func prepareTransition(for route: TestRoute) -> NavigationTransition {
        switch immediateTransition {
        case .pushOutsideAWindow:
            .push(UIViewController(), animation: animation)
        case .refusedPresentation:
            .present(UIViewController(), animation: animation)
        }
    }
}

private final class InteractiveTestCoordinator: ViewCoordinator<TestRoute, BasicViewTransition> {
    let container = SimulatedContainerViewController()
    var transitionProvider: @MainActor (TestRoute) -> BasicViewTransition = { _ in .none() }
    private(set) var hookRoutes: [TestRoute] = []

    init() {
        super.init(rootViewController: container, initialRoute: nil)
    }

    override func prepareTransition(for route: TestRoute) -> BasicViewTransition {
        transitionProvider(route)
    }

    override func completeTransition(for route: TestRoute) {
        hookRoutes.append(route)
    }
}

/// A container whose transitions last until the test ends them. Every test has to: a transition
/// that drops its completion stops the test process.
private final class SimulatedContainerViewController: UIViewController {
    private(set) var transitionInProgress: InteractiveTransitionCoordinator?
    private var enteringViewController: UIViewController?

    override var transitionCoordinator: (any UIViewControllerTransitionCoordinator)? { transitionInProgress }

    /// Like `.push` in a window. Interactive when `animation` has an interaction controller by
    /// the time the transition starts, which is when UIKit asks for it.
    func makeTransition(showing presentable: any ViewPresentable, animation: (any TransitionAnimation)?) -> BasicViewTransition {
        BasicViewTransition(presentables: [presentable], animation: animation) { [unowned self] _, completion in
            addChild(presentable.viewController)
            enteringViewController = presentable.viewController
            let transitionCoordinator = InteractiveTransitionCoordinator(isInteractive: animation?.interactionController != nil)
            transitionCoordinator.animate(alongsideTransition: nil) { _ in completion() }
            transitionInProgress = transitionCoordinator
        }
    }

    /// Ends the transition in progress, as UIKit does once the animation has run to its end or
    /// back.
    func finishTransition() {
        guard let transitionInProgress else { return }
        self.transitionInProgress = nil
        if transitionInProgress.isCancelled {
            enteringViewController?.removeFromParent()
        }
        enteringViewController = nil
        transitionInProgress.finish()
    }
}

/// An interactive animation that records when it is started and cleaned up.
private final class LifecycleRecordingAnimation: InteractiveTransitionAnimation {
    private(set) var lifecycleEvents: [String] = []

    override func start() {
        lifecycleEvents.append("start")
        super.start()
    }

    override func cleanup() {
        lifecycleEvents.append("cleanup")
        super.cleanup()
    }
}

/// A transition in progress, interactive until its interaction controller finishes or cancels it.
private final class InteractiveTransitionCoordinator: NSObject, UIViewControllerTransitionCoordinator {
    private var completions: [(any UIViewControllerTransitionCoordinatorContext) -> Void] = []
    private var interactionChangeHandlers: [(any UIViewControllerTransitionCoordinatorContext) -> Void] = []

    let initiallyInteractive: Bool
    private(set) var isInteractive: Bool
    private(set) var isCancelled = false

    init(isInteractive: Bool) {
        self.initiallyInteractive = isInteractive
        self.isInteractive = isInteractive
        super.init()
    }

    /// What an interaction controller's `finish()` or `cancel()` leads to.
    func endInteraction(isCancelled: Bool) {
        self.isCancelled = isCancelled
        isInteractive = false
        interactionChangeHandlers.forEach { $0(self) }
    }

    func finish() {
        let pendingCompletions = completions
        completions = []
        interactionChangeHandlers = []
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

    func notifyWhenInteractionChanges(_ handler: @escaping (any UIViewControllerTransitionCoordinatorContext) -> Void) {
        interactionChangeHandlers.append(handler)
    }

    let isAnimated = true
    let presentationStyle = UIModalPresentationStyle.none
    let isInterruptible = false
    let transitionDuration: TimeInterval = 0
    let percentComplete: CGFloat = 0
    let completionVelocity: CGFloat = 1
    let completionCurve = UIView.AnimationCurve.linear
    let containerView = UIView()
    let targetTransform = CGAffineTransform.identity

    func viewController(forKey key: UITransitionContextViewControllerKey) -> UIViewController? { nil }
    func view(forKey key: UITransitionContextViewKey) -> UIView? { nil }
}

///
/// A gesture recognizer that sends its actions when the test says so.
///
/// It treats targets as UIKit does: it references them weakly, compares them by identity, and
/// removes every action of a target when none is given.
///
private final class SimulatedGestureRecognizer: UIGestureRecognizer {
    private struct TargetAction {
        weak var target: NSObject?
        let action: Selector
    }

    private var targetActions: [TargetAction] = []
    private var simulatedState = UIGestureRecognizer.State.possible
    private(set) var simulatedProgress: CGFloat = 0

    var targetCount: Int { targetActions.count { $0.target != nil } }

    override var state: UIGestureRecognizer.State {
        get { simulatedState }
        set { simulatedState = newValue }
    }

    init() {
        super.init(target: nil, action: nil)
    }

    override func addTarget(_ target: Any, action: Selector) {
        super.addTarget(target, action: action)
        targetActions.append(TargetAction(target: target as? NSObject, action: action))
    }

    override func removeTarget(_ target: Any?, action: Selector?) {
        super.removeTarget(target, action: action)
        targetActions.removeAll { targetAction in
            (target == nil || targetAction.target === target as AnyObject) && (action == nil || targetAction.action == action)
        }
    }

    func send(_ state: UIGestureRecognizer.State, progress: CGFloat = 0) {
        simulatedState = state
        simulatedProgress = progress
        for targetAction in targetActions {
            _ = targetAction.target?.perform(targetAction.action, with: self)
        }
    }
}

private final class RecordingInteractionController: UIPercentDrivenInteractiveTransition {
    var onEvent: (String) -> Void = { _ in }

    override func update(_ percentComplete: CGFloat) { onEvent("update \(percentComplete)") }
    override func cancel() { onEvent("cancel") }
    override func finish() { onEvent("finish") }
}

/// An animator that finishes when the test says so.
private final class RecordingAnimator: NSObject, UIViewImplicitlyAnimating {
    private(set) var startCount = 0
    private var completions: [(UIViewAnimatingPosition) -> Void] = []

    let state = UIViewAnimatingState.inactive
    let isRunning = false
    var isReversed = false
    var fractionComplete: CGFloat = 0

    func startAnimation() { startCount += 1 }
    func startAnimation(afterDelay delay: TimeInterval) {}
    func pauseAnimation() {}
    func stopAnimation(_ withoutFinishing: Bool) {}

    func finishAnimation(at finalPosition: UIViewAnimatingPosition) {
        let pendingCompletions = completions
        completions = []
        pendingCompletions.forEach { $0(finalPosition) }
    }

    func addCompletion(_ completion: @escaping (UIViewAnimatingPosition) -> Void) {
        completions.append(completion)
    }
}

/// A transition context that only has an identity.
private final class SimulatedTransitionContext: NSObject, UIViewControllerContextTransitioning {
    let containerView = UIView()
    let isAnimated = true
    let isInteractive = false
    let transitionWasCancelled = false
    let presentationStyle = UIModalPresentationStyle.none
    let targetTransform = CGAffineTransform.identity

    func updateInteractiveTransition(_ percentComplete: CGFloat) {}
    func finishInteractiveTransition() {}
    func cancelInteractiveTransition() {}
    func pauseInteractiveTransition() {}
    func completeTransition(_ didComplete: Bool) {}
    func viewController(forKey key: UITransitionContextViewControllerKey) -> UIViewController? { nil }
    func view(forKey key: UITransitionContextViewKey) -> UIView? { nil }
    func initialFrame(for viewController: UIViewController) -> CGRect { .zero }
    func finalFrame(for viewController: UIViewController) -> CGRect { .zero }
}

#endif
