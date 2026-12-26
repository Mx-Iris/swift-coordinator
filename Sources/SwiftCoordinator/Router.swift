///
/// Triggers routes. Callers hold `any Router<Route>` and trigger routes without
/// knowing which coordinator, or which redirection, performs them.
///
/// A router involves no user interface types, so view models and cross-platform code can
/// hold one, or implement one, by importing `SwiftCoordinator` alone. It is `Sendable`
/// because it is isolated to the main actor.
///
@MainActor
public protocol Router<Route>: AnyObject, Sendable {
    associatedtype Route: Routable

    ///
    /// Triggers `route`: prepares its transition and performs it.
    ///
    /// - Parameters:
    ///   - route: The route to trigger.
    ///   - options: How to perform the transition, for example whether to animate it.
    ///   - completion: Called once the transition has finished, animations included.
    ///
    func trigger(_ route: Route, with options: TransitionOptions, completion: PresentationHandler?)
}

extension Router {
    ///
    /// Triggers the specified route without a completion handler.
    ///
    /// - Parameters:
    ///     - route: The route to be triggered.
    ///     - options:
    ///         Transition options for performing the transition, e.g. whether it should be animated.
    ///
    public func trigger(_ route: Route, with options: TransitionOptions) {
        trigger(route, with: options, completion: nil)
    }

    ///
    /// Triggers the specified route with the default transition options, which animate
    /// the transition.
    ///
    /// - Parameters:
    ///     - route: The route to be triggered.
    ///     - completion:
    ///         If present, this completion handler is executed once the transition is completed
    ///         (including animations).
    ///
    public func trigger(_ route: Route, completion: PresentationHandler? = nil) {
        trigger(route, with: .default, completion: completion)
    }

    ///
    /// Triggers `route` and returns once its transition has finished, animations
    /// included.
    ///
    /// A blocking modal transition (`runModal`) returns only after the modal loop
    /// ends. If a custom router never calls its completion, this never returns.
    ///
    public func triggerAndWait(_ route: Route, with options: TransitionOptions = .default) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            var hasResumed = false
            trigger(route, with: options) {
                // A custom router is not wrapped in CompletionGuard and might call
                // its completion twice; a continuation must resume exactly once.
                guard !hasResumed else { return }
                hasResumed = true
                continuation.resume()
            }
        }
    }
}
