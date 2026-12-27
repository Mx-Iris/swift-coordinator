#if canImport(AppKit) && !targetEnvironment(macCatalyst)

public import AppKit

///
/// Describes one step of navigation, and what it shows.
///
/// `Target` is the type of what the transition is performed on: the view controller of a
/// `ViewCoordinator`, the window controller of a `SceneCoordinator`, or the application. The
/// transitions of a container view controller, such as `NSSplitViewController`, exist only where
/// that is the target. From the coordinator of a window, name it: `.perform(_:on:)`.
///
@MainActor
public struct Transition<Target: AnyObject>: TransitionProtocol {
    @available(*, unavailable, renamed: "Target")
    public typealias ViewController = Target

    @available(*, unavailable, renamed: "Target")
    public typealias WindowController = Target

    /// What a transition works with when it is performed.
    @MainActor
    public struct Context {
        ///
        /// What the transition is performed on.
        ///
        /// Its type has a more specific name for it too: `viewController`, `windowController` or
        /// `application`.
        ///
        public let target: Target

        /// The options the route was triggered with.
        public let options: TransitionOptions
    }

    // MARK: Stored properties

    private let performClosure: @MainActor (_ context: Context, _ completion: @escaping PresentationHandler) -> Void

    public let presentables: [any Presentable]

    /// Those of `presentables` that become the content of a window. The scene coordinator of
    /// that window takes them over from another parent.
    package let windowContents: [WindowContent]

    // MARK: Initialization

    ///
    /// Creates a transition from a closure that performs it.
    ///
    /// - Parameters:
    ///   - presentables: What the transition shows. Coordinators among them become
    ///     children of the performing coordinator, unless they have a parent already.
    ///   - perform: Performs the transition. Call `completion` exactly once on every
    ///     path, early returns included; a `.multiple` chain stalls on a dropped
    ///     completion.
    ///
    public init(
        presentables: [any Presentable] = [],
        perform: @escaping @MainActor (_ context: Context, _ completion: @escaping PresentationHandler) -> Void
    ) {
        self.init(presentables: presentables, windowContents: [], perform: perform)
    }

    init(
        presentables: [any Presentable],
        windowContents: [WindowContent],
        perform: @escaping @MainActor (_ context: Context, _ completion: @escaping PresentationHandler) -> Void
    ) {
        self.presentables = presentables
        self.windowContents = windowContents
        self.performClosure = perform
    }

    // MARK: Performing

    public func perform(on target: Target, with options: TransitionOptions, completion: PresentationHandler?) {
        let completionGuard = CompletionGuard(completion: completion, transitionDescription: String(describing: Self.self))
        let context = Context(target: target, options: options)
        performClosure(context) { completionGuard.fulfill() }
    }

    /// Performs the transition with the context another transition was given.
    func perform(in context: Context, completion: PresentationHandler?) {
        perform(on: context.target, with: context.options, completion: completion)
    }
}

extension Transition: WindowContentProviding {}

extension Transition.Context where Target: NSViewController {
    /// The view controller of the coordinator performing the transition.
    public var viewController: Target { target }
}

extension Transition.Context where Target: NSWindowController {
    ///
    /// The window controller of the coordinator performing the transition.
    ///
    /// Reading its `window` loads the window. Read `isWindowLoaded` first in a transition that has
    /// nothing to do for a window that was never shown.
    ///
    public var windowController: Target { target }
}

extension Transition.Context where Target: NSApplication {
    /// The application.
    public var application: Target { target }
}

#endif
