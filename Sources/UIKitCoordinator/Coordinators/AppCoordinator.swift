#if canImport(UIKit)

import UIKit
import SwiftCoordinator
import CoordinatorSupport

///
/// A coordinator for the whole application, the parent of its `SceneCoordinator`s. Its
/// transitions open, activate and close scenes.
///
/// Create one for each application, and let the application delegate retain it. It cannot create
/// a `SceneCoordinator` itself, because only the system creates scenes. Its transitions ask for a
/// scene, and the scene delegate creates the coordinator once the scene connects, and adds it:
///
/// ```swift
/// let sceneCoordinator = LibrarySceneCoordinator(windowScene: windowScene, initialRoute: .library)
/// appCoordinator.addChild(sceneCoordinator)
/// ```
///
/// From then on this coordinator retains it, until its scene disconnects.
///
/// Not available in app extensions, which have no application object.
///
@available(iOSApplicationExtension, unavailable)
@available(macCatalystApplicationExtension, unavailable)
@available(tvOSApplicationExtension, unavailable)
@available(visionOSApplicationExtension, unavailable)
@MainActor
open class AppCoordinator<Route: Routable>: Coordinator<Route, AppTransition> {
    ///
    /// Creates a coordinator and triggers `initialRoute`, without animation, before the
    /// initializer returns.
    ///
    /// - Parameter initialRoute:
    ///     The route to trigger. Usually `nil`: when the application delegate creates the
    ///     coordinator no scene has connected yet, and the system opens the first one by itself.
    ///
    public init(initialRoute: Route? = nil) {
        super.init()
        performInitialRoute(initialRoute)
    }

    override var transitionTarget: UIApplication {
        UIApplication.shared
    }
}

#endif
