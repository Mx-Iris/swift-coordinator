//
//  TabBarTransition.swift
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

/// Transitions for a coordinator whose root view controller is a `UITabBarController`.
public typealias TabBarTransition = Transition<UITabBarController>

extension Transition where ViewController: UITabBarController {
    ///
    /// Replaces the tabs.
    ///
    /// UIKit keeps the selected tab selected when it is among the new ones. Otherwise it
    /// selects the new tab at the same position, or the first one.
    ///
    /// - Parameters:
    ///   - presentables: The new tabs, in order.
    ///   - animation: Its presentation animation is used when another tab becomes selected.
    ///     Set as that tab's `transitioningDelegate`, which is a weak reference: keep the
    ///     animation alive yourself. `nil` keeps the current delegate, `.default` goes back
    ///     to UIKit's own behavior. visionOS has no custom tab animations and ignores it.
    ///
    public static func set(_ presentables: [any ViewPresentable], animation: ViewControllerAnimation? = nil) -> Self {
        Self(presentables: presentables, animation: animation?.tabPresentationAnimation) { context, completion in
            let tabBarController = context.viewController
            let previousViewControllers = tabBarController.viewControllers ?? []
            let viewControllers = presentables.map { $0.viewController }
            tabBarController.changeTabsForTransition(
                selecting: tabBarController.viewControllerSelectedAfterSetting(viewControllers),
                animation: animation,
                animated: context.options.animated
            ) {
                tabBarController.setViewControllers(viewControllers, animated: context.options.animated)
            } completion: {
                tabBarController.removeChildren(noLongerTabs: previousViewControllers)
                presentables.forEach { $0.notifyPresented(from: tabBarController) }
                completion()
            }
        }
    }

    ///
    /// Selects the tab that shows `presentable`. Logs a warning and does nothing when there
    /// is none.
    ///
    /// - Parameters:
    ///   - presentable: One of the tabs set before.
    ///   - animation: Its presentation animation is used. See `set(_:animation:)`.
    ///
    public static func select(_ presentable: any ViewPresentable, animation: ViewControllerAnimation? = nil) -> Self {
        Self(presentables: [presentable], animation: animation?.tabPresentationAnimation) { context, completion in
            let tabBarController = context.viewController
            let viewController = presentable.viewController
            // UIKit raises an exception for a view controller that is not a tab.
            guard tabBarController.canSelect(viewController) else {
                logger.warning("select transition performed with \(String(describing: viewController), privacy: .public), which is not a tab.")
                completion()
                return
            }
            tabBarController.changeTabsForTransition(selecting: viewController, animation: animation, animated: context.options.animated) {
                tabBarController.selectedViewController = viewController
            } completion: {
                completion()
            }
        }
    }

    ///
    /// Selects the tab at `tabIndex`. Logs a warning and does nothing when there is none.
    ///
    /// - Parameters:
    ///   - tabIndex: The position of the tab in the tab bar controller's `viewControllers`.
    ///   - animation: Its presentation animation is used. See `set(_:animation:)`.
    ///
    public static func selectItem(at tabIndex: Int, animation: ViewControllerAnimation? = nil) -> Self {
        Self(animation: animation?.tabPresentationAnimation) { context, completion in
            let tabBarController = context.viewController
            guard let viewControllers = tabBarController.viewControllers, viewControllers.indices.contains(tabIndex) else {
                logger.warning("select transition performed without a valid tab at index \(tabIndex).")
                completion()
                return
            }
            tabBarController.changeTabsForTransition(selecting: viewControllers[tabIndex], animation: animation, animated: context.options.animated) {
                tabBarController.selectedIndex = tabIndex
            } completion: {
                completion()
            }
        }
    }
}

extension ViewControllerAnimation {
    /// The animation a tab transition uses, or `nil` where UIKit has no custom tab animations.
    fileprivate var tabPresentationAnimation: (any TransitionAnimation)? {
        #if os(visionOS)
        return nil
        #else
        return presentationAnimation
        #endif
    }
}

extension UITabBarController {
    ///
    /// Runs `changes`, which sets or selects tabs, and calls `completion` once the animation
    /// between the tabs has ended, or at once when there is none. A transition that was in
    /// progress before is not waited for.
    ///
    /// - Parameter selectedViewController: The tab `changes` selects. `animation` is set as its
    ///   `transitioningDelegate`, which is where `TabBarAnimationDelegate` looks it up.
    ///
    fileprivate func changeTabsForTransition(
        selecting selectedViewController: UIViewController?,
        animation: ViewControllerAnimation?,
        animated: Bool,
        changes: () -> Void,
        completion: @escaping PresentationHandler
    ) {
        if let animation {
            selectedViewController?.transitioningDelegate = animation
            if animation.tabPresentationAnimation != nil, !(delegate is TabBarAnimationDelegate) {
                logger.warning("The animation between two tabs is ignored: the tab bar controller's delegate is not the one a TabBarCoordinator installs. Set your delegate as the coordinator's `delegate` instead.")
            }
        }
        guard animated else {
            // Selecting a tab takes no `animated` argument; the tab bar controller asks UIView
            // before it asks its delegate for an animation.
            UIView.performWithoutAnimation(changes)
            completion()
            return
        }
        // UIKit never puts off a change of tabs.
        ContainerChange.perform(in: self, isAnimated: true, isInPlace: { true }, completion: completion, change: changes)
    }

    ///
    /// Removes those of `previousViewControllers` that are no longer tabs from the children.
    ///
    /// UIKit does that itself, except for tabs that were behind the More tab. As children they
    /// would count as still in use, and their coordinators would never be pruned. One that was
    /// being shown there also stays on the navigation stack of the More tab.
    ///
    fileprivate func removeChildren(noLongerTabs previousViewControllers: [UIViewController]) {
        let viewControllers = viewControllers ?? []
        let removedViewControllers = previousViewControllers.filter { !viewControllers.contains($0) }
        #if !os(tvOS) && !os(visionOS)
        if removedViewControllers.contains(where: { $0.parent is UINavigationController && $0.parent === moreNavigationController }) {
            moreNavigationController.popToRootViewController(animated: false)
        }
        #endif
        for viewController in removedViewControllers where viewController.parent === self {
            viewController.willMove(toParent: nil)
            viewController.viewIfLoaded?.removeFromSuperview()
            viewController.removeFromParent()
        }
    }

    /// The view controller UIKit will newly select when the tabs become `newViewControllers`,
    /// or `nil` when the selection stays.
    fileprivate func viewControllerSelectedAfterSetting(_ newViewControllers: [UIViewController]) -> UIViewController? {
        if let selectedViewController, newViewControllers.contains(selectedViewController) {
            return nil
        }
        return newViewControllers.indices.contains(selectedIndex) ? newViewControllers[selectedIndex] : newViewControllers.first
    }

    fileprivate func canSelect(_ viewController: UIViewController) -> Bool {
        if viewControllers?.contains(viewController) == true {
            return true
        }
        #if os(tvOS) || os(visionOS)
        return false
        #else
        return viewController === moreNavigationController
        #endif
    }
}

#endif
