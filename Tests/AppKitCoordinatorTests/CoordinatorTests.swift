#if canImport(AppKit) && !targetEnvironment(macCatalyst)

import XCTest
import AppKit
import AppKitCoordinator

@MainActor
final class CoordinatorTests: XCTestCase {
    // MARK: Child lifecycle

    func testChildrenArePrunedAfterTransitionCompletes() {
        let parentRootViewController = TestViewController()
        let parentCoordinator = TestViewCoordinator(rootViewController: parentRootViewController)
        let childCoordinator = TestViewCoordinator()
        parentRootViewController.addChild(childCoordinator.rootViewController)

        let embedTransition = BasicViewTransition(presentables: [childCoordinator]) { _, completion in
            completion()
        }
        parentCoordinator.performTransition(embedTransition)
        XCTAssertEqual(parentCoordinator.children.count, 1)

        childCoordinator.rootViewController.removeFromParent()
        parentCoordinator.performTransition(.none())
        XCTAssertTrue(parentCoordinator.children.isEmpty)
    }

    func testChildInHierarchyIsNotPruned() {
        let parentRootViewController = TestViewController()
        let parentCoordinator = TestViewCoordinator(rootViewController: parentRootViewController)
        let childCoordinator = TestViewCoordinator()
        parentRootViewController.addChild(childCoordinator.rootViewController)
        parentCoordinator.addChild(childCoordinator)

        parentCoordinator.performTransition(.none())

        XCTAssertEqual(parentCoordinator.children.count, 1)
        XCTAssertTrue(parentCoordinator.children.first === childCoordinator)
    }

    func testRemoveChildUsesIdentity() {
        let parentCoordinator = TestViewCoordinator()
        let firstChild = TestViewCoordinator()
        let secondChild = TestViewCoordinator()
        parentCoordinator.addChild(firstChild)
        parentCoordinator.addChild(secondChild)

        parentCoordinator.removeChild(secondChild)

        XCTAssertEqual(parentCoordinator.children.count, 1)
        XCTAssertTrue(parentCoordinator.children.first === firstChild)
    }

    func testAddingTheSameChildMoreThanOnceIsIdempotent() {
        let parentCoordinator = TestViewCoordinator()
        let childCoordinator = TestViewCoordinator()

        parentCoordinator.addChild(childCoordinator)
        parentCoordinator.addChild(childCoordinator)

        XCTAssertEqual(parentCoordinator.children.count, 1)
        XCTAssertTrue(parentCoordinator.children.first === childCoordinator)
    }

    func testAddChildMakesTheParentTheChildsParent() {
        let parentCoordinator = TestViewCoordinator()
        let childCoordinator = TestViewCoordinator()

        parentCoordinator.addChild(childCoordinator)

        XCTAssertTrue(childCoordinator.parent === parentCoordinator)
    }

    func testRemoveChildClearsTheChildsParentAndItsSubtree() {
        let parentCoordinator = TestViewCoordinator()
        let childCoordinator = TestViewCoordinator()
        let grandchildCoordinator = TestViewCoordinator()
        parentCoordinator.addChild(childCoordinator)
        childCoordinator.addChild(grandchildCoordinator)

        parentCoordinator.removeChild(childCoordinator)

        XCTAssertNil(childCoordinator.parent)
        XCTAssertTrue(childCoordinator.children.isEmpty)
        XCTAssertNil(grandchildCoordinator.parent)
    }

    /// `Coordinating` requires a `CoordinatorNode` superclass; existentials constrained
    /// by its primary associated types must keep working and expose the tree.
    func testConstrainedCoordinatingExistentialExposesTheTree() {
        let parentCoordinator = TestViewCoordinator()
        let childCoordinator: any Coordinating<TestRoute, BasicViewTransition> = TestViewCoordinator()

        parentCoordinator.addChild(childCoordinator)

        XCTAssertTrue(childCoordinator.parent === parentCoordinator)
        XCTAssertTrue(parentCoordinator.children.first === childCoordinator)
    }

    func testViewCoordinatorIsRemovableOnceItsRootViewControllerLeavesTheHierarchy() {
        let parentRootViewController = TestViewController()
        let childCoordinator = TestViewCoordinator()
        parentRootViewController.addChild(childCoordinator.rootViewController)
        XCTAssertFalse(childCoordinator.isRemovableFromParent)

        childCoordinator.rootViewController.removeFromParent()

        XCTAssertTrue(childCoordinator.isRemovableFromParent)
    }

    func testSceneCoordinatorWhoseWindowWasNeverLoadedIsRemovableWithoutLoadingIt() {
        let windowController = LoadRecordingWindowController(window: nil)
        let sceneCoordinator = TestSceneCoordinator(windowController: windowController)

        XCTAssertTrue(sceneCoordinator.isRemovableFromParent)
        XCTAssertEqual(windowController.loadCount, 0)
        XCTAssertNotNil(windowController.window)
        XCTAssertEqual(windowController.loadCount, 1, "The window controller has to notice when its window is loaded.")
    }

    /// A window that was never loaded shows no popover and is in no tab group.
    func testCleaningUpInAWindowThatWasNeverLoadedDoesNotLoadIt() {
        let windowController = LoadRecordingWindowController(window: nil)
        let sceneCoordinator = TestSceneCoordinator(windowController: windowController)
        for transition in [SceneTransition.closePopoverInContextWindow(), .removeFromTabGroup()] {
            var completionCount = 0
            sceneCoordinator.performTransition(transition) { completionCount += 1 }
            XCTAssertEqual(completionCount, 1)
        }
        XCTAssertEqual(windowController.loadCount, 0)
    }

    func testChildThatOverridesRemovabilityIsKeptAfterTheParentsTransition() {
        let parentCoordinator = TestViewCoordinator()
        let keptCoordinator = KeptViewCoordinator()
        parentCoordinator.addChild(keptCoordinator)

        parentCoordinator.performTransition(.none())

        XCTAssertTrue(parentCoordinator.children.first === keptCoordinator)
    }

    func testPruningDoesNotForceLoadView() {
        let parentCoordinator = TestViewCoordinator()
        let childCoordinator = TestViewCoordinator()
        parentCoordinator.addChild(childCoordinator)

        parentCoordinator.performTransition(.none())

        XCTAssertTrue(parentCoordinator.children.isEmpty)
        XCTAssertFalse(childCoordinator.rootViewController.isViewLoaded)
    }

    // MARK: Children of a transition in progress

    /// While a transition is in progress, the coordinators it has yet to show are off
    /// screen, so another route's pruning must leave them alone.
    func testAnotherRouteFinishingKeepsTheChildATransitionInProgressIsAboutToShow() {
        let parentCoordinator = TestViewCoordinator()
        let childCoordinator = TestViewCoordinator()
        let driver = ManualTransitionDriver()
        parentCoordinator.performTransition(driver.makeTransition(presenting: [childCoordinator]))

        parentCoordinator.trigger(.next)

        XCTAssertTrue(parentCoordinator.children.first === childCoordinator)
        XCTAssertTrue(childCoordinator.parent === parentCoordinator)

        // The transition ended without showing the child, so nothing keeps it now.
        driver.finish()
        XCTAssertTrue(parentCoordinator.children.isEmpty)
        XCTAssertNil(childCoordinator.parent)
    }

    func testSceneCoordinatorKeepsTheChildATransitionInProgressIsAboutToShow() {
        let parentCoordinator = TestSceneCoordinator()
        let childCoordinator = TestViewCoordinator()
        let driver = ManualTransitionDriver()
        parentCoordinator.performTransition(driver.makeTransition(presenting: [childCoordinator]))

        parentCoordinator.trigger(.next)
        XCTAssertTrue(parentCoordinator.children.first === childCoordinator)

        driver.finish()
        XCTAssertTrue(parentCoordinator.children.isEmpty)
    }

    func testAppCoordinatorKeepsTheChildATransitionInProgressIsAboutToShow() {
        let originalNextResponder = NSApplication.shared.nextResponder
        defer { NSApplication.shared.nextResponder = originalNextResponder }
        let parentCoordinator = TestAppCoordinator(initialRoute: nil)
        let childCoordinator = TestSceneCoordinator()
        let driver = ManualTransitionDriver()
        parentCoordinator.performTransition(driver.makeTransition(presenting: [childCoordinator]))

        parentCoordinator.trigger(.next)
        XCTAssertTrue(parentCoordinator.children.first === childCoordinator)

        driver.finish()
        XCTAssertTrue(parentCoordinator.children.isEmpty)
    }

    func testChildInTwoTransitionsIsPrunedOnlyAfterBothComplete() {
        let parentCoordinator = TestViewCoordinator()
        let childCoordinator = TestViewCoordinator()
        let firstDriver = ManualTransitionDriver()
        let secondDriver = ManualTransitionDriver()
        parentCoordinator.performTransition(firstDriver.makeTransition(presenting: [childCoordinator]))
        parentCoordinator.performTransition(secondDriver.makeTransition(presenting: [childCoordinator]))
        XCTAssertEqual(parentCoordinator.children.count, 1)

        firstDriver.finish()
        XCTAssertTrue(parentCoordinator.children.first === childCoordinator)

        secondDriver.finish()
        XCTAssertTrue(parentCoordinator.children.isEmpty)
    }

    func testRemovingAChildDuringATransitionTakesEffectImmediately() {
        let parentCoordinator = TestViewCoordinator()
        let childCoordinator = TestViewCoordinator()
        let driver = ManualTransitionDriver()
        parentCoordinator.performTransition(driver.makeTransition(presenting: [childCoordinator]))

        parentCoordinator.removeChild(childCoordinator)
        XCTAssertTrue(parentCoordinator.children.isEmpty)
        XCTAssertNil(childCoordinator.parent)

        // The transition still releases the child it held; that must do nothing.
        driver.finish()
        XCTAssertTrue(parentCoordinator.children.isEmpty)
    }

    /// Removing a child ends its holds, so adding it back starts over: it is pruned like
    /// any other child although the transition that once held it is still in progress.
    func testChildAddedBackAfterRemovalIsNoLongerHeld() {
        let parentCoordinator = TestViewCoordinator()
        let childCoordinator = TestViewCoordinator()
        let driver = ManualTransitionDriver()
        parentCoordinator.performTransition(driver.makeTransition(presenting: [childCoordinator]))
        parentCoordinator.removeAllChildren()
        parentCoordinator.addChild(childCoordinator)

        parentCoordinator.performTransition(.none())

        XCTAssertTrue(parentCoordinator.children.isEmpty)
        driver.finish()
    }

    /// The first transition must not end the hold of the second one, which began after the
    /// child had been removed and is still about to show it.
    func testTransitionEndingAfterARemovalKeepsTheHoldOfALaterTransition() {
        let parentCoordinator = TestViewCoordinator()
        let childCoordinator = TestViewCoordinator()
        let firstDriver = ManualTransitionDriver()
        let secondDriver = ManualTransitionDriver()
        parentCoordinator.performTransition(firstDriver.makeTransition(presenting: [childCoordinator]))
        parentCoordinator.removeChild(childCoordinator)
        parentCoordinator.performTransition(secondDriver.makeTransition(presenting: [childCoordinator]))

        firstDriver.finish()
        XCTAssertTrue(parentCoordinator.children.first === childCoordinator)

        secondDriver.finish()
        XCTAssertTrue(parentCoordinator.children.isEmpty)
    }

    func testTransitionThatDropsItsCompletionDoesNotHoldItsChildForever() {
        let originalHandler = CompletionGuard.violationHandler
        defer { CompletionGuard.violationHandler = originalHandler }
        CompletionGuard.violationHandler = { _, _ in }
        let parentCoordinator = TestViewCoordinator()
        let childCoordinator = TestViewCoordinator()
        parentCoordinator.performTransition(BasicViewTransition(presentables: [childCoordinator]) { _, _ in })

        parentCoordinator.trigger(.next)

        XCTAssertTrue(parentCoordinator.children.isEmpty)
    }

    // MARK: One parent

    func testAddingACoordinatorMovesItFromItsPreviousParentWithItsSubtree() {
        let previousParentCoordinator = TestViewCoordinator()
        let newParentCoordinator = TestViewCoordinator()
        let childCoordinator = KeptViewCoordinator()
        let grandchildCoordinator = KeptViewCoordinator()
        previousParentCoordinator.addChild(childCoordinator)
        childCoordinator.addChild(grandchildCoordinator)

        newParentCoordinator.addChild(childCoordinator)

        XCTAssertTrue(previousParentCoordinator.children.isEmpty)
        XCTAssertTrue(newParentCoordinator.children.first === childCoordinator)
        previousParentCoordinator.removeAllChildren()
        XCTAssertTrue(childCoordinator.parent === newParentCoordinator)
        XCTAssertTrue(childCoordinator.children.first === grandchildCoordinator)
    }

    /// One flow hands over to another one beside it. Both belong to the same parent, and
    /// removing the first must not take the second one apart.
    func testRoutingToASiblingLeavesItWithItsParent() {
        let parentCoordinator = TestViewCoordinator()
        let siblingCoordinator = KeptViewCoordinator()
        let siblingsChildCoordinator = KeptViewCoordinator()
        let routingCoordinator = TestViewCoordinator { [unowned siblingCoordinator] _ in .route(.next, on: siblingCoordinator) }
        parentCoordinator.addChild(routingCoordinator)
        parentCoordinator.addChild(siblingCoordinator)
        siblingCoordinator.addChild(siblingsChildCoordinator)

        routingCoordinator.trigger(.next)
        XCTAssertTrue(routingCoordinator.children.isEmpty)
        XCTAssertTrue(siblingCoordinator.parent === parentCoordinator)

        parentCoordinator.removeChild(routingCoordinator)
        XCTAssertTrue(siblingCoordinator.parent === parentCoordinator)
        XCTAssertTrue(siblingCoordinator.children.first === siblingsChildCoordinator)
    }

    func testRoutingAddsWhatIsShownToTheOtherCoordinatorOnly() {
        let driver = ManualTransitionDriver()
        let shownCoordinator = KeptViewCoordinator()
        let shownCoordinatorsChild = KeptViewCoordinator()
        shownCoordinator.addChild(shownCoordinatorsChild)
        let routedCoordinator = TestViewCoordinator { _ in driver.makeTransition(presenting: [shownCoordinator]) }
        let coordinator = TestViewCoordinator()
        coordinator.rootViewController.addChild(routedCoordinator.rootViewController)

        coordinator.performTransition(.route(.next, on: routedCoordinator))
        XCTAssertEqual(coordinator.children.map(ObjectIdentifier.init), [ObjectIdentifier(routedCoordinator)])
        XCTAssertTrue(shownCoordinator.parent === routedCoordinator)

        driver.finish()
        XCTAssertTrue(shownCoordinator.parent === routedCoordinator)
        XCTAssertTrue(shownCoordinator.children.first === shownCoordinatorsChild)
    }

    /// A transition of another coordinator does not take the child over, but is about to show it,
    /// so the parent must not prune it until then.
    func testChildHeldByAnotherCoordinatorsTransitionIsPrunedByItsParentOnlyAfterwards() {
        let parentCoordinator = TestViewCoordinator()
        let childCoordinator = TestViewCoordinator()
        parentCoordinator.addChild(childCoordinator)
        let otherCoordinator = TestViewCoordinator()
        let driver = ManualTransitionDriver()
        otherCoordinator.performTransition(driver.makeTransition(presenting: [childCoordinator]))

        parentCoordinator.trigger(.next)
        XCTAssertTrue(parentCoordinator.children.first === childCoordinator)
        XCTAssertTrue(otherCoordinator.children.isEmpty)

        // It was not shown after all, and its parent may never perform another transition.
        driver.finish()
        XCTAssertTrue(parentCoordinator.children.isEmpty)
        XCTAssertNil(childCoordinator.parent)
    }

    func testChildrenAreReleasedAndPrunedBeforeTheCallersCompletion() {
        let parentCoordinator = TestViewCoordinator()
        let childCoordinator = TestViewCoordinator()
        let driver = ManualTransitionDriver()
        var childCountAtCompletion: Int?
        parentCoordinator.performTransition(driver.makeTransition(presenting: [childCoordinator])) {
            childCountAtCompletion = parentCoordinator.children.count
        }

        driver.finish()

        XCTAssertEqual(childCountAtCompletion, 0)
    }

    /// A scene detaches itself when its root window closes, but not while a transition
    /// is about to show it again; that transition's completion prunes it instead.
    func testClosingTheRootWindowKeepsASceneATransitionInProgressIsAboutToShow() {
        let parentCoordinator = TestViewCoordinator()
        let sceneCoordinator = TestSceneCoordinator()
        let driver = ManualTransitionDriver()
        parentCoordinator.performTransition(driver.makeTransition(presenting: [sceneCoordinator]))

        sceneCoordinator.rootWindowWillClose()
        // The check is deferred by one main-actor turn.
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        XCTAssertTrue(parentCoordinator.children.first === sceneCoordinator)

        driver.finish()
        XCTAssertTrue(parentCoordinator.children.isEmpty)
    }

    /// The parent is often the only owner of a coordinator, and may drop it during its own
    /// transition. The caller still has to hear that the transition has ended.
    func testCompletionArrivesWhenTheCoordinatorIsReleasedDuringItsTransition() {
        let driver = ManualTransitionDriver()
        var coordinator: TestViewCoordinator? = TestViewCoordinator { _ in driver.makeTransition() }
        weak let releasedCoordinator = coordinator
        var completionCount = 0
        coordinator?.trigger(.next) { completionCount += 1 }

        coordinator = nil
        XCTAssertEqual(completionCount, 0)
        driver.finish()

        XCTAssertEqual(completionCount, 1)
        XCTAssertNil(releasedCoordinator, "the finished transition must not keep the coordinator alive")
    }

    /// `.route(_:on:)` lists the coordinator it hands over to among its presentables, and
    /// that one can be above the coordinator performing the transition.
    func testRoutingToAnAncestorKeepsTheTreeFreeOfCycles() {
        let parentCoordinator = TestViewCoordinator()
        let childCoordinator = TestViewCoordinator { [unowned parentCoordinator] _ in .route(.next, on: parentCoordinator) }
        let driver = ManualTransitionDriver()
        // Holds the child, whose view controller is not on screen.
        parentCoordinator.performTransition(driver.makeTransition(presenting: [childCoordinator]))

        childCoordinator.trigger(.next)

        XCTAssertTrue(childCoordinator.parent === parentCoordinator)
        XCTAssertTrue(parentCoordinator.children.first === childCoordinator)
        XCTAssertNil(parentCoordinator.parent)
        XCTAssertTrue(childCoordinator.children.isEmpty)
        driver.finish()
    }

    func testCoordinatorCannotBecomeAChildOfItselfOrOfADescendant() {
        let parentCoordinator = TestViewCoordinator()
        let childCoordinator = TestViewCoordinator()
        parentCoordinator.addChild(childCoordinator)

        parentCoordinator.addChild(parentCoordinator)
        childCoordinator.addChild(parentCoordinator)

        XCTAssertNil(parentCoordinator.parent)
        XCTAssertEqual(parentCoordinator.children.count, 1)
        XCTAssertTrue(childCoordinator.children.isEmpty)
    }

    // MARK: Content of a window

    // The coordinator of the previous content leaves the screen, and its subtree goes with it. So
    // the scene has to take the new content's coordinator over when that is part of the subtree.

    func testShowTakesOverTheCoordinatorThatThePreviousContentPresents() {
        assertTheSceneTakesOverWhatItsContentPresents { sceneCoordinator, presentedCoordinator in
            sceneCoordinator.performTransition(.show(presentedCoordinator))
        }
    }

    func testShowInAChainTakesOverTheCoordinatorThatThePreviousContentPresents() {
        assertTheSceneTakesOverWhatItsContentPresents { sceneCoordinator, presentedCoordinator in
            sceneCoordinator.performTransition(.multiple(.none(), .show(presentedCoordinator)))
        }
    }

    /// `.perform(_:on:)` also adapts a transition of another type to the coordinator's.
    func testShowPerformedOnTheScenesOwnWindowTakesOverTheCoordinator() {
        assertTheSceneTakesOverWhatItsContentPresents { sceneCoordinator, presentedCoordinator in
            sceneCoordinator.performTransition(
                .perform(SceneTransition.show(presentedCoordinator), on: sceneCoordinator.rootWindowController)
            )
        }
    }

    ///
    /// The coordinator changes hands before the transition starts, not when it ends. Another route
    /// that finishes in the meantime prunes the previous content's coordinator with its subtree.
    ///
    /// `.show(_:)` itself ends before it returns, so the rest of a chain keeps the transition going.
    ///
    func testCoordinatorTakenOverStaysWhenAnotherTransitionEndsBeforeTheChainDoes() {
        var finishChain: PresentationHandler?
        let unfinishedTransition = SceneTransition(presentables: []) { _, completion in
            finishChain = completion
        }

        assertTheSceneTakesOverWhatItsContentPresents { sceneCoordinator, presentedCoordinator in
            sceneCoordinator.performTransition(.multiple(.show(presentedCoordinator), unfinishedTransition))
            XCTAssertNotNil(finishChain)
            sceneCoordinator.performTransition(.none())

            XCTAssertTrue(sceneCoordinator.children.contains { $0 === presentedCoordinator })
            XCTAssertTrue(presentedCoordinator.parent === sceneCoordinator)
            XCTAssertEqual(presentedCoordinator.children.count, 1)
            finishChain?()
        }
    }

    /// The scene that is handed the route takes the coordinator over, not the one that hands it on.
    func testShowInARouteHandedToTheSceneTakesOverTheCoordinator() {
        let presentedCoordinator = TestViewCoordinator()
        let sceneCoordinator = ContentSceneCoordinator(content: presentedCoordinator)
        let previousCoordinator = TestViewCoordinator()
        sceneCoordinator.performTransition(.show(previousCoordinator))
        previousCoordinator.performTransition(.present(presentedCoordinator, mode: .animator(TestPresentationAnimator())))
        XCTAssertTrue(presentedCoordinator.parent === previousCoordinator)
        let appCoordinator = TestAppCoordinator(initialRoute: nil)

        appCoordinator.performTransition(.route(.next, on: sceneCoordinator))

        XCTAssertEqual(sceneCoordinator.children.map(ObjectIdentifier.init), [ObjectIdentifier(presentedCoordinator)])
        XCTAssertTrue(presentedCoordinator.parent === sceneCoordinator)
    }

    /// The coordinator of a window works with the container in it by naming that, without spelling
    /// out the type of the transition.
    func testSceneCoordinatorPerformsTheTransitionsOfTheContainerInItsWindow() {
        let splitViewController = NSSplitViewController()
        let sceneCoordinator = TestSceneCoordinator(windowController: OffscreenWindowController())
        let sidebarCoordinator = TestViewCoordinator()
        var isHeldWhileTheChainRuns: Bool?

        sceneCoordinator.performTransition(
            .multiple(
                .show(splitViewController),
                // Finished before the sidebar is on screen, where it would be pruned if nothing held it.
                .perform {
                    sceneCoordinator.removeChildrenIfNeeded()
                    isHeldWhileTheChainRuns = sidebarCoordinator.parent === sceneCoordinator
                },
                .perform(.insert(sidebarCoordinator, kind: .sidebar, at: 0), on: splitViewController),
                .perform(.collapseItem(at: 0), on: splitViewController)
            ),
            with: TransitionOptions(animated: false)
        )

        XCTAssertEqual(isHeldWhileTheChainRuns, true)
        XCTAssertEqual(splitViewController.splitViewItems.map { $0.viewController }, [sidebarCoordinator.rootViewController])
        XCTAssertEqual(splitViewController.splitViewItems.first?.isCollapsed, true)
        XCTAssertTrue(sidebarCoordinator.parent === sceneCoordinator)
    }

    /// The scene of that window keeps what it shows, and not the one that performs the transition,
    /// whose window can close much earlier.
    func testShowPerformedOnTheWindowOfAnotherSceneMovesNoCoordinator() {
        let sceneCoordinator = TestSceneCoordinator(windowController: OffscreenWindowController())
        let otherSceneCoordinator = TestSceneCoordinator(windowController: OffscreenWindowController())
        let shownCoordinator = KeptViewCoordinator()
        otherSceneCoordinator.addChild(shownCoordinator)

        sceneCoordinator.performTransition(
            .perform(SceneTransition.show(shownCoordinator), on: otherSceneCoordinator.rootWindowController)
        )

        XCTAssertTrue(otherSceneCoordinator.rootWindowController.contentViewController === shownCoordinator.rootViewController)
        XCTAssertTrue(shownCoordinator.parent === otherSceneCoordinator)
        XCTAssertTrue(sceneCoordinator.children.isEmpty)
    }

    func testShowOfACoordinatorAboveTheSceneKeepsTheTreeFreeOfCycles() {
        let parentCoordinator = TestViewCoordinator()
        let sceneCoordinator = TestSceneCoordinator(windowController: OffscreenWindowController())
        parentCoordinator.addChild(sceneCoordinator)

        sceneCoordinator.performTransition(.show(parentCoordinator))

        XCTAssertNil(parentCoordinator.parent)
        XCTAssertTrue(sceneCoordinator.parent === parentCoordinator)
        XCTAssertTrue(sceneCoordinator.children.isEmpty)
    }

    /// Only the content of the window changes hands. What is presented above it does not.
    func testPresentingLeavesACoordinatorWithTheParentItHas() {
        let sceneCoordinator = TestSceneCoordinator(windowController: OffscreenWindowController())
        let previousParentCoordinator = TestViewCoordinator()
        let presentedCoordinator = KeptViewCoordinator()
        previousParentCoordinator.addChild(presentedCoordinator)

        sceneCoordinator.performTransition(.present(presentedCoordinator, mode: .animator(TestPresentationAnimator())))

        XCTAssertTrue(presentedCoordinator.parent === previousParentCoordinator)
        XCTAssertTrue(sceneCoordinator.children.isEmpty)
    }

    /// `show` makes the coordinator that the previous content presents the content of the scene.
    private func assertTheSceneTakesOverWhatItsContentPresents(
        file: StaticString = #filePath,
        line: UInt = #line,
        show: (_ sceneCoordinator: TestSceneCoordinator, _ presentedCoordinator: TestViewCoordinator) -> Void
    ) {
        let sceneCoordinator = TestSceneCoordinator(windowController: OffscreenWindowController())
        let previousCoordinator = TestViewCoordinator()
        sceneCoordinator.performTransition(.show(previousCoordinator))
        let presentedCoordinator = TestViewCoordinator()
        let nestedCoordinator = KeptViewCoordinator()
        presentedCoordinator.addChild(nestedCoordinator)
        previousCoordinator.performTransition(.present(presentedCoordinator, mode: .animator(TestPresentationAnimator())))
        XCTAssertTrue(presentedCoordinator.parent === previousCoordinator, file: file, line: line)

        show(sceneCoordinator, presentedCoordinator)

        XCTAssertTrue(sceneCoordinator.rootWindowController.contentViewController === presentedCoordinator.rootViewController, file: file, line: line)
        XCTAssertNil(presentedCoordinator.rootViewController.presentingViewController, file: file, line: line)
        // The previous one has left the screen.
        XCTAssertEqual(sceneCoordinator.children.map(ObjectIdentifier.init), [ObjectIdentifier(presentedCoordinator)], file: file, line: line)
        XCTAssertTrue(presentedCoordinator.parent === sceneCoordinator, file: file, line: line)
        XCTAssertEqual(presentedCoordinator.children.map(ObjectIdentifier.init), [ObjectIdentifier(nestedCoordinator)], file: file, line: line)
        XCTAssertTrue(nestedCoordinator.parent === presentedCoordinator, file: file, line: line)
    }

    // MARK: Transition context

    /// Before the initializer returns, as for the other coordinators.
    func testAppCoordinatorPerformsItsInitialRouteAndTransition() {
        XCTAssertEqual(TestAppCoordinator(initialRoute: .initial).performedRoutes, [.initial])
        XCTAssertEqual(TestAppCoordinator().performedRoutes, [])

        var application: NSApplication?
        let appCoordinator = TestAppCoordinator(initialTransition: AppTransition { context, completion in
            application = context.application
            completion()
        })
        XCTAssertTrue(application === NSApplication.shared)
        XCTAssertEqual(appCoordinator.performedRoutes, [])
    }

    func testContextHasWhatTheTransitionIsPerformedOn() {
        let viewController = TestViewController()
        let windowController = NSWindowController(window: nil)
        var targets: [AnyObject] = []

        BasicViewTransition { context, completion in
            targets += [context.target, context.viewController]
            completion()
        }.perform(on: viewController, with: .default, completion: nil)
        SceneTransition { context, completion in
            targets += [context.target, context.windowController]
            completion()
        }.perform(on: windowController, with: .default, completion: nil)
        TestAppCoordinator().performTransition(AppTransition { context, completion in
            targets += [context.target, context.application]
            completion()
        })

        let expectedTargets: [AnyObject] = [viewController, viewController, windowController, windowController, NSApplication.shared, NSApplication.shared]
        XCTAssertEqual(targets.map(ObjectIdentifier.init), expectedTargets.map(ObjectIdentifier.init))
    }

    func testPresentOnAWindowPresentsFromItsContent() {
        let contentViewController = TestViewController()
        let window = NSWindow(contentViewController: contentViewController)
        window.isReleasedWhenClosed = false
        let windowController = NSWindowController(window: window)
        let presentedViewController = TestViewController()

        SceneTransition.present(presentedViewController, mode: .animator(TestPresentationAnimator())).perform(on: windowController, with: .default, completion: nil)
        XCTAssertEqual(contentViewController.presentedViewControllers, [presentedViewController])

        SceneTransition.dismiss().perform(on: windowController, with: .default, completion: nil)
        XCTAssertEqual(contentViewController.presentedViewControllers ?? [], [])
    }

    func testTransitionsOnAWindowTellItsContentFromWhatThatPresents() {
        let contentViewController = TestViewController()
        let window = NSWindow(contentViewController: contentViewController)
        window.isReleasedWhenClosed = false
        let windowController = NSWindowController(window: window)
        let animator = TestPresentationAnimator()
        let first = TestViewController(), second = TestViewController(), third = TestViewController()
        func perform(_ transition: SceneTransition) {
            transition.perform(on: windowController, with: .default, completion: nil)
        }

        perform(.present(first, mode: .animator(animator)))
        perform(.present(second, mode: .animator(animator)))
        XCTAssertTrue(second.presentingViewController === first)
        perform(.presentOnRoot(third, mode: .animator(animator)))
        XCTAssertTrue(third.presentingViewController === contentViewController)

        perform(.dismiss())
        XCTAssertEqual(contentViewController.presentedViewControllers, [first])
        perform(.dismissToRoot())
        XCTAssertEqual(contentViewController.presentedViewControllers ?? [], [])
    }

    /// The window has other content when the chain starts, which must not be presented from.
    func testSceneCoordinatorPresentsFromTheContentAnEarlierStepHasShown() {
        let windowController = OffscreenWindowController()
        let previousContent = windowController.contentViewController
        let sceneCoordinator = TestSceneCoordinator(windowController: windowController)
        let newContent = TestViewController()
        let presentedViewController = TestViewController()

        sceneCoordinator.performTransition(
            .multiple(.show(newContent), .present(presentedViewController, mode: .animator(TestPresentationAnimator())))
        )

        XCTAssertNotNil(previousContent)
        XCTAssertTrue(presentedViewController.presentingViewController === newContent)
    }

    /// The content is read when a step is performed, so a later step of a `.multiple` chain
    /// presents from the content view controller an earlier step installed.
    func testMultipleChainStepSeesTheContentViewControllerAnEarlierStepInstalled() {
        let window = NSWindow(contentViewController: TestViewController())
        window.isReleasedWhenClosed = false
        let windowController = NSWindowController(window: window)
        let installedViewController = TestViewController()

        let presentedViewController = TestViewController()
        let installingStep = SceneTransition { context, completion in
            context.windowController.contentViewController = installedViewController
            completion()
        }
        SceneTransition.multiple(
            installingStep,
            .presentOnRoot(presentedViewController, mode: .animator(TestPresentationAnimator()))
        ).perform(on: windowController, with: .default, completion: nil)

        XCTAssertEqual(installedViewController.presentedViewControllers, [presentedViewController])
    }

    func testMultipleChainExecutesInOrderAndCompletesOnce() {
        var executionOrder: [Int] = []
        func step(_ stepIndex: Int) -> BasicViewTransition {
            BasicViewTransition(presentables: []) { _, completion in
                executionOrder.append(stepIndex)
                completion()
            }
        }

        var completionCallCount = 0
        BasicViewTransition.multiple(step(1), step(2), step(3)).perform(on: TestViewController(), with: .default) {
            completionCallCount += 1
        }

        XCTAssertEqual(executionOrder, [1, 2, 3])
        XCTAssertEqual(completionCallCount, 1)
    }

    func testPerformRunsItsActionBetweenTheStepsOfAMultipleChain() {
        var events: [String] = []
        let driver = ManualTransitionDriver()
        let lastStep = BasicViewTransition(presentables: []) { _, completion in
            events.append("last step")
            completion()
        }

        BasicViewTransition.multiple(
            driver.makeTransition(),
            .perform { events.append("action") },
            lastStep
        ).perform(on: TestViewController(), with: .default) {
            events.append("completion")
        }
        XCTAssertEqual(events, [], "The action must wait for the step before it.")

        driver.finish()
        XCTAssertEqual(events, ["action", "last step", "completion"])
    }

    // MARK: Completion discipline

    /// There is nothing to present from, but a `.multiple` chain must not stall.
    func testPresentingAndDismissingInAWindowWithoutContentComplete() {
        let window = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let presentedViewController = TestViewController()
        let transitions: [SceneTransition] = [
            .present(presentedViewController, mode: .sheet),
            .presentOnRoot(presentedViewController, mode: .sheet),
            .dismiss(),
            .dismissToRoot(),
        ]
        for windowController in [NSWindowController(window: window), NSWindowController(window: nil)] {
            XCTAssertNil(windowController.contentViewController)
            for transition in transitions {
                var completionCount = 0
                transition.perform(on: windowController, with: .default) { completionCount += 1 }
                XCTAssertEqual(completionCount, 1)
            }
        }
        XCTAssertNil(presentedViewController.presentingViewController)
    }

    func testCompletionGuardReportsDroppedCompletion() {
        var recordedViolations: [CompletionGuard.Violation] = []
        let originalHandler = CompletionGuard.violationHandler
        defer { CompletionGuard.violationHandler = originalHandler }
        CompletionGuard.violationHandler = { violation, _ in recordedViolations.append(violation) }

        let droppingTransition = BasicViewTransition(presentables: []) { _, _ in }
        droppingTransition.perform(on: TestViewController(), with: .default) {}

        XCTAssertEqual(recordedViolations, [.droppedWithoutCalling])
    }

    func testCompletionGuardReportsDoubleCall() {
        var recordedViolations: [CompletionGuard.Violation] = []
        let originalHandler = CompletionGuard.violationHandler
        defer { CompletionGuard.violationHandler = originalHandler }
        CompletionGuard.violationHandler = { violation, _ in recordedViolations.append(violation) }

        var completionCallCount = 0
        let doubleCallingTransition = BasicViewTransition(presentables: []) { _, completion in
            completion()
            completion()
        }
        doubleCallingTransition.perform(on: TestViewController(), with: .default) {
            completionCallCount += 1
        }

        XCTAssertEqual(completionCallCount, 1)
        XCTAssertEqual(recordedViolations, [.calledMoreThanOnce])
    }

    // MARK: Initial route timing

    func testInitialRouteCompletesAfterTransitionCompletion() {
        let driver = ManualTransitionDriver()
        let coordinator = TestViewCoordinator(initialRoute: .initial) { _ in driver.makeTransition() }

        var completedRoutes: [TestRoute] = []
        _ = coordinator.addCompletedRouteObserver { completedRoutes.append($0) }
        XCTAssertTrue(completedRoutes.isEmpty)

        driver.finish()
        XCTAssertEqual(completedRoutes, [.initial])
    }

    func testInitialRouteReachesTheCompleteTransitionHook() {
        let coordinator = HookRecordingViewCoordinator(initialRoute: .initial)

        XCTAssertEqual(coordinator.hookRoutes, [.initial])
    }

    // MARK: Completed routes

    /// Overrides of `completeTransition(for:)` rarely call `super`; observers must be
    /// told regardless, and after the hook has run.
    func testCompleteTransitionOverrideWithoutSuperStillReportsTheRouteToObservers() {
        let coordinator = HookRecordingViewCoordinator()
        var events: [String] = []
        coordinator.onHook = { events.append("hook \($0)") }
        _ = coordinator.addCompletedRouteObserver { events.append("observer \($0)") }

        coordinator.trigger(.next)

        XCTAssertEqual(events, ["hook next", "observer next"])
    }

    func testCompletedRoutesYieldsEachFinishedRouteInOrder() async {
        let coordinator = TestViewCoordinator()
        let completedRoutes = coordinator.completedRoutes()

        coordinator.trigger(.next)
        coordinator.trigger(.initial)

        var receivedRoutes: [TestRoute] = []
        for await route in completedRoutes {
            receivedRoutes.append(route)
            if receivedRoutes.count == 2 { break }
        }
        XCTAssertEqual(receivedRoutes, [.next, .initial])
    }

    func testRemovedCompletedRouteObserverIsNoLongerCalled() {
        let coordinator = TestViewCoordinator()
        var completedRoutes: [TestRoute] = []
        let observerIdentifier = coordinator.addCompletedRouteObserver { completedRoutes.append($0) }

        coordinator.trigger(.next)
        coordinator.removeCompletedRouteObserver(withIdentifier: observerIdentifier)
        coordinator.trigger(.initial)

        XCTAssertEqual(completedRoutes, [.next])
    }

    // MARK: Routers

    func testCoordinatorTriggerRunsTheTransitionAndCallsTheCompletion() {
        var transitionRan = false
        let coordinator = TestViewCoordinator { _ in
            BasicViewTransition(presentables: []) { _, completion in
                transitionRan = true
                completion()
            }
        }

        var completed = false
        coordinator.trigger(.next, with: .default) { completed = true }

        XCTAssertTrue(transitionRan)
        XCTAssertTrue(completed)
    }

    func testTriggerAndWaitReturnsAfterTheTransitionCompletes() async {
        let driver = ManualTransitionDriver()
        let coordinator = TestViewCoordinator { _ in driver.makeTransition() }

        var returned = false
        let waitingTask = Task {
            await coordinator.triggerAndWait(.next)
            returned = true
        }
        for _ in 0..<100 where driver.pendingCompletion == nil {
            await Task.yield()
        }
        XCTAssertNotNil(driver.pendingCompletion, "The transition should have started.")
        XCTAssertFalse(returned)

        driver.finish()
        await waitingTask.value

        XCTAssertTrue(returned)
    }

    func testTriggerAndWaitReturnsOnceWhenTheRouterCallsItsCompletionTwice() async {
        let triggerOnlyRouter = TriggerOnlyRouter()
        triggerOnlyRouter.callsCompletionTwice = true

        await triggerOnlyRouter.triggerAndWait(.next)

        XCTAssertEqual(triggerOnlyRouter.triggeredRoutes, [.next])
    }

    func testRedirectionRouterTriggersTheMappedRouteOnTheParent() {
        let parentRouter = TriggerOnlyRouter()
        let redirectionRouter = RedirectionRouter<TestRoute, ChildTestRoute>(
            viewController: TestViewController(),
            parent: parentRouter,
            map: { _ in .next }
        )

        var completed = false
        redirectionRouter.trigger(.detail) { completed = true }

        XCTAssertEqual(parentRouter.triggeredRoutes, [.next])
        XCTAssertTrue(completed)
    }

    func testRouteTransitionReportsCompletionOnTheRoutedCoordinator() {
        let appCoordinator = TestAppCoordinator(initialRoute: nil)
        let routedCoordinator = HookRecordingViewCoordinator()
        var observedRoutes: [TestRoute] = []
        _ = routedCoordinator.addCompletedRouteObserver { observedRoutes.append($0) }

        appCoordinator.performTransition(.route(.next, on: routedCoordinator))

        XCTAssertEqual(routedCoordinator.hookRoutes, [.next])
        XCTAssertEqual(observedRoutes, [.next])
    }

    // MARK: AppKit semantics

    func testDismissToRootDismissesAllPresentedViewControllers() {
        let rootViewController = TestViewController()
        let firstPresented = TestViewController()
        let secondPresented = TestViewController()
        let animator = TestPresentationAnimator()

        rootViewController.present(firstPresented, animator: animator)
        firstPresented.present(secondPresented, animator: animator)
        XCTAssertEqual(rootViewController.presentedViewControllers?.count, 1)
        XCTAssertEqual(firstPresented.presentedViewControllers?.count, 1)

        var completed = false
        BasicViewTransition.dismissToRoot().perform(on: rootViewController, with: .default) { completed = true }

        XCTAssertTrue(completed)
        XCTAssertEqual(rootViewController.presentedViewControllers?.count ?? 0, 0)
        XCTAssertNil(firstPresented.presentingViewController)
        XCTAssertNil(secondPresented.presentingViewController)
    }

    func testBeginSheetCompletionFiresSynchronously() {
        let parentWindow = NSWindow(contentViewController: TestViewController())
        parentWindow.isReleasedWhenClosed = false
        let parentWindowController = NSWindowController(window: parentWindow)

        var completed = false
        var endResponse: NSApplication.ModalResponse?
        SceneTransition.beginSheet(TestViewController(), onEnd: { endResponse = $0 }).perform(on: parentWindowController, with: .default) {
            completed = true
        }

        XCTAssertTrue(completed)
        XCTAssertNil(endResponse)

        var endCompleted = false
        SceneTransition.endSheet(response: .cancel).perform(on: parentWindowController, with: .default) {
            endCompleted = true
        }
        XCTAssertTrue(endCompleted)
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        XCTAssertEqual(endResponse, .cancel)
    }

    // MARK: Window as first-class citizen

    func testSceneCoordinatorIsAutoAddedAndPrunedByWindowState() {
        let parentCoordinator = TestViewCoordinator()
        let sceneCoordinator = TestSceneCoordinator()

        var pendingCompletion: PresentationHandler?
        let transition = BasicViewTransition(presentables: [sceneCoordinator]) { _, completion in
            pendingCompletion = completion
        }
        parentCoordinator.performTransition(transition)

        // Auto-added: SceneCoordinator participates in presentables via WindowPresentable.
        XCTAssertTrue(parentCoordinator.children.first === sceneCoordinator)

        // The window was never shown, so the completion-time pruning removes the child.
        pendingCompletion?()
        XCTAssertTrue(parentCoordinator.children.isEmpty)
    }

    func testRouteIncludesTheRoutedSceneCoordinatorAsAPresentable() {
        let sceneCoordinator = TestSceneCoordinator()
        let transition = AppTransition.route(.initial, on: sceneCoordinator)

        XCTAssertTrue(transition.presentables.contains { presentable in
            (presentable as AnyObject) === sceneCoordinator
        })
    }

    func testSceneCoordinatorWithVisibleWindowIsNotPruned() throws {
        let parentCoordinator = TestViewCoordinator()
        let sceneCoordinator = TestSceneCoordinator()
        parentCoordinator.addChild(sceneCoordinator)

        guard let window = sceneCoordinator.windowController.window else {
            return XCTFail("Test scene coordinator should have a loaded window.")
        }
        window.orderFrontRegardless()
        defer { window.close() }
        guard window.isVisible else {
            throw XCTSkip("Window server unavailable; cannot order windows in this environment.")
        }

        parentCoordinator.performTransition(.none())
        XCTAssertTrue(parentCoordinator.children.first === sceneCoordinator)

        window.close()
        parentCoordinator.performTransition(.none())
        XCTAssertTrue(parentCoordinator.children.isEmpty)
    }

    func testAppCoordinatorInsertsIntoApplicationResponderChain() {
        let originalNextResponder = NSApplication.shared.nextResponder
        defer { NSApplication.shared.nextResponder = originalNextResponder }

        let appCoordinator = TestAppCoordinator(initialRoute: nil)
        appCoordinator.trigger(.initial)

        XCTAssertTrue(NSApplication.shared.nextResponder === appCoordinator)
    }

    // MARK: Window-close pruning

    /// Closing a window must prune its coordinator immediately. Before this, the
    /// coordinator stayed in `children` until some later transition happened to run
    /// the completion-time pruning — which never comes in an app that is now idle.
    func testSceneCoordinatorIsPrunedWhenItsWindowCloses() throws {
        let parentCoordinator = TestViewCoordinator()
        let sceneCoordinator = TestSceneCoordinator()
        parentCoordinator.addChild(sceneCoordinator)

        guard let window = sceneCoordinator.windowController.window else {
            return XCTFail("Test scene coordinator should have a loaded window.")
        }
        window.orderFrontRegardless()
        defer { window.close() }
        guard window.isVisible else {
            throw XCTSkip("Window server unavailable; cannot order windows in this environment.")
        }

        // Attached while on screen, with no transition running.
        XCTAssertTrue(parentCoordinator.children.first === sceneCoordinator)

        window.close()
        // Pruning is deferred one main-actor turn past the close notification.
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))

        XCTAssertTrue(parentCoordinator.children.isEmpty)
    }

    /// Closing the window consults the same `isRemovableFromParent` the parent prunes
    /// with, so a scene that overrides it to stay is not detached on close either.
    func testClosingTheRootWindowKeepsASceneThatOverridesRemovability() throws {
        let parentCoordinator = TestViewCoordinator()
        let sceneCoordinator = KeptSceneCoordinator()
        parentCoordinator.addChild(sceneCoordinator)

        guard let window = sceneCoordinator.windowController.window else {
            return XCTFail("Kept scene coordinator should have a loaded window.")
        }
        window.orderFrontRegardless()
        defer { window.close() }
        guard window.isVisible else {
            throw XCTSkip("Window server unavailable; cannot order windows in this environment.")
        }

        window.close()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))

        XCTAssertTrue(parentCoordinator.children.first === sceneCoordinator)
    }

    /// The observer listens to every window's close notification, so it must match on
    /// identity — an unrelated window closing must not detach this coordinator.
    func testUnrelatedWindowClosingDoesNotPruneSceneCoordinator() throws {
        let parentCoordinator = TestViewCoordinator()
        let sceneCoordinator = TestSceneCoordinator()
        parentCoordinator.addChild(sceneCoordinator)

        guard let window = sceneCoordinator.windowController.window else {
            return XCTFail("Test scene coordinator should have a loaded window.")
        }
        window.orderFrontRegardless()
        defer { window.close() }
        guard window.isVisible else {
            throw XCTSkip("Window server unavailable; cannot order windows in this environment.")
        }

        let unrelatedWindow = NSWindow(contentViewController: TestViewController())
        unrelatedWindow.isReleasedWhenClosed = false
        unrelatedWindow.close()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))

        XCTAssertTrue(parentCoordinator.children.first === sceneCoordinator)
    }

    // MARK: Embedding containers

    /// A plain view as the container: its owning view controller, found through the
    /// responder chain, becomes the parent.
    func testEmbedInViewUsesTheViewsOwningViewControllerAsParent() {
        let owningViewController = TestViewController()
        let containerView = NSStackView()
        owningViewController.view.addSubview(containerView)
        let embeddedViewController = TestViewController()

        BasicViewTransition.embed(embeddedViewController, in: containerView).perform(on: TestViewController(), with: .default, completion: nil)

        XCTAssertTrue(embeddedViewController.parent === owningViewController)
        XCTAssertTrue(embeddedViewController.view.superview === containerView)
    }

    /// The responder chain continues past the window into the window controller and
    /// whatever the library inserted behind it. A view controller found there does not
    /// contain the view, so the lookup stops at the window and the transition's own
    /// view controller becomes the parent instead.
    func testEmbedInViewStopsLookingForAnOwnerAtTheWindow() {
        let bareWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
            styleMask: [.titled],
            backing: .buffered,
            defer: true
        )
        bareWindow.isReleasedWhenClosed = false
        let bareWindowController = NSWindowController(window: bareWindow)

        // Stand in for a coordinator sitting behind the window controller, with an
        // unrelated view controller further back.
        let unrelatedViewController = TestViewController()
        bareWindowController.nextResponder = unrelatedViewController

        let orphanView = NSView(frame: NSRect(x: 0, y: 0, width: 10, height: 10))
        bareWindow.contentView?.addSubview(orphanView)
        let contextViewController = TestViewController()
        let embeddedViewController = TestViewController()

        BasicViewTransition.embed(embeddedViewController, in: orphanView).perform(on: contextViewController, with: .default, completion: nil)

        XCTAssertTrue(embeddedViewController.parent === contextViewController)
        XCTAssertTrue(embeddedViewController.view.superview === orphanView)
    }

    // MARK: Transition options

    func testTransitionOptionsCarryAnimationOverrides() {
        let timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        let options = TransitionOptions(animated: true, duration: 0.4, timingFunction: timingFunction)

        XCTAssertTrue(options.animated)
        XCTAssertEqual(options.duration, 0.4)
        XCTAssertTrue(options.timingFunction === timingFunction)

        // The defaults must stay as they were, so existing call sites are unaffected.
        let defaultOptions = TransitionOptions.default
        XCTAssertTrue(defaultOptions.animated)
        XCTAssertNil(defaultOptions.duration)
        XCTAssertNil(defaultOptions.timingFunction)
    }

    // MARK: Popovers

    /// A popover belongs to the window its anchor lives in. Opening one in a second
    /// window must not dismiss the first — the previous single app-wide popover did.
    func testPopoversInDifferentWindowsCoexist() throws {
        let firstHostViewController = TestViewController()
        let firstWindow = NSWindow(contentViewController: firstHostViewController)
        firstWindow.isReleasedWhenClosed = false
        firstWindow.setFrame(NSRect(x: 0, y: 0, width: 300, height: 300), display: true)
        firstWindow.orderFrontRegardless()
        defer { firstWindow.close() }

        let secondHostViewController = TestViewController()
        let secondWindow = NSWindow(contentViewController: secondHostViewController)
        secondWindow.isReleasedWhenClosed = false
        secondWindow.setFrame(NSRect(x: 400, y: 0, width: 300, height: 300), display: true)
        secondWindow.orderFrontRegardless()
        defer { secondWindow.close() }

        guard firstWindow.isVisible, secondWindow.isVisible else {
            throw XCTSkip("Window server unavailable; cannot order windows in this environment.")
        }

        let firstPopoverContent = TestViewController()
        AppTransition
            .popover(firstPopoverContent, relativeTo: firstHostViewController.view.bounds, of: firstHostViewController.view, preferredEdge: .minY)
            .perform(on: NSApplication.shared, with: .default, completion: nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))

        guard firstPopoverContent.view.window != nil else {
            throw XCTSkip("Popover did not attach; this environment cannot display popovers.")
        }

        let secondPopoverContent = TestViewController()
        AppTransition
            .popover(secondPopoverContent, relativeTo: secondHostViewController.view.bounds, of: secondHostViewController.view, preferredEdge: .minY)
            .perform(on: NSApplication.shared, with: .default, completion: nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))

        XCTAssertNotNil(secondPopoverContent.view.window)

        // Closing animates, so a dismissal would not detach the view immediately.
        // Poll long enough that a would-be dismissal has certainly landed; only then is
        // "still attached" evidence that the first popover was left alone.
        let observationDeadline = Date().addingTimeInterval(1.5)
        while firstPopoverContent.view.window != nil, Date() < observationDeadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        XCTAssertNotNil(firstPopoverContent.view.window, "A popover in another window must survive.")

        AppTransition.closePopover().perform(on: NSApplication.shared, with: .default, completion: nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    }

    // MARK: Alerts and panels

    /// Sheet timing invariant: presentation is synchronous, so the transition completes
    /// right away, and the button response arrives separately via `onEnd` on dismissal.
    func testAlertSheetCompletesImmediatelyAndReportsResponseOnDismissal() throws {
        let parentWindow = NSWindow(contentViewController: TestViewController())
        parentWindow.isReleasedWhenClosed = false
        let parentWindowController = NSWindowController(window: parentWindow)
        parentWindow.orderFrontRegardless()
        defer { parentWindow.close() }
        guard parentWindow.isVisible else {
            throw XCTSkip("Window server unavailable; cannot order windows in this environment.")
        }

        let alert = NSAlert()
        alert.messageText = "Discard changes?"

        var completed = false
        var reportedResponse: NSApplication.ModalResponse?
        SceneTransition
            .beginSheet(alert, onEnd: { reportedResponse = $0 })
            .perform(on: parentWindowController, with: .default) { completed = true }

        XCTAssertTrue(completed)
        XCTAssertNil(reportedResponse, "The response must not be known until the alert is dismissed.")

        guard let attachedSheet = parentWindow.attachedSheet else {
            throw XCTSkip("Alert sheet did not attach in this environment.")
        }
        parentWindow.endSheet(attachedSheet, returnCode: .alertSecondButtonReturn)
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))

        XCTAssertEqual(reportedResponse, .alertSecondButtonReturn)
    }

    /// Completion discipline: without a window to attach to there is nothing to show,
    /// but the completion must still fire exactly once or a `.multiple` chain stalls.
    func testAlertAndPanelSheetsStillCompleteWithoutAWindow() {
        var alertCompletionCount = 0
        SceneTransition
            .beginSheet(NSAlert())
            .perform(on: NSWindowController(window: nil), with: .default) { alertCompletionCount += 1 }
        XCTAssertEqual(alertCompletionCount, 1)

        var panelCompletionCount = 0
        SceneTransition
            .beginSheet(NSSavePanel())
            .perform(on: NSWindowController(window: nil), with: .default) { panelCompletionCount += 1 }
        XCTAssertEqual(panelCompletionCount, 1)
    }

    // MARK: Presentation modes

    func testAnimatorModePresentsFromTheMostRecentlyPresentedViewController() {
        let rootViewController = TestViewController()
        let earlierPresented = TestViewController()
        let newlyPresented = TestViewController()
        let animator = TestPresentationAnimator()
        rootViewController.present(earlierPresented, animator: animator)

        BasicViewTransition.present(newlyPresented, mode: .animator(animator)).perform(on: rootViewController, with: .default, completion: nil)

        XCTAssertTrue(newlyPresented.presentingViewController === earlierPresented)
    }

    func testPresentOnRootPresentsFromTheRootEvenWhenItAlreadyPresents() {
        let rootViewController = TestViewController()
        let earlierPresented = TestViewController()
        let newlyPresented = TestViewController()
        let animator = TestPresentationAnimator()
        rootViewController.present(earlierPresented, animator: animator)

        BasicViewTransition.presentOnRoot(newlyPresented, mode: .animator(animator)).perform(on: rootViewController, with: .default, completion: nil)

        XCTAssertTrue(newlyPresented.presentingViewController === rootViewController)
    }

    // MARK: AppKit semantics corrections

    /// AppKit allows several simultaneous presentations, so `presentedViewControllers`
    /// is an array in presentation order. Dismissing must target the last (topmost)
    /// entry — taking the first would close the oldest presentation instead.
    func testDismissTargetsTheMostRecentlyPresentedViewController() {
        let rootViewController = TestViewController()
        let earlierPresented = TestViewController()
        let latestPresented = TestViewController()
        let animator = TestPresentationAnimator()

        rootViewController.present(earlierPresented, animator: animator)
        rootViewController.present(latestPresented, animator: animator)
        XCTAssertEqual(rootViewController.presentedViewControllers?.count, 2)

        var completed = false
        BasicViewTransition.dismiss().perform(on: rootViewController, with: .default) { completed = true }

        XCTAssertTrue(completed)
        let remainingPresented = rootViewController.presentedViewControllers ?? []
        XCTAssertFalse(remainingPresented.contains(latestPresented))
        XCTAssertTrue(remainingPresented.contains(earlierPresented))
    }

    /// AppKit detaches the outgoing root itself, but leaves whatever that root had
    /// presented attached to it.
    func testSetRootDismissesWhatTheOutgoingRootPresented() {
        let outgoingRoot = TestViewController()
        let window = NSWindow(contentViewController: outgoingRoot)
        window.isReleasedWhenClosed = false
        defer { window.close() }

        let presentedByOutgoingRoot = TestViewController()
        outgoingRoot.present(presentedByOutgoingRoot, animator: TestPresentationAnimator())
        XCTAssertEqual(outgoingRoot.presentedViewControllers?.count, 1)

        let incomingRoot = TestViewController()
        incomingRoot.setRoot(for: window)

        XCTAssertTrue(window.contentViewController === incomingRoot)
        XCTAssertEqual(outgoingRoot.presentedViewControllers?.count ?? 0, 0)
        XCTAssertNil(presentedByOutgoingRoot.presentingViewController)
    }

    // Making something the root that the outgoing root presents also ends its presentation,
    // which must not take it off the screen again. Not tested with a modal window: its modal loop
    // may not end in a test process, which receives no events.

    /// The new content of a window can be what the outgoing one presents. Ending that
    /// presentation must not take it out of the window again.
    func testSetRootOfASheetOfTheOutgoingRootKeepsItOnScreen() throws {
        try assertReplacingTheContentKeepsWhatItPresentsOnScreen(mode: { _ in .sheet }) { $0.setRoot(for: $1.window!) }
    }

    func testSetRootOfAPopoverOfTheOutgoingRootKeepsItOnScreen() throws {
        try assertReplacingTheContentKeepsWhatItPresentsOnScreen(mode: Self.popoverMode) { $0.setRoot(for: $1.window!) }
    }

    func testSetRootOfAPopoverOfAChildOfTheOutgoingRootKeepsItOnScreen() throws {
        try assertReplacingTheContentKeepsWhatItPresentsOnScreen(presentingFromChild: true, mode: Self.popoverMode) { $0.setRoot(for: $1.window!) }
    }

    func testShowOfAPopoverOfTheOutgoingContentKeepsItOnScreen() throws {
        try assertReplacingTheContentKeepsWhatItPresentsOnScreen(mode: Self.popoverMode) {
            SceneTransition.show($0).perform(on: $1, with: .default, completion: nil)
        }
    }

    func testShowOfAPopoverOfAChildOfTheOutgoingContentKeepsItOnScreen() throws {
        try assertReplacingTheContentKeepsWhatItPresentsOnScreen(presentingFromChild: true, mode: Self.popoverMode) {
            SceneTransition.show($0).perform(on: $1, with: .default, completion: nil)
        }
    }

    /// Once its presenting view controller has left the window, no `.dismiss()` reaches a sheet.
    func testShowDismissesTheSheetOfTheOutgoingContent() throws {
        let (windowController, outgoingContent) = try makeVisibleWindow()
        let window = try XCTUnwrap(windowController.window)
        defer { window.close() }
        SceneTransition.present(TestViewController(), mode: .sheet).perform(on: windowController, with: .default, completion: nil)
        XCTAssertNotNil(window.attachedSheet)

        SceneTransition.show(TestViewController()).perform(on: windowController, with: .default, completion: nil)
        RunLoop.main.run(until: Date().addingTimeInterval(1))

        XCTAssertNil(window.attachedSheet)
        XCTAssertEqual(outgoingContent.presentedViewControllers?.count ?? 0, 0)
    }

    /// A route that shows the window's content again, as a step of its chain, replaces nothing.
    func testShowOfTheCurrentContentKeepsItsSheet() throws {
        let (windowController, content) = try makeVisibleWindow()
        let window = try XCTUnwrap(windowController.window)
        defer { window.close() }
        SceneTransition.present(TestViewController(), mode: .sheet).perform(on: windowController, with: .default, completion: nil)

        SceneTransition.show(content).perform(on: windowController, with: .default, completion: nil)
        RunLoop.main.run(until: Date().addingTimeInterval(1))

        XCTAssertNotNil(window.attachedSheet)
        XCTAssertEqual(content.presentedViewControllers?.count, 1)
    }

    private static func popoverMode(relativeTo presentingView: NSView) -> ViewPresentationMode {
        .popover(relativeTo: presentingView.bounds, of: presentingView, preferredEdge: .maxY)
    }

    private func makeVisibleWindow() throws -> (windowController: NSWindowController, content: NSViewController) {
        let content = TestViewController()
        let window = NSWindow(contentViewController: content)
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 320, height: 240))
        window.orderFrontRegardless()
        guard window.isVisible else {
            window.close()
            throw XCTSkip("Window server unavailable; cannot order windows in this environment.")
        }
        return (NSWindowController(window: window), content)
    }

    private func assertReplacingTheContentKeepsWhatItPresentsOnScreen(
        presentingFromChild isPresentingFromChild: Bool = false,
        mode: (_ presentingView: NSView) -> ViewPresentationMode,
        file: StaticString = #filePath,
        line: UInt = #line,
        replaceContent: (_ incomingContent: NSViewController, _ windowController: NSWindowController) -> Void
    ) throws {
        let (windowController, outgoingContent) = try makeVisibleWindow()
        let window = try XCTUnwrap(windowController.window)
        defer { window.close() }
        var presentingViewController = outgoingContent
        if isPresentingFromChild {
            presentingViewController = TestViewController()
            BasicViewTransition.embed(presentingViewController, in: outgoingContent).perform(on: outgoingContent, with: .default, completion: nil)
        }
        let incomingContent = PresentationRecordingViewController()
        incomingContent.preferredContentSize = NSSize(width: 200, height: 100)
        BasicViewTransition.present(incomingContent, mode: mode(presentingViewController.view)).perform(on: presentingViewController, with: .default, completion: nil)
        XCTAssertNotNil(incomingContent.presentingViewController, file: file, line: line)

        replaceContent(incomingContent, windowController)
        // Ending a presentation is animated.
        RunLoop.main.run(until: Date().addingTimeInterval(1))

        XCTAssertTrue(window.contentViewController === incomingContent, file: file, line: line)
        XCTAssertTrue(incomingContent.view.window === window, file: file, line: line)
        XCTAssertTrue(window.isVisible, file: file, line: line)
        XCTAssertNil(window.attachedSheet, file: file, line: line)
        XCTAssertNil(incomingContent.presentingViewController, file: file, line: line)
        XCTAssertEqual(presentingViewController.presentedViewControllers?.count ?? 0, 0, file: file, line: line)
        // For the presentation, and as the content of the window.
        XCTAssertEqual(incomingContent.presentationCallbackCount, 2, file: file, line: line)
    }

    /// `NSViewController.transition(from:to:)` raises if either controller is not
    /// already a child of the receiver, so the factory must establish parentage first.
    func testTransitionToSwapsTheEmbeddedChild() {
        let containerViewController = TestViewController()
        let outgoingChild = TestViewController()
        let incomingChild = TestViewController()

        BasicViewTransition
            .embed(outgoingChild, in: containerViewController)
            .perform(on: containerViewController, with: .default, completion: nil)
        XCTAssertTrue(containerViewController.children.contains(outgoingChild))

        var completed = false
        BasicViewTransition
            .transition(to: incomingChild, in: containerViewController)
            .perform(on: containerViewController, with: TransitionOptions(animated: false)) {
                completed = true
            }

        XCTAssertTrue(completed)
        XCTAssertTrue(containerViewController.children.contains(incomingChild))
        XCTAssertFalse(containerViewController.children.contains(outgoingChild))
        XCTAssertTrue(incomingChild.view.superview === containerViewController.view)
    }

    /// AppKit takes the duration of the animation from the current animation context.
    func testTransitionToSetsTheDurationOfTheOptions() {
        let containerViewController = makeLayerBackedContainer()
        var completed = false

        BasicViewTransition
            .transition(to: TestViewController(), in: containerViewController, options: .crossfade)
            .perform(on: containerViewController, with: TransitionOptions(animated: true, duration: 0.8)) { completed = true }

        XCTAssertEqual(containerViewController.recordedDuration, 0.8)
        XCTAssertTrue(completed, "Nothing is animated outside a visible window")
    }

    func testTransitionToOnScreenLastsAsLongAsTheOptionsSay() throws {
        let duration = try measureTransitionOnScreen(with: TransitionOptions(animated: true, duration: 1.2))
        XCTAssertGreaterThan(duration, 1.1)
    }

    /// In an animation group without a duration, it would last as long as the group's default, 0.25
    /// seconds.
    func testTransitionToOnScreenKeepsTheDurationOfAppKitWithoutOne() throws {
        let duration = try measureTransitionOnScreen(with: TransitionOptions(animated: true, timingFunction: CAMediaTimingFunction(name: .linear)))
        XCTAssertGreaterThan(duration, 0.5)
        XCTAssertLessThan(duration, 1.1)
    }

    private func measureTransitionOnScreen(with options: TransitionOptions) throws -> TimeInterval {
        let containerViewController = makeLayerBackedContainer()
        let window = NSWindow(contentViewController: containerViewController)
        window.isReleasedWhenClosed = false
        window.orderFrontRegardless()
        defer { window.close() }
        guard window.isVisible else {
            throw XCTSkip("Window server unavailable; cannot order windows in this environment.")
        }
        // Nothing is animated before the window has been drawn.
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let incomingChild = TestViewController()
        let completion = expectation(description: "The transition completes")
        let startTime = ProcessInfo.processInfo.systemUptime
        var completionTime: TimeInterval?

        BasicViewTransition
            .transition(to: incomingChild, in: containerViewController, options: .crossfade)
            .perform(on: containerViewController, with: options) {
                completionTime = ProcessInfo.processInfo.systemUptime
                completion.fulfill()
            }
        wait(for: [completion], timeout: 10)

        XCTAssertEqual(containerViewController.children, [incomingChild])
        return try XCTUnwrap(completionTime) - startTime
    }

    /// A container with something embedded. AppKit requires a layer for its transition options.
    private func makeLayerBackedContainer() -> AnimationContextRecordingViewController {
        let containerViewController = AnimationContextRecordingViewController()
        containerViewController.view.frame = NSRect(x: 0, y: 0, width: 200, height: 200)
        containerViewController.view.wantsLayer = true
        BasicViewTransition
            .embed(TestViewController(), in: containerViewController)
            .perform(on: containerViewController, with: .default, completion: nil)
        return containerViewController
    }

    /// With nothing embedded there is no `from` controller, so the transition
    /// degenerates into an embed rather than raising.
    func testTransitionToFallsBackToEmbedOnAnEmptyContainer() {
        let containerViewController = TestViewController()
        let incomingChild = TestViewController()

        var completed = false
        BasicViewTransition
            .transition(to: incomingChild, in: containerViewController)
            .perform(on: containerViewController, with: .default) { completed = true }

        XCTAssertTrue(completed)
        XCTAssertTrue(containerViewController.children.contains(incomingChild))
        XCTAssertTrue(incomingChild.view.superview === containerViewController.view)
    }

    func testRemoveAllChildrenOfTypeDetachesSubtreeAndParent() {
        let parentCoordinator = TestViewCoordinator()
        let childCoordinator = TestViewCoordinator()
        let grandchildCoordinator = TestViewCoordinator()
        parentCoordinator.addChild(childCoordinator)
        childCoordinator.addChild(grandchildCoordinator)

        XCTAssertTrue(childCoordinator.parent === parentCoordinator)
        XCTAssertEqual(childCoordinator.children.count, 1)

        parentCoordinator.removeAllChildren(of: TestViewCoordinator.self)

        XCTAssertTrue(parentCoordinator.children.isEmpty)
        XCTAssertTrue(childCoordinator.children.isEmpty)
        XCTAssertNil(childCoordinator.parent)
    }

    func testRemoveFromParentClearsTheParentReference() {
        let parentCoordinator = TestViewCoordinator()
        let childCoordinator = TestViewCoordinator()
        parentCoordinator.addChild(childCoordinator)
        XCTAssertTrue(childCoordinator.parent === parentCoordinator)

        childCoordinator.removeFromParent()

        XCTAssertTrue(parentCoordinator.children.isEmpty)
        XCTAssertNil(childCoordinator.parent)
    }

    // MARK: Presentation callbacks

    // `presented(from:)` lives on `PresentationObserving`, not on `Presentable`:
    // a requirement on `Presentable` would bind statically where the conformance is
    // declared — on NSViewController itself, in a library extension — and every
    // subclass would silently share that binding. Transitions instead look the
    // observer up with a dynamic cast, which finds a conformance a subclass declares
    // itself, and reaches a coordinator subclass `override` through the vtable.
    //
    // These tests deliver the callback the way transitions do, through
    // `any Presentable`, and assert the subclass actually ran — including the
    // generic shapes, which the earlier `@objc`-protocol approach silently missed.

    func testViewControllerSubclassReceivesPresentationCallback() {
        let viewController = PresentationRecordingViewController()
        let contextViewController = TestViewController()

        let presentable: any Presentable = viewController
        presentable.notifyPresented(from: contextViewController)

        XCTAssertEqual(viewController.presentationCallbackCount, 1)
        XCTAssertTrue((viewController.lastPresentationContext as? NSViewController) === contextViewController)
    }

    func testWindowControllerSubclassReceivesPresentationCallback() {
        let windowController = PresentationRecordingWindowController()
        let contextViewController = TestViewController()

        let presentable: any Presentable = windowController
        presentable.notifyPresented(from: contextViewController)

        XCTAssertEqual(windowController.presentationCallbackCount, 1)
        XCTAssertTrue((windowController.lastPresentationContext as? NSViewController) === contextViewController)
    }

    func testGenericViewControllerReceivesPresentationCallback() {
        let viewController = PresentationRecordingGenericViewController<Int>()
        let contextViewController = TestViewController()

        let presentable: any Presentable = viewController
        presentable.notifyPresented(from: contextViewController)

        XCTAssertEqual(viewController.presentationCallbackCount, 1)
        XCTAssertTrue((viewController.lastPresentationContext as? NSViewController) === contextViewController)
    }

    func testSubclassOfGenericBaseViewControllerReceivesPresentationCallback() {
        let viewController = PresentationRecordingGenericBaseSubclassViewController()
        let contextViewController = TestViewController()

        let presentable: any Presentable = viewController
        presentable.notifyPresented(from: contextViewController)

        XCTAssertEqual(viewController.presentationCallbackCount, 1)
        XCTAssertTrue((viewController.lastPresentationContext as? NSViewController) === contextViewController)
    }

    func testViewCoordinatorSubclassReceivesPresentationCallback() {
        let coordinator = PresentationRecordingViewCoordinator()
        let contextViewController = TestViewController()

        let presentable: any Presentable = coordinator
        presentable.notifyPresented(from: contextViewController)

        XCTAssertEqual(coordinator.presentationCallbackCount, 1)
        XCTAssertTrue((coordinator.lastPresentationContext as? NSViewController) === contextViewController)
    }

    func testSceneCoordinatorSubclassReceivesPresentationCallback() {
        let coordinator = PresentationRecordingSceneCoordinator()
        let contextViewController = TestViewController()

        let presentable: any Presentable = coordinator
        presentable.notifyPresented(from: contextViewController)

        XCTAssertEqual(coordinator.presentationCallbackCount, 1)
        XCTAssertTrue((coordinator.lastPresentationContext as? NSViewController) === contextViewController)
    }

    func testOverrideInSubclassOfObservingGenericBaseReceivesPresentationCallback() {
        let viewController = PresentationRecordingOverridingViewController()
        let contextViewController = TestViewController()

        let presentable: any Presentable = viewController
        presentable.notifyPresented(from: contextViewController)

        XCTAssertEqual(viewController.presentationCallbackCount, 1)
        XCTAssertTrue((viewController.lastPresentationContext as? NSViewController) === contextViewController)
    }

    /// Opting in is the conformance, not the method name: an implementation without
    /// `PresentationObserving` is not called. Pinned so that the documented contract
    /// and the behavior cannot drift apart.
    func testImplementationWithoutConformanceIsNotCalled() {
        let viewController = UndeclaredObserverViewController()

        let presentable: any Presentable = viewController
        presentable.notifyPresented(from: TestViewController())

        XCTAssertEqual(viewController.presentationCallbackCount, 0)
    }

    /// A presentable that observes nothing is skipped without effect.
    func testPresentableWithoutImplementationIsSkipped() {
        let silentViewController: any Presentable = SilentViewController()
        silentViewController.notifyPresented(from: TestViewController())

        // NSWindow keeps a marker-only conformance and must survive the same call.
        let window = NSWindow(contentViewController: TestViewController())
        window.isReleasedWhenClosed = false
        let windowPresentable: any Presentable = window
        windowPresentable.notifyPresented(from: nil)
    }

    /// End-to-end: a real transition must reach the subclass hook exactly once.
    func testTransitionDeliversPresentationCallbackToViewControllerSubclass() {
        let containerViewController = TestViewController()
        let embeddedViewController = PresentationRecordingViewController()

        BasicViewTransition
            .embed(embeddedViewController, in: containerViewController)
            .perform(on: containerViewController, with: .default, completion: nil)

        XCTAssertEqual(embeddedViewController.presentationCallbackCount, 1)
        XCTAssertTrue((embeddedViewController.lastPresentationContext as? NSViewController) === containerViewController)
    }

    // MARK: AppKit enhancements

    func testEmbedReplacesAndRemoveEmbeddedCleansUp() {
        let containerViewController = TestViewController()
        let firstEmbedded = TestViewController()
        let secondEmbedded = TestViewController()

        var firstCompleted = false
        BasicViewTransition.embed(firstEmbedded, in: containerViewController).perform(on: containerViewController, with: .default) {
            firstCompleted = true
        }
        XCTAssertTrue(firstCompleted)
        XCTAssertTrue(containerViewController.children.contains(firstEmbedded))
        XCTAssertTrue(firstEmbedded.view.superview === containerViewController.view)

        BasicViewTransition.embed(secondEmbedded, in: containerViewController).perform(on: containerViewController, with: .default, completion: nil)
        XCTAssertFalse(containerViewController.children.contains(firstEmbedded))
        XCTAssertNil(firstEmbedded.view.superview)
        XCTAssertTrue(containerViewController.children.contains(secondEmbedded))

        BasicViewTransition.removeEmbedded(secondEmbedded).perform(on: containerViewController, with: .default, completion: nil)
        XCTAssertTrue(containerViewController.children.isEmpty)
        XCTAssertNil(secondEmbedded.view.superview)
    }

    func testCollapseWithAnimatedFalseIsSynchronous() {
        let splitViewController = NSSplitViewController()
        splitViewController.splitViewItems = [
            NSSplitViewItem(viewController: TestViewController()),
            NSSplitViewItem(viewController: TestViewController()),
        ]
        _ = splitViewController.view

        var completed = false
        SplitTransition.collapseItem(at: 0).perform(on: splitViewController, with: TransitionOptions(animated: false)) {
            completed = true
        }

        XCTAssertTrue(completed)
        XCTAssertTrue(splitViewController.splitViewItems[0].isCollapsed)

        SplitTransition.expandItem(at: 0).perform(on: splitViewController, with: TransitionOptions(animated: false), completion: nil)
        XCTAssertFalse(splitViewController.splitViewItems[0].isCollapsed)
    }

    func testCoordinatorValidatesUserInterfaceItems() {
        let coordinator = ValidationTestCoordinator(initialRoute: nil)

        XCTAssertTrue(coordinator.responds(to: #selector((any NSUserInterfaceValidations).validateUserInterfaceItem(_:))))

        let knownActionItem = NSMenuItem(title: "Test", action: #selector(ValidationTestCoordinator.coordinatorTestAction(_:)), keyEquivalent: "")
        XCTAssertTrue(coordinator.validateUserInterfaceItem(knownActionItem))

        let unknownActionItem = NSMenuItem(title: "Test", action: #selector(NSText.cut(_:)), keyEquivalent: "")
        XCTAssertFalse(coordinator.validateUserInterfaceItem(unknownActionItem))
    }

    // MARK: Tab and split items

    func testSelectItemSelectsTheTabAtIndex() {
        let tabViewController = NSTabViewController()
        tabViewController.addTabViewItem(NSTabViewItem(viewController: TestViewController()))
        tabViewController.addTabViewItem(NSTabViewItem(viewController: TestViewController()))

        TabTransition.selectItem(at: 1).perform(on: tabViewController, with: .default, completion: nil)

        XCTAssertEqual(tabViewController.selectedTabViewItemIndex, 1)
    }

    func testRemoveItemRemovesTheTabAtIndex() {
        let tabViewController = NSTabViewController()
        let keptViewController = TestViewController()
        let removedViewController = TestViewController()
        tabViewController.addTabViewItem(NSTabViewItem(viewController: keptViewController))
        tabViewController.addTabViewItem(NSTabViewItem(viewController: removedViewController))

        TabTransition.removeItem(at: 1).perform(on: tabViewController, with: .default, completion: nil)

        XCTAssertEqual(tabViewController.tabViewItems.map(\.viewController), [keptViewController])
    }

    // MARK: Global (context-free) transitions

    func testBeginModalAndEndModalUnwindSessionsInLIFOOrder() throws {
        defer {
            // Always unwind, even on assertion failure, so later tests are unaffected.
            AppTransition.endModal().perform(on: NSApplication.shared, with: .default, completion: nil)
            AppTransition.endModal().perform(on: NSApplication.shared, with: .default, completion: nil)
        }

        var firstCompleted = false
        AppTransition.beginModal(TestViewController()).perform(on: NSApplication.shared, with: .default) {
            firstCompleted = true
        }
        XCTAssertTrue(firstCompleted)
        guard let firstModalWindow = NSApplication.shared.modalWindow else {
            throw XCTSkip("Window server unavailable; cannot run modal sessions in this environment.")
        }

        AppTransition.beginModal(TestViewController()).perform(on: NSApplication.shared, with: .default, completion: nil)
        let secondModalWindow = NSApplication.shared.modalWindow
        XCTAssertNotNil(secondModalWindow)
        XCTAssertFalse(secondModalWindow === firstModalWindow)

        AppTransition.endModal().perform(on: NSApplication.shared, with: .default, completion: nil)
        XCTAssertTrue(NSApplication.shared.modalWindow === firstModalWindow)

        AppTransition.endModal().perform(on: NSApplication.shared, with: .default, completion: nil)
        XCTAssertNil(NSApplication.shared.modalWindow)
    }

    /// Schedules `block` to run inside a blocking modal loop: `runModal(for:)` spins
    /// in the modal-panel run loop mode, where default-mode timers never fire.
    private func scheduleDuringModalLoop(after delay: TimeInterval, _ block: @escaping @MainActor () -> Void) {
        let timer = Timer(timeInterval: delay, repeats: false) { _ in
            MainActor.assumeIsolated { block() }
        }
        RunLoop.main.add(timer, forMode: .modalPanel)
    }

    /// Prevents a hung test run if the modal loop never services the stop timer:
    /// the safety abort ends the loop with `.abort` so assertions fail instead.
    private func scheduleModalSafetyAbort() -> Timer {
        let timer = Timer(timeInterval: 3, repeats: false) { _ in
            MainActor.assumeIsolated { NSApplication.shared.abortModal() }
        }
        RunLoop.main.add(timer, forMode: .modalPanel)
        return timer
    }

    func testRunModalBlocksUntilStoppedAndDeliversResponse() {
        let safetyAbortTimer = scheduleModalSafetyAbort()
        defer { safetyAbortTimer.invalidate() }

        var windowWasModalDuringLoop = false
        scheduleDuringModalLoop(after: 0.05) {
            windowWasModalDuringLoop = NSApplication.shared.modalWindow != nil
            AppTransition.stopModal(withCode: .OK).perform(on: NSApplication.shared, with: .default, completion: nil)
        }

        var modalResponse: NSApplication.ModalResponse?
        var completed = false
        AppTransition.runModal(TestViewController(), onEnd: { modalResponse = $0 }).perform(on: NSApplication.shared, with: .default) {
            completed = true
        }

        XCTAssertTrue(completed)
        XCTAssertTrue(windowWasModalDuringLoop)
        XCTAssertEqual(modalResponse, .OK)
        XCTAssertNil(NSApplication.shared.modalWindow)
    }

    func testRunModalStopsWhenWindowClosedDirectly() {
        let safetyAbortTimer = scheduleModalSafetyAbort()
        defer { safetyAbortTimer.invalidate() }

        scheduleDuringModalLoop(after: 0.05) {
            NSApplication.shared.modalWindow?.close()
        }

        var modalResponse: NSApplication.ModalResponse?
        AppTransition.runModal(TestViewController(), onEnd: { modalResponse = $0 }).perform(on: NSApplication.shared, with: .default, completion: nil)

        XCTAssertEqual(modalResponse, .cancel)
        XCTAssertNil(NSApplication.shared.modalWindow)
    }

    /// Closes only the popover anchored in the context window. Closing animates, so the
    /// check waits for the closed popover's window to leave the screen.
    func testClosePopoverInContextWindowLeavesOtherWindowsPopoverOpen() throws {
        let firstHostViewController = TestViewController()
        let firstWindow = NSWindow(contentViewController: firstHostViewController)
        firstWindow.isReleasedWhenClosed = false
        firstWindow.setFrame(NSRect(x: 0, y: 0, width: 300, height: 300), display: true)
        firstWindow.orderFrontRegardless()
        defer { firstWindow.close() }
        let firstWindowController = NSWindowController(window: firstWindow)

        let secondHostViewController = TestViewController()
        let secondWindow = NSWindow(contentViewController: secondHostViewController)
        secondWindow.isReleasedWhenClosed = false
        secondWindow.setFrame(NSRect(x: 400, y: 0, width: 300, height: 300), display: true)
        secondWindow.orderFrontRegardless()
        defer { secondWindow.close() }

        guard firstWindow.isVisible, secondWindow.isVisible else {
            throw XCTSkip("Window server unavailable; cannot order windows in this environment.")
        }

        let firstPopoverContent = TestViewController()
        AppTransition
            .popover(firstPopoverContent, relativeTo: firstHostViewController.view.bounds, of: firstHostViewController.view, preferredEdge: .minY)
            .perform(on: NSApplication.shared, with: .default, completion: nil)
        let secondPopoverContent = TestViewController()
        AppTransition
            .popover(secondPopoverContent, relativeTo: secondHostViewController.view.bounds, of: secondHostViewController.view, preferredEdge: .minY)
            .perform(on: NSApplication.shared, with: .default, completion: nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        guard firstPopoverContent.view.window?.isVisible == true, secondPopoverContent.view.window?.isVisible == true else {
            throw XCTSkip("Popovers did not attach; this environment cannot display popovers.")
        }
        defer { AppTransition.closePopover().perform(on: NSApplication.shared, with: .default, completion: nil) }

        SceneTransition.closePopoverInContextWindow().perform(on: firstWindowController, with: .default, completion: nil)
        let closeDeadline = Date().addingTimeInterval(2.0)
        while firstPopoverContent.view.window?.isVisible == true, Date() < closeDeadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }

        XCTAssertNotEqual(firstPopoverContent.view.window?.isVisible, true, "The context window's popover must close.")
        XCTAssertEqual(secondPopoverContent.view.window?.isVisible, true, "A popover in another window must stay open.")
    }

    func testGlobalPopoverShowsAndCloses() throws {
        let hostViewController = TestViewController()
        hostViewController.view.frame = NSRect(x: 0, y: 0, width: 200, height: 200)
        let hostWindow = NSWindow(contentViewController: hostViewController)
        hostWindow.isReleasedWhenClosed = false
        NSApplication.shared.activate(ignoringOtherApps: true)
        hostWindow.makeKeyAndOrderFront(nil)
        defer { hostWindow.close() }
        guard hostWindow.isVisible else {
            throw XCTSkip("Window server unavailable; cannot order windows in this environment.")
        }

        let popoverContentViewController = TestViewController()
        var completed = false
        AppTransition.popover(popoverContentViewController, relativeTo: hostViewController.view.bounds, of: hostViewController.view, preferredEdge: .minY).perform(on: NSApplication.shared, with: .default) {
            completed = true
        }
        XCTAssertTrue(completed)
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        guard popoverContentViewController.view.window != nil else {
            throw XCTSkip("Popover did not attach; this environment cannot display popovers.")
        }

        AppTransition.closePopover().perform(on: NSApplication.shared, with: .default, completion: nil)
        // Closing animates; poll until the content view detaches from the popover window.
        let closeDeadline = Date().addingTimeInterval(2.0)
        while popoverContentViewController.view.window != nil, Date() < closeDeadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        XCTAssertNil(popoverContentViewController.view.window)
    }
}

#endif
