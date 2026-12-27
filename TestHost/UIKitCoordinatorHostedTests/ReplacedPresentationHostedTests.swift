import UIKit
@testable import UIKitCoordinator
import XCTest

/// Not a test of the package, because a presentation is replaced in a window.
@MainActor
final class ReplacedPresentationHostedTests: HostedTestCase {
    /// The user can hold a sheet for as long as they like. The transition does not wait that long.
    func testDragThatNeverEndsIsNotWaitedForForever() async throws {
        let presentingViewController = DraggedPresentationViewController()
        let window = try await makeWindow()
        let replacedPresentation = try XCTUnwrap(ReplacedPresentation(startedBy: presentingViewController, whileReplacingContentOf: window))
        replacedPresentation.maximumInteractionLookCount = 20
        let completionProbe = CompletionProbe()

        replacedPresentation.end { completionProbe.recordCall() }
        XCTAssertEqual(completionProbe.callCount, 0)

        try await waitUntil("the wait ends") { completionProbe.callCount > 0 }
        _ = await becomesTrue(within: 0.2) { completionProbe.callCount > 1 }
        XCTAssertEqual(completionProbe.callCount, 1)
    }

    /// Longer than an animation may take.
    func testTimeTheUserDragsDoesNotCountAsAnAnimation() async throws {
        let presentingViewController = DraggedPresentationViewController()
        let window = try await makeWindow()
        let replacedPresentation = try XCTUnwrap(ReplacedPresentation(startedBy: presentingViewController, whileReplacingContentOf: window))
        replacedPresentation.maximumDismissalLookCount = 5
        let completionProbe = CompletionProbe()

        replacedPresentation.end { completionProbe.recordCall() }
        _ = await becomesTrue(within: 0.5) { completionProbe.callCount > 0 }
        XCTAssertEqual(completionProbe.callCount, 0)

        presentingViewController.endDrag()
        try await waitUntil("the wait ends") { completionProbe.callCount > 0 }
        XCTAssertEqual(completionProbe.callCount, 1)
    }
}

/// Presents a sheet that the user is dragging down, until the test says that it is gone.
private final class DraggedPresentationViewController: UIViewController {
    private var draggedViewController: DraggedViewController? = DraggedViewController()

    override var presentedViewController: UIViewController? { draggedViewController }

    func endDrag() {
        draggedViewController = nil
    }
}

private final class DraggedViewController: UIViewController {
    private let interactiveTransitionCoordinator = InteractiveTransitionCoordinator()

    override var isBeingDismissed: Bool { true }
    override var transitionCoordinator: (any UIViewControllerTransitionCoordinator)? { interactiveTransitionCoordinator }
}

/// An interaction in progress. Nothing else about it is looked at.
private final class InteractiveTransitionCoordinator: NSObject, UIViewControllerTransitionCoordinator {
    let isInteractive = true
    let initiallyInteractive = true
    let isAnimated = true
    let presentationStyle = UIModalPresentationStyle.pageSheet
    let isInterruptible = false
    let isCancelled = false
    let transitionDuration: TimeInterval = 0
    let percentComplete: CGFloat = 0
    let completionVelocity: CGFloat = 1
    let completionCurve = UIView.AnimationCurve.linear
    let containerView = UIView()
    let targetTransform = CGAffineTransform.identity

    func animate(
        alongsideTransition animation: ((any UIViewControllerTransitionCoordinatorContext) -> Void)?,
        completion: ((any UIViewControllerTransitionCoordinatorContext) -> Void)? = nil
    ) -> Bool {
        true
    }

    func animateAlongsideTransition(
        in view: UIView?,
        animation: ((any UIViewControllerTransitionCoordinatorContext) -> Void)?,
        completion: ((any UIViewControllerTransitionCoordinatorContext) -> Void)? = nil
    ) -> Bool {
        true
    }

    func notifyWhenInteractionEnds(_ handler: @escaping (any UIViewControllerTransitionCoordinatorContext) -> Void) {}
    func notifyWhenInteractionChanges(_ handler: @escaping (any UIViewControllerTransitionCoordinatorContext) -> Void) {}
    func viewController(forKey key: UITransitionContextViewControllerKey) -> UIViewController? { nil }
    func view(forKey key: UITransitionContextViewKey) -> UIView? { nil }
}
