import XCTest

// The first example of "Custom animations" in README.md. Keep the two the same.

// README example begins
import UIKit
import UIKitCoordinator

extension ViewControllerAnimation {
    static let fade = ViewControllerAnimation(presentation: makeFade(), dismissal: makeFade())

    private static func makeFade() -> InteractiveTransitionAnimation {
        InteractiveTransitionAnimation(duration: 0.3) { context in
            // There is no destination view when what is underneath stays there, as with a sheet
            // that is dismissed. Then the source view fades out.
            let destinationView = context.view(forKey: .to)
            let sourceView = context.view(forKey: .from)
            if let destinationView, let destinationViewController = context.viewController(forKey: .to) {
                destinationView.frame = context.finalFrame(for: destinationViewController)
                destinationView.alpha = 0
                context.containerView.addSubview(destinationView)
            }
            UIView.animate(withDuration: 0.3) {
                if let destinationView {
                    destinationView.alpha = 1
                } else {
                    sourceView?.alpha = 0
                }
            } completion: { _ in
                context.completeTransition(!context.transitionWasCancelled)
                sourceView?.alpha = 1
            }
        }
    }
}
// README example ends

/// The example has to work for everything the README says takes an animation, in both directions.
@MainActor
final class ReadmeAnimationHostedTests: HostedTestCase {
    /// `.automatic` is a sheet. The view under it stays where it is, and UIKit gives a dismissal
    /// no destination view.
    func testPresentAndDismiss() async throws {
        for style in [UIModalPresentationStyle.automatic, .fullScreen, .overFullScreen] {
            let coordinator = RecordingViewCoordinator()
            let window = try await makeVisibleWindow(rootViewController: coordinator.rootViewController)
            let presentedCoordinator = RecordingViewCoordinator()
            let presentedViewController = presentedCoordinator.rootViewController
            presentedViewController.modalPresentationStyle = style

            for _ in 0 ..< 2 {
                try await perform(.present(presentedCoordinator, animation: .fade), on: coordinator)
                XCTAssertTrue(coordinator.rootViewController.presentedViewController === presentedViewController, "style: \(style.rawValue)")
                XCTAssertEqual(presentedViewController.view.alpha, 1, "style: \(style.rawValue)")
                XCTAssertNotNil(presentedViewController.view.window, "style: \(style.rawValue)")

                try await perform(.dismiss(), on: coordinator)
                XCTAssertNil(coordinator.rootViewController.presentedViewController, "style: \(style.rawValue)")
                XCTAssertTrue(coordinator.rootViewController.view.window === window, "style: \(style.rawValue)")
                XCTAssertEqual(coordinator.rootViewController.view.alpha, 1, "style: \(style.rawValue)")
            }
            XCTAssertEqual(presentedViewController.view.alpha, 1, "Another animation would show nothing, style: \(style.rawValue)")
            await closeTestWindows()
        }
    }

    func testPushAndPop() async throws {
        let bottomViewController = UIViewController()
        let coordinator = NavigationCoordinator<HostedTestRoute>(root: bottomViewController)
        try await makeVisibleWindow(rootViewController: coordinator.rootViewController)
        let pushedCoordinator = RecordingViewCoordinator()

        for _ in 0 ..< 2 {
            try await perform(.push(pushedCoordinator, animation: .fade), on: coordinator)
            XCTAssertEqual(pushedCoordinator.rootViewController.view.alpha, 1)
            XCTAssertNotNil(pushedCoordinator.rootViewController.view.window)

            try await perform(.pop(), on: coordinator)
            XCTAssertEqual(coordinator.rootViewController.viewControllers, [bottomViewController])
            XCTAssertEqual(bottomViewController.view.alpha, 1)
            XCTAssertNotNil(bottomViewController.view.window)
        }
    }
}
