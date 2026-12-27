import UIKit
import UIKitCoordinator
import XCTest

@MainActor
final class NavigationHostedTests: HostedTestCase {
    func testAnimatedPushCompletesAfterItsAnimation() async throws {
        let coordinator = NavigationCoordinator<HostedTestRoute>(root: UIViewController())
        try await makeVisibleWindow(rootViewController: coordinator.rootViewController)
        let pushedCoordinator = RecordingViewCoordinator()
        var completionTime: TimeInterval?

        let startTime = ProcessInfo.processInfo.systemUptime
        coordinator.performTransition(.push(pushedCoordinator)) {
            completionTime = ProcessInfo.processInfo.systemUptime
        }
        let animationDuration = try XCTUnwrap(coordinator.rootViewController.transitionCoordinator).transitionDuration
        XCTAssertGreaterThan(animationDuration, 0)

        try await waitUntil("the push completes") { completionTime != nil }
        // UIKit's animation ends within a frame or two of the duration it states.
        XCTAssertGreaterThan(try XCTUnwrap(completionTime) - startTime, animationDuration * 0.9)
        XCTAssertNotNil(pushedCoordinator.rootViewController.viewIfLoaded?.window)
        XCTAssertEqual(pushedCoordinator.presentationCallbackCount, 1)
    }

    func testTwoAnimatedPushesInAChainBothEndUpOnTheStack() async throws {
        let bottomViewController = UIViewController()
        let coordinator = NavigationCoordinator<HostedTestRoute>(root: bottomViewController)
        try await makeVisibleWindow(rootViewController: coordinator.rootViewController)
        let firstCoordinator = RecordingViewCoordinator()
        let secondCoordinator = RecordingViewCoordinator()

        try await perform(.multiple(.push(firstCoordinator), .push(secondCoordinator)), on: coordinator)

        XCTAssertEqual(coordinator.rootViewController.viewControllers, [
            bottomViewController,
            firstCoordinator.rootViewController,
            secondCoordinator.rootViewController,
        ])
        XCTAssertEqual(coordinator.children.count, 2)
    }

    /// Before its first layout, a navigation controller has nothing to animate from.
    func testAnimatedPushInAWindowThatHasNotBeenLaidOut() async throws {
        let coordinator = NavigationCoordinator<HostedTestRoute>(root: UIViewController())
        let window = try await makeWindow()
        let pushedCoordinator = RecordingViewCoordinator()

        window.rootViewController = coordinator.rootViewController
        window.makeKeyAndVisible()
        try await perform(.push(pushedCoordinator), on: coordinator)

        XCTAssertEqual(pushedCoordinator.presentationCallbackCount, 1)
        XCTAssertTrue(coordinator.hasChild(pushedCoordinator))
        XCTAssertTrue(coordinator.rootViewController.topViewController === pushedCoordinator.rootViewController)
    }

    // MARK: During a push that UIKit cannot preempt

    // UIKit performs a push with a custom animation to its end, and puts off every change of the
    // stack until then, also one without animation.

    func testPushWithoutAnimationDuringACustomPush() async throws {
        try await assertChangeDuringACustomPushIsMade(animated: false) { _, _, shownCoordinator in .push(shownCoordinator) }
    }

    func testAnimatedPushDuringACustomPush() async throws {
        try await assertChangeDuringACustomPushIsMade(animated: true) { _, _, shownCoordinator in .push(shownCoordinator) }
    }

    func testSetWithoutAnimationDuringACustomPush() async throws {
        try await assertChangeDuringACustomPushIsMade(animated: false) { bottomViewController, _, shownCoordinator in
            .set([bottomViewController, shownCoordinator])
        }
    }

    func testAnimatedSetDuringACustomPush() async throws {
        try await assertChangeDuringACustomPushIsMade(animated: true) { bottomViewController, _, shownCoordinator in
            .set([bottomViewController, shownCoordinator])
        }
    }

    func testShowWithoutAnimationDuringACustomPush() async throws {
        try await assertChangeDuringACustomPushIsMade(animated: false) { _, _, shownCoordinator in .show(shownCoordinator) }
    }

    func testAnimatedShowDuringACustomPush() async throws {
        try await assertChangeDuringACustomPushIsMade(animated: true) { _, _, shownCoordinator in .show(shownCoordinator) }
    }

    /// Starts a push with a custom animation, and performs `makeTransition`'s transition, which
    /// shows the given coordinator on top, before that has ended.
    private func assertChangeDuringACustomPushIsMade(
        animated: Bool,
        file: StaticString = #filePath,
        line: UInt = #line,
        by makeTransition: (_ bottomViewController: UIViewController, _ pushedCoordinator: RecordingViewCoordinator, _ shownCoordinator: RecordingViewCoordinator) -> NavigationTransition
    ) async throws {
        let bottomViewController = UIViewController()
        let coordinator = NavigationCoordinator<HostedTestRoute>(root: bottomViewController)
        let navigationController = coordinator.rootViewController
        try await makeVisibleWindow(rootViewController: navigationController, file: file, line: line)
        let pushedCoordinator = RecordingViewCoordinator()
        let shownCoordinator = RecordingViewCoordinator()
        let animation = makeCustomAnimation()
        let eventLog = EventLog()
        shownCoordinator.onPresented = { eventLog.append("presented") }
        var isShownAtCompletion = false
        var isAnimatingAtCompletion = true

        coordinator.performTransition(.push(pushedCoordinator, animation: animation)) { eventLog.append("push completed") }
        XCTAssertNotNil(navigationController.transitionCoordinator, file: file, line: line)
        coordinator.performTransition(
            makeTransition(bottomViewController, pushedCoordinator, shownCoordinator),
            with: TransitionOptions(animated: animated)
        ) {
            isShownAtCompletion = navigationController.topViewController === shownCoordinator.rootViewController
            isAnimatingAtCompletion = navigationController.transitionCoordinator != nil
            eventLog.append("change completed")
        }

        try await waitUntil("both transitions complete", file: file, line: line) { eventLog.events.count >= 3 }
        XCTAssertEqual(eventLog.events, ["push completed", "presented", "change completed"], file: file, line: line)
        XCTAssertTrue(isShownAtCompletion, file: file, line: line)
        if animated {
            XCTAssertFalse(isAnimatingAtCompletion, "Completed before its own animation had ended", file: file, line: line)
        }
        try await waitUntil("the shown view is in the window", file: file, line: line) {
            shownCoordinator.rootViewController.viewIfLoaded?.window != nil
        }
        XCTAssertTrue(navigationController.topViewController === shownCoordinator.rootViewController, file: file, line: line)
        XCTAssertTrue(coordinator.hasChild(shownCoordinator), file: file, line: line)
        withExtendedLifetime(animation) {}
    }

    func testPopWithoutAnimationDuringACustomPush() async throws {
        try await assertPopDuringACustomPushIsMade(animated: false)
    }

    func testAnimatedPopDuringACustomPush() async throws {
        try await assertPopDuringACustomPushIsMade(animated: true)
    }

    private func assertPopDuringACustomPushIsMade(animated: Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
        let bottomViewController = UIViewController()
        let coordinator = NavigationCoordinator<HostedTestRoute>(root: bottomViewController)
        let navigationController = coordinator.rootViewController
        try await makeVisibleWindow(rootViewController: navigationController, file: file, line: line)
        let pushedCoordinator = RecordingViewCoordinator()
        let animation = makeCustomAnimation()
        var stackAtCompletion: [UIViewController]?

        coordinator.performTransition(.push(pushedCoordinator, animation: animation))
        coordinator.performTransition(.pop(), with: TransitionOptions(animated: animated)) {
            stackAtCompletion = navigationController.viewControllers
        }

        try await waitUntil("the pop completes", file: file, line: line) { stackAtCompletion != nil }
        XCTAssertEqual(stackAtCompletion, [bottomViewController], file: file, line: line)
        // Without animation UIKit removes the view only in the next layout pass, and reports it.
        try await waitUntil("the popped coordinator is pruned", file: file, line: line) { coordinator.children.isEmpty }
        withExtendedLifetime(animation) {}
    }

    /// What is on top when `.pop()` is performed is not what is on top when UIKit pops.
    func testPopAfterAPostponedPushPopsWhatWasPushed() async throws {
        let bottomViewController = UIViewController()
        let coordinator = NavigationCoordinator<HostedTestRoute>(root: bottomViewController)
        let navigationController = coordinator.rootViewController
        try await makeVisibleWindow(rootViewController: navigationController)
        let firstCoordinator = RecordingViewCoordinator()
        let secondCoordinator = RecordingViewCoordinator()
        let pushAnimation = makeCustomAnimation()
        var popAnimationCount = 0
        let popAnimation = makeCustomAnimation(hasDismissal: true) { popAnimationCount += 1 }
        let eventLog = EventLog()
        var stackAtCompletion: [UIViewController]?

        coordinator.performTransition(.push(firstCoordinator, animation: pushAnimation)) { eventLog.append("first push") }
        coordinator.performTransition(.push(secondCoordinator)) { eventLog.append("second push") }
        coordinator.performTransition(.pop(animation: popAnimation)) {
            stackAtCompletion = navigationController.viewControllers
            eventLog.append("pop")
        }

        try await waitUntil("all transitions complete") { eventLog.events.count == 3 }
        XCTAssertEqual(eventLog.events, ["first push", "second push", "pop"])
        XCTAssertEqual(stackAtCompletion, [bottomViewController, firstCoordinator.rootViewController])
        XCTAssertEqual(popAnimationCount, 1)
        XCTAssertTrue(firstCoordinator.rootViewController.transitioningDelegate === pushAnimation, "The animation was set on the wrong page")
        XCTAssertTrue(coordinator.hasChild(firstCoordinator))
        withExtendedLifetime((pushAnimation, popAnimation)) {}
    }

    func testTwoAnimatedPopsDuringACustomPushEachPopAPage() async throws {
        let viewControllers = [UIViewController(), UIViewController()]
        let coordinator = NavigationCoordinator<HostedTestRoute>(root: viewControllers[0])
        let navigationController = coordinator.rootViewController
        coordinator.performTransition(.push(viewControllers[1]))
        try await makeVisibleWindow(rootViewController: navigationController)
        let animation = makeCustomAnimation()
        var stacksAtCompletion: [[UIViewController]] = []
        var isAnimatingAtSecondCompletion: Bool?

        coordinator.performTransition(.push(RecordingViewCoordinator(), animation: animation))
        coordinator.performTransition(.pop()) { stacksAtCompletion.append(navigationController.viewControllers) }
        coordinator.performTransition(.pop()) {
            stacksAtCompletion.append(navigationController.viewControllers)
            isAnimatingAtSecondCompletion = navigationController.transitionCoordinator != nil
        }

        try await waitUntil("both pops complete") { stacksAtCompletion.count == 2 }
        XCTAssertEqual(stacksAtCompletion.last, [viewControllers[0]])
        XCTAssertEqual(isAnimatingAtSecondCompletion, false, "Completed before its own animation had ended")
        withExtendedLifetime(animation) {}
    }

    /// Changes wait for each other only when UIKit has put one off.
    func testPopDuringASystemPushIsPerformedAtOnce() async throws {
        let bottomViewController = UIViewController()
        let navigationController = PopRecordingNavigationController()
        let coordinator = NavigationCoordinator<HostedTestRoute>(rootViewController: navigationController, root: bottomViewController)
        try await makeVisibleWindow(rootViewController: navigationController)
        let completionProbe = CompletionProbe()

        coordinator.performTransition(.push(RecordingViewCoordinator())) { completionProbe.recordCall() }
        coordinator.performTransition(.pop()) { completionProbe.recordCall() }
        XCTAssertEqual(navigationController.popCallCount, 1)

        try await waitUntil("both transitions complete") { completionProbe.callCount == 2 }
        XCTAssertEqual(coordinator.rootViewController.viewControllers, [bottomViewController])
    }

    // MARK: Showing a navigation controller

    /// A navigation controller does not push another one. With no container around it that takes
    /// it, UIKit presents it, and tells nobody when that has ended.
    func testShowingANavigationControllerWithoutAnotherContainerPresentsIt() async throws {
        let coordinator = NavigationCoordinator<HostedTestRoute>(root: UIViewController())
        try await makeVisibleWindow(rootViewController: coordinator.rootViewController)
        let shownNavigationController = UINavigationController(rootViewController: UIViewController())
        let shownCoordinator = RecordingViewCoordinator(rootViewController: shownNavigationController)
        var isPresentationOverAtCompletion: Bool?

        coordinator.performTransition(.show(shownCoordinator)) {
            isPresentationOverAtCompletion = shownNavigationController.presentingViewController != nil && !shownNavigationController.isBeingPresented
        }

        try await waitUntil("the transition completes") { isPresentationOverAtCompletion != nil }
        XCTAssertEqual(isPresentationOverAtCompletion, true)
        XCTAssertEqual(shownCoordinator.presentationCallbackCount, 1)
        // UIKit raises an exception for presenting it again.
        try await perform(.show(shownCoordinator), on: coordinator)
        XCTAssertEqual(shownCoordinator.presentationCallbackCount, 1)
    }

    func testSeveralChangesDuringACustomPushAreMadeInOrder() async throws {
        let bottomViewController = UIViewController()
        let coordinator = NavigationCoordinator<HostedTestRoute>(root: bottomViewController)
        let navigationController = coordinator.rootViewController
        try await makeVisibleWindow(rootViewController: navigationController)
        var animationCount = 0
        let animation = makeCustomAnimation { animationCount += 1 }
        let coordinators = (0 ..< 4).map { _ in RecordingViewCoordinator() }
        let eventLog = EventLog()

        coordinator.performTransition(.push(coordinators[0], animation: animation)) { eventLog.append("0") }
        coordinator.performTransition(.push(coordinators[1]), with: TransitionOptions(animated: false)) { eventLog.append("1") }
        coordinator.performTransition(.push(coordinators[2], animation: animation)) { eventLog.append("2") }
        coordinator.performTransition(.push(coordinators[3])) { eventLog.append("3") }

        try await waitUntil("all transitions complete") { eventLog.events.count >= 4 }
        XCTAssertEqual(eventLog.events, ["0", "1", "2", "3"])
        XCTAssertEqual(navigationController.viewControllers, [bottomViewController] + coordinators.map(\.rootViewController))
        XCTAssertEqual(coordinators.map(\.presentationCallbackCount), [1, 1, 1, 1])
        XCTAssertEqual(coordinator.children.count, 4)
        XCTAssertEqual(animationCount, 2, "Two of the pushes have a custom animation")
        withExtendedLifetime(animation) {}
    }

    /// UIKit preempts its own animation instead.
    func testPushDuringASystemPush() async throws {
        for animated in [false, true] {
            let coordinator = NavigationCoordinator<HostedTestRoute>(root: UIViewController())
            try await makeVisibleWindow(rootViewController: coordinator.rootViewController)
            let firstCoordinator = RecordingViewCoordinator()
            let secondCoordinator = RecordingViewCoordinator()
            let completionProbe = CompletionProbe()

            coordinator.performTransition(.push(firstCoordinator)) { completionProbe.recordCall() }
            coordinator.performTransition(.push(secondCoordinator), with: TransitionOptions(animated: animated)) { completionProbe.recordCall() }

            try await waitUntil("both pushes complete, animated: \(animated)") { completionProbe.callCount == 2 }
            XCTAssertTrue(coordinator.rootViewController.topViewController === secondCoordinator.rootViewController, "animated: \(animated)")
            XCTAssertEqual([firstCoordinator, secondCoordinator].map(\.presentationCallbackCount), [1, 1], "animated: \(animated)")
            XCTAssertEqual(coordinator.children.count, 2, "animated: \(animated)")
        }
    }

    /// UIKit may refuse a change while the navigation controller is being presented, or make it.
    /// The transition completes in both cases, and the callback tells which one it was.
    func testPushDuringThePresentationOfTheNavigationController() async throws {
        for style in [UIModalPresentationStyle.fullScreen, .overFullScreen, .currentContext, .overCurrentContext] {
            for animated in [false, true] {
                let presentingViewController = UIViewController()
                try await makeVisibleWindow(rootViewController: presentingViewController)
                let coordinator = NavigationCoordinator<HostedTestRoute>(root: UIViewController())
                coordinator.rootViewController.modalPresentationStyle = style
                let pushedCoordinator = RecordingViewCoordinator()
                let presentationProbe = CompletionProbe()
                presentingViewController.present(coordinator.rootViewController, animated: true) { presentationProbe.recordCall() }

                try await perform(.push(pushedCoordinator), on: coordinator, animated: animated)

                let isShown = coordinator.rootViewController.topViewController === pushedCoordinator.rootViewController
                XCTAssertEqual(pushedCoordinator.presentationCallbackCount, isShown ? 1 : 0, "\(style.rawValue), animated: \(animated)")
                XCTAssertEqual(coordinator.hasChild(pushedCoordinator), isShown, "\(style.rawValue), animated: \(animated)")
                try await waitUntil("the presentation ends") { presentationProbe.callCount == 1 }
                await closeTestWindows()
            }
        }
    }

    // MARK: UIKit's pop gestures

    /// While the delegate implements the method that provides animations, UIKit refuses its own
    /// pop gestures, whatever that returns. This checks UIKit's decision, not the gesture: Mac
    /// Catalyst has no gesture to swipe back with.
    func testSystemPopGesturesAreAllowedUnlessACustomAnimationIsInvolved() async throws {
        let coordinator = NavigationCoordinator<HostedTestRoute>(root: UIViewController())
        let navigationController = coordinator.rootViewController
        try await makeVisibleWindow(rootViewController: navigationController)
        var animationCount = 0
        let animation = makeCustomAnimation(hasDismissal: true) { animationCount += 1 }

        try await perform(.push(RecordingViewCoordinator()), on: coordinator)
        XCTAssertFalse(claimsAnimationMethod(coordinator))
        XCTAssertNotEqual(allowsSystemPopGestures(navigationController), false)

        try await perform(.push(RecordingViewCoordinator(), animation: animation), on: coordinator)
        XCTAssertEqual(animationCount, 1)
        XCTAssertTrue(claimsAnimationMethod(coordinator), "The dismissal animation is needed for the back button")

        // What the back button does.
        navigationController.popViewController(animated: true)
        try await waitUntil("the pop has ended") { navigationController.transitionCoordinator == nil && !self.claimsAnimationMethod(coordinator) }
        XCTAssertEqual(animationCount, 2)
        XCTAssertNotEqual(allowsSystemPopGestures(navigationController), false)
        withExtendedLifetime(animation) {}
    }

    private func claimsAnimationMethod<Route: Routable>(_ coordinator: NavigationCoordinator<Route>) -> Bool {
        coordinator.animationDelegate.responds(to: #selector((any UINavigationControllerDelegate).navigationController(_:animationControllerFor:from:to:)))
    }

    /// `nil` when UIKit no longer has the method that decides it.
    private func allowsSystemPopGestures(_ navigationController: UINavigationController) -> Bool? {
        let key = "_shouldUseBuiltinInteractionController"
        guard navigationController.responds(to: Selector((key))) else { return nil }
        return navigationController.value(forKey: key) as? Bool
    }

    /// A fade.
    private func makeCustomAnimation(hasDismissal: Bool = false, onStart: @escaping @MainActor () -> Void = {}) -> ViewControllerAnimation {
        func makeAnimation() -> StaticTransitionAnimation {
            StaticTransitionAnimation(duration: 0.3) { context in
                onStart()
                guard let enteringView = context.view(forKey: .to) else {
                    context.completeTransition(false)
                    return
                }
                enteringView.frame = context.containerView.bounds
                enteringView.alpha = 0
                context.containerView.addSubview(enteringView)
                UIView.animate(withDuration: 0.3) {
                    enteringView.alpha = 1
                } completion: { _ in
                    context.completeTransition(!context.transitionWasCancelled)
                }
            }
        }
        return ViewControllerAnimation(presentation: makeAnimation(), dismissal: hasDismissal ? makeAnimation() : nil)
    }

    // MARK: Pruning

    /// The back button pops without a transition, so only `didShow` tells the coordinator.
    func testCoordinatorPoppedWithoutATransitionIsPruned() async throws {
        let coordinator = NavigationCoordinator<HostedTestRoute>(root: UIViewController())
        try await makeVisibleWindow(rootViewController: coordinator.rootViewController)
        let pushedCoordinator = RecordingViewCoordinator()
        try await perform(.push(pushedCoordinator), on: coordinator)
        XCTAssertTrue(coordinator.hasChild(pushedCoordinator))
        let navigationDelegate = NavigationDelegateRecorder()
        coordinator.delegate = navigationDelegate

        coordinator.rootViewController.popViewController(animated: true)

        try await waitUntil("didShow is reported") { !navigationDelegate.shownViewControllers.isEmpty }
        XCTAssertFalse(coordinator.hasChild(pushedCoordinator))
    }
}

private final class PopRecordingNavigationController: UINavigationController {
    private(set) var popCallCount = 0

    override func popViewController(animated: Bool) -> UIViewController? {
        popCallCount += 1
        return super.popViewController(animated: animated)
    }
}
