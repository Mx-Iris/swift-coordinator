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
    private var holds: [UISplitViewController.Column: ChildHold] = [:]

    /// Holds `presentable` if it is a coordinator, and ends the hold on what was in `column`
    /// before.
    func replace(_ column: UISplitViewController.Column, with presentable: (any ViewPresentable)?) {
        replace([column: presentable])
    }

    /// Like `replace(_:with:)` for all columns, in the order of
    /// `UISplitViewController.viewControllers`.
    func replaceAll(with presentables: [any ViewPresentable]) {
        replace([
            .primary: presentables.first,
            .supplementary: presentables.count > 2 ? presentables[1] : nil,
            .secondary: presentables.count > 1 ? presentables.last : nil,
        ])
    }

    /// Follows a change UIKit has made by itself, for `show(_:sender:)` or
    /// `showDetailViewController(_:sender:)`: replaces what was in the column where `presentable`
    /// is now, if it is in one.
    func update(with presentable: any ViewPresentable, shownIn splitViewController: UISplitViewController) {
        guard let column = splitViewController.column(showing: presentable.viewController) else { return }
        replace(column, with: presentable)
    }

    private func replace(_ presentables: [UISplitViewController.Column: (any ViewPresentable)?]) {
        let previousHolds = presentables.keys.compactMap { holds.removeValue(forKey: $0) }
        for (column, presentable) in presentables {
            guard let coordinator = presentable as? CoordinatorNode else { continue }
            holds[column] = ChildHold(on: [coordinator])
        }
        // Last, because a coordinator can have moved to another column, or stayed in its own.
        for previousHold in previousHolds {
            previousHold.end()
        }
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

    /// The column that `viewController` has been put in, whether or not it is visible.
    func column(showing viewController: UIViewController) -> Column? {
        // UIKit raises an exception for columns in the other styles.
        if style == .doubleColumn || style == .tripleColumn {
            let columns: [Column] = style == .tripleColumn ? [.primary, .supplementary, .secondary, .compact] : [.primary, .secondary, .compact]
            return columns.first { self.viewController(for: $0) === viewController }
        }
        if viewControllers.first === viewController { return .primary }
        if viewControllers.last === viewController { return .secondary }
        // Collapsed, the detail is on the stack of the primary view controller, and becomes the
        // secondary one when the split view controller expands.
        let primaryNavigationController = viewControllers.first as? UINavigationController
        return primaryNavigationController?.viewControllers.contains(viewController) == true ? .secondary : nil
    }
}

#endif
