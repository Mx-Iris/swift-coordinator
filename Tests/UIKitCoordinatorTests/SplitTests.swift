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

    @Test("a coordinator that was removed and set again stays a child")
    func coordinatorSetAgainAfterRemovalIsKept() {
        let coordinator = TestSplitCoordinator()
        let childCoordinator = NavigationCoordinator<TestRoute>(root: UIViewController())
        coordinator.performTransition(.set(childCoordinator, for: .secondary))
        coordinator.removeChild(childCoordinator)

        coordinator.performTransition(.set(childCoordinator, for: .secondary))
        coordinator.performTransition(.none())

        #expect(coordinator.children.first === childCoordinator)
    }

    @Test("a coordinator put in a column by a route of another coordinator belongs to the split coordinator")
    func coordinatorSetThroughARouteKeepsItsSubtree() {
        let childCoordinator = NavigationCoordinator<TestRoute>(root: UIViewController())
        let grandchildCoordinator = KeptViewCoordinator()
        childCoordinator.addChild(grandchildCoordinator)
        let coordinator = TestSplitCoordinator { .set(childCoordinator, for: .secondary) }
        let outerCoordinator = TestViewCoordinator()
        outerCoordinator.rootViewController.addChild(coordinator.rootViewController)

        outerCoordinator.performTransition(.route(.next, on: coordinator))
        outerCoordinator.performTransition(.none())

        #expect(outerCoordinator.children.map(ObjectIdentifier.init) == [ObjectIdentifier(coordinator)])
        #expect(childCoordinator.parent === coordinator)
        #expect(childCoordinator.children.first === grandchildCoordinator)
    }

    @Test("showDetail replaces what the secondary column holds", arguments: [UISplitViewController.Style.unspecified, .doubleColumn])
    func showDetailReplacesTheSecondaryCoordinator(style: UISplitViewController.Style) {
        let primaryCoordinator = NavigationCoordinator<TestRoute>(root: UIViewController())
        let firstCoordinator = NavigationCoordinator<TestRoute>(root: UIViewController())
        let secondCoordinator = NavigationCoordinator<TestRoute>(root: UIViewController())
        let coordinator = TestSplitCoordinator(style: style)
        if style == .unspecified {
            coordinator.performTransition(.set([primaryCoordinator, firstCoordinator]))
        } else {
            coordinator.performTransition(.multiple(.set(primaryCoordinator, for: .primary), .set(firstCoordinator, for: .secondary)))
        }

        coordinator.performTransition(.showDetail(secondCoordinator))
        coordinator.performTransition(.none())

        #expect(coordinator.rootViewController.viewControllers.last === secondCoordinator.rootViewController)
        #expect(coordinator.children.map(ObjectIdentifier.init) == [primaryCoordinator, secondCoordinator].map(ObjectIdentifier.init))
    }

    /// UIKit decides which of the two columns `show(_:sender:)` changes.
    @Test("show replaces what the column it changes holds")
    func showReplacesTheCoordinatorInTheColumn() {
        let coordinators = (0 ..< 3).map { _ in NavigationCoordinator<TestRoute>(root: UIViewController()) }
        let coordinator = TestSplitCoordinator(style: .unspecified)
        coordinator.performTransition(.set([coordinators[0], coordinators[1]]))

        coordinator.performTransition(SplitTransition.show(coordinators[2]))
        coordinator.performTransition(.none())

        let viewControllers = coordinator.rootViewController.viewControllers
        #expect(viewControllers.count == 2)
        #expect(viewControllers.contains(coordinators[2].rootViewController))
        let shownCoordinators = coordinators.filter { viewControllers.contains($0.rootViewController) }
        #expect(coordinator.children.map(ObjectIdentifier.init) == shownCoordinators.map(ObjectIdentifier.init))
    }

    /// The navigation controller passes it on to the split view controller around it.
    @Test("a navigation controller shown from inside a column belongs to the column it is put in")
    func navigationControllerShownFromAColumnIsHeld() {
        let columnCoordinators = (0 ..< 2).map { _ in NavigationCoordinator<TestRoute>(root: UIViewController()) }
        let shownCoordinator = NavigationCoordinator<TestRoute>(root: UIViewController())
        let coordinator = TestSplitCoordinator(style: .unspecified)
        coordinator.performTransition(.set(columnCoordinators))
        // Outside both, so that it stays whichever column UIKit replaces.
        let hostCoordinator = KeptViewCoordinator()
        coordinator.addChild(hostCoordinator)

        hostCoordinator.performTransition(.perform(NavigationTransition.show(shownCoordinator), on: columnCoordinators[0].rootViewController))
        hostCoordinator.performTransition(.none())
        coordinator.performTransition(.none())

        let viewControllers = coordinator.rootViewController.viewControllers
        #expect(viewControllers.contains(shownCoordinator.rootViewController))
        #expect(shownCoordinator.parent === hostCoordinator)
        let remainingCoordinators = columnCoordinators.filter { viewControllers.contains($0.rootViewController) }
        #expect(remainingCoordinators.count == 1)
        #expect(columnCoordinators.filter { $0.parent === coordinator }.map(ObjectIdentifier.init) == remainingCoordinators.map(ObjectIdentifier.init))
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
    private let transitionProvider: @MainActor () -> SplitTransition

    init(style: UISplitViewController.Style = .doubleColumn, transitionProvider: @escaping @MainActor () -> SplitTransition = { .none() }) {
        self.transitionProvider = transitionProvider
        let rootViewController = style == .unspecified ? UISplitViewController() : UISplitViewController(style: style)
        super.init(rootViewController: rootViewController, initialRoute: nil)
    }

    override func prepareTransition(for route: TestRoute) -> SplitTransition {
        transitionProvider()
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
