#if canImport(UIKit)

public import UIKit
import CoordinatorSupport

/// Something that stands for a window scene: the scene itself, or the coordinator that manages it.
@MainActor
public protocol ScenePresentable: Presentable {
    ///
    /// The window scene of the presentable.
    ///
    /// In the case of a `UIWindowScene`, it returns itself. A `SceneCoordinator` returns its
    /// `rootWindowScene`, which is `nil` once that has disconnected.
    ///
    var windowScene: UIWindowScene? { get }
}

extension UIWindowScene: ScenePresentable {
    public var windowScene: UIWindowScene? { self }
}

#endif
