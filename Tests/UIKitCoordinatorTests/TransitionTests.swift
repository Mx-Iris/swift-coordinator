#if canImport(UIKit)

import Testing
import UIKit
import UIKitCoordinator

@MainActor
@Suite("Transitions")
struct TransitionTests {
    // MARK: Completion discipline

    /// Runs `body` with completion violations recorded instead of asserting. `body` is
    /// synchronous, so no other test can run on the main actor in the meantime.
    private func recordingViolations(_ body: () -> Void) -> [CompletionGuard.Violation] {
        var recordedViolations: [CompletionGuard.Violation] = []
        let originalHandler = CompletionGuard.violationHandler
        defer { CompletionGuard.violationHandler = originalHandler }
        CompletionGuard.violationHandler = { violation, _ in recordedViolations.append(violation) }
        body()
        return recordedViolations
    }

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
