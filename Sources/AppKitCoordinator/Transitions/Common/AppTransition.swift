#if canImport(AppKit) && !targetEnvironment(macCatalyst)

public import AppKit

/// The transitions of an `AppCoordinator`.
public typealias AppTransition = Transition<NSApplication>

#endif
