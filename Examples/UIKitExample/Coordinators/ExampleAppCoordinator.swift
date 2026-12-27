import UIKit
import UIKitCoordinator

/// Opens windows, and changes what all of them show at once.
final class ExampleAppCoordinator: AppCoordinator<AppRoute> {
    let session = Session()

    /// The windows on screen. A scene coordinator leaves its parent when its scene disconnects.
    private var sceneCoordinators: [MainSceneCoordinator] {
        children.compactMap { $0 as? MainSceneCoordinator }
    }

    override func prepareTransition(for route: AppRoute) -> AppTransition {
        switch route {
        case .newWindow:
            .openScene()
        case .bookWindow(let book):
            // The scene delegate finds the activity in the connection options of the new scene.
            .openScene(userActivity: BookActivity.make(for: book))
        case .signIn:
            showInEveryWindow(.library, isSignedIn: true)
        case .signOut:
            showInEveryWindow(.welcome, isSignedIn: false)
        }
    }

    private func showInEveryWindow(_ route: SceneRoute, isSignedIn: Bool) -> AppTransition {
        .multiple(
            .perform { [session] in session.isSignedIn = isSignedIn },
            .multiple(sceneCoordinators.map { .trigger(route, on: $0) })
        )
    }

    func addSceneCoordinator(for windowScene: UIWindowScene, userActivities: Set<NSUserActivity>) -> MainSceneCoordinator {
        let book = BookActivity.bookIdentifier(in: userActivities).flatMap(session.book(withIdentifier:))
        let initialRoute: SceneRoute = book.map { .book($0) } ?? (session.isSignedIn ? .library : .welcome)
        let sceneCoordinator = MainSceneCoordinator(
            windowScene: windowScene,
            session: session,
            appRouter: self,
            initialRoute: initialRoute
        )
        addChild(sceneCoordinator)
        return sceneCoordinator
    }
}

/// Tells a new scene which book to show.
private enum BookActivity {
    static let activityType = "com.mxiris.swift-coordinator.UIKitExample.book"
    static let identifierKey = "identifier"

    static func make(for book: Book) -> NSUserActivity {
        let activity = NSUserActivity(activityType: activityType)
        activity.title = book.title
        activity.userInfo = [identifierKey: book.id]
        return activity
    }

    static func bookIdentifier(in activities: Set<NSUserActivity>) -> Book.ID? {
        activities.first { $0.activityType == activityType }?.userInfo?[identifierKey] as? Book.ID
    }
}
