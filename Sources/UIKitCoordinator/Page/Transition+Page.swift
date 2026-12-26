//
//  PageViewTransition.swift
//  XCoordinator
//
//  Created by Paul Kraft on 29.07.18.
//  Copyright © 2018 QuickBird Studios. All rights reserved.
//

#if canImport(UIKit)

public import UIKit
import OSLog
import SwiftCoordinator
import CoordinatorSupport

/// Transitions for a coordinator whose root view controller is a `UIPageViewController`.
public typealias PageTransition = Transition<UIPageViewController>

extension Transition where ViewController: UIPageViewController {
    ///
    /// Shows a page, or two pages side by side.
    ///
    /// The change is animated only in a window and when a page is already shown.
    ///
    /// `UIPageViewController.isDoubleSided` is set to match the number of pages. How many
    /// pages are shown depends on the page view controller:
    ///
    /// - With a spine in the middle, both are. A single page logs a warning and changes
    ///   nothing.
    /// - With a page curl and the spine at an edge, `firstPage` is. `secondPage` is the back
    ///   of the page being turned, so it only appears during the animation.
    /// - With the scroll style, `firstPage` is, and `secondPage` is ignored.
    ///
    /// - Parameters:
    ///   - firstPage: The page to show.
    ///   - secondPage: The page to show beside it, or the back of the page being turned.
    ///   - direction: The direction the change is animated in.
    ///
    public static func set(
        _ firstPage: any ViewPresentable,
        _ secondPage: (any ViewPresentable)? = nil,
        direction: UIPageViewController.NavigationDirection
    ) -> Self {
        let pages = [firstPage, secondPage].compactMap { $0 }
        return Self(presentables: pages) { context, completion in
            context.viewController.setPagesForTransition(pages, direction: direction, animated: context.options.animated, completion: completion)
        }
    }

    ///
    /// Tells the pages a data source provides that they are now part of the page view
    /// controller, except those already shown: `set(_:_:direction:)` told them.
    ///
    static func addPages(_ pages: [any ViewPresentable]) -> Self {
        Self(presentables: pages) { context, completion in
            let pageViewController = context.viewController
            let shownViewControllers = pageViewController.viewControllers ?? []
            for page in pages where !shownViewControllers.contains(page.viewController) {
                page.notifyPresented(from: pageViewController)
            }
            completion()
        }
    }
}

extension UIPageViewController {
    fileprivate func setPagesForTransition(
        _ pages: [any ViewPresentable],
        direction: NavigationDirection,
        animated: Bool,
        completion: @escaping PresentationHandler
    ) {
        let isPageCurl = transitionStyle == .pageCurl
        let isSpineInTheMiddle = isPageCurl && spineLocation == .mid
        // UIKit raises an exception for a number of pages it does not expect.
        guard !isSpineInTheMiddle || pages.count == 2 else {
            logger.warning("set transition performed with one page, but a page view controller with its spine in the middle shows two.")
            completion()
            return
        }
        if isPageCurl, !isSpineInTheMiddle {
            isDoubleSided = pages.count == 2
        }

        // Outside a window nothing drives the animation, so it might never end.
        let isAnimated = animated && viewIfLoaded?.window != nil && viewControllers?.isEmpty == false
        let usesSecondPage = isSpineInTheMiddle || (isPageCurl && isAnimated)
        let newViewControllers = pages.prefix(usesSecondPage ? 2 : 1).map { $0.viewController }
        let finish: PresentationHandler = {
            let shownViewControllers = self.viewControllers ?? []
            let shownPages = pages.filter { shownViewControllers.contains($0.viewController) }
            if shownPages.isEmpty {
                logger.warning("The page view controller ignored a set transition, for example because the user was dragging a page.")
            }
            shownPages.forEach { $0.notifyPresented(from: self) }
            completion()
        }

        guard isAnimated else {
            setViewControllers(newViewControllers, direction: direction, animated: false, completion: nil)
            finish()
            return
        }
        let fallbackCompletion = FallbackCompletion(finish)
        setViewControllers(newViewControllers, direction: direction, animated: true) { _ in
            fallbackCompletion.fulfill()
        }
    }
}

#endif
