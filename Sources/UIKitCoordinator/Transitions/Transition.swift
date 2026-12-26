//
//  Transition.swift
//  XCoordinator
//
//  Created by Stefan Kofler on 30.04.18.
//  Copyright © 2018 QuickBird Studios. All rights reserved.
//

#if canImport(UIKit)

public import UIKit
import SwiftCoordinator
import CoordinatorSupport

@MainActor
public struct Transition<ViewController: UIViewController>: TransitionProtocol {
    ///
    /// What a transition works with when it is performed: the performing coordinator's
    /// root view controller, and the options the route was triggered with.
    ///
    @MainActor
    public struct Context {
        /// The view controller the transition is performed on.
        public let viewController: ViewController

        /// The options the route was triggered with.
        public let options: TransitionOptions
    }

    // MARK: Stored properties

    private let performClosure: @MainActor (_ context: Context, _ completion: @escaping PresentationHandler) -> Void

    public let presentables: [any Presentable]

    public let animation: (any TransitionAnimation)?

    ///
    /// Everything known to take part in the transition: besides `presentables`, the coordinators
    /// it is handed over to and what they show. An interactive transition looks for UIKit's
    /// transition there.
    ///
    let participants: [any Presentable]

    // MARK: Initialization

    ///
    /// Creates a transition from a closure that performs it.
    ///
    /// - Parameters:
    ///   - presentables: What the transition shows. Coordinators among them become
    ///     children of the performing coordinator, unless they have a parent already.
    ///   - animation: The animation the transition uses, if it is not UIKit's own. An
    ///     interactive transition needs it to update the animation's progress.
    ///   - perform: Performs the transition. Call `completion` exactly once on every
    ///     path, early returns included, and after the animations have ended; a
    ///     `.multiple` chain stalls on a dropped completion.
    ///
    public init(
        presentables: [any Presentable] = [],
        animation: (any TransitionAnimation)? = nil,
        perform: @escaping @MainActor (_ context: Context, _ completion: @escaping PresentationHandler) -> Void
    ) {
        self.init(presentables: presentables, participants: presentables, animation: animation, perform: perform)
    }

    init(
        presentables: [any Presentable],
        participants: [any Presentable],
        animation: (any TransitionAnimation)?,
        perform: @escaping @MainActor (_ context: Context, _ completion: @escaping PresentationHandler) -> Void
    ) {
        self.presentables = presentables
        self.participants = participants
        self.animation = animation
        self.performClosure = perform
    }

    // MARK: Performing

    public func perform(on viewController: ViewController, with options: TransitionOptions, completion: PresentationHandler?) {
        let completionGuard = CompletionGuard(completion: completion, transitionDescription: String(describing: Self.self))
        let context = Context(viewController: viewController, options: options)
        performClosure(context) { completionGuard.fulfill() }
    }

    /// Performs the transition with a context another transition was given.
    func perform(in context: Context, completion: PresentationHandler?) {
        perform(on: context.viewController, with: context.options, completion: completion)
    }
}

/// Lets `Transition.participants` be read where only `TransitionProtocol` is known.
@MainActor
private protocol TransitionParticipantsProviding {
    var participants: [any Presentable] { get }
}

extension Transition: TransitionParticipantsProviding {}

extension TransitionProtocol {
    /// What `Transition.participants` says, or for other implementations their `presentables`.
    var knownParticipants: [any Presentable] {
        (self as? any TransitionParticipantsProviding)?.participants ?? presentables
    }
}

#endif
