#if canImport(UIKit)

import Testing
import UIKit
@testable import UIKitCoordinator

// Only UIKit creates scenes, so what a transition does to one is tested in TestHost.

@MainActor
@Suite("Scene transitions")
struct SceneTransitionTests {
    @Test("presenting names what is shown and the animation, which an interactive transition needs")
    func presentingNamesPresentablesAndAnimation() {
        let viewController = UIViewController()
        let presentationAnimation = TestTransitionAnimation()
        let animation = ViewControllerAnimation(presentation: presentationAnimation, dismissal: nil)

        for transition in [SceneTransition.present(viewController, animation: animation), .presentOnRoot(viewController, animation: animation)] {
            #expect(transition.presentables.compactMap { $0 as? UIViewController } == [viewController])
            #expect(transition.participants.compactMap { $0 as? UIViewController } == [viewController])
            #expect(transition.animation === presentationAnimation)
        }
    }

    @Test("dismissing names the dismissal animation")
    func dismissingNamesTheAnimation() {
        let dismissalAnimation = TestTransitionAnimation()
        let animation = ViewControllerAnimation(presentation: nil, dismissal: dismissalAnimation)

        for transition in [SceneTransition.dismiss(animation: animation), .dismissToRoot(animation: animation)] {
            #expect(transition.presentables.isEmpty)
            #expect(transition.animation === dismissalAnimation)
        }
    }

    @Test("show names what is shown, so that its coordinator becomes a child")
    func showNamesThePresentable() {
        let viewController = UIViewController()

        #expect(SceneTransition.show(viewController).presentables.compactMap { $0 as? UIViewController } == [viewController])
    }

    @Test("only what show makes the content of the window is taken over from another parent")
    func onlyShowNamesWindowContent() {
        let contentViewController = UIViewController()
        let presentedViewController = UIViewController()
        let chain = SceneTransition.multiple(.dismiss(), .show(contentViewController), .present(presentedViewController))

        #expect(chain.windowContents.compactMap { $0.presentable as? UIViewController } == [contentViewController])
        #expect(chain.presentables.count == 2)
        #expect(BasicViewTransition.show(contentViewController).windowContents.isEmpty)
        #expect(BasicViewTransition.present(contentViewController).windowContents.isEmpty)
    }

    @Test("content shown on a target of its own belongs to the coordinator of that target only")
    func contentShownElsewhereBelongsToTheCoordinatorThere() {
        let contentViewController = UIViewController()
        let target = NSObject()
        let otherTarget = NSObject()
        let transition = Transition<NSObject>(
            presentables: [contentViewController],
            participants: [contentViewController],
            windowContents: [WindowContent(contentViewController)],
            animation: nil
        ) { _, completion in completion() }
        let handedToTarget = Transition<NSObject>.perform(transition, on: target)
        // The innermost target counts.
        let handedOver = Transition<NSObject>.multiple(.none(), .perform(handedToTarget, on: otherTarget))

        #expect(WindowContent.presentables(of: transition, shownOn: otherTarget).count == 1)
        #expect(WindowContent.presentables(of: handedOver, shownOn: target).count == 1)
        #expect(WindowContent.presentables(of: handedOver, shownOn: otherTarget).isEmpty)
    }

    // MARK: Requests to the system

    @Test("a request that fails at once completes before the call returns, and only once")
    func failedRequestCompletesOnce() async {
        var completionCount = 0
        SceneRequest.perform("open a scene") { completionCount += 1 } request: { errorHandler in
            errorHandler(TestRequestError())
        }
        #expect(completionCount == 1)

        // The error handler has been released too.
        await Task { @MainActor in }.value
        #expect(completionCount == 1)
    }

    @Test("a request completes once the system releases the error handler, and not before")
    func succeededRequestCompletesWhenTheHandlerIsReleased() async {
        var completionCount = 0
        var pendingErrorHandler: (@MainActor (any Error) -> Void)?
        SceneRequest.perform("open a scene") { completionCount += 1 } request: { errorHandler in
            pendingErrorHandler = errorHandler
        }
        await Task { @MainActor in }.value
        #expect(pendingErrorHandler != nil)
        #expect(completionCount == 0)

        pendingErrorHandler = nil
        await yieldToMainActor { completionCount > 0 }
        #expect(completionCount == 1)
    }

    @Test("a request whose error handler is never released completes once, after the time limit")
    func requestThatIsNeverReleasedCompletesAfterTheTimeLimit() async {
        var completionCount = 0
        var keptErrorHandler: (@MainActor (any Error) -> Void)?
        SceneRequest.perform("open a scene", timeLimit: 0.05) { completionCount += 1 } request: { errorHandler in
            keptErrorHandler = errorHandler
        }
        #expect(completionCount == 0)

        await waitOnMainActor { completionCount > 0 }
        #expect(completionCount == 1)

        // Neither a late error nor the release completes it again.
        keptErrorHandler?(TestRequestError())
        keptErrorHandler = nil
        await Task { @MainActor in }.value
        #expect(completionCount == 1)
    }

    @Test("a request that has ended before its time limit does not complete again then")
    func endedRequestDoesNotCompleteAgainAtTheTimeLimit() async throws {
        var completionCount = 0
        SceneRequest.perform("open a scene", timeLimit: 0.05) { completionCount += 1 } request: { errorHandler in
            errorHandler(TestRequestError())
        }
        #expect(completionCount == 1)
        // Released at once, without an error.
        SceneRequest.perform("open a scene", timeLimit: 0.05) { completionCount += 1 } request: { _ in }

        try await Task.sleep(nanoseconds: 200_000_000)
        #expect(completionCount == 2)
    }
}

private struct TestRequestError: Error {}

#endif
