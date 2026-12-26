#if canImport(AppKit) && !targetEnvironment(macCatalyst)

public import AppKit
import OSLog

extension Transition where ViewController: NSViewController {
    public static func presentOnRoot(_ presentable: any ViewPresentable, mode: ViewPresentationMode) -> Self {
        Self(presentables: [presentable]) { context, completion in
            guard let presentingViewController = context.viewController else {
                logger.warning("presentOnRoot transition performed without a view controller context.")
                completion()
                return
            }
            presentingViewController.presentForTransition(presentable.viewController, mode: mode, onRoot: true) {
                presentable.notifyPresented(from: presentingViewController)
                completion()
            }
        }
    }

    public static func present(_ presentable: any ViewPresentable, mode: ViewPresentationMode) -> Self {
        Self(presentables: [presentable]) { context, completion in
            guard let presentingViewController = context.viewController else {
                logger.warning("present transition performed without a view controller context.")
                completion()
                return
            }
            presentingViewController.presentForTransition(presentable.viewController, mode: mode, onRoot: false) {
                presentable.notifyPresented(from: presentingViewController)
                completion()
            }
        }
    }

    public static func dismissToRoot() -> Self {
        Self(presentables: []) { context, completion in
            guard let dismissingViewController = context.viewController else {
                completion()
                return
            }
            dismissingViewController.dismissForTransition(toRoot: true, completion: completion)
        }
    }

    public static func dismiss() -> Self {
        Self(presentables: []) { context, completion in
            guard let dismissingViewController = context.viewController else {
                completion()
                return
            }
            dismissingViewController.dismissForTransition(toRoot: false, completion: completion)
        }
    }
}

extension Transition {
    ///
    /// Shows the window of a WindowPresentable. Unconstrained on purpose so that
    /// `AppTransition` (`Transition<Void, Void>`) can show SceneCoordinators.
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
        return Self(presentables: transitions.flatMap { $0.presentables }) { context, completion in
            guard let firstTransition = transitions.first else {
                completion()
                return
            }
            // Each step gets the context unresolved, so it resolves the view controller
            // when it runs and sees what earlier steps installed.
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
        let routedCoordinatorPresentables: [any Presentable]
        if let routedCoordinatorPresentable = coordinator as? any Presentable {
            routedCoordinatorPresentables = [routedCoordinatorPresentable]
        } else {
            routedCoordinatorPresentables = []
        }
        return Transition(presentables: routedCoordinatorPresentables + transition.presentables) { context, completion in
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

    public static func perform<TransitionType: TransitionProtocol>(
        _ transition: TransitionType,
        on windowController: TransitionType.WindowController,
        in viewController: TransitionType.ViewController
    ) -> Transition {
        Transition(presentables: transition.presentables) { context, completion in
            transition.perform(on: windowController, in: viewController, with: context.options, completion: completion)
        }
    }
}

#endif
