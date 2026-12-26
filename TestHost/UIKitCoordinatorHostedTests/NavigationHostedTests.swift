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
