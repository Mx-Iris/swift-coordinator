//
//  TabBarCoordinator.swift
//  XCoordinator
//
//  Created by Paul Kraft on 29.07.18.
//  Copyright © 2018 QuickBird Studios. All rights reserved.
//

#if canImport(UIKit)

public import UIKit
public import SwiftCoordinator
import CoordinatorSupport

///
/// A coordinator whose root view controller is a `UITabBarController`.
///
/// The coordinator is the tab bar controller's delegate, so that transitions can animate the
/// change between two tabs. Set your own delegate as `delegate`. A delegate the tab bar
/// controller had before is taken over as `delegate`.
///
open class TabBarCoordinator<Route: Routable>: ViewCoordinator<Route, TabBarTransition> {
    private let animationDelegate = TabBarAnimationDelegate()

    ///
    /// Receives the tab bar controller's delegate calls. Referenced weakly.
    ///
    /// Its animation and interaction controllers are used for tabs that no transition gave an
    /// animation.
    ///
    public var delegate: (any UITabBarControllerDelegate)? {
        get { animationDelegate.delegate }
        set { animationDelegate.setDelegate(newValue, of: rootViewController) }
    }

    // MARK: Initialization

    /// Creates a coordinator and triggers `initialRoute`, without animation, before the
    /// initializer returns.
    public override init(rootViewController: UITabBarController = UITabBarController(), initialRoute: Route?) {
        animationDelegate.install(on: rootViewController)
        super.init(rootViewController: rootViewController, initialRoute: initialRoute)
    }

    /// Creates a coordinator and performs `initialTransition`, without animation, before the
    /// initializer returns.
    public override init(rootViewController: UITabBarController = UITabBarController(), initialTransition: TabBarTransition?) {
        animationDelegate.install(on: rootViewController)
        super.init(rootViewController: rootViewController, initialTransition: initialTransition)
    }

    /// Creates a coordinator that shows `tabs`, with the first one selected.
    public init(rootViewController: UITabBarController = UITabBarController(), tabs: [any ViewPresentable]) {
        animationDelegate.install(on: rootViewController)
        super.init(rootViewController: rootViewController, initialTransition: .set(tabs))
    }

    ///
    /// Creates a coordinator that shows `tabs`, with `selectedPresentable` selected.
    ///
    /// - Parameters:
    ///   - rootViewController: The tab bar controller to use.
    ///   - tabs: The tabs, in order.
    ///   - selectedPresentable: The tab to select. It must be one of `tabs`.
    ///
    public init(rootViewController: UITabBarController = UITabBarController(), tabs: [any ViewPresentable], select selectedPresentable: any ViewPresentable) {
        animationDelegate.install(on: rootViewController)
        super.init(rootViewController: rootViewController, initialTransition: .multiple(.set(tabs), .select(selectedPresentable)))
    }

    ///
    /// Creates a coordinator that shows `tabs`, with the tab at `tabIndex` selected.
    ///
    /// - Parameters:
    ///   - rootViewController: The tab bar controller to use.
    ///   - tabs: The tabs, in order.
    ///   - tabIndex: The position in `tabs` of the tab to select.
    ///
    public init(rootViewController: UITabBarController = UITabBarController(), tabs: [any ViewPresentable], selectItemAt tabIndex: Int) {
        animationDelegate.install(on: rootViewController)
        super.init(rootViewController: rootViewController, initialTransition: .multiple(.set(tabs), .selectItem(at: tabIndex)))
    }
}

#endif
