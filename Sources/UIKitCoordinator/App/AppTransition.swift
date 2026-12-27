#if canImport(UIKit)

public import UIKit
import OSLog
import SwiftCoordinator
import CoordinatorSupport

/// Transitions performed on the application.
public typealias AppTransition = Transition<UIApplication>

extension Transition.Context where Target: UIApplication {
    /// The application the transition is performed on.
    public var application: Target { target }
}

// Each of these completes once the system has dealt with the request, see `SceneRequest`. None
// names a scene among its presentables: the coordinator of a new one does not exist yet, and
// activating or closing a scene neither moves its coordinator to another parent nor has to keep
// it from being pruned.

extension Transition where Target: UIApplication {
    ///
    /// Asks the system to open a new scene.
    ///
    /// What it shows is up to its scene delegate, which finds `userActivity` among the
    /// `userActivities` of the connection options and creates the scene's `SceneCoordinator`.
    ///
    /// The transition completes once the system has dealt with the request, which is after the new
    /// scene has connected. Where the application cannot have another scene, for example on an
    /// iPhone, this logs a warning and completes.
    ///
    /// - Parameters:
    ///   - userActivity: Tells the scene delegate what to show.
    ///   - role: The role of the new scene. Before iOS 17 and tvOS 17 the system has no way to ask
    ///     for one: anything but `.windowApplication` opens nothing there, logs a warning and
    ///     completes.
    ///   - options: Tells the system, for example, which scene the request comes from.
    ///
    public static func openScene(
        userActivity: NSUserActivity? = nil,
        role: UISceneSession.Role = .windowApplication,
        options: UIScene.ActivationRequestOptions? = nil
    ) -> Self {
        Self { context, completion in
            if #available(iOS 17, tvOS 17, *) {
                let activationRequest = UISceneSessionActivationRequest(role: role, userActivity: userActivity, options: options)
                SceneRequest.perform("open a scene", completion: completion) { errorHandler in
                    context.application.activateSceneSession(for: activationRequest, errorHandler: errorHandler)
                }
            } else {
                guard role == .windowApplication else {
                    logger.warning("Couldn't open a scene with the role \(role.rawValue, privacy: .public): this version of the system only opens application windows on request.")
                    completion()
                    return
                }
                SceneRequest.perform("open a scene", completion: completion) { errorHandler in
                    context.application.requestSceneSessionActivation(nil, userActivity: userActivity, options: options, errorHandler: errorHandler)
                }
            }
        }
    }

    ///
    /// Asks the system to bring a scene to the front.
    ///
    /// Neither adds the scene's coordinator to the performing one, nor calls its
    /// `presented(from:)`. The transition completes once the system has dealt with the request.
    /// Where scenes cannot be activated, for example on an iPhone, this logs a warning and
    /// completes. So does activating the scene of a coordinator after that has disconnected.
    ///
    /// - Parameter presentable: The scene, or its coordinator.
    ///
    public static func activateScene(_ presentable: any ScenePresentable) -> Self {
        Self { context, completion in
            guard let sceneSession = presentable.windowScene?.session else {
                logger.warning("Couldn't activate the scene of \(String(describing: presentable), privacy: .public): it has disconnected.")
                completion()
                return
            }
            SceneRequest.perform("activate a scene", completion: completion) { errorHandler in
                if #available(iOS 17, tvOS 17, *) {
                    context.application.activateSceneSession(for: UISceneSessionActivationRequest(session: sceneSession), errorHandler: errorHandler)
                } else {
                    context.application.requestSceneSessionActivation(sceneSession, userActivity: nil, options: nil, errorHandler: errorHandler)
                }
            }
        }
    }

    ///
    /// Asks the system to close a scene for good, together with its session. The same as
    /// `SceneTransition.close()` on that scene, and leaves the others as they are.
    ///
    /// The transition completes once the system has dealt with the request. The scene disconnects
    /// after that, on an iPad about a second later, and its `SceneCoordinator` leaves its parent
    /// then. iPadOS can keep a scene that is in the background connected for much longer; activate
    /// it first to have it closed at once. Where scenes cannot be closed, for example on an iPhone,
    /// this logs a warning and completes.
    ///
    /// So does closing the scene of a coordinator after that has disconnected. When the user has
    /// not closed it, its session stays among the application's `openSessions`.
    ///
    /// - Parameter presentable: The scene, or its coordinator.
    ///
    public static func closeScene(_ presentable: any ScenePresentable) -> Self {
        Self { context, completion in
            guard let windowScene = presentable.windowScene else {
                logger.warning("Couldn't close the scene of \(String(describing: presentable), privacy: .public): it has disconnected.")
                completion()
                return
            }
            SceneRequest.close(windowScene, in: context.application, completion: completion)
        }
    }
}

#endif
