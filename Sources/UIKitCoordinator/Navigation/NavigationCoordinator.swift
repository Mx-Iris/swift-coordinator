//
//  NavigationCoordinator.swift
//  XCoordinator
//
//  Created by Paul Kraft on 29.07.18.
//  Copyright © 2018 QuickBird Studios. All rights reserved.
//

#if canImport(UIKit)

public import UIKit
import SwiftCoordinator
import CoordinatorSupport

///
/// A base class for coordinators whose root view controller is a navigation controller.
///
/// It makes the animations given to `.push`, `.pop` and `.set` work, and prunes coordinators
/// the user pops with a swipe or the back button. A `ViewCoordinator` of
/// `NavigationTransition` does neither.
///
/// Several coordinators can share one navigation controller, for example when a child flow
/// continues on its parent's stack. They then share the `animationDelegate` and `delegate` too,
/// and the child remains one until it is removed explicitly.
///
@MainActor
open class NavigationCoordinator<Route: Routable>: ViewCoordinator<Route, NavigationTransition> {
    ///
    /// The root view controller's delegate.
    ///
    /// Do not replace the root view controller's delegate; set `delegate` instead. A
    /// delegate it already has when the coordinator is created becomes `delegate`, unless it
    /// is a `NavigationAnimationDelegate`, which is used as it is.
    ///
    public let animationDelegate: NavigationAnimationDelegate

    ///
    /// Your own delegate of the navigation controller, held weakly. It receives every
    /// `UINavigationControllerDelegate` method. The animations it provides are used when the
    /// view controller being pushed or popped has none.
    ///
    public var delegate: (any UINavigationControllerDelegate)? {
        get { animationDelegate.delegate }
        set { animationDelegate.delegate = newValue }
    }

    ///
    /// `false` while a coordinator above this one has the same root view controller: the
    /// navigation controller then says nothing about whether this coordinator is still in
    /// use. Call `removeFromParent()` when its flow is over.
    ///
    /// Otherwise what `ViewCoordinator` returns.
    ///
    open override var isRemovableFromParent: Bool {
        var ancestor = parent
        while let coordinator = ancestor {
            if (coordinator as? any ViewPresentable)?.viewController === rootViewController { return false }
            ancestor = coordinator.parent
        }
        return super.isRemovableFromParent
    }

    ///
    /// Creates a coordinator and triggers `initialRoute`, without animation, before the
    /// initializer returns.
    ///
    public override init(rootViewController: UINavigationController = .init(), initialRoute: Route? = nil) {
        animationDelegate = .attached(to: rootViewController)
        super.init(rootViewController: rootViewController, initialRoute: initialRoute)
        animationDelegate.addCoordinator(self)
    }

    /// Creates a coordinator and pushes `root` onto the navigation stack, without animation,
    /// before the initializer returns.
    public init(rootViewController: UINavigationController = .init(), root: any ViewPresentable) {
        animationDelegate = .attached(to: rootViewController)
        super.init(rootViewController: rootViewController, initialTransition: .push(root))
        animationDelegate.addCoordinator(self)
    }
}

#endif
