import SwiftCoordinator

extension Presentable {
    ///
    /// Delivers the presentation callback to this presentable, if it observes it.
    ///
    /// Every transition in the library calls this after showing a presentable.
    /// Custom transitions built from a closure should call it too, so that observers
    /// are told about the presentation the same way.
    ///
    /// - Parameter presentable:
    ///     The context in which the presentable is shown, or `nil` whenever a context
    ///     cannot be easily determined.
    ///
    public func notifyPresented(from presentable: (any Presentable)?) {
        (self as? any PresentationObserving)?.presented(from: presentable)
    }
}
