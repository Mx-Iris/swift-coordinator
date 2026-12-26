public import Foundation
public import QuartzCore

public struct TransitionOptions: Sendable {
    // MARK: Stored properties

    /// Specifies whether or not the transition should be animated.
    public let animated: Bool

    ///
    /// Overrides the animation duration. `nil` keeps the system's default.
    ///
    /// Honored only by AppKit transitions whose animation the system hands over, such as
    /// collapsing a split view item or switching embedded content. UIKit transitions
    /// ignore it.
    ///
    public let duration: TimeInterval?

    ///
    /// Overrides the animation timing curve. `nil` keeps the system's default.
    ///
    /// Honored in the same places as `duration`, except when switching embedded content,
    /// for which AppKit always uses its own; UIKit transitions ignore it.
    ///
    // CAMediaTimingFunction is not annotated as Sendable, but it is immutable: its control
    // points are set at initialization and can only be read afterwards.
    public nonisolated(unsafe) let timingFunction: CAMediaTimingFunction?

    // MARK: Initialization

    ///
    /// Creates transition options on the basis of whether or not it should be animated.
    ///
    /// - Note:
    ///     Specifying `true` to enable animations does not necessarily lead to an animated transition,
    ///     if the transition does not support it.
    ///
    ///     The same applies to `duration` and `timingFunction`: they take effect only
    ///     where AppKit hands over control of the animation, which excludes sheet,
    ///     popover and modal presentation, and never on UIKit.
    ///
    /// - Parameters:
    ///     - animated: Whether or not the transition should be animated.
    ///     - duration: Animation duration override, or `nil` for the system's default.
    ///     - timingFunction: Animation timing curve override, or `nil` for the system's default.
    ///
    public init(animated: Bool, duration: TimeInterval? = nil, timingFunction: CAMediaTimingFunction? = nil) {
        self.animated = animated
        self.duration = duration
        self.timingFunction = timingFunction
    }

    // MARK: Static computed properties

    public static var `default`: TransitionOptions {
        return TransitionOptions(animated: true)
    }
}
