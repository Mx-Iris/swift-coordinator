//
//  TransitionProtocol.swift
//  XCoordinator
//
//  Created by Paul Kraft on 13.09.18.
//  Copyright © 2018 QuickBird Studios. All rights reserved.
//

#if canImport(UIKit)

import SwiftCoordinator
import CoordinatorSupport

///
/// What a coordinator performs for a route. `Transition` is the implementation the
/// library provides.
///
@MainActor
public protocol TransitionProtocol<Target> {
    /// The type of the object the transition is performed on. For a `ViewCoordinator` that is
    /// its root view controller.
    associatedtype Target: AnyObject

    /// What the transition shows to the user. Coordinators among them become children
    /// of the coordinator performing the transition, unless they have a parent already.
    /// Only the scene coordinator whose window gets one as its content takes it over from that.
    var presentables: [any Presentable] { get }

    /// The animation the transition uses, or `nil` when it uses UIKit's own. An
    /// interactive transition drives this animation's interaction controller.
    var animation: (any TransitionAnimation)? { get }

    ///
    /// Performs the transition on `target`.
    ///
    /// - Warning:
    ///     Prefer triggering a route, or a coordinator's `performTransition`, over calling
    ///     this directly: neither the coordinator tree nor completed routes are updated here.
    ///
    func perform(on target: Target, with options: TransitionOptions, completion: PresentationHandler?)
    static func multiple(_ transitions: [Self]) -> Self
}

extension TransitionProtocol {

    ///
    /// Creates a compound transition by chaining multiple transitions together.
    ///
    /// - Parameter transitions:
    ///     The transitions to be chained to form a combined transition.
    ///
    public static func multiple(_ transitions: Self...) -> Self {
        return multiple(transitions)
    }

}

#endif
