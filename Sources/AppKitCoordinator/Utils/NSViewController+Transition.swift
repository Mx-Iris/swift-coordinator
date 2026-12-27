#if canImport(AppKit) && !targetEnvironment(macCatalyst)

import AppKit

extension NSViewController {
    ///
    /// The most recently presented view controller reachable from the receiver.
    ///
    /// AppKit lets one view controller present several others at once, so
    /// `presentedViewControllers` is an array in presentation order and the *last*
    /// element is the topmost one. UIKit's singular `presentedViewController` has no
    /// direct equivalent here.
    ///
    private var mostRecentlyPresentedViewController: NSViewController {
        guard let latestPresentedViewController = presentedViewControllers?.last else { return self }
        return latestPresentedViewController.mostRecentlyPresentedViewController
    }

    ///
    /// Presents `viewController` from the receiver, or from the most recently
    /// presented view controller above it, in the given mode.
    ///
    /// There is no options parameter: AppKit does not allow the presentation
    /// animations of sheets, popovers or modal windows to be disabled or retimed, and
    /// a custom animator controls its own timing.
    ///
    func presentForTransition(_ viewController: NSViewController, mode: ViewPresentationMode, onRoot: Bool, completion: @MainActor () -> Void) {
        let presentingViewController = onRoot ? self : mostRecentlyPresentedViewController
        switch mode.kind {
        case .sheet:
            presentingViewController.presentAsSheet(viewController)
        case .modalWindow:
            presentingViewController.presentAsModalWindow(viewController)
        case let .popover(positioningRect, positioningView, preferredEdge, behavior):
            presentingViewController.present(viewController, asPopoverRelativeTo: positioningRect, of: positioningView, preferredEdge: preferredEdge, behavior: behavior)
        case let .animator(animator):
            presentingViewController.present(viewController, animator: animator)
        }
        completion()
    }

    ///
    /// Dismisses the most recently presented view controller above the receiver, or,
    /// with `toRoot`, everything the receiver presented, deepest first.
    ///
    func dismissForTransition(toRoot: Bool, completion: @MainActor () -> Void) {
        if toRoot {
            dismissPresentedViewControllersRecursively()
        } else {
            // Dismiss from the presenting side: the action variant `dismiss(_:)` only
            // works when the receiver itself was presented.
            let topmostViewController = mostRecentlyPresentedViewController
            topmostViewController.presentingViewController?.dismiss(topmostViewController)
        }
        completion()
    }

    ///
    /// Dismisses what the receiver and its children present, because `newContent` is about to
    /// replace the receiver as the content of a window. Does nothing when it is the same.
    ///
    /// AppKit takes the outgoing content out of the window on its own, but not what that
    /// presented: it would stay attached to a view controller that is in no window any more,
    /// where no `.dismiss()` reaches it. Call this before the replacement, because the new
    /// content can be among what is presented, and closing a popover takes its content's view
    /// out of whatever window it is in.
    ///
    func dismissPresentationsBeforeReplacement(by newContent: NSViewController) {
        guard self !== newContent else { return }
        for childViewController in children {
            childViewController.dismissPresentationsBeforeReplacement(by: newContent)
        }
        dismissPresentedViewControllersRecursively()
    }

    private func dismissPresentedViewControllersRecursively() {
        guard let currentlyPresentedViewControllers = presentedViewControllers, !currentlyPresentedViewControllers.isEmpty else { return }
        for presentedViewController in currentlyPresentedViewControllers {
            presentedViewController.dismissPresentedViewControllersRecursively()
            dismiss(presentedViewController)
        }
    }
}

#endif
