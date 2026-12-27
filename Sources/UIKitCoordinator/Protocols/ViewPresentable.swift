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
    /// `presented(from:)` is called before this method returns, unless the new root is still
    /// presented. It is called once that presentation has ended then, so that the new root can
    /// present something itself, and not at all when the window has another root by that time.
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
    /// Like `setRoot(for:)`, and calls `completion` once everything the previous root presented is
    /// gone and the new root is in place: before returning when there was nothing. That includes
    /// what was being dismissed already, by the user for example.
    ///
    /// The presentable is the root of the window when this method returns. It is told before
    /// `completion` is called.
    ///
    func setRoot(for window: UIWindow, completion: @escaping PresentationHandler) {
        let newRoot = viewController
        let previousRoot = window.rootViewController === newRoot ? nil : window.rootViewController
        // Both before anything changes. They can be the same one.
        let newRootPresentation = newRoot.presentingViewController.flatMap {
            ReplacedPresentation(startedBy: $0, whileReplacingContentOf: window)
        }
        let previousRootPresentation = previousRoot.flatMap {
            ReplacedPresentation(startedBy: $0, whileReplacingContentOf: window)
        }

        // This method, and each presentation that ends.
        var pendingStepCount = 1
        let endStep: PresentationHandler = {
            pendingStepCount -= 1
            guard pendingStepCount == 0 else { return }
            completion()
        }

        // UIKit takes the outgoing root's view out of the window on its own, but dismissing what
        // that root presented can put it back. So it is removed afterwards — unless the
        // application has given the root a new place in the meantime: in another window, or in
        // this one as a child, or presented.
        let removePreviousRootView: @MainActor () -> Void = {
            guard let previousRoot,
                  let previousRootView = previousRoot.viewIfLoaded,
                  previousRootView.window === window,
                  window.rootViewController !== previousRoot,
                  previousRoot.parent == nil,
                  previousRoot.presentingViewController == nil
            else { return }
            previousRootView.removeFromSuperview()
        }

        // Before it becomes the root, because UIKit takes what it dismisses off the screen. It
        // may do so only after this method has returned, at the end of an animation for example,
        // and then the root has to be set again.
        if let newRootPresentation {
            pendingStepCount += 1
            newRootPresentation.end {
                removePreviousRootView()
                Task {
                    await newRootPresentation.waitUntilWindowIsReleased()
                    window.putBackView(ofRoot: newRoot)
                    // Not earlier: until here UIKit refuses what the new root presents, or dismisses
                    // it as well. Nor when something else has replaced it in the meantime. Made the
                    // root a second time while this waits, it is told once for each time.
                    if window.rootViewController === newRoot {
                        notifyPresented(from: window)
                    }
                    endStep()
                }
            }
        }

        window.rootViewController = newRoot
        window.makeKeyAndVisible()
        if newRootPresentation == nil {
            notifyPresented(from: window)
        }

        // What the outgoing root presented stays in the window otherwise, and keeps that root
        // alive.
        if let previousRootPresentation, previousRootPresentation.presentedViewController !== newRootPresentation?.presentedViewController {
            pendingStepCount += 1
            previousRootPresentation.end {
                removePreviousRootView()
                previousRootPresentation.waitUntilWindowIsHidden(completion: endStep)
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

extension UIWindow {
    /// The time between two looks at whether the root still presents, in seconds.
    private static let presentationLookInterval: TimeInterval = 0.1

    /// How often to look, about ten minutes: until the user has closed what the root presents.
    private static let maximumPresentationLookCount = 6000

    ///
    /// Sets `content` as the root again when it is the root, but its view is not in this window.
    ///
    /// Not while `content` presents something, which that would dismiss. That happens when `content`
    /// is made the root twice: told by one of the two, it can present before the other gets here.
    ///
    /// A full-screen presentation takes the view out of the window itself, and puts it back when it
    /// ends. Any other one leaves the view where it is, so it can still be missing then. So this
    /// looks again after the presentation, without keeping the window or `content` alive, and gives
    /// up when that takes too long.
    ///
    fileprivate func putBackView(ofRoot content: UIViewController) {
        guard isMissingView(ofRoot: content) else { return }
        guard content.presentedViewController != nil else {
            setRootAgain(content)
            return
        }
        Task { [weak self, weak content] in
            for _ in 0..<Self.maximumPresentationLookCount {
                try? await Task.sleep(nanoseconds: UInt64(Self.presentationLookInterval * 1_000_000_000))
                guard let self, let content, self.rootViewController === content else { return }
                guard content.presentedViewController == nil else { continue }
                if self.isMissingView(ofRoot: content) {
                    self.setRootAgain(content)
                }
                return
            }
        }
    }

    private func isMissingView(ofRoot content: UIViewController) -> Bool {
        rootViewController === content && content.viewIfLoaded?.window !== self
    }

    /// Setting the same root changes nothing, so it has to be another one in between.
    private func setRootAgain(_ content: UIViewController) {
        rootViewController = nil
        rootViewController = content
    }
}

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
