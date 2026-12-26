//
//  NavigationAnimationDelegate.swift
//  XCoordinator
//
//  Created by Paul Kraft on 24.10.18.
//  Copyright © 2018 QuickBird Studios. All rights reserved.
//

#if canImport(UIKit)

public import UIKit
import CoordinatorSupport

///
/// The delegate a `NavigationCoordinator` gives its navigation controller.
///
/// It makes view controllers use the animations that transitions set on them, for swiping
/// back too, prunes coordinators whose view controllers have left the stack, and forwards
/// every delegate method to the coordinator's own `delegate`.
///
/// One instance serves one navigation controller, which keeps it alive. To change when an
/// interactive pop succeeds, subclass it and set an instance as the navigation controller's
/// delegate before creating the coordinator.
///
@MainActor
open class NavigationAnimationDelegate: NSObject {
    nonisolated(unsafe) private static var associationKey: UInt8 = 0

    // MARK: Interactive pop

    /// The velocity, in points per second, above which an interactive pop succeeds whatever
    /// its progress. Half the width of the navigation controller's view by default.
    open var velocityThreshold: CGFloat {
        (navigationController?.viewIfLoaded?.bounds.width ?? 0) / 2
    }

    /// The progress, from 0 to 1, above which an interactive pop succeeds whatever its
    /// velocity.
    open var transitionProgressThreshold: CGFloat { 0.5 }

    // MARK: Stored properties

    private(set) weak var navigationController: UINavigationController?

    /// The coordinators whose root view controller is the navigation controller.
    private let coordinators = NSHashTable<CoordinatorNode>.weakObjects()

    /// Whether UIKit was last given an animation of the application's. It then refuses its own
    /// pop gestures until it has performed a transition with an animation of its own.
    private var hasProvidedAnimation = false

    #if !os(tvOS)
    private var popGestureHandlers: [InteractivePopGestureHandler] = []
    #endif

    /// `responds(to:)`, which is not isolated, reads it. Weak references can be loaded on any
    /// thread, and only the main actor writes this one.
    nonisolated(unsafe) private weak var forwardingDelegate: (any UINavigationControllerDelegate)?

    /// The application's own delegate.
    var delegate: (any UINavigationControllerDelegate)? {
        get { forwardingDelegate }
        set {
            forwardingDelegate = newValue
            // A navigation controller asks its delegate once, when it is set, which methods it
            // implements, and ignores being given the same one again.
            if let navigationController, navigationController.delegate === self {
                navigationController.delegate = nil
                navigationController.delegate = self
            }
        }
    }

    // MARK: Attaching

    /// Returns the animation delegate `navigationController` has, or gives it one.
    static func attached(to navigationController: UINavigationController) -> NavigationAnimationDelegate {
        let animationDelegate = navigationController.delegate as? NavigationAnimationDelegate ?? NavigationAnimationDelegate()
        animationDelegate.attach(to: navigationController)
        return animationDelegate
    }

    private func attach(to navigationController: UINavigationController) {
        guard self.navigationController !== navigationController else { return }
        self.navigationController = navigationController
        if let previousDelegate = navigationController.delegate, previousDelegate !== self {
            forwardingDelegate = previousDelegate
        }
        navigationController.delegate = self
        // The navigation controller references its delegate weakly, but can outlive the
        // coordinator. Its pop gestures must not lose their handler then.
        objc_setAssociatedObject(navigationController, &Self.associationKey, self, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    /// Prunes the children of `coordinator`, and of those above it, whenever the navigation
    /// controller has shown another view controller.
    func addCoordinator(_ coordinator: CoordinatorNode) {
        coordinators.add(coordinator)
    }

    // MARK: Pop gestures

    /// The animation for popping the top view controller, if a transition has set one.
    var popAnimation: (any TransitionAnimation)? {
        guard let topViewController = navigationController?.topViewController else { return nil }
        return topViewController.transitioningDelegate?.animationController?(forDismissed: topViewController) as? any TransitionAnimation
    }

    #if !os(tvOS)
    ///
    /// Takes over UIKit's pop gestures when they would not do the right thing, which is to
    /// perform the application's animation, or to begin at all after one was performed.
    /// Otherwise leaves them to UIKit, whose handling knows more: how to resolve conflicts
    /// with scroll views, for example.
    ///
    private func updatePopGestures() {
        guard let navigationController else { return }
        // UIKit replaces its gesture recognizers when the layout direction changes.
        let popGestureRecognizers = navigationController.popGestureRecognizers
        popGestureHandlers.removeAll { handler in
            !popGestureRecognizers.contains { $0 === handler.gestureRecognizer }
        }
        for popGestureRecognizer in popGestureRecognizers where !popGestureHandlers.contains(where: { $0.gestureRecognizer === popGestureRecognizer }) {
            popGestureHandlers.append(InteractivePopGestureHandler(gestureRecognizer: popGestureRecognizer, animationDelegate: self))
        }
        let isHandlingNeeded = hasProvidedAnimation || popAnimation != nil
        for popGestureHandler in popGestureHandlers {
            if isHandlingNeeded {
                popGestureHandler.takeOver()
            } else {
                popGestureHandler.handBack()
            }
        }
    }

    /// UIKit is about to perform a pop with its own animation, which it does not ask the
    /// delegate about.
    func popGestureWillUseSystemAnimation() {
        hasProvidedAnimation = false
    }
    #endif
}

// MARK: - UINavigationControllerDelegate

// All of the protocol's methods must be implemented here, so that the application's delegate
// receives them. A test compares this class with the SDK's protocol.
extension NavigationAnimationDelegate: UINavigationControllerDelegate {
    open func navigationController(
        _ navigationController: UINavigationController,
        willShow viewController: UIViewController,
        animated: Bool
    ) {
        delegate?.navigationController?(navigationController, willShow: viewController, animated: animated)
    }

    /// Also called when the user has popped a view controller, which no transition reports.
    open func navigationController(
        _ navigationController: UINavigationController,
        didShow viewController: UIViewController,
        animated: Bool
    ) {
        // Not attached yet when the application set this delegate itself.
        attach(to: navigationController)
        #if !os(tvOS)
        updatePopGestures()
        #endif
        for coordinator in coordinators.allObjects {
            coordinator.removeChildrenIfNeededUpToRoot()
        }
        delegate?.navigationController?(navigationController, didShow: viewController, animated: animated)
    }

    ///
    /// Returns the animation set on the view controller being pushed or popped, or else the
    /// one the application's delegate provides.
    ///
    open func navigationController(
        _ navigationController: UINavigationController,
        animationControllerFor operation: UINavigationController.Operation,
        from sourceViewController: UIViewController,
        to destinationViewController: UIViewController
    ) -> (any UIViewControllerAnimatedTransitioning)? {
        let transitionAnimation: (any UIViewControllerAnimatedTransitioning)?
        switch operation {
        case .push:
            transitionAnimation = destinationViewController.transitioningDelegate?
                .animationController?(forPresented: destinationViewController, presenting: navigationController, source: sourceViewController)
        case .pop:
            transitionAnimation = sourceViewController.transitioningDelegate?
                .animationController?(forDismissed: sourceViewController)
        case .none:
            transitionAnimation = nil
        @unknown default:
            transitionAnimation = nil
        }
        let animationController = transitionAnimation
            ?? delegate?.navigationController?(navigationController, animationControllerFor: operation, from: sourceViewController, to: destinationViewController)
        hasProvidedAnimation = animationController != nil
        #if !os(tvOS)
        if hasProvidedAnimation {
            // Now, because UIKit need not call `didShow` for a transition that is cancelled.
            updatePopGestures()
        }
        #endif
        return animationController
    }

    /// Returns the interaction controller of a `TransitionAnimation`, or else the one the
    /// application's delegate provides.
    open func navigationController(
        _ navigationController: UINavigationController,
        interactionControllerFor animationController: any UIViewControllerAnimatedTransitioning
    ) -> (any UIViewControllerInteractiveTransitioning)? {
        (animationController as? any TransitionAnimation)?.interactionController
            ?? delegate?.navigationController?(navigationController, interactionControllerFor: animationController)
    }

    #if !os(tvOS)
    // UIKit has defaults of its own for the two methods below, so this class only claims to
    // implement them when the application's delegate does. That one may be gone by the time
    // UIKit calls them, and the values are UIKit's defaults then.

    public func navigationControllerSupportedInterfaceOrientations(_ navigationController: UINavigationController) -> UIInterfaceOrientationMask {
        delegate?.navigationControllerSupportedInterfaceOrientations?(navigationController)
            ?? (navigationController.traitCollection.userInterfaceIdiom == .phone ? .allButUpsideDown : .all)
    }

    public func navigationControllerPreferredInterfaceOrientationForPresentation(_ navigationController: UINavigationController) -> UIInterfaceOrientation {
        delegate?.navigationControllerPreferredInterfaceOrientationForPresentation?(navigationController) ?? .portrait
    }

    nonisolated open override func responds(to selector: Selector!) -> Bool {
        switch selector {
        case #selector(NavigationAnimationDelegate.navigationControllerSupportedInterfaceOrientations(_:)),
             #selector(NavigationAnimationDelegate.navigationControllerPreferredInterfaceOrientationForPresentation(_:)):
            return forwardingDelegate?.responds(to: selector) ?? false
        default:
            return super.responds(to: selector)
        }
    }
    #endif
}

#if !os(tvOS)
extension UINavigationController {
    /// UIKit's gestures for popping: from the screen edge and, on newer systems, from anywhere
    /// in the content. They have the same target and the same delegate.
    fileprivate var popGestureRecognizers: [UIGestureRecognizer] {
        var popGestureRecognizers = [interactivePopGestureRecognizer]
        if #available(iOS 26.0, macCatalyst 26.0, visionOS 26.0, *) {
            popGestureRecognizers.append(interactiveContentPopGestureRecognizer)
        }
        return popGestureRecognizers.compactMap { $0 }
    }
}
#endif

#endif
