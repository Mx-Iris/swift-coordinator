//
//  Transition+Init.swift
//  XCoordinator
//
//  Created by Paul Kraft on 13.09.18.
//  Copyright © 2018 QuickBird Studios. All rights reserved.
//

#if canImport(UIKit)

public import UIKit
import OSLog
import SwiftCoordinator
import CoordinatorSupport

// MARK: - Presenting and dismissing

extension Transition where Target: UIViewController {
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
    /// `present(_:animation:)`. That includes a navigation controller shown from inside another
    /// one, which does not push it, and most of what a collapsed split view controller is asked
    /// to show.
    ///
    /// Showing what is already on the stack of the navigation controller that would push it, or
    /// presented already, logs a warning and completes, without the presentation callback.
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
    /// Collapsed and without a column style, a split view controller has its primary view
    /// controller show the presentable. What `show(_:)` says about presentables that are shown
    /// already applies then.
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
            let shownViewController = presentable.viewController
            let performShow: @MainActor () -> Void = {
                show(presentable, action: action, on: hostViewController, animated: context.options.animated, completion: completion) {
                    performAction(hostViewController, shownViewController)
                }
            }
            guard let navigationController = hostViewController.showingContainer(for: shownViewController, action: action)?.viewController as? UINavigationController else {
                performShow()
                return
            }
            // Which container it is, and what is on its stack, is found out again then.
            ContainerChange.performAfterPostponedChanges(in: navigationController, performShow)
        }
    }

    private static func show(
        _ presentable: any ViewPresentable,
        action: Selector,
        on hostViewController: UIViewController,
        animated: Bool,
        completion: @escaping PresentationHandler,
        performAction: () -> Void
    ) {
        let shownViewController = presentable.viewController
        // No container means UIKit would present, without a completion handler to tell when, or
        // whether, it did.
        guard let showingContainer = hostViewController.showingContainer(for: shownViewController, action: action) else {
            hostViewController.presentForTransition(presentable, animation: nil, onRoot: false, animated: animated, completion: completion)
            return
        }
        let containerViewController = showingContainer.viewController
        // UIKit raises an exception instead.
        guard !containerViewController.isAlreadyShowing(shownViewController) else {
            logger.warning("Couldn't show \(String(describing: shownViewController), privacy: .public): it is already on the navigation stack, or presented.")
            completion()
            return
        }
        let isInPlace: @MainActor () -> Bool = { containerViewController.hasShown(shownViewController) }
        // Outside a window UIKit would put off an animated change, and those after it.
        let isAnimated = animated && hostViewController.viewIfLoaded?.window != nil
        let endChange = (containerViewController as? UINavigationController)?.prepareForChange(showing: shownViewController, isAnimated: isAnimated)
        ContainerChange.perform(
            in: containerViewController,
            showing: shownViewController,
            isAnimated: isAnimated,
            isInPlace: isInPlace,
            completion: {
                endChange?()
                // An interactive push that was cancelled has shown nothing.
                if isInPlace() {
                    if let splitViewController = showingContainer.splitViewController {
                        splitViewController.columnContents.update(with: presentable, shownIn: splitViewController)
                    }
                    presentable.notifyPresented(from: hostViewController)
                }
                completion()
            },
            change: {
                if isAnimated {
                    performAction()
                } else {
                    // These methods take no `animated` argument; containers ask UIView instead.
                    UIView.performWithoutAnimation(performAction)
                }
            }
        )
    }
}

/// What carries out `show(_:sender:)` or `showDetailViewController(_:sender:)`.
private struct ShowingContainer {
    let viewController: UIViewController

    /// The split view controller that was asked, whose columns change. A collapsed one can have
    /// its primary view controller do the showing.
    var splitViewController: UISplitViewController?
}

extension UIViewController {
    ///
    /// The container that shows `shownViewController` when this view controller is asked to with
    /// `action`, or `nil` when UIKit presents it.
    ///
    /// `targetViewController(forAction:sender:)` finds the first container that is asked. Those of
    /// UIKit can hand over to another one, or present.
    ///
    fileprivate func showingContainer(for shownViewController: UIViewController, action: Selector) -> ShowingContainer? {
        switch targetViewController(forAction: action, sender: nil) {
        case nil:
            return nil
        case let navigationController as UINavigationController
            where action == #selector(UIViewController.show(_:sender:))
                && shownViewController is UINavigationController
                && !navigationController.viewControllers.contains(shownViewController):
            // It passes a navigation controller on to the container around it.
            let outerContainer = navigationController.parent?.showingContainer(for: shownViewController, action: action)
            // Unless it is in a collapsed split view controller that has allowed it to push one.
            // Nothing public tells, so this leaves it to UIKit whether to push or to present.
            if outerContainer == nil, let splitViewController = navigationController.splitViewController, splitViewController.isCollapsed {
                return ShowingContainer(viewController: splitViewController, splitViewController: splitViewController)
            }
            return outerContainer
        case let splitViewController as UISplitViewController:
            return splitViewController.showingContainerWhenAsked(for: shownViewController, action: action)
        case let containerViewController?:
            return ShowingContainer(viewController: containerViewController)
        }
    }

    /// Whether asking this container to show `viewController` would raise an exception, because
    /// it is on the navigation stack or presented already.
    fileprivate func isAlreadyShowing(_ viewController: UIViewController) -> Bool {
        switch self {
        case let navigationController as UINavigationController:
            navigationController.viewControllers.contains(viewController)
        case let splitViewController as UISplitViewController:
            splitViewController.isCollapsed && viewController.isPresentedAndStaying
        default:
            false
        }
    }

    ///
    /// Whether this container has done what `show(_:sender:)` or
    /// `showDetailViewController(_:sender:)` asked for.
    ///
    /// UIKit can put it off when a navigation controller pushes: this one, or the one that shows
    /// the columns of a collapsed split view controller. Other containers are taken to have done
    /// it. What they do with the view controller is up to them.
    ///
    fileprivate func hasShown(_ viewController: UIViewController) -> Bool {
        switch self {
        case let navigationController as UINavigationController:
            navigationController.viewControllers.contains(viewController)
        case let splitViewController as UISplitViewController where splitViewController.isCollapsed && splitViewController.viewIfLoaded?.window != nil:
            viewController.parent != nil || viewController.presentingViewController != nil
        default:
            true
        }
    }
}

extension UISplitViewController {
    /// See `showingContainer(for:action:)`. Expanded, a split view controller always uses a column.
    fileprivate func showingContainerWhenAsked(for shownViewController: UIViewController, action: Selector) -> ShowingContainer? {
        let isShowDetail = action == #selector(UIViewController.showDetailViewController(_:sender:))
        guard isCollapsed else {
            return ShowingContainer(viewController: self, splitViewController: self)
        }
        if style == .doubleColumn || style == .tripleColumn {
            // `show` only brings what is in a column to the front, and presents anything else.
            guard isShowDetail || column(showing: shownViewController) != nil else { return nil }
            return ShowingContainer(viewController: self, splitViewController: self)
        }
        let delegateSelector = isShowDetail
            ? #selector((any UISplitViewControllerDelegate).splitViewController(_:showDetail:sender:))
            : #selector((any UISplitViewControllerDelegate).splitViewController(_:show:sender:))
        if (delegate as? NSObject)?.responds(to: delegateSelector) == true {
            // UIKit asks it first, and it may show the view controller itself.
            return ShowingContainer(viewController: self, splitViewController: self)
        }
        // A detail is handed over to the primary view controller, if that is a container. A
        // navigation controller is then allowed to push another one.
        guard isShowDetail,
              let primaryViewController = viewControllers.first,
              primaryViewController.targetViewController(forAction: #selector(UIViewController.show(_:sender:)), sender: nil) === primaryViewController
        else { return nil }
        return ShowingContainer(viewController: primaryViewController, splitViewController: self)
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
            participants: transitions.flatMap { $0.participants },
            windowContents: transitions.flatMap { $0.windowContents },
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
        // Not what the route's transition shows: `coordinator` performs it, and those become
        // its children.
        let presentables = [coordinator as? any Presentable].compactMap { $0 }
        return Transition(
            presentables: presentables,
            participants: presentables + transition.knownParticipants,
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
    /// .perform(.hide(.primary), on: splitViewController)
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
            participants: [target as? any Presentable].compactMap { $0 } + transition.knownParticipants,
            windowContents: WindowContent.contents(of: transition).map { $0.shown(on: target) },
            animation: transition.animation
        ) { context, completion in
            transition.perform(on: target, with: context.options, completion: completion)
        }
    }
}

#endif
