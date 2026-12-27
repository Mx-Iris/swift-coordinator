@testable import TestHost
import UIKit
import UIKitCoordinator
import XCTest

/// What is released together with a scene.
@MainActor
final class SceneReleaseHostedTests: HostedTestCase {
    ///
    /// An app with a single window needs no parent for its scene coordinator: the scene delegate
    /// retains it. The scene retains the delegate, so a coordinator that retains the scene after that
    /// has disconnected keeps all of them, the window and its content in memory for good.
    ///
    func testCoordinatorRetainedByTheSceneDelegateIsReleasedWithTheScene() async throws {
        let releaseRecord = ReleaseRecord()
        let sessionIdentifier = try await openScene(waitsUntilOpened: false) { windowScene in
            let contentCoordinator = RecordingViewCoordinator()
            let sceneCoordinator = SingleWindowSceneCoordinator(windowScene: windowScene, initialTransition: .show(contentCoordinator))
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

        await closeScene(withSessionIdentifier: sessionIdentifier)

        await waitUntilReleased(releaseRecord)
    }
}

/// The scene coordinator of an app with a single window.
@MainActor
private final class SingleWindowSceneCoordinator: SceneCoordinator<HostedTestRoute, SceneTransition> {
    override func prepareTransition(for route: HostedTestRoute) -> SceneTransition {
        switch route {
        case .close:
            .close()
        }
    }
}
