// Everything in this file is here only because the deprecated
// `Router.contextTrigger(_:with:completion:)` mentions it. Once that requirement is
// removed, `Presentable` moves next to its extension in CoordinatorSupport and the
// rest is deleted.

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

///
/// The presentables a transition shows.
///
/// - Note: Legacy. Its only use outside transitions is the completion of the
///   deprecated `contextTrigger(_:with:completion:)`, and it goes away together with
///   that requirement.
///
@MainActor
public protocol TransitionContext {
    /// The presentables being shown to the user by the transition.
    var presentables: [any Presentable] { get }
}

///
/// The completion handler of the deprecated `contextTrigger(_:with:completion:)`,
/// which also receives the transition that was performed.
///
/// - Note: Legacy; goes away together with `contextTrigger(_:with:completion:)`.
///
public typealias ContextPresentationHandler = (any TransitionContext) -> Void

/// The context reported to `contextTrigger` callers by a router that has no
/// transition to report.
struct EmptyTransitionContext: TransitionContext {
    var presentables: [any Presentable] { [] }
}
