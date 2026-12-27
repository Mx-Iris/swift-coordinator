import UIKit
import UIKitCoordinator
import XCTest

@MainActor
final class SceneCoordinatorHostedTests: HostedTestCase {
    // MARK: Connecting

    func testInitialRouteShowsItsContentBeforeTheInitializerReturns() async throws {
        let contentCoordinator = RecordingViewCoordinator()
        var sceneCoordinator: TestSceneCoordinator?

        try await openScene { windowScene in
            let createdCoordinator = TestSceneCoordinator(windowScene: windowScene, initialRoute: .content) { contentCoordinator }
            sceneCoordinator = createdCoordinator

            XCTAssertTrue(createdCoordinator.window.rootViewController === contentCoordinator.rootViewController)
            XCTAssertFalse(createdCoordinator.window.isHidden)
            XCTAssertTrue(contentCoordinator.rootViewController.viewIfLoaded?.window === createdCoordinator.window)
            XCTAssertEqual(contentCoordinator.presentationCallbackCount, 1)
            XCTAssertEqual(createdCoordinator.completedRouteRecord, [.content])
            XCTAssertTrue(createdCoordinator.hasChild(contentCoordinator))
            return createdCoordinator.window
        }

        // Nor has connecting and activating the scene changed any of it.
        let connectedCoordinator = try XCTUnwrap(sceneCoordinator)
        XCTAssertTrue(connectedCoordinator.window.rootViewController === contentCoordinator.rootViewController)
        XCTAssertFalse(connectedCoordinator.window.isHidden)
        XCTAssertTrue(connectedCoordinator.hasChild(contentCoordinator))
    }

    /// A scene that is connecting has the same activation state as one that has disconnected.
    func testParentKeepsACoordinatorWhoseSceneIsNotActiveYet() async throws {
        let parentCoordinator = RecordingViewCoordinator()

        try await openScene { windowScene in
            let sceneCoordinator = TestSceneCoordinator(windowScene: windowScene, initialRoute: .content) { UIViewController() }
            parentCoordinator.addChild(sceneCoordinator)
            XCTAssertEqual(windowScene.activationState, .unattached)

            // Every transition prunes when it completes, and this one completes at once.
            parentCoordinator.performTransition(.none())

            XCTAssertTrue(parentCoordinator.hasChild(sceneCoordinator))
            return sceneCoordinator.window
        }

        XCTAssertEqual(parentCoordinator.children.count, 1)
    }

    func testCoordinatorUsesTheWindowItIsGiven() async throws {
        let contentViewController = UIViewController()

        try await openScene { windowScene in
            let ownWindow = OwnWindow(windowScene: windowScene)
            let sceneCoordinator = TestSceneCoordinator(windowScene: windowScene, window: ownWindow, initialRoute: .content) { contentViewController }

            XCTAssertTrue(sceneCoordinator.window === ownWindow)
            XCTAssertTrue(ownWindow.rootViewController === contentViewController)
            XCTAssertFalse(ownWindow.isHidden)
            // UIKit can have windows of its own in the scene, but not plain ones.
            XCTAssertFalse(windowScene.windows.contains { type(of: $0) == UIWindow.self })
            return ownWindow
        }
    }

    // MARK: Disconnecting

    func testCoordinatorOfADisconnectedSceneLeavesItsParentAndIsReleased() async throws {
        let parentCoordinator = RecordingViewCoordinator()
        // Only the parent and the scene delegate retain them, as in an application.
        weak var sceneCoordinator: TestSceneCoordinator?
        weak var window: UIWindow?
        weak var contentCoordinator: RecordingViewCoordinator?
        weak var contentViewController: UIViewController?
        let sessionIdentifier = try await openScene { windowScene in
            let createdContentCoordinator = RecordingViewCoordinator()
            let createdCoordinator = TestSceneCoordinator(windowScene: windowScene, initialTransition: .show(createdContentCoordinator))
            parentCoordinator.addChild(createdCoordinator)
            sceneCoordinator = createdCoordinator
            window = createdCoordinator.window
            contentCoordinator = createdContentCoordinator
            contentViewController = createdContentCoordinator.rootViewController
            return createdCoordinator.window
        }
        XCTAssertEqual(parentCoordinator.children.count, 1)
        XCTAssertNotNil(sceneCoordinator)
        XCTAssertNotNil(contentCoordinator)

        await closeScene(withSessionIdentifier: sessionIdentifier)

        try await waitUntil("the coordinator leaves its parent") { parentCoordinator.children.isEmpty }
        try await waitUntil("the scene coordinator is released") { sceneCoordinator == nil }
        try await waitUntil("the window is released") { window == nil }
        try await waitUntil("the child coordinator is released") { contentCoordinator == nil }
        try await waitUntil("the content is released") { contentViewController == nil }
    }

    /// Also without a parent, a coordinator the application still retains lets go of its children.
    func testCoordinatorOfADisconnectedSceneRemovesItsChildren() async throws {
        let contentCoordinator = RecordingViewCoordinator()
        let sceneCoordinator = try await openSceneCoordinator(content: contentCoordinator)
        XCTAssertFalse(sceneCoordinator.isRemovableFromParent)
        XCTAssertTrue(sceneCoordinator.hasChild(contentCoordinator))

        await closeScene(withSessionIdentifier: sceneCoordinator.sessionIdentifier)

        try await waitUntil("the coordinator is told") { sceneCoordinator.disconnectionCount > 0 }
        XCTAssertEqual(sceneCoordinator.disconnectionCount, 1)
        XCTAssertTrue(sceneCoordinator.isRemovableFromParent)
        XCTAssertTrue(sceneCoordinator.children.isEmpty)
        XCTAssertNil(contentCoordinator.parent)
    }

    func testCoordinatorHeldByATransitionLeavesItsParentOnlyWhenThatEnds() async throws {
        let parentCoordinator = RecordingViewCoordinator()
        let sceneCoordinator = try await openSceneCoordinator(content: UIViewController())
        var finishTransition: (@MainActor () -> Void)?
        let unfinishedTransition = BasicViewTransition(presentables: [sceneCoordinator]) { _, completion in
            finishTransition = completion
        }
        parentCoordinator.performTransition(unfinishedTransition)
        XCTAssertTrue(parentCoordinator.hasChild(sceneCoordinator))

        await closeScene(withSessionIdentifier: sceneCoordinator.sessionIdentifier)
        try await waitUntil("the coordinator is told") { sceneCoordinator.disconnectionCount > 0 }
        XCTAssertTrue(sceneCoordinator.isRemovableFromParent)
        XCTAssertTrue(parentCoordinator.hasChild(sceneCoordinator))

        finishTransition?()
        XCTAssertFalse(parentCoordinator.hasChild(sceneCoordinator))
    }

    func testDisconnectingAnotherSceneChangesNothing() async throws {
        let parentCoordinator = RecordingViewCoordinator()
        let remainingCoordinator = try await openSceneCoordinator(content: UIViewController())
        let closedCoordinator = try await openSceneCoordinator(content: UIViewController())
        parentCoordinator.addChild(remainingCoordinator)
        parentCoordinator.addChild(closedCoordinator)

        await closeScene(withSessionIdentifier: closedCoordinator.sessionIdentifier)
        try await waitUntil("the coordinator of the closed scene leaves") { !parentCoordinator.hasChild(closedCoordinator) }

        XCTAssertTrue(parentCoordinator.hasChild(remainingCoordinator))
        XCTAssertEqual(remainingCoordinator.disconnectionCount, 0)
    }

    // MARK: Showing

    func testShowDismissesWhatThePreviousContentPresents() async throws {
        let previousCoordinator = RecordingViewCoordinator()
        let sceneCoordinator = try await openSceneCoordinator(content: previousCoordinator)
        let sheetCoordinator = RecordingViewCoordinator()
        try await perform(.present(sheetCoordinator), on: sceneCoordinator)
        XCTAssertTrue(previousCoordinator.rootViewController.presentedViewController === sheetCoordinator.rootViewController)
        let newCoordinator = RecordingViewCoordinator()

        try await perform(.show(newCoordinator), on: sceneCoordinator)

        XCTAssertNil(previousCoordinator.rootViewController.presentedViewController)
        XCTAssertTrue(sceneCoordinator.window.rootViewController === newCoordinator.rootViewController)
        XCTAssertTrue(newCoordinator.rootViewController.viewIfLoaded?.window === sceneCoordinator.window)
        XCTAssertEqual(newCoordinator.presentationCallbackCount, 1)
        XCTAssertTrue(newCoordinator.lastPresentationContext === sceneCoordinator.window)
        // Only complete now that the previous content can be pruned.
        XCTAssertEqual(sceneCoordinator.children.map(ObjectIdentifier.init), [ObjectIdentifier(newCoordinator)])
    }

    func testShowMakesWhatThePreviousContentPresentsTheContent() async throws {
        let previousCoordinator = RecordingViewCoordinator()
        let sceneCoordinator = try await openSceneCoordinator(content: previousCoordinator)
        let presentedCoordinator = RecordingViewCoordinator()
        try await perform(.present(presentedCoordinator), on: sceneCoordinator)

        try await perform(.show(presentedCoordinator), on: sceneCoordinator)

        XCTAssertNil(presentedCoordinator.rootViewController.presentingViewController)
        XCTAssertTrue(sceneCoordinator.window.rootViewController === presentedCoordinator.rootViewController)
        XCTAssertTrue(presentedCoordinator.rootViewController.viewIfLoaded?.window === sceneCoordinator.window)
        XCTAssertEqual(sceneCoordinator.children.map(ObjectIdentifier.init), [ObjectIdentifier(presentedCoordinator)])
    }

    func testShowUsesTheCoordinatorsWindowWhileAnotherOneIsKey() async throws {
        let sceneCoordinator = try await openSceneCoordinator(content: UIViewController())
        let overlayViewController = UIViewController()
        let overlayWindow = UIWindow(windowScene: sceneCoordinator.rootWindowScene)
        overlayWindow.windowLevel = .alert
        overlayWindow.rootViewController = overlayViewController
        overlayWindow.makeKeyAndVisible()
        try await waitUntil("the overlay window is key") { sceneCoordinator.rootWindowScene.keyWindow === overlayWindow }
        let newCoordinator = RecordingViewCoordinator()

        try await perform(.show(newCoordinator), on: sceneCoordinator)

        XCTAssertTrue(sceneCoordinator.window.rootViewController === newCoordinator.rootViewController)
        XCTAssertTrue(overlayWindow.rootViewController === overlayViewController)
        overlayWindow.isHidden = true
    }

    func testTransitionOnASceneWithoutACoordinatorUsesItsKeyWindow() async throws {
        let window = try await makeVisibleWindow(rootViewController: UIViewController())
        let windowScene = try await hostWindowScene()
        try await waitUntil("the window is key") { windowScene.keyWindow === window }
        let shownCoordinator = RecordingViewCoordinator()

        try await waitForCompletion("show") { completion in
            SceneTransition.show(shownCoordinator).perform(on: windowScene, with: .default, completion: completion)
        }

        XCTAssertTrue(window.rootViewController === shownCoordinator.rootViewController)
    }

    // MARK: Presenting and dismissing

    func testPresentAndDismissStartAtTheWindowsRootViewController() async throws {
        let contentCoordinator = RecordingViewCoordinator()
        let sceneCoordinator = try await openSceneCoordinator(content: contentCoordinator)
        let lowerCoordinator = RecordingViewCoordinator()
        let upperCoordinator = RecordingViewCoordinator()

        try await perform(.presentOnRoot(lowerCoordinator), on: sceneCoordinator)
        try await perform(.present(upperCoordinator), on: sceneCoordinator)
        XCTAssertTrue(contentCoordinator.rootViewController.presentedViewController === lowerCoordinator.rootViewController)
        XCTAssertTrue(lowerCoordinator.rootViewController.presentedViewController === upperCoordinator.rootViewController)
        XCTAssertEqual(lowerCoordinator.presentationCallbackCount, 1)
        XCTAssertEqual(upperCoordinator.presentationCallbackCount, 1)

        try await perform(.dismiss(), on: sceneCoordinator)
        XCTAssertNil(lowerCoordinator.rootViewController.presentedViewController)
        XCTAssertTrue(contentCoordinator.rootViewController.presentedViewController === lowerCoordinator.rootViewController)
        XCTAssertFalse(sceneCoordinator.hasChild(upperCoordinator))

        try await perform(.present(upperCoordinator), on: sceneCoordinator)
        try await perform(.dismissToRoot(), on: sceneCoordinator)
        XCTAssertNil(contentCoordinator.rootViewController.presentedViewController)
        XCTAssertEqual(sceneCoordinator.children.map(ObjectIdentifier.init), [ObjectIdentifier(contentCoordinator)])
    }

    func testPresentingAndDismissingInAWindowWithoutContentCompletes() async throws {
        let sceneCoordinator = try await openSceneCoordinator(content: nil)
        let refusedCoordinator = RecordingViewCoordinator()
        let transitions: [SceneTransition] = [
            .present(refusedCoordinator),
            .presentOnRoot(refusedCoordinator),
            .dismiss(),
            .dismissToRoot(),
        ]

        for transition in transitions {
            try await perform(transition, on: sceneCoordinator)
        }

        XCTAssertNil(refusedCoordinator.rootViewController.presentingViewController)
        XCTAssertEqual(refusedCoordinator.presentationCallbackCount, 0)
        XCTAssertNil(sceneCoordinator.window.rootViewController)
        XCTAssertTrue(sceneCoordinator.children.isEmpty)
    }

    // MARK: Closing

    func testCloseCompletesOnceAndTheCoordinatorLeavesItsParent() async throws {
        let parentCoordinator = RecordingViewCoordinator()
        let sceneCoordinator = try await openSceneCoordinator(content: UIViewController())
        parentCoordinator.addChild(sceneCoordinator)
        let sessionIdentifier = sceneCoordinator.sessionIdentifier
        var completionCount = 0

        sceneCoordinator.trigger(.close, with: .default) { completionCount += 1 }

        try await waitUntil("close completes") { completionCount > 0 }
        try await waitUntil("the coordinator leaves its parent") { parentCoordinator.children.isEmpty }
        try await waitUntil("the scene is gone") { connectedWindowScene(withSessionIdentifier: sessionIdentifier) == nil }
        XCTAssertEqual(sceneCoordinator.completedRouteRecord.last, .close)
        // UIKit is done with the request by now, so a second completion would have come.
        _ = await becomesTrue(within: 0.5) { completionCount > 1 }
        XCTAssertEqual(completionCount, 1)
    }

    // MARK: Helpers

    /// Opens a scene whose coordinator shows `content`, or nothing, and returns the coordinator.
    private func openSceneCoordinator(
        content: (any ViewPresentable)?,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws -> TestSceneCoordinator {
        var sceneCoordinator: TestSceneCoordinator?
        try await openScene(file: file, line: line) { windowScene in
            let createdCoordinator = TestSceneCoordinator(windowScene: windowScene, initialTransition: content.map { .show($0) })
            sceneCoordinator = createdCoordinator
            return createdCoordinator.window
        }
        return try XCTUnwrap(sceneCoordinator, file: file, line: line)
    }
}

private enum SceneTestRoute: Routable, Equatable {
    /// Shows the content the coordinator was created with.
    case content
    case close
}

/// A scene coordinator that records its finished routes, and when its scene disconnects.
@MainActor
private final class TestSceneCoordinator: SceneCoordinator<SceneTestRoute, SceneTransition> {
    private(set) var completedRouteRecord: [SceneTestRoute] = []
    private(set) var disconnectionCount = 0
    private let makeContent: @MainActor () -> any ViewPresentable

    var sessionIdentifier: String {
        rootWindowScene.session.persistentIdentifier
    }

    init(
        windowScene: UIWindowScene,
        window: UIWindow? = nil,
        initialRoute: SceneTestRoute?,
        makeContent: @escaping @MainActor () -> any ViewPresentable
    ) {
        self.makeContent = makeContent
        super.init(windowScene: windowScene, window: window, initialRoute: initialRoute)
    }

    init(windowScene: UIWindowScene, initialTransition: SceneTransition?) {
        self.makeContent = { UIViewController() }
        super.init(windowScene: windowScene, initialTransition: initialTransition)
    }

    override func prepareTransition(for route: SceneTestRoute) -> SceneTransition {
        switch route {
        case .content:
            .show(makeContent())
        case .close:
            .close()
        }
    }

    override func completeTransition(for route: SceneTestRoute) {
        completedRouteRecord.append(route)
    }

    override func rootSceneDidDisconnect() {
        disconnectionCount += 1
        super.rootSceneDidDisconnect()
    }
}

private final class OwnWindow: UIWindow {}
