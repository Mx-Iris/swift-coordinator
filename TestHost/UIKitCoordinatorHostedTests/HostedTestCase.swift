// Not a product of the package; imported for `CompletionGuard.violationHandler`.
@preconcurrency @testable import CoordinatorSupport
@testable import TestHost
import UIKit
import UIKitCoordinator
import XCTest

/// Base class for tests that need a window on screen.
///
/// Windows made with `makeVisibleWindow(rootViewController:)` are torn down after each test, and
/// scenes opened with `openScene` are closed.
/// Every wait has a deadline: a completion that never comes fails the test instead of hanging
/// the run, which matters because `xcodebuild` has no time limit of its own.
///
/// A transition that drops its completion, or calls it twice, fails the test as well. The library
/// reports that with an assertion, which would bring the whole test process down.
@MainActor
class HostedTestCase: XCTestCase {
    /// Long enough for any system animation on a busy machine.
    static let defaultTimeout: TimeInterval = 10

    /// How long to watch for a completion that is expected not to come.
    static let absenceTimeout: TimeInterval = 2

    private var testWindows: [UIWindow] = []

    /// The sessions of the scenes opened so far. Not the scenes or sessions themselves, which
    /// would keep what a test expects to be released.
    private var openedSceneSessionIdentifiers: Set<String> = []

    override func setUp() async throws {
        CompletionGuard.violationHandler = { violation, transitionDescription in
            XCTFail("\(violation) in \(transitionDescription)")
        }
    }

    override func tearDown() async throws {
        await closeTestWindows()
        await closeOpenedScenes()
    }

    // MARK: Windows

    /// Closes the windows made so far. Runs after each test; call it directly to start over
    /// within one test.
    ///
    /// Presented view controllers are dismissed first: on Mac Catalyst, a sheet left open in one
    /// window keeps the sheets of later windows in the same scene from completing.
    func closeTestWindows(file: StaticString = #filePath, line: UInt = #line) async {
        for testWindow in testWindows {
            if let rootViewController = testWindow.rootViewController,
               rootViewController.presentedViewController != nil {
                rootViewController.dismiss(animated: false)
                let isDismissed = await becomesTrue(within: Self.defaultTimeout) {
                    rootViewController.presentedViewController == nil
                }
                XCTAssertTrue(isDismissed, "A test window is still presenting", file: file, line: line)
            }
            testWindow.isHidden = true
            testWindow.rootViewController = nil
            testWindow.windowScene = nil
        }
        testWindows.removeAll()
    }

    /// The scene the host app has started with, also while a test has others open. Tests can start
    /// before it has connected, so this waits for it.
    func hostWindowScene(file: StaticString = #filePath, line: UInt = #line) async throws -> UIWindowScene {
        func connectedWindowScene() -> UIWindowScene? {
            SceneDelegate.hostWindowScene.flatMap { $0.activationState != .unattached ? $0 : nil }
        }
        try await waitUntil("the host app has a window scene", file: file, line: line) {
            connectedWindowScene() != nil
        }
        return try XCTUnwrap(connectedWindowScene(), file: file, line: line)
    }

    /// Shows a window in the host app's scene and returns once its root view is in it.
    ///
    /// Layout is done by then, so a navigation controller has shown its first view controller.
    /// Without that, UIKit performs an animated push at once, with no transition coordinator.
    @discardableResult
    func makeVisibleWindow(
        rootViewController: UIViewController,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws -> UIWindow {
        let window = try await makeWindow(file: file, line: line)
        window.rootViewController = rootViewController
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        try await waitUntil("the root view is in the window", file: file, line: line) {
            rootViewController.viewIfLoaded?.window === window
        }
        return window
    }

    /// Makes a window in the host app's scene without showing it. It is torn down after the test
    /// like the others.
    func makeWindow(file: StaticString = #filePath, line: UInt = #line) async throws -> UIWindow {
        let window = UIWindow(windowScene: try await hostWindowScene(file: file, line: line))
        testWindows.append(window)
        return window
    }

    /// Shows `viewController` in a container that gives it `horizontalSizeClass`, whatever the
    /// width of the window.
    func makeVisibleWindow(
        containing viewController: UIViewController,
        horizontalSizeClass: UIUserInterfaceSizeClass,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws {
        let containerViewController = UIViewController()
        containerViewController.addChild(viewController)
        containerViewController.setOverrideTraitCollection(UITraitCollection(horizontalSizeClass: horizontalSizeClass), forChild: viewController)
        viewController.view.frame = containerViewController.view.bounds
        viewController.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        containerViewController.view.addSubview(viewController.view)
        viewController.didMove(toParent: containerViewController)
        try await makeVisibleWindow(rootViewController: containerViewController, file: file, line: line)
        XCTAssertEqual(viewController.traitCollection.horizontalSizeClass, horizontalSizeClass, file: file, line: line)
    }

    // MARK: Scenes

    ///
    /// Opens another scene and calls `connectionHandler` where an app creates its scene
    /// coordinator, in the scene delegate's `scene(_:willConnectTo:options:)`. Returns once the
    /// scene is attached and the system has finished opening it. It is closed after the test.
    ///
    /// The scene delegate retains the window that `connectionHandler` returns, and nothing else
    /// unless `connectionHandler` sets its `sceneCoordinator`.
    ///
    /// Returns the identifier of the scene's session instead of the scene, because a reference to
    /// the scene could keep its windows alive.
    ///
    /// - Parameter waitsUntilOpened:
    ///     `false` returns as soon as the scene is attached. For a test that expects the window to be
    ///     released: on Mac Catalyst, `NSApplication` retains the event it has handled last, and that
    ///     its window. In an application the next event replaces it, but none is handled while a test
    ///     runs. So the scene has to close before its window gets one.
    ///
    @discardableResult
    @nonobjc func openScene(
        waitsUntilOpened: Bool = true,
        file: StaticString = #filePath,
        line: UInt = #line,
        connecting connectionHandler: @escaping @MainActor (UIWindowScene) -> UIWindow?
    ) async throws -> String {
        // Only looked at while waiting for the scene. An error can come much later, when the scene
        // was closed before the system had finished opening it, and must not fail another test.
        var requestError: (any Error)?
        // UIKit reports no success, but releases the error handler, and this with it, when it is
        // done with the request.
        weak var errorHandlerContent: NSObject?
        return try await openScene(
            requestedBy: {
                let content = NSObject()
                errorHandlerContent = content
                UIApplication.shared.requestSceneSessionActivation(nil, userActivity: nil, options: nil) { error in
                    withExtendedLifetime(content) {
                        requestError = error
                    }
                }
            },
            isRequestFinished: { !waitsUntilOpened || requestError != nil || errorHandlerContent == nil },
            requestError: { requestError },
            connecting: { windowScene, _ in connectionHandler(windowScene) },
            file: file,
            line: line
        )
    }

    /// Like `openScene(connecting:)`, for a test that asks the system for the scene itself.
    /// `request` has to do so before it returns, and for one scene only. `isRequestFinished` tells
    /// whether the system is done with that: closing the scene earlier would abort the request.
    /// `requestError` is the error it has reported, which fails the test when no scene has connected.
    @discardableResult
    @nonobjc func openScene(
        requestedBy request: () -> Void,
        isRequestFinished: () -> Bool,
        requestError: () -> (any Error)? = { nil },
        connecting connectionHandler: @escaping @MainActor (UIWindowScene, UIScene.ConnectionOptions) -> UIWindow?,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws -> String {
        // Not before the scene the app starts with, which would be taken for this one.
        _ = try await hostWindowScene(file: file, line: line)
        var openedSessionIdentifier: String?
        SceneDelegate.connectionHandler = { windowScene, connectionOptions in
            let sessionIdentifier = windowScene.session.persistentIdentifier
            openedSessionIdentifier = sessionIdentifier
            self.openedSceneSessionIdentifiers.insert(sessionIdentifier)
            return connectionHandler(windowScene, connectionOptions)
        }
        defer { SceneDelegate.connectionHandler = nil }

        request()
        try await waitUntil("the opened scene connects", file: file, line: line) {
            openedSessionIdentifier != nil || requestError() != nil
        }
        if openedSessionIdentifier == nil, let requestError = requestError() {
            XCTFail("The system refused to open a scene: \(requestError)", file: file, line: line)
            throw requestError
        }
        let sessionIdentifier = try XCTUnwrap(openedSessionIdentifier, file: file, line: line)
        try await waitUntil("the opened scene is attached", file: file, line: line) {
            guard let windowScene = self.connectedWindowScene(withSessionIdentifier: sessionIdentifier) else { return false }
            return windowScene.activationState != .unattached
        }
        // Not a failure when it takes longer. The scene is there, which is all that a test needs.
        _ = await becomesTrue(within: Self.absenceTimeout, isRequestFinished)
        return sessionIdentifier
    }

    /// Closes a scene without the library, and returns once it has disconnected.
    func closeScene(
        withSessionIdentifier sessionIdentifier: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        requestDestruction(ofSessionWithIdentifier: sessionIdentifier)
        let isDisconnected = await becomesTrue(within: Self.defaultTimeout) {
            self.connectedWindowScene(withSessionIdentifier: sessionIdentifier) == nil
        }
        XCTAssertTrue(isDisconnected, "An opened scene is still connected", file: file, line: line)
        openedSceneSessionIdentifiers.remove(sessionIdentifier)
    }

    /// Not part of the asynchronous method, which could keep the session until it returns.
    private func requestDestruction(ofSessionWithIdentifier sessionIdentifier: String) {
        guard let session = connectedWindowScene(withSessionIdentifier: sessionIdentifier)?.session else { return }
        UIApplication.shared.requestSceneSessionDestruction(session, options: nil, errorHandler: nil)
    }

    func connectedWindowScene(withSessionIdentifier sessionIdentifier: String) -> UIWindowScene? {
        UIApplication.shared.connectedScenes
            .first { $0.session.persistentIdentifier == sessionIdentifier } as? UIWindowScene
    }

    private func closeOpenedScenes() async {
        for sessionIdentifier in openedSceneSessionIdentifiers {
            await closeScene(withSessionIdentifier: sessionIdentifier)
        }
        openedSceneSessionIdentifiers.removeAll()
    }

    // MARK: Performing transitions

    /// Performs `transition` and waits for its completion.
    @nonobjc func perform<Route: Routable, Transition: TransitionProtocol>(
        _ transition: Transition,
        on coordinator: Coordinator<Route, Transition>,
        animated: Bool = true,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws {
        try await waitForCompletion("the transition", file: file, line: line) { completion in
            coordinator.performTransition(transition, with: TransitionOptions(animated: animated), completion: completion)
        }
    }

    // MARK: Waiting

    // `@nonobjc` because XCTestCase's members are exposed to Objective-C: the bridge generated
    // for an async method would let its closure parameters escape, which does not compile.

    /// Runs `operation` and waits for the completion it is given. Fails the test when the
    /// completion does not arrive before the deadline.
    @nonobjc func waitForCompletion(
        _ description: String,
        timeout: TimeInterval = HostedTestCase.defaultTimeout,
        file: StaticString = #filePath,
        line: UInt = #line,
        of operation: (@escaping @MainActor () -> Void) -> Void
    ) async throws {
        let completionProbe = CompletionProbe()
        operation { completionProbe.recordCall() }
        try await waitUntil("completion of \(description)", timeout: timeout, file: file, line: line) {
            completionProbe.callCount > 0
        }
    }

    /// Waits until `condition` holds. Fails the test when it still does not at the deadline.
    @nonobjc func waitUntil(
        _ description: String,
        timeout: TimeInterval = HostedTestCase.defaultTimeout,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ condition: () -> Bool
    ) async throws {
        guard await becomesTrue(within: timeout, condition) else {
            XCTFail("Timed out after \(timeout) s waiting until \(description)", file: file, line: line)
            throw HostedTestTimeoutError(awaitedDescription: description)
        }
    }

    /// Waits until everything in `releaseRecord` is released. When something is left at the deadline,
    /// the failure names all of it, because that tells most about what retains it.
    @nonobjc func waitUntilReleased(
        _ releaseRecord: ReleaseRecord,
        timeout: TimeInterval = HostedTestCase.defaultTimeout,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        _ = await becomesTrue(within: timeout) { releaseRecord.remainingNames.isEmpty }
        let remainingNames = releaseRecord.remainingNames
        XCTAssertTrue(remainingNames.isEmpty, "Still in memory after \(timeout) s: \(remainingNames.joined(separator: ", "))", file: file, line: line)
    }

    /// Whether `condition` holds at some point before the deadline. For behavior where not
    /// happening is a valid outcome.
    @nonobjc func becomesTrue(within timeout: TimeInterval, _ condition: () -> Bool) async -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        while !condition() {
            guard ProcessInfo.processInfo.systemUptime < deadline else { return false }
            // Suspending, not blocking, lets the main run loop drive UIKit's animations.
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        return true
    }
}

/// Counts how often a completion handler is called, and tells when the handler is released.
@MainActor
final class CompletionProbe {
    private(set) var callCount = 0
    private weak var handlerContent: NSObject?

    /// Whether nothing references the handler from `makeHandler()` any more, so that it can no
    /// longer be called.
    var isHandlerReleased: Bool {
        handlerContent == nil
    }

    /// Makes a handler to give to UIKit. The probe does not keep it alive.
    func makeHandler() -> @MainActor () -> Void {
        let handlerContent = NSObject()
        self.handlerContent = handlerContent
        return {
            withExtendedLifetime(handlerContent) {
                self.recordCall()
            }
        }
    }

    func recordCall() {
        callCount += 1
    }
}

/// Objects that a test expects to be released, under a name for the failure message. Does not keep
/// them alive.
@MainActor
final class ReleaseRecord {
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

struct HostedTestTimeoutError: Error, CustomStringConvertible {
    let awaitedDescription: String

    var description: String {
        "Timed out waiting until \(awaitedDescription)"
    }
}
