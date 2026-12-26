//
//  SplitCoordinator.swift
//  XCoordinator
//
//  Created by Paul Kraft on 30.07.18.
//  Copyright © 2018 QuickBird Studios. All rights reserved.
//

#if canImport(UIKit)

public import UIKit
import OSLog
import SwiftCoordinator
import CoordinatorSupport

/// A base class for coordinators whose root view controller is a split view controller.
@MainActor
open class SplitCoordinator<Route: Routable>: ViewCoordinator<Route, SplitTransition> {
    ///
    /// Creates a coordinator and triggers `initialRoute`, without animation, before the
    /// initializer returns.
    ///
    /// The default root view controller has no columns, only `viewControllers`. Pass one
    /// created with `UISplitViewController(style:)` to use transitions that take a column.
    ///
    public override init(rootViewController: UISplitViewController = .init(), initialRoute: Route?) {
        super.init(rootViewController: rootViewController, initialRoute: initialRoute)
    }

    ///
    /// Creates a coordinator and shows the given presentables, without animation, before the
    /// initializer returns.
    ///
    /// - Parameters:
    ///   - rootViewController: The split view controller, with or without a column style.
    ///   - primary: The presentable to show as primary.
    ///   - secondary: The presentable to show as secondary. Optional, because a detail page
    ///     might not be useful right away on a small screen.
    ///   - supplementary: The presentable to show between them. Only a split view controller
    ///     with the triple-column style has a place for it.
    ///
    public init(
        rootViewController: UISplitViewController = .init(),
        primary: any ViewPresentable,
        secondary: (any ViewPresentable)?,
        supplementary: (any ViewPresentable)? = nil
    ) {
        let style = rootViewController.style
        if supplementary != nil, style != .tripleColumn {
            logger.warning("Ignored the supplementary presentable: \(String(describing: rootViewController), privacy: .public) doesn't have the triple-column style.")
        }
        let initialTransition: SplitTransition
        switch style {
        case .doubleColumn:
            initialTransition = .multiple(.set(primary, for: .primary), .set(secondary, for: .secondary))
        case .tripleColumn:
            initialTransition = .multiple(.set(primary, for: .primary), .set(supplementary, for: .supplementary), .set(secondary, for: .secondary))
        default:
            initialTransition = .set([primary, secondary].compactMap { $0 })
        }
        super.init(rootViewController: rootViewController, initialTransition: initialTransition)
    }
}

#endif
