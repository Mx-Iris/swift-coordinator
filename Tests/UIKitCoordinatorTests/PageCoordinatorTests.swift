#if canImport(UIKit)

import Testing
import UIKit
import UIKitCoordinator

@MainActor
@Suite("Page coordinator")
struct PageCoordinatorTests {
    private let firstPage = UIViewController()
    private let secondPage = UIViewController()
    private let thirdPage = UIViewController()

    // MARK: Data source

    @Test("the pages before and after follow the given order, and end at both ends")
    func pagesFollowTheirOrder() {
        let coordinator = PageCoordinator<TestRoute>(pages: [firstPage, secondPage, thirdPage])

        #expect(page(after: firstPage, in: coordinator) === secondPage)
        #expect(page(after: secondPage, in: coordinator) === thirdPage)
        #expect(page(after: thirdPage, in: coordinator) == nil)
        #expect(page(before: thirdPage, in: coordinator) === secondPage)
        #expect(page(before: secondPage, in: coordinator) === firstPage)
        #expect(page(before: firstPage, in: coordinator) == nil)
    }

    @Test("loop connects both ends")
    func loopConnectsBothEnds() {
        let coordinator = PageCoordinator<TestRoute>(pages: [firstPage, secondPage, thirdPage], loop: true)

        #expect(page(after: thirdPage, in: coordinator) === firstPage)
        #expect(page(before: firstPage, in: coordinator) === thirdPage)
        #expect(page(after: firstPage, in: coordinator) === secondPage)
    }

    @Test("a page the data source does not have has no neighbors, also without any pages", arguments: [false, true])
    func unknownPageHasNoNeighbors(loop: Bool) {
        let pageViewController = UIPageViewController()
        for pages in [[], [firstPage, secondPage]] {
            let dataSource = PageCoordinatorDataSource(pages: pages, loop: loop)

            #expect(dataSource.pageViewController(pageViewController, viewControllerBefore: thirdPage) == nil)
            #expect(dataSource.pageViewController(pageViewController, viewControllerAfter: thirdPage) == nil)
        }
    }

    @Test("the page indicator shows the position of the current page, and nothing before there is one")
    func pageIndicatorValues() {
        let dataSource = PageCoordinatorDataSource(pages: [firstPage, secondPage, thirdPage], loop: false)
        let pageViewController = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal)
        #expect(dataSource.presentationCount(for: pageViewController) == 0)
        #expect(dataSource.presentationIndex(for: pageViewController) == 0)

        pageViewController.setViewControllers([secondPage], direction: .forward, animated: false)
        #expect(dataSource.presentationCount(for: pageViewController) == 3)
        #expect(dataSource.presentationIndex(for: pageViewController) == 1)
    }

    private func page(after viewController: UIViewController, in coordinator: PageCoordinator<TestRoute>) -> UIViewController? {
        let pageViewController = coordinator.rootViewController
        return pageViewController.dataSource?.pageViewController(pageViewController, viewControllerAfter: viewController)
    }

    private func page(before viewController: UIViewController, in coordinator: PageCoordinator<TestRoute>) -> UIViewController? {
        let pageViewController = coordinator.rootViewController
        return pageViewController.dataSource?.pageViewController(pageViewController, viewControllerBefore: viewController)
    }

    // MARK: Initial page

    @Test("the first page is shown unless another one is given", arguments: UIPageViewController.TransitionStyle.tested)
    func initialPage(transitionStyle: UIPageViewController.TransitionStyle) {
        let coordinator = PageCoordinator<TestRoute>(transitionStyle: transitionStyle, pages: [firstPage, secondPage])
        #expect(coordinator.rootViewController.viewControllers == [firstPage])

        let coordinatorWithGivenPage = PageCoordinator<TestRoute>(transitionStyle: transitionStyle, pages: [UIViewController(), thirdPage], set: thirdPage)
        #expect(coordinatorWithGivenPage.rootViewController.viewControllers == [thirdPage])
    }

    @Test("without pages nothing is shown")
    func noPages() {
        let coordinator = PageCoordinator<TestRoute>(pages: [], loop: true)

        #expect(coordinator.rootViewController.viewControllers?.isEmpty != false)
        #expect(page(after: firstPage, in: coordinator) == nil)
    }

    @Test("a custom data source is used and retained")
    func customDataSource() {
        let coordinator = PageCoordinator<TestRoute>(
            dataSource: PageCoordinatorDataSource(pages: [firstPage, secondPage], loop: false),
            set: secondPage
        )

        #expect(coordinator.rootViewController.viewControllers == [secondPage])
        #expect(page(before: secondPage, in: coordinator) === firstPage)
    }

    @Test("every page is told once that it is presented")
    func everyPageIsToldOnce() {
        let pageCoordinators = [PresentationRecordingViewCoordinator(), PresentationRecordingViewCoordinator(), PresentationRecordingViewCoordinator()]

        let coordinator = PageCoordinator<TestRoute>(pages: pageCoordinators, set: pageCoordinators[1])

        #expect(pageCoordinators.map { $0.presentationCallbackCount } == [1, 1, 1])
        #expect(pageCoordinators.allSatisfy { $0.lastPresentationContext as? UIViewController === coordinator.rootViewController })
    }

    // MARK: Setting a page

    @Test("set shows the page and tells it, then completes once", arguments: UIPageViewController.TransitionStyle.tested)
    func setShowsThePage(transitionStyle: UIPageViewController.TransitionStyle) {
        let shownPage = PresentationRecordingViewController()
        let coordinator = PageCoordinator<TestRoute>(transitionStyle: transitionStyle, pages: [firstPage, shownPage])
        let callbackCountBefore = shownPage.presentationCallbackCount
        var callbackCountsAtCompletion: [Int] = []

        // Animated by default. Outside a window that must not keep the completion waiting.
        coordinator.performTransition(.set(shownPage, direction: .forward)) {
            callbackCountsAtCompletion.append(shownPage.presentationCallbackCount)
        }

        #expect(coordinator.rootViewController.viewControllers == [shownPage])
        #expect(callbackCountsAtCompletion == [callbackCountBefore + 1])
    }

    @Test("a second page is accepted with every transition style", arguments: UIPageViewController.TransitionStyle.tested)
    func secondPageIsOptionalContent(transitionStyle: UIPageViewController.TransitionStyle) {
        let coordinator = PageCoordinator<TestRoute>(transitionStyle: transitionStyle, pages: [firstPage, secondPage, thirdPage])
        var completionCount = 0

        coordinator.performTransition(.set(secondPage, thirdPage, direction: .forward)) { completionCount += 1 }

        #expect(coordinator.rootViewController.viewControllers == [secondPage])
        #expect(completionCount == 1)
    }

    @Test("with the spine in the middle two pages are shown, and a single one is refused")
    func spineInTheMiddle() {
        let coordinator = PageCoordinator<TestRoute>(isDoubleSided: true, pages: [firstPage, secondPage, thirdPage])
        #expect(coordinator.rootViewController.viewControllers == [firstPage, secondPage])
        var completionCount = 0

        coordinator.performTransition(.set(thirdPage, direction: .forward)) { completionCount += 1 }

        #expect(coordinator.rootViewController.viewControllers == [firstPage, secondPage])
        #expect(completionCount == 1)
    }

    // MARK: Children

    @Test("coordinators stay children for as long as the data source has their page")
    func pageCoordinatorsStayWhileTheDataSourceHasThem() throws {
        let firstCoordinator = TestViewCoordinator()
        let secondCoordinator = TestViewCoordinator()
        let thirdCoordinator = TestViewCoordinator()
        let coordinator = PageCoordinator<TestRoute>(pages: [firstCoordinator, secondCoordinator, thirdCoordinator])
        #expect(coordinator.children.count == 3)

        coordinator.performTransition(.set(secondCoordinator, direction: .forward))
        #expect(coordinator.children.count == 3)

        let dataSource = try #require(coordinator.dataSource as? PageCoordinatorDataSource)
        dataSource.pages = [secondCoordinator.rootViewController, thirdCoordinator.rootViewController]
        coordinator.performTransition(.set(thirdCoordinator, direction: .forward))
        #expect(coordinator.children.map(ObjectIdentifier.init) == [secondCoordinator, thirdCoordinator].map(ObjectIdentifier.init))
    }

    // MARK: Fallback completion

    @Test("a completion handler that was called does not run again when it is released")
    func fulfilledCompletionRunsOnce() async {
        var completionCount = 0
        do {
            let fallbackCompletion = FallbackCompletion { completionCount += 1 }
            fallbackCompletion.fulfill()
            fallbackCompletion.fulfill()
        }
        #expect(completionCount == 1)

        await Task { @MainActor in }.value
        #expect(completionCount == 1)
    }

    @Test("a completion handler that is released without being called still runs once")
    func releasedCompletionRuns() async {
        var completionCount = 0
        do {
            _ = FallbackCompletion { completionCount += 1 }
        }

        for _ in 0 ..< 1000 where completionCount == 0 {
            await Task.yield()
        }
        #expect(completionCount == 1)
    }
}

extension UIPageViewController.TransitionStyle {
    fileprivate static var tested: [UIPageViewController.TransitionStyle] { [.pageCurl, .scroll] }
}

#endif
