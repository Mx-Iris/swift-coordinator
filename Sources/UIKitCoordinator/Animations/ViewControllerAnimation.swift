//
//  Animation.swift
//  XCoordinator
//
//  Created by Stefan Kofler on 03.05.18.
//  Copyright © 2018 QuickBird Studios. All rights reserved.
//

#if canImport(UIKit)

public import UIKit

///
/// The animations a transition uses to show a presentable and to take it away again.
///
/// Transitions set it as the `transitioningDelegate` of the view controller they show or
/// dismiss. Passing `nil` instead of an animation leaves the current one in place.
///
/// - Important:
///     View controllers reference their `transitioningDelegate` weakly. Keep the animation
///     alive yourself for as long as the presentable is shown, or its dismissal falls back
///     to UIKit's own animation.
///
@MainActor
open class ViewControllerAnimation: NSObject {
    /// Replaces a previously set animation with UIKit's own. To turn animations off, trigger
    /// the route with non-animating `TransitionOptions` instead.
    public static let `default` = ViewControllerAnimation(presentation: nil, dismissal: nil)

    /// The animation performed when transitioning to a presentable.
    open var presentationAnimation: (any TransitionAnimation)?

    /// The animation performed when transitioning away from a presentable.
    open var dismissalAnimation: (any TransitionAnimation)?

    ///
    /// - Parameters:
    ///   - presentation: The animation performed when transitioning to a presentable.
    ///   - dismissal: The animation performed when transitioning away from a presentable.
    ///
    public init(presentation: (any TransitionAnimation)?, dismissal: (any TransitionAnimation)?) {
        self.presentationAnimation = presentation
        self.dismissalAnimation = dismissal
        super.init()
    }
}

// MARK: - UIViewControllerTransitioningDelegate

extension ViewControllerAnimation: UIViewControllerTransitioningDelegate {
    open func animationController(
        forPresented presented: UIViewController,
        presenting: UIViewController,
        source: UIViewController
    ) -> (any UIViewControllerAnimatedTransitioning)? {
        presentationAnimation
    }

    open func animationController(forDismissed dismissed: UIViewController) -> (any UIViewControllerAnimatedTransitioning)? {
        dismissalAnimation
    }

    open func interactionControllerForPresentation(using animator: any UIViewControllerAnimatedTransitioning) -> (any UIViewControllerInteractiveTransitioning)? {
        presentationAnimation?.interactionController
    }

    open func interactionControllerForDismissal(using animator: any UIViewControllerAnimatedTransitioning) -> (any UIViewControllerInteractiveTransitioning)? {
        dismissalAnimation?.interactionController
    }
}

#endif
