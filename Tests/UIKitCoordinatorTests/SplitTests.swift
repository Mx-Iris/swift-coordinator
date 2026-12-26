#if canImport(UIKit)

import Testing
import UIKit
import UIKitCoordinator

@MainActor
@Suite("Split view")
struct SplitTests {
    // MARK: Transitions

    @Test("set puts a presentable in its column, delivers the presentation callback and completes at once")
    func setFillsAColumn() {
        let splitViewController = UISplitViewController(style: .doubleColumn)
        let primaryViewController = UINavigationController()
        let secondaryViewController = PresentationRecordingViewController()
        var completionCount = 0

        SplitTransition.multiple(.set(primaryViewController, for: .primary), .set(secondaryViewController, for: .secondary))
            .perform(on: splitViewController, with: .default) { completionCount += 1 }

        #expect(splitViewController.viewController(for: .primary) === primaryViewController)
        #expect(splitViewController.viewController(for: .secondary) === secondaryViewController)
        #expect(secondaryViewController.presentationCallbackCount == 1)
        #expect(secondaryViewController.lastPresentationContext as? UIViewController === splitViewController)
        #expect(completionCount == 1)
    }

    @Test("set with nil empties the column")
    func setNilEmptiesAColumn() {
        let splitViewController = UISplitViewController(style: .doubleColumn)
        splitViewController.setViewController(UINavigationController(), for: .secondary)
        var completionCount = 0

        SplitTransition.set(nil, for: .secondary).perform(on: splitViewController, with: .default) { completionCount += 1 }

        #expect(splitViewController.viewController(for: .secondary) == nil)
        #expect(completionCount == 1)
    }

    @Test("show and hide with a column call the split view controller's methods of that name")
    func showAndHideTakeAColumn() {
        let splitViewController = RecordingSplitViewController(style: .doubleColumn)
        var completionCount = 0

        // `.show(_:)` also takes a presentable; the argument's type decides.
        SplitTransition.show(.primary).perform(on: splitViewController, with: .default) { completionCount += 1 }
        SplitTransition.hide(.primary).perform(on: splitViewController, with: TransitionOptions(animated: false)) { completionCount += 1 }

        #expect(splitViewController.shownColumns == [.primary])
        #expect(splitViewController.hiddenColumns == [.primary])
        #expect(splitViewController.animationsEnabledValues == [true, false])
        #expect(completionCount == 2)
    }

    // MARK: Children

    @Test("a coordinator in a column stays a child until the column is set again")
    func coordinatorInAColumnIsKept() {
        let coordinator = TestSplitCoordinator()
        let childCoordinator = NavigationCoordinator<TestRoute>(root: UIViewController())
        coordinator.performTransition(.set(childCoordinator, for: .secondary))

        // Not laid out, so nothing about its view controller says that it is still in use.
        coordinator.performTransition(.none())
        childCoordinator.performTransition(.push(UIViewController()))
        #expect(coordinator.children.first === childCoordinator)

        coordinator.performTransition(.set(UINavigationController(), for: .secondary))
        #expect(coordinator.children.isEmpty)
        #expect(childCoordinator.parent == nil)
    }

    @Test("setting a column to the coordinator it already shows keeps the coordinator")
    func settingTheSameCoordinatorAgainKeepsIt() {
        let coordinator = TestSplitCoordinator()
        let childCoordinator = NavigationCoordinator<TestRoute>(root: UIViewController())

        coordinator.performTransition(.set(childCoordinator, for: .primary))
        coordinator.performTransition(.set(childCoordinator, for: .primary))
        coordinator.performTransition(.none())
        #expect(coordinator.children.first === childCoordinator)

        coordinator.performTransition(.set(nil, for: .primary))
        #expect(coordinator.children.isEmpty)
    }

    // MARK: Coordinator

    @Test("the presentables initializer fills the columns of a triple-column split view")
    func initializerFillsColumns() {
        let primaryViewController = UINavigationController()
        let supplementaryViewController = UINavigationController()
        let secondaryViewController = UINavigationController()

        let coordinator = SplitCoordinator<TestRoute>(
            rootViewController: UISplitViewController(style: .tripleColumn),
            primary: primaryViewController,
            secondary: secondaryViewController,
            supplementary: supplementaryViewController
        )

        #expect(coordinator.rootViewController.viewController(for: .primary) === primaryViewController)
        #expect(coordinator.rootViewController.viewController(for: .supplementary) === supplementaryViewController)
        #expect(coordinator.rootViewController.viewController(for: .secondary) === secondaryViewController)
    }

    @Test("without a column style, the presentables initializer sets the view controllers")
    func initializerSetsViewControllers() {
        let primaryViewController = UINavigationController()
        let secondaryViewController = UINavigationController()

        let coordinator = SplitCoordinator<TestRoute>(primary: primaryViewController, secondary: secondaryViewController)

        #expect(coordinator.rootViewController.viewControllers == [primaryViewController, secondaryViewController])
    }
}

// MARK: - Stand-ins

@MainActor
private final class TestSplitCoordinator: SplitCoordinator<TestRoute> {
    init() {
        super.init(rootViewController: UISplitViewController(style: .doubleColumn), initialRoute: nil)
    }

    override func prepareTransition(for route: TestRoute) -> SplitTransition {
        .none()
    }
}

private final class RecordingSplitViewController: UISplitViewController {
    private(set) var shownColumns: [UISplitViewController.Column] = []
    private(set) var hiddenColumns: [UISplitViewController.Column] = []
    private(set) var animationsEnabledValues: [Bool] = []

    override func show(_ column: UISplitViewController.Column) {
        shownColumns.append(column)
        animationsEnabledValues.append(UIView.areAnimationsEnabled)
    }

    override func hide(_ column: UISplitViewController.Column) {
        hiddenColumns.append(column)
        animationsEnabledValues.append(UIView.areAnimationsEnabled)
    }
}

#endif
