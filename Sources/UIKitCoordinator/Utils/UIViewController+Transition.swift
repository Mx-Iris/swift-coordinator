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
    /// presenting. UIKit drops the completion handler of a presentation it refuses, so a
    /// refusal is detected here: it logs a warning and calls `completion` alone.
    ///
    func presentForTransition(
        _ presentable: any ViewPresentable,
        animation: ViewControllerAnimation?,
        onRoot: Bool,
        animated: Bool,
        completion: @escaping PresentationHandler
    ) {
        let presentedViewController = presentable.viewController
        // Asking UIKit anyway would raise an exception, or, with a presenting view
        // controller it refuses for another reason, leave no trace to detect: the presented
        // view controller has a presenting one either way.
        guard !presentedViewController.isPresentedAndStaying else {
            logger.warning("Couldn't present \(String(describing: presentedViewController), privacy: .public): it is already presented.")
            completion()
            return
        }
        if let animation {
            presentedViewController.transitioningDelegate = animation
        }

        var hasCompleted = false
        let completeOnce: PresentationHandler = {
            guard !hasCompleted else { return }
            hasCompleted = true
            completion()
        }
        let completeAsRefused: PresentationHandler = {
            guard !hasCompleted else { return }
            logger.warning("UIKit refused to present \(String(describing: presentedViewController), privacy: .public). The presenting view controller must be in a window and not be presenting already.")
            completeOnce()
        }

        let presentingViewController = onRoot ? self : topmostViewControllerForPresenting
        presentingViewController.present(presentedViewController, animated: animated) {
            // Also called when an interactive presentation was cancelled.
            if presentedViewController.isPresentedAndStaying {
                presentable.notifyPresented(from: self)
            }
            completeOnce()
        }

        guard !presentedViewController.isPresentedAndStaying else { return }
        // Not presented yet. While another transition of the presenting view controller is in
        // progress, UIKit postpones the presentation to the end of that transition, so only
        // then does it show whether UIKit accepted it.
        presentingViewController.performAfterTransitionInProgress {
            guard !presentedViewController.isPresentedAndStaying else { return }
            completeAsRefused()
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
