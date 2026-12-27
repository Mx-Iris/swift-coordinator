#if canImport(AppKit) && !targetEnvironment(macCatalyst)

public import AppKit

extension Transition where Target: NSViewController {
    public static func presentOnRoot(_ presentable: any ViewPresentable, mode: ViewPresentationMode) -> Self {
        Self(presentables: [presentable]) { context, completion in
            let presentingViewController = context.viewController
            presentingViewController.presentForTransition(presentable.viewController, mode: mode, onRoot: true) {
                presentable.notifyPresented(from: presentingViewController)
                completion()
            }
        }
    }

    public static func present(_ presentable: any ViewPresentable, mode: ViewPresentationMode) -> Self {
        Self(presentables: [presentable]) { context, completion in
            let presentingViewController = context.viewController
            presentingViewController.presentForTransition(presentable.viewController, mode: mode, onRoot: false) {
                presentable.notifyPresented(from: presentingViewController)
                completion()
            }
        }
    }

    public static func dismissToRoot() -> Self {
        Self(presentables: []) { context, completion in
            context.viewController.dismissForTransition(toRoot: true, completion: completion)
        }
    }

    public static func dismiss() -> Self {
        Self(presentables: []) { context, completion in
            context.viewController.dismissForTransition(toRoot: false, completion: completion)
        }
    }
}

extension Transition {
    ///
    /// Shows the window of a WindowPresentable. Unconstrained on purpose so that
    /// `AppTransition` can show SceneCoordinators.
    ///
    public static func show(_ presentable: any WindowPresentable) -> Self {
        Self(presentables: [presentable]) { _, completion in
            presentable.windowController.showWindow(nil)
            presentable.notifyPresented(from: nil)
            completion()
        }
    }

    public static func none() -> Self {
        Self(presentables: []) { _, completion in
            completion()
        }
    }

    public static func multiple<Transitions: Collection>(_ transitions: Transitions) -> Self where Transitions.Element == Transition {
        return Self(
            presentables: transitions.flatMap { $0.presentables },
            windowContents: transitions.flatMap { $0.windowContents }
        ) { context, completion in
            guard let firstTransition = transitions.first else {
                completion()
                return
            }
            firstTransition.perform(in: context) {
                let remainingTransitions = Array(transitions.dropFirst())
                Transition
                    .multiple(remainingTransitions)
                    .perform(in: context, completion: completion)
            }
        }
    }

    public static func route<RoutedCoordinator: Coordinating>(_ route: RoutedCoordinator.Route, on coordinator: RoutedCoordinator) -> Self {
        let transition = coordinator.prepareTransition(for: route)
        // Not what the route's transition shows: `coordinator` performs it, and those become
        // its children.
        let presentables = [coordinator as? any Presentable].compactMap { $0 }
        return Transition(presentables: presentables) { context, completion in
            coordinator.performTransition(transition, with: context.options) {
                completion()
                coordinator.finishTransition(for: route)
            }
        }
    }

    public static func trigger<Route: Routable>(_ route: Route, on router: any Router<Route>) -> Self {
        Transition(presentables: []) { context, completion in
            router.trigger(route, with: context.options, completion: completion)
        }
    }

    ///
    /// Runs `action`, for example between two steps of a `.multiple` chain:
    ///
    /// ```swift
    /// .multiple(
    ///     .dismiss(),
    ///     .perform { selectionModel.clear() },
    ///     .show(detailCoordinator)
    /// )
    /// ```
    ///
    /// `action` runs when its turn comes, after the previous step has completed, and the
    /// next step starts as soon as it returns. To wait for asynchronous work, use
    /// `init(presentables:perform:)` and call its completion when the work is done.
    ///
    /// - Parameter action: The code to run.
    ///
    public static func perform(_ action: @escaping @MainActor () -> Void) -> Self {
        Self(presentables: []) { _, completion in
            action()
            completion()
        }
    }

    ///
    /// Performs `transition` on `target` instead of on what the coordinator performs its
    /// transitions on. The two can be of different types.
    ///
    /// To show content in the window of another scene, hand a route over to that scene's
    /// coordinator instead, with `route(_:on:)` or `trigger(_:on:)`. It then takes the content's
    /// coordinator over, which this coordinator does only for its own window.
    ///
    public static func perform<TransitionType: TransitionProtocol>(
        _ transition: TransitionType,
        on target: TransitionType.Target
    ) -> Self {
        performing(transition, on: target)
    }

    ///
    /// Performs `transition` on `target` instead of on what the coordinator performs its
    /// transitions on.
    ///
    /// The same as the method for every kind of transition. Here the compiler takes the type from
    /// `target`, so the transition can be written without it:
    ///
    /// ```swift
    /// .perform(.collapseItem(at: 0), on: splitViewController)
    /// ```
    ///
    public static func perform<OtherTarget>(_ transition: Transition<OtherTarget>, on target: OtherTarget) -> Self {
        performing(transition, on: target)
    }

    private static func performing<TransitionType: TransitionProtocol>(
        _ transition: TransitionType,
        on target: TransitionType.Target
    ) -> Self {
        Self(
            presentables: transition.presentables,
            windowContents: WindowContent.contents(of: transition).map { $0.shown(on: target) }
        ) { context, completion in
            transition.perform(on: target, with: context.options, completion: completion)
        }
    }
}

#endif
