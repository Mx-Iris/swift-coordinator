#if canImport(AppKit) && !targetEnvironment(macCatalyst)

import AppKit

extension NSView {
    ///
    /// The view controller that contains this view, found by walking the responder
    /// chain from the view.
    ///
    /// The walk stops at the window on purpose. Past that point the chain continues into
    /// the window controller and whatever sits behind it — a coordinator, and possibly a
    /// view controller further back — none of which *contain* this view. Returning one of
    /// those would embed content into an unrelated container.
    ///
    var owningViewController: NSViewController? {
        var currentResponder: NSResponder? = self
        while let responder = currentResponder {
            if let viewController = responder as? NSViewController {
                return viewController
            }
            if responder is NSWindow {
                return nil
            }
            currentResponder = responder.nextResponder
        }
        return nil
    }
}

#endif
