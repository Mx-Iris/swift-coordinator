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

    /// A sign-in screen above the content, for example. The scene is not attached yet.
    func testInitialTransitionCanPresentAboveTheContentItShows() async throws {
        let contentCoordinator = RecordingViewCoordinator()
        let signInCoordinator = RecordingViewCoordinator()
        let completionProbe = CompletionProbe()
        var sceneCoordinator: TestSceneCoordinator?

        try await openScene { windowScene in
            XCTAssertEqual(windowScene.activationState, .unattached)
            let createdCoordinator = TestSceneCoordinator(
                windowScene: windowScene,
                initialTransition: .multiple(
                    .show(contentCoordinator),
                    .present(signInCoordinator),
                    .perform { completionProbe.recordCall() }
                )
            )
            sceneCoordinator = createdCoordinator
            return createdCoordinator.window
        }

        try await waitUntil("the initial transition ends") { completionProbe.callCount > 0 }
        let connectedCoordinator = try XCTUnwrap(sceneCoordinator)
        XCTAssertTrue(contentCoordinator.rootViewController.presentedViewController === signInCoordinator.rootViewController)
        XCTAssertNotNil(signInCoordinator.rootViewController.viewIfLoaded?.window)
        XCTAssertEqual(signInCoordinator.presentationCallbackCount, 1)
        XCTAssertEqual(contentCoordinator.presentationCallbackCount, 1)
        XCTAssertTrue(connectedCoordinator.hasChild(contentCoordinator))
        XCTAssertTrue(connectedCoordinator.hasChild(signInCoordinator))
        XCTAssertEqual(completionProbe.callCount, 1)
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
        let releaseRecord = ReleaseRecord()
        let sessionIdentifier = try await openScene(waitsUntilOpened: false) { windowScene in
            let createdContentCoordinator = RecordingViewCoordinator()
            let createdCoordinator = TestSceneCoordinator(windowScene: windowScene, initialTransition: .show(createdContentCoordinator))
            parentCoordinator.addChild(createdCoordinator)
            releaseRecord.add(createdCoordinator, as: "the scene coordinator")
            releaseRecord.add(createdCoordinator.window, as: "the window")
            releaseRecord.add(createdContentCoordinator, as: "the content's coordinator")
            releaseRecord.add(createdContentCoordinator.rootViewController, as: "the content")
            releaseRecord.add(sceneAndDelegateOf: windowScene)
            return createdCoordinator.window
        }
        XCTAssertEqual(parentCoordinator.children.count, 1)
        XCTAssertEqual(releaseRecord.remainingNames.count, 6)

        await closeScene(withSessionIdentifier: sessionIdentifier)

        try await waitUntil("the coordinator leaves its parent") { parentCoordinator.children.isEmpty }
        await waitUntilReleased(releaseRecord)
    }

    /// The scene delegate, which often retains the coordinator, is retained by the scene.
    func testCoordinatorLetsGoOfItsSceneOnceThatHasDisconnected() async throws {
        let releaseRecord = ReleaseRecord()
        var createdCoordinator: TestSceneCoordinator?
        try await openScene(waitsUntilOpened: false) { windowScene in
            let sceneCoordinator = TestSceneCoordinator(windowScene: windowScene, initialTransition: .show(UIViewController()))
            createdCoordinator = sceneCoordinator
            releaseRecord.add(sceneAndDelegateOf: windowScene)
            XCTAssertTrue(sceneCoordinator.rootWindowScene === windowScene)
            XCTAssertTrue(sceneCoordinator.windowScene === windowScene)
            return sceneCoordinator.window
        }
        XCTAssertEqual(releaseRecord.remainingNames.count, 2)
        let sceneCoordinator = try XCTUnwrap(createdCoordinator)

        await closeScene(withSessionIdentifier: sceneCoordinator.sessionIdentifier)

        try await waitUntil("the coordinator is told") { sceneCoordinator.disconnectionCount > 0 }
        XCTAssertEqual(sceneCoordinator.sessionIdentifierAtDisconnection, sceneCoordinator.sessionIdentifier)
        try await waitUntil("the coordinator lets go of its scene") { sceneCoordinator.rootWindowScene == nil }
        XCTAssertNil(sceneCoordinator.windowScene)
        // Also while something else keeps the coordinator, and the window with it.
        await waitUntilReleased(releaseRecord)
    }

    /// The observer is registered for the scene's address, which another one can get after its release.
    func testCoordinatorIsToldOnlyOnceThatItsSceneHasDisconnected() async throws {
        let sceneCoordinator = try await openSceneCoordinator(content: UIViewController())
        let windowScene = try XCTUnwrap(sceneCoordinator.rootWindowScene)
        await closeScene(withSessionIdentifier: sceneCoordinator.sessionIdentifier)
        try await waitUntil("the coordinator is told") { sceneCoordinator.disconnectionCount > 0 }

        NotificationCenter.default.post(name: UIScene.didDisconnectNotification, object: windowScene)

        XCTAssertEqual(sceneCoordinator.disconnectionCount, 1)
    }

    /// Something still retains the coordinator, a closure for example, and uses it.
    func testRouteAfterTheSceneHasDisconnectedCompletesWithoutBeingPerformed() async throws {
        let contentCoordinator = RecordingViewCoordinator()
        var createdCoordinator: TestSceneCoordinator?
        try await openScene { windowScene in
            let sceneCoordinator = TestSceneCoordinator(windowScene: windowScene, initialRoute: nil) { contentCoordinator }
            createdCoordinator = sceneCoordinator
            return sceneCoordinator.window
        }
        let sceneCoordinator = try XCTUnwrap(createdCoordinator)
        await closeScene(withSessionIdentifier: sceneCoordinator.sessionIdentifier)
        try await waitUntil("the coordinator lets go of its scene") { sceneCoordinator.rootWindowScene == nil }
        var completionCount = 0

        sceneCoordinator.trigger(.content, with: .default) { completionCount += 1 }

        XCTAssertEqual(completionCount, 1)
        XCTAssertEqual(sceneCoordinator.completedRouteRecord, [.content])

        // Handed over by another coordinator, whose next step must still run.
        let otherCoordinator = RecordingViewCoordinator()
        var nextStepCount = 0
        otherCoordinator.performTransition(.multiple(.route(.content, on: sceneCoordinator), .perform { nextStepCount += 1 })) { completionCount += 1 }

        XCTAssertEqual(nextStepCount, 1)
        XCTAssertEqual(completionCount, 2)
        XCTAssertEqual(sceneCoordinator.completedRouteRecord, [.content, .content])
        XCTAssertTrue(otherCoordinator.children.isEmpty)
        // Neither shown nor adopted.
        XCTAssertNil(sceneCoordinator.window.rootViewController)
        XCTAssertEqual(contentCoordinator.presentationCallbackCount, 0)
        XCTAssertTrue(sceneCoordinator.children.isEmpty)
        XCTAssertNil(contentCoordinator.parent)
        _ = await becomesTrue(within: 0.5) { completionCount > 2 }
        XCTAssertEqual(completionCount, 2)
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

    /// In seconds. Waiting in vain for a window to go takes at least two. A busy machine can delay one
    /// of several attempts, but none is faster than this when it waits in vain.
    private static let shortestVainWait: TimeInterval = 1.5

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

    /// A sign-in flow that the content has presented itself takes over the window. Its coordinator
    /// is then a child of the one that leaves.
    func testShowTakesOverTheCoordinatorThatThePreviousContentPresents() async throws {
        for style in [UIModalPresentationStyle.fullScreen, .pageSheet] {
            let description = "style \(style.rawValue)"
            let previousCoordinator = RecordingViewCoordinator()
            let sceneCoordinator = try await openSceneCoordinator(content: previousCoordinator)
            let presentedCoordinator = RecordingViewCoordinator()
            presentedCoordinator.rootViewController.modalPresentationStyle = style
            let nestedCoordinator = RecordingViewCoordinator()
            presentedCoordinator.addChild(nestedCoordinator)
            try await perform(.present(presentedCoordinator), on: previousCoordinator)
            XCTAssertTrue(presentedCoordinator.parent === previousCoordinator, description)

            try await perform(.show(presentedCoordinator), on: sceneCoordinator)

            XCTAssertTrue(sceneCoordinator.window.rootViewController === presentedCoordinator.rootViewController, description)
            XCTAssertEqual(sceneCoordinator.children.map(ObjectIdentifier.init), [ObjectIdentifier(presentedCoordinator)], description)
            XCTAssertTrue(presentedCoordinator.parent === sceneCoordinator, description)
            XCTAssertTrue(presentedCoordinator.hasChild(nestedCoordinator), description)
            XCTAssertNil(previousCoordinator.parent, description)
        }
    }

    /// Its coordinator changes hands before the transition starts, not when it ends. Another route
    /// that finishes in the meantime prunes the previous content's coordinator with its subtree.
    func testCoordinatorTakenOverStaysWhenAnotherTransitionEndsBeforeShowDoes() async throws {
        for style in [UIModalPresentationStyle.fullScreen, .pageSheet] {
            let description = "style \(style.rawValue)"
            let previousCoordinator = RecordingViewCoordinator()
            let sceneCoordinator = try await openSceneCoordinator(content: previousCoordinator)
            let presentedCoordinator = RecordingViewCoordinator()
            presentedCoordinator.rootViewController.modalPresentationStyle = style
            let nestedCoordinator = RecordingViewCoordinator()
            presentedCoordinator.addChild(nestedCoordinator)
            try await perform(.present(presentedCoordinator), on: previousCoordinator)
            XCTAssertTrue(presentedCoordinator.parent === previousCoordinator, description)
            let showProbe = CompletionProbe()
            let otherProbe = CompletionProbe()

            // The animation of the dismissal keeps `.show(_:)` from ending at once.
            presentedCoordinator.rootViewController.dismiss(animated: true)
            sceneCoordinator.performTransition(.show(presentedCoordinator)) { showProbe.recordCall() }
            sceneCoordinator.performTransition(.none()) { otherProbe.recordCall() }

            XCTAssertEqual(showProbe.callCount, 0, description)
            XCTAssertEqual(otherProbe.callCount, 1, description)
            XCTAssertTrue(sceneCoordinator.hasChild(presentedCoordinator), description)
            XCTAssertTrue(presentedCoordinator.parent === sceneCoordinator, description)
            XCTAssertTrue(presentedCoordinator.hasChild(nestedCoordinator), description)

            try await waitUntil("show completes, \(description)") { showProbe.callCount > 0 }
            XCTAssertEqual(sceneCoordinator.children.map(ObjectIdentifier.init), [ObjectIdentifier(presentedCoordinator)], description)
            XCTAssertTrue(presentedCoordinator.parent === sceneCoordinator, description)
            XCTAssertTrue(presentedCoordinator.hasChild(nestedCoordinator), description)
        }
    }

    /// While it is still being dismissed, UIKit refuses what it presents, or dismisses it as well.
    func testShowTellsWhatTakesOverTheWindowOnceItsOwnPresentationHasEnded() async throws {
        for style in [UIModalPresentationStyle.fullScreen, .overFullScreen, .pageSheet] {
            for isBeingDismissed in [false, true] {
                let description = "style \(style.rawValue), being dismissed already: \(isBeingDismissed)"
                let sceneCoordinator = try await openSceneCoordinator(content: RecordingViewCoordinator())
                let contentCoordinator = RecordingViewCoordinator()
                let contentViewController = contentCoordinator.rootViewController
                contentViewController.modalPresentationStyle = style
                try await perform(.present(contentCoordinator), on: sceneCoordinator)
                let eventLog = EventLog()
                contentCoordinator.onPresented = {
                    eventLog.append("presented")
                    XCTAssertFalse(contentViewController.isBeingDismissed, description)
                    XCTAssertNil(contentViewController.presentingViewController, description)
                    XCTAssertTrue(contentViewController.viewIfLoaded?.window === sceneCoordinator.window, description)
                    XCTAssertTrue(contentCoordinator.lastPresentationContext === sceneCoordinator.window, description)
                }

                if isBeingDismissed {
                    contentViewController.dismiss(animated: true)
                    XCTAssertTrue(contentViewController.isBeingDismissed, description)
                }
                sceneCoordinator.performTransition(.show(contentCoordinator)) { eventLog.append("completion") }
                eventLog.append("returned")
                XCTAssertTrue(sceneCoordinator.window.rootViewController === contentViewController, description)

                try await waitUntil("show completes, \(description)") { eventLog.events.contains("completion") }
                _ = await becomesTrue(within: 0.5) { false }
                XCTAssertEqual(eventLog.events, ["returned", "presented", "completion"], description)
            }
        }
    }

    /// New content that is not presented itself has nothing to wait for.
    func testShowTellsNewContentAtOnceWhileThePreviousContentStillDismisses() async throws {
        let previousCoordinator = RecordingViewCoordinator()
        let sceneCoordinator = try await openSceneCoordinator(content: previousCoordinator)
        let closingCoordinator = RecordingViewCoordinator()
        try await perform(.present(closingCoordinator), on: sceneCoordinator)
        let newCoordinator = RecordingViewCoordinator()
        let eventLog = EventLog()
        newCoordinator.onPresented = { eventLog.append("presented") }

        closingCoordinator.rootViewController.dismiss(animated: true)
        sceneCoordinator.performTransition(.show(newCoordinator)) { eventLog.append("completion") }
        eventLog.append("returned")

        try await waitUntil("show completes") { eventLog.events.contains("completion") }
        _ = await becomesTrue(within: 0.5) { false }
        XCTAssertEqual(eventLog.events, ["presented", "returned", "completion"])
    }

    func testShowDoesNotTellContentThatIsReplacedWhileItWaits() async throws {
        for style in [UIModalPresentationStyle.fullScreen, .pageSheet] {
            let description = "style \(style.rawValue)"
            let sceneCoordinator = try await openSceneCoordinator(content: RecordingViewCoordinator())
            let replacedCoordinator = RecordingViewCoordinator()
            replacedCoordinator.rootViewController.modalPresentationStyle = style
            try await perform(.present(replacedCoordinator), on: sceneCoordinator)
            XCTAssertEqual(replacedCoordinator.presentationCallbackCount, 1, description)
            let newCoordinator = RecordingViewCoordinator()
            let firstProbe = CompletionProbe()
            let secondProbe = CompletionProbe()

            sceneCoordinator.performTransition(.show(replacedCoordinator)) { firstProbe.recordCall() }
            sceneCoordinator.performTransition(.show(newCoordinator)) { secondProbe.recordCall() }

            try await waitUntil("both complete, \(description)") { firstProbe.callCount > 0 && secondProbe.callCount > 0 }
            _ = await becomesTrue(within: 0.5) { false }
            XCTAssertEqual(firstProbe.callCount, 1, description)
            XCTAssertEqual(secondProbe.callCount, 1, description)
            XCTAssertEqual(replacedCoordinator.presentationCallbackCount, 1, description)
            XCTAssertEqual(newCoordinator.presentationCallbackCount, 1, description)
            XCTAssertTrue(sceneCoordinator.window.rootViewController === newCoordinator.rootViewController, description)
            XCTAssertEqual(sceneCoordinator.children.map(ObjectIdentifier.init), [ObjectIdentifier(newCoordinator)], description)
        }
    }

    /// The new content is the root all the same, so it is told, although it is still presented.
    func testShowTellsNewContentWhoseDismissalIsNeverReported() async throws {
        let previousViewController = UnansweredDismissalViewController()
        let sceneCoordinator = try await openSceneCoordinator(content: previousViewController)
        let contentViewController = NominallyPresentedViewController()
        let contentCoordinator = RecordingViewCoordinator(rootViewController: contentViewController)
        previousViewController.simulatedPresentedViewController = contentViewController
        contentViewController.simulatedPresentingViewController = previousViewController
        defer {
            contentViewController.simulatedPresentingViewController = nil
            previousViewController.endSimulation()
        }
        let eventLog = EventLog()
        contentCoordinator.onPresented = { eventLog.append("presented") }

        sceneCoordinator.performTransition(.show(contentCoordinator)) { eventLog.append("completion") }
        eventLog.append("returned")

        // The limit is about ten seconds.
        try await waitUntil("show completes", timeout: 2 * Self.defaultTimeout) { eventLog.events.contains("completion") }
        XCTAssertGreaterThan(previousViewController.dismissalCount, 0)
        XCTAssertEqual(eventLog.events, ["returned", "presented", "completion"])
    }

    ///
    /// A sheet takes over the window and presents something itself as soon as it is told, a
    /// permission screen for example.
    ///
    /// A full-screen presentation takes the view of what presents it out of the window, the others
    /// do not.
    ///
    func testShowKeepsWhatTheNewContentPresentsInTheMeantime() async throws {
        for style in [UIModalPresentationStyle.fullScreen, .overFullScreen, .pageSheet] {
            let description = "style \(style.rawValue)"
            let sceneCoordinator = try await openSceneCoordinator(content: RecordingViewCoordinator())
            let contentCoordinator = RecordingViewCoordinator()
            let contentViewController = contentCoordinator.rootViewController
            contentViewController.modalPresentationStyle = .pageSheet
            try await perform(.present(contentCoordinator), on: sceneCoordinator)
            let upperViewController = UIViewController()
            upperViewController.modalPresentationStyle = style
            let upperPresentationProbe = CompletionProbe()
            contentCoordinator.onPresented = {
                contentViewController.present(upperViewController, animated: false) { upperPresentationProbe.recordCall() }
            }

            try await perform(.show(contentCoordinator), on: sceneCoordinator)
            try await waitUntil("the new content has presented, \(description)") { upperPresentationProbe.callCount > 0 }
            // Whatever UIKit still does at the end of the sheet.
            _ = await becomesTrue(within: 0.5) { false }

            XCTAssertTrue(sceneCoordinator.window.rootViewController === contentViewController, description)
            XCTAssertTrue(contentViewController.presentedViewController === upperViewController, description)
            XCTAssertTrue(upperViewController.presentingViewController === contentViewController, description)
            if style == .pageSheet {
                // On Mac Catalyst a sheet has a window of its own.
                XCTAssertNotNil(upperViewController.viewIfLoaded?.window, description)
            } else {
                XCTAssertTrue(upperViewController.viewIfLoaded?.window === sceneCoordinator.window, description)
            }

            upperViewController.dismiss(animated: false)
            try await waitUntil("the presentation ends, \(description)") { contentViewController.presentedViewController == nil }
            try await waitUntil("the content is in the window, \(description)") {
                contentViewController.viewIfLoaded?.window === sceneCoordinator.window
            }
            XCTAssertTrue(sceneCoordinator.window.rootViewController === contentViewController, description)
            XCTAssertEqual(sceneCoordinator.children.map(ObjectIdentifier.init), [ObjectIdentifier(contentCoordinator)], description)
        }
    }

    ///
    /// The content is replaced and shown again while the first `.show(_:)` still waits, and presents
    /// something then. That takes the content's view out of the window, but the first `.show(_:)`
    /// must not put it back: setting the root again would end the presentation.
    ///
    func testShowThatIsStillWaitingKeepsWhatContentShownAgainPresents() async throws {
        let sceneCoordinator = try await openSceneCoordinator(content: RecordingViewCoordinator())
        let contentCoordinator = RecordingViewCoordinator()
        let contentViewController = contentCoordinator.rootViewController
        contentViewController.modalPresentationStyle = .pageSheet
        try await perform(.present(contentCoordinator), on: sceneCoordinator)
        // On Mac Catalyst the sheet has a window of its own. Retained, it makes the first
        // `.show(_:)` wait for about two seconds.
        let sheetWindow = contentViewController.viewIfLoaded?.window
        let upperViewController = UIViewController()
        upperViewController.modalPresentationStyle = .fullScreen
        let upperPresentationProbe = CompletionProbe()
        let firstProbe = CompletionProbe()
        let otherProbe = CompletionProbe()

        sceneCoordinator.performTransition(.show(contentCoordinator)) { firstProbe.recordCall() }
        try await waitUntil("the sheet's presentation ends") { contentViewController.presentingViewController == nil }
        sceneCoordinator.performTransition(.show(UIViewController())) { otherProbe.recordCall() }
        contentCoordinator.onPresented = { [weak contentCoordinator] in
            contentCoordinator?.onPresented = {}
            contentViewController.present(upperViewController, animated: false) { upperPresentationProbe.recordCall() }
        }
        sceneCoordinator.performTransition(.show(contentCoordinator)) { otherProbe.recordCall() }

        try await waitUntil("the content has presented") { upperPresentationProbe.callCount > 0 }
        try await waitUntil("all complete") { firstProbe.callCount == 1 && otherProbe.callCount == 2 }
        _ = await becomesTrue(within: 0.5) { false }
        withExtendedLifetime(sheetWindow) {}
        XCTAssertTrue(sceneCoordinator.window.rootViewController === contentViewController)
        XCTAssertTrue(contentViewController.presentedViewController === upperViewController)
        XCTAssertTrue(upperViewController.viewIfLoaded?.window === sceneCoordinator.window)

        upperViewController.dismiss(animated: false)
        try await waitUntil("the content is in the window") {
            contentViewController.presentedViewController == nil && contentViewController.viewIfLoaded?.window === sceneCoordinator.window
        }
    }

    func testShowDismissesEveryLayerThatThePreviousContentPresents() async throws {
        for style in [UIModalPresentationStyle.fullScreen, .pageSheet] {
            let description = "style \(style.rawValue)"
            let previousCoordinator = RecordingViewCoordinator()
            let sceneCoordinator = try await openSceneCoordinator(content: previousCoordinator)
            let lowerCoordinator = RecordingViewCoordinator()
            let upperCoordinator = RecordingViewCoordinator()
            for coordinator in [lowerCoordinator, upperCoordinator] {
                coordinator.rootViewController.modalPresentationStyle = style
                try await perform(.present(coordinator), on: sceneCoordinator)
            }
            XCTAssertTrue(lowerCoordinator.rootViewController.presentedViewController === upperCoordinator.rootViewController, description)
            let newCoordinator = RecordingViewCoordinator()

            try await perform(.show(newCoordinator), on: sceneCoordinator)

            XCTAssertNil(previousCoordinator.rootViewController.presentedViewController, description)
            XCTAssertNil(lowerCoordinator.rootViewController.presentedViewController, description)
            for coordinator in [previousCoordinator, lowerCoordinator, upperCoordinator] {
                XCTAssertNil(coordinator.rootViewController.viewIfLoaded?.window, description)
            }
            XCTAssertTrue(sceneCoordinator.window.rootViewController === newCoordinator.rootViewController, description)
            XCTAssertTrue(newCoordinator.rootViewController.viewIfLoaded?.window === sceneCoordinator.window, description)
            XCTAssertEqual(sceneCoordinator.children.map(ObjectIdentifier.init), [ObjectIdentifier(newCoordinator)], description)
        }
    }

    func testShowEndsAPresentationThatIsStillAnimating() async throws {
        for style in [UIModalPresentationStyle.fullScreen, .pageSheet] {
            let description = "style \(style.rawValue)"
            let previousCoordinator = RecordingViewCoordinator()
            let sceneCoordinator = try await openSceneCoordinator(content: previousCoordinator)
            let presentedCoordinator = RecordingViewCoordinator()
            presentedCoordinator.rootViewController.modalPresentationStyle = style
            let newCoordinator = RecordingViewCoordinator()
            let presentationProbe = CompletionProbe()
            let showProbe = CompletionProbe()

            sceneCoordinator.performTransition(.present(presentedCoordinator)) { presentationProbe.recordCall() }
            try await waitUntil("the presentation begins, \(description)") {
                previousCoordinator.rootViewController.presentedViewController === presentedCoordinator.rootViewController
                    && presentedCoordinator.rootViewController.isBeingPresented
            }
            XCTAssertEqual(presentationProbe.callCount, 0, description)
            sceneCoordinator.performTransition(.show(newCoordinator)) { showProbe.recordCall() }

            try await waitUntil("both transitions complete, \(description)") {
                presentationProbe.callCount > 0 && showProbe.callCount > 0
            }
            // Whatever UIKit still does at the end of the presentation.
            _ = await becomesTrue(within: 0.5) { false }
            XCTAssertEqual(presentationProbe.callCount, 1, description)
            XCTAssertEqual(showProbe.callCount, 1, description)
            XCTAssertNil(previousCoordinator.rootViewController.presentedViewController, description)
            XCTAssertNil(presentedCoordinator.rootViewController.viewIfLoaded?.window, description)
            XCTAssertTrue(sceneCoordinator.window.rootViewController === newCoordinator.rootViewController, description)
            XCTAssertTrue(newCoordinator.rootViewController.viewIfLoaded?.window === sceneCoordinator.window, description)
            XCTAssertEqual(sceneCoordinator.children.map(ObjectIdentifier.init), [ObjectIdentifier(newCoordinator)], description)
        }
    }

    func testTheSecondOfTwoShowsInTheSameTurnWins() async throws {
        for isPresenting in [false, true] {
            let description = isPresenting ? "with a sheet" : "without a sheet"
            let previousCoordinator = RecordingViewCoordinator()
            let sceneCoordinator = try await openSceneCoordinator(content: previousCoordinator)
            if isPresenting {
                try await perform(.present(RecordingViewCoordinator()), on: sceneCoordinator)
            }
            let firstCoordinator = RecordingViewCoordinator()
            let secondCoordinator = RecordingViewCoordinator()
            let firstProbe = CompletionProbe()
            let secondProbe = CompletionProbe()

            sceneCoordinator.performTransition(.show(firstCoordinator)) { firstProbe.recordCall() }
            sceneCoordinator.performTransition(.show(secondCoordinator)) { secondProbe.recordCall() }

            try await waitUntil("both complete, \(description)") { firstProbe.callCount > 0 && secondProbe.callCount > 0 }
            _ = await becomesTrue(within: 0.5) { false }
            XCTAssertEqual(firstProbe.callCount, 1, description)
            XCTAssertEqual(secondProbe.callCount, 1, description)
            XCTAssertNil(previousCoordinator.rootViewController.presentedViewController, description)
            XCTAssertNil(firstCoordinator.rootViewController.viewIfLoaded?.window, description)
            XCTAssertTrue(sceneCoordinator.window.rootViewController === secondCoordinator.rootViewController, description)
            XCTAssertTrue(secondCoordinator.rootViewController.viewIfLoaded?.window === sceneCoordinator.window, description)
            XCTAssertEqual(sceneCoordinator.children.map(ObjectIdentifier.init), [ObjectIdentifier(secondCoordinator)], description)
        }
    }

    ///
    /// The second time, the view is in the scene's window already, although the presentation has not
    /// ended. That window must not be taken for one that UIKit has made and will release.
    ///
    /// What counts is the time from the end of the dismissal, so its animation makes no difference.
    ///
    func testShowingWhatIsBeingDismissedTwiceDoesNotWaitForTheScenesWindow() async throws {
        for style in [UIModalPresentationStyle.fullScreen, .overFullScreen] {
            var shortestDelay = TimeInterval.infinity
            for _ in 0..<3 where shortestDelay >= Self.shortestVainWait {
                shortestDelay = min(shortestDelay, try await delayOfShowingWhatIsBeingDismissedTwice(style: style))
            }
            XCTAssertLessThan(shortestDelay, Self.shortestVainWait, "style \(style.rawValue)")
        }
        // On Mac Catalyst a sheet does have a window of its own, whose release takes as long as it takes.
        _ = try await delayOfShowingWhatIsBeingDismissedTwice(style: .pageSheet)
    }

    /// Returns the time from the end of the dismissal to the later one of the two completions.
    private func delayOfShowingWhatIsBeingDismissedTwice(style: UIModalPresentationStyle) async throws -> TimeInterval {
        let description = "style \(style.rawValue)"
        let previousCoordinator = RecordingViewCoordinator()
        let sceneCoordinator = try await openSceneCoordinator(content: previousCoordinator)
        let presentedCoordinator = RecordingViewCoordinator()
        presentedCoordinator.rootViewController.modalPresentationStyle = style
        try await perform(.present(presentedCoordinator), on: sceneCoordinator)
        let completionProbes = [CompletionProbe(), CompletionProbe()]
        var lastCompletionTime: TimeInterval = 0

        presentedCoordinator.rootViewController.dismiss(animated: true)
        XCTAssertTrue(presentedCoordinator.rootViewController.isBeingDismissed, description)
        for completionProbe in completionProbes {
            sceneCoordinator.performTransition(.show(presentedCoordinator)) {
                lastCompletionTime = ProcessInfo.processInfo.systemUptime
                completionProbe.recordCall()
            }
        }

        try await waitUntil("the dismissal ends, \(description)") {
            previousCoordinator.rootViewController.presentedViewController == nil
        }
        let dismissalEndTime = ProcessInfo.processInfo.systemUptime
        try await waitUntil("both complete, \(description)") { completionProbes.allSatisfy { $0.callCount > 0 } }
        let delay = lastCompletionTime - dismissalEndTime

        _ = await becomesTrue(within: 0.5) { false }
        XCTAssertEqual(completionProbes.map { $0.callCount }, [1, 1], description)
        // When it was presented, and once for each `.show(_:)`.
        XCTAssertEqual(presentedCoordinator.presentationCallbackCount, 3, description)
        XCTAssertTrue(sceneCoordinator.window.rootViewController === presentedCoordinator.rootViewController, description)
        XCTAssertTrue(presentedCoordinator.rootViewController.viewIfLoaded?.window === sceneCoordinator.window, description)
        XCTAssertEqual(sceneCoordinator.children.map(ObjectIdentifier.init), [ObjectIdentifier(presentedCoordinator)], description)
        return delay
    }

    /// While `.show(_:)` still waits for what the previous content presents.
    func testShowLeavesThePreviousContentInTheWindowItHasMovedTo() async throws {
        let previousCoordinator = RecordingViewCoordinator()
        let sceneCoordinator = try await openSceneCoordinator(content: previousCoordinator)
        let closingCoordinator = RecordingViewCoordinator()
        // Unlike a full-screen presentation, leaves the view below it alone when it ends.
        closingCoordinator.rootViewController.modalPresentationStyle = .overFullScreen
        try await perform(.present(closingCoordinator), on: sceneCoordinator)
        let otherWindow = UIWindow(windowScene: try XCTUnwrap(sceneCoordinator.rootWindowScene))
        defer {
            otherWindow.isHidden = true
            otherWindow.rootViewController = nil
        }
        let newCoordinator = RecordingViewCoordinator()
        let completionProbe = CompletionProbe()

        closingCoordinator.rootViewController.dismiss(animated: true)
        sceneCoordinator.performTransition(.show(newCoordinator)) { completionProbe.recordCall() }
        XCTAssertEqual(completionProbe.callCount, 0)
        otherWindow.rootViewController = previousCoordinator.rootViewController
        otherWindow.isHidden = false
        XCTAssertTrue(previousCoordinator.rootViewController.viewIfLoaded?.window === otherWindow)

        try await waitUntil("show completes") { completionProbe.callCount > 0 }
        XCTAssertTrue(previousCoordinator.rootViewController.viewIfLoaded?.window === otherWindow)
        XCTAssertTrue(newCoordinator.rootViewController.viewIfLoaded?.window === sceneCoordinator.window)
        // Still on screen, only elsewhere.
        XCTAssertTrue(sceneCoordinator.hasChild(previousCoordinator))
    }

    /// UIKit drops the completion handler of what it refuses. This stands for a version that keeps it.
    func testShowCompletesWhenTheEndOfADismissalIsNeverReported() async throws {
        let previousViewController = UnansweredDismissalViewController()
        let sceneCoordinator = try await openSceneCoordinator(content: previousViewController)
        previousViewController.simulatedPresentedViewController = UIViewController()
        defer { previousViewController.endSimulation() }
        let newCoordinator = RecordingViewCoordinator()
        let completionProbe = CompletionProbe()

        sceneCoordinator.performTransition(.show(newCoordinator)) { completionProbe.recordCall() }

        // The limit is about ten seconds.
        try await waitUntil("show completes", timeout: 2 * Self.defaultTimeout) { completionProbe.callCount > 0 }
        XCTAssertGreaterThan(previousViewController.dismissalCount, 0)
        XCTAssertTrue(sceneCoordinator.window.rootViewController === newCoordinator.rootViewController)
        previousViewController.endSimulation()
        _ = await becomesTrue(within: 0.5) { completionProbe.callCount > 1 }
        XCTAssertEqual(completionProbe.callCount, 1)
    }

    /// The user closes the window right after signing in, for example.
    func testSceneThatDisconnectsWhileShowIsWaitingIsReleased() async throws {
        try await assertSceneThatDisconnectsWhileShowIsWaitingIsReleased(showsWhatIsBeingDismissed: false)
    }

    /// The new content is also what the wait is for, a flow that takes over the window.
    func testSceneThatDisconnectsWhileItsNewContentIsBeingDismissedIsReleased() async throws {
        try await assertSceneThatDisconnectsWhileShowIsWaitingIsReleased(showsWhatIsBeingDismissed: true)
    }

    private func assertSceneThatDisconnectsWhileShowIsWaitingIsReleased(showsWhatIsBeingDismissed: Bool) async throws {
        let parentCoordinator = RecordingViewCoordinator()
        // Only the parent retains it, as in an application. While `.show(_:)` waits, that does too,
        // so its release tells that nothing of the wait is left. The window cannot be checked here:
        // it has been open for long enough to get events, see `openScene(waitsUntilOpened:)`.
        weak var sceneCoordinator: TestSceneCoordinator?
        weak var closingViewController: UIViewController?
        let releaseRecord = ReleaseRecord()
        let completionProbe = CompletionProbe()
        let sessionIdentifier = try await openScene { windowScene in
            let createdCoordinator = TestSceneCoordinator(windowScene: windowScene, initialTransition: .show(UIViewController()))
            parentCoordinator.addChild(createdCoordinator)
            sceneCoordinator = createdCoordinator
            releaseRecord.add(createdCoordinator, as: "the scene coordinator")
            return createdCoordinator.window
        }
        try await waitForCompletion("presenting") { completion in
            let createdViewController = UIViewController()
            closingViewController = createdViewController
            sceneCoordinator?.performTransition(.present(createdViewController), completion: completion)
        }

        func showDuringADismissal() {
            let newContent = (showsWhatIsBeingDismissed ? closingViewController : nil) ?? UIViewController()
            closingViewController?.dismiss(animated: true)
            sceneCoordinator?.performTransition(.show(newContent)) { completionProbe.recordCall() }
        }
        showDuringADismissal()
        XCTAssertEqual(releaseRecord.remainingNames.count, 1)
        XCTAssertEqual(completionProbe.callCount, 0)
        await closeScene(withSessionIdentifier: sessionIdentifier)

        // Every wait of `.show(_:)` has a limit, of about ten seconds at most.
        try await waitUntil("show completes", timeout: 2 * Self.defaultTimeout) { completionProbe.callCount > 0 }
        try await waitUntil("the coordinator leaves its parent") { parentCoordinator.children.isEmpty }
        await waitUntilReleased(releaseRecord)
        XCTAssertEqual(completionProbe.callCount, 1)
    }

    /// The user has just closed the sheet, and it is still on screen.
    func testShowWaitsForADismissalInProgressAboveThePreviousContent() async throws {
        for style in [UIModalPresentationStyle.fullScreen, .pageSheet] {
            let description = "style \(style.rawValue)"
            let previousCoordinator = RecordingViewCoordinator()
            let sceneCoordinator = try await openSceneCoordinator(content: previousCoordinator)
            let closingCoordinator = RecordingViewCoordinator()
            closingCoordinator.rootViewController.modalPresentationStyle = style
            try await perform(.present(closingCoordinator), on: sceneCoordinator)
            let newCoordinator = RecordingViewCoordinator()
            let completionProbe = CompletionProbe()
            var isStillPresentedAtCompletion: Bool?
            var isStillInAWindowAtCompletion: Bool?

            closingCoordinator.rootViewController.dismiss(animated: true)
            XCTAssertTrue(closingCoordinator.rootViewController.isBeingDismissed, description)
            sceneCoordinator.performTransition(.show(newCoordinator)) {
                if completionProbe.callCount == 0 {
                    isStillPresentedAtCompletion = previousCoordinator.rootViewController.presentedViewController != nil
                    isStillInAWindowAtCompletion = closingCoordinator.rootViewController.viewIfLoaded?.window != nil
                    // Only complete now that the previous content can be pruned.
                    XCTAssertEqual(sceneCoordinator.children.map(ObjectIdentifier.init), [ObjectIdentifier(newCoordinator)], description)
                }
                completionProbe.recordCall()
            }

            try await waitUntil("show completes, \(description)") { completionProbe.callCount > 0 }
            XCTAssertEqual(isStillPresentedAtCompletion, false, description)
            XCTAssertEqual(isStillInAWindowAtCompletion, false, description)
            // Whatever UIKit does at the end of the dismissal must not bring the previous content back.
            _ = await becomesTrue(within: 0.5) { false }
            XCTAssertNil(previousCoordinator.rootViewController.viewIfLoaded?.window, description)
            XCTAssertTrue(sceneCoordinator.window.rootViewController === newCoordinator.rootViewController, description)
            XCTAssertTrue(newCoordinator.rootViewController.viewIfLoaded?.window === sceneCoordinator.window, description)
            XCTAssertEqual(completionProbe.callCount, 1, description)
        }
    }

    /// UIKit takes the view off the screen at the end of the animation, when it is the content of the
    /// window already.
    func testShowMakesWhatIsBeingDismissedTheContent() async throws {
        for style in [UIModalPresentationStyle.fullScreen, .pageSheet] {
            let description = "style \(style.rawValue)"
            let previousCoordinator = RecordingViewCoordinator()
            let sceneCoordinator = try await openSceneCoordinator(content: previousCoordinator)
            let presentedCoordinator = RecordingViewCoordinator()
            presentedCoordinator.rootViewController.modalPresentationStyle = style
            try await perform(.present(presentedCoordinator), on: sceneCoordinator)
            let completionProbe = CompletionProbe()
            var isStillPresentedAtCompletion: Bool?
            var isInTheWindowAtCompletion: Bool?

            presentedCoordinator.rootViewController.dismiss(animated: true)
            XCTAssertTrue(presentedCoordinator.rootViewController.isBeingDismissed, description)
            sceneCoordinator.performTransition(.show(presentedCoordinator)) {
                if completionProbe.callCount == 0 {
                    isStillPresentedAtCompletion = previousCoordinator.rootViewController.presentedViewController != nil
                    isInTheWindowAtCompletion = presentedCoordinator.rootViewController.viewIfLoaded?.window === sceneCoordinator.window
                }
                completionProbe.recordCall()
            }

            try await waitUntil("show completes, \(description)") { completionProbe.callCount > 0 }
            try await waitUntil("the dismissal ends, \(description)") {
                previousCoordinator.rootViewController.presentedViewController == nil
            }
            // Whatever UIKit still does at the end of the dismissal.
            _ = await becomesTrue(within: 0.5) { false }
            let contentView = try XCTUnwrap(presentedCoordinator.rootViewController.viewIfLoaded, description)
            XCTAssertTrue(sceneCoordinator.window.rootViewController === presentedCoordinator.rootViewController, description)
            XCTAssertTrue(contentView.window === sceneCoordinator.window, description)
            XCTAssertEqual(contentView.convert(contentView.bounds, to: nil), sceneCoordinator.window.bounds, description)
            XCTAssertNil(previousCoordinator.rootViewController.viewIfLoaded?.window, description)
            XCTAssertEqual(isStillPresentedAtCompletion, false, description)
            XCTAssertEqual(isInTheWindowAtCompletion, true, description)
            XCTAssertEqual(completionProbe.callCount, 1, description)
            XCTAssertEqual(sceneCoordinator.children.map(ObjectIdentifier.init), [ObjectIdentifier(presentedCoordinator)], description)
        }
    }

    /// Unlike the window that UIKit makes for a sheet on Mac Catalyst, one of the application's stays.
    func testShowDoesNotWaitForAnotherWindowOfTheApplication() async throws {
        for style in [UIModalPresentationStyle.fullScreen, .overFullScreen] {
            var shortestDuration = TimeInterval.infinity
            for _ in 0..<3 where shortestDuration >= Self.shortestVainWait {
                shortestDuration = min(shortestDuration, try await durationOfShowingWhatAnotherWindowPresents(style: style))
            }
            XCTAssertLessThan(shortestDuration, Self.shortestVainWait, "style \(style.rawValue)")
        }
    }

    private func durationOfShowingWhatAnotherWindowPresents(style: UIModalPresentationStyle) async throws -> TimeInterval {
        let sceneCoordinator = try await openSceneCoordinator(content: UIViewController())
        let otherCoordinator = RecordingViewCoordinator()
        let otherWindow = UIWindow(windowScene: try XCTUnwrap(sceneCoordinator.rootWindowScene))
        otherWindow.rootViewController = otherCoordinator.rootViewController
        otherWindow.makeKeyAndVisible()
        defer {
            otherWindow.isHidden = true
            otherWindow.rootViewController = nil
        }
        let presentedCoordinator = RecordingViewCoordinator()
        presentedCoordinator.rootViewController.modalPresentationStyle = style
        try await perform(.present(presentedCoordinator), on: otherCoordinator, animated: false)
        XCTAssertTrue(presentedCoordinator.rootViewController.viewIfLoaded?.window === otherWindow, "style \(style.rawValue)")

        let startTime = ProcessInfo.processInfo.systemUptime
        try await perform(.show(presentedCoordinator), on: sceneCoordinator)
        let duration = ProcessInfo.processInfo.systemUptime - startTime

        XCTAssertNil(otherCoordinator.rootViewController.presentedViewController)
        XCTAssertTrue(sceneCoordinator.window.rootViewController === presentedCoordinator.rootViewController)
        XCTAssertTrue(presentedCoordinator.rootViewController.viewIfLoaded?.window === sceneCoordinator.window)
        return duration
    }

    func testShowUsesTheCoordinatorsWindowWhileAnotherOneIsKey() async throws {
        let sceneCoordinator = try await openSceneCoordinator(content: UIViewController())
        let overlayViewController = UIViewController()
        let windowScene = try XCTUnwrap(sceneCoordinator.rootWindowScene)
        let overlayWindow = UIWindow(windowScene: windowScene)
        overlayWindow.windowLevel = .alert
        overlayWindow.rootViewController = overlayViewController
        overlayWindow.makeKeyAndVisible()
        try await waitUntil("the overlay window is key") { windowScene.keyWindow === overlayWindow }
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

    /// Also there after the scene has disconnected, when `rootWindowScene` is `nil`.
    let sessionIdentifier: String

    /// The identifier `rootSceneDidDisconnect()` has found through `rootWindowScene`.
    private(set) var sessionIdentifierAtDisconnection: String?

    init(
        windowScene: UIWindowScene,
        window: UIWindow? = nil,
        initialRoute: SceneTestRoute?,
        makeContent: @escaping @MainActor () -> any ViewPresentable
    ) {
        self.makeContent = makeContent
        self.sessionIdentifier = windowScene.session.persistentIdentifier
        super.init(windowScene: windowScene, window: window, initialRoute: initialRoute)
    }

    init(windowScene: UIWindowScene, initialTransition: SceneTransition?) {
        self.makeContent = { UIViewController() }
        self.sessionIdentifier = windowScene.session.persistentIdentifier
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
        sessionIdentifierAtDisconnection = rootWindowScene?.session.persistentIdentifier
        super.rootSceneDidDisconnect()
    }
}

private final class OwnWindow: UIWindow {}

/// Says that it presents something, and keeps the completion handler of every dismissal without ever
/// calling it.
private final class UnansweredDismissalViewController: UIViewController {
    var simulatedPresentedViewController: UIViewController?
    private(set) var dismissalCount = 0
    private var keptCompletions: [() -> Void] = []

    override var presentedViewController: UIViewController? { simulatedPresentedViewController }

    override func dismiss(animated flag: Bool, completion: (() -> Void)? = nil) {
        dismissalCount += 1
        if let completion {
            keptCompletions.append(completion)
        }
    }

    /// Releases the handlers, and presents nothing any more.
    func endSimulation() {
        simulatedPresentedViewController = nil
        keptCompletions = []
    }
}

/// Says that something presents it.
private final class NominallyPresentedViewController: UIViewController {
    weak var simulatedPresentingViewController: UIViewController?

    override var presentingViewController: UIViewController? { simulatedPresentingViewController }
}
