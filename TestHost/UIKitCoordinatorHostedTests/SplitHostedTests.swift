import UIKit
import UIKitCoordinator
import XCTest

@MainActor
final class SplitHostedTests: HostedTestCase {
    private let primaryCoordinator = RecordingViewCoordinator()
    private let secondaryCoordinator = RecordingViewCoordinator()

    private func makeSplitCoordinator() -> SplitCoordinator<HostedTestRoute> {
        SplitCoordinator(
            rootViewController: UISplitViewController(style: .doubleColumn),
            primary: primaryCoordinator,
            secondary: secondaryCoordinator
        )
    }

    func testCoordinatorsStayChildrenWhileColumnsAreHiddenAndShown() async throws {
        let coordinator = makeSplitCoordinator()
        try await makeVisibleWindow(containing: coordinator.rootViewController, horizontalSizeClass: .regular)
        XCTAssertFalse(coordinator.rootViewController.isCollapsed)

        for showsPrimary in [false, true, false] {
            try await perform(showsPrimary ? .show(.primary) : .hide(.primary), on: coordinator)
            try await waitUntil("the primary column is \(showsPrimary ? "shown" : "hidden")") {
                (coordinator.rootViewController.displayMode != .secondaryOnly) == showsPrimary
            }
            // Later routes prune too, while the columns move and afterwards.
            let losesAChild = await becomesTrue(within: 0.5) {
                coordinator.performTransition(.none())
                return coordinator.children.count < 2
            }
            XCTAssertFalse(losesAChild, "showsPrimary: \(showsPrimary)")
        }

        try await perform(.show(.secondary), on: coordinator)
        XCTAssertTrue(isSecondaryOnScreen)
        XCTAssertTrue(coordinator.hasChild(primaryCoordinator))
        XCTAssertTrue(coordinator.hasChild(secondaryCoordinator))
    }

    func testShowBringsAColumnToTheFrontWhenCollapsed() async throws {
        let coordinator = makeSplitCoordinator()
        try await makeVisibleWindow(containing: coordinator.rootViewController, horizontalSizeClass: .compact)
        try await waitUntil("the split view controller is collapsed") { coordinator.rootViewController.isCollapsed }

        try await perform(.show(.primary), on: coordinator)
        try await waitUntil("only the primary column is on screen") { isPrimaryOnScreen && !isSecondaryOnScreen }

        try await perform(.show(.secondary), on: coordinator)
        try await waitUntil("only the secondary column is on screen") { isSecondaryOnScreen && !isPrimaryOnScreen }
        XCTAssertTrue(coordinator.hasChild(primaryCoordinator))
        XCTAssertTrue(coordinator.hasChild(secondaryCoordinator))
    }

    func testShowDetailReplacesTheCoordinatorInTheSecondaryColumn() async throws {
        for horizontalSizeClass in [UIUserInterfaceSizeClass.regular, .compact] {
            let primaryCoordinator = RecordingViewCoordinator()
            let previousCoordinator = RecordingViewCoordinator()
            let detailCoordinator = RecordingViewCoordinator()
            let coordinator = SplitCoordinator<HostedTestRoute>(
                rootViewController: UISplitViewController(style: .doubleColumn),
                primary: primaryCoordinator,
                secondary: previousCoordinator
            )
            let splitViewController = coordinator.rootViewController
            try await makeVisibleWindow(containing: splitViewController, horizontalSizeClass: horizontalSizeClass)
            try await waitUntil("the size class has been applied") { splitViewController.isCollapsed == (horizontalSizeClass == .compact) }

            try await perform(.showDetail(detailCoordinator), on: coordinator)
            try await waitUntil("the detail is on screen") { detailCoordinator.rootViewController.viewIfLoaded?.window != nil }
            XCTAssertEqual(detailCoordinator.presentationCallbackCount, 1)
            XCTAssertTrue(splitViewController.viewController(for: .secondary) === detailCoordinator.rootViewController)

            // Off screen the column alone says that the coordinator is still in use.
            try await perform(horizontalSizeClass == .compact ? .show(.primary) : .hide(.primary), on: coordinator)
            let losesTheDetail = await becomesTrue(within: 0.5) {
                coordinator.performTransition(.none())
                return !coordinator.hasChild(detailCoordinator)
            }
            XCTAssertFalse(losesTheDetail, "compact: \(horizontalSizeClass == .compact)")
            XCTAssertFalse(coordinator.hasChild(previousCoordinator), "compact: \(horizontalSizeClass == .compact)")
            XCTAssertTrue(coordinator.hasChild(primaryCoordinator), "compact: \(horizontalSizeClass == .compact)")
            await closeTestWindows()
        }
    }

    /// The navigation controller passes it on to the split view controller around it, which puts it
    /// in a column.
    func testNavigationControllerShownFromInsideAColumnBelongsToItsColumn() async throws {
        let columnCoordinators = (0 ..< 2).map { _ in NavigationCoordinator<HostedTestRoute>(root: UIViewController()) }
        let shownCoordinator = NavigationCoordinator<HostedTestRoute>(root: UIViewController())
        let coordinator = SplitCoordinator<HostedTestRoute>(primary: columnCoordinators[0], secondary: columnCoordinators[1])
        let splitViewController = coordinator.rootViewController
        try await makeVisibleWindow(containing: splitViewController, horizontalSizeClass: .regular)
        XCTAssertFalse(splitViewController.isCollapsed)

        try await perform(.perform(NavigationTransition.show(shownCoordinator), on: columnCoordinators[1].rootViewController), on: coordinator)

        XCTAssertTrue(splitViewController.viewControllers.contains(shownCoordinator.rootViewController))
        let replacedCoordinators = columnCoordinators.filter { !splitViewController.viewControllers.contains($0.rootViewController) }
        XCTAssertEqual(replacedCoordinators.count, 1)
        try await waitUntil("the coordinator that was in the column is no longer a child") {
            coordinator.performTransition(.none())
            return replacedCoordinators.allSatisfy { !coordinator.hasChild($0) }
        }

        // Off screen the column alone says that the coordinator is still in use.
        // `hide(_:)` needs a column style.
        splitViewController.preferredDisplayMode = .secondaryOnly
        let losesACoordinator = await becomesTrue(within: 0.5) {
            coordinator.performTransition(.none())
            return coordinator.children.count < 2
        }
        XCTAssertFalse(losesACoordinator)
        XCTAssertTrue(coordinator.hasChild(shownCoordinator))
    }

    // MARK: Collapsed, without a column style

    // UIKit hands what is to be shown over to the primary view controller, or presents it, and
    // checks neither whether it is on the stack nor whether it is presented already.

    private func makeCollapsedSplitCoordinator(primary: any ViewPresentable) async throws -> SplitCoordinator<HostedTestRoute> {
        let coordinator = SplitCoordinator<HostedTestRoute>(primary: primary, secondary: nil)
        try await makeVisibleWindow(containing: coordinator.rootViewController, horizontalSizeClass: .compact)
        try await waitUntil("the split view controller is collapsed") { coordinator.rootViewController.isCollapsed }
        return coordinator
    }

    func testShowDetailTwiceWhenCollapsedPushesOnce() async throws {
        for detailRootViewController in [UIViewController(), UINavigationController(rootViewController: UIViewController())] {
            let primaryNavigationController = UINavigationController(rootViewController: UIViewController())
            let coordinator = try await makeCollapsedSplitCoordinator(primary: primaryNavigationController)
            let detailCoordinator = RecordingViewCoordinator(rootViewController: detailRootViewController)

            try await perform(.showDetail(detailCoordinator), on: coordinator)
            XCTAssertTrue(primaryNavigationController.topViewController === detailRootViewController)
            try await perform(.showDetail(detailCoordinator), on: coordinator)

            XCTAssertEqual(primaryNavigationController.viewControllers.count, 2)
            XCTAssertEqual(detailCoordinator.presentationCallbackCount, 1)
            XCTAssertTrue(coordinator.hasChild(detailCoordinator))
            await closeTestWindows()
        }
    }

    func testShowDetailTwiceWhenCollapsedWithoutANavigationControllerPresentsOnce() async throws {
        let coordinator = try await makeCollapsedSplitCoordinator(primary: UIViewController())
        try await assertIsPresentedOnce(on: coordinator) { .showDetail($0) }
    }

    func testShowTwiceWhenCollapsedPresentsOnce() async throws {
        let coordinator = try await makeCollapsedSplitCoordinator(primary: UINavigationController(rootViewController: UIViewController()))
        try await assertIsPresentedOnce(on: coordinator) { .show($0) }
    }

    /// The navigation controller passes it on to the split view controller, which presents it. Or
    /// it pushes it, once the split view controller has allowed that.
    func testShowingANavigationControllerInsideACollapsedSplitViewShowsItOnce() async throws {
        for style in [UISplitViewController.Style.unspecified, .doubleColumn] {
            let primaryNavigationCoordinator = NavigationCoordinator<HostedTestRoute>(root: UIViewController())
            let coordinator = SplitCoordinator<HostedTestRoute>(
                rootViewController: style == .unspecified ? UISplitViewController() : UISplitViewController(style: style),
                primary: primaryNavigationCoordinator,
                secondary: nil
            )
            try await makeVisibleWindow(containing: coordinator.rootViewController, horizontalSizeClass: .compact)
            try await waitUntil("the split view controller is collapsed") { coordinator.rootViewController.isCollapsed }
            let shownCoordinator = RecordingViewCoordinator(rootViewController: UINavigationController(rootViewController: UIViewController()))
            var isSettledAtCompletion: Bool?

            primaryNavigationCoordinator.performTransition(.show(shownCoordinator)) {
                isSettledAtCompletion = !shownCoordinator.rootViewController.isBeingPresented
            }
            try await waitUntil("the transition completes") { isSettledAtCompletion != nil }
            XCTAssertEqual(isSettledAtCompletion, true, "style: \(style.rawValue)")
            XCTAssertNotNil(shownCoordinator.rootViewController.viewIfLoaded?.window, "style: \(style.rawValue)")

            try await perform(.show(shownCoordinator), on: primaryNavigationCoordinator)
            XCTAssertEqual(shownCoordinator.presentationCallbackCount, 1, "style: \(style.rawValue)")
            await closeTestWindows()
        }
    }

    private func assertIsPresentedOnce(
        on coordinator: SplitCoordinator<HostedTestRoute>,
        file: StaticString = #filePath,
        line: UInt = #line,
        by makeTransition: (_ shownCoordinator: RecordingViewCoordinator) -> SplitTransition
    ) async throws {
        let shownCoordinator = RecordingViewCoordinator()
        let shownViewController = shownCoordinator.rootViewController
        var isPresentationOverAtCompletion: Bool?

        coordinator.performTransition(makeTransition(shownCoordinator)) {
            isPresentationOverAtCompletion = shownViewController.presentingViewController != nil && !shownViewController.isBeingPresented
        }
        try await waitUntil("the transition completes", file: file, line: line) { isPresentationOverAtCompletion != nil }
        XCTAssertEqual(isPresentationOverAtCompletion, true, file: file, line: line)

        try await perform(makeTransition(shownCoordinator), on: coordinator, file: file, line: line)
        XCTAssertEqual(shownCoordinator.presentationCallbackCount, 1, file: file, line: line)
        XCTAssertTrue(coordinator.hasChild(shownCoordinator), file: file, line: line)
    }

    private var isPrimaryOnScreen: Bool {
        primaryCoordinator.rootViewController.viewIfLoaded?.window != nil
    }

    private var isSecondaryOnScreen: Bool {
        secondaryCoordinator.rootViewController.viewIfLoaded?.window != nil
    }
}
