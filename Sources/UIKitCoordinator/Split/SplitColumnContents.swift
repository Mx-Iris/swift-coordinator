#if canImport(UIKit)

import UIKit
import CoordinatorSupport

///
/// The coordinators that transitions have put in a split view controller's columns. Each is
/// held as a child for as long as it is in its column.
///
/// Whether a view controller is on screen cannot answer that: one in a column that is hidden,
/// not laid out yet, or behind another when collapsed can have no parent and no window, but is
/// going to be shown again. Pruned, its coordinator would be gone by then.
///
@MainActor
final class SplitColumnContents: NSObject {
    private struct HeldCoordinator {
        weak var coordinator: CoordinatorNode?
        weak var parent: CoordinatorNode?
    }

    private var heldCoordinators: [UISplitViewController.Column: HeldCoordinator] = [:]

    /// Holds `presentable` if it is a coordinator, and releases what was in `column` before.
    /// Call it while a transition is adding `presentable` to the tree, so that it has a parent.
    func replace(_ column: UISplitViewController.Column, with presentable: (any ViewPresentable)?) {
        let previousCoordinator = heldCoordinators.removeValue(forKey: column)
        if let presentable, let coordinator = presentable as? CoordinatorNode, let parent = coordinator.parent {
            _ = parent.holdChildren(of: [presentable])
            heldCoordinators[column] = HeldCoordinator(coordinator: coordinator, parent: parent)
        }
        if let coordinator = previousCoordinator?.coordinator, let parent = previousCoordinator?.parent, coordinator.parent === parent {
            parent.releaseChildren([coordinator])
        }
    }

    /// Like `replace(_:with:)` for all columns, in the order of
    /// `UISplitViewController.viewControllers`.
    func replaceAll(with presentables: [any ViewPresentable]) {
        replace(.primary, with: presentables.first)
        replace(.supplementary, with: presentables.count > 2 ? presentables[1] : nil)
        replace(.secondary, with: presentables.count > 1 ? presentables.last : nil)
    }
}

extension UISplitViewController {
    nonisolated(unsafe) private static var columnContentsAssociationKey: UInt8 = 0

    var columnContents: SplitColumnContents {
        if let columnContents = objc_getAssociatedObject(self, &Self.columnContentsAssociationKey) as? SplitColumnContents {
            return columnContents
        }
        let columnContents = SplitColumnContents()
        objc_setAssociatedObject(self, &Self.columnContentsAssociationKey, columnContents, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return columnContents
    }
}

#endif
