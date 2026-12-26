#if canImport(UIKit)

import Testing
import UIKit
import UIKitCoordinator

@MainActor
@Suite("Presenting and dismissing")
struct PresentationTests {
    // MARK: Refused by UIKit

    /// Real UIKit, no stand-ins: without a window it refuses to present and releases the
    /// completion handler.
    @Test("a presentation UIKit refuses completes, and the next step still runs")
    func refusedPresentationCompletes() async {
        let presentedCoordinator = PresentationRecordingViewCoordinator()
        let coordinator = TestViewCoordinator()
        var events: [String] = []

        coordinator.performTransition(
            .multiple(.present(presentedCoordinator), .perform { events.append("next step") })
        ) { events.append("completion") }

        await yieldToMainActor { events.contains("completion") }
        #expect(events == ["next step", "completion"])
        #expect(presentedCoordinator.presentationCallbackCount == 0)
        #expect(coordinator.children.isEmpty)
    }

    @Test("presenting something that is already presented completes at once")
    func presentingTwiceCompletes() {
        let rootViewController = SimulatedPresentationViewController()
        let coordinator = TestViewCoordinator(rootViewController: rootViewController)
        let presentedCoordinator = PresentationRecordingViewCoordinator(rootViewController: SimulatedPresentationViewController())
        coordinator.performTransition(.present(presentedCoordinator))
        rootViewController.finishTransition()
        var completionCount = 0

        coordinator.performTransition(.present(presentedCoordinator)) { completionCount += 1 }
        coordinator.performTransition(.presentOnRoot(presentedCoordinator)) { completionCount += 1 }

        #expect(completionCount == 2)
        #expect(presentedCoordinator.presentationCallbackCount == 1)
        #expect(rootViewController.requestedAnimations.count == 1)
        #expect(coordinator.children.first === presentedCoordinator)
    }

    // MARK: Accepted by UIKit

    @Test("the presented coordinator is told before the caller, once UIKit has finished")
    func presentedCallbackPrecedesTheCompletion() {
        let rootViewController = SimulatedPresentationViewController()
        let coordinator = TestViewCoordinator(rootViewController: rootViewController)
        let presentedCoordinator = PresentationRecordingViewCoordinator(rootViewController: SimulatedPresentationViewController())
        var events: [String] = []
        presentedCoordinator.onPresented = { events.append("presented") }

        coordinator.performTransition(.present(presentedCoordinator)) { events.append("completion") }
        #expect(events.isEmpty)
        #expect(coordinator.children.first === presentedCoordinator)

        rootViewController.finishTransition()
        #expect(events == ["presented", "completion"])
        #expect(presentedCoordinator.lastPresentationContext as? UIViewController === rootViewController)
        #expect(coordinator.children.first === presentedCoordinator)
    }

    @Test("the animated option reaches UIKit")
    func animatedOptionReachesUIKit() {
        let rootViewController = SimulatedPresentationViewController()

        BasicViewTransition.present(SimulatedPresentationViewController()).perform(on: rootViewController, with: TransitionOptions(animated: false), completion: nil)
        rootViewController.finishTransition()
        BasicViewTransition.dismiss().perform(on: rootViewController, with: .default, completion: nil)
        rootViewController.finishTransition()

        #expect(rootViewController.requestedAnimations == [false, true])
        #expect(rootViewController.presentedViewController == nil)
    }

    @Test("present goes above what is presented, presentOnRoot stays on the root")
    func presentTargetsTheTopmostViewController() async {
        let rootViewController = SimulatedPresentationViewController()
        let firstViewController = SimulatedPresentationViewController()
        let secondViewController = SimulatedPresentationViewController()
        BasicViewTransition.present(firstViewController).perform(on: rootViewController, with: .default, completion: nil)
        rootViewController.finishTransition()

        BasicViewTransition.present(secondViewController).perform(on: rootViewController, with: .default, completion: nil)
        firstViewController.finishTransition()
        #expect(secondViewController.presentingViewController === firstViewController)

        rootViewController.presentationOutcome = .refused
        var completionCount = 0
        BasicViewTransition.presentOnRoot(SimulatedPresentationViewController()).perform(on: rootViewController, with: .default) { completionCount += 1 }
        await yieldToMainActor { completionCount > 0 }
        #expect(completionCount == 1)
        #expect(rootViewController.requestedAnimations.count == 2)
    }

    @Test("present goes below a view controller that is being dismissed")
    func presentSkipsADismissalInProgress() {
        let rootViewController = SimulatedPresentationViewController()
        let closingViewController = SimulatedPresentationViewController()
        BasicViewTransition.present(closingViewController).perform(on: rootViewController, with: .default, completion: nil)
        rootViewController.finishTransition()
        BasicViewTransition.dismiss().perform(on: rootViewController, with: .default, completion: nil)
        rootViewController.presentationOutcome = .refused
        closingViewController.presentationOutcome = .refused

        BasicViewTransition.present(SimulatedPresentationViewController()).perform(on: rootViewController, with: .default, completion: nil)

        #expect(closingViewController.requestedAnimations.isEmpty)
        // The first presentation, its dismissal, and the presentation under test.
        #expect(rootViewController.requestedAnimations.count == 3)
        rootViewController.finishTransition()
    }

    // MARK: Postponed by UIKit

    @Test("a presentation UIKit postpones completes only after it has been presented")
    func postponedPresentationWaits() {
        let rootViewController = SimulatedPresentationViewController()
        let transitionInProgress = SimulatedTransitionCoordinator()
        rootViewController.simulatedTransitionCoordinator = transitionInProgress
        rootViewController.presentationOutcome = .postponed
        let presentedCoordinator = PresentationRecordingViewCoordinator(rootViewController: SimulatedPresentationViewController())
        let coordinator = TestViewCoordinator(rootViewController: rootViewController)
        var completionCount = 0

        coordinator.performTransition(.present(presentedCoordinator)) { completionCount += 1 }
        #expect(completionCount == 0)

        transitionInProgress.finish()
        #expect(completionCount == 0)

        rootViewController.finishTransition()
        #expect(completionCount == 1)
        #expect(presentedCoordinator.presentationCallbackCount == 1)
    }

    @Test("a presentation refused at the end of another transition completes then")
    func refusalDuringATransitionCompletesAtItsEnd() async {
        let rootViewController = SimulatedPresentationViewController()
        let transitionInProgress = SimulatedTransitionCoordinator()
        rootViewController.simulatedTransitionCoordinator = transitionInProgress
        rootViewController.presentationOutcome = .refusedAfterPostponing
        let refusedCoordinator = PresentationRecordingViewCoordinator()
        var completionCount = 0

        BasicViewTransition.present(refusedCoordinator).perform(on: rootViewController, with: .default) { completionCount += 1 }
        // Time enough for a completion that does not wait.
        await yieldToMainActor { completionCount > 0 }
        #expect(completionCount == 0)

        transitionInProgress.finish()
        await yieldToMainActor { completionCount > 0 }
        #expect(completionCount == 1)
        #expect(refusedCoordinator.presentationCallbackCount == 0)
    }

    // MARK: Animations

    @Test("present and dismiss install the given animation, nil keeps it, and default resets it")
    func animationsAreInstalled() throws {
        let presentationAnimation = TestTransitionAnimation()
        let dismissalAnimation = TestTransitionAnimation()
        let animation = ViewControllerAnimation(presentation: presentationAnimation, dismissal: dismissalAnimation)
        let rootViewController = SimulatedPresentationViewController()
        let presentedViewController = SimulatedPresentationViewController()

        let presentTransition = BasicViewTransition.present(presentedViewController, animation: animation)
        #expect(presentTransition.animation === presentationAnimation)
        presentTransition.perform(on: rootViewController, with: .default, completion: nil)
        rootViewController.finishTransition()
        let transitioningDelegate = try #require(presentedViewController.transitioningDelegate)
        #expect(transitioningDelegate === animation)
        #expect(transitioningDelegate.animationController?(forPresented: presentedViewController, presenting: rootViewController, source: rootViewController) === presentationAnimation)
        #expect(transitioningDelegate.animationController?(forDismissed: presentedViewController) === dismissalAnimation)

        BasicViewTransition.dismiss().perform(on: rootViewController, with: .default, completion: nil)
        rootViewController.finishTransition()
        #expect(presentedViewController.transitioningDelegate === animation)

        BasicViewTransition.present(presentedViewController, animation: .default).perform(on: rootViewController, with: .default, completion: nil)
        rootViewController.finishTransition()
        let defaultTransitioningDelegate = try #require(presentedViewController.transitioningDelegate)
        #expect(defaultTransitioningDelegate.animationController?(forDismissed: presentedViewController) == nil)

        let dismissTransition = BasicViewTransition.dismiss(animation: animation)
        #expect(dismissTransition.animation === dismissalAnimation)
        dismissTransition.perform(on: rootViewController, with: .default, completion: nil)
        rootViewController.finishTransition()
        #expect(presentedViewController.transitioningDelegate === animation)
    }

    // MARK: Dismissing

    @Test("dismissing with nothing presented completes at once")
    func dismissingNothingCompletes() {
        var completionCount = 0

        BasicViewTransition.multiple(.dismiss(), .dismissToRoot()).perform(on: UIViewController(), with: .default) { completionCount += 1 }

        #expect(completionCount == 1)
    }

    @Test("dismiss closes the topmost view controller, dismissToRoot everything")
    func dismissTargets() {
        let rootViewController = SimulatedPresentationViewController()
        let firstViewController = SimulatedPresentationViewController()
        let secondViewController = SimulatedPresentationViewController()
        BasicViewTransition.present(firstViewController).perform(on: rootViewController, with: .default, completion: nil)
        rootViewController.finishTransition()
        BasicViewTransition.present(secondViewController).perform(on: rootViewController, with: .default, completion: nil)
        firstViewController.finishTransition()

        BasicViewTransition.dismiss().perform(on: rootViewController, with: .default, completion: nil)
        firstViewController.finishTransition()
        #expect(firstViewController.presentedViewController == nil)
        #expect(rootViewController.presentedViewController === firstViewController)

        BasicViewTransition.present(secondViewController).perform(on: rootViewController, with: .default, completion: nil)
        firstViewController.finishTransition()
        BasicViewTransition.dismissToRoot().perform(on: rootViewController, with: .default, completion: nil)
        rootViewController.finishTransition()
        #expect(rootViewController.presentedViewController == nil)
    }
}

#endif
