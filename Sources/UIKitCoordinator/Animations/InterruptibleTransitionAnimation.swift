//
//  InterruptibleTransitionAnimation.swift
//  XCoordinator
//
//  Created by Paul Kraft on 24.12.18.
//

#if canImport(UIKit)

public import UIKit

///
/// An interactive animation performed by a property animator, so that it can also be paused,
/// reversed and resumed once it is running.
///
@MainActor
open class InterruptibleTransitionAnimation: InteractiveTransitionAnimation {
    private let interruptibleAnimatorProvider: @MainActor (_ context: any UIViewControllerContextTransitioning) -> any UIViewImplicitlyAnimating

    /// The animator of the transition whose context is `animatedContext`.
    private var currentAnimator: (any UIViewImplicitlyAnimating)?
    private weak var animatedContext: (any UIViewControllerContextTransitioning)?

    ///
    /// - Parameters:
    ///   - duration: The duration of the animation, in seconds, when nothing drives it.
    ///   - makeInterruptibleAnimator: Creates the animator, once for each transition, usually a
    ///     `UIViewPropertyAnimator`. Its completion must call `completeTransition(_:)` on the
    ///     context, with `false` when `transitionWasCancelled` is `true`. Do not start it.
    ///   - makeInteractionController: Creates the interaction controller, once for each
    ///     interactive transition. A `UIPercentDrivenInteractiveTransition` by default.
    ///
    public init(
        duration: TimeInterval,
        makeInterruptibleAnimator: @escaping @MainActor (_ context: any UIViewControllerContextTransitioning) -> any UIViewImplicitlyAnimating,
        makeInteractionController: @escaping @MainActor () -> (any PercentDrivenInteractionController)? = { UIPercentDrivenInteractiveTransition() }
    ) {
        self.interruptibleAnimatorProvider = makeInterruptibleAnimator
        super.init(duration: duration, performAnimation: { _ in }, makeInteractionController: makeInteractionController)
    }

    /// Creates the animator of a transition that is about to start, by default with the closure
    /// given to the initializer.
    open func makeInterruptibleAnimator(using transitionContext: any UIViewControllerContextTransitioning) -> any UIViewImplicitlyAnimating {
        interruptibleAnimatorProvider(transitionContext)
    }

    /// Starts the transition's animator.
    open override func animateTransition(using transitionContext: any UIViewControllerContextTransitioning) {
        interruptibleAnimator(using: transitionContext).startAnimation()
    }

    ///
    /// Returns the transition's animator. UIKit asks several times during a transition and
    /// expects the same one, so it is kept until it has finished.
    ///
    /// The Objective-C name is spelled out because the superclass declares the conformance:
    /// UIKit has to find this method to treat the animation as interruptible.
    ///
    @objc(interruptibleAnimatorForTransition:)
    open func interruptibleAnimator(using transitionContext: any UIViewControllerContextTransitioning) -> any UIViewImplicitlyAnimating {
        if let currentAnimator, animatedContext === transitionContext {
            return currentAnimator
        }
        let animator = makeInterruptibleAnimator(using: transitionContext)
        currentAnimator = animator
        animatedContext = transitionContext
        animator.addCompletion? { [weak self, weak animator] _ in
            guard let self, let animator, self.currentAnimator === animator else { return }
            self.currentAnimator = nil
            self.animatedContext = nil
        }
        return animator
    }
}

#endif
