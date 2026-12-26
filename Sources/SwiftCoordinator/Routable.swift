///
/// This is the protocol your `route` types need to conform to.
///
/// Routes should be plain values (typically enums); `Sendable` makes that contract
/// explicit so routes can cross concurrency domains, e.g. reactive trigger bindings.
/// The protocol is deliberately not isolated to the main actor: isolation here would
/// also bind a route's `Equatable` and `Codable` implementations to the main thread.
///
public protocol Routable: Sendable {}
