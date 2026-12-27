import UIKit
// For `SceneRequest.defaultTimeLimit`.
@testable import UIKitCoordinator
import XCTest

@MainActor
final class AppCoordinatorHostedTests: HostedTestCase {
    func testInitialRouteFinishesBeforeTheInitializerReturns() {
        let appCoordinator = TestAppCoordinator(initialRoute: .nothing)

        XCTAssertEqual(appCoordinator.completedRouteRecord, [.nothing])
        XCTAssertEqual(appCoordinator.performedApplications, [ObjectIdentifier(UIApplication.shared)])
    }

    // MARK: Opening

    func testOpenSceneHandsTheUserActivityToTheSceneDelegate() async throws {
        let appCoordinator = TestAppCoordinator()
        var receivedDocumentNames: [String] = []
        var receivedActivityTypes: [String] = []
        var completionCount = 0
        var completionCountWhenConnecting: Int?
        let requestStopwatch = RequestStopwatch()

        let sessionIdentifier = try await openScene(
            requestedBy: {
                requestStopwatch.start()
                appCoordinator.trigger(.openDocument(name: "Report"), with: .default) {
                    requestStopwatch.stop()
                    completionCount += 1
                }
            },
            isRequestFinished: { completionCount > 0 },
            connecting: { windowScene, connectionOptions in
                completionCountWhenConnecting = completionCount
                receivedActivityTypes = connectionOptions.userActivities.map { $0.activityType }
                receivedDocumentNames = connectionOptions.userActivities.compactMap { $0.userInfo?[TestAppCoordinator.documentNameKey] as? String }
                let sceneCoordinator = AppTestSceneCoordinator(windowScene: windowScene)
                appCoordinator.addChild(sceneCoordinator)
                return sceneCoordinator.window
            }
        )

        XCTAssertEqual(receivedActivityTypes, [TestAppCoordinator.documentActivityType])
        XCTAssertEqual(receivedDocumentNames, ["Report"])
        XCTAssertEqual(connectedWindowScene(withSessionIdentifier: sessionIdentifier)?.session.role, .windowApplication)
        try await waitUntil("opening completes") { completionCount > 0 }
        try assertTheSystemEndedTheRequest(requestStopwatch)
        XCTAssertEqual(completionCountWhenConnecting, 0)
        XCTAssertEqual(appCoordinator.completedRouteRecord, [.openDocument(name: "Report")])
        // Completing prunes, and the scene that was opened stays.
        XCTAssertEqual(appCoordinator.children.count, 1)
        _ = await becomesTrue(within: 0.5) { completionCount > 1 }
        XCTAssertEqual(completionCount, 1)
    }

    // MARK: Activating

    func testActivateSceneCompletesOnceAndLeavesAllScenesConnected() async throws {
        let appCoordinator = TestAppCoordinator()
        let firstSessionIdentifier = try await openScene(for: appCoordinator)
        try await openScene(for: appCoordinator)
        let connectedSessionIdentifiers = connectedSessionIdentifiers()
        let activatedCoordinator = try sceneCoordinator(withSessionIdentifier: firstSessionIdentifier, in: appCoordinator)
        var completionCount = 0
        let requestStopwatch = RequestStopwatch()

        requestStopwatch.start()
        appCoordinator.performTransition(.activateScene(activatedCoordinator)) {
            requestStopwatch.stop()
            completionCount += 1
        }

        try await waitUntil("activating completes") { completionCount > 0 }
        try assertTheSystemEndedTheRequest(requestStopwatch)
        // Long enough for a scene that was opened or closed by mistake to connect or disconnect.
        _ = await becomesTrue(within: 0.5) { completionCount > 1 }
        XCTAssertEqual(completionCount, 1)
        XCTAssertEqual(self.connectedSessionIdentifiers(), connectedSessionIdentifiers)
        XCTAssertEqual(appCoordinator.children.count, 2)
    }

    // MARK: Closing

    func testCloseSceneClosesOnlyTheGivenScene() async throws {
        let appCoordinator = TestAppCoordinator()
        let remainingSessionIdentifier = try await openScene(for: appCoordinator)
        let closedSessionIdentifier = try await openScene(for: appCoordinator)
        // Only the parent retains it, as in an application.
        weak let closedCoordinator = try sceneCoordinator(withSessionIdentifier: closedSessionIdentifier, in: appCoordinator)
        XCTAssertEqual(appCoordinator.children.count, 2)
        var completionCount = 0
        let requestStopwatch = RequestStopwatch()

        if let closedCoordinator {
            requestStopwatch.start()
            appCoordinator.performTransition(.closeScene(closedCoordinator)) {
                requestStopwatch.stop()
                completionCount += 1
            }
        }

        try await waitUntil("closing completes") { completionCount > 0 }
        try assertTheSystemEndedTheRequest(requestStopwatch)
        try await waitUntil("the scene is gone") { connectedWindowScene(withSessionIdentifier: closedSessionIdentifier) == nil }
        try await waitUntil("its coordinator leaves the application's") { appCoordinator.children.count == 1 }
        try await waitUntil("its coordinator is released") { closedCoordinator == nil }
        XCTAssertNotNil(connectedWindowScene(withSessionIdentifier: remainingSessionIdentifier))
        XCTAssertNoThrow(try sceneCoordinator(withSessionIdentifier: remainingSessionIdentifier, in: appCoordinator))
        _ = await becomesTrue(within: 0.5) { completionCount > 1 }
        XCTAssertEqual(completionCount, 1)
    }

    func testClosingASceneThatHasDisconnectedCompletesOnce() async throws {
        let appCoordinator = TestAppCoordinator()
        let sessionIdentifier = try await openScene(for: appCoordinator)
        let closedCoordinator = try sceneCoordinator(withSessionIdentifier: sessionIdentifier, in: appCoordinator)
        await closeScene(withSessionIdentifier: sessionIdentifier)
        try await waitUntil("the coordinator leaves its parent") { appCoordinator.children.isEmpty }
        let connectedSessionIdentifiers = connectedSessionIdentifiers()
        var completionCount = 0
        var nextStepCount = 0

        appCoordinator.performTransition(.multiple(.closeScene(closedCoordinator), .perform { nextStepCount += 1 })) { completionCount += 1 }

        try await waitUntil("closing completes") { completionCount > 0 }
        _ = await becomesTrue(within: 0.5) { completionCount > 1 }
        XCTAssertEqual(completionCount, 1)
        XCTAssertEqual(nextStepCount, 1)
        XCTAssertTrue(appCoordinator.children.isEmpty)
        XCTAssertEqual(self.connectedSessionIdentifiers(), connectedSessionIdentifiers)
    }

    /// Nothing is left to ask the system for: the coordinator does not know its scene any more.
    func testActivatingAndClosingASceneThatHasDisconnectedAsksTheSystemForNothing() async throws {
        let appCoordinator = TestAppCoordinator()
        let sessionIdentifier = try await openScene(for: appCoordinator)
        let closedCoordinator = try sceneCoordinator(withSessionIdentifier: sessionIdentifier, in: appCoordinator)
        await closeScene(withSessionIdentifier: sessionIdentifier)
        try await waitUntil("the coordinator lets go of its scene") { closedCoordinator.windowScene == nil }
        var events: [String] = []

        let requests = try recordingRefusedRequests {
            appCoordinator.performTransition(
                .multiple(
                    .activateScene(closedCoordinator),
                    .perform { events.append("after activating") },
                    .closeScene(closedCoordinator),
                    .perform { events.append("after closing") }
                )
            ) {
                events.append("completion")
            }
        }

        XCTAssertEqual(events, ["after activating", "after closing", "completion"])
        XCTAssertEqual(requests, [])
        XCTAssertNil(closedCoordinator.parent)
        XCTAssertTrue(appCoordinator.children.isEmpty)
        _ = await becomesTrue(within: 0.5) { events.count > 3 }
        XCTAssertEqual(events.count, 3)
    }

    // MARK: Refused requests

    ///
    /// On a device without support for several windows the system refuses every request before the
    /// call returns. A Mac does not, so the application stands in for one that does. It also tells
    /// which scene each request was for.
    ///
    func testRefusedRequestsCompleteAndTheNextStepRuns() async throws {
        let appCoordinator = TestAppCoordinator()
        // Not a child of the application's coordinator, so that adopting it would be noticed.
        var openedCoordinator: AppTestSceneCoordinator?
        let sessionIdentifier = try await openScene { windowScene in
            let createdCoordinator = AppTestSceneCoordinator(windowScene: windowScene)
            openedCoordinator = createdCoordinator
            return createdCoordinator.window
        }
        let sceneCoordinator = try XCTUnwrap(openedCoordinator)
        var events: [String] = []

        let requests = try recordingRefusedRequests {
            appCoordinator.performTransition(
                .multiple(
                    .openScene(userActivity: NSUserActivity(activityType: TestAppCoordinator.documentActivityType)),
                    .perform { events.append("after opening") },
                    .activateScene(sceneCoordinator),
                    .perform { events.append("after activating") },
                    .closeScene(sceneCoordinator),
                    .perform { events.append("after closing") }
                )
            ) {
                events.append("completion")
            }
            XCTAssertEqual(events, ["after opening", "after activating", "after closing", "completion"])
        }

        XCTAssertEqual(requests, [
            .opening(role: .windowApplication, activityType: TestAppCoordinator.documentActivityType, requestingSessionIdentifier: nil),
            .activation(sessionIdentifier: sessionIdentifier, activityType: nil),
            .destruction(sessionIdentifier: sessionIdentifier),
        ])
        XCTAssertNotNil(connectedWindowScene(withSessionIdentifier: sessionIdentifier))
        // Which parent it gets stays up to the scene delegate.
        XCTAssertNil(sceneCoordinator.parent)
        XCTAssertTrue(appCoordinator.children.isEmpty)
        _ = await becomesTrue(within: 0.5) { events.count > 4 }
        XCTAssertEqual(events.count, 4)
    }

    func testOpenSceneAsksForTheGivenRoleWithTheGivenOptions() async throws {
        guard #available(iOS 17, *) else {
            throw XCTSkip("The system cannot be asked for a role before iOS 17.")
        }
        let appCoordinator = TestAppCoordinator()
        let requestingScene = try await hostWindowScene()
        let options = UIScene.ActivationRequestOptions()
        options.requestingScene = requestingScene
        let completionProbe = CompletionProbe()

        let requests = try recordingRefusedRequests {
            appCoordinator.performTransition(.openScene(role: .windowExternalDisplayNonInteractive, options: options)) {
                completionProbe.recordCall()
            }
        }

        XCTAssertEqual(requests, [
            .opening(
                role: .windowExternalDisplayNonInteractive,
                activityType: nil,
                requestingSessionIdentifier: requestingScene.session.persistentIdentifier
            ),
        ])
        XCTAssertEqual(completionProbe.callCount, 1)
    }

    // MARK: Helpers

    /// A request also completes when its time limit has passed. That it has done so much earlier
    /// shows that the system has reported an error or released the handler.
    private func assertTheSystemEndedTheRequest(
        _ requestStopwatch: RequestStopwatch,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        let duration = try XCTUnwrap(requestStopwatch.duration, file: file, line: line)
        XCTAssertLessThan(duration, SceneRequest.defaultTimeLimit / 2, file: file, line: line)
    }

    /// Opens a scene without the library, whose coordinator only `appCoordinator` retains.
    @discardableResult
    private func openScene(
        for appCoordinator: TestAppCoordinator,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws -> String {
        try await openScene(file: file, line: line) { windowScene in
            let sceneCoordinator = AppTestSceneCoordinator(windowScene: windowScene)
            appCoordinator.addChild(sceneCoordinator)
            return sceneCoordinator.window
        }
    }

    private func sceneCoordinator(
        withSessionIdentifier sessionIdentifier: String,
        in appCoordinator: TestAppCoordinator,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws -> AppTestSceneCoordinator {
        try XCTUnwrap(
            appCoordinator.children
                .compactMap { $0 as? AppTestSceneCoordinator }
                .first { $0.sessionIdentifier == sessionIdentifier },
            file: file,
            line: line
        )
    }

    private func connectedSessionIdentifiers() -> Set<String> {
        Set(UIApplication.shared.connectedScenes.map { $0.session.persistentIdentifier })
    }

    /// Runs `body` while the application refuses every request for a scene, and returns the requests
    /// it got. `body` is synchronous, so nothing else asks for a scene in the meantime.
    private func recordingRefusedRequests(during body: () -> Void) throws -> [SceneSessionRequest] {
        let application = UIApplication.shared
        let originalClass: AnyClass = try XCTUnwrap(object_getClass(application))
        // Anything else would lose the overrides of its own class.
        try XCTSkipUnless(originalClass == UIApplication.self, "The application is a \(originalClass).")
        RefusingApplication.requests = []
        object_setClass(application, RefusingApplication.self)
        defer { object_setClass(application, originalClass) }
        body()
        return RefusingApplication.requests
    }
}

/// Measures the time from a request to its first completion.
@MainActor
private final class RequestStopwatch {
    private var startTime: TimeInterval?
    private(set) var duration: TimeInterval?

    func start() {
        startTime = ProcessInfo.processInfo.systemUptime
    }

    func stop() {
        guard duration == nil, let startTime else { return }
        duration = ProcessInfo.processInfo.systemUptime - startTime
    }
}

/// What the system was asked to do with the session of a scene, or with a new one.
private enum SceneSessionRequest: Equatable {
    case opening(role: UISceneSession.Role, activityType: String?, requestingSessionIdentifier: String?)
    case activation(sessionIdentifier: String, activityType: String?)
    case destruction(sessionIdentifier: String)
}

/// Takes the place of the shared application's class for a moment, so it must not have stored
/// instance properties.
private final class RefusingApplication: UIApplication {
    static var requests: [SceneSessionRequest] = []

    private static func recordActivation(
        of sceneSession: UISceneSession?,
        role: UISceneSession.Role,
        userActivity: NSUserActivity?,
        options: UIScene.ActivationRequestOptions?
    ) {
        if let sceneSession {
            requests.append(.activation(sessionIdentifier: sceneSession.persistentIdentifier, activityType: userActivity?.activityType))
        } else {
            requests.append(.opening(
                role: role,
                activityType: userActivity?.activityType,
                requestingSessionIdentifier: options?.requestingScene?.session.persistentIdentifier
            ))
        }
    }

    // The Objective-C method behind the Swift one, which cannot be overridden.
    @available(iOS 17, *)
    override func __activateSceneSession(for request: __UISceneSessionActivationRequest, errorHandler: ((any Error) -> Void)? = nil) {
        Self.recordActivation(of: request.session, role: request.role, userActivity: request.userActivity, options: request.options)
        errorHandler?(RefusedRequestError())
    }

    override func requestSceneSessionActivation(
        _ sceneSession: UISceneSession?,
        userActivity: NSUserActivity?,
        options: UIScene.ActivationRequestOptions?,
        errorHandler: ((any Error) -> Void)? = nil
    ) {
        Self.recordActivation(of: sceneSession, role: .windowApplication, userActivity: userActivity, options: options)
        errorHandler?(RefusedRequestError())
    }

    override func requestSceneSessionDestruction(
        _ sceneSession: UISceneSession,
        options: UISceneDestructionRequestOptions?,
        errorHandler: ((any Error) -> Void)? = nil
    ) {
        Self.requests.append(.destruction(sessionIdentifier: sceneSession.persistentIdentifier))
        errorHandler?(RefusedRequestError())
    }
}

private struct RefusedRequestError: Error {}

private enum AppTestRoute: Routable, Equatable {
    case nothing
    case openDocument(name: String)
}

/// An application coordinator that records its finished routes, and what it performs them on.
@MainActor
private final class TestAppCoordinator: AppCoordinator<AppTestRoute> {
    static let documentActivityType = "com.mxiris.swift-coordinator.TestHost.document"
    static let documentNameKey = "documentName"

    private(set) var completedRouteRecord: [AppTestRoute] = []
    private(set) var performedApplications: [ObjectIdentifier] = []

    override func prepareTransition(for route: AppTestRoute) -> AppTransition {
        switch route {
        case .nothing:
            return AppTransition { context, completion in
                self.performedApplications.append(ObjectIdentifier(context.application))
                completion()
            }
        case .openDocument(let name):
            let userActivity = NSUserActivity(activityType: Self.documentActivityType)
            userActivity.userInfo = [Self.documentNameKey: name]
            return .openScene(userActivity: userActivity)
        }
    }

    override func completeTransition(for route: AppTestRoute) {
        completedRouteRecord.append(route)
    }
}

/// A scene coordinator with an empty view controller as its content.
@MainActor
private final class AppTestSceneCoordinator: SceneCoordinator<HostedTestRoute, SceneTransition> {
    /// Also there after the scene has disconnected.
    let sessionIdentifier: String

    init(windowScene: UIWindowScene) {
        sessionIdentifier = windowScene.session.persistentIdentifier
        super.init(windowScene: windowScene, initialTransition: .show(UIViewController()))
    }

    override func prepareTransition(for route: HostedTestRoute) -> SceneTransition {
        switch route {
        case .close:
            .close()
        }
    }
}
