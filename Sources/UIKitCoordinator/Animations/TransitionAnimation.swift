//
//  TransitionAnimation.swift
//  XCoordinator
//
//  Created by Paul Kraft on 26.11.18.
//  Copyright © 2018 QuickBird Studios. All rights reserved.
//

#if canImport(UIKit)

public import UIKit

/// An animation a `ViewControllerAnimation` can use, interactive or not.
@MainActor
public protocol TransitionAnimation: UIViewControllerAnimatedTransitioning {
    ///
    /// Controls the animation's progress while it is interactive. `nil` for an animation
    /// that is not.
    ///
    /// `start()` may create a new one. From then until `cleanup()`, this returns the same
    /// instance, and `nil` before and after: UIKit makes every transition interactive that has
    /// an interaction controller.
    ///
    var interactionController: (any PercentDrivenInteractionController)? { get }

    /// Prepares the animation for an interactive transition, for example by creating a new
    /// interaction controller.
    func start()

    /// Cleans up after the interactive part of a transition has ended, for example by releasing
    /// the interaction controller. Called once for each call to `start()`.
    func cleanup()
}

///
/// An interaction controller that is updated with a percentage of completion, and can cancel
/// or finish the transition from there.
///
/// `UIPercentDrivenInteractiveTransition` is UIKit's implementation.
///
@MainActor
public protocol PercentDrivenInteractionController: UIViewControllerInteractiveTransitioning {
    /// Moves the animation to `percentComplete`, from 0 to 1.
    func update(_ percentComplete: CGFloat)

    /// Runs the animation back to its start.
    func cancel()

    /// Runs the animation from its current progress to its end.
    func finish()
}

extension UIPercentDrivenInteractiveTransition: PercentDrivenInteractionController {}

#endif
