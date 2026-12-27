#if canImport(AppKit) && !targetEnvironment(macCatalyst)

import AppKit

@MainActor
public protocol TransitionProtocol {
    associatedtype WindowController
    associatedtype ViewController

    /// What the transition shows to the user. Coordinators among them become children
    /// of the coordinator performing the transition, unless they have a parent already.
    /// Only the scene coordinator whose window gets one as its content takes it over from that.
    var presentables: [any Presentable] { get }

    func perform(on windowController: WindowController?, in viewController: ViewController?, with options: TransitionOptions, completion: PresentationHandler?)
    static func multiple(_ transitions: [Self]) -> Self
}

extension TransitionProtocol {

    ///
    /// Creates a compound transition by chaining multiple transitions together.
    ///
    /// - Parameter transitions:
    ///     The transitions to be chained to form a combined transition.
    ///
    public static func multiple(_ transitions: Self...) -> Self {
        return multiple(transitions)
    }

}

#endif
