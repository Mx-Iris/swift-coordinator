#if canImport(AppKit) && !targetEnvironment(macCatalyst)

public import AppKit

@MainActor
public protocol WindowPresentable: Presentable {
    ///
    /// The windowController of the WindowPresentable.
    ///
    /// In the case of an `NSWindowController`, it returns itself.
    /// A `SceneCoordinator` returns its rootWindowController.
    ///
    var windowController: NSWindowController { get }
}

/// As with `NSViewController`, a subclass that wants the presentation callback
/// adopts `PresentationObserving` itself.
extension NSWindowController: WindowPresentable {
    public var windowController: NSWindowController { self }
}

extension NSWindowController {
    var windowIfLoaded: NSWindow? {
        isWindowLoaded ? window : nil
    }
}

/// NSWindow participates only as a lifecycle context, e.g. the `from` parameter
/// of `presented(from:)` in `setRoot(for:)`.
extension NSWindow: Presentable {}

extension NSWindow {
    var isInWindowHierarchy: Bool {
        // `isVisible` is false for miniaturized windows, so the Dock case is listed
        // separately. `sheetParent` covers begin/end timing edges around sheet
        // attachment. Note that `close()` merely orders a window out by default:
        // a window intentionally hidden for reuse counts as removable here, so its
        // coordinator must be retained by its owner, or override
        // `isRemovableFromParent`, instead of relying on the tree.
        isVisible
            || isMiniaturized
            || sheetParent != nil
    }
}

#endif
