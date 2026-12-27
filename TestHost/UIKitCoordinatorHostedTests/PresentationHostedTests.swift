import UIKit
import UIKitCoordinator
import XCTest

@MainActor
final class PresentationHostedTests: HostedTestCase {
    // MARK: Presenting and dismissing

    func testAnimatedPresentAndDismissCompleteInOrder() async throws {
        try await assertPresentAndDismissCompleteInOrder(animated: true)
    }

    func testPresentAndDismissWithoutAnimationCompleteInOrder() async throws {
        try await assertPresentAndDismissCompleteInOrder(animated: false)
    }

    private func assertPresentAndDismissCompleteInOrder(
        animated: Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws {
        let options = TransitionOptions(animated: animated)
        let coordinator = RecordingViewCoordinator()
        try await makeVisibleWindow(rootViewController: coordinator.rootViewController, file: file, line: line)
        let presentedCoordinator = RecordingViewCoordinator()
        let eventLog = EventLog()
        presentedCoordinator.onPresented = { eventLog.append("presented") }

        coordinator.performTransition(.present(presentedCoordinator), with: options) { eventLog.append("present completed") }
        try await waitUntil("present completes", file: file, line: line) { eventLog.events.contains("present completed") }
        XCTAssertNotNil(presentedCoordinator.rootViewController.viewIfLoaded?.window, file: file, line: line)

        coordinator.performTransition(.dismiss(), with: options) { eventLog.append("dismiss completed") }
        try await waitUntil("dismiss completes", file: file, line: line) { eventLog.events.contains("dismiss completed") }
        XCTAssertNil(coordinator.rootViewController.presentedViewController, file: file, line: line)
        XCTAssertEqual(eventLog.events, ["presented", "present completed", "dismiss completed"], file: file, line: line)
    }

    // MARK: A child closing itself

    func testChildThatDismissesItselfLeavesItsParent() async throws {
        let coordinator = RecordingViewCoordinator()
        try await makeVisibleWindow(rootViewController: coordinator.rootViewController)
        // Only the parent retains the child, as in an application.
        weak var childCoordinator: RecordingViewCoordinator?
        do {
            let presentedCoordinator = RecordingViewCoordinator()
            childCoordinator = presentedCoordinator
            try await perform(.present(presentedCoordinator), on: coordinator)
        }
        XCTAssertNotNil(childCoordinator)

        try await waitForCompletion("the child's close route") { completion in
            childCoordinator?.trigger(.close, with: .default, completion: completion)
        }

        XCTAssertTrue(coordinator.children.isEmpty)
        XCTAssertNil(coordinator.rootViewController.presentedViewController)
    }

    func testChildInsideAPresentedNavigationControllerDismissesAllOfIt() async throws {
        let coordinator = RecordingViewCoordinator()
        try await makeVisibleWindow(rootViewController: coordinator.rootViewController)
        let childCoordinator = RecordingViewCoordinator()
        let navigationController = UINavigationController(rootViewController: childCoordinator.rootViewController)
        coordinator.addChild(childCoordinator)
        try await perform(.present(navigationController), on: coordinator)

        try await waitForCompletion("the child's close route") { completion in
            childCoordinator.trigger(.close, with: .default, completion: completion)
        }

        XCTAssertNil(coordinator.rootViewController.presentedViewController)
        XCTAssertNil(navigationController.presentingViewController)
    }

    // MARK: Presenting during another transition

    func testPresentDuringAnAnimatedPush() async throws {
        let coordinator = NavigationCoordinator<HostedTestRoute>(root: UIViewController())
        try await makeVisibleWindow(rootViewController: coordinator.rootViewController)
        let pushedCoordinator = RecordingViewCoordinator()
        let presentedCoordinator = RecordingViewCoordinator()
        let pushCompletionProbe = CompletionProbe()
        let presentCompletionProbe = CompletionProbe()

        coordinator.performTransition(.push(pushedCoordinator)) { pushCompletionProbe.recordCall() }
        XCTAssertNotNil(coordinator.rootViewController.transitionCoordinator)
        coordinator.performTransition(.present(presentedCoordinator)) { presentCompletionProbe.recordCall() }

        try await waitUntil("both transitions complete") {
            pushCompletionProbe.callCount > 0 && presentCompletionProbe.callCount > 0
        }
        XCTAssertEqual(pushedCoordinator.presentationCallbackCount, 1)
        XCTAssertEqual(presentedCoordinator.presentationCallbackCount, 1)
        XCTAssertNotNil(presentedCoordinator.rootViewController.viewIfLoaded?.window)
        XCTAssertTrue(coordinator.hasChild(pushedCoordinator))
        XCTAssertTrue(coordinator.hasChild(presentedCoordinator))
    }

    func testPresentRightAfterAnimatedDismiss() async throws {
        try await assertPresentRightAfterDismissIsShown(animated: true)
    }

    func testPresentRightAfterDismissWithoutAnimation() async throws {
        try await assertPresentRightAfterDismissIsShown(animated: false)
    }

    private func assertPresentRightAfterDismissIsShown(
        animated: Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws {
        let options = TransitionOptions(animated: animated)
        let coordinator = RecordingViewCoordinator()
        try await makeVisibleWindow(rootViewController: coordinator.rootViewController, file: file, line: line)
        let firstCoordinator = RecordingViewCoordinator()
        let secondCoordinator = RecordingViewCoordinator()
        try await perform(.present(firstCoordinator), on: coordinator, animated: animated, file: file, line: line)
        let dismissCompletionProbe = CompletionProbe()
        let presentCompletionProbe = CompletionProbe()
        var isShownAtCompletion = false

        coordinator.performTransition(.dismiss(), with: options) { dismissCompletionProbe.recordCall() }
        coordinator.performTransition(.present(secondCoordinator), with: options) {
            isShownAtCompletion = secondCoordinator.rootViewController.viewIfLoaded?.window != nil
            presentCompletionProbe.recordCall()
        }

        try await waitUntil("both transitions complete", file: file, line: line) {
            dismissCompletionProbe.callCount > 0 && presentCompletionProbe.callCount > 0
        }
        XCTAssertTrue(isShownAtCompletion, file: file, line: line)
        XCTAssertEqual(secondCoordinator.presentationCallbackCount, 1, file: file, line: line)
        XCTAssertEqual(coordinator.children.map(ObjectIdentifier.init), [ObjectIdentifier(secondCoordinator)], file: file, line: line)
    }

    func testDismissRightAfterPresentWithoutAnimationCompletesBoth() async throws {
        let options = TransitionOptions(animated: false)
        let coordinator = RecordingViewCoordinator()
        try await makeVisibleWindow(rootViewController: coordinator.rootViewController)
        let presentCompletionProbe = CompletionProbe()
        let dismissCompletionProbe = CompletionProbe()

        coordinator.performTransition(.present(RecordingViewCoordinator()), with: options) { presentCompletionProbe.recordCall() }
        coordinator.performTransition(.dismiss(), with: options) { dismissCompletionProbe.recordCall() }

        try await waitUntil("both transitions complete") {
            presentCompletionProbe.callCount > 0 && dismissCompletionProbe.callCount > 0
        }
        XCTAssertNil(coordinator.rootViewController.presentedViewController)
        XCTAssertTrue(coordinator.children.isEmpty)
    }

    func testDismissingTwiceInARowCompletesBoth() async throws {
        let coordinator = RecordingViewCoordinator()
        try await makeVisibleWindow(rootViewController: coordinator.rootViewController)
        try await perform(.present(RecordingViewCoordinator()), on: coordinator)
        let completionProbe = CompletionProbe()

        coordinator.performTransition(.dismiss()) { completionProbe.recordCall() }
        coordinator.performTransition(.dismiss()) { completionProbe.recordCall() }

        try await waitUntil("both transitions complete") { completionProbe.callCount == 2 }
        XCTAssertNil(coordinator.rootViewController.presentedViewController)
    }

    // MARK: Refused by UIKit

    func testPresentOnRootWhilePresentingLetsTheNextStepRun() async throws {
        let coordinator = RecordingViewCoordinator()
        try await makeVisibleWindow(rootViewController: coordinator.rootViewController)
        let presentedCoordinator = RecordingViewCoordinator()
        let refusedCoordinator = RecordingViewCoordinator()
        try await perform(.present(presentedCoordinator), on: coordinator)
        let eventLog = EventLog()

        try await perform(
            .multiple(.presentOnRoot(refusedCoordinator), .perform { eventLog.append("next step") }),
            on: coordinator
        )

        XCTAssertEqual(eventLog.events, ["next step"])
        XCTAssertEqual(refusedCoordinator.presentationCallbackCount, 0)
        XCTAssertEqual(coordinator.children.map(ObjectIdentifier.init), [ObjectIdentifier(presentedCoordinator)])
    }

    // MARK: Replacing the root

    func testReplacingAPresentingRootClosesItsSheetAndReleasesIt() async throws {
        let newRootCoordinator = RecordingViewCoordinator()
        weak var previousRootViewController: UIViewController?
        weak var sheetViewController: UIViewController?
        let window: UIWindow
        do {
            let previousRootCoordinator = RecordingViewCoordinator()
            window = try await makeVisibleWindow(rootViewController: previousRootCoordinator.rootViewController)
            let sheetCoordinator = RecordingViewCoordinator()
            try await perform(.present(sheetCoordinator), on: previousRootCoordinator)
            previousRootViewController = previousRootCoordinator.rootViewController
            sheetViewController = sheetCoordinator.rootViewController
        }
        XCTAssertNotNil(sheetViewController?.viewIfLoaded?.window)

        newRootCoordinator.setRoot(for: window)
        // Not presented itself, so it is told at once.
        XCTAssertEqual(newRootCoordinator.presentationCallbackCount, 1)

        try await waitUntil("the sheet is off screen") { sheetViewController?.viewIfLoaded?.window == nil }
        try await waitUntil("the previous root is released") { previousRootViewController == nil }
        XCTAssertTrue(newRootCoordinator.rootViewController.viewIfLoaded?.window === window)
    }

    /// A flow that was presented takes over the window, for example after signing in.
    func testMakingWhatThePreviousRootPresentsTheRoot() async throws {
        for style in [UIModalPresentationStyle.fullScreen, .overFullScreen, .pageSheet] {
            for presentsAnotherOne in [false, true] {
                let description = "style \(style.rawValue), presents another one: \(presentsAnotherOne)"
                let previousRootCoordinator = RecordingViewCoordinator()
                let window = try await makeVisibleWindow(rootViewController: previousRootCoordinator.rootViewController)
                let newRootCoordinator = RecordingViewCoordinator()
                newRootCoordinator.rootViewController.modalPresentationStyle = style
                try await perform(.present(newRootCoordinator), on: previousRootCoordinator)
                let upperCoordinator = RecordingViewCoordinator()
                if presentsAnotherOne {
                    upperCoordinator.rootViewController.modalPresentationStyle = .fullScreen
                    try await perform(.present(upperCoordinator), on: newRootCoordinator)
                }

                newRootCoordinator.setRoot(for: window)
                XCTAssertTrue(window.rootViewController === newRootCoordinator.rootViewController, description)
                // Told only once its own presentation has ended.
                XCTAssertEqual(newRootCoordinator.presentationCallbackCount, 1, description)

                // Whatever UIKit still does to end the presentation.
                let isTakenOffScreen = await becomesTrue(within: 1) {
                    newRootCoordinator.rootViewController.presentingViewController == nil
                        && previousRootCoordinator.rootViewController.presentedViewController == nil
                }
                XCTAssertTrue(isTakenOffScreen, "still presented, \(description)")
                try await waitUntil("the new root is told, \(description)") { newRootCoordinator.presentationCallbackCount > 1 }
                XCTAssertTrue(newRootCoordinator.lastPresentationContext === window, description)
                _ = await becomesTrue(within: 0.5) { false }
                XCTAssertEqual(newRootCoordinator.presentationCallbackCount, 2, description)
                let newRootView = try XCTUnwrap(newRootCoordinator.rootViewController.viewIfLoaded, description)
                XCTAssertTrue(window.rootViewController === newRootCoordinator.rootViewController, description)
                XCTAssertTrue(newRootView.window === window, description)
                XCTAssertEqual(newRootView.convert(newRootView.bounds, to: nil), window.bounds, description)
                XCTAssertNil(previousRootCoordinator.rootViewController.viewIfLoaded?.window, description)
                if presentsAnotherOne {
                    XCTAssertNil(upperCoordinator.rootViewController.viewIfLoaded?.window, description)
                }
                await closeTestWindows()
            }
        }
    }
}
