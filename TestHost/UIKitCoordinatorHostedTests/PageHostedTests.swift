import UIKit
import UIKitCoordinator
import XCTest

/// `UIPageViewController` ignores some of the changes it is asked for, and then drops their
/// completion handler. Every transition has to complete all the same.
@MainActor
final class PageHostedTests: HostedTestCase {
    private let firstPage = UIViewController()
    private let secondPage = UIViewController()
    private let thirdPage = UIViewController()

    private func makeVisiblePageCoordinator(
        transitionStyle: UIPageViewController.TransitionStyle,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws -> PageCoordinator<HostedTestRoute> {
        let coordinator = PageCoordinator<HostedTestRoute>(transitionStyle: transitionStyle, pages: [firstPage, secondPage, thirdPage])
        try await makeVisibleWindow(rootViewController: coordinator.rootViewController, file: file, line: line)
        return coordinator
    }

    func testAnimatedPageCurlCompletes() async throws {
        let coordinator = try await makeVisiblePageCoordinator(transitionStyle: .pageCurl)

        try await perform(.set(secondPage, direction: .forward), on: coordinator)

        XCTAssertEqual(coordinator.rootViewController.viewControllers, [secondPage])
        XCTAssertNotNil(secondPage.viewIfLoaded?.window)
    }

    func testAnimatedScrollCompletes() async throws {
        let coordinator = try await makeVisiblePageCoordinator(transitionStyle: .scroll)

        try await perform(.set(secondPage, direction: .forward), on: coordinator)

        XCTAssertEqual(coordinator.rootViewController.viewControllers, [secondPage])
        XCTAssertNotNil(secondPage.viewIfLoaded?.window)
    }

    func testScrollingToTheShownPageCompletes() async throws {
        let coordinator = try await makeVisiblePageCoordinator(transitionStyle: .scroll)

        try await perform(.set(firstPage, direction: .forward), on: coordinator)

        XCTAssertEqual(coordinator.rootViewController.viewControllers, [firstPage])
    }

    func testTwoPageCurlsInOppositeDirectionsBothComplete() async throws {
        let coordinator = try await makeVisiblePageCoordinator(transitionStyle: .pageCurl)
        let completionProbe = CompletionProbe()

        coordinator.performTransition(.set(secondPage, direction: .forward)) { completionProbe.recordCall() }
        coordinator.performTransition(.set(thirdPage, direction: .reverse)) { completionProbe.recordCall() }

        try await waitUntil("both transitions complete") { completionProbe.callCount == 2 }
    }
}
