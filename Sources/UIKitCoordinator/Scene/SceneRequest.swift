#if canImport(UIKit)

import UIKit
import OSLog
import SwiftCoordinator

///
/// Asks the system to open, activate or close a scene, and finds out when it has dealt with that.
///
/// UIKit reports only errors. It says nothing when a request succeeds, but releases the error
/// handler either way once it is done with the request: after a new scene has connected, and
/// shortly before a scene that is closed disconnects. So the end of a request is an error or the
/// release of the handler, whichever comes first.
///
@MainActor
package enum SceneRequest {
    ///
    /// Makes a request and calls `completion` once the system has dealt with it. A failure logs
    /// a warning and completes too, because it is common: a device without support for several
    /// windows refuses every request.
    ///
    /// - Parameters:
    ///   - description: What is requested, for the log. Reads after "Couldn't".
    ///   - completion: Called once, before this method returns when the system refuses at once.
    ///   - request: Makes the request, with the error handler it is given.
    ///
    package static func perform(
        _ description: String,
        completion: @escaping PresentationHandler,
        request: (_ errorHandler: @escaping @MainActor (any Error) -> Void) -> Void
    ) {
        let requestCompletion = FallbackCompletion(completion)
        request { error in
            logger.warning("Couldn't \(description, privacy: .public): \(String(describing: error), privacy: .public)")
            requestCompletion.fulfill()
        }
    }

    /// Asks the system to close `windowScene` for good, together with its session.
    static func close(_ windowScene: UIWindowScene, in application: UIApplication, completion: @escaping PresentationHandler) {
        perform("close a scene", completion: completion) { errorHandler in
            application.requestSceneSessionDestruction(windowScene.session, options: nil, errorHandler: errorHandler)
        }
    }
}

#endif
