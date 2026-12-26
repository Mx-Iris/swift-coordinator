#if canImport(UIKit)

import ObjectiveC
import Testing
import UIKit
import UIKitCoordinator

@MainActor
@Suite("Tab bar coordinator")
struct TabBarCoordinatorTests {
    private let firstTab = UIViewController()
    private let secondTab = UIViewController()
    private let thirdTab = UIViewController()

    // MARK: Initial tabs

    @Test("the tabs are set before the initializer returns, with the first one selected")
    func initialTabs() {
        let coordinator = TabBarCoordinator<TestRoute>(tabs: [firstTab, secondTab])

        #expect(coordinator.rootViewController.viewControllers == [firstTab, secondTab])
        #expect(coordinator.rootViewController.selectedViewController === firstTab)
    }

    @Test("the initializers select a tab by presentable and by index")
    func initialSelection() {
        let selectedByPresentable = TabBarCoordinator<TestRoute>(tabs: [firstTab, secondTab], select: secondTab)
        #expect(selectedByPresentable.rootViewController.selectedIndex == 1)

        let selectedByIndex = TabBarCoordinator<TestRoute>(tabs: [UIViewController(), thirdTab], selectItemAt: 1)
        #expect(selectedByIndex.rootViewController.selectedViewController === thirdTab)
    }

    @Test("an initial route can set the tabs")
    func initialRoute() {
        let coordinator = TestTabBarCoordinator(initialRoute: .initial) { _ in .set([firstTab, secondTab]) }

        #expect(coordinator.rootViewController.viewControllers == [firstTab, secondTab])
    }

    // MARK: Selecting

    @Test("selectItem(at:) selects the tab at the index, and completes once")
    func selectItemSelectsTheTab() {
        let coordinator = TabBarCoordinator<TestRoute>(tabs: [firstTab, secondTab, thirdTab])
        var completionCount = 0

        coordinator.performTransition(.selectItem(at: 2)) { completionCount += 1 }

        #expect(coordinator.rootViewController.selectedViewController === thirdTab)
        #expect(completionCount == 1)
    }

    @Test("select(_:) selects the tab of a coordinator, and completes once")
    func selectSelectsTheTab() {
        let tabCoordinator = TestViewCoordinator()
        let coordinator = TabBarCoordinator<TestRoute>(tabs: [firstTab, tabCoordinator])
        var completionCount = 0

        coordinator.performTransition(.select(tabCoordinator)) { completionCount += 1 }

        #expect(coordinator.rootViewController.selectedViewController === tabCoordinator.rootViewController)
        #expect(completionCount == 1)
    }

    @Test("an index without a tab changes nothing, and the next step still runs", arguments: [-1, 2, NSNotFound])
    func invalidIndexCompletes(tabIndex: Int) {
        let coordinator = TabBarCoordinator<TestRoute>(tabs: [firstTab, secondTab], selectItemAt: 1)
        var events: [String] = []

        coordinator.performTransition(.multiple(.selectItem(at: tabIndex), .perform { events.append("next step") })) { events.append("completion") }

        #expect(coordinator.rootViewController.selectedViewController === secondTab)
        #expect(events == ["next step", "completion"])
    }

    @Test("selecting an index completes when there are no tabs at all")
    func selectingWithoutTabsCompletes() {
        var completionCount = 0

        TabBarTransition.selectItem(at: 0).perform(on: UITabBarController(), with: .default) { completionCount += 1 }

        #expect(completionCount == 1)
    }

    @Test("selecting something that is not a tab changes nothing, and completes")
    func selectingAStrangerCompletes() {
        let coordinator = TabBarCoordinator<TestRoute>(tabs: [firstTab, secondTab])
        let strangerCoordinator = TestViewCoordinator()
        var completionCount = 0

        coordinator.performTransition(.select(strangerCoordinator)) { completionCount += 1 }

        #expect(coordinator.rootViewController.selectedViewController === firstTab)
        #expect(completionCount == 1)
        #expect(coordinator.children.isEmpty)
    }

    // MARK: Setting

    @Test("every new tab is told it is presented, before the caller's completion")
    func setTellsEveryTab() {
        let tabCoordinators = [PresentationRecordingViewCoordinator(), PresentationRecordingViewCoordinator()]
        let coordinator = TabBarCoordinator<TestRoute>(initialRoute: nil)
        var callbackCountsAtCompletion: [Int] = []

        coordinator.performTransition(.set(tabCoordinators)) {
            callbackCountsAtCompletion = tabCoordinators.map { $0.presentationCallbackCount }
        }

        #expect(callbackCountsAtCompletion == [1, 1])
        #expect(tabCoordinators.allSatisfy { $0.lastPresentationContext as? UIViewController === coordinator.rootViewController })
    }

    @Test("coordinators stay children while they have a tab, selected or not")
    func tabCoordinatorsAreChildrenWhileTheyHaveATab() {
        let firstCoordinator = TestViewCoordinator()
        let secondCoordinator = TestViewCoordinator()
        let thirdCoordinator = TestViewCoordinator()
        let coordinator = TabBarCoordinator<TestRoute>(tabs: [firstCoordinator, secondCoordinator])
        coordinator.performTransition(.selectItem(at: 1))
        #expect(coordinator.children.map(ObjectIdentifier.init) == [firstCoordinator, secondCoordinator].map(ObjectIdentifier.init))

        coordinator.performTransition(.set([secondCoordinator, thirdCoordinator]))
        #expect(coordinator.children.map(ObjectIdentifier.init) == [secondCoordinator, thirdCoordinator].map(ObjectIdentifier.init))
    }

    // MARK: Animating

    @Test("an animated change completes when UIKit's transition has ended")
    func animatedChangeWaitsForTheTransition() {
        let tabBarController = SimulatedTransitionTabBarController()
        tabBarController.setViewControllers([firstTab, secondTab], animated: false)
        // Another transition's, still in progress when the change starts its own.
        tabBarController.simulatedTransitionCoordinator = SimulatedTransitionCoordinator()
        let transitionInProgress = SimulatedTransitionCoordinator()
        tabBarController.transitionCoordinatorOfNextSelection = transitionInProgress
        var completionCount = 0

        TabBarTransition.selectItem(at: 1).perform(on: tabBarController, with: .default) { completionCount += 1 }
        #expect(tabBarController.selectedViewController === secondTab)
        #expect(completionCount == 0)

        transitionInProgress.finish()
        #expect(completionCount == 1)
    }

    @Test("an animated change that starts no transition does not wait for another one's")
    func changeDoesNotWaitForAnotherTransition() {
        let tabBarController = SimulatedTransitionTabBarController()
        tabBarController.setViewControllers([firstTab, secondTab], animated: false)
        let otherTransitionCoordinator = SimulatedTransitionCoordinator()
        tabBarController.simulatedTransitionCoordinator = otherTransitionCoordinator
        var completionCount = 0

        TabBarTransition.selectItem(at: 1).perform(on: tabBarController, with: .default) { completionCount += 1 }
        #expect(completionCount == 1)

        otherTransitionCoordinator.finish()
        #expect(completionCount == 1)
    }

    @Test("a change without animation keeps UIKit from animating, and completes at once")
    func unanimatedChangeCompletesAtOnce() {
        let tabBarController = SimulatedTransitionTabBarController()
        tabBarController.setViewControllers([firstTab, secondTab], animated: false)
        tabBarController.simulatedTransitionCoordinator = SimulatedTransitionCoordinator()
        tabBarController.animationsEnabledDuringSelections = []
        var completionCount = 0

        TabBarTransition.selectItem(at: 1).perform(on: tabBarController, with: TransitionOptions(animated: false)) { completionCount += 1 }

        #expect(tabBarController.animationsEnabledDuringSelections == [false])
        #expect(completionCount == 1)
        #expect(UIView.areAnimationsEnabled)
    }

    #if !os(visionOS)
    @Test("every tab transition reports its animation")
    func transitionsReportTheirAnimation() {
        let presentationAnimation = TestTransitionAnimation()
        let animation = ViewControllerAnimation(presentation: presentationAnimation, dismissal: nil)

        let transitions: [TabBarTransition] = [
            .set([firstTab], animation: animation),
            .select(firstTab, animation: animation),
            .selectItem(at: 0, animation: animation),
        ]

        #expect(transitions.allSatisfy { $0.animation === presentationAnimation })
    }

    @Test("the selected tab brings the transition's animation, looked up through the tab bar controller's delegate")
    func selectedTabBringsTheAnimation() {
        let coordinator = TabBarCoordinator<TestRoute>(tabs: [firstTab, secondTab])
        let presentationAnimation = TestTransitionAnimation()
        let animation = ViewControllerAnimation(presentation: presentationAnimation, dismissal: nil)

        coordinator.performTransition(.selectItem(at: 1, animation: animation))

        #expect(animationController(of: coordinator, from: firstTab, to: secondTab) === presentationAnimation)
        #expect(animationController(of: coordinator, from: secondTab, to: firstTab) == nil)
    }

    @Test("set gives its animation to the tab UIKit selects")
    func setAnimatesTheNewlySelectedTab() {
        let coordinator = TabBarCoordinator<TestRoute>(tabs: [UIViewController(), UIViewController()], selectItemAt: 1)
        let animation = ViewControllerAnimation(presentation: TestTransitionAnimation(), dismissal: nil)

        coordinator.performTransition(.set([firstTab, secondTab, thirdTab], animation: animation))

        #expect(coordinator.rootViewController.selectedViewController === secondTab)
        #expect(secondTab.transitioningDelegate === animation)
        #expect(firstTab.transitioningDelegate == nil)
        #expect(thirdTab.transitioningDelegate == nil)
    }

    @Test("without a transition's animation, the user's delegate provides one")
    func userDelegateProvidesTheAnimation() {
        let coordinator = TabBarCoordinator<TestRoute>(tabs: [firstTab, secondTab])
        let userDelegate = RecordingTabBarControllerDelegate()
        coordinator.delegate = userDelegate

        #expect(animationController(of: coordinator, from: firstTab, to: secondTab) === userDelegate.animationController)
    }

    private func animationController(
        of coordinator: TabBarCoordinator<TestRoute>,
        from fromViewController: UIViewController,
        to toViewController: UIViewController
    ) -> (any UIViewControllerAnimatedTransitioning)? {
        let animationController = coordinator.rootViewController.delegate?.tabBarController?(
            coordinator.rootViewController,
            animationControllerForTransitionFrom: fromViewController,
            to: toViewController
        )
        return animationController ?? nil
    }
    #endif

    // MARK: Delegate

    @Test("the user's delegate receives the calls, and its answers count")
    func userDelegateReceivesCalls() {
        let coordinator = TabBarCoordinator<TestRoute>(tabs: [firstTab, secondTab])
        let userDelegate = RecordingTabBarControllerDelegate()
        coordinator.delegate = userDelegate
        let tabBarController = coordinator.rootViewController

        #expect(coordinator.delegate === userDelegate)
        #expect(tabBarController.delegate?.tabBarController?(tabBarController, shouldSelect: secondTab) == false)
        tabBarController.delegate?.tabBarController?(tabBarController, didSelect: secondTab)
        #expect(userDelegate.selectedViewControllers == [secondTab])
    }

    @available(iOS 18, tvOS 18, visionOS 2, *)
    @Test("the user's delegate receives the calls about UITab")
    func userDelegateReceivesTabCalls() {
        let coordinator = TabBarCoordinator<TestRoute>(tabs: [firstTab])
        let userDelegate = TabRecordingDelegate()
        coordinator.delegate = userDelegate
        let tabBarController = coordinator.rootViewController
        let tab = UITab(title: "Tab", image: nil, identifier: "tab")

        #expect(tabBarController.delegate?.tabBarController?(tabBarController, shouldSelectTab: tab) == false)
        tabBarController.delegate?.tabBarController?(tabBarController, didSelectTab: tab, previousTab: nil)
        #expect(userDelegate.selectedTabs == [tab])
    }

    /// Goes through the protocol as the running system declares it, so a method a later
    /// system adds is covered without a change here.
    @Test("UIKit sees exactly the delegate methods the user's delegate implements")
    func delegateMethodsAreClaimedOnlyForTheUser() throws {
        let coordinator = TabBarCoordinator<TestRoute>(tabs: [firstTab])
        let installedDelegate = try #require(coordinator.rootViewController.delegate as? NSObject)
        #if os(visionOS)
        let librarySelectors: Set<Selector> = []
        #else
        let librarySelectors: Set<Selector> = [
            #selector((any UITabBarControllerDelegate).tabBarController(_:interactionControllerFor:)),
            #selector((any UITabBarControllerDelegate).tabBarController(_:animationControllerForTransitionFrom:to:)),
        ]
        #endif
        let forwardedSelectors = optionalSelectorsOfTabBarControllerDelegate().subtracting(librarySelectors)
        #expect(!forwardedSelectors.isEmpty)
        #expect(librarySelectors.allSatisfy { installedDelegate.responds(to: $0) })
        #expect(forwardedSelectors.filter { installedDelegate.responds(to: $0) } == [])

        let userDelegate = EverythingImplementingDelegate()
        coordinator.delegate = userDelegate
        #expect(forwardedSelectors.filter { !installedDelegate.responds(to: $0) } == [])
        #expect(forwardedSelectors.allSatisfy { installedDelegate.forwardingTarget(for: $0) as AnyObject === userDelegate })

        coordinator.delegate = nil
        #expect(forwardedSelectors.filter { installedDelegate.responds(to: $0) } == [])
    }

    private func optionalSelectorsOfTabBarControllerDelegate() -> Set<Selector> {
        var methodCount: UInt32 = 0
        guard let methodDescriptions = protocol_copyMethodDescriptionList((any UITabBarControllerDelegate).self, false, true, &methodCount) else { return [] }
        defer { free(methodDescriptions) }
        return Set((0 ..< Int(methodCount)).compactMap { methodDescriptions[$0].name })
    }

    @Test("a delegate the tab bar controller already has keeps receiving calls")
    func existingDelegateIsTakenOver() {
        let userDelegate = RecordingTabBarControllerDelegate()
        let tabBarController = UITabBarController()
        tabBarController.delegate = userDelegate

        let coordinator = TabBarCoordinator<TestRoute>(rootViewController: tabBarController, tabs: [firstTab])
        tabBarController.delegate?.tabBarController?(tabBarController, didSelect: firstTab)

        #expect(coordinator.delegate === userDelegate)
        #expect(tabBarController.delegate !== userDelegate)
        #expect(userDelegate.selectedViewControllers == [firstTab])
    }

    #if !os(tvOS) && !os(visionOS)
    /// UITabBarController looks these up once, when its delegate changes.
    @Test("UIKit notices a delegate set later, and survives its release")
    func orientationsFollowTheUsersDelegate() {
        let coordinator = TabBarCoordinator<TestRoute>(tabs: [firstTab])
        let tabBarController = coordinator.rootViewController
        let defaultInterfaceOrientations = UITabBarController().supportedInterfaceOrientations

        autoreleasepool {
            let userDelegate = PortraitDelegate()
            coordinator.delegate = userDelegate
            #expect(tabBarController.supportedInterfaceOrientations == .portrait)
            withExtendedLifetime(userDelegate) {}
        }

        #expect(coordinator.delegate == nil)
        #expect(tabBarController.supportedInterfaceOrientations == defaultInterfaceOrientations)
    }
    #endif
}

// MARK: - Test support

@MainActor
private final class TestTabBarCoordinator: TabBarCoordinator<TestRoute> {
    private let transitionProvider: @MainActor (TestRoute) -> TabBarTransition

    init(initialRoute: TestRoute?, transitionProvider: @escaping @MainActor (TestRoute) -> TabBarTransition) {
        self.transitionProvider = transitionProvider
        super.init(rootViewController: UITabBarController(), initialRoute: initialRoute)
    }

    override func prepareTransition(for route: TestRoute) -> TabBarTransition {
        transitionProvider(route)
    }
}

/// A tab bar controller that reports a transition the test ends. UIKit animates tabs only in
/// a window; TestHost covers that.
private final class SimulatedTransitionTabBarController: UITabBarController {
    var simulatedTransitionCoordinator: SimulatedTransitionCoordinator?

    /// The transition that selecting a tab starts.
    var transitionCoordinatorOfNextSelection: SimulatedTransitionCoordinator?

    /// Whether UIView animations were enabled, for each time a tab was selected by index.
    var animationsEnabledDuringSelections: [Bool] = []

    override var transitionCoordinator: (any UIViewControllerTransitionCoordinator)? { simulatedTransitionCoordinator }

    override var selectedIndex: Int {
        get { super.selectedIndex }
        set {
            animationsEnabledDuringSelections.append(UIView.areAnimationsEnabled)
            super.selectedIndex = newValue
            guard let nextTransitionCoordinator = transitionCoordinatorOfNextSelection else { return }
            transitionCoordinatorOfNextSelection = nil
            simulatedTransitionCoordinator = nextTransitionCoordinator
        }
    }
}

private final class RecordingTabBarControllerDelegate: NSObject, UITabBarControllerDelegate {
    let animationController = TestTransitionAnimation()
    private(set) var selectedViewControllers: [UIViewController] = []

    func tabBarController(_ tabBarController: UITabBarController, shouldSelect viewController: UIViewController) -> Bool {
        false
    }

    func tabBarController(_ tabBarController: UITabBarController, didSelect viewController: UIViewController) {
        selectedViewControllers.append(viewController)
    }

    #if !os(visionOS)
    func tabBarController(
        _ tabBarController: UITabBarController,
        animationControllerForTransitionFrom fromViewController: UIViewController,
        to toViewController: UIViewController
    ) -> (any UIViewControllerAnimatedTransitioning)? {
        animationController
    }
    #endif
}

@available(iOS 18, tvOS 18, visionOS 2, *)
private final class TabRecordingDelegate: NSObject, UITabBarControllerDelegate {
    private(set) var selectedTabs: [UITab] = []

    func tabBarController(_ tabBarController: UITabBarController, shouldSelectTab tab: UITab) -> Bool {
        false
    }

    func tabBarController(_ tabBarController: UITabBarController, didSelectTab selectedTab: UITab, previousTab: UITab?) {
        selectedTabs.append(selectedTab)
    }
}

/// Claims every method. None of them is called.
private final class EverythingImplementingDelegate: NSObject, UITabBarControllerDelegate {
    override func responds(to selector: Selector!) -> Bool {
        true
    }
}

#if !os(tvOS) && !os(visionOS)
private final class PortraitDelegate: NSObject, UITabBarControllerDelegate {
    func tabBarControllerSupportedInterfaceOrientations(_ tabBarController: UITabBarController) -> UIInterfaceOrientationMask {
        .portrait
    }
}
#endif

#endif
