import AppKit

@main @MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// The parent of every scene coordinator, for as long as the app runs.
    private let appCoordinator = ExampleAppCoordinator(initialRoute: nil)

    static func main() {
        let application = NSApplication.shared
        let appDelegate = AppDelegate()
        application.delegate = appDelegate
        application.mainMenu = .makeMainMenu()
        // The application does not retain its delegate.
        withExtendedLifetime(appDelegate) {
            application.run()
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        appCoordinator.trigger(.newWindow)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows {
            appCoordinator.trigger(.newWindow)
        }
        return true
    }

    func applicationSupportsSecureRestorableState(_ application: NSApplication) -> Bool {
        true
    }
}
