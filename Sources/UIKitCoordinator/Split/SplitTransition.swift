//
//  UISplitViewController+Transition.swift
//  XCoordinator
//
//  Created by Paul Kraft on 10.01.19.
//  Copyright © 2018 QuickBird Studios. All rights reserved.
//

#if canImport(UIKit)

public import UIKit
import SwiftCoordinator
import CoordinatorSupport

/// Transitions performed on a split view controller.
public typealias SplitTransition = Transition<UISplitViewController>

// UIKit reports the end of none of these changes, so they all complete at once.
extension Transition where ViewController: UISplitViewController {
    ///
    /// Sets the split view controller's `viewControllers`: the primary one, then the
    /// supplementary one if there are three, then the secondary one.
    ///
    /// For a split view controller with a column style, prefer `set(_:for:)`.
    ///
    public static func set(_ presentables: [any ViewPresentable]) -> Self {
        Self(presentables: presentables) { context, completion in
            let splitViewController = context.viewController
            splitViewController.viewControllers = presentables.map { $0.viewController }
            splitViewController.columnContents.replaceAll(with: presentables)
            for presentable in presentables {
                presentable.notifyPresented(from: splitViewController)
            }
            completion()
        }
    }

    ///
    /// Puts a presentable in a column, or empties the column.
    ///
    /// A coordinator in a column remains a child until the column is set again, even while
    /// the column is hidden or the split view controller collapsed.
    ///
    /// - Parameters:
    ///   - presentable: The presentable to show, or `nil` to empty the column.
    ///   - column: The column to set. The split view controller's style must have it.
    ///
    public static func set(_ presentable: (any ViewPresentable)?, for column: UISplitViewController.Column) -> Self {
        Self(presentables: presentable.map { [$0] } ?? []) { context, completion in
            let splitViewController = context.viewController
            splitViewController.setViewController(presentable?.viewController, for: column)
            splitViewController.columnContents.replace(column, with: presentable)
            presentable?.notifyPresented(from: splitViewController)
            completion()
        }
    }

    /// Shows a column. When the split view controller is collapsed, brings the column to the
    /// front.
    public static func show(_ column: UISplitViewController.Column) -> Self {
        changeColumns { $0.show(column) }
    }

    /// Hides a column.
    public static func hide(_ column: UISplitViewController.Column) -> Self {
        changeColumns { $0.hide(column) }
    }

    private static func changeColumns(_ change: @escaping @MainActor (_ splitViewController: UISplitViewController) -> Void) -> Self {
        Self { context, completion in
            if context.options.animated {
                change(context.viewController)
            } else {
                // UIKit's methods take no `animated` argument.
                UIView.performWithoutAnimation {
                    change(context.viewController)
                }
            }
            completion()
        }
    }
}

#endif
