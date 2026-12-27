//
//  BaseCoordinator.swift
//  XCoordinator
//
//  Created by Paul Kraft on 27.07.18.
//  Copyright © 2018 QuickBird Studios. All rights reserved.
//

#if canImport(UIKit)

public import UIKit
import SwiftCoordinator
import CoordinatorSupport

///
/// A coordinator that performs its transitions on a view controller, its root view
/// controller.
///
/// Subclass it and override `prepareTransition(for:)`.
///
@MainActor
open class ViewCoordinator<Route: Routable, Transition: TransitionProtocol>: Coordinator<Route, Transition>, ViewPresentable
where Transition.Target: UIViewController {
    /// The view controller the coordinator performs its transitions on.
    public let rootViewController: Transition.Target

    /// See `registerInteractiveTransition(for:triggeredBy:handler:completion:)`.
    var interactiveTransitionTargets: [InteractiveTransitionTarget] = []

    ///
    /// Creates a coordinator and triggers `initialRoute`, without animation, before the
    /// initializer returns.
    ///
    /// The root view controller is not in a window yet, so an initial route cannot present:
    /// UIKit refuses. Trigger such a route once the window is visible.
    ///
    public init(rootViewController: Transition.Target, initialRoute: Route?) {
        self.rootViewController = rootViewController
        super.init()
        performInitialRoute(initialRoute)
    }

    ///
    /// Creates a coordinator and performs `initialTransition`, without animation, before the
    /// initializer returns. See `init(rootViewController:initialRoute:)` for what it cannot do.
    ///
    public init(rootViewController: Transition.Target, initialTransition: Transition?) {
        self.rootViewController = rootViewController
        super.init()
        performInitialTransition(initialTransition)
    }

    override var transitionTarget: Transition.Target {
        rootViewController
    }

    /// ViewPresentable conformance. Returns the type-erased rootViewController.
    public var viewController: UIViewController {
        return rootViewController
    }

    /// `true` once the root view controller is neither presented, presenting, a
    /// child, nor in a window. Never loads its view.
    open override var isRemovableFromParent: Bool {
        !rootViewController.isInViewHierarchy
    }
}

#endif
