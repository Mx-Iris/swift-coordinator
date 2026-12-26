import UIKit
import UIKitCoordinator
import XCTest

@MainActor
final class TabBarHostedTests: HostedTestCase {
    // MARK: Animations

    func testSelectingATabWithAnAnimationCompletesWhenItHasEnded() async throws {
        let eventLog = EventLog()
        let coordinator = try await makeVisibleTabBarCoordinator()
        let animation = ViewControllerAnimation(presentation: RecordingTransitionAnimation(eventLog: eventLog), dismissal: nil)

        coordinator.performTransition(.selectItem(at: 1, animation: animation)) { eventLog.append("completed") }

        try await waitUntil("the transition completes") { eventLog.events.contains("completed") }
        XCTAssertEqual(eventLog.events, ["animation started", "animation ended", "completed"])
        XCTAssertEqual(coordinator.rootViewController.selectedIndex, 1)
    }

    func testSelectingATabWithoutAnimatingCompletesAtOnce() async throws {
        let eventLog = EventLog()
        let coordinator = try await makeVisibleTabBarCoordinator()
        let animation = ViewControllerAnimation(presentation: RecordingTransitionAnimation(eventLog: eventLog), dismissal: nil)

        coordinator.performTransition(.selectItem(at: 1, animation: animation), with: TransitionOptions(animated: false)) {
            eventLog.append("completed")
        }

        XCTAssertEqual(eventLog.events, ["completed"])
        XCTAssertEqual(coordinator.rootViewController.selectedIndex, 1)
        // UIKit might perform the animation later.
        let isAnimated = await becomesTrue(within: 0.5) { eventLog.events.count > 1 }
        XCTAssertFalse(isAnimated)
    }

    func testSelectingAnotherTabDuringAnAnimationWaitsForItsOwn() async throws {
        let eventLog = EventLog()
        let coordinator = try await makeVisibleTabBarCoordinator()
        let firstAnimation = ViewControllerAnimation(presentation: RecordingTransitionAnimation(eventLog: eventLog), dismissal: nil)
        let secondAnimation = ViewControllerAnimation(presentation: RecordingTransitionAnimation(eventLog: eventLog), dismissal: nil)

        coordinator.performTransition(.selectItem(at: 1, animation: firstAnimation)) { eventLog.append("first completed") }
        coordinator.performTransition(.selectItem(at: 0, animation: secondAnimation)) { eventLog.append("second completed") }

        try await waitUntil("both transitions complete") { eventLog.events.filter { $0.hasSuffix("completed") }.count == 2 }
        XCTAssertEqual(eventLog.events.filter { $0 == "animation ended" }.count, 2)
        XCTAssertEqual(eventLog.events.last, "second completed")
        XCTAssertEqual(coordinator.rootViewController.selectedIndex, 0)
    }

    private func makeVisibleTabBarCoordinator() async throws -> TabBarCoordinator<HostedTestRoute> {
        let firstViewController = AppearanceRecordingViewController()
        let coordinator = TabBarCoordinator<HostedTestRoute>(tabs: [firstViewController, UIViewController()])
        try await makeVisibleWindow(rootViewController: coordinator.rootViewController)
        try await waitUntil("the first tab has appeared") { firstViewController.hasAppeared }
        return coordinator
    }

    // MARK: The More tab

    // With a compact width only five tabs fit. UIKit shows the rest behind a More tab.

    func testReplacingTabsKeepsTheNewCoordinatorsBehindTheMoreTabOnly() async throws {
        try await assertReplacingTabsKeepsTheNewCoordinatorsOnly(selectedTabIndex: 0)
    }

    func testReplacingTabsWhileOneBehindTheMoreTabIsShownKeepsTheNewCoordinatorsOnly() async throws {
        try await assertReplacingTabsKeepsTheNewCoordinatorsOnly(selectedTabIndex: 5)
    }

    private func assertReplacingTabsKeepsTheNewCoordinatorsOnly(
        selectedTabIndex: Int,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws {
        let previousTabs = (0 ..< 6).map { makeTab(title: "Previous \($0)") }
        let newTabs = (0 ..< 6).map { makeTab(title: "New \($0)") }
        let coordinator = TabBarCoordinator<HostedTestRoute>(tabs: previousTabs)
        let tabBarController = coordinator.rootViewController
        try await makeVisibleWindow(containing: tabBarController, horizontalSizeClass: .compact, file: file, line: line)
        XCTAssertEqual(tabBarController.tabBar.items?.count, 5, file: file, line: line)
        try await perform(.selectItem(at: selectedTabIndex), on: coordinator, file: file, line: line)
        try await waitUntil("the selected tab is on screen", file: file, line: line) {
            previousTabs[selectedTabIndex].rootViewController.viewIfLoaded?.window != nil
        }

        try await perform(.set(newTabs), on: coordinator, file: file, line: line)
        // A later route prunes too, once UIKit has laid out the tab bar.
        tabBarController.view.layoutIfNeeded()
        try await perform(.selectItem(at: 5), on: coordinator, file: file, line: line)

        XCTAssertEqual(coordinator.children.map(\.tabTitle), newTabs.map(\.tabTitle), file: file, line: line)
        try await waitUntil("the last new tab is on screen", file: file, line: line) {
            newTabs[5].rootViewController.viewIfLoaded?.window != nil
        }
    }

    private func makeTab(title: String) -> RecordingViewCoordinator {
        let tabCoordinator = RecordingViewCoordinator()
        tabCoordinator.rootViewController.tabBarItem = UITabBarItem(title: title, image: nil, selectedImage: nil)
        return tabCoordinator
    }
}

extension CoordinatorNode {
    /// The title of the coordinator's tab.
    fileprivate var tabTitle: String {
        (self as? any ViewPresentable)?.viewController.tabBarItem.title ?? ""
    }
}

/// A short cross-fade that records when it starts and ends.
private final class RecordingTransitionAnimation: NSObject, TransitionAnimation {
    let interactionController: (any PercentDrivenInteractionController)? = nil
    private let eventLog: EventLog

    init(eventLog: EventLog) {
        self.eventLog = eventLog
        super.init()
    }

    func start() {}
    func cleanup() {}

    func transitionDuration(using transitionContext: (any UIViewControllerContextTransitioning)?) -> TimeInterval {
        0.2
    }

    func animateTransition(using transitionContext: any UIViewControllerContextTransitioning) {
        eventLog.append("animation started")
        guard let shownView = transitionContext.view(forKey: .to) else {
            XCTFail("There is no view to show")
            transitionContext.completeTransition(false)
            return
        }
        shownView.frame = transitionContext.containerView.bounds
        shownView.alpha = 0
        transitionContext.containerView.addSubview(shownView)
        UIView.animate(withDuration: transitionDuration(using: transitionContext)) {
            shownView.alpha = 1
        } completion: { _ in
            self.eventLog.append("animation ended")
            transitionContext.completeTransition(!transitionContext.transitionWasCancelled)
        }
    }
}
