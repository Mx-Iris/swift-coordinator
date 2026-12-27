#if canImport(UIKit)

import UIKit

/// Lets a scene refer to a window without keeping it alive. After a scene has disconnected, a
/// strong reference would keep its window, and all of its content, in memory.
@MainActor
private final class WindowReference: NSObject {
    weak var window: UIWindow?

    init(window: UIWindow?) {
        self.window = window
    }
}

extension UIWindowScene {
    nonisolated(unsafe) private static var coordinatorWindowAssociationKey: UInt8 = 0

    ///
    /// The window that the scene's `SceneCoordinator` shows its content in.
    ///
    /// A transition only gets the scene. Which of the scene's windows is meant cannot be told
    /// from the outside: the key window can be one of the application's own, above the content.
    ///
    var coordinatorWindow: UIWindow? {
        get {
            (objc_getAssociatedObject(self, &Self.coordinatorWindowAssociationKey) as? WindowReference)?.window
        }
        set {
            objc_setAssociatedObject(self, &Self.coordinatorWindowAssociationKey, WindowReference(window: newValue), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
    }
}

#endif
