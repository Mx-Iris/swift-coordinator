///
/// Presentable represents all objects that can be presented (i.e. shown) to the user.
///
/// It is a marker protocol: transitions accept presentables, and the presentation
/// callback hands one over as its context. Use the platform module's `ViewPresentable`
/// (or `WindowPresentable`) when access to the underlying controller is required, and
/// adopt `PresentationObserving` to be told when a transition shows the object.
///
/// - Note:
///     The callback deliberately does not live here. View controllers and window
///     controllers adopt this protocol in a library extension, and a conformance
///     declared on a class fixes the protocol witness for that class and every
///     subclass. A requirement here would bind statically to whatever the extension
///     supplied, and no subclass implementation could ever be reached. A subclass can,
///     however, declare its own conformance to a *different* protocol — which is what
///     `PresentationObserving` is for.
///
@MainActor
public protocol Presentable {}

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
