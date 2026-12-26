//
//  PageCoordinatorDataSource.swift
//  XCoordinator
//
//  Created by Paul Kraft on 14.12.18.
//  Copyright © 2018 QuickBird Studios. All rights reserved.
//

#if canImport(UIKit)

public import UIKit
import OSLog

///
/// A page view controller's data source with a fixed order of pages.
///
/// With `loop`, the last page is followed by the first one, and the first one is preceded by
/// the last.
///
@MainActor
open class PageCoordinatorDataSource: NSObject, UIPageViewControllerDataSource {
    ///
    /// The pages, in order.
    ///
    /// Can be changed at any time. Perform a `set(_:_:direction:)` transition afterwards, so
    /// that the page view controller asks for the neighbors of the shown page again.
    ///
    /// The coordinator of a page added here is not a child of the `PageCoordinator` yet, unless
    /// that transition shows it: only a view controller is known. Call `addChild(_:)` with it
    /// before the transition. From then on it stays a child for as long as its page is here.
    ///
    open var pages: [UIViewController]

    /// Whether the user can go on from the last page to the first one, and back.
    open var loop: Bool

    public init(pages: [UIViewController], loop: Bool) {
        self.pages = pages
        self.loop = loop
        super.init()
    }

    // MARK: UIPageViewControllerDataSource

    /// The number of pages, or 0 while no page is shown.
    open func presentationCount(for pageViewController: UIPageViewController) -> Int {
        let isShowingPages = pageViewController.viewControllers?.isEmpty == false
        return isShowingPages ? pages.count : 0
    }

    /// The position of the page being shown.
    open func presentationIndex(for pageViewController: UIPageViewController) -> Int {
        guard let viewController = pageViewController.viewControllers?.first else { return 0 }
        return pages.firstIndex(of: viewController) ?? 0
    }

    open func pageViewController(
        _ pageViewController: UIPageViewController,
        viewControllerBefore viewController: UIViewController
    ) -> UIViewController? {
        guard let pageIndex = indexOfPage(viewController) else { return nil }
        guard pageIndex > pages.startIndex else { return loop ? pages.last : nil }
        return pages[pageIndex - 1]
    }

    open func pageViewController(
        _ pageViewController: UIPageViewController,
        viewControllerAfter viewController: UIViewController
    ) -> UIViewController? {
        guard let pageIndex = indexOfPage(viewController) else { return nil }
        let nextPageIndex = pageIndex + 1
        guard nextPageIndex < pages.endIndex else { return loop ? pages.first : nil }
        return pages[nextPageIndex]
    }

    private func indexOfPage(_ viewController: UIViewController) -> Int? {
        let pageIndex = pages.firstIndex(of: viewController)
        if pageIndex == nil {
            // Happens after `pages` has changed, until another page is set.
            logger.warning("The page view controller shows \(String(describing: viewController), privacy: .public), which is not one of the pages.")
        }
        return pageIndex
    }
}

#endif
