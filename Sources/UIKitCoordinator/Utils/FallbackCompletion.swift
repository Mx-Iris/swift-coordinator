#if canImport(UIKit)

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
package final class FallbackCompletion {
    private var completion: PresentationHandler?
    private let releaseHandler: PresentationHandler?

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
        pendingCompletion?()
    }

    deinit {
        guard let completion else { return }
        // Main-actor closures can be sent anywhere. The compiler only doubts it because
        // `PresentationHandler` comes from a module in the Swift 5 mode; once that module is in
        // the Swift 6 mode, it asks to remove the annotation.
        nonisolated(unsafe) let pendingHandler = releaseHandler ?? completion
        Task { @MainActor in
            pendingHandler()
        }
    }
}

#endif
