//
//  Presentable.swift
//  XCoordinator
//
//  Created by Joan Disho on 03.05.18.
//  Copyright © 2018 QuickBird Studios. All rights reserved.
//

#if canImport(UIKit)

public import UIKit
import SwiftCoordinator
import CoordinatorSupport

@MainActor
public protocol ViewPresentable: Presentable {
    ///
    /// The viewController of the ViewPresentable.
    ///
    /// In the case of a `UIViewController`, it returns itself.
    /// A `ViewCoordinator` returns its rootViewController.
    ///
    var viewController: UIViewController { get }
}

extension ViewPresentable {
    ///
    /// Sets the presentable as the root of the window.
    ///
    /// This method sets the rootViewController of the window and makes it key and visible.
    /// Furthermore, it calls `presented(from:)` with the window as its parameter.
    ///
    /// What the previous root presents is dismissed. The new root can be among it, for example
    /// a presented flow that takes over the window: only its presentation ends then.
    ///
    /// - Parameter window:
    ///     The window to set the root of.
    ///
    /// - Note:
    ///     This is a plain extension method rather than a protocol requirement: a
    ///     requirement satisfied by a protocol-extension default binds statically at
    ///     the point the conformance is declared, so it could never be customized by
    ///     a subclass anyway.
    ///
    public func setRoot(for window: UIWindow) {
        setRoot(for: window, completion: {})
    }

    ///
    /// Like `setRoot(for:)`, and calls `completion` once everything it dismisses has been
    /// dismissed and the new root is in place: before returning when there is nothing to
    /// dismiss.
    ///
    /// The presentable is the root of the window, and has been told, when this method returns.
    ///
    func setRoot(for window: UIWindow, completion: @escaping PresentationHandler) {
        let newRoot = viewController
        let previousRoot = window.rootViewController === newRoot ? nil : window.rootViewController

        // This method, and each dismissal it starts.
        var pendingStepCount = 1
        let endStep: PresentationHandler = {
            pendingStepCount -= 1
            guard pendingStepCount == 0 else { return }
            completion()
        }

        // UIKit takes the outgoing root's view out of the window on its own, but dismissing what
        // that root presented can put it back. So it is removed afterwards — unless the
        // application has given the root a new place in the meantime.
        let removePreviousRootView: @MainActor () -> Void = {
            guard let previousRoot, previousRoot.parent == nil, window.rootViewController !== previousRoot else { return }
            previousRoot.viewIfLoaded?.removeFromSuperview()
        }

        // Before it becomes the root, because UIKit takes what it dismisses off the screen. It
        // may do so only after this method has returned, and then the root has to be set again.
        if let presentingViewController = newRoot.presentingViewController {
            weak let presentationWindow = newRoot.viewIfLoaded?.window
            pendingStepCount += 1
            let dismissalCompletion = FallbackCompletion(endStep)
            presentingViewController.dismiss(animated: false) {
                removePreviousRootView()
                Task {
                    // On Mac Catalyst a sheet has a window of its own, which takes the view off the
                    // screen once more when it is released, soon after the dismissal has completed.
                    var lookCount = 0
                    while presentationWindow != nil, presentationWindow !== window, lookCount < 100 {
                        lookCount += 1
                        try? await Task.sleep(nanoseconds: 10_000_000)
                    }
                    if window.rootViewController === newRoot, newRoot.viewIfLoaded?.window !== window {
                        window.rootViewController = nil
                        window.rootViewController = newRoot
                    }
                    dismissalCompletion.fulfill()
                }
            }
        }

        window.rootViewController = newRoot
        window.makeKeyAndVisible()
        notifyPresented(from: window)

        // What the outgoing root presented stays in the window otherwise, and keeps that root
        // alive.
        if let previousRoot, let presentedViewController = previousRoot.presentedViewController, !presentedViewController.isBeingDismissed {
            pendingStepCount += 1
            let dismissalCompletion = FallbackCompletion(endStep)
            previousRoot.dismiss(animated: false) {
                removePreviousRootView()
                dismissalCompletion.fulfill()
            }
        }
        endStep()
    }
}

/// A subclass that wants the presentation callback adopts `PresentationObserving`
/// itself; see `Presentable` for why the callback cannot ride on this conformance.
extension UIViewController: ViewPresentable {
    public var viewController: UIViewController { self }
}

/// UIWindow participates only as a lifecycle context, e.g. the `from` parameter
/// of `presented(from:)` in `setRoot(for:)`.
extension UIWindow: Presentable {}

extension UIViewController {
    /// Whether the view controller is presented, presenting, a child, or in a window.
    /// Never loads the view.
    var isInViewHierarchy: Bool {
        presentingViewController != nil
            || presentedViewController != nil
            || parent != nil
            || viewIfLoaded?.window != nil
    }
}

#endif
