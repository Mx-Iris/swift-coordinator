///
/// A presentable that a transition makes the content of a window.
///
/// The coordinator of that window takes it over from the parent it has: see
/// `CoordinatorNode.holdChildren(of:takingOver:)`.
///
@MainActor
package struct WindowContent {
    package let presentable: any Presentable

    /// The window controller or window scene the transition was handed to with
    /// `.perform(_:on:)`, or `nil` when it is performed on the coordinator's own.
    private let target: AnyObject?

    package init(_ presentable: any Presentable) {
        self.init(presentable: presentable, target: nil)
    }

    private init(presentable: any Presentable, target: AnyObject?) {
        self.presentable = presentable
        self.target = target
    }

    /// The same content, for a transition that is performed on `target` whatever the
    /// coordinator works on. The innermost `.perform(_:on:)` decides.
    package func shown(on target: AnyObject) -> WindowContent {
        WindowContent(presentable: presentable, target: self.target ?? target)
    }

    /// What `transition` makes the content of a window. Empty for implementations of
    /// `TransitionProtocol` that are not the library's.
    package static func contents(of transition: Any) -> [WindowContent] {
        (transition as? any WindowContentProviding)?.windowContents ?? []
    }

    /// What `transition` makes the content of the window that belongs to
    /// `coordinatorTarget`, the window controller or scene a coordinator works on. What it
    /// shows in the window of another one is not among it.
    package static func presentables(of transition: Any, shownOn coordinatorTarget: AnyObject) -> [any Presentable] {
        contents(of: transition)
            .filter { $0.target == nil || $0.target === coordinatorTarget }
            .map { $0.presentable }
    }
}

/// Lets the window contents of a platform's `Transition` be read where only its
/// `TransitionProtocol` is known.
@MainActor
package protocol WindowContentProviding {
    var windowContents: [WindowContent] { get }
}
