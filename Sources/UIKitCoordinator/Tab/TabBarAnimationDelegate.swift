//
//  TabBarAnimationDelegate.swift
//  XCoordinator
//
//  Created by Paul Kraft on 24.10.18.
//  Copyright © 2018 QuickBird Studios. All rights reserved.
//

#if canImport(UIKit)

import UIKit
import ObjectiveC
import CoordinatorSupport

///
/// The delegate a `TabBarCoordinator` gives its tab bar controller, so that transitions can
/// choose the animation between two tabs.
///
/// Every other delegate method goes to `delegate`, the one the coordinator's user set.
/// UIKit asks a delegate which methods it implements and behaves differently for a missing
/// one: a delegate with `tabBarController(_:shouldSelectTab:)`, for example, may no longer be
/// asked `tabBarController(_:shouldSelect:)`. So this class does not implement those methods
/// with default answers. It claims exactly the ones `delegate` implements, and lets the
/// Objective-C runtime forward the calls. Methods a later system adds to the protocol are
/// covered as well.
///
@MainActor
final class TabBarAnimationDelegate: NSObject {
    // Unchecked because `responds(to:)` and `forwardingTarget(for:)` are not isolated. Weak
    // references can be read from any thread, and only the main actor writes this one.
    private(set) nonisolated(unsafe) weak var delegate: (any UITabBarControllerDelegate)?

    /// The methods of the protocol this class answers itself, whatever `delegate` implements.
    ///
    /// Claiming the two for animations all the time has no side effect, unlike the corresponding
    /// one of a navigation controller's delegate: UIKit calls them for each change, and treats
    /// `nil` like a missing method, by using the animation it has by default. Nothing else in it
    /// depends on them. (Checked in UIKit of iOS 18.7 and 27.0.)
    private nonisolated static let ownSelectors: Set<Selector> = {
        #if os(visionOS)
        return []
        #else
        return [
            #selector((any UITabBarControllerDelegate).tabBarController(_:interactionControllerFor:)),
            #selector((any UITabBarControllerDelegate).tabBarController(_:animationControllerForTransitionFrom:to:)),
        ]
        #endif
    }()

    /// Makes this object the delegate of `tabBarController`. A delegate it already has keeps
    /// receiving its calls, through `delegate`.
    func install(on tabBarController: UITabBarController) {
        delegate = tabBarController.delegate
        tabBarController.delegate = self
    }

    /// Replaces the delegate that calls are forwarded to.
    func setDelegate(_ newDelegate: (any UITabBarControllerDelegate)?, of tabBarController: UITabBarController) {
        delegate = newDelegate
        // UITabBarController looks up some of the methods once, when its delegate changes, and
        // ignores setting the same delegate again. Make it look again.
        guard tabBarController.delegate === self else { return }
        tabBarController.delegate = nil
        tabBarController.delegate = self
    }

    // MARK: Forwarding

    override func responds(to selector: Selector!) -> Bool {
        guard let selector, Self.isForwarded(selector) else { return super.responds(to: selector) }
        return delegate?.responds(to: selector) ?? false
    }

    override func forwardingTarget(for selector: Selector!) -> Any? {
        guard let selector, Self.isForwarded(selector) else { return super.forwardingTarget(for: selector) }
        return delegate
    }

    private nonisolated static func isForwarded(_ selector: Selector) -> Bool {
        // The protocol inherits the methods of the NSObject protocol, which stay with this object.
        guard !ownSelectors.contains(selector), !NSObject.instancesRespond(to: selector) else { return false }
        let methodDescription = protocol_getMethodDescription((any UITabBarControllerDelegate).self, selector, false, true)
        return methodDescription.name != nil
    }
}

// MARK: - UITabBarControllerDelegate

extension TabBarAnimationDelegate: UITabBarControllerDelegate {
    // UIKit has no custom tab animations on visionOS.
    #if !os(visionOS)
    /// The interaction controller of a `TransitionAnimation`. Without one, what the user's
    /// delegate returns.
    func tabBarController(
        _ tabBarController: UITabBarController,
        interactionControllerFor animationController: any UIViewControllerAnimatedTransitioning
    ) -> (any UIViewControllerInteractiveTransitioning)? {
        (animationController as? any TransitionAnimation)?.interactionController
            ?? delegate?.tabBarController?(tabBarController, interactionControllerFor: animationController)
    }

    /// The presentation animation of the tab being selected, which transitions set as its
    /// `transitioningDelegate`. Without one, what the user's delegate returns.
    func tabBarController(
        _ tabBarController: UITabBarController,
        animationControllerForTransitionFrom fromViewController: UIViewController,
        to toViewController: UIViewController
    ) -> (any UIViewControllerAnimatedTransitioning)? {
        toViewController.transitioningDelegate?.animationController?(
            forPresented: toViewController,
            presenting: tabBarController,
            source: fromViewController
        ) ?? delegate?.tabBarController?(tabBarController, animationControllerForTransitionFrom: fromViewController, to: toViewController)
    }
    #endif

    // UITabBarController remembers whether its delegate implements the two orientation
    // methods, and then calls them without asking again. The user's delegate is referenced
    // weakly, so it can be gone by then: these need an implementation to fall back on.
    #if !os(tvOS) && !os(visionOS)
    func tabBarControllerSupportedInterfaceOrientations(_ tabBarController: UITabBarController) -> UIInterfaceOrientationMask {
        if let supportedInterfaceOrientations = delegate?.tabBarControllerSupportedInterfaceOrientations?(tabBarController) {
            return supportedInterfaceOrientations
        }
        // What UIViewController supports by default.
        return tabBarController.traitCollection.userInterfaceIdiom == .phone ? .allButUpsideDown : .all
    }

    func tabBarControllerPreferredInterfaceOrientationForPresentation(_ tabBarController: UITabBarController) -> UIInterfaceOrientation {
        delegate?.tabBarControllerPreferredInterfaceOrientationForPresentation?(tabBarController) ?? .portrait
    }
    #endif
}

#endif
