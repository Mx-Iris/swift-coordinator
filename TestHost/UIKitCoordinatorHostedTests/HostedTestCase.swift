import UIKit
import XCTest

/// Base class for tests that need a window on screen.
///
/// Windows made with `makeVisibleWindow(rootViewController:)` are torn down after each test.
/// Every wait has a deadline: a completion that never comes fails the test instead of hanging
/// the run, which matters because `xcodebuild` has no time limit of its own.
@MainActor
class HostedTestCase: XCTestCase {
    /// Long enough for any system animation on a busy machine.
    static let defaultTimeout: TimeInterval = 10

    /// How long to watch for a completion that is expected not to come.
    static let absenceTimeout: TimeInterval = 2

    private var testWindows: [UIWindow] = []

    override func tearDown() async throws {
        await closeTestWindows()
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

    /// The scene of the host app. Tests can start before it has connected, so this waits for it.
    func hostWindowScene(file: StaticString = #filePath, line: UInt = #line) async throws -> UIWindowScene {
        func connectedWindowScene() -> UIWindowScene? {
            UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .first { $0.activationState != .unattached }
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
        let window = UIWindow(windowScene: try await hostWindowScene(file: file, line: line))
        testWindows.append(window)
        window.rootViewController = rootViewController
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        try await waitUntil("the root view is in the window", file: file, line: line) {
            rootViewController.viewIfLoaded?.window === window
        }
        return window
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

/// Counts how often a completion handler is called.
@MainActor
final class CompletionProbe {
    private(set) var callCount = 0

    func recordCall() {
        callCount += 1
    }
}

struct HostedTestTimeoutError: Error, CustomStringConvertible {
    let awaitedDescription: String

    var description: String {
        "Timed out waiting until \(awaitedDescription)"
    }
}
