//
//  Presentable.swift
//  XCoordinator
//
//  Created by Joan Disho on 03.05.18.
//  Copyright © 2018 QuickBird Studios. All rights reserved.
//

#if canImport(UIKit)

public import UIKit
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
        let previousRoot = window.rootViewController
        window.rootViewController = viewController
        window.makeKeyAndVisible()
        notifyPresented(from: window)

        // UIKit takes the outgoing root's view out of the window on its own, but not what
        // that root presented: those views stay in the window, and keep the outgoing root
        // alive. Dismissing them can put the root's view back, so remove it afterwards —
        // unless the application has given the root a new place in the meantime.
        guard let previousRoot, previousRoot !== viewController, previousRoot.presentedViewController != nil else { return }
        previousRoot.dismiss(animated: false) {
            guard previousRoot.parent == nil, window.rootViewController !== previousRoot else { return }
            previousRoot.viewIfLoaded?.removeFromSuperview()
        }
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
