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

    private var isPrimaryOnScreen: Bool {
        primaryCoordinator.rootViewController.viewIfLoaded?.window != nil
    }

    private var isSecondaryOnScreen: Bool {
        secondaryCoordinator.rootViewController.viewIfLoaded?.window != nil
    }
}
