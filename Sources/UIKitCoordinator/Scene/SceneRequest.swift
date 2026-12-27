#if canImport(UIKit)

package import Foundation
import UIKit
import OSLog
import SwiftCoordinator

///
/// Asks the system to open, activate or close a scene, and finds out when it has dealt with that.
///
/// UIKit reports only errors. It says nothing when a request succeeds, but releases the error
/// handler either way once it is done with the request: after a new scene has connected, and
/// before a scene that is closed disconnects. So the end of a request is an error or the release
/// of the handler, whichever comes first.
///
/// That UIKit releases it is not documented, only observed: in iOS 26.5 and 27.2 and in Mac
/// Catalyst 27.2. In case another version keeps it, a request also ends after a time limit.
///
@MainActor
package enum SceneRequest {
    /// How long to wait for the system, in seconds. Opening or closing a scene takes about one at
    /// most.
    package static let defaultTimeLimit: TimeInterval = 10

    ///
    /// Makes a request and calls `completion` once the system has dealt with it. A failure logs
    /// a warning and completes too, because it is common: a device without support for several
    /// windows refuses every request.
    ///
    /// - Parameters:
    ///   - description: What is requested, for the log. Reads after "Couldn't".
    ///   - timeLimit: How many seconds after the request to complete anyway, with a warning, when
    ///     the system has neither reported an error nor released the handler.
    ///   - completion: Called once, before this method returns when the system refuses at once.
    ///   - request: Makes the request, with the error handler it is given.
    ///
    package static func perform(
        _ description: String,
        timeLimit: TimeInterval = defaultTimeLimit,
        completion: @escaping PresentationHandler,
        request: (_ errorHandler: @escaping @MainActor (any Error) -> Void) -> Void
    ) {
        let requestCompletion = FallbackCompletion(completion)
        // Does not reference it strongly, so the error handler stays the only one that does.
        requestCompletion.expire(after: timeLimit) {
            logger.warning("The system hasn't reported the end of a request, which was to \(description, privacy: .public). Completing without waiting for it any longer.")
            completion()
        }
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
