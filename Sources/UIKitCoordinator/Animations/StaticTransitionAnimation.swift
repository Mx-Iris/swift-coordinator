//
//  StaticTransitionAnimation.swift
//  XCoordinator
//
//  Created by Stefan Kofler on 03.05.18.
//  Copyright © 2018 QuickBird Studios. All rights reserved.
//

#if canImport(UIKit)

public import UIKit

///
/// An animation that always runs from start to end.
///
/// Prefer `InteractiveTransitionAnimation`, which is as simple to create, when a gesture may
/// drive the animation. Use this class for animation code that cannot be driven.
///
@MainActor
open class StaticTransitionAnimation: NSObject, TransitionAnimation {
    private let duration: TimeInterval
    private let performAnimation: @MainActor (_ context: any UIViewControllerContextTransitioning) -> Void

    /// Always `nil`: nothing drives a static animation.
    open var interactionController: (any PercentDrivenInteractionController)? { nil }

    ///
    /// - Parameters:
    ///   - duration: The duration of the animation, in seconds.
    ///   - performAnimation: Adds the destination view to the context's container view and
    ///     animates it. Must call `completeTransition(_:)` on the context when the animation
    ///     has ended.
    ///
    public init(duration: TimeInterval, performAnimation: @escaping @MainActor (_ context: any UIViewControllerContextTransitioning) -> Void) {
        self.duration = duration
        self.performAnimation = performAnimation
        super.init()
    }

    open func transitionDuration(using transitionContext: (any UIViewControllerContextTransitioning)?) -> TimeInterval {
        duration
    }

    open func animateTransition(using transitionContext: any UIViewControllerContextTransitioning) {
        performAnimation(transitionContext)
    }

    open func start() {}

    open func cleanup() {}
}

#endif
