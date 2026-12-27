#if canImport(UIKit)

import ObjectiveC
import Testing
import UIKit
import UIKitCoordinator

// MARK: - Transitions

@MainActor
@Suite("Navigation transitions")
struct NavigationTransitionTests {
    /// What `.push` does in a window. Outside one it never animates.
    private func animatedPush(of presentable: any ViewPresentable) -> NavigationTransition {
        NavigationTransition(presentables: [presentable]) { context, completion in
            let navigationController = context.viewController
            navigationController.changeStackForTransition(showing: [presentable], animated: true, completion: completion) { isAnimated in
                navigationController.pushViewController(presentable.viewController, animated: isAnimated)
            }
        }
    }

    @Test("a change without animation completes at once, after the presentation callback")
    func changeWithoutAnimationCompletesAtOnce() {
        let navigationController = SimulatedNavigationController()
        // Another transition's, such as the presentation of the navigation controller.
        navigationController.simulatedTransitionCoordinator = SimulatedTransitionCoordinator()
        let pushedViewController = PresentationRecordingViewController()
        var callbackCountAtCompletion: Int?

        NavigationTransition.push(pushedViewController).perform(on: navigationController, with: TransitionOptions(animated: false)) {
            callbackCountAtCompletion = pushedViewController.presentationCallbackCount
        }

        #expect(navigationController.viewControllers == [pushedViewController])
        #expect(callbackCountAtCompletion == 1)
        #expect(pushedViewController.lastPresentationContext as? UIViewController === navigationController)
        #expect(navigationController.requestedAnimations == [false])
    }

    @Test("an animated push completes once its animation has ended")
    func animatedPushWaitsForItsAnimation() {
        let navigationController = SimulatedNavigationController()
        let transitionCoordinator = SimulatedTransitionCoordinator()
        navigationController.transitionCoordinatorOfNextChange = transitionCoordinator
        let coordinator = TestNavigationCoordinator(rootViewController: navigationController)
        let pushedCoordinator = PresentationRecordingViewCoordinator()
        var events: [String] = []
        pushedCoordinator.onPresented = { events.append("presented") }

        coordinator.performTransition(animatedPush(of: pushedCoordinator)) { events.append("completion") }
        #expect(events.isEmpty)
        #expect(coordinator.children.first === pushedCoordinator)

        transitionCoordinator.finish()
        #expect(events == ["presented", "completion"])
        #expect(navigationController.requestedAnimations == [true])
        #expect(coordinator.children.first === pushedCoordinator)
    }

    @Test("a push that was cancelled completes without the presentation callback")
    func cancelledPushIsNotPresented() {
        let navigationController = SimulatedNavigationController(rootViewController: UIViewController())
        let transitionCoordinator = SimulatedTransitionCoordinator()
        navigationController.transitionCoordinatorOfNextChange = transitionCoordinator
        let pushedViewController = PresentationRecordingViewController()
        var completionCount = 0

        animatedPush(of: pushedViewController).perform(on: navigationController, with: .default) { completionCount += 1 }
        navigationController.viewControllers.removeLast()
        transitionCoordinator.finish()

        #expect(completionCount == 1)
        #expect(pushedViewController.presentationCallbackCount == 0)
    }

    // MARK: During another transition

    @Test("an animated change that starts no transition does not wait for another one's")
    func changeDoesNotWaitForAnotherTransition() {
        let navigationController = SimulatedNavigationController(rootViewController: UIViewController())
        navigationController.simulatedTransitionCoordinator = SimulatedTransitionCoordinator()
        let pushedViewController = PresentationRecordingViewController()
        var completionCount = 0

        animatedPush(of: pushedViewController).perform(on: navigationController, with: .default) { completionCount += 1 }

        #expect(completionCount == 1)
        #expect(pushedViewController.presentationCallbackCount == 1)
    }

    /// UIKit puts off a change, animated or not, while it performs a transition it cannot preempt.
    @Test("a change without animation that UIKit postpones completes once it has been made")
    func postponedChangeCompletesOnceMade() {
        let navigationController = SimulatedNavigationController(rootViewController: UIViewController())
        let otherTransitionCoordinator = SimulatedTransitionCoordinator()
        navigationController.simulatedTransitionCoordinator = otherTransitionCoordinator
        navigationController.changeOutcome = .postponed
        let coordinator = TestNavigationCoordinator(rootViewController: navigationController)
        let pushedCoordinator = PresentationRecordingViewCoordinator()
        var completionCount = 0

        coordinator.performTransition(.push(pushedCoordinator), with: TransitionOptions(animated: false)) { completionCount += 1 }
        #expect(completionCount == 0)
        #expect(coordinator.children.first === pushedCoordinator)

        otherTransitionCoordinator.finish()
        #expect(navigationController.topViewController === pushedCoordinator.rootViewController)
        #expect(completionCount == 1)
        #expect(pushedCoordinator.presentationCallbackCount == 1)
        #expect(coordinator.children.first === pushedCoordinator)
    }

    @Test("an animated change that UIKit postpones completes once its own animation has ended")
    func postponedAnimatedChangeWaitsForItsOwnAnimation() {
        let navigationController = SimulatedNavigationController(rootViewController: UIViewController())
        let otherTransitionCoordinator = SimulatedTransitionCoordinator()
        let ownTransitionCoordinator = SimulatedTransitionCoordinator()
        navigationController.simulatedTransitionCoordinator = otherTransitionCoordinator
        navigationController.transitionCoordinatorOfNextChange = ownTransitionCoordinator
        navigationController.changeOutcome = .postponed
        let pushedViewController = PresentationRecordingViewController()
        var completionCount = 0

        animatedPush(of: pushedViewController).perform(on: navigationController, with: .default) { completionCount += 1 }
        otherTransitionCoordinator.finish()
        #expect(navigationController.topViewController === pushedViewController)
        #expect(completionCount == 0)

        ownTransitionCoordinator.finish()
        #expect(completionCount == 1)
        #expect(pushedViewController.presentationCallbackCount == 1)
    }

    @Test("a change UIKit refuses completes without the presentation callback", arguments: [true, false])
    func refusedChangeCompletes(isInTransition: Bool) async {
        let navigationController = SimulatedNavigationController(rootViewController: UIViewController())
        let otherTransitionCoordinator = SimulatedTransitionCoordinator()
        navigationController.simulatedTransitionCoordinator = isInTransition ? otherTransitionCoordinator : nil
        navigationController.changeOutcome = .refused
        let pushedViewController = PresentationRecordingViewController()
        var completionCount = 0

        animatedPush(of: pushedViewController).perform(on: navigationController, with: .default) { completionCount += 1 }
        // Still reported after it has ended, which must not be waited for again.
        otherTransitionCoordinator.finish()
        await waitOnMainActor { completionCount == 1 }

        #expect(completionCount == 1)
        #expect(pushedViewController.presentationCallbackCount == 0)
    }

    @Test("changes that have to be looked at again later complete in the order they were made")
    func laterLooksKeepTheOrder() async {
        let navigationController = SimulatedNavigationController(rootViewController: UIViewController())
        navigationController.changeOutcome = .refused
        var completedChanges: [Int] = []

        for changeIndex in 0 ..< 30 {
            animatedPush(of: UIViewController()).perform(on: navigationController, with: .default) { completedChanges.append(changeIndex) }
        }
        await waitOnMainActor { completedChanges.count == 30 }

        #expect(completedChanges == Array(0 ..< 30))
    }

    @Test("a refused change completes, and lets the next one through, although UIKit drops the handler that waits for the transition in progress")
    func droppedHandlerOfAPostponedChangeCompletes() async {
        let rootViewController = UIViewController()
        let navigationController = SimulatedNavigationController()
        navigationController.viewControllers = [rootViewController, UIViewController()]
        navigationController.changeOutcome = .refused
        var events: [String] = []

        autoreleasepool {
            navigationController.simulatedTransitionCoordinator = SimulatedTransitionCoordinator()
            NavigationTransition.push(UIViewController()).perform(on: navigationController, with: .default) { events.append("push") }
            NavigationTransition.pop().perform(on: navigationController, with: .default) { events.append("pop") }
            navigationController.simulatedTransitionCoordinator = nil
        }
        #expect(events.isEmpty)
        await waitOnMainActor { events.count == 2 }

        #expect(events == ["push", "pop"])
        #expect(navigationController.viewControllers == [rootViewController])
    }

    @Test("a pop after a push that UIKit postpones waits, and pops what was pushed")
    func popWaitsForAPostponedPush() {
        let rootViewController = UIViewController()
        let navigationController = SimulatedNavigationController(rootViewController: rootViewController)
        let otherTransitionCoordinator = SimulatedTransitionCoordinator()
        navigationController.simulatedTransitionCoordinator = otherTransitionCoordinator
        navigationController.changeOutcome = .postponed
        let pushedViewController = PresentationRecordingViewController()
        let animation = ViewControllerAnimation(presentation: nil, dismissal: nil)
        var events: [String] = []

        NavigationTransition.push(pushedViewController).perform(on: navigationController, with: .default) { events.append("push") }
        NavigationTransition.pop(animation: animation).perform(on: navigationController, with: .default) { events.append("pop") }
        #expect(events.isEmpty)

        otherTransitionCoordinator.finish()
        #expect(events == ["push", "pop"])
        #expect(pushedViewController.presentationCallbackCount == 1)
        #expect(pushedViewController.transitioningDelegate === animation)
        #expect(rootViewController.transitioningDelegate == nil)
        #expect(navigationController.viewControllers == [rootViewController])
    }

    @Test("a change completes although UIKit drops the handler that waits for its animation")
    func droppedAnimationHandlerCompletes() async {
        let navigationController = SimulatedNavigationController(rootViewController: UIViewController())
        let pushedViewController = PresentationRecordingViewController()
        var completionCount = 0

        let violations = recordingViolations {
            autoreleasepool {
                navigationController.transitionCoordinatorOfNextChange = SimulatedTransitionCoordinator()
                animatedPush(of: pushedViewController).perform(on: navigationController, with: .default) { completionCount += 1 }
                navigationController.simulatedTransitionCoordinator = nil
            }
        }
        await waitOnMainActor { completionCount == 1 }

        #expect(violations.isEmpty)
        #expect(completionCount == 1)
        #expect(pushedViewController.presentationCallbackCount == 1)
    }

    // MARK: Showing

    @Test("show without animation completes at once although another transition is in progress")
    func showDoesNotWaitForAnotherTransition() {
        let navigationController = SimulatedNavigationController(rootViewController: UIViewController())
        navigationController.simulatedTransitionCoordinator = SimulatedTransitionCoordinator()
        let shownViewController = PresentationRecordingViewController()
        var completionCount = 0

        NavigationTransition.show(shownViewController).perform(on: navigationController, with: TransitionOptions(animated: false)) { completionCount += 1 }

        #expect(navigationController.topViewController === shownViewController)
        #expect(completionCount == 1)
        #expect(shownViewController.presentationCallbackCount == 1)
    }

    @Test("show completes once a push that UIKit postpones has been made")
    func postponedShowCompletesOnceMade() {
        let navigationController = SimulatedNavigationController(rootViewController: UIViewController())
        let otherTransitionCoordinator = SimulatedTransitionCoordinator()
        navigationController.simulatedTransitionCoordinator = otherTransitionCoordinator
        navigationController.changeOutcome = .postponed
        let shownViewController = PresentationRecordingViewController()
        var isShownAtCompletion: Bool?

        NavigationTransition.show(shownViewController).perform(on: navigationController, with: TransitionOptions(animated: false)) {
            isShownAtCompletion = navigationController.topViewController === shownViewController
        }
        #expect(isShownAtCompletion == nil)
        #expect(shownViewController.presentationCallbackCount == 0)

        otherTransitionCoordinator.finish()
        #expect(isShownAtCompletion == true)
        #expect(shownViewController.presentationCallbackCount == 1)
    }

    /// UIKit raises an exception for it.
    @Test("showing what is already on the stack completes and changes nothing")
    func showingWhatIsOnTheStackCompletes() {
        let rootViewController = PresentationRecordingViewController()
        let navigationController = SimulatedNavigationController(rootViewController: rootViewController)
        navigationController.repeatedPushCount = 0
        var completionCount = 0

        // From inside the navigation controller, too.
        BasicViewTransition.show(rootViewController).perform(on: navigationController, with: .default) { completionCount += 1 }
        BasicViewTransition.show(rootViewController).perform(on: rootViewController, with: .default) { completionCount += 1 }

        #expect(navigationController.repeatedPushCount == 0)
        #expect(completionCount == 2)
        #expect(rootViewController.presentationCallbackCount == 0)
    }

    // MARK: Outside a window

    @Test("outside a window, every change completes at once, animated or not", arguments: [true, false])
    func changesOutsideAWindowComplete(animated: Bool) {
        let viewControllers = (0..<4).map { _ in UIViewController() }
        let navigationController = UINavigationController()
        let options = TransitionOptions(animated: animated)
        var completionCount = 0
        func perform(_ transition: NavigationTransition) {
            transition.perform(on: navigationController, with: options) { completionCount += 1 }
        }

        perform(.set(viewControllers))
        #expect(navigationController.viewControllers == viewControllers)
        perform(.pop())
        #expect(navigationController.viewControllers == Array(viewControllers[0...2]))
        perform(.pop(to: viewControllers[1]))
        #expect(navigationController.viewControllers == Array(viewControllers[0...1]))
        perform(.popToRoot())
        #expect(navigationController.viewControllers == [viewControllers[0]])
        perform(.push(viewControllers[3]))
        #expect(navigationController.viewControllers == [viewControllers[0], viewControllers[3]])
        #expect(completionCount == 5)
    }

    /// UIKit puts off an animated change that follows another one outside a window, for example
    /// in the sidebar of a collapsed split view.
    @Test("outside a window, UIKit is asked not to animate, so a coordinator pushed after another change is shown and kept")
    func coordinatorPushedOutsideAWindowIsKept() {
        let navigationController = SimulatedNavigationController()
        let coordinator = TestNavigationCoordinator(rootViewController: navigationController)
        let pushedCoordinator = PresentationRecordingViewCoordinator()
        coordinator.performTransition(.set([UIViewController(), UIViewController()]))
        coordinator.performTransition(.pop())

        coordinator.performTransition(.push(pushedCoordinator), with: TransitionOptions(animated: true))

        #expect(navigationController.requestedAnimations.last == false)
        #expect(navigationController.topViewController === pushedCoordinator.rootViewController)
        #expect(pushedCoordinator.presentationCallbackCount == 1)
        #expect(coordinator.children.first === pushedCoordinator)
    }

    @Test("popping the only view controller completes and changes nothing")
    func poppingTheOnlyViewControllerCompletes() {
        let rootViewController = UIViewController()
        let navigationController = UINavigationController(rootViewController: rootViewController)
        var completionCount = 0

        NavigationTransition.multiple(.pop(), .popToRoot()).perform(on: navigationController, with: .default) { completionCount += 1 }

        #expect(navigationController.viewControllers == [rootViewController])
        #expect(completionCount == 1)
    }

    @Test("set delivers the presentation callback to everything on the new stack")
    func setPresentsTheWholeStack() {
        let navigationController = UINavigationController()
        let viewControllers = [PresentationRecordingViewController(), PresentationRecordingViewController()]

        NavigationTransition.set(viewControllers).perform(on: navigationController, with: .default, completion: nil)

        #expect(viewControllers.map(\.presentationCallbackCount) == [1, 1])
    }

    @Test("a push or pop that UIKit would raise an exception for completes and changes nothing")
    func impossibleChangesComplete() {
        let rootViewController = PresentationRecordingViewController()
        let navigationController = UINavigationController(rootViewController: rootViewController)
        var completionCount = 0

        NavigationTransition.push(rootViewController).perform(on: navigationController, with: .default) { completionCount += 1 }
        NavigationTransition.pop(to: UIViewController()).perform(on: navigationController, with: .default) { completionCount += 1 }

        #expect(navigationController.viewControllers == [rootViewController])
        #expect(rootViewController.presentationCallbackCount == 0)
        #expect(completionCount == 2)
    }

    @Test("an animation is set on the view controllers it is for, and nil leaves theirs alone")
    func animationIsSetOnTheViewControllers() {
        let animation = ViewControllerAnimation(presentation: TestTransitionAnimation(), dismissal: TestTransitionAnimation())
        let viewControllers = [UIViewController(), UIViewController()]
        let coordinator = TestNavigationCoordinator()

        coordinator.performTransition(.set(viewControllers, animation: animation))
        #expect(viewControllers.allSatisfy { $0.transitioningDelegate === animation })

        coordinator.performTransition(.pop())
        #expect(viewControllers[1].transitioningDelegate === animation)

        coordinator.performTransition(.push(viewControllers[1], animation: .default))
        #expect(viewControllers[1].transitioningDelegate === ViewControllerAnimation.default)
        #expect(viewControllers[0].transitioningDelegate === animation)
    }

    @Test("a transition reports the half of the animation it uses")
    func transitionReportsItsAnimation() {
        let presentationAnimation = TestTransitionAnimation()
        let dismissalAnimation = TestTransitionAnimation()
        let animation = ViewControllerAnimation(presentation: presentationAnimation, dismissal: dismissalAnimation)

        #expect(NavigationTransition.push(UIViewController(), animation: animation).animation === presentationAnimation)
        #expect(NavigationTransition.set([], animation: animation).animation === presentationAnimation)
        #expect(NavigationTransition.pop(animation: animation).animation === dismissalAnimation)
        #expect(NavigationTransition.pop(to: UIViewController(), animation: animation).animation === dismissalAnimation)
        #expect(NavigationTransition.popToRoot(animation: animation).animation === dismissalAnimation)
    }
}

// MARK: - Coordinator

@MainActor
@Suite("Navigation coordinator")
struct NavigationCoordinatorTests {
    @Test("the initial route is on the stack when the initializer returns")
    func initialRouteIsOnTheStack() {
        let rootViewController = UIViewController()

        let coordinator = TestNavigationCoordinator(rootViewController: .init(nibName: nil, bundle: nil), initialRoute: .initial) { _ in .set([rootViewController]) }

        #expect(coordinator.rootViewController.viewControllers == [rootViewController])
    }

    @Test("the root initializer pushes the presentable, which becomes a child")
    func rootInitializerPushes() {
        let childCoordinator = TestViewCoordinator()

        let coordinator = NavigationCoordinator<TestRoute>(root: childCoordinator)

        #expect(coordinator.rootViewController.viewControllers == [childCoordinator.rootViewController])
        #expect(coordinator.children.first === childCoordinator)
    }

    @Test("a coordinator the user has popped is no longer a child")
    func poppedCoordinatorIsPruned() {
        let coordinator = TestNavigationCoordinator(initialRoute: .initial) { _ in .push(UIViewController()) }
        let pushedCoordinator = TestViewCoordinator()
        coordinator.performTransition(.push(pushedCoordinator))
        #expect(coordinator.children.first === pushedCoordinator)

        // What UIKit does when the user swipes back.
        coordinator.rootViewController.popViewController(animated: false)
        coordinator.simulateDidShow()

        #expect(coordinator.children.isEmpty)
        #expect(pushedCoordinator.parent == nil)
    }

    @Test("showing a view controller prunes up to the root coordinator")
    func didShowPrunesUpToTheRoot() {
        let parentCoordinator = TestViewCoordinator()
        let coordinator = TestNavigationCoordinator()
        parentCoordinator.rootViewController.addChild(coordinator.rootViewController)
        parentCoordinator.addChild(coordinator)
        parentCoordinator.addChild(TestViewCoordinator())

        coordinator.rootViewController.viewControllers = [UIViewController()]
        coordinator.simulateDidShow()

        #expect(parentCoordinator.children.count == 1)
        #expect(parentCoordinator.children.first === coordinator)
    }

    @Test("coordinators sharing a navigation controller share its delegate, and each prunes its children")
    func sharedNavigationControllerServesBothCoordinators() {
        let parentCoordinator = TestNavigationCoordinator(initialRoute: .initial) { _ in .push(UIViewController()) }
        let childCoordinator = TestNavigationCoordinator(rootViewController: parentCoordinator.rootViewController)
        parentCoordinator.addChild(childCoordinator)
        let pushedCoordinator = TestViewCoordinator()
        childCoordinator.performTransition(.push(pushedCoordinator))
        #expect(childCoordinator.children.count == 1)

        parentCoordinator.rootViewController.popViewController(animated: false)
        parentCoordinator.simulateDidShow()

        #expect(childCoordinator.animationDelegate === parentCoordinator.animationDelegate)
        #expect(childCoordinator.children.isEmpty)
        #expect(parentCoordinator.children.first === childCoordinator)
    }

    @Test("a coordinator sharing a navigation controller with one further up is kept until removed, and an unrelated one is pruned")
    func sharingCoordinatorIsKeptUntilRemoved() {
        let rootCoordinator = TestNavigationCoordinator()
        let middleCoordinator = KeptViewCoordinator()
        let sharingCoordinator = TestNavigationCoordinator(rootViewController: rootCoordinator.rootViewController)
        let unrelatedCoordinator = TestNavigationCoordinator()
        rootCoordinator.addChild(middleCoordinator)
        middleCoordinator.addChild(sharingCoordinator)
        middleCoordinator.addChild(unrelatedCoordinator)

        middleCoordinator.trigger(.next)
        #expect(middleCoordinator.children.count == 1)
        #expect(middleCoordinator.children.first === sharingCoordinator)

        sharingCoordinator.removeFromParent()
        #expect(middleCoordinator.children.isEmpty)
        #expect(sharingCoordinator.isRemovableFromParent)
    }

    @Test("the navigation controller keeps its delegate when the coordinator is gone")
    func delegateOutlivesTheCoordinator() {
        let navigationController = UINavigationController()
        func createAndReleaseCoordinator() {
            _ = TestNavigationCoordinator(rootViewController: navigationController)
        }

        createAndReleaseCoordinator()

        #expect(navigationController.delegate is NavigationAnimationDelegate)
    }
}

// MARK: - Delegate

@MainActor
@Suite("Navigation animation delegate")
struct NavigationAnimationDelegateTests {
    @Test("the application's delegate receives what the navigation controller reports")
    func forwardsToTheDelegate() {
        let coordinator = TestNavigationCoordinator()
        let delegate = RecordingNavigationDelegate()
        coordinator.delegate = delegate
        let navigationController = coordinator.rootViewController
        let animationDelegate = coordinator.animationDelegate
        let viewController = UIViewController()

        animationDelegate.navigationController(navigationController, willShow: viewController, animated: true)
        animationDelegate.navigationController(navigationController, didShow: viewController, animated: true)
        let animationController = animationDelegate.navigationController(navigationController, animationControllerFor: .push, from: UIViewController(), to: viewController)
        let interactionController = animationDelegate.navigationController(navigationController, interactionControllerFor: PlainAnimator())

        #expect(delegate.receivedMethods == ["willShow", "didShow", "animationController", "interactionController"])
        #expect(animationController === delegate.animator)
        #expect(interactionController === delegate.interactionController)
    }

    @Test("a delegate the navigation controller already had keeps receiving callbacks")
    func adoptsThePreviousDelegate() {
        let navigationController = UINavigationController()
        let delegate = RecordingNavigationDelegate()
        navigationController.delegate = delegate

        let coordinator = TestNavigationCoordinator(rootViewController: navigationController)

        #expect(navigationController.delegate === coordinator.animationDelegate)
        #expect(coordinator.delegate === delegate)
    }

    @Test("a custom animation delegate that is already set is used as it is")
    func keepsACustomAnimationDelegate() {
        let animationDelegate = NavigationAnimationDelegate()
        let navigationController = UINavigationController()
        navigationController.delegate = animationDelegate

        let coordinator = TestNavigationCoordinator(rootViewController: navigationController)

        #expect(coordinator.animationDelegate === animationDelegate)
        #expect(navigationController.delegate === animationDelegate)
        #expect(coordinator.delegate == nil)
    }

    @Test("a view controller's own animation comes before the delegate's")
    func viewControllerAnimationComesFirst() {
        let coordinator = TestNavigationCoordinator()
        let delegate = RecordingNavigationDelegate()
        coordinator.delegate = delegate
        let presentationAnimation = TestTransitionAnimation()
        let dismissalAnimation = TestTransitionAnimation()
        let animation = ViewControllerAnimation(presentation: presentationAnimation, dismissal: dismissalAnimation)
        let animatedViewController = UIViewController()
        animatedViewController.transitioningDelegate = animation
        func animationController(for operation: UINavigationController.Operation, from source: UIViewController, to destination: UIViewController) -> AnyObject? {
            coordinator.animationDelegate.navigationController(coordinator.rootViewController, animationControllerFor: operation, from: source, to: destination)
        }

        // The view controller references its animation weakly.
        withExtendedLifetime(animation) {
            #expect(animationController(for: .push, from: UIViewController(), to: animatedViewController) === presentationAnimation)
            #expect(animationController(for: .pop, from: animatedViewController, to: UIViewController()) === dismissalAnimation)
        }
        #expect(delegate.receivedMethods.isEmpty)
        #expect(animationController(for: .pop, from: UIViewController(), to: animatedViewController) === delegate.animator)
    }

    /// A method added to the protocol by a later SDK would otherwise never reach the
    /// application's delegate.
    @Test("every method of the SDK's delegate protocol is implemented")
    func implementsTheWholeProtocol() throws {
        let delegateProtocol = try #require(objc_getProtocol("UINavigationControllerDelegate"))
        var methodCount: UInt32 = 0
        let methods = try #require(protocol_copyMethodDescriptionList(delegateProtocol, false, true, &methodCount))
        defer { free(methods) }
        #expect(methodCount > 0)

        for methodIndex in 0..<Int(methodCount) {
            guard let selector = methods[methodIndex].name else { continue }
            #expect(NavigationAnimationDelegate.instancesRespond(to: selector), "\(NSStringFromSelector(selector)) is not forwarded")
        }
    }

    // MARK: Claiming the animation method

    // UIKit refuses its own pop gestures while the delegate implements that method, whatever it
    // returns.

    private static let animationSelector = #selector((any UINavigationControllerDelegate).navigationController(_:animationControllerFor:from:to:))

    /// Whether UIKit's pop gestures accept touches as far as the delegate is concerned. `nil` when
    /// UIKit no longer has the method that decides it.
    private func allowsSystemPopGestures(_ navigationController: UINavigationController) -> Bool? {
        let key = "_shouldUseBuiltinInteractionController"
        guard navigationController.responds(to: Selector((key))) else { return nil }
        return navigationController.value(forKey: key) as? Bool
    }

    @Test("without a custom animation, UIKit is not told of the animation method, and keeps its pop gestures")
    func animationMethodIsNotClaimedByDefault() {
        let coordinator = TestNavigationCoordinator()
        coordinator.performTransition(.set([UIViewController(), UIViewController()]))
        coordinator.performTransition(.push(UIViewController(), animation: .default))
        coordinator.simulateDidShow()

        #expect(!coordinator.animationDelegate.responds(to: Self.animationSelector))
        #expect(allowsSystemPopGestures(coordinator.rootViewController) != false)
    }

    @Test("the animation method is claimed for a custom push, and until a page with a custom dismissal is gone", arguments: [true, false])
    func animationMethodIsClaimedForACustomAnimation(hasDismissalAnimation: Bool) {
        let animation = ViewControllerAnimation(presentation: TestTransitionAnimation(), dismissal: hasDismissalAnimation ? TestTransitionAnimation() : nil)
        let navigationController = SimulatedNavigationController(rootViewController: UIViewController())
        let coordinator = TestNavigationCoordinator(rootViewController: navigationController)
        let pushedViewController = UIViewController()
        pushedViewController.transitioningDelegate = animation
        let transitionCoordinator = SimulatedTransitionCoordinator()
        navigationController.transitionCoordinatorOfNextChange = transitionCoordinator
        var isClaimedDuringPush: Bool?

        // What `.push` does in a window. UIKit asks for the animation later than in this call.
        coordinator.performTransition(NavigationTransition(presentables: [pushedViewController]) { context, completion in
            context.viewController.changeStackForTransition(showing: [pushedViewController], animated: true, completion: completion) { isAnimated in
                isClaimedDuringPush = coordinator.animationDelegate.responds(to: Self.animationSelector)
                context.viewController.pushViewController(pushedViewController, animated: isAnimated)
            }
        })
        #expect(isClaimedDuringPush == true)
        #expect(coordinator.animationDelegate.responds(to: Self.animationSelector))
        #expect(allowsSystemPopGestures(navigationController) != true)

        navigationController.simulatedTransitionCoordinator = nil
        transitionCoordinator.finish()
        coordinator.simulateDidShow()
        #expect(coordinator.animationDelegate.responds(to: Self.animationSelector) == hasDismissalAnimation)

        withExtendedLifetime(animation) {
            coordinator.performTransition(.pop())
            coordinator.simulateDidShow()
        }
        #expect(!coordinator.animationDelegate.responds(to: Self.animationSelector))
        #expect(allowsSystemPopGestures(navigationController) != false)
    }

    @Test("the animation method is claimed while the application's delegate has it")
    func animationMethodFollowsTheDelegate() {
        let coordinator = TestNavigationCoordinator()
        let animatingDelegate = RecordingNavigationDelegate()
        coordinator.delegate = animatingDelegate
        #expect(coordinator.animationDelegate.responds(to: Self.animationSelector))

        let plainDelegate = PlainNavigationDelegate()
        coordinator.delegate = plainDelegate
        #expect(!coordinator.animationDelegate.responds(to: Self.animationSelector))
        withExtendedLifetime((animatingDelegate, plainDelegate)) {}
    }

    @Test("a subclass that overrides the animation method is always asked")
    func animationMethodIsClaimedForAnOverride() {
        let navigationController = UINavigationController()
        let animationDelegate = OverridingAnimationDelegate()
        navigationController.delegate = animationDelegate
        let coordinator = TestNavigationCoordinator(rootViewController: navigationController)
        coordinator.simulateDidShow()

        #expect(animationDelegate.responds(to: Self.animationSelector))
    }

    #if !os(tvOS)
    @Test("the orientation methods are only claimed when the application's delegate has them, and UIKit is told when that changes")
    func orientationMethodsFollowTheDelegate() {
        let selector = #selector(NavigationAnimationDelegate.navigationControllerSupportedInterfaceOrientations(_:))
        let navigationController = SimulatedNavigationController()
        let coordinator = TestNavigationCoordinator(rootViewController: navigationController)
        #expect(!coordinator.animationDelegate.responds(to: selector))

        let orientationDelegate = OrientationNavigationDelegate()
        coordinator.delegate = orientationDelegate
        withExtendedLifetime(orientationDelegate) {
            #expect(coordinator.animationDelegate.responds(to: selector))
            #expect(coordinator.animationDelegate.navigationControllerSupportedInterfaceOrientations(navigationController) == .landscapeLeft)
        }

        let recordingDelegate = RecordingNavigationDelegate()
        coordinator.delegate = recordingDelegate
        #expect(!coordinator.animationDelegate.responds(to: selector))

        // UIKit asks which methods there are when a different delegate is set, and only then.
        #expect(navigationController.assignedDelegates == [.other, .none, .other, .none, .other])
        #expect(navigationController.delegate === coordinator.animationDelegate)
    }
    #endif
}

#if !os(tvOS)

// MARK: - Pop gesture

@MainActor
@Suite("Interactive pop gesture")
struct InteractivePopGestureTests {
    /// A navigation controller with two view controllers, and a handler for a stand-in of its
    /// pop gesture recognizer.
    @MainActor
    private struct Fixture {
        let navigationController = SimulatedNavigationController()
        let coordinator: TestNavigationCoordinator
        let gestureRecognizer = SimulatedPanGestureRecognizer()
        let systemDelegate = SystemPopGestureDelegate()
        let gestureView = UIView(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        let handler: InteractivePopGestureHandler
        /// Retained here, because view controllers reference their animation weakly.
        let animation: ViewControllerAnimation?

        init(animation: ViewControllerAnimation? = nil) {
            self.animation = animation
            coordinator = TestNavigationCoordinator(rootViewController: navigationController)
            navigationController.view.frame = gestureView.frame
            navigationController.viewControllers = [UIViewController(), UIViewController()]
            navigationController.topViewController?.transitioningDelegate = animation
            gestureView.addGestureRecognizer(gestureRecognizer)
            gestureRecognizer.delegate = systemDelegate
            handler = InteractivePopGestureHandler(gestureRecognizer: gestureRecognizer, animationDelegate: coordinator.animationDelegate)
            handler.takeOver()
            gestureRecognizer.targetChanges = []
            // The pop's own, which UIKit makes interactive.
            navigationController.transitionCoordinatorOfNextChange = SimulatedTransitionCoordinator(isInteractive: true)
        }

        /// Sends the action UIKit would send for a new state.
        func send(_ state: UIGestureRecognizer.State, translation: CGFloat, velocity: CGFloat = 0) {
            gestureRecognizer.simulatedState = state
            gestureRecognizer.simulatedTranslation = translation
            gestureRecognizer.simulatedVelocity = velocity
            gestureRecognizer.sendToLastTarget()
        }
    }

    @Test("without a custom animation, UIKit's target performs the pop")
    func systemAnimationIsLeftToUIKit() {
        let fixture = Fixture()

        #expect(fixture.gestureRecognizer.delegate === fixture.handler)
        #expect(fixture.handler.gestureRecognizerShouldBegin(fixture.gestureRecognizer))
        #expect(fixture.gestureRecognizer.targetChanges.isEmpty)

        fixture.systemDelegate.allowsBeginning = false
        #expect(!fixture.handler.gestureRecognizerShouldBegin(fixture.gestureRecognizer))
    }

    @Test("without a back button, only a custom animation can be swiped")
    func hiddenBackButtonBlocksTheSystemAnimation() {
        let fixture = Fixture()
        fixture.navigationController.topViewController?.navigationItem.hidesBackButton = true
        #expect(!fixture.handler.gestureRecognizerShouldBegin(fixture.gestureRecognizer))

        let animation = ViewControllerAnimation(presentation: nil, dismissal: RecordingTransitionAnimation())
        fixture.navigationController.topViewController?.transitioningDelegate = animation
        withExtendedLifetime(animation) {
            #expect(fixture.handler.gestureRecognizerShouldBegin(fixture.gestureRecognizer))
        }
    }

    @Test("a swipe with a custom animation pops, drives the animation and finishes past the threshold")
    func customAnimationFollowsTheGesture() {
        let dismissalAnimation = RecordingTransitionAnimation()
        let animation = ViewControllerAnimation(presentation: nil, dismissal: dismissalAnimation)
        let fixture = Fixture(animation: animation)

        #expect(fixture.handler.gestureRecognizerShouldBegin(fixture.gestureRecognizer))
        #expect(fixture.gestureRecognizer.targetChanges == [.removed(fixture.systemDelegate), .added(fixture.handler)])
        fixture.send(.began, translation: 0)
        fixture.send(.changed, translation: 100)
        fixture.send(.ended, translation: 240)

        #expect(fixture.navigationController.viewControllers.count == 1)
        #expect(dismissalAnimation.events == ["start", "update 0.25", "finish", "cleanup"])
    }

    @Test("a short, slow swipe cancels, and a fast one finishes", arguments: [(10.0, "cancel"), (1000.0, "finish")])
    func velocityDecidesShortSwipes(velocity: Double, expectedOutcome: String) {
        let dismissalAnimation = RecordingTransitionAnimation()
        let animation = ViewControllerAnimation(presentation: nil, dismissal: dismissalAnimation)
        let fixture = Fixture(animation: animation)

        #expect(fixture.handler.gestureRecognizerShouldBegin(fixture.gestureRecognizer))
        fixture.send(.began, translation: 0)
        fixture.send(.ended, translation: 40, velocity: velocity)

        #expect(dismissalAnimation.events == ["start", expectedOutcome, "cleanup"])
    }

    @Test("a swipe that ends after its animation was started again leaves the new transition alone")
    func endedSwipeLeavesAnotherTransitionAlone() {
        let dismissalAnimation = RecordingTransitionAnimation()
        let animation = ViewControllerAnimation(presentation: nil, dismissal: dismissalAnimation)
        let fixture = Fixture(animation: animation)
        #expect(fixture.handler.gestureRecognizerShouldBegin(fixture.gestureRecognizer))
        fixture.send(.began, translation: 0)
        // Another navigation controller's pop, which uses the same animation.
        dismissalAnimation.start()

        fixture.send(.changed, translation: 100)
        fixture.send(.ended, translation: 240)

        #expect(dismissalAnimation.events == ["start", "start"])
        #expect(dismissalAnimation.interactionController != nil)
    }

    @Test("in a right-to-left layout, swiping left pops")
    func rightToLeftLayoutIsMirrored() {
        let dismissalAnimation = RecordingTransitionAnimation()
        let animation = ViewControllerAnimation(presentation: nil, dismissal: dismissalAnimation)
        let fixture = Fixture(animation: animation)
        fixture.gestureView.semanticContentAttribute = .forceRightToLeft

        fixture.gestureRecognizer.simulatedVelocity = 50
        #expect(!fixture.handler.gestureRecognizerShouldBegin(fixture.gestureRecognizer))
        fixture.gestureRecognizer.simulatedVelocity = -50
        #expect(fixture.handler.gestureRecognizerShouldBegin(fixture.gestureRecognizer))
        fixture.send(.began, translation: 0)
        fixture.send(.changed, translation: -200)

        #expect(dismissalAnimation.events == ["start", "update 0.5"])
    }

    @Test("a swipe does not begin on the last view controller or during a transition")
    func swipeIsRefusedWhenNothingCanBePopped() {
        let animation = ViewControllerAnimation(presentation: nil, dismissal: RecordingTransitionAnimation())
        let fixture = Fixture(animation: animation)

        fixture.navigationController.simulatedTransitionCoordinator = SimulatedTransitionCoordinator()
        #expect(!fixture.handler.gestureRecognizerShouldBegin(fixture.gestureRecognizer))

        fixture.navigationController.simulatedTransitionCoordinator = nil
        fixture.navigationController.viewControllers.removeFirst()
        #expect(!fixture.handler.gestureRecognizerShouldBegin(fixture.gestureRecognizer))
    }

    @Test("handing back restores UIKit's target and delegate")
    func handingBackRestoresUIKit() {
        let animation = ViewControllerAnimation(presentation: nil, dismissal: RecordingTransitionAnimation())
        let fixture = Fixture(animation: animation)
        #expect(fixture.handler.gestureRecognizerShouldBegin(fixture.gestureRecognizer))
        fixture.gestureRecognizer.targetChanges = []

        fixture.handler.handBack()

        #expect(fixture.gestureRecognizer.delegate === fixture.systemDelegate)
        #expect(fixture.gestureRecognizer.targetChanges == [.removed(fixture.handler), .added(fixture.systemDelegate)])
    }

    @Test("a delegate that is not UIKit's is left alone")
    func applicationDelegateIsLeftAlone() {
        let gestureRecognizer = SimulatedPanGestureRecognizer()
        let applicationDelegate = PlainGestureDelegate()
        gestureRecognizer.delegate = applicationDelegate
        let handler = InteractivePopGestureHandler(gestureRecognizer: gestureRecognizer, animationDelegate: NavigationAnimationDelegate())

        handler.takeOver()

        #expect(gestureRecognizer.delegate === applicationDelegate)
    }
}

#endif

// MARK: - Stand-ins

@MainActor
private final class TestNavigationCoordinator: NavigationCoordinator<TestRoute> {
    private let transitionProvider: @MainActor (TestRoute) -> NavigationTransition

    init(
        rootViewController: UINavigationController? = nil,
        initialRoute: TestRoute? = nil,
        transitionProvider: @escaping @MainActor (TestRoute) -> NavigationTransition = { _ in .none() }
    ) {
        self.transitionProvider = transitionProvider
        super.init(rootViewController: rootViewController ?? UINavigationController(), initialRoute: initialRoute)
    }

    override func prepareTransition(for route: TestRoute) -> NavigationTransition {
        transitionProvider(route)
    }

    /// Reports the top view controller as shown, which UIKit does only in a window.
    func simulateDidShow() {
        guard let topViewController = rootViewController.topViewController else { return }
        rootViewController.delegate?.navigationController?(rootViewController, didShow: topViewController, animated: true)
    }
}

/// A navigation controller that reports the transition the test gives it, and records what it
/// is asked to do.
private final class SimulatedNavigationController: UINavigationController {
    enum AssignedDelegate {
        case none
        case other
    }

    /// What a push leads to.
    enum ChangeOutcome {
        case made
        /// The stack changes once the transition in progress has ended.
        case postponed
        case refused
    }

    var changeOutcome = ChangeOutcome.made
    var simulatedTransitionCoordinator: SimulatedTransitionCoordinator?

    /// The transition that the next change starts.
    var transitionCoordinatorOfNextChange: SimulatedTransitionCoordinator?

    /// How often it was asked to push what is on the stack. UIKit raises an exception then.
    var repeatedPushCount = 0
    private(set) var requestedAnimations: [Bool] = []
    private(set) var assignedDelegates: [AssignedDelegate] = []

    override var transitionCoordinator: (any UIViewControllerTransitionCoordinator)? { simulatedTransitionCoordinator }

    override var delegate: (any UINavigationControllerDelegate)? {
        didSet { assignedDelegates.append(delegate == nil ? .none : .other) }
    }

    override func pushViewController(_ viewController: UIViewController, animated: Bool) {
        requestedAnimations.append(animated)
        guard !viewControllers.contains(viewController) else {
            repeatedPushCount += 1
            return
        }
        switch changeOutcome {
        case .made:
            super.pushViewController(viewController, animated: animated)
            startTransitionOfNextChange()
        case .postponed:
            simulatedTransitionCoordinator?.animate(alongsideTransition: nil) { _ in
                self.pushAfterTransition(viewController)
            }
        case .refused:
            break
        }
    }

    override func popViewController(animated: Bool) -> UIViewController? {
        let poppedViewController = super.popViewController(animated: animated)
        startTransitionOfNextChange()
        return poppedViewController
    }

    private func startTransitionOfNextChange() {
        guard let transitionCoordinatorOfNextChange else { return }
        simulatedTransitionCoordinator = transitionCoordinatorOfNextChange
        self.transitionCoordinatorOfNextChange = nil
    }

    private func pushAfterTransition(_ viewController: UIViewController) {
        simulatedTransitionCoordinator = transitionCoordinatorOfNextChange
        transitionCoordinatorOfNextChange = nil
        super.pushViewController(viewController, animated: false)
    }
}

private final class PlainNavigationDelegate: NSObject, UINavigationControllerDelegate {}

private final class OverridingAnimationDelegate: NavigationAnimationDelegate {
    override func navigationController(
        _ navigationController: UINavigationController,
        animationControllerFor operation: UINavigationController.Operation,
        from sourceViewController: UIViewController,
        to destinationViewController: UIViewController
    ) -> (any UIViewControllerAnimatedTransitioning)? {
        PlainAnimator()
    }
}

private final class PlainAnimator: NSObject, UIViewControllerAnimatedTransitioning {
    func transitionDuration(using transitionContext: (any UIViewControllerContextTransitioning)?) -> TimeInterval { 0 }
    func animateTransition(using transitionContext: any UIViewControllerContextTransitioning) {}
}

private final class RecordingNavigationDelegate: NSObject, UINavigationControllerDelegate {
    let animator = PlainAnimator()
    let interactionController = UIPercentDrivenInteractiveTransition()
    private(set) var receivedMethods: [String] = []

    func navigationController(_ navigationController: UINavigationController, willShow viewController: UIViewController, animated: Bool) {
        receivedMethods.append("willShow")
    }

    func navigationController(_ navigationController: UINavigationController, didShow viewController: UIViewController, animated: Bool) {
        receivedMethods.append("didShow")
    }

    func navigationController(
        _ navigationController: UINavigationController,
        animationControllerFor operation: UINavigationController.Operation,
        from sourceViewController: UIViewController,
        to destinationViewController: UIViewController
    ) -> (any UIViewControllerAnimatedTransitioning)? {
        receivedMethods.append("animationController")
        return animator
    }

    func navigationController(
        _ navigationController: UINavigationController,
        interactionControllerFor animationController: any UIViewControllerAnimatedTransitioning
    ) -> (any UIViewControllerInteractiveTransitioning)? {
        receivedMethods.append("interactionController")
        return interactionController
    }
}

#if !os(tvOS)
private final class OrientationNavigationDelegate: NSObject, UINavigationControllerDelegate {
    func navigationControllerSupportedInterfaceOrientations(_ navigationController: UINavigationController) -> UIInterfaceOrientationMask {
        .landscapeLeft
    }
}

/// Stands in for UIKit's own delegate and target of a pop gesture recognizer.
private final class SystemPopGestureDelegate: NSObject, UIGestureRecognizerDelegate {
    var allowsBeginning = true

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        allowsBeginning
    }

    @objc
    func handleNavigationTransition(_ gestureRecognizer: UIGestureRecognizer) {}
}

private final class PlainGestureDelegate: NSObject, UIGestureRecognizerDelegate {}

private final class SimulatedPanGestureRecognizer: UIPanGestureRecognizer {
    enum TargetChange: Equatable {
        case added(NSObject)
        case removed(NSObject)
    }

    var simulatedState = UIGestureRecognizer.State.possible
    var simulatedTranslation: CGFloat = 0
    var simulatedVelocity: CGFloat = 0
    var targetChanges: [TargetChange] = []
    private var lastTarget: (target: NSObject, action: Selector)?

    override var state: UIGestureRecognizer.State {
        get { simulatedState }
        set { simulatedState = newValue }
    }

    override func translation(in view: UIView?) -> CGPoint { CGPoint(x: simulatedTranslation, y: 0) }
    override func velocity(in view: UIView?) -> CGPoint { CGPoint(x: simulatedVelocity, y: 0) }

    override func addTarget(_ target: Any, action: Selector) {
        super.addTarget(target, action: action)
        guard let target = target as? NSObject else { return }
        targetChanges.append(.added(target))
        lastTarget = (target: target, action: action)
    }

    override func removeTarget(_ target: Any?, action: Selector?) {
        super.removeTarget(target, action: action)
        guard let target = target as? NSObject else { return }
        targetChanges.append(.removed(target))
    }

    func sendToLastTarget() {
        guard let lastTarget else { return }
        lastTarget.target.perform(lastTarget.action, with: self)
    }
}

/// An animation that records what drives it.
private final class RecordingTransitionAnimation: NSObject, TransitionAnimation {
    private final class RecordingInteractionController: UIPercentDrivenInteractiveTransition {
        var onEvent: (String) -> Void = { _ in }

        override func update(_ percentComplete: CGFloat) { onEvent("update \(percentComplete)") }
        override func cancel() { onEvent("cancel") }
        override func finish() { onEvent("finish") }
    }

    private(set) var events: [String] = []
    private(set) var interactionController: (any PercentDrivenInteractionController)?

    func start() {
        events.append("start")
        let interactionController = RecordingInteractionController()
        interactionController.onEvent = { [weak self] in self?.events.append($0) }
        self.interactionController = interactionController
    }

    func cleanup() {
        events.append("cleanup")
        interactionController = nil
    }

    func transitionDuration(using transitionContext: (any UIViewControllerContextTransitioning)?) -> TimeInterval { 0 }
    func animateTransition(using transitionContext: any UIViewControllerContextTransitioning) {}
}
#endif

#endif
