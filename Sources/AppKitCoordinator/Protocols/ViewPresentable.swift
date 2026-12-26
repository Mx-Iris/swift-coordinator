#if canImport(AppKit) && !targetEnvironment(macCatalyst)

public import AppKit

@MainActor
public protocol ViewPresentable: Presentable {
    ///
    /// The viewController of the ViewPresentable.
    ///
    /// In the case of an `NSViewController`, it returns itself.
    /// A `ViewCoordinator` returns its rootViewController.
    ///
    var viewController: NSViewController { get }
}

extension ViewPresentable {
    ///
    /// Sets the presentable as the root of the window.
    ///
    /// This method sets the contentViewController of the window and makes it key and visible.
    /// Furthermore, it calls `presented(from:)` with the window as its parameter.
    ///
    /// What the previous root presents is dismissed. The new root can be among it, for example
    /// the content of a popover that takes over the window: only its presentation ends then.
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
    public func setRoot(for window: NSWindow) {
        // AppKit detaches the outgoing root on its own, but not what that root itself
        // presented: those would stay attached to a controller that no longer belongs to
        // any window. They are dismissed first, because the new root can be one of them,
        // and closing a popover takes its content's view out of whatever window it is in.
        window.contentViewController?.dismissForTransition(toRoot: true) {}
        window.contentViewController = viewController
        window.makeKeyAndOrderFront(nil)
        notifyPresented(from: window)
    }
}

/// A subclass that wants the presentation callback adopts `PresentationObserving`
/// itself; see `Presentable` for why the callback cannot ride on this conformance.
extension NSViewController: ViewPresentable {
    public var viewController: NSViewController { self }
}

extension NSViewController {
    /// Whether the view controller is presented, presenting, a child, or in a window.
    /// Never loads the view.
    var isInViewHierarchy: Bool {
        presentingViewController != nil
            || presentedViewControllers?.isEmpty == false
            || parent != nil
            || viewIfLoaded?.window != nil
    }
}

extension NSViewController {
    var viewIfLoaded: NSView? {
        isViewLoaded ? view : nil
    }
}

#endif
