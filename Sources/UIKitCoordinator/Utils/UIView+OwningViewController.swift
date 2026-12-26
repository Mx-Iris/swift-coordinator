#if canImport(UIKit)

import UIKit

extension UIView {
    ///
    /// The view controller that contains this view, found by walking the responder
    /// chain from the view.
    ///
    /// The walk stops at the window on purpose: past that point the chain continues into
    /// the scene and the application, none of which *contain* this view.
    ///
    var owningViewController: UIViewController? {
        var currentResponder: UIResponder? = self
        while let responder = currentResponder {
            if let viewController = responder as? UIViewController {
                return viewController
            }
            if responder is UIWindow {
                return nil
            }
            currentResponder = responder.next
        }
        return nil
    }
}

#endif
