#if canImport(AppKit) && !targetEnvironment(macCatalyst)

import XCTest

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

#endif
