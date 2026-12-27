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
}

private struct TestRequestError: Error {}

#endif
