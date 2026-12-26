import UIKit
import UIKitCoordinator
import XCTest

/// Gestures that drive UIKit's real transitions. The gestures are simulated: the tests set the
/// recognizer's state and send its actions.
@MainActor
final class InteractiveTransitionHostedTests: HostedTestCase {
    // MARK: Pushing

    func testFinishedPushIsReportedAndKeepsItsCoordinator() async throws {
        let fixture = try await makePushFixture()
        fixture.registerGesture(shouldFinish: true)

        try await driveHalfway(fixture.gestureRecognizer, of: fixture.coordinator.rootViewController)
        XCTAssertEqual(fixture.completionProbe.callCount, 0)
        fixture.gestureRecognizer.send(.ended)

        try await waitForSingleCompletion(fixture.completionProbe)
        XCTAssertEqual(fixture.coordinator.reportedRoutes, [.next])
        XCTAssertEqual(fixture.shownCoordinator.presentationCallbackCount, 1)
        assertShown(true, in: fixture)
    }

    func testCancelledPushIsTakenBackAndNotReported() async throws {
        let fixture = try await makePushFixture()
        fixture.registerGesture(shouldFinish: false)

        try await driveHalfway(fixture.gestureRecognizer, of: fixture.coordinator.rootViewController)
        fixture.gestureRecognizer.send(.ended)

        try await waitForSingleCompletion(fixture.completionProbe)
        assertCancelled(fixture)
    }

    // MARK: Presenting and dismissing

    func testCancelledPresentationIsTakenBackAndNotReported() async throws {
        let coordinator = InteractiveViewCoordinator()
        try await makeVisibleWindow(rootViewController: coordinator.rootViewController)
        try await assertCancelledPresentationIsNotReported(by: coordinator)
    }

    /// UIKit presents from the outermost container, not from the coordinator's view controller.
    func testCancelledPresentationFromInsideAContainer() async throws {
        let coordinator = InteractiveViewCoordinator()
        try await makeVisibleWindow(rootViewController: UINavigationController(rootViewController: coordinator.rootViewController))
        try await assertCancelledPresentationIsNotReported(by: coordinator)
    }

    /// The presenting view controller is then one the coordinator does not know.
    func testCancelledPresentationAboveAnotherOne() async throws {
        let coordinator = InteractiveViewCoordinator()
        try await makeVisibleWindow(rootViewController: coordinator.rootViewController)
        let lowerCoordinator = RecordingViewCoordinator()
        lowerCoordinator.useFullScreenPresentation()
        try await perform(.present(lowerCoordinator), on: coordinator)

        try await assertCancelledPresentationIsNotReported(by: coordinator, above: lowerCoordinator)
    }

    private func assertCancelledPresentationIsNotReported(
        by coordinator: InteractiveViewCoordinator,
        above lowerCoordinator: RecordingViewCoordinator? = nil,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws {
        let shownCoordinator = RecordingViewCoordinator()
        shownCoordinator.useFullScreenPresentation()
        let animation = ViewControllerAnimation(presentation: makeInteractiveAnimation(), dismissal: nil)
        coordinator.transitionProvider = { .present(shownCoordinator, animation: animation) }
        let gestureRecognizer = SimulatedGestureRecognizer()
        let completionProbe = CompletionProbe()
        coordinator.registerSimulatedGesture(gestureRecognizer, shouldFinish: false, completionProbe: completionProbe)

        try await driveHalfway(gestureRecognizer, of: shownCoordinator.rootViewController, file: file, line: line)
        gestureRecognizer.send(.ended)

        try await waitForSingleCompletion(completionProbe, file: file, line: line)
        XCTAssertEqual(coordinator.reportedRoutes, [], file: file, line: line)
        XCTAssertEqual(shownCoordinator.presentationCallbackCount, 0, file: file, line: line)
        XCTAssertFalse(coordinator.hasChild(shownCoordinator), file: file, line: line)
        XCTAssertNil(shownCoordinator.rootViewController.presentingViewController, file: file, line: line)
        XCTAssertNil(shownCoordinator.rootViewController.viewIfLoaded?.window, file: file, line: line)
        XCTAssertTrue(coordinator.rootViewController.presentedViewController === lowerCoordinator?.rootViewController, file: file, line: line)
    }

    func testCancelledDismissalKeepsThePresentationAndIsNotReported() async throws {
        let coordinator = InteractiveViewCoordinator()
        try await makeVisibleWindow(rootViewController: coordinator.rootViewController)
        try await assertCancelledDismissalIsNotReported(by: coordinator, presentedCoordinators: [RecordingViewCoordinator()])
    }

    func testCancelledDismissalFromInsideAContainer() async throws {
        let coordinator = InteractiveViewCoordinator()
        try await makeVisibleWindow(rootViewController: UINavigationController(rootViewController: coordinator.rootViewController))
        try await assertCancelledDismissalIsNotReported(by: coordinator, presentedCoordinators: [RecordingViewCoordinator()])
    }

    /// The transition is then between two view controllers above the coordinator's own.
    func testCancelledDismissalAboveAnotherPresentation() async throws {
        let coordinator = InteractiveViewCoordinator()
        try await makeVisibleWindow(rootViewController: coordinator.rootViewController)
        try await assertCancelledDismissalIsNotReported(by: coordinator, presentedCoordinators: [RecordingViewCoordinator(), RecordingViewCoordinator()])
    }

    private func assertCancelledDismissalIsNotReported(
        by coordinator: InteractiveViewCoordinator,
        presentedCoordinators: [RecordingViewCoordinator],
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws {
        for presentedCoordinator in presentedCoordinators {
            presentedCoordinator.useFullScreenPresentation()
            try await perform(.present(presentedCoordinator), on: coordinator, file: file, line: line)
        }
        let topmostCoordinator = try XCTUnwrap(presentedCoordinators.last)
        let animation = ViewControllerAnimation(presentation: nil, dismissal: makeInteractiveAnimation())
        coordinator.transitionProvider = { .dismiss(animation: animation) }
        let gestureRecognizer = SimulatedGestureRecognizer()
        let completionProbe = CompletionProbe()
        coordinator.registerSimulatedGesture(gestureRecognizer, shouldFinish: false, completionProbe: completionProbe)

        try await driveHalfway(gestureRecognizer, of: topmostCoordinator.rootViewController, file: file, line: line)
        gestureRecognizer.send(.ended)

        try await waitForSingleCompletion(completionProbe, file: file, line: line)
        XCTAssertEqual(coordinator.reportedRoutes, [], file: file, line: line)
        XCTAssertNotNil(topmostCoordinator.rootViewController.presentingViewController, file: file, line: line)
        XCTAssertNotNil(topmostCoordinator.rootViewController.viewIfLoaded?.window, file: file, line: line)
        for presentedCoordinator in presentedCoordinators {
            XCTAssertTrue(coordinator.hasChild(presentedCoordinator), file: file, line: line)
        }
    }

    // MARK: In another coordinator

    /// Its transition is between two view controllers that the coordinator with the gesture does
    /// not know: UIKit presents from the topmost one.
    func testCancelledPresentationByARoutedCoordinatorIsNotReported() async throws {
        let routedCoordinator = InteractiveViewCoordinator()
        try await makeVisibleWindow(rootViewController: routedCoordinator.rootViewController)
        let lowerCoordinator = RecordingViewCoordinator()
        // Keeps the view below in the window.
        lowerCoordinator.rootViewController.modalPresentationStyle = .overFullScreen
        try await perform(.present(lowerCoordinator), on: routedCoordinator)
        let shownCoordinator = RecordingViewCoordinator()
        shownCoordinator.useFullScreenPresentation()
        let animation = ViewControllerAnimation(presentation: makeInteractiveAnimation(), dismissal: nil)
        routedCoordinator.transitionProvider = { .present(shownCoordinator, animation: animation) }
        let coordinator = InteractiveViewCoordinator()
        coordinator.transitionProvider = { .route(.next, on: routedCoordinator) }
        let gestureRecognizer = SimulatedGestureRecognizer()
        let completionProbe = CompletionProbe()
        coordinator.registerSimulatedGesture(gestureRecognizer, shouldFinish: false, completionProbe: completionProbe)

        try await driveHalfway(gestureRecognizer, of: shownCoordinator.rootViewController)
        gestureRecognizer.send(.ended)

        try await waitForSingleCompletion(completionProbe)
        XCTAssertEqual(coordinator.reportedRoutes, [])
        XCTAssertEqual(shownCoordinator.presentationCallbackCount, 0)
        XCTAssertTrue(routedCoordinator.rootViewController.presentedViewController === lowerCoordinator.rootViewController)
    }

    // MARK: Interruptible animations

    func testInterruptibleAnimationIsReusedForInteractivePushes() async throws {
        try await assertInterruptibleAnimationIsReused(isInteractive: [true, true])
    }

    func testInterruptibleAnimationIsReusedForPlainPushes() async throws {
        try await assertInterruptibleAnimationIsReused(isInteractive: [false, false])
    }

    func testInterruptibleAnimationIsReusedForAPlainPushAfterAnInteractiveOne() async throws {
        try await assertInterruptibleAnimationIsReused(isInteractive: [true, false])
    }

    func testInterruptibleAnimationIsReusedForAnInteractivePushAfterAPlainOne() async throws {
        try await assertInterruptibleAnimationIsReused(isInteractive: [false, true])
    }

    /// Pushes once for each element of `isInteractive`, always with the same animation object.
    private func assertInterruptibleAnimationIsReused(
        isInteractive: [Bool],
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws {
        var animatorCount = 0
        let interruptibleAnimation = InterruptibleTransitionAnimation(duration: 0.3, makeInterruptibleAnimator: { context in
            animatorCount += 1
            let animator = UIViewPropertyAnimator(duration: 0.3, curve: .linear, animations: context.prepareFade())
            animator.addCompletion { _ in context.completeTransition(!context.transitionWasCancelled) }
            return animator
        })
        let animation = ViewControllerAnimation(presentation: interruptibleAnimation, dismissal: nil)
        let coordinator = InteractiveNavigationCoordinator(root: UIViewController())
        try await makeVisibleWindow(rootViewController: coordinator.rootViewController, file: file, line: line)
        let gestureRecognizer = SimulatedGestureRecognizer()
        let gestureCompletionProbe = CompletionProbe()
        coordinator.registerSimulatedGesture(gestureRecognizer, shouldFinish: true, completionProbe: gestureCompletionProbe)
        var expectedGestureCompletionCount = 0

        for (pushIndex, isInteractivePush) in isInteractive.enumerated() {
            let shownCoordinator = RecordingViewCoordinator()
            coordinator.transitionProvider = { .push(shownCoordinator, animation: animation) }
            if isInteractivePush {
                try await driveHalfway(gestureRecognizer, of: coordinator.rootViewController, file: file, line: line)
                gestureRecognizer.send(.ended)
                expectedGestureCompletionCount += 1
                try await waitUntil("the gesture's push completes", file: file, line: line) {
                    gestureCompletionProbe.callCount == expectedGestureCompletionCount
                }
            } else {
                try await waitForCompletion("the plain push", file: file, line: line) { completion in
                    coordinator.trigger(.next, with: .default, completion: completion)
                }
            }
            XCTAssertEqual(animatorCount, pushIndex + 1, file: file, line: line)
            XCTAssertEqual(coordinator.reportedRoutes.count, pushIndex + 1, file: file, line: line)
            XCTAssertEqual(shownCoordinator.presentationCallbackCount, 1, file: file, line: line)
            XCTAssertTrue(coordinator.hasChild(shownCoordinator), file: file, line: line)
            XCTAssertTrue(coordinator.rootViewController.topViewController === shownCoordinator.rootViewController, file: file, line: line)
            XCTAssertNil(interruptibleAnimation.interactionController, file: file, line: line)
        }
    }

    func testCancelledInterruptiblePushIsTakenBackAndNotReported() async throws {
        let fixture = try await makePushFixture(animation: InterruptibleTransitionAnimation(duration: 0.3, makeInterruptibleAnimator: { context in
            let animator = UIViewPropertyAnimator(duration: 0.3, curve: .linear, animations: context.prepareFade())
            animator.addCompletion { _ in context.completeTransition(!context.transitionWasCancelled) }
            return animator
        }))
        fixture.registerGesture(shouldFinish: false)

        try await driveHalfway(fixture.gestureRecognizer, of: fixture.coordinator.rootViewController)
        fixture.gestureRecognizer.send(.ended)

        try await waitForSingleCompletion(fixture.completionProbe)
        assertCancelled(fixture)
    }

    // MARK: Unregistering

    func testUnregisteringDuringAGestureTakesThePushBack() async throws {
        let fixture = try await makePushFixture()
        fixture.registerGesture(shouldFinish: true)
        try await driveHalfway(fixture.gestureRecognizer, of: fixture.coordinator.rootViewController)

        fixture.coordinator.unregisterInteractiveTransitions(triggeredBy: fixture.gestureRecognizer)

        try await waitForSingleCompletion(fixture.completionProbe)
        assertCancelled(fixture)
        try await assertNextPushSucceeds(in: fixture)
    }

    /// Nothing would drive the transition any more, and UIKit would wait for it forever.
    func testUnregisteringInTheTurnTheGestureBeganIn() async throws {
        let fixture = try await makePushFixture()
        fixture.registerGesture(shouldFinish: true)

        fixture.gestureRecognizer.send(.began)
        fixture.coordinator.unregisterInteractiveTransitions(triggeredBy: fixture.gestureRecognizer)

        try await waitForSingleCompletion(fixture.completionProbe)
        assertCancelled(fixture)
        try await assertNextPushSucceeds(in: fixture)
    }

    // MARK: Gestures shorter than a turn of the run loop

    func testPushOfAGestureCancelledInTheTurnItBeganIn() async throws {
        let fixture = try await makePushFixture()
        fixture.registerGesture(shouldFinish: true)

        fixture.gestureRecognizer.send(.began)
        fixture.gestureRecognizer.send(.cancelled)

        try await waitForSingleCompletion(fixture.completionProbe)
        assertCancelled(fixture)
        try await assertNextPushSucceeds(in: fixture)
    }

    func testPushOfAGestureEndedInTheTurnItBeganIn() async throws {
        let fixture = try await makePushFixture()
        fixture.registerGesture(shouldFinish: true)

        fixture.gestureRecognizer.send(.began)
        fixture.gestureRecognizer.send(.changed, progress: 0.5)
        fixture.gestureRecognizer.send(.ended)

        try await waitForSingleCompletion(fixture.completionProbe)
        XCTAssertEqual(fixture.coordinator.reportedRoutes, [.next])
        assertShown(true, in: fixture)
        XCTAssertNil(fixture.interactiveAnimation.interactionController)
    }

    func testPresentationOfAGestureCancelledInTheTurnItBeganIn() async throws {
        let coordinator = InteractiveViewCoordinator()
        try await makeVisibleWindow(rootViewController: coordinator.rootViewController)
        let shownCoordinator = RecordingViewCoordinator()
        shownCoordinator.useFullScreenPresentation()
        let animation = ViewControllerAnimation(presentation: makeInteractiveAnimation(), dismissal: nil)
        coordinator.transitionProvider = { .present(shownCoordinator, animation: animation) }
        let gestureRecognizer = SimulatedGestureRecognizer()
        let completionProbe = CompletionProbe()
        coordinator.registerSimulatedGesture(gestureRecognizer, shouldFinish: true, completionProbe: completionProbe)

        gestureRecognizer.send(.began)
        gestureRecognizer.send(.cancelled)

        try await waitForSingleCompletion(completionProbe)
        XCTAssertEqual(coordinator.reportedRoutes, [])
        XCTAssertEqual(shownCoordinator.presentationCallbackCount, 0)
        XCTAssertFalse(coordinator.hasChild(shownCoordinator))
        XCTAssertNil(coordinator.rootViewController.presentedViewController)
    }

    func testDismissalOfAGestureCancelledInTheTurnItBeganIn() async throws {
        let coordinator = InteractiveViewCoordinator()
        try await makeVisibleWindow(rootViewController: coordinator.rootViewController)
        let presentedCoordinator = RecordingViewCoordinator()
        presentedCoordinator.useFullScreenPresentation()
        try await perform(.present(presentedCoordinator), on: coordinator)
        let animation = ViewControllerAnimation(presentation: nil, dismissal: makeInteractiveAnimation())
        coordinator.transitionProvider = { .dismiss(animation: animation) }
        let gestureRecognizer = SimulatedGestureRecognizer()
        let completionProbe = CompletionProbe()
        coordinator.registerSimulatedGesture(gestureRecognizer, shouldFinish: true, completionProbe: completionProbe)

        gestureRecognizer.send(.began)
        gestureRecognizer.send(.cancelled)

        try await waitForSingleCompletion(completionProbe)
        XCTAssertEqual(coordinator.reportedRoutes, [])
        XCTAssertTrue(coordinator.hasChild(presentedCoordinator))
        XCTAssertTrue(coordinator.rootViewController.presentedViewController === presentedCoordinator.rootViewController)
    }

    // MARK: Transitions that begin after the gesture has ended

    /// UIKit has not asked for the interaction controller of the second push by then.
    func testLaterStepOfAGestureThatWasCancelledBeforeIt() async throws {
        let fixture = try await makePushFixture()
        let firstCoordinator = fixture.pushAnotherCoordinatorFirst()
        fixture.registerGesture(shouldFinish: true)

        fixture.gestureRecognizer.send(.began)
        fixture.gestureRecognizer.send(.cancelled)

        try await waitForSingleCompletion(fixture.completionProbe)
        assertCancelled(fixture)
        XCTAssertTrue(fixture.coordinator.rootViewController.topViewController === firstCoordinator.rootViewController)
    }

    /// What a handler of the application's own can do about it.
    func testLaterStepCleanedUpByAHandlerBeforeIt() async throws {
        let fixture = try await makePushFixture()
        fixture.pushAnotherCoordinatorFirst()
        fixture.coordinator.registerInteractiveTransition(
            for: .next,
            triggeredBy: fixture.gestureRecognizer,
            handler: { _, startTransition in startTransition()?.cleanup() },
            completion: { [completionProbe = fixture.completionProbe] in completionProbe.recordCall() }
        )

        fixture.gestureRecognizer.send(.began)

        try await waitForSingleCompletion(fixture.completionProbe)
        XCTAssertEqual(fixture.coordinator.reportedRoutes, [.next])
        assertShown(true, in: fixture)
    }

    func testLaterStepOfAGestureThatEndedBeforeIt() async throws {
        let fixture = try await makePushFixture()
        fixture.pushAnotherCoordinatorFirst()
        fixture.registerGesture(shouldFinish: true)

        fixture.gestureRecognizer.send(.began)
        fixture.gestureRecognizer.send(.ended)

        try await waitForSingleCompletion(fixture.completionProbe)
        XCTAssertEqual(fixture.coordinator.reportedRoutes, [.next])
        assertShown(true, in: fixture)
    }

    func testLaterStepOfAGestureThatWasUnregisteredBeforeIt() async throws {
        let fixture = try await makePushFixture()
        let firstCoordinator = fixture.pushAnotherCoordinatorFirst()
        fixture.registerGesture(shouldFinish: true)

        fixture.gestureRecognizer.send(.began)
        fixture.coordinator.unregisterInteractiveTransitions(triggeredBy: fixture.gestureRecognizer)

        try await waitForSingleCompletion(fixture.completionProbe)
        assertCancelled(fixture)
        XCTAssertTrue(fixture.coordinator.rootViewController.topViewController === firstCoordinator.rootViewController)
    }

    /// UIKit postpones a presentation until a dismissal in progress has ended.
    func testPostponedPresentationOfAGestureCancelledBeforeIt() async throws {
        let coordinator = InteractiveViewCoordinator()
        try await makeVisibleWindow(rootViewController: coordinator.rootViewController)
        let dismissedCoordinator = RecordingViewCoordinator()
        dismissedCoordinator.useFullScreenPresentation()
        try await perform(.present(dismissedCoordinator), on: coordinator)
        let shownCoordinator = RecordingViewCoordinator()
        shownCoordinator.useFullScreenPresentation()
        let animation = ViewControllerAnimation(presentation: makeInteractiveAnimation(), dismissal: nil)
        coordinator.transitionProvider = { .present(shownCoordinator, animation: animation) }
        let gestureRecognizer = SimulatedGestureRecognizer()
        let completionProbe = CompletionProbe()
        coordinator.registerSimulatedGesture(gestureRecognizer, shouldFinish: true, completionProbe: completionProbe)

        coordinator.performTransition(.dismiss())
        gestureRecognizer.send(.began)
        gestureRecognizer.send(.cancelled)

        try await waitForSingleCompletion(completionProbe)
        XCTAssertEqual(coordinator.reportedRoutes, [])
        XCTAssertEqual(shownCoordinator.presentationCallbackCount, 0)
        XCTAssertTrue(coordinator.children.isEmpty)
        XCTAssertNil(coordinator.rootViewController.presentedViewController)
    }

    /// The dismissal that is still ending is interactive too, but belongs to another gesture.
    func testPostponedPresentationCancelledWhileAnotherInteractiveTransitionEnds() async throws {
        let coordinator = InteractiveViewCoordinator()
        try await makeVisibleWindow(rootViewController: coordinator.rootViewController)
        let dismissedCoordinator = RecordingViewCoordinator()
        dismissedCoordinator.useFullScreenPresentation()
        try await perform(.present(dismissedCoordinator), on: coordinator)
        let dismissalAnimation = ViewControllerAnimation(presentation: nil, dismissal: makeInteractiveAnimation())
        coordinator.transitionProvider = { .dismiss(animation: dismissalAnimation) }
        let dismissalGestureRecognizer = SimulatedGestureRecognizer()
        let dismissalCompletionProbe = CompletionProbe()
        coordinator.registerSimulatedGesture(dismissalGestureRecognizer, shouldFinish: true, completionProbe: dismissalCompletionProbe)
        try await driveHalfway(dismissalGestureRecognizer, of: dismissedCoordinator.rootViewController)
        dismissalGestureRecognizer.send(.ended)

        let shownCoordinator = RecordingViewCoordinator()
        shownCoordinator.useFullScreenPresentation()
        let presentationAnimation = ViewControllerAnimation(presentation: makeInteractiveAnimation(), dismissal: nil)
        coordinator.transitionProvider = { .present(shownCoordinator, animation: presentationAnimation) }
        let presentationGestureRecognizer = SimulatedGestureRecognizer()
        let presentationCompletionProbe = CompletionProbe()
        coordinator.registerSimulatedGesture(presentationGestureRecognizer, shouldFinish: true, completionProbe: presentationCompletionProbe)
        XCTAssertEqual(dismissalCompletionProbe.callCount, 0)
        presentationGestureRecognizer.send(.began)
        presentationGestureRecognizer.send(.cancelled)

        try await waitForSingleCompletion(presentationCompletionProbe)
        XCTAssertEqual(dismissalCompletionProbe.callCount, 1)
        XCTAssertEqual(coordinator.reportedRoutes, [.next], "Only the dismissal has finished")
        XCTAssertEqual(shownCoordinator.presentationCallbackCount, 0)
        XCTAssertTrue(coordinator.children.isEmpty)
        XCTAssertNil(coordinator.rootViewController.presentedViewController)
    }

    // MARK: Helpers

    private func makePushFixture(
        animation: InteractiveTransitionAnimation? = nil,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws -> PushFixture {
        let fixture = PushFixture(interactiveAnimation: animation ?? makeInteractiveAnimation())
        try await makeVisibleWindow(rootViewController: fixture.coordinator.rootViewController, file: file, line: line)
        return fixture
    }

    private func makeInteractiveAnimation() -> InteractiveTransitionAnimation {
        InteractiveTransitionAnimation(duration: 0.3, performAnimation: { context in
            UIView.animate(withDuration: 0.3, delay: 0, options: .curveLinear, animations: context.prepareFade()) { _ in
                context.completeTransition(!context.transitionWasCancelled)
            }
        })
    }

    /// Begins the gesture and moves it to the middle, and checks that UIKit's transition follows.
    ///
    /// - Parameter viewController: One that takes part in the transition.
    private func driveHalfway(
        _ gestureRecognizer: SimulatedGestureRecognizer,
        of viewController: UIViewController,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws {
        gestureRecognizer.send(.began)
        try await waitUntil("the transition is interactive", file: file, line: line) {
            viewController.transitionCoordinator?.isInteractive == true
        }
        // UIKit reads the progress only once it has started the interaction.
        try await waitUntil("the transition follows the gesture", file: file, line: line) {
            gestureRecognizer.send(.changed, progress: 0.5)
            return viewController.transitionCoordinator?.percentComplete == 0.5
        }
    }

    /// Waits for the completion, and then a little longer for one too many.
    private func waitForSingleCompletion(
        _ completionProbe: CompletionProbe,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws {
        try await waitUntil("the interactive transition completes", file: file, line: line) { completionProbe.callCount > 0 }
        let isCalledAgain = await becomesTrue(within: 0.5) { completionProbe.callCount > 1 }
        XCTAssertFalse(isCalledAgain, "The completion was called more than once", file: file, line: line)
    }

    private func assertCancelled(_ fixture: PushFixture, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(fixture.coordinator.reportedRoutes, [], file: file, line: line)
        XCTAssertEqual(fixture.shownCoordinator.presentationCallbackCount, 0, file: file, line: line)
        XCTAssertNil(fixture.interactiveAnimation.interactionController, file: file, line: line)
        assertShown(false, in: fixture, file: file, line: line)
    }

    private func assertShown(_ isShown: Bool, in fixture: PushFixture, file: StaticString = #filePath, line: UInt = #line) {
        let shownViewController = fixture.shownCoordinator.rootViewController
        XCTAssertEqual(fixture.coordinator.hasChild(fixture.shownCoordinator), isShown, file: file, line: line)
        XCTAssertEqual(fixture.coordinator.rootViewController.topViewController === shownViewController, isShown, file: file, line: line)
        XCTAssertEqual(shownViewController.viewIfLoaded?.window != nil, isShown, file: file, line: line)
    }

    /// Triggers the fixture's route, with the same animation object but without a gesture.
    private func assertNextPushSucceeds(in fixture: PushFixture, file: StaticString = #filePath, line: UInt = #line) async throws {
        try await waitForCompletion("the push after the gesture", file: file, line: line) { completion in
            fixture.coordinator.trigger(.next, with: .default, completion: completion)
        }
        XCTAssertEqual(fixture.coordinator.reportedRoutes, [.next], file: file, line: line)
        assertShown(true, in: fixture, file: file, line: line)
    }
}

// MARK: - Coordinators

private enum InteractiveTestRoute: Routable {
    case next
}

/// A navigation coordinator whose route pushes another coordinator with an interactive animation.
@MainActor
private final class PushFixture {
    let coordinator = InteractiveNavigationCoordinator(root: UIViewController())
    let shownCoordinator = RecordingViewCoordinator()
    let gestureRecognizer = SimulatedGestureRecognizer()
    let completionProbe = CompletionProbe()
    let interactiveAnimation: InteractiveTransitionAnimation

    init(interactiveAnimation: InteractiveTransitionAnimation) {
        self.interactiveAnimation = interactiveAnimation
        // Retained by the closure: view controllers reference their animation weakly.
        let animation = ViewControllerAnimation(presentation: interactiveAnimation, dismissal: nil)
        coordinator.transitionProvider = { [shownCoordinator] in .push(shownCoordinator, animation: animation) }
    }

    /// Makes the route push another coordinator, with UIKit's animation, before `shownCoordinator`.
    @discardableResult
    func pushAnotherCoordinatorFirst() -> RecordingViewCoordinator {
        let firstCoordinator = RecordingViewCoordinator()
        let makeSecondTransition = coordinator.transitionProvider
        coordinator.transitionProvider = { .multiple(.push(firstCoordinator), makeSecondTransition()) }
        return firstCoordinator
    }

    func registerGesture(shouldFinish: Bool) {
        coordinator.registerSimulatedGesture(gestureRecognizer, shouldFinish: shouldFinish, completionProbe: completionProbe)
    }
}

private final class InteractiveNavigationCoordinator: NavigationCoordinator<InteractiveTestRoute> {
    var transitionProvider: @MainActor () -> NavigationTransition = { .none() }
    private(set) var reportedRoutes: [InteractiveTestRoute] = []

    override func prepareTransition(for route: InteractiveTestRoute) -> NavigationTransition {
        transitionProvider()
    }

    override func completeTransition(for route: InteractiveTestRoute) {
        reportedRoutes.append(route)
    }
}

private final class InteractiveViewCoordinator: ViewCoordinator<InteractiveTestRoute, BasicViewTransition> {
    var transitionProvider: @MainActor () -> BasicViewTransition = { .none() }
    private(set) var reportedRoutes: [InteractiveTestRoute] = []

    init() {
        super.init(rootViewController: UIViewController(), initialRoute: nil)
    }

    override func prepareTransition(for route: InteractiveTestRoute) -> BasicViewTransition {
        transitionProvider()
    }

    override func completeTransition(for route: InteractiveTestRoute) {
        reportedRoutes.append(route)
    }
}

extension ViewCoordinator where Route == InteractiveTestRoute {
    fileprivate func registerSimulatedGesture(
        _ gestureRecognizer: SimulatedGestureRecognizer,
        shouldFinish: Bool,
        completionProbe: CompletionProbe
    ) {
        registerInteractiveTransition(
            for: .next,
            triggeredBy: gestureRecognizer,
            progress: { $0.simulatedProgress },
            shouldFinish: { _ in shouldFinish },
            completion: { completionProbe.recordCall() }
        )
    }
}

extension RecordingViewCoordinator {
    /// On Mac Catalyst a sheet has a window of its own, and UIKit does not cope with cancelling a
    /// custom animation of it. A cancelled dismissal closes that window although the sheet stays
    /// presented, and after a cancelled presentation no later sheet in the scene completes.
    fileprivate func useFullScreenPresentation() {
        rootViewController.modalPresentationStyle = .fullScreen
    }
}

// MARK: - Stand-ins

extension UIViewControllerContextTransitioning {
    /// Adds the entering view, if there is one, and returns the changes that fade it in, or the
    /// leaving view out.
    fileprivate func prepareFade() -> () -> Void {
        if let enteringView = view(forKey: .to), let enteringViewController = viewController(forKey: .to) {
            enteringView.frame = finalFrame(for: enteringViewController)
            enteringView.alpha = 0
            containerView.addSubview(enteringView)
            return { enteringView.alpha = 1 }
        }
        let leavingView = view(forKey: .from)
        return { leavingView?.alpha = 0 }
    }
}

/// A gesture recognizer that sends its actions when the test says so. Like UIKit, it references
/// its targets weakly.
private final class SimulatedGestureRecognizer: UIGestureRecognizer {
    private struct TargetAction {
        weak var target: NSObject?
        let action: Selector
    }

    private var targetActions: [TargetAction] = []
    private var simulatedState = UIGestureRecognizer.State.possible
    private(set) var simulatedProgress: CGFloat = 0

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
        targetActions.removeAll { $0.target === target as AnyObject && $0.action == action }
    }

    func send(_ state: UIGestureRecognizer.State, progress: CGFloat = 0) {
        simulatedState = state
        simulatedProgress = progress
        for targetAction in targetActions {
            _ = targetAction.target?.perform(targetAction.action, with: self)
        }
    }
}
