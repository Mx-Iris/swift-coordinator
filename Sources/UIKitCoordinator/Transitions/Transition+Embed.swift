//
//  Embed.swift
//  XCoordinator
//
//  Created by Paul Kraft on 08.05.23.
//  Copyright © 2023 QuickBird Studios. All rights reserved.
//

#if canImport(UIKit)

public import UIKit
import SwiftCoordinator
import CoordinatorSupport

extension Transition where Target: UIViewController {
    ///
    /// Embeds a presentable's view controller into a view.
    ///
    /// The embedded view controller becomes a child of the view controller that owns
    /// `containerView` — found by walking the responder chain up to, and not past, the
    /// window — or of the transition's context view controller when no view controller
    /// owns it. Its view is pinned to `containerView` with constraints.
    ///
    /// - Parameters:
    ///   - presentable: The presentable to embed.
    ///   - containerView: The view to embed into.
    ///   - replacing: When `true` (the default), removes previously embedded child
    ///     view controllers whose views are direct subviews of `containerView`.
    ///
    public static func embed(_ presentable: any ViewPresentable, in containerView: UIView, replacing: Bool = true) -> Self {
        embed(presentable, containerViewController: { containerView.owningViewController }, containerView: { containerView }, replacing: replacing)
    }

    ///
    /// Embeds a presentable's view controller into a view controller's view.
    ///
    /// The embedded view controller becomes a child of `containerViewController`, and
    /// its view is pinned to `containerViewController.view` with constraints.
    ///
    /// - Parameters:
    ///   - presentable: The presentable to embed.
    ///   - containerViewController: The view controller to embed into.
    ///   - replacing: When `true` (the default), removes previously embedded child
    ///     view controllers whose views are direct subviews of the container's view.
    ///
    public static func embed(_ presentable: any ViewPresentable, in containerViewController: UIViewController, replacing: Bool = true) -> Self {
        embed(presentable, containerViewController: { containerViewController }, containerView: { containerViewController.view }, replacing: replacing)
    }

    // MARK: Implementation

    ///
    /// Shared by both `embed` overloads. The container is read through closures so that
    /// nothing — not even a container view controller's view — is loaded before the
    /// transition is performed.
    ///
    private static func embed(
        _ presentable: any ViewPresentable,
        containerViewController containerViewControllerProvider: @escaping @MainActor () -> UIViewController?,
        containerView containerViewProvider: @escaping @MainActor () -> UIView,
        replacing: Bool
    ) -> Self {
        Self(presentables: [presentable]) { context, completion in
            let containerViewController = containerViewControllerProvider() ?? context.viewController
            let containerView = containerViewProvider()
            if replacing {
                for childViewController in containerViewController.children where childViewController.viewIfLoaded?.superview === containerView {
                    childViewController.willMove(toParent: nil)
                    childViewController.view.removeFromSuperview()
                    childViewController.removeFromParent()
                }
            }
            let embeddedViewController = presentable.viewController
            containerViewController.addChild(embeddedViewController)
            let embeddedView: UIView = embeddedViewController.view
            embeddedView.translatesAutoresizingMaskIntoConstraints = false
            containerView.addSubview(embeddedView)
            NSLayoutConstraint.activate([
                embeddedView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
                embeddedView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
                embeddedView.topAnchor.constraint(equalTo: containerView.topAnchor),
                embeddedView.bottomAnchor.constraint(equalTo: containerView.bottomAnchor),
            ])
            embeddedViewController.didMove(toParent: containerViewController)
            presentable.notifyPresented(from: containerViewController)
            completion()
        }
    }
}

#endif
