#if canImport(AppKit) && !targetEnvironment(macCatalyst)

public import AppKit

/// The transitions of a `SceneCoordinator`. One with a window controller class of its own uses
/// `Transition` with that class.
public typealias SceneTransition = Transition<NSWindowController>

#endif
