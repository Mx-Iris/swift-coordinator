//
//  UIViewController+Extras.swift
//  XCoordinator
//
//  Created by Paul Kraft on 08.05.23.
//  Copyright © 2023 QuickBird Studios. All rights reserved.
//

#if canImport(UIKit)

import UIKit
import OSLog
import SwiftCoordinator
import CoordinatorSupport

extension UIViewController {
    // MARK: Waiting for a transition

    ///
    /// Calls `action` once the transition this view controller takes part in has ended,
    /// finished or cancelled, or at once when there is none.
    ///
    /// For container changes UIKit reports no completion for, such as a push. Call it
    /// right after the change: by then an animated change has its transition coordinator.
    ///
    func performAfterTransitionInProgress(_ action: @escaping PresentationHandler) {
        guard let transitionCoordinator else {
            action()
            return
        }
        transitionCoordinator.animate(alongsideTransition: nil) { _ in
            action()
        }
    }

    // MARK: Presenting

    ///
    /// Presents `presentable` from the receiver, or, unless `onRoot`, from the topmost view
    /// controller presented above it.
    ///
    /// Delivers `presented(from:)` and then calls `completion` once UIKit has finished
    /// presenting.
    ///
    /// UIKit releases the completion handler of a presentation it refuses, or that is dismissed
    /// before it has finished, without calling it. That logs a warning and calls `completion`
    /// alone. Looking at `presentingViewController` instead would not do: it is `nil` too after
    /// a call UIKit has only postponed, to the end of a dismissal for example.
    ///
    func presentForTransition(
        _ presentable: any ViewPresentable,
        animation: ViewControllerAnimation?,
        onRoot: Bool,
        animated: Bool,
        completion: @escaping PresentationHandler
    ) {
        let presentedViewController = presentable.viewController
        // UIKit raises an exception instead.
        guard !presentedViewController.isPresentedAndStaying else {
            logger.warning("Couldn't present \(String(describing: presentedViewController), privacy: .public): it is already presented.")
            completion()
            return
        }
        if let animation {
            presentedViewController.transitioningDelegate = animation
        }

        let presentationCompletion = FallbackCompletion {
            // Also called when an interactive presentation was cancelled.
            if presentedViewController.isPresentedAndStaying {
                presentable.notifyPresented(from: self)
            }
            completion()
        } whenReleased: {
            logger.warning("UIKit didn't present \(String(describing: presentedViewController), privacy: .public), or not to the end. The presenting view controller must be in a window and not be presenting already, and the presentation must not be dismissed before it has finished.")
            completion()
        }
        let presentingViewController = onRoot ? self : topmostViewControllerForPresenting
        presentingViewController.present(presentedViewController, animated: animated) {
            presentationCompletion.fulfill()
        }
    }

    // MARK: Dismissing

    ///
    /// Dismisses the topmost view controller presented above the receiver, or, with
    /// `toRoot`, everything above it. With nothing above it, dismisses the receiver, or the
    /// presented container it is in.
    ///
    func dismissForTransition(
        toRoot: Bool,
        animation: ViewControllerAnimation?,
        animated: Bool,
        completion: @escaping PresentationHandler
    ) {
        let topmostViewController = topmostPresentedViewController
        let dismissingViewController = toRoot ? self : topmostViewController
        guard dismissingViewController.presentedViewController != nil || dismissingViewController.presentingViewController != nil else {
            completion()
            return
        }
        if let animation {
            // UIKit asks the view controller that was presented, which is a container of the
            // topmost one when that is, for example, inside a navigation controller.
            let animatedViewController = topmostViewController.presentingViewController?.presentedViewController ?? topmostViewController
            animatedViewController.transitioningDelegate = animation
        }
        dismissingViewController.dismiss(animated: animated) {
            completion()
        }
    }

    // MARK: Helpers

    /// The last view controller in the chain of presentations above the receiver, or the
    /// receiver itself.
    private var topmostPresentedViewController: UIViewController {
        presentedViewController?.topmostPresentedViewController ?? self
    }

    /// Like `topmostPresentedViewController`, but stops below a view controller that is
    /// being dismissed: by the time UIKit could present from that one, it is gone.
    private var topmostViewControllerForPresenting: UIViewController {
        guard let presentedViewController, !presentedViewController.isBeingDismissed else { return self }
        return presentedViewController.topmostViewControllerForPresenting
    }

    private var isPresentedAndStaying: Bool {
        presentingViewController != nil && !isBeingDismissed
    }
}

#endif
