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
/// UIKit refuses its own gestures for swiping back while the delegate implements the method that
/// provides animations, even if that returns `nil`. So this class claims the method only when
/// an animation may be needed: during a transition with a custom one, while the top view
/// controller has one for its dismissal, or when the coordinator's `delegate` or a subclass
/// implements the method. A `transitioningDelegate` you set yourself is therefore not used for a
/// view controller that you push without a transition.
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

    /// Whether UIKit was last given an animation of the application's. If that is interruptible,
    /// UIKit refuses its own pop gestures until it has performed a transition with an animation
    /// of its own.
    private var hasProvidedAnimation = false

    /// Whether UIKit has asked for the animation of the transition in progress. It does not when
    /// the method is not claimed, and performs its own then.
    private var wasAskedForAnimation = false

    /// Animated changes in progress that need the method that provides animations.
    private var changesNeedingAnimationMethodCount = 0

    /// Whether UIKit has been told that this object implements the method that provides
    /// animations. `responds(to:)`, which is not isolated, reads it, and only the main actor
    /// writes it.
    nonisolated(unsafe) private var isAnimationMethodClaimed = false

    nonisolated private static let animationSelector = #selector(NavigationAnimationDelegate.navigationController(_:animationControllerFor:from:to:))

    /// Whether a subclass provides animations itself.
    private lazy var isAnimationMethodOverridden = type(of: self).instanceMethod(for: Self.animationSelector)
        != NavigationAnimationDelegate.instanceMethod(for: Self.animationSelector)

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
            isAnimationMethodClaimed = isAnimationMethodNeeded
            announceMethods()
        }
    }

    /// Makes the navigation controller find out which methods this object implements. It asks its
    /// delegate once, when it is set, and ignores being given the same one again. A transition in
    /// progress is not affected.
    private func announceMethods() {
        guard let navigationController, navigationController.delegate === self else { return }
        navigationController.delegate = nil
        navigationController.delegate = self
        #if !os(tvOS)
        // Without a view it has no gesture recognizers yet.
        if navigationController.isViewLoaded {
            updatePopGestures()
        }
        #endif
    }

    // MARK: Claiming the animation method

    private var isAnimationMethodNeeded: Bool {
        changesNeedingAnimationMethodCount > 0
            || isAnimationMethodOverridden
            || forwardingDelegate?.responds(to: Self.animationSelector) == true
            || navigationController?.topViewController?.customDismissalAnimation != nil
    }

    private func updateAnimationMethodClaim() {
        let isNeeded = isAnimationMethodNeeded
        guard isNeeded != isAnimationMethodClaimed else { return }
        isAnimationMethodClaimed = isNeeded
        announceMethods()
    }

    ///
    /// Call right before a change of the stack, with the view controller that will be on top if
    /// the change shows one, and call the returned closure once the change has ended.
    ///
    /// UIKit can ask for the animation much later than in the call that changes the stack: in the
    /// next layout pass, or after a transition in progress has ended. The method stays claimed
    /// until then.
    ///
    func prepareForChange(showing shownViewController: UIViewController?, isAnimated: Bool) -> @MainActor () -> Void {
        guard let navigationController else { return {} }
        if navigationController.transitionCoordinator == nil {
            // UIKit need not call `didShow` for a transition that is cancelled.
            wasAskedForAnimation = false
        }
        guard isAnimated,
              shownViewController?.customPresentationAnimation(in: navigationController) != nil
                || navigationController.topViewController?.customDismissalAnimation != nil
        else {
            return { self.updateAnimationMethodClaimAfterChange() }
        }
        changesNeedingAnimationMethodCount += 1
        updateAnimationMethodClaim()
        return {
            self.changesNeedingAnimationMethodCount -= 1
            self.updateAnimationMethodClaimAfterChange()
        }
    }

    /// Leaves the claim alone while another transition is in progress, such as a pop with the
    /// back button: UIKit may not have asked for its animation yet. `didShow` follows then.
    private func updateAnimationMethodClaimAfterChange() {
        guard isAnimationMethodNeeded || navigationController?.transitionCoordinator == nil else { return }
        updateAnimationMethodClaim()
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
        isAnimationMethodClaimed = isAnimationMethodNeeded
        if navigationController.delegate === self {
            // Asked before it was attached.
            navigationController.delegate = nil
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
        navigationController?.topViewController?.customDismissalAnimation as? any TransitionAnimation
    }

    #if !os(tvOS)
    ///
    /// Takes over UIKit's pop gestures when they would not do the right thing: perform the
    /// application's animation, or begin at all, which UIKit refuses while the animation method
    /// is claimed and after an interruptible animation of the application's. Otherwise leaves
    /// them to UIKit, whose handling knows more: how to resolve conflicts with scroll views, for
    /// example.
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
        let isHandlingNeeded = isAnimationMethodClaimed || hasProvidedAnimation || popAnimation != nil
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
        // Otherwise another change is under way already, and reported in turn.
        if viewController === navigationController.topViewController {
            if animated, !wasAskedForAnimation {
                hasProvidedAnimation = false
            }
            wasAskedForAnimation = false
            updateAnimationMethodClaim()
        }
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
        wasAskedForAnimation = true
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
    #endif

    nonisolated open override func responds(to selector: Selector!) -> Bool {
        switch selector {
        case Self.animationSelector:
            return isAnimationMethodClaimed
        #if !os(tvOS)
        case #selector(NavigationAnimationDelegate.navigationControllerSupportedInterfaceOrientations(_:)),
             #selector(NavigationAnimationDelegate.navigationControllerPreferredInterfaceOrientationForPresentation(_:)):
            return forwardingDelegate?.responds(to: selector) ?? false
        #endif
        default:
            return super.responds(to: selector)
        }
    }
}

extension UIViewController {
    /// The animation for dismissing or popping this view controller, unless it is UIKit's own.
    fileprivate var customDismissalAnimation: (any UIViewControllerAnimatedTransitioning)? {
        transitioningDelegate?.animationController?(forDismissed: self)
    }

    /// The animation for pushing this view controller, unless it is UIKit's own.
    fileprivate func customPresentationAnimation(in navigationController: UINavigationController) -> (any UIViewControllerAnimatedTransitioning)? {
        transitioningDelegate?.animationController?(
            forPresented: self,
            presenting: navigationController,
            source: navigationController.topViewController ?? navigationController
        )
    }
}

extension UINavigationController {
    /// See `NavigationAnimationDelegate.prepareForChange(showing:isAnimated:)`.
    func prepareForChange(showing viewController: UIViewController?, isAnimated: Bool) -> @MainActor () -> Void {
        guard let animationDelegate = delegate as? NavigationAnimationDelegate else { return {} }
        return animationDelegate.prepareForChange(showing: viewController, isAnimated: isAnimated)
    }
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
