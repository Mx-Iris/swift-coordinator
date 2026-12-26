#if canImport(AppKit) && !targetEnvironment(macCatalyst)

import Foundation

///
/// Observes a notification from any sender for as long as this object lives.
///
/// The observer token is not `Sendable`, so the `deinit` of a main-actor class, which is
/// not isolated, cannot read it to stop observing. This class is not isolated either, so
/// its own `deinit` can. An owner stops observing by releasing it.
///
final class NotificationObservation {
    private let observerToken: any NSObjectProtocol

    /// Calls `handler` on the thread that posts the notification.
    init(of notificationName: Notification.Name, handler: @escaping @Sendable (Notification) -> Void) {
        observerToken = NotificationCenter.default.addObserver(forName: notificationName, object: nil, queue: nil, using: handler)
    }

    deinit {
        NotificationCenter.default.removeObserver(observerToken)
    }
}

#endif
