//
//  PageCoordinator.swift
//  XCoordinator
//
//  Created by Paul Kraft on 30.07.18.
//  Copyright © 2018 QuickBird Studios. All rights reserved.
//

#if canImport(UIKit)

public import UIKit
import OSLog
public import SwiftCoordinator
import CoordinatorSupport

///
/// A coordinator whose root view controller is a `UIPageViewController`.
///
/// The coordinator sets the page view controller's data source, which provides the pages the
/// user can go to.
///
/// Coordinators among the pages of a `PageCoordinatorDataSource` stay children for as long as
/// the data source has their page, whether or not it is the one being shown. With a data
/// source of your own, a page's coordinator is pruned once its page is off screen; override
/// its `isRemovableFromParent` to keep it.
///
open class PageCoordinator<Route: Routable>: ViewCoordinator<Route, PageTransition> {
    ///
    /// The data source of the page view controller.
    ///
    /// A `PageCoordinatorDataSource` unless the coordinator was created with another one. Its
    /// pages can be changed at any time; see `PageCoordinatorDataSource.pages`.
    ///
    public let dataSource: any UIPageViewControllerDataSource

    /// The hold on the coordinators whose page the data source still has. The view controllers of
    /// pages that are not being shown have no parent, so the coordinators would be pruned.
    private var pageCoordinatorHold: ChildHold?

    // MARK: Initialization

    ///
    /// Creates a coordinator with a fixed order of pages.
    ///
    /// Every page is told that it is presented once, also those not shown at first. Without any
    /// pages, a warning is logged and nothing is shown.
    ///
    /// - Parameters:
    ///   - rootViewController: The page view controller to use.
    ///   - pages: The pages, in order.
    ///   - loop: Whether the user can go on from the last page to the first one, and back.
    ///   - firstPage: The page to show at first, one of `pages`. `nil` shows the first of
    ///     `pages`, or the first two when the page view controller is double-sided.
    ///   - secondPage: The page to show beside `firstPage`. See `set(_:_:direction:)`.
    ///   - direction: The direction of the initial change. It is not animated.
    ///
    public init(
        rootViewController: UIPageViewController,
        pages: [any ViewPresentable],
        loop: Bool = false,
        set firstPage: (any ViewPresentable)? = nil,
        _ secondPage: (any ViewPresentable)? = nil,
        direction: UIPageViewController.NavigationDirection = .forward
    ) {
        let dataSource = PageCoordinatorDataSource(pages: pages.map { $0.viewController }, loop: loop)
        self.dataSource = dataSource
        rootViewController.dataSource = dataSource

        var initialPages = [firstPage, secondPage].compactMap { $0 }
        if initialPages.isEmpty {
            initialPages = Array(pages.prefix(rootViewController.isDoubleSided ? 2 : 1))
        }
        let initialTransition: PageTransition?
        if let firstInitialPage = initialPages.first {
            let secondInitialPage = initialPages.count > 1 ? initialPages[1] : nil
            initialTransition = .multiple(.set(firstInitialPage, secondInitialPage, direction: direction), .addPages(pages))
        } else {
            logger.warning("\(String(describing: Self.self), privacy: .public) was created without any pages.")
            initialTransition = nil
        }
        super.init(rootViewController: rootViewController, initialTransition: initialTransition)
    }

    ///
    /// Creates a coordinator with a data source of your own.
    ///
    /// - Parameters:
    ///   - rootViewController: The page view controller to use.
    ///   - dataSource: The data source. The coordinator retains it.
    ///   - firstPage: The page to show at first.
    ///   - secondPage: The page to show beside `firstPage`. See `set(_:_:direction:)`.
    ///   - direction: The direction of the initial change. It is not animated.
    ///
    public init(
        rootViewController: UIPageViewController = UIPageViewController(),
        dataSource: any UIPageViewControllerDataSource,
        set firstPage: any ViewPresentable,
        _ secondPage: (any ViewPresentable)? = nil,
        direction: UIPageViewController.NavigationDirection = .forward
    ) {
        self.dataSource = dataSource
        rootViewController.dataSource = dataSource
        super.init(rootViewController: rootViewController, initialTransition: .set(firstPage, secondPage, direction: direction))
    }

    ///
    /// Creates a coordinator with a fixed order of pages, and the page view controller to show
    /// them in.
    ///
    /// - Parameters:
    ///   - transitionStyle: How the user goes from one page to the next.
    ///   - navigationOrientation: Whether the pages are arranged horizontally or vertically.
    ///   - isDoubleSided: Whether a page curl shows content on the back of a page.
    ///   - spineLocation: Where the spine of a page curl is. `nil` puts it in the middle, with
    ///     two pages shown, when `isDoubleSided`, and at UIKit's default otherwise.
    ///   - interPageSpacing: The space between two pages, for the scroll style.
    ///   - pages: The pages, in order.
    ///   - loop: Whether the user can go on from the last page to the first one, and back.
    ///   - firstPage: The page to show at first. See `init(rootViewController:pages:loop:set:_:direction:)`.
    ///   - secondPage: The page to show beside `firstPage`.
    ///   - direction: The direction of the initial change. It is not animated.
    ///
    public convenience init(
        transitionStyle: UIPageViewController.TransitionStyle = .pageCurl,
        navigationOrientation: UIPageViewController.NavigationOrientation = .horizontal,
        isDoubleSided: Bool = false,
        spineLocation: UIPageViewController.SpineLocation? = nil,
        interPageSpacing: CGFloat? = nil,
        pages: [any ViewPresentable],
        loop: Bool = false,
        set firstPage: (any ViewPresentable)? = nil,
        _ secondPage: (any ViewPresentable)? = nil,
        direction: UIPageViewController.NavigationDirection = .forward
    ) {
        let isPageCurl = transitionStyle == .pageCurl
        var options: [UIPageViewController.OptionsKey: Any] = [:]
        // Each option is valid with one of the transition styles only.
        if isPageCurl {
            if let spineLocation = spineLocation ?? (isDoubleSided ? .mid : nil) {
                options[.spineLocation] = spineLocation.rawValue
            }
        } else if let interPageSpacing {
            options[.interPageSpacing] = interPageSpacing
        }
        let rootViewController = UIPageViewController(
            transitionStyle: transitionStyle,
            navigationOrientation: navigationOrientation,
            options: options.isEmpty ? nil : options
        )
        // Setting it to `false` with the spine in the middle raises an exception.
        if isDoubleSided {
            rootViewController.isDoubleSided = true
        }
        self.init(
            rootViewController: rootViewController,
            pages: pages,
            loop: loop,
            set: firstPage,
            secondPage,
            direction: direction
        )
    }

    // MARK: Performing

    open override func performTransition(_ transition: PageTransition, with options: TransitionOptions = .default, completion: PresentationHandler? = nil) {
        holdPageCoordinators(including: transition.presentables)
        super.performTransition(transition, with: options, completion: completion)
    }

    /// Holds the coordinators whose page the data source has, among the children and
    /// `presentables`, and lets go of those whose page it no longer has.
    private func holdPageCoordinators(including presentables: [any Presentable]) {
        let pages = (dataSource as? PageCoordinatorDataSource)?.pages ?? []
        var pageCoordinators: [CoordinatorNode] = []
        for coordinator in children + presentables.compactMap({ $0 as? CoordinatorNode }) {
            guard let viewController = (coordinator as? any ViewPresentable)?.viewController,
                  pages.contains(viewController),
                  !pageCoordinators.contains(where: { $0 === coordinator })
            else { continue }
            pageCoordinators.append(coordinator)
        }
        // The previous hold lapses. Whom it held is pruned once the transition has completed.
        pageCoordinatorHold = holdChildren(of: pageCoordinators.compactMap { $0 as? any Presentable })
    }
}

#endif
