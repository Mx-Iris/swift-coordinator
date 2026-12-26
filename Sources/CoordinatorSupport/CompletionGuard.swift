import Foundation
import OSLog
package import SwiftCoordinator

///
/// Wraps a transition completion handler and enforces the invariant that every
/// transition closure calls its completion exactly once on every path.
///
/// `fulfill()` forwards to the wrapped completion on the first call and reports a
/// violation on subsequent calls. If the guard is released without `fulfill()` ever
/// being called, the transition dropped its completion and `deinit` reports a
/// violation as well. A dropped completion silently stalls `.multiple` chains, so
/// surfacing it loudly is preferable to debugging a frozen navigation flow.
///
package final class CompletionGuard {
    package enum Violation: Equatable, Sendable, CustomStringConvertible {
        case calledMoreThanOnce
        case droppedWithoutCalling

        package var description: String {
            switch self {
            case .calledMoreThanOnce: return "completion called more than once"
            case .droppedWithoutCalling: return "completion dropped without being called"
            }
        }
    }

    ///
    /// Reports completion violations. Replaceable for testing.
    ///
    /// A guard released off the main thread cannot read this main-actor state from its
    /// `deinit`, so it reports through the default handler even when a test has replaced it.
    ///
    @MainActor
    package static var violationHandler: @MainActor (Violation, String) -> Void = { violation, transitionDescription in
        report(violation, in: transitionDescription)
    }

    /// Fails loudly in debug builds and logs a fault otherwise. Callable from any thread.
    private static func report(_ violation: Violation, in transitionDescription: String) {
        #if DEBUG
        assertionFailure("Transition completion violation (\(violation)) in \(transitionDescription)")
        #else
        logger.fault("Transition completion violation (\(String(describing: violation), privacy: .public)) in \(transitionDescription, privacy: .public)")
        #endif
    }

    private var completion: PresentationHandler?
    private var wasFulfilled = false
    private let transitionDescription: String

    package init(completion: PresentationHandler?, transitionDescription: String) {
        self.completion = completion
        self.transitionDescription = transitionDescription
    }

    @MainActor
    package func fulfill() {
        guard !wasFulfilled else {
            Self.violationHandler(.calledMoreThanOnce, transitionDescription)
            return
        }
        wasFulfilled = true
        let pendingCompletion = completion
        completion = nil
        pendingCompletion?()
    }

    deinit {
        guard !wasFulfilled else { return }
        // A completion can be dropped on any thread, and the report must not wait for the
        // main actor: the stack at this point shows who dropped it.
        guard Thread.isMainThread else {
            Self.report(.droppedWithoutCalling, in: transitionDescription)
            return
        }
        MainActor.assumeIsolated { [transitionDescription] in
            Self.violationHandler(.droppedWithoutCalling, transitionDescription)
        }
    }
}
