@testable import TestHost
import UIKit
import UIKitCoordinator
import XCTest

///
/// What is released together with a scene.
///
/// Unlike the other tests these are synchronous. They run the main run loop themselves, each turn in
/// an autorelease pool of its own. On Mac Catalyst the system autoreleases the window of a scene while
/// it opens or closes, and in an asynchronous test that window, with the scene and its delegate, stays
/// in memory until the test has ended, whether or not the library retains it.
///
@MainActor
final class SceneReleaseHostedTests: HostedTestCase {
    ///
    /// An app with a single window needs no parent for its scene coordinator: the scene delegate
    /// retains it. The scene retains the delegate, so a coordinator that retains the scene after that
    /// has disconnected keeps all of them, the window and its content in memory for good.
    ///
    func testCoordinatorRetainedByTheSceneDelegateIsReleasedWithTheScene() throws {
        let releaseRecord = ReleaseRecord()
        let sessionIdentifier = try openScene { windowScene in
            let contentCoordinator = RecordingViewCoordinator()
            let sceneCoordinator = ReleaseTestSceneCoordinator(windowScene: windowScene, initialTransition: .show(contentCoordinator))
            let sceneDelegate = windowScene.delegate as? SceneDelegate
            XCTAssertNotNil(sceneDelegate)
            sceneDelegate?.sceneCoordinator = sceneCoordinator
            releaseRecord.add(sceneCoordinator, as: "the scene coordinator")
            releaseRecord.add(sceneCoordinator.window, as: "the window")
            releaseRecord.add(contentCoordinator, as: "the content's coordinator")
            releaseRecord.add(contentCoordinator.rootViewController, as: "the content")
            releaseRecord.add(sceneAndDelegateOf: windowScene)
            return sceneCoordinator.window
        }
        // The scene delegate does retain the coordinator.
        XCTAssertEqual(releaseRecord.remainingNames.count, 6)

        try closeScene(sessionIdentifier)

        assertReleased(releaseRecord)
    }

    func testCoordinatorOfADisconnectedSceneLeavesItsParentAndIsReleased() throws {
        let parentCoordinator = RecordingViewCoordinator()
        let releaseRecord = ReleaseRecord()
        let sessionIdentifier = try openScene { windowScene in
            let contentCoordinator = RecordingViewCoordinator()
            let sceneCoordinator = ReleaseTestSceneCoordinator(windowScene: windowScene, initialTransition: .show(contentCoordinator))
            // Only the parent retains it, and the scene delegate the window, as in an application.
            parentCoordinator.addChild(sceneCoordinator)
            releaseRecord.add(sceneCoordinator, as: "the scene coordinator")
            releaseRecord.add(sceneCoordinator.window, as: "the window")
            releaseRecord.add(contentCoordinator, as: "the content's coordinator")
            releaseRecord.add(contentCoordinator.rootViewController, as: "the content")
            releaseRecord.add(sceneAndDelegateOf: windowScene)
            return sceneCoordinator.window
        }
        XCTAssertEqual(parentCoordinator.children.count, 1)
        XCTAssertEqual(releaseRecord.remainingNames.count, 6)

        try closeScene(sessionIdentifier)

        try runMainLoop(until: "the coordinator leaves its parent") { parentCoordinator.children.isEmpty }
        assertReleased(releaseRecord)
    }

    /// Also while something else keeps the coordinator, and the window with it.
    func testSceneIsReleasedWhileItsCoordinatorIsRetained() throws {
        let releaseRecord = ReleaseRecord()
        var retainedCoordinator: ReleaseTestSceneCoordinator?
        let sessionIdentifier = try openScene { windowScene in
            let sceneCoordinator = ReleaseTestSceneCoordinator(windowScene: windowScene, initialTransition: .show(UIViewController()))
            retainedCoordinator = sceneCoordinator
            releaseRecord.add(sceneAndDelegateOf: windowScene)
            return sceneCoordinator.window
        }
        XCTAssertEqual(releaseRecord.remainingNames.count, 2)

        try closeScene(sessionIdentifier)

        assertReleased(releaseRecord)
        XCTAssertNotNil(retainedCoordinator?.window)
        XCTAssertNil(retainedCoordinator?.rootWindowScene)
    }

    /// The user closes the window right after signing in, for example.
    func testSceneThatDisconnectsWhileShowIsWaitingIsReleased() throws {
        try assertSceneThatDisconnectsWhileShowIsWaitingIsReleased(showsWhatIsBeingDismissed: false)
    }

    /// The new content is also what the wait is for, a flow that takes over the window.
    func testSceneThatDisconnectsWhileItsNewContentIsBeingDismissedIsReleased() throws {
        try assertSceneThatDisconnectsWhileShowIsWaitingIsReleased(showsWhatIsBeingDismissed: true)
    }

    private func assertSceneThatDisconnectsWhileShowIsWaitingIsReleased(showsWhatIsBeingDismissed: Bool) throws {
        let parentCoordinator = RecordingViewCoordinator()
        weak var sceneCoordinator: ReleaseTestSceneCoordinator?
        weak var closingViewController: UIViewController?
        let releaseRecord = ReleaseRecord()
        let sessionIdentifier = try openScene { windowScene in
            let createdCoordinator = ReleaseTestSceneCoordinator(windowScene: windowScene, initialTransition: .show(UIViewController()))
            parentCoordinator.addChild(createdCoordinator)
            sceneCoordinator = createdCoordinator
            releaseRecord.add(createdCoordinator, as: "the scene coordinator")
            releaseRecord.add(createdCoordinator.window, as: "the window")
            releaseRecord.add(sceneAndDelegateOf: windowScene)
            return createdCoordinator.window
        }
        let presentationProbe = CompletionProbe()
        autoreleasepool {
            let createdViewController = UIViewController()
            closingViewController = createdViewController
            sceneCoordinator?.performTransition(.present(createdViewController)) { presentationProbe.recordCall() }
        }
        try runMainLoop(until: "presenting completes") { presentationProbe.callCount > 0 }

        let showProbe = CompletionProbe()
        autoreleasepool {
            let newContent = (showsWhatIsBeingDismissed ? closingViewController : nil) ?? UIViewController()
            releaseRecord.add(newContent, as: "the new content")
            closingViewController?.dismiss(animated: true)
            sceneCoordinator?.performTransition(.show(newContent)) { showProbe.recordCall() }
        }
        XCTAssertEqual(releaseRecord.remainingNames.count, 5)
        XCTAssertEqual(showProbe.callCount, 0)
        try closeScene(sessionIdentifier)

        // Every wait of `.show(_:)` has a limit, of about ten seconds at most.
        try runMainLoop(until: "show completes", timeout: 2 * Self.defaultTimeout) { showProbe.callCount > 0 }
        try runMainLoop(until: "the coordinator leaves its parent") { parentCoordinator.children.isEmpty }
        assertReleased(releaseRecord)
        XCTAssertEqual(showProbe.callCount, 1)
    }

    // MARK: Opening and closing scenes

    /// Like the asynchronous `openScene(connecting:)`.
    private func openScene(
        file: StaticString = #filePath,
        line: UInt = #line,
        connecting connectionHandler: @escaping @MainActor (UIWindowScene) -> UIWindow?
    ) throws -> String {
        // Not before the scene the app starts with, which would be taken for this one.
        try runMainLoop(until: "the host app has a window scene", file: file, line: line) {
            SceneDelegate.hostWindowScene.map { $0.activationState != .unattached } ?? false
        }
        var openedSessionIdentifier: String?
        SceneDelegate.connectionHandler = { windowScene, _ in
            let sessionIdentifier = windowScene.session.persistentIdentifier
            openedSessionIdentifier = sessionIdentifier
            self.closeSceneAfterTest(withSessionIdentifier: sessionIdentifier)
            return connectionHandler(windowScene)
        }
        defer { SceneDelegate.connectionHandler = nil }
        // Released, and this with it, when the system is done with the request.
        weak var errorHandlerContent: NSObject?
        autoreleasepool {
            let content = NSObject()
            errorHandlerContent = content
            UIApplication.shared.requestSceneSessionActivation(nil, userActivity: nil, options: nil) { _ in
                withExtendedLifetime(content) {}
            }
        }
        try runMainLoop(until: "the opened scene is attached", file: file, line: line) {
            guard let openedSessionIdentifier else { return false }
            return self.connectedWindowScene(withSessionIdentifier: openedSessionIdentifier).map { $0.activationState != .unattached } ?? false
        }
        _ = mainLoopRuns(for: Self.absenceTimeout) { errorHandlerContent == nil }
        return try XCTUnwrap(openedSessionIdentifier, file: file, line: line)
    }

    /// Closes a scene without the library, and returns once it has disconnected.
    private func closeScene(_ sessionIdentifier: String, file: StaticString = #filePath, line: UInt = #line) throws {
        autoreleasepool {
            requestDestruction(ofSessionWithIdentifier: sessionIdentifier)
        }
        try runMainLoop(until: "the scene has disconnected", file: file, line: line) {
            self.connectedWindowScene(withSessionIdentifier: sessionIdentifier) == nil
        }
    }

    // MARK: Waiting

    /// Waits until everything in `releaseRecord` is released. When something is left at the deadline,
    /// the failure names all of it, because that tells most about what retains it.
    private func assertReleased(_ releaseRecord: ReleaseRecord, file: StaticString = #filePath, line: UInt = #line) {
        var isCurrentEventReplaced = false
        _ = mainLoopRuns(for: Self.defaultTimeout) {
            // Each time, because AppKit can handle an event of the closing window in between.
            isCurrentEventReplaced = AppKitCurrentEvent.replace()
            return releaseRecord.remainingNames.isEmpty
        }
        XCTAssertTrue(isCurrentEventReplaced, "AppKit can still retain the event it has handled last", file: file, line: line)
        let remainingNames = releaseRecord.remainingNames
        XCTAssertTrue(
            remainingNames.isEmpty,
            "Still in memory after \(Self.defaultTimeout) s: \(remainingNames.joined(separator: ", "))",
            file: file,
            line: line
        )
    }

    /// Runs the main run loop until `condition` holds. Fails the test when it still does not at the
    /// deadline.
    private func runMainLoop(
        until description: String,
        timeout: TimeInterval = HostedTestCase.defaultTimeout,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ condition: () -> Bool
    ) throws {
        guard mainLoopRuns(for: timeout, until: condition) else {
            XCTFail("Timed out after \(timeout) s waiting until \(description)", file: file, line: line)
            throw HostedTestTimeoutError(awaitedDescription: description)
        }
    }

    /// Runs the main run loop until `condition` holds, or the deadline has passed. Returns whether it
    /// holds.
    private func mainLoopRuns(for timeout: TimeInterval, until condition: () -> Bool) -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        while !autoreleasepool(invoking: { condition() }) {
            guard ProcessInfo.processInfo.systemUptime < deadline else { return false }
            autoreleasepool {
                _ = RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.01))
            }
        }
        return true
    }
}

/// A scene coordinator that a test shows content with directly, without a route.
@MainActor
private final class ReleaseTestSceneCoordinator: SceneCoordinator<HostedTestRoute, SceneTransition> {
    override func prepareTransition(for route: HostedTestRoute) -> SceneTransition {
        switch route {
        case .close:
            .close()
        }
    }
}

/// Objects that a test expects to be released, under a name for the failure message. Does not keep
/// them alive.
@MainActor
private final class ReleaseRecord {
    private struct Entry {
        let name: String
        weak var object: AnyObject?
    }

    private var entries: [Entry] = []

    /// The names of those that are still in memory.
    var remainingNames: [String] {
        entries.filter { $0.object != nil }.map { $0.name }
    }

    func add(_ object: AnyObject, as name: String) {
        entries.append(Entry(name: name, object: object))
    }

    /// Adds the scene and its delegate, which retains the window.
    func add(sceneAndDelegateOf windowScene: UIWindowScene) {
        add(windowScene, as: "the scene")
        if let sceneDelegate = windowScene.delegate {
            add(sceneDelegate, as: "the scene delegate")
        }
    }
}
