//
//  Transition+Init.swift
//  XCoordinator
//
//  Created by Paul Kraft on 13.09.18.
//  Copyright © 2018 QuickBird Studios. All rights reserved.
//

#if canImport(UIKit)

import UIKit
import SwiftCoordinator
import CoordinatorSupport

// MARK: - Presenting and dismissing

extension Transition {
    ///
    /// Presents a presentable from the context view controller, or from the topmost view
    /// controller presented above it.
    ///
    /// The transition completes once UIKit has finished presenting. UIKit refuses to
    /// present when the presenting view controller is not in a window, so this cannot be
    /// an initial route. A refused presentation logs a warning and completes, without the
    /// presentation callback, so the steps after it still run.
    ///
    /// - Parameters:
    ///   - presentable: The presentable to present.
    ///   - animation: Set as the presented view controller's `transitioningDelegate`, which
    ///     is a weak reference: keep the animation alive for as long as the presentable is
    ///     shown. `nil` keeps the current delegate, `.default` goes back to UIKit's own
    ///     animations.
    ///
    public static func present(_ presentable: any ViewPresentable, animation: ViewControllerAnimation? = nil) -> Self {
        Self(presentables: [presentable], animation: animation?.presentationAnimation) { context, completion in
            context.viewController.presentForTransition(presentable, animation: animation, onRoot: false, animated: context.options.animated, completion: completion)
        }
    }

    ///
    /// Presents a presentable from the context view controller itself.
    ///
    /// UIKit refuses this while the context view controller is already presenting; use
    /// `present(_:animation:)` to present above what it presents. See there for the
    /// parameters and for what a refused presentation does.
    ///
    public static func presentOnRoot(_ presentable: any ViewPresentable, animation: ViewControllerAnimation? = nil) -> Self {
        Self(presentables: [presentable], animation: animation?.presentationAnimation) { context, completion in
            context.viewController.presentForTransition(presentable, animation: animation, onRoot: true, animated: context.options.animated, completion: completion)
        }
    }

    ///
    /// Dismisses the topmost view controller presented above the context view controller.
    /// When there is none, dismisses the context view controller itself, so a coordinator
    /// that was presented can close itself.
    ///
    /// Completes at once when there is nothing to dismiss.
    ///
    /// - Parameter animation:
    ///     Set as the `transitioningDelegate` of the view controller being dismissed. `nil`
    ///     keeps the current delegate, `.default` goes back to UIKit's own animations.
    ///
    public static func dismiss(animation: ViewControllerAnimation? = nil) -> Self {
        Self(animation: animation?.dismissalAnimation) { context, completion in
            context.viewController.dismissForTransition(toRoot: false, animation: animation, animated: context.options.animated, completion: completion)
        }
    }

    ///
    /// Dismisses everything presented above the context view controller. When there is
    /// nothing, dismisses the context view controller itself, as `dismiss(animation:)` does.
    ///
    /// Completes at once when there is nothing to dismiss.
    ///
    /// - Parameter animation:
    ///     Set as the `transitioningDelegate` of the topmost view controller, the only one
    ///     whose dismissal UIKit animates. `nil` keeps the current delegate, `.default` goes
    ///     back to UIKit's own animations.
    ///
    public static func dismissToRoot(animation: ViewControllerAnimation? = nil) -> Self {
        Self(animation: animation?.dismissalAnimation) { context, completion in
            context.viewController.dismissForTransition(toRoot: true, animation: animation, animated: context.options.animated, completion: completion)
        }
    }

    ///
    /// Shows a presentable the way the surrounding container does
    /// (`UIViewController.show(_:sender:)`): a navigation controller pushes it, for example.
    /// Without a container that handles it, the presentable is presented as with
    /// `present(_:animation:)`.
    ///
    public static func show(_ presentable: any ViewPresentable) -> Self {
        show(presentable, action: #selector(UIViewController.show(_:sender:))) { hostViewController, shownViewController in
            hostViewController.show(shownViewController, sender: nil)
        }
    }

    ///
    /// Shows a presentable as detail content the way the surrounding container does
    /// (`UIViewController.showDetailViewController(_:sender:)`): a split view controller puts
    /// it in its detail column, for example. Without a container that handles it, the
    /// presentable is presented as with `present(_:animation:)`.
    ///
    public static func showDetail(_ presentable: any ViewPresentable) -> Self {
        show(presentable, action: #selector(UIViewController.showDetailViewController(_:sender:))) { hostViewController, shownViewController in
            hostViewController.showDetailViewController(shownViewController, sender: nil)
        }
    }

    private static func show(
        _ presentable: any ViewPresentable,
        action: Selector,
        performAction: @escaping @MainActor (_ hostViewController: UIViewController, _ shownViewController: UIViewController) -> Void
    ) -> Self {
        Self(presentables: [presentable]) { context, completion in
            let hostViewController = context.viewController
            // No target means UIKit would present, without a completion handler to tell
            // when, or whether, it did.
            guard hostViewController.targetViewController(forAction: action, sender: nil) != nil else {
                hostViewController.presentForTransition(presentable, animation: nil, onRoot: false, animated: context.options.animated, completion: completion)
                return
            }
            let shownViewController = presentable.viewController
            // Outside a window UIKit would put off an animated change, and those after it.
            if context.options.animated, hostViewController.viewIfLoaded?.window != nil {
                performAction(hostViewController, shownViewController)
            } else {
                // These methods take no `animated` argument; containers ask UIView instead.
                UIView.performWithoutAnimation {
                    performAction(hostViewController, shownViewController)
                }
            }
            shownViewController.performAfterTransitionInProgress {
                presentable.notifyPresented(from: hostViewController)
                completion()
            }
        }
    }
}

// MARK: - Composing

extension Transition {
    public static func none() -> Self {
        Self { _, completion in
            completion()
        }
    }

    ///
    /// Performs `transitions` one after another, each once the previous one has completed.
    /// Its `animation` is the last one among the steps.
    ///
    public static func multiple(_ transitions: some Collection<Transition>) -> Self {
        Self(
            presentables: transitions.flatMap { $0.presentables },
            animation: transitions.compactMap { $0.animation }.last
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
        let routedCoordinatorPresentables: [any Presentable]
        if let routedCoordinatorPresentable = coordinator as? any Presentable {
            routedCoordinatorPresentables = [routedCoordinatorPresentable]
        } else {
            routedCoordinatorPresentables = []
        }
        return Transition(
            presentables: routedCoordinatorPresentables + transition.presentables,
            animation: transition.animation
        ) { context, completion in
            coordinator.performTransition(transition, with: context.options) {
                completion()
                coordinator.finishTransition(for: route)
            }
        }
    }

    public static func trigger<Route: Routable>(_ route: Route, on router: any Router<Route>) -> Self {
        Self { context, completion in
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
    ///     .present(detailCoordinator)
    /// )
    /// ```
    ///
    /// `action` runs when its turn comes, after the previous step has completed, and the
    /// next step starts as soon as it returns. To wait for asynchronous work, use
    /// `init(presentables:animation:perform:)` and call its completion when the work is done.
    ///
    /// - Parameter action: The code to run.
    ///
    public static func perform(_ action: @escaping @MainActor () -> Void) -> Self {
        Self { _, completion in
            action()
            completion()
        }
    }

    /// Performs `transition` on `viewController` instead of on the coordinator's root view
    /// controller.
    public static func perform<TransitionType: TransitionProtocol>(
        _ transition: TransitionType,
        on viewController: TransitionType.ViewController
    ) -> Self {
        Self(presentables: transition.presentables, animation: transition.animation) { context, completion in
            transition.perform(on: viewController, with: context.options, completion: completion)
        }
    }
}

#endif
