import SwiftCoordinator
import UIKit
import XCTest

/// Proves that the host app can run window-bound UIKit transitions, and pins the UIKit
/// behavior that `UIKitCoordinator` relies on when it decides when a transition has finished.
@MainActor
final class HostSmokeTests: HostedTestCase {
    // MARK: Windows

    func testWindowIsShownInTheHostScene() async throws {
        let rootViewController = UIViewController()
        let window = try await makeVisibleWindow(rootViewController: rootViewController)

        XCTAssertFalse(window.isHidden)
        XCTAssertNotNil(window.windowScene)
        XCTAssertTrue(rootViewController.view.window === window)
    }

    // MARK: Navigation

    func testAnimatedPushHasATransitionCoordinatorThatCompletes() async throws {
        let navigationController = UINavigationController(rootViewController: UIViewController())
        try await makeVisibleWindow(rootViewController: navigationController)
        let pushedViewController = UIViewController()

        navigationController.pushViewController(pushedViewController, animated: true)
        let transitionCoordinator = try XCTUnwrap(navigationController.transitionCoordinator)

        try await waitForCompletion("the animated push") { completion in
            transitionCoordinator.animate(alongsideTransition: nil) { _ in completion() }
        }
        XCTAssertTrue(navigationController.topViewController === pushedViewController)
        XCTAssertNotNil(pushedViewController.viewIfLoaded?.window)
    }

    func testAnimatedPopReportsDidShow() async throws {
        try await assertPopReportsDidShow(animated: true)
    }

    func testPopWithoutAnimationReportsDidShow() async throws {
        try await assertPopReportsDidShow(animated: false)
    }

    private func assertPopReportsDidShow(
        animated: Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws {
        let bottomViewController = UIViewController()
        let topViewController = UIViewController()
        let navigationController = UINavigationController()
        let navigationDelegate = NavigationDelegateRecorder()
        navigationController.delegate = navigationDelegate
        navigationController.setViewControllers([bottomViewController, topViewController], animated: false)
        try await makeVisibleWindow(rootViewController: navigationController, file: file, line: line)
        // The first appearance reports the top view controller, before anything is popped.
        try await waitUntil("the first appearance is reported", file: file, line: line) {
            navigationDelegate.shownViewControllers.last === topViewController
        }

        let poppedViewController = navigationController.popViewController(animated: animated)

        XCTAssertTrue(poppedViewController === topViewController, file: file, line: line)
        try await waitUntil("didShow reports the bottom view controller", file: file, line: line) {
            navigationDelegate.shownViewControllers.last === bottomViewController
        }
    }

    // MARK: Presentation

    func testAnimatedPresentAndDismissComplete() async throws {
        try await assertPresentAndDismissComplete(animated: true)
    }

    func testPresentAndDismissWithoutAnimationComplete() async throws {
        try await assertPresentAndDismissComplete(animated: false)
    }

    private func assertPresentAndDismissComplete(
        animated: Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws {
        let rootViewController = UIViewController()
        try await makeVisibleWindow(rootViewController: rootViewController, file: file, line: line)
        let presentedViewController = UIViewController()

        try await waitForCompletion("present", file: file, line: line) { completion in
            rootViewController.present(presentedViewController, animated: animated, completion: completion)
        }
        XCTAssertTrue(rootViewController.presentedViewController === presentedViewController, file: file, line: line)
        XCTAssertNotNil(presentedViewController.viewIfLoaded?.window, file: file, line: line)

        try await waitForCompletion("dismiss", file: file, line: line) { completion in
            rootViewController.dismiss(animated: animated, completion: completion)
        }
        XCTAssertNil(rootViewController.presentedViewController, file: file, line: line)
        XCTAssertNil(presentedViewController.presentingViewController, file: file, line: line)
    }

    // `UIKitCoordinator` completes a presentation when UIKit releases its completion handler
    // without having called it. The following tests pin that UIKit keeps the handler for as long
    // as it may still call it, and no longer.

    func testAnimatedPresentWhileAlreadyPresentingReleasesTheHandlerUncalled() async throws {
        try await assertPresentWhileAlreadyPresentingIsRejected(animated: true)
    }

    func testPresentWithoutAnimationWhileAlreadyPresentingReleasesTheHandlerUncalled() async throws {
        try await assertPresentWhileAlreadyPresentingIsRejected(animated: false)
    }

    /// UIKit logs "Attempt to present … which is already presenting …" and does nothing else.
    private func assertPresentWhileAlreadyPresentingIsRejected(
        animated: Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws {
        let rootViewController = UIViewController()
        try await makeVisibleWindow(rootViewController: rootViewController, file: file, line: line)
        let presentedViewController = UIViewController()
        try await waitForCompletion("the first present", file: file, line: line) { completion in
            rootViewController.present(presentedViewController, animated: false, completion: completion)
        }
        let rejectedViewController = UIViewController()
        let rejectedCompletionProbe = CompletionProbe()

        rootViewController.present(rejectedViewController, animated: animated, completion: rejectedCompletionProbe.makeHandler())

        try await waitUntil("the handler is released", timeout: Self.absenceTimeout, file: file, line: line) {
            rejectedCompletionProbe.isHandlerReleased
        }
        XCTAssertEqual(rejectedCompletionProbe.callCount, 0, file: file, line: line)
        XCTAssertNil(rejectedViewController.presentingViewController, file: file, line: line)
        XCTAssertTrue(rootViewController.presentedViewController === presentedViewController, file: file, line: line)
    }

    func testPresentRightAfterAnimatedDismissIsDeferred() async throws {
        try await assertPresentRightAfterDismissIsDeferred(dismissAnimated: true)
    }

    func testPresentRightAfterDismissWithoutAnimationIsDeferred() async throws {
        try await assertPresentRightAfterDismissIsDeferred(dismissAnimated: false)
    }

    /// Right after the call this looks like a rejected present, because `presentingViewController`
    /// is `nil`. The difference is that the current presentation is being dismissed: UIKit
    /// presents once that is over, and calls the completion then.
    private func assertPresentRightAfterDismissIsDeferred(
        dismissAnimated: Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws {
        let rootViewController = UIViewController()
        try await makeVisibleWindow(rootViewController: rootViewController, file: file, line: line)
        let dismissedViewController = UIViewController()
        try await waitForCompletion("the first present", file: file, line: line) { completion in
            rootViewController.present(dismissedViewController, animated: false, completion: completion)
        }
        let deferredViewController = UIViewController()
        let deferredCompletionProbe = CompletionProbe()

        rootViewController.dismiss(animated: dismissAnimated)
        rootViewController.present(deferredViewController, animated: true, completion: deferredCompletionProbe.makeHandler())

        XCTAssertNil(deferredViewController.presentingViewController, file: file, line: line)
        XCTAssertTrue(dismissedViewController.isBeingDismissed, file: file, line: line)
        try await waitUntil("the handler is called or released", file: file, line: line) {
            deferredCompletionProbe.callCount > 0 || deferredCompletionProbe.isHandlerReleased
        }
        XCTAssertEqual(deferredCompletionProbe.callCount, 1, file: file, line: line)
        XCTAssertTrue(rootViewController.presentedViewController === deferredViewController, file: file, line: line)
    }

    func testDismissRightAfterAnimatedPresentCallsBothHandlers() async throws {
        try await assertDismissRightAfterPresent(presentAnimated: true, callsPresentHandler: true)
    }

    func testDismissRightAfterPresentWithoutAnimationReleasesItsHandlerUncalled() async throws {
        try await assertDismissRightAfterPresent(presentAnimated: false, callsPresentHandler: false)
    }

    private func assertDismissRightAfterPresent(
        presentAnimated: Bool,
        callsPresentHandler: Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws {
        let rootViewController = UIViewController()
        try await makeVisibleWindow(rootViewController: rootViewController, file: file, line: line)
        let interruptedViewController = UIViewController()
        let presentCompletionProbe = CompletionProbe()
        let dismissCompletionProbe = CompletionProbe()

        rootViewController.present(interruptedViewController, animated: presentAnimated, completion: presentCompletionProbe.makeHandler())
        rootViewController.dismiss(animated: true, completion: dismissCompletionProbe.makeHandler())

        try await waitUntil("the handler of present is released", file: file, line: line) {
            presentCompletionProbe.isHandlerReleased
        }
        XCTAssertEqual(presentCompletionProbe.callCount, callsPresentHandler ? 1 : 0, file: file, line: line)
        try await waitUntil("the handler of dismiss is released", file: file, line: line) {
            dismissCompletionProbe.isHandlerReleased
        }
        XCTAssertEqual(dismissCompletionProbe.callCount, 1, file: file, line: line)
        try await waitUntil("nothing is presented", file: file, line: line) {
            rootViewController.presentedViewController == nil
        }
    }

    func testDismissDuringADismissalCallsItsHandler() async throws {
        let rootViewController = UIViewController()
        try await makeVisibleWindow(rootViewController: rootViewController)
        let presentedViewController = UIViewController()
        try await waitForCompletion("present") { completion in
            rootViewController.present(presentedViewController, animated: false, completion: completion)
        }
        let secondCompletionProbe = CompletionProbe()

        rootViewController.dismiss(animated: true)
        presentedViewController.dismiss(animated: true, completion: secondCompletionProbe.makeHandler())

        try await waitUntil("the second handler is released") {
            secondCompletionProbe.isHandlerReleased
        }
        XCTAssertEqual(secondCompletionProbe.callCount, 1)
    }

    func testDismissWithNothingPresentedCompletesBeforeReturning() async throws {
        let rootViewController = UIViewController()
        try await makeVisibleWindow(rootViewController: rootViewController)

        for animated in [true, false] {
            let completionProbe = CompletionProbe()
            rootViewController.dismiss(animated: animated) { completionProbe.recordCall() }
            XCTAssertEqual(completionProbe.callCount, 1, "animated: \(animated)")
        }
        XCTAssertNotNil(rootViewController.view.window)
    }
}

/// Records what a navigation controller reports as shown.
@MainActor
final class NavigationDelegateRecorder: NSObject, UINavigationControllerDelegate {
    private(set) var shownViewControllers: [UIViewController] = []

    func navigationController(
        _ navigationController: UINavigationController,
        didShow viewController: UIViewController,
        animated: Bool
    ) {
        shownViewControllers.append(viewController)
    }
}
