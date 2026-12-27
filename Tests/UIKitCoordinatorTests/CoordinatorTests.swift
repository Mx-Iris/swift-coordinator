#if canImport(UIKit)

import Testing
import UIKit
import UIKitCoordinator

@MainActor
@Suite("View coordinator")
struct ViewCoordinatorTests {
    // MARK: Initial route

    @Test("the initial route is performed, without animation, before the initializer returns")
    func initialRouteRunsInTheInitializer() {
        var animatedValues: [Bool] = []
        let coordinator = TestViewCoordinator(initialRoute: .initial) { _ in
            BasicViewTransition { context, completion in
                animatedValues.append(context.options.animated)
                completion()
            }
        }

        #expect(animatedValues == [false])
        #expect(coordinator.children.isEmpty)
    }

    @Test("an initial transition is performed, without animation, before the initializer returns")
    func initialTransitionRunsInTheInitializer() {
        let rootViewController = UIViewController()
        var animatedValues: [Bool] = []
        var targetedViewController: UIViewController?
        let initialTransition = BasicViewTransition { context, completion in
            animatedValues.append(context.options.animated)
            targetedViewController = context.viewController
            completion()
        }

        _ = ViewCoordinator<TestRoute, BasicViewTransition>(rootViewController: rootViewController, initialTransition: initialTransition)

        #expect(animatedValues == [false])
        #expect(targetedViewController === rootViewController)
    }

    @Test("the initial route is reported once its transition has completed")
    func initialRouteIsReportedAfterItsTransition() {
        let driver = ManualTransitionDriver()
        let coordinator = TestViewCoordinator(initialRoute: .initial) { _ in driver.makeTransition() }
        var completedRoutes: [TestRoute] = []
        _ = coordinator.addCompletedRouteObserver { completedRoutes.append($0) }
        #expect(completedRoutes.isEmpty)

        driver.finish()

        #expect(completedRoutes == [.initial])
    }

    // MARK: Triggering

    @Test("a triggered route runs with the given options, then calls the caller's completion")
    func triggerRunsTheTransition() {
        var animatedValues: [Bool] = []
        let coordinator = TestViewCoordinator { _ in
            BasicViewTransition { context, completion in
                animatedValues.append(context.options.animated)
                completion()
            }
        }
        var completionCount = 0

        coordinator.trigger(.next, with: TransitionOptions(animated: false)) { completionCount += 1 }
        coordinator.trigger(.next) { completionCount += 1 }

        #expect(animatedValues == [false, true])
        #expect(completionCount == 2)
    }

    @Test("a finished route reaches the hook, then the observers, even when the hook skips super")
    func finishedRouteReachesHookThenObservers() {
        let coordinator = HookRecordingViewCoordinator()
        var events: [String] = []
        coordinator.onHook = { events.append("hook \($0)") }
        _ = coordinator.addCompletedRouteObserver { events.append("observer \($0)") }

        coordinator.trigger(.next) { events.append("caller") }

        #expect(events == ["caller", "hook next", "observer next"])
    }

    @Test("completedRoutes yields each finished route in order")
    func completedRoutesYieldsInOrder() async {
        let coordinator = TestViewCoordinator()
        let completedRoutes = coordinator.completedRoutes()

        coordinator.trigger(.next)
        coordinator.trigger(.initial)

        var receivedRoutes: [TestRoute] = []
        for await route in completedRoutes {
            receivedRoutes.append(route)
            if receivedRoutes.count == 2 { break }
        }
        #expect(receivedRoutes == [.next, .initial])
    }

    // MARK: Children

    @Test("a child whose root view controller is still a child is kept, and pruned once it is not")
    func childIsPrunedOnceItLeavesTheHierarchy() {
        let parentRootViewController = UIViewController()
        let parentCoordinator = TestViewCoordinator(rootViewController: parentRootViewController)
        let childCoordinator = TestViewCoordinator()
        parentRootViewController.addChild(childCoordinator.rootViewController)
        parentCoordinator.addChild(childCoordinator)

        parentCoordinator.trigger(.next)
        #expect(parentCoordinator.children.first === childCoordinator)

        childCoordinator.rootViewController.removeFromParent()
        parentCoordinator.trigger(.next)
        #expect(parentCoordinator.children.isEmpty)
        #expect(childCoordinator.parent == nil)
    }

    @Test("a child that is presenting is not removable")
    func presentingChildIsNotRemovable() {
        let rootViewController = SimulatedPresentationViewController()
        let coordinator = TestViewCoordinator(rootViewController: rootViewController)
        #expect(coordinator.isRemovableFromParent)

        rootViewController.present(UIViewController(), animated: false)

        #expect(!coordinator.isRemovableFromParent)
    }

    @Test("pruning loads no view")
    func pruningLoadsNoView() {
        let parentCoordinator = TestViewCoordinator()
        let childCoordinator = TestViewCoordinator()
        parentCoordinator.addChild(childCoordinator)

        parentCoordinator.trigger(.next)

        #expect(parentCoordinator.children.isEmpty)
        #expect(!childCoordinator.rootViewController.isViewLoaded)
        #expect(!parentCoordinator.rootViewController.isViewLoaded)
    }

    @Test("a child that overrides isRemovableFromParent is kept")
    func childThatOverridesRemovabilityIsKept() {
        let parentCoordinator = TestViewCoordinator()
        let keptCoordinator = KeptViewCoordinator()
        parentCoordinator.addChild(keptCoordinator)

        parentCoordinator.trigger(.next)

        #expect(parentCoordinator.children.first === keptCoordinator)
    }

    @Test("a transition's child is kept until the transition completes, whatever other routes finish")
    func childOfATransitionInProgressIsKept() {
        let parentCoordinator = TestViewCoordinator()
        let childCoordinator = TestViewCoordinator()
        let driver = ManualTransitionDriver()
        parentCoordinator.performTransition(driver.makeTransition(presenting: [childCoordinator]))

        parentCoordinator.trigger(.next)
        childCoordinator.trigger(.next)
        #expect(parentCoordinator.children.first === childCoordinator)

        var childCountAtCompletion: Int?
        parentCoordinator.trigger(.next) { childCountAtCompletion = parentCoordinator.children.count }
        #expect(childCountAtCompletion == 1)

        driver.finish()
        #expect(parentCoordinator.children.isEmpty)
    }

    @Test("a transition that ends after its child was removed keeps the hold of a later transition")
    func laterTransitionKeepsItsHold() {
        let parentCoordinator = TestViewCoordinator()
        let childCoordinator = TestViewCoordinator()
        let firstDriver = ManualTransitionDriver()
        let secondDriver = ManualTransitionDriver()
        parentCoordinator.performTransition(firstDriver.makeTransition(presenting: [childCoordinator]))
        parentCoordinator.removeChild(childCoordinator)
        parentCoordinator.performTransition(secondDriver.makeTransition(presenting: [childCoordinator]))

        firstDriver.finish()
        #expect(parentCoordinator.children.first === childCoordinator)

        secondDriver.finish()
        #expect(parentCoordinator.children.isEmpty)
    }

    @Test("a transition that drops its completion does not hold its child forever")
    func abandonedTransitionReleasesItsChild() {
        let parentCoordinator = TestViewCoordinator()
        let violations = recordingViolations {
            parentCoordinator.performTransition(BasicViewTransition(presentables: [TestViewCoordinator()]) { _, _ in })
        }
        #expect(violations == [.droppedWithoutCalling])

        parentCoordinator.trigger(.next)

        #expect(parentCoordinator.children.isEmpty)
    }

    @Test("a child that another coordinator's transition is about to show stays with its parent until then")
    func childHeldByAnotherCoordinatorsTransition() {
        let parentCoordinator = TestViewCoordinator()
        let childCoordinator = TestViewCoordinator()
        parentCoordinator.addChild(childCoordinator)
        let otherCoordinator = TestViewCoordinator()
        let driver = ManualTransitionDriver()
        otherCoordinator.performTransition(driver.makeTransition(presenting: [childCoordinator]))

        parentCoordinator.trigger(.next)
        #expect(parentCoordinator.children.first === childCoordinator)
        #expect(otherCoordinator.children.isEmpty)

        driver.finish()
        #expect(parentCoordinator.children.isEmpty)
    }

    @Test("a finished transition prunes the children of every coordinator above, up to the root")
    func pruningReachesTheRoot() {
        let rootCoordinator = TestViewCoordinator()
        let middleCoordinator = KeptViewCoordinator()
        let leafCoordinator = KeptViewCoordinator()
        let goneCoordinator = TestViewCoordinator()
        rootCoordinator.addChild(middleCoordinator)
        rootCoordinator.addChild(goneCoordinator)
        middleCoordinator.addChild(leafCoordinator)

        leafCoordinator.trigger(.next)

        #expect(rootCoordinator.children.count == 1)
        #expect(rootCoordinator.children.first === middleCoordinator)
        #expect(goneCoordinator.parent == nil)
    }

    @Test("a coordinator that dismisses itself leaves its parent, and its caller is still told")
    func selfDismissingChildLeavesItsParent() {
        let parentRootViewController = SimulatedPresentationViewController()
        let parentCoordinator = TestViewCoordinator(rootViewController: parentRootViewController)
        var completedRoutes: [TestRoute] = []
        var completionCount = 0
        // In a function of its own, so that afterwards only the parent retains the child.
        func presentChildThatDismissesItself() {
            let childCoordinator = TestViewCoordinator(rootViewController: SimulatedPresentationViewController()) { _ in .dismiss() }
            _ = childCoordinator.addCompletedRouteObserver { completedRoutes.append($0) }
            parentCoordinator.performTransition(.present(childCoordinator))
            parentRootViewController.finishTransition()
            childCoordinator.trigger(.next) { completionCount += 1 }
        }
        presentChildThatDismissesItself()
        #expect(parentCoordinator.children.count == 1)

        parentRootViewController.finishTransition()

        #expect(parentCoordinator.children.isEmpty)
        #expect(completionCount == 1)
        #expect(completedRoutes == [.next])
    }

    @Test("routing to itself or to a parent does not make a coordinator its own descendant")
    func routingUpwardsKeepsTheTree() {
        let parentCoordinator = TestViewCoordinator()
        let childCoordinator = KeptViewCoordinator()
        parentCoordinator.addChild(childCoordinator)
        var completionCount = 0

        childCoordinator.performTransition(.route(.next, on: parentCoordinator)) { completionCount += 1 }
        childCoordinator.performTransition(.route(.next, on: childCoordinator)) { completionCount += 1 }

        #expect(completionCount == 2)
        #expect(childCoordinator.children.isEmpty)
        #expect(childCoordinator.parent === parentCoordinator)
        #expect(parentCoordinator.parent == nil)
    }

    @Test("adding a coordinator moves it from its previous parent, with its subtree")
    func addingMovesACoordinator() {
        let previousParentCoordinator = TestViewCoordinator()
        let newParentCoordinator = TestViewCoordinator()
        let childCoordinator = KeptViewCoordinator()
        let grandchildCoordinator = KeptViewCoordinator()
        previousParentCoordinator.addChild(childCoordinator)
        childCoordinator.addChild(grandchildCoordinator)

        newParentCoordinator.addChild(childCoordinator)

        #expect(previousParentCoordinator.children.isEmpty)
        #expect(childCoordinator.parent === newParentCoordinator)
        #expect(childCoordinator.children.first === grandchildCoordinator)
    }

    @Test("routing to a sibling leaves it with its parent, and removing the first coordinator leaves its subtree alone")
    func routingToASiblingKeepsItsParent() {
        let parentCoordinator = TestViewCoordinator()
        let siblingCoordinator = KeptViewCoordinator()
        let siblingsChildCoordinator = KeptViewCoordinator()
        let routingCoordinator = KeptViewCoordinator()
        parentCoordinator.addChild(routingCoordinator)
        parentCoordinator.addChild(siblingCoordinator)
        siblingCoordinator.addChild(siblingsChildCoordinator)

        routingCoordinator.performTransition(.route(.next, on: siblingCoordinator))
        #expect(routingCoordinator.children.isEmpty)

        parentCoordinator.removeChild(routingCoordinator)
        #expect(siblingCoordinator.parent === parentCoordinator)
        #expect(siblingCoordinator.children.first === siblingsChildCoordinator)
    }
}

@MainActor
@Suite("Container coordinators")
struct ContainerCoordinatorTests {
    @Test("a navigation coordinator reports a finished route to the caller, the hook and the observers, and performs on its root")
    func navigationCoordinatorReportsRoutes() async {
        let coordinator = ReportingNavigationCoordinator(rootViewController: UINavigationController(), initialRoute: nil)
        await expectReports(of: coordinator, performingOn: coordinator.rootViewController) { coordinator.onStep = $0 }
    }

    @Test("a split coordinator reports a finished route to the caller, the hook and the observers, and performs on its root")
    func splitCoordinatorReportsRoutes() async {
        let coordinator = ReportingSplitCoordinator(rootViewController: UISplitViewController(style: .doubleColumn), initialRoute: nil)
        await expectReports(of: coordinator, performingOn: coordinator.rootViewController) { coordinator.onStep = $0 }
    }

    @Test("a tab bar coordinator reports a finished route to the caller, the hook and the observers, and performs on its root")
    func tabBarCoordinatorReportsRoutes() async {
        let coordinator = ReportingTabBarCoordinator(rootViewController: UITabBarController(), initialRoute: nil)
        await expectReports(of: coordinator, performingOn: coordinator.rootViewController) { coordinator.onStep = $0 }
    }

    @Test("a page coordinator reports a finished route to the caller, the hook and the observers, and performs on its root")
    func pageCoordinatorReportsRoutes() async {
        let coordinator = ReportingPageCoordinator(rootViewController: UIPageViewController(), pages: [UIViewController()])
        await expectReports(of: coordinator, performingOn: coordinator.rootViewController) { coordinator.onStep = $0 }
    }

    /// Takes any coordinator by its base class, the way code that works with all of them does.
    private func expectReports<TransitionType: TransitionProtocol>(
        of coordinator: Coordinator<TestRoute, TransitionType>,
        performingOn rootViewController: UIViewController,
        sourceLocation: SourceLocation = #_sourceLocation,
        observeSteps: (@escaping @MainActor (ReportingStep) -> Void) -> Void
    ) async {
        var events: [String] = []
        observeSteps { step in
            switch step {
            case .perform(let target):
                #expect(target === rootViewController, sourceLocation: sourceLocation)
                events.append("perform")
            case .hook(let route):
                events.append("hook \(route)")
            }
        }
        _ = coordinator.addCompletedRouteObserver { events.append("observer \($0)") }
        let completedRoutes = coordinator.completedRoutes()

        coordinator.trigger(.next) { events.append("caller") }

        #expect(events == ["perform", "caller", "hook next", "observer next"], sourceLocation: sourceLocation)
        // The sequence keeps the route until it is read. Without one in it, reading would never end.
        guard events.contains("observer next") else { return }
        var completedRouteIterator = completedRoutes.makeAsyncIterator()
        #expect(await completedRouteIterator.next() == .next, sourceLocation: sourceLocation)
    }
}

/// What a container coordinator of these tests tells.
private enum ReportingStep {
    case perform(target: UIViewController)
    case hook(TestRoute)
}

private final class ReportingNavigationCoordinator: NavigationCoordinator<TestRoute> {
    var onStep: @MainActor (ReportingStep) -> Void = { _ in }

    override func prepareTransition(for route: TestRoute) -> NavigationTransition {
        NavigationTransition { context, completion in
            self.onStep(.perform(target: context.viewController))
            completion()
        }
    }

    override func completeTransition(for route: TestRoute) {
        onStep(.hook(route))
    }
}

private final class ReportingSplitCoordinator: SplitCoordinator<TestRoute> {
    var onStep: @MainActor (ReportingStep) -> Void = { _ in }

    override func prepareTransition(for route: TestRoute) -> SplitTransition {
        SplitTransition { context, completion in
            self.onStep(.perform(target: context.viewController))
            completion()
        }
    }

    override func completeTransition(for route: TestRoute) {
        onStep(.hook(route))
    }
}

private final class ReportingTabBarCoordinator: TabBarCoordinator<TestRoute> {
    var onStep: @MainActor (ReportingStep) -> Void = { _ in }

    override func prepareTransition(for route: TestRoute) -> TabBarTransition {
        TabBarTransition { context, completion in
            self.onStep(.perform(target: context.viewController))
            completion()
        }
    }

    override func completeTransition(for route: TestRoute) {
        onStep(.hook(route))
    }
}

private final class ReportingPageCoordinator: PageCoordinator<TestRoute> {
    var onStep: @MainActor (ReportingStep) -> Void = { _ in }

    override func prepareTransition(for route: TestRoute) -> PageTransition {
        PageTransition { context, completion in
            self.onStep(.perform(target: context.viewController))
            completion()
        }
    }

    override func completeTransition(for route: TestRoute) {
        onStep(.hook(route))
    }
}

@MainActor
@Suite("Redirection router")
struct RedirectionRouterTests {
    @Test("a triggered route is mapped and triggered on the parent")
    func triggersTheMappedRoute() {
        let parentRouter = TriggerOnlyRouter()
        let router = RedirectionRouter<TestRoute, ChildTestRoute>(viewController: UIViewController(), parent: parentRouter) { _ in .next }
        var completionCount = 0

        router.trigger(.detail) { completionCount += 1 }

        #expect(parentRouter.triggeredRoutes == [.next])
        #expect(completionCount == 1)
    }

    @Test("the router is shown through its view controller")
    func isShownThroughItsViewController() {
        let containerViewController = UIViewController()
        let parentRouter = TriggerOnlyRouter()
        let router = RedirectionRouter<TestRoute, ChildTestRoute>(viewController: UIViewController(), parent: parentRouter) { _ in .next }

        TestViewCoordinator().performTransition(.embed(router, in: containerViewController))

        #expect(containerViewController.children.first === router.viewController)
    }
}

#endif
