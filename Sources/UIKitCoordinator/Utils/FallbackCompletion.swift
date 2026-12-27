#if canImport(UIKit)

package import Foundation
import SwiftCoordinator

///
/// A completion handler that also finishes when the system releases it without calling it.
///
/// UIKit drops the completion handler of a change it ignores or refuses, which would stall the
/// transition waiting for it. `UIPageViewController` ignores an animated change while the user
/// drags a page, while the previous one is still running in the other direction, during a
/// rotation, and to the page already shown. `UIViewController` refuses to present outside a
/// window and while it is already presenting.
///
/// Capture this object in the handler given to the system, and nowhere else, and call
/// `fulfill()` there. When the system releases the handler unused, the wrapped one runs on a
/// later turn of the main actor. One of them runs, once, in any case.
///
/// A system that neither calls nor releases the handler is outside of that. Where it cannot be
/// ruled out, set a limit with `expire(after:handler:)`.
///
package final class FallbackCompletion {
    private var completion: PresentationHandler?
    private let releaseHandler: PresentationHandler?
    private var expirationHandler: PresentationHandler?

    ///
    /// - Parameters:
    ///   - completion: Called by `fulfill()`.
    ///   - releaseHandler: Called instead when the object is released unfulfilled. `nil` calls
    ///     `completion` then too.
    ///
    package init(_ completion: @escaping PresentationHandler, whenReleased releaseHandler: PresentationHandler? = nil) {
        self.completion = completion
        self.releaseHandler = releaseHandler
    }

    @MainActor
    package func fulfill() {
        let pendingCompletion = completion
        completion = nil
        expirationHandler = nil
        pendingCompletion?()
    }

    ///
    /// Calls `expirationHandler` instead of the wrapped completion once `timeLimit` has passed,
    /// unless the object has been fulfilled or released by then.
    ///
    /// Waiting for that references the object only weakly, so that it does not keep the system's
    /// release from being noticed, and what the handlers capture is released with the object.
    ///
    @MainActor
    package func expire(after timeLimit: TimeInterval, handler expirationHandler: @escaping PresentationHandler) {
        guard completion != nil else { return }
        self.expirationHandler = expirationHandler
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(timeLimit * 1_000_000_000))
            self?.callExpirationHandler()
        }
    }

    @MainActor
    private func callExpirationHandler() {
        guard let pendingHandler = expirationHandler else { return }
        completion = nil
        expirationHandler = nil
        pendingHandler()
    }

    deinit {
        guard let completion else { return }
        let pendingHandler = releaseHandler ?? completion
        Task { @MainActor in
            pendingHandler()
        }
    }
}

#endif
