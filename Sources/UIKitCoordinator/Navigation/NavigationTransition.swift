//
//  NavigationTransition.swift
//  XCoordinator
//
//  Created by Paul Kraft on 27.07.18.
//  Copyright © 2018 QuickBird Studios. All rights reserved.
//

#if canImport(UIKit)

public import UIKit
import OSLog
import SwiftCoordinator
import CoordinatorSupport

/// Transitions performed on a navigation controller.
public typealias NavigationTransition = Transition<UINavigationController>

// An animated change completes once its animation has ended, whether it finished or an
// interactive one was cancelled. Without animation, or outside a window, where nothing is ever
// animated, it completes at once. A change UIKit puts off, because it is performing a transition
// that it cannot preempt, completes after that. The next one then waits until it has been made,
// because what that has to do depends on the stack: which page a pop removes, for example.
extension Transition where ViewController: UINavigationController {
    ///
    /// Pushes a presentable onto the navigation stack.
    ///
    /// Pushing what is already on the stack logs a warning and completes, without the
    /// presentation callback.
    ///
    /// - Parameters:
    ///   - presentable: The presentable to push.
    ///   - animation: Set as the pushed view controller's `transitioningDelegate`, which is
    ///     a weak reference: keep the animation alive for as long as the presentable is on
    ///     the stack. Its presentation animation is used now, its dismissal animation when
    ///     the presentable is popped, by a swipe too. `nil` keeps the current delegate,
    ///     `.default` goes back to UIKit's own animations.
    ///
    public static func push(_ presentable: any ViewPresentable, animation: ViewControllerAnimation? = nil) -> Self {
        Self(presentables: [presentable], animation: animation?.presentationAnimation) { context, completion in
            let navigationController = context.viewController
            ContainerChange.performAfterPostponedChanges(in: navigationController) {
                let pushedViewController = presentable.viewController
                // UIKit raises an exception instead.
                guard !navigationController.viewControllers.contains(pushedViewController) else {
                    logger.warning("Couldn't push \(String(describing: pushedViewController), privacy: .public): it is already on the navigation stack.")
                    completion()
                    return
                }
                navigationController.setAnimation(animation, for: [pushedViewController])
                navigationController.changeStackForTransition(showing: [presentable], animated: navigationController.animatesStackChanges(with: context.options), completion: completion) { isAnimated in
                    navigationController.pushViewController(pushedViewController, animated: isAnimated)
                }
            }
        }
    }

    ///
    /// Pops the top view controller. Completes at once when only one is left.
    ///
    /// - Parameter animation:
    ///     Set as the `transitioningDelegate` of the view controller being popped. `nil`
    ///     keeps the current delegate, `.default` goes back to UIKit's own animations.
    ///
    public static func pop(animation: ViewControllerAnimation? = nil) -> Self {
        Self(animation: animation?.dismissalAnimation) { context, completion in
            let navigationController = context.viewController
            ContainerChange.performAfterPostponedChanges(in: navigationController) {
                navigationController.setAnimation(animation, for: [navigationController.topViewController])
                let poppedViewController = navigationController.viewControllers.dropFirst().last
                navigationController.changeStackForTransition(
                    animated: navigationController.animatesStackChanges(with: context.options),
                    isInPlace: { poppedViewController.map { !navigationController.viewControllers.contains($0) } ?? true },
                    completion: completion
                ) { isAnimated in
                    _ = navigationController.popViewController(animated: isAnimated)
                }
            }
        }
    }

    ///
    /// Pops everything above a presentable. When the presentable is not on the stack, logs a
    /// warning and completes.
    ///
    /// - Parameters:
    ///   - presentable: The presentable to pop to.
    ///   - animation: Set as the `transitioningDelegate` of the top view controller, whose
    ///     dismissal animation is used now, and of the one popped to, for when it is popped
    ///     itself. `nil` keeps their current delegates, `.default` goes back to UIKit's own
    ///     animations.
    ///
    public static func pop(to presentable: any ViewPresentable, animation: ViewControllerAnimation? = nil) -> Self {
        Self(animation: animation?.dismissalAnimation) { context, completion in
            let navigationController = context.viewController
            ContainerChange.performAfterPostponedChanges(in: navigationController) {
                let destinationViewController = presentable.viewController
                // UIKit raises an exception instead.
                guard navigationController.viewControllers.contains(destinationViewController) else {
                    logger.warning("Couldn't pop to \(String(describing: destinationViewController), privacy: .public): it is not on the navigation stack.")
                    completion()
                    return
                }
                navigationController.setAnimation(animation, for: [navigationController.topViewController, destinationViewController])
                navigationController.changeStackForTransition(
                    animated: navigationController.animatesStackChanges(with: context.options),
                    isInPlace: { navigationController.viewControllers.last === destinationViewController },
                    completion: completion
                ) { isAnimated in
                    _ = navigationController.popToViewController(destinationViewController, animated: isAnimated)
                }
            }
        }
    }

    ///
    /// Pops everything but the bottom view controller. Completes at once when only one is left.
    ///
    /// - Parameter animation:
    ///     Set as the `transitioningDelegate` of the top view controller, the one whose
    ///     dismissal is animated. `nil` keeps the current delegate, `.default` goes back to
    ///     UIKit's own animations.
    ///
    public static func popToRoot(animation: ViewControllerAnimation? = nil) -> Self {
        Self(animation: animation?.dismissalAnimation) { context, completion in
            let navigationController = context.viewController
            ContainerChange.performAfterPostponedChanges(in: navigationController) {
                navigationController.setAnimation(animation, for: [navigationController.topViewController])
                navigationController.changeStackForTransition(
                    animated: navigationController.animatesStackChanges(with: context.options),
                    isInPlace: { navigationController.viewControllers.count <= 1 },
                    completion: completion
                ) { isAnimated in
                    _ = navigationController.popToRootViewController(animated: isAnimated)
                }
            }
        }
    }

    ///
    /// Replaces the navigation stack.
    ///
    /// - Parameters:
    ///   - presentables: What the stack consists of afterwards, from bottom to top.
    ///   - animation: Set as the `transitioningDelegate` of all of them, which is a weak
    ///     reference: keep the animation alive for as long as they are on the stack. The top
    ///     one's presentation animation is used now, their dismissal animations when they
    ///     are popped. When the new top view controller was on the stack already, UIKit
    ///     performs a pop, and with it the dismissal animation of the previous top one.
    ///     `nil` keeps the current delegates, `.default` goes back to UIKit's own animations.
    ///
    public static func set(_ presentables: [any ViewPresentable], animation: ViewControllerAnimation? = nil) -> Self {
        Self(presentables: presentables, animation: animation?.presentationAnimation) { context, completion in
            let navigationController = context.viewController
            ContainerChange.performAfterPostponedChanges(in: navigationController) {
                let viewControllers = presentables.map { $0.viewController }
                navigationController.setAnimation(animation, for: viewControllers)
                navigationController.changeStackForTransition(
                    showing: presentables,
                    animated: navigationController.animatesStackChanges(with: context.options),
                    isInPlace: { navigationController.viewControllers == viewControllers },
                    completion: completion
                ) { isAnimated in
                    navigationController.setViewControllers(viewControllers, animated: isAnimated)
                }
            }
        }
    }
}

extension UINavigationController {
    ///
    /// Whether to let UIKit animate a change of the stack: when `options` ask for it, but only
    /// in a window.
    ///
    /// UIKit starts the transition for a change in the next layout pass, and until then puts
    /// off further animated changes. Outside a window there is no layout pass, so the stack
    /// would not have changed yet when the transition completes: what it shows would miss the
    /// presentation callback, and its coordinator would be pruned. Changes without animation
    /// are not put off.
    ///
    fileprivate func animatesStackChanges(with options: TransitionOptions) -> Bool {
        options.animated && viewIfLoaded?.window != nil
    }

    ///
    /// Changes the stack with `change`, and once that has ended delivers the presentation
    /// callback to `presentables` and calls `completion`. See `ContainerChange` for when it has.
    ///
    /// - Parameter isInPlace: Whether the stack has changed. By default, whether it contains
    ///   `presentables`.
    ///
    package func changeStackForTransition(
        showing presentables: [any ViewPresentable] = [],
        animated: Bool,
        isInPlace: (@MainActor () -> Bool)? = nil,
        completion: @escaping PresentationHandler,
        change: (_ isAnimated: Bool) -> Void
    ) {
        let endChange = prepareForChange(showing: presentables.last?.viewController, isAnimated: animated)
        ContainerChange.perform(
            in: self,
            isAnimated: animated,
            isInPlace: isInPlace ?? { presentables.allSatisfy { self.viewControllers.contains($0.viewController) } },
            completion: {
                endChange()
                // One that UIKit refused, or an interactive push that was cancelled, has shown
                // nothing.
                for presentable in presentables where self.viewControllers.contains(presentable.viewController) {
                    presentable.notifyPresented(from: self)
                }
                completion()
            },
            change: { change(animated) }
        )
    }

    /// Makes `viewControllers` use `animation`, unless it is `nil`.
    fileprivate func setAnimation(_ animation: ViewControllerAnimation?, for viewControllers: [UIViewController?]) {
        guard let animation else { return }
        if animation.presentationAnimation != nil || animation.dismissalAnimation != nil, !(delegate is NavigationAnimationDelegate) {
            logger.warning("\(String(describing: self), privacy: .public) can't use a custom animation: its delegate is not a NavigationAnimationDelegate. Use a NavigationCoordinator, and its `delegate` property to set a delegate of your own.")
        }
        for viewController in viewControllers {
            viewController?.transitioningDelegate = animation
        }
    }
}

#endif
