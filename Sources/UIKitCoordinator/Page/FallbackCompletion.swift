#if canImport(UIKit)

import SwiftCoordinator

///
/// A completion handler that also runs when the system releases it without calling it.
///
/// `UIPageViewController` drops the completion handler of a change it ignores, which would
/// stall the transition waiting for it. It ignores an animated change while the user drags a
/// page, while the previous one is still running in the other direction, during a rotation,
/// and to the page already shown.
///
/// Capture this object in the handler given to the system, and call `fulfill()` there. When
/// the system releases the handler unused, the wrapped one runs on a later turn of the main
/// actor. It runs once in any case.
///
package final class FallbackCompletion {
    private var completion: PresentationHandler?

    package init(_ completion: @escaping PresentationHandler) {
        self.completion = completion
    }

    @MainActor
    package func fulfill() {
        let pendingCompletion = completion
        completion = nil
        pendingCompletion?()
    }

    deinit {
        guard let completion else { return }
        Task { @MainActor in
            completion()
        }
    }
}

#endif
