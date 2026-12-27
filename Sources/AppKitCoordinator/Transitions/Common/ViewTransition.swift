#if canImport(AppKit) && !targetEnvironment(macCatalyst)

public import AppKit

/// The transitions of a `ViewCoordinator` whose view controller needs none of its own.
public typealias BasicViewTransition = Transition<NSViewController>

/// The transitions of a `ViewCoordinator` for a split view controller.
public typealias SplitTransition = Transition<NSSplitViewController>

/// The transitions of a `ViewCoordinator` for a tab view controller.
public typealias TabTransition = Transition<NSTabViewController>

#endif
