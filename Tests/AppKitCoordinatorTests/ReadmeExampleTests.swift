#if canImport(AppKit) && !targetEnvironment(macCatalyst)

import XCTest
#if StateRestoration
@testable import AppKitCoordinator
#endif

// The "Getting started › AppKit" example of README.md. Keep the two the same.

// README example begins
import AppKit
import AppKitCoordinator

enum LibraryRoute: Routable {
    case list
    case settings
    case closeSettings
}

final class LibraryCoordinator: SceneCoordinator<LibraryRoute, BasicSceneTransition> {
    init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 320),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: true
        )
        super.init(windowController: NSWindowController(window: window), initialRoute: .list)
    }

    override func prepareTransition(for route: LibraryRoute) -> BasicSceneTransition {
        switch route {
        case .list:
            let listViewController = LibraryViewController()
            listViewController.router = self
            return .show(listViewController)
        case .settings:
            let settingsViewController = SettingsViewController()
            settingsViewController.router = self
            return .present(settingsViewController, mode: .sheet)
        case .closeSettings:
            return .dismiss()
        }
    }
}

final class LibraryViewController: NSViewController {
    weak var router: (any Router<LibraryRoute>)?

    override func loadView() {
        view = NSButton(title: "Settings…", target: self, action: #selector(openSettings))
    }

    @objc private func openSettings() {
        router?.trigger(.settings)
    }
}

final class SettingsViewController: NSViewController {
    weak var router: (any Router<LibraryRoute>)?

    override func loadView() {
        view = NSButton(title: "Done", target: self, action: #selector(finish))
    }

    @objc private func finish() {
        router?.trigger(.closeSettings)
    }
}
// README example ends

@MainActor
final class ReadmeExampleTests: XCTestCase {
    func testExampleShowsItsInitialRoute() throws {
        let coordinator = LibraryCoordinator()
        let window = try XCTUnwrap(coordinator.rootWindowController.window)
        defer { window.close() }
        guard window.isVisible else {
            throw XCTSkip("Window server unavailable; cannot order windows in this environment.")
        }

        let listViewController = try XCTUnwrap(window.contentViewController as? LibraryViewController)
        XCTAssertTrue(listViewController.router === coordinator)
    }
}

#if StateRestoration

// The "State restoration" example of README.md. Keep the two the same.

// README example begins
enum DocumentRoute: Routable, Codable {
    case list
    case detail(itemIdentifier: UUID)
}

final class DocumentSceneCoordinator: SceneCoordinator<DocumentRoute, BasicSceneTransition> {
    private var selectedItemIdentifier: UUID?

    override func prepareTransition(for route: DocumentRoute) -> BasicSceneTransition {
        switch route {
        case .list:
            selectedItemIdentifier = nil
            return .show(DocumentListViewController())
        case .detail(let itemIdentifier):
            selectedItemIdentifier = itemIdentifier
            return .show(DocumentDetailViewController(itemIdentifier: itemIdentifier))
        }
    }

    override var restorationRoute: DocumentRoute? {
        selectedItemIdentifier.map { .detail(itemIdentifier: $0) } ?? .list
    }
}
// README example ends

private final class DocumentWindowController: NSWindowController {
    convenience init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 240), styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        self.init(window: window)
    }
}

private final class DocumentListViewController: NSViewController {
    override func loadView() { view = NSView() }
}

private final class DocumentDetailViewController: NSViewController {
    let itemIdentifier: UUID

    init(itemIdentifier: UUID) {
        self.itemIdentifier = itemIdentifier
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() { view = NSView() }
}

@MainActor
private final class DocumentAppDelegate: NSObject, NSApplicationDelegate {
    let appCoordinator = TestAppCoordinator(initialRoute: nil)

    // README example begins
    func applicationWillFinishLaunching(_ notification: Notification) {
        appCoordinator.registerSceneRestoration(NSUserInterfaceItemIdentifier("Document"), routeType: DocumentRoute.self) { restoredRoute in
            DocumentSceneCoordinator(windowController: DocumentWindowController(), initialRoute: restoredRoute ?? .list)
        }
    }
    // README example ends
}

@MainActor
final class ReadmeRestorationExampleTests: XCTestCase {
    override func tearDown() async throws {
        SceneRestorationRegistry.shared.removeAllRegistrations()
    }

    func testExampleRestoresTheContentOfItsScene() throws {
        let originalNextResponder = NSApplication.shared.nextResponder
        defer { NSApplication.shared.nextResponder = originalNextResponder }
        SceneRestorationRegistry.shared.removeAllRegistrations()
        // README example begins
        let scene = DocumentSceneCoordinator(windowController: DocumentWindowController(), initialRoute: .list)
        scene.restorationIdentifier = NSUserInterfaceItemIdentifier("Document")
        // README example ends
        let itemIdentifier = UUID()
        scene.trigger(.detail(itemIdentifier: itemIdentifier))
        let state = try encodeRestorableState(of: scene.rootWindowController)
        let appDelegate = DocumentAppDelegate()

        appDelegate.applicationWillFinishLaunching(Notification(name: NSApplication.willFinishLaunchingNotification))
        var restoredWindow: NSWindow?
        SceneRestorationHandler.restoreWindow(withIdentifier: NSUserInterfaceItemIdentifier("Document"), state: state) { window, _ in
            MainActor.assumeIsolated { restoredWindow = window }
        }
        defer {
            scene.rootWindowController.close()
            restoredWindow?.close()
        }

        let detailViewController = try XCTUnwrap(restoredWindow?.contentViewController as? DocumentDetailViewController)
        XCTAssertEqual(detailViewController.itemIdentifier, itemIdentifier)
        XCTAssertEqual(appDelegate.appCoordinator.children.count, 1)
    }
}

#endif

#endif
