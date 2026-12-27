import AppKit
import AppKitCoordinator

/// Decides what one window shows.
final class MainSceneCoordinator: SceneCoordinator<SceneRoute, BasicSceneTransition> {
    private static var nextWindowTopLeftPoint = NSPoint.zero

    private let session: Session
    private weak var appRouter: (any Router<AppRoute>)?
    private let libraryToolbarDelegate = LibraryToolbarDelegate()

    init(session: Session, appRouter: any Router<AppRoute>, initialRoute: SceneRoute) {
        self.session = session
        self.appRouter = appRouter
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 500),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: true
        )
        window.contentMinSize = NSSize(width: 560, height: 360)
        window.center()
        Self.nextWindowTopLeftPoint = window.cascadeTopLeft(from: Self.nextWindowTopLeftPoint)
        // Performs the initial route, so everything `prepareTransition(for:)` uses is set by now.
        super.init(windowController: NSWindowController(window: window), initialRoute: initialRoute)
    }

    override func prepareTransition(for route: SceneRoute) -> BasicSceneTransition {
        switch route {
        case .welcome:
            let welcomeViewController = WelcomeViewController(viewModel: SignInViewModel(appRouter: appRouter, sceneRouter: self))
            return show(welcomeViewController, title: "Library")
        case .signInForm:
            return .present(SignInViewController(viewModel: SignInViewModel(appRouter: appRouter, sceneRouter: self)), mode: .sheet)
        case .cancelSignIn:
            return .dismiss()
        case .library:
            let libraryCoordinator = LibraryCoordinator(session: session, appRouter: appRouter)
            return show(libraryCoordinator, title: "Library", toolbar: libraryToolbarDelegate.makeToolbar())
        case .book(let book):
            let bookCoordinator = BookCoordinator(book: book, isInOwnWindow: true, appRouter: appRouter, sceneRouter: self)
            return show(bookCoordinator, title: book.title)
        case .close:
            return .close()
        }
    }

    private func show(_ presentable: any ViewPresentable, title: String, toolbar: NSToolbar? = nil) -> BasicSceneTransition {
        let window = rootWindowController.window
        // A window takes on the size of the content it gets. This one keeps its own.
        if let contentSize = window?.contentView?.frame.size {
            presentable.viewController.view.setFrameSize(contentSize)
        }
        return .multiple(
            .show(presentable),
            .perform {
                window?.title = title
                window?.toolbar = toolbar
            }
        )
    }
}

/// The toolbar of a window that shows the library.
@MainActor
private final class LibraryToolbarDelegate: NSObject, NSToolbarDelegate {
    private static let newBookItemIdentifier = NSToolbarItem.Identifier("NewBook")

    func makeToolbar() -> NSToolbar {
        let toolbar = NSToolbar(identifier: "Library")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        return toolbar
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.toggleSidebar, .sidebarTrackingSeparator, .flexibleSpace, Self.newBookItemIdentifier]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar isInserted: Bool
    ) -> NSToolbarItem? {
        guard itemIdentifier == Self.newBookItemIdentifier else { return nil }
        let newBookItem = NSToolbarItem(itemIdentifier: itemIdentifier)
        newBookItem.label = "New Book"
        newBookItem.toolTip = "Add a book"
        newBookItem.image = NSImage(systemSymbolName: "plus", accessibilityDescription: "New Book")
        newBookItem.isBordered = true
        // Without a target: the coordinator of the library is in the responder chain.
        newBookItem.action = #selector(LibraryCoordinator.newBook(_:))
        return newBookItem
    }
}
