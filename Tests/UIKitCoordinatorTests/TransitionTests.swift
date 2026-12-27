#if canImport(UIKit)

import Testing
import UIKit
import UIKitCoordinator

/// Something a transition can be performed on that has nothing to do with user interface.
private final class PlainTarget {}

private final class FormerNameViewController: UIViewController {
    var isPerformed = false
}

// `ViewController` is what `Target` was called in 0.1.0. Deprecated itself, so that using the
// deprecated name does not warn.
@available(*, deprecated)
extension Transition where ViewController == FormerNameViewController {
    fileprivate static func markPerformed() -> Self {
        Self { context, completion in
            context.viewController.isPerformed = true
            completion()
        }
    }
}

@MainActor
@Suite("Transitions")
struct TransitionTests {
    // MARK: Completion discipline

    @Test("a completion that is never called is reported")
    func droppedCompletionIsReported() {
        let violations = recordingViolations {
            BasicViewTransition { _, _ in }.perform(on: UIViewController(), with: .default) {}
        }

        #expect(violations == [.droppedWithoutCalling])
    }

    @Test("a completion called twice is reported and forwarded once")
    func doubleCompletionIsReported() {
        var completionCount = 0
        let violations = recordingViolations {
            BasicViewTransition { _, completion in
                completion()
                completion()
            }.perform(on: UIViewController(), with: .default) { completionCount += 1 }
        }

        #expect(violations == [.calledMoreThanOnce])
        #expect(completionCount == 1)
    }

    // MARK: Composing

    @Test("the steps of multiple run in order, each after the previous one completed")
    func multipleRunsStepsInOrder() {
        var events: [String] = []
        let driver = ManualTransitionDriver()
        let lastStep = BasicViewTransition { _, completion in
            events.append("last step")
            completion()
        }

        BasicViewTransition.multiple(
            driver.makeTransition(),
            .perform { events.append("action") },
            .none(),
            lastStep
        ).perform(on: UIViewController(), with: .default) { events.append("completion") }
        #expect(events.isEmpty)

        driver.finish()
        #expect(events == ["action", "last step", "completion"])
    }

    @Test("multiple shows what every step shows, and uses the last animation")
    func multipleCombinesPresentablesAndAnimation() {
        let firstViewController = UIViewController()
        let secondViewController = UIViewController()
        let firstAnimation = TestTransitionAnimation()
        let secondAnimation = TestTransitionAnimation()

        let transition = BasicViewTransition.multiple(
            .present(firstViewController, animation: ViewControllerAnimation(presentation: firstAnimation, dismissal: nil)),
            .present(secondViewController, animation: ViewControllerAnimation(presentation: secondAnimation, dismissal: nil)),
            .none()
        )

        #expect(transition.presentables.compactMap { $0 as? UIViewController } == [firstViewController, secondViewController])
        #expect(transition.animation === secondAnimation)
    }

    @Test("route performs on the other coordinator, makes it a child, and reports the route there")
    func routeRunsOnTheOtherCoordinator() {
        let routedRootViewController = UIViewController()
        var targetedViewController: UIViewController?
        let routedCoordinator = TestViewCoordinator(rootViewController: routedRootViewController) { _ in
            BasicViewTransition { context, completion in
                targetedViewController = context.viewController
                completion()
            }
        }
        var completedRoutes: [TestRoute] = []
        _ = routedCoordinator.addCompletedRouteObserver { completedRoutes.append($0) }
        let coordinator = TestViewCoordinator()
        coordinator.rootViewController.addChild(routedRootViewController)

        coordinator.performTransition(.route(.next, on: routedCoordinator))

        #expect(targetedViewController === routedRootViewController)
        #expect(completedRoutes == [.next])
        #expect(coordinator.children.first === routedCoordinator)
    }

    @Test("trigger hands the route to a router")
    func triggerHandsTheRouteToARouter() {
        let router = TriggerOnlyRouter()
        var completionCount = 0

        BasicViewTransition.trigger(TestRoute.next, on: router).perform(on: UIViewController(), with: .default) { completionCount += 1 }

        #expect(router.triggeredRoutes == [.next])
        #expect(completionCount == 1)
    }

    @Test("perform(_:on:) targets the given view controller")
    func performTargetsAnotherViewController() {
        let otherViewController = UIViewController()
        var targetedViewController: UIViewController?
        let innerTransition = BasicViewTransition { context, completion in
            targetedViewController = context.viewController
            completion()
        }

        BasicViewTransition.perform(innerTransition, on: otherViewController).perform(on: UIViewController(), with: .default, completion: nil)

        #expect(targetedViewController === otherViewController)
    }

    // MARK: Targets other than view controllers

    @Test("multiple, perform and none work on any object, and every step gets it")
    func composingWorksOnAnyObject() {
        let target = PlainTarget()
        var events: [String] = []
        func makeStep(_ name: String) -> Transition<PlainTarget> {
            Transition { context, completion in
                #expect(context.target === target)
                #expect(!context.options.animated)
                events.append(name)
                completion()
            }
        }

        Transition<PlainTarget>.multiple(
            makeStep("first step"),
            .none(),
            .perform { events.append("action") },
            .multiple([makeStep("nested step")]),
            makeStep("last step")
        ).perform(on: target, with: TransitionOptions(animated: false)) { events.append("completion") }

        #expect(events == ["first step", "action", "nested step", "last step", "completion"])
    }

    @Test("route and trigger work in a transition on any object")
    func routingWorksOnAnyObject() {
        let router = TriggerOnlyRouter()
        let coordinator = HookRecordingViewCoordinator()
        var completionCount = 0

        Transition<PlainTarget>.multiple(
            .trigger(TestRoute.initial, on: router),
            .route(.next, on: coordinator)
        ).perform(on: PlainTarget(), with: .default) { completionCount += 1 }

        #expect(router.triggeredRoutes == [.initial])
        #expect(coordinator.hookRoutes == [.next])
        #expect(completionCount == 1)
    }

    @Test("perform(_:on:) takes the type of the transition from the target")
    func performInfersTheTypeOfTheTransition() {
        let navigationController = UINavigationController()
        let pushedViewController = UIViewController()
        var completionCount = 0

        BasicViewTransition.multiple(
            .perform(.set([UIViewController()]), on: navigationController),
            .perform(.push(pushedViewController), on: navigationController)
        ).perform(on: UIViewController(), with: TransitionOptions(animated: false)) { completionCount += 1 }

        #expect(navigationController.viewControllers.count == 2)
        #expect(navigationController.topViewController === pushedViewController)
        #expect(completionCount == 1)
    }

    @Test("perform(_:on:) runs a transition on a target of another type")
    func performTargetsAnObjectOfAnotherType() {
        let plainTarget = PlainTarget()
        let viewController = UIViewController()
        var targets: [AnyObject] = []
        let plainTransition = Transition<PlainTarget> { context, completion in
            targets.append(context.target)
            completion()
        }
        let viewTransition = BasicViewTransition { context, completion in
            targets.append(context.target)
            completion()
        }

        BasicViewTransition.perform(plainTransition, on: plainTarget).perform(on: UIViewController(), with: .default, completion: nil)
        Transition<PlainTarget>.perform(viewTransition, on: viewController).perform(on: PlainTarget(), with: .default, completion: nil)

        #expect(targets.count == 2)
        #expect(targets.first === plainTarget)
        #expect(targets.last === viewController)
    }

    @Test("the context's target and viewController are the same view controller, with its own type")
    func contextOffersTheViewController() {
        let navigationController = UINavigationController()
        var contextViewController: UINavigationController?
        var contextTarget: UINavigationController?

        NavigationTransition { context, completion in
            contextViewController = context.viewController
            contextTarget = context.target
            completion()
        }.perform(on: navigationController, with: .default, completion: nil)

        #expect(contextViewController === navigationController)
        #expect(contextTarget === navigationController)
    }

    // Deprecated itself, so that using the deprecated name does not warn.
    @available(*, deprecated)
    @Test("an extension that uses the former name of Target still works")
    func extensionWithTheFormerNameWorks() {
        let viewController = FormerNameViewController()

        Transition<FormerNameViewController>.markPerformed().perform(on: viewController, with: .default, completion: nil)

        #expect(viewController.isPerformed)
    }

    // MARK: Embedding

    @Test("embed replaces what the container view held, and delivers presented(from:)")
    func embedReplacesByDefault() {
        let containerViewController = UIViewController()
        let firstViewController = UIViewController()
        let secondViewController = PresentationRecordingViewController()
        let coordinator = TestViewCoordinator()

        coordinator.performTransition(.embed(firstViewController, in: containerViewController))
        #expect(containerViewController.children == [firstViewController])

        coordinator.performTransition(.embed(secondViewController, in: containerViewController))
        #expect(containerViewController.children == [secondViewController])
        #expect(containerViewController.view.subviews == [secondViewController.view])
        #expect(firstViewController.parent == nil)
        #expect(secondViewController.presentationCallbackCount == 1)
        #expect(secondViewController.lastPresentationContext as? UIViewController === containerViewController)
    }

    @Test("embed keeps what the container view held when told to")
    func embedKeepsWhenNotReplacing() {
        let containerViewController = UIViewController()
        let firstViewController = UIViewController()
        let secondViewController = UIViewController()
        let coordinator = TestViewCoordinator()

        coordinator.performTransition(.embed(firstViewController, in: containerViewController))
        coordinator.performTransition(.embed(secondViewController, in: containerViewController, replacing: false))

        #expect(containerViewController.children == [firstViewController, secondViewController])
    }

    @Test("embedding in a view uses the view controller that owns it as the parent")
    func embedInAViewUsesItsOwner() {
        let owningViewController = UIViewController()
        let containerView = UIView()
        owningViewController.view.addSubview(containerView)
        let embeddedViewController = UIViewController()

        TestViewCoordinator().performTransition(.embed(embeddedViewController, in: containerView))

        #expect(embeddedViewController.parent === owningViewController)
        #expect(embeddedViewController.view.superview === containerView)
    }

    @Test("embedding in a view nobody owns uses the context view controller as the parent")
    func embedInAnUnownedViewUsesTheContext() {
        let coordinator = TestViewCoordinator()
        let embeddedViewController = UIViewController()

        coordinator.performTransition(.embed(embeddedViewController, in: UIView()))

        #expect(embeddedViewController.parent === coordinator.rootViewController)
    }

    @Test("creating an embed transition loads no view")
    func creatingAnEmbedTransitionLoadsNoView() {
        let containerViewController = UIViewController()
        let embeddedViewController = UIViewController()

        _ = BasicViewTransition.embed(embeddedViewController, in: containerViewController)

        #expect(!containerViewController.isViewLoaded)
        #expect(!embeddedViewController.isViewLoaded)
    }

    // MARK: Showing

    @Test("show lets a navigation controller push, then delivers presented(from:)")
    func showPushesInANavigationController() {
        let rootViewController = UIViewController()
        let navigationController = UINavigationController(rootViewController: rootViewController)
        let shownViewController = PresentationRecordingViewController()
        var callbackCountAtCompletion: Int?

        BasicViewTransition.show(shownViewController).perform(on: navigationController, with: TransitionOptions(animated: false)) {
            callbackCountAtCompletion = shownViewController.presentationCallbackCount
        }

        #expect(navigationController.viewControllers == [rootViewController, shownViewController])
        #expect(callbackCountAtCompletion == 1)
    }

    @Test("show and showDetail present when no container handles them")
    func showPresentsWithoutAContainer() {
        for makeTransition in [BasicViewTransition.show(_:), BasicViewTransition.showDetail(_:)] {
            let rootViewController = SimulatedPresentationViewController()
            let shownViewController = SimulatedPresentationViewController()
            var completionCount = 0

            makeTransition(shownViewController).perform(on: rootViewController, with: .default) { completionCount += 1 }
            #expect(rootViewController.presentedViewController === shownViewController)
            #expect(completionCount == 0)

            rootViewController.finishTransition()
            #expect(completionCount == 1)
        }
    }
}

#endif
