# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

swift-coordinator is one coordinator library for AppKit and UIKit. The AppKit side was CocoaCoordinator; the UIKit side is adapted from XCoordinator and uses the AppKit side's vocabulary.

## Build & Test Commands

Every test command runs under a time limit, because a run can hang instead of failing: a transition that drops its completion leaves an awaiting test waiting forever, and `xcodebuild` may not exit after a test process has crashed. macOS has no `timeout`, so `perl` sets an alarm (in seconds) and becomes the command.

```bash
# macOS, both trait configurations
perl -e 'alarm shift @ARGV; exec @ARGV' 900 swift test
perl -e 'alarm shift @ARGV; exec @ARGV' 900 swift test --traits StateRestoration

# UIKit tests that need no window: the package on Mac Catalyst, without a simulator
perl -e 'alarm shift @ARGV; exec @ARGV' 600 xcodebuild test \
    -scheme swift-coordinator-Package -destination 'platform=macOS,variant=Mac Catalyst' \
    -only-testing:SwiftCoordinatorTests -only-testing:UIKitCoordinatorTests -only-testing:RxCoordinatorTests \
    CODE_SIGNING_ALLOWED=NO

# UIKit tests that need a window: hosted by a minimal app, which shows windows on this Mac
perl -e 'alarm shift @ARGV; exec @ARGV' 600 xcodebuild test \
    -project TestHost/TestHost.xcodeproj -scheme TestHost -destination 'platform=macOS,variant=Mac Catalyst'

# Compile for a platform nothing runs on (iOS, tvOS, visionOS)
xcodebuild build -scheme swift-coordinator-Package -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO

# The example apps
xcodebuild build -scheme AppKitExample -destination 'platform=macOS'
xcodebuild build -scheme UIKitExample -destination 'generic/platform=iOS Simulator'
```

- Run macOS both ways: code behind `#if StateRestoration` is invisible to a plain `swift build`, and the plain build must stay free of FrameworkToolbox. Building with the trait rewrites `Package.resolved`; do not commit that.
- `swift test` on macOS compiles the UIKit tests to nothing, and Catalyst does the same with the AppKit tests. A change to a shared module needs both.

## Package Structure

| Target | Depends on | Purpose |
|---|---|---|
| `SwiftCoordinator` | — | Routing only: `Routable`, `Router`, `TransitionOptions`, `PresentationHandler`. Product |
| `CoordinatorSupport` | `SwiftCoordinator` | What both platform modules share: `CoordinatorNode`, `Presentable`, `PresentationObserving`, `CompletionGuard`, `WindowContent`. Not a product; the platform modules re-export it |
| `AppKitCoordinator` | both of the above; `ObjCRuntimeToolbox` (FrameworkToolbox) only on macOS with the `StateRestoration` trait | AppKit coordinators and transitions. Product |
| `UIKitCoordinator` | `SwiftCoordinator`, `CoordinatorSupport` | UIKit coordinators and transitions. Product |
| `RxCoordinator` | `SwiftCoordinator`, both platform modules, RxSwift, RxCocoa | Reactive extensions, the same on both platforms. Product |
| `SwiftCoordinatorTests` | | Router defaults, and the core module's import boundary |
| `AppKitCoordinatorTests` | | Headless; never order windows in unless guarded by `XCTSkip` |
| `UIKitCoordinatorTests` | | Behavior that needs no window; must not create a `UIWindow`, nor touch `UIApplication.shared`, which is `nil` there |
| `RxCoordinatorTests` | | The Rx bindings, without platform branches in the tests themselves |
| `TestHost/` (Xcode project) | the package, by relative path | `UIKitCoordinatorHostedTests`: behavior that needs a window |
| `Examples/` (Xcode project) | the package, by relative path | `AppKitExample` and `UIKitExample`. `Shared` holds their routes and view models, and must import neither AppKit nor UIKit |

- AppKit sources are inside `#if canImport(AppKit) && !targetEnvironment(macCatalyst)`, UIKit sources inside `#if canImport(UIKit)`, so each platform module is empty on the other platform and every target builds everywhere.
- `SwiftCoordinator.xcworkspace` holds the package, `Examples` and `TestHost`. `xcodebuild` uses it by itself in the root folder, and then finds only shared schemes. `swift-coordinator-Package` is therefore one of the workspace's: add a new test target to it too.
- `Exports.swift` in each platform module re-exports the two shared modules with `@_exported import`.
- Minimum systems: macOS 12, iOS 15, tvOS 15, Mac Catalyst 15, visionOS 1. Tools version 6.4. Every target uses the shared `swiftSettings`: the Swift 6 language mode with `ApproachableConcurrency`, `InternalImportsByDefault`, `MemberImportVisibility` and `ExistentialAny`.
- `ReadmeExampleTests.swift` in both platform test targets contains the README's getting-started examples verbatim, `ReadmeAnimationHostedTests.swift` in `TestHost` its custom animation. Change them together.

## Architecture

### Shared

- **`Routable`** — marker protocol for routes, `Sendable` and deliberately not isolated: isolation would bind a route's `Equatable` and `Codable` implementations to the main actor too.
- **`Router<Route>`** — what callers hold, as `any Router<MyRoute>`. One requirement, `trigger(_:with:completion:)`; the shorter `trigger` overloads and `triggerAndWait(_:with:) async` are extensions. It refines `Sendable` but not `Presentable`, so code without user interface can implement it.
- **`CoordinatorNode`** — non-generic `open` base class of every coordinator; inherits `CoordinatorSuperclass`, which is `NSResponder` on macOS and `NSObject` elsewhere. Owns the tree (`parent`, `children`, adding, removing, holding), the pruning policy `open var isRemovableFromParent`, and the completed-route observers. Its `init()` is `package`, so clients can only subclass the platform coordinators.
- **`Presentable`** — base marker for anything a transition can show, and the type of the `presented(from:)` context.
- **`PresentationObserving`** — opt-in callback `presented(from:)`, delivered through `Presentable.notifyPresented(from:)`, which casts dynamically.
- **`CompletionGuard`** — wraps every `Transition.perform` and reports a completion that is called twice or dropped.

Each platform module has its own `Coordinating`, `TransitionProtocol`, `Transition`, `ViewPresentable`, `ViewCoordinator` and `RedirectionRouter` under the same names. `Coordinating` is not shared because its associated `Transition` has different requirements on the two platforms.

### AppKit

- **`Transition<Target>`** — value type around a closure `(Context, completion) -> Void`, for the one object it is performed on: a view controller, a window controller or the `NSApplication`. `Context.target` is never optional; constrained extensions name it `viewController`, `windowController` and `application`. There is no `window` on purpose: reading `NSWindowController.window` loads it. `present` and `dismiss` on a window controller go through `performOnContent(_:)`, which reads `contentViewController` *when performed*, so a later `.multiple` step sees what an earlier one installed. Transitions of a container inside the window are written `.perform(_:on:)`. Aliases: `BasicViewTransition`, `SplitTransition`, `TabTransition`, `SceneTransition`, `AppTransition`.
- **`ViewPresentable`** (`viewController: NSViewController`; adopted by `NSViewController`, `ViewCoordinator`, `RedirectionRouter`) and **`WindowPresentable`** (`windowController: NSWindowController`; adopted by `NSWindowController`, `SceneCoordinator`). `NSWindow` is a bare `Presentable`, used as the context in `setRoot(for:)`.
- **`Coordinator<Route, Transition>`** — base class; conforms to `NSUserInterfaceValidations` and by default enables any item whose action it responds to. Its initializers are internal. Each direct subclass overrides the internal `transitionTarget`, which the base initializers already read for the initial transition, so a subclass sets it up before `super.init`. `performTransition` holds, performs and prunes in the base class; the subclasses put `setupNextResponder()` before that.
  - **`ViewCoordinator`** — holds a typed `rootViewController`.
  - **`SceneCoordinator`** — holds a typed `rootWindowController`; the `windowController` witness is type-erased.
  - **`AppCoordinator<Route>`** — works on `AppTransition`, manages several scenes, and inserts itself behind `NSApplication` in the responder chain.
- **State restoration** (`StateRestoration` trait, `Sources/AppKitCoordinator/Restoration/`) — a scene with a `restorationIdentifier` gets its root window marked restorable and its `restorationRoute` (Codable, chosen by the subclass) saved with the window's state; `AppCoordinator.registerSceneRestoration(_:routeType:makeScene:)` maps the identifier to a closure that rebuilds the scene. AppKit collects restorable state only from the window, its delegate, its window controller and its document, so `SceneRestorationEncodingHook` (`@DynamicSubclassHook`) swaps the class of the window controller *instance* to add the route in `encodeRestorableState(with:)`. `SceneRestorationHandler` is the `NSWindowRestoration` class, `SceneRestorationRegistry` the identifier table.

### UIKit

- **`Transition<Target>`** — the same closure shape, around the one object it is performed on: a view controller, a `UIWindowScene` or the `UIApplication`. `Context.target` is never optional; constrained extensions add `viewController`, `windowScene` and `window`, and `application`. It also carries `animation`, which an interactive transition drives. Aliases: `BasicViewTransition`, `NavigationTransition`, `SplitTransition`, `TabBarTransition`, `PageTransition`, `SceneTransition`, `AppTransition`. `Transition.ViewController` is a deprecated alias of `Target`, to be removed before 1.0.
- **`ViewPresentable`** (`viewController: UIViewController`; adopted by `UIViewController`, `ViewCoordinator`, `RedirectionRouter`) and **`ScenePresentable`** (`windowScene: UIWindowScene?`, `nil` for a coordinator whose scene has disconnected; adopted by `UIWindowScene`, `SceneCoordinator`). `UIWindow` is a bare `Presentable`.
- **`Coordinator<Route, Transition>`** — base class: triggering, performing, completed routes. Its `init()` is internal. Each direct subclass overrides the internal `transitionTarget`, the object to perform on, or `nil` when that is gone for good, and calls `performInitialRoute(_:)` or `performInitialTransition(_:)` at the end of its initializers, not from `init()`, which runs before the subclass is set up.
  - **`ViewCoordinator`** — holds a typed `rootViewController`. Subclasses: `NavigationCoordinator`, `SplitCoordinator`, `TabBarCoordinator`, `PageCoordinator`, each generic over `Route` only.
  - **`SceneCoordinator`** — holds a typed `rootWindowScene`, until that disconnects, and the one `window` with its content. Created in the scene delegate, since only the system creates scenes.
  - **`AppCoordinator<Route>`** — works on `AppTransition`; the parent of the scene coordinators, which the scene delegate adds with `addChild(_:)`.
- **Animations** — `ViewControllerAnimation` pairs a presentation and a dismissal `TransitionAnimation`, and is set as the `transitioningDelegate` of the view controller shown. Implementations: `StaticTransitionAnimation`, `InteractiveTransitionAnimation`, `InterruptibleTransitionAnimation`. `ViewCoordinator.registerInteractiveTransition(…)` connects a gesture recognizer.
- **Delegates** — `NavigationAnimationDelegate` (public, subclassable) and `TabBarAnimationDelegate` (internal) are the delegates of the containers. They look up the animation set on the view controller, and forward to the application's delegate.

### Adding a route flow

1. Define a `Routable` enum.
2. Subclass the coordinator for the root: `ViewCoordinator`, `SceneCoordinator` or `AppCoordinator`; on UIKit also `NavigationCoordinator`, `SplitCoordinator`, `TabBarCoordinator` or `PageCoordinator`.
3. Override `prepareTransition(for:)` and return a transition from a factory method.

## Key Invariants (do not break)

### Both platforms

- **The core module imports no user interface framework.** `SwiftCoordinator` must not import AppKit, UIKit, Cocoa or SwiftUI; `CoreBoundaryTests` scans its sources. View models depend on it for exactly this reason.
- **Completion discipline**: a `Transition` closure calls its completion exactly once on every path, guard and early-return paths included. `CompletionGuard` reports violations (assertion in DEBUG, `Logger.fault` otherwise). A dropped completion stalls the rest of a `.multiple` chain.
- **No `async` overload of `trigger`.** An async context prefers async overloads, so existing `trigger` calls without `await` in a `Task` would stop compiling. The async form is `triggerAndWait`.
- **A coordinator has one parent.** `addChild(_:)` moves it from the one it had, with its subtree. Adopted by two, it would lose its subtree and its `parent` as soon as either removed it. A transition adopts only coordinators without a parent, and leaves the others where they are.
  - The exception: what `.show(_:)` makes the content of a scene's window belongs to the scene's coordinator, which takes it over with its subtree before the transition starts. The new content can be a flow that the previous content's coordinator presented and is the parent of. That one leaves the screen and is pruned, and its subtree, the new content's coordinator included, would go with it.
  - `Transition.windowContents` says which presentables that applies to, and `holdChildren(of:takingOver:)` moves them. `.multiple` passes them on. `.route(_:on:)` does not, because the coordinator it hands over to performs the transition and takes them over itself.
  - `.perform(_:on:)` on the window or scene of another coordinator moves nothing: the performing one does not own that window. It can close earlier, and would take the content's coordinator with it. The content's own scene coordinator only gets it through `.route(_:on:)` or `.trigger(_:on:)`.
- **Held coordinators**: before `perform`, a coordinator calls `holdChildren(of:)`, which adopts the transition's coordinators and returns a `ChildHold` on them. In the completion it ends the hold, then prunes, then calls the caller's completion. Without the hold, another route finishing in the meantime prunes a coordinator that has yet to be shown.
  - Each hold is an object of its own, not a count: a transition that ends must not end the hold of another one, also when the coordinator was removed and added again in between. An explicit removal ends all holds at once.
  - Holds are recorded on the held coordinator, so every parent respects them, whichever coordinator performs the transition. `end()` makes the parents prune, because that one may not be among them.
  - A hold is referenced weakly and lapses when it is released, so an abandoned transition holds nothing. Capture it in the completion, and nowhere that outlives the transition.
- **`.route(_:on:)` lists only the coordinator it hands over to** among its `presentables`. That one performs the route's transition and adopts what it shows. On UIKit, `Transition.participants` still names all of them: an interactive transition looks for UIKit's transition coordinator there.
- **`isRemovableFromParent` is the only pruning policy** (besides holds). It must have no side effects: never load a view or a window to answer. `CoordinatorNode` returns `false`; the platform coordinators check whether their content is still in the view or window hierarchy.
- **Every removal goes through `CoordinatorNode.detach(_:)`** (moving to another parent is not one), which ends the holds, clears the child's own subtree and then its `parent`. Children are compared by identity (`===`); `identifier` is only a debugging label.
- **Completed-route reporting**: everything that finishes a route (`trigger`, the initial route, `.route(_:on:)`, on UIKit also an interactive transition that was not cancelled) calls the internal `Coordinating.finishTransition(for:)`: first the `completeTransition(for:)` hook, then `CoordinatorNode.reportCompletedRoute(_:)`, which cannot be overridden. So an override that skips `super` cannot cut observers off. `completedRoutes()` and the Rx relay both register through the observer list.
- **`presented(from:)` must stay off `Presentable`.** View and window controllers adopt `Presentable` in a library extension, and a requirement there binds statically for every subclass, so no subclass implementation would ever be called. Library code goes through `notifyPresented(from:)`, never a direct call. On the coordinators and `RedirectionRouter`, the `PresentationObserving` conformance on the class declaration and the `open func presented(from:)` in the class body are both load-bearing; moved to an extension, overrides stop compiling or stop being reached. Do not make these protocols `@objc`: that adds unprefixed selectors to every system controller and misses generic view controllers. See `docs/PresentationCallbackDispatch.md`.
- **The initial route runs synchronously in the initializer**, so it cannot do what needs a visible window: a sheet or popover on AppKit, any `present` on UIKit. In a UIKit `SceneCoordinator`, whose window exists by then, `.show(_:)` makes it visible.
- **A concrete coordinator's `rx` is declared in a class extension**, of `Coordinator`, for all coordinators of both platforms. Coordinators are `NSObject`s, which RxSwift gives an `rx` through a protocol extension, and `Router` has one in this module. Only a member of the class itself takes precedence over both; in an extension of `Coordinating` it would be ambiguous.
- **Inside a coordinator class, `Transition` is the generic parameter**, which hides the struct. `Transition<X>` does not compile there; use a typealias.

### AppKit

- **Replacing a window's content dismisses what the previous content and its children present, first** (`dismissPresentationsBeforeReplacement(by:)`, for `setRoot(for:)` and `.show(_:)`). Left alone, a sheet stays on screen where no `.dismiss()` reaches it. The new content can be among it, and closing a popover takes its content's view out of whatever window it is in by then. Showing the current content again replaces nothing and dismisses nothing.
- **Several presentations at once**: `presentedViewControllers` is in presentation order, so the topmost is `.last`. Taking `.first` targets the *oldest* one. See `docs/AppKitSemanticsCorrections.md`.
- **Sheet timing**: presenting a sheet is synchronous. The handler of `NSWindow.beginSheet` fires on *dismissal*; it is exposed as `onEnd:` and never gates the transition's completion.
- **Steps of a `.multiple` chain, and the `embed` fallback of `transition(to:in:)`**, are performed with the internal `perform(in:completion:)`, which passes the context on.
- **Pruning checks**: `ViewCoordinator` looks at `presentingViewController`, `presentedViewControllers`, `parent` and `viewIfLoaded?.window`; `SceneCoordinator` at `isVisible || isMiniaturized || sheetParent != nil` on `windowIfLoaded`. A window hidden for reuse counts as removable: its owner retains the coordinator, or overrides `isRemovableFromParent`.
- **Window-close pruning**: `SceneCoordinator` observes `NSWindow.willCloseNotification` and leaves its parent as soon as its window closes, because an idle app may never perform the next transition. The observer is registered for *all* windows and matched against `windowIfLoaded`, since reading `.window` would load it. The check is deferred by one main-actor turn, since the notification fires *before* the window leaves the screen. It respects `isHeld` and `isRemovableFromParent`. Override `rootWindowWillClose()` to opt out.
- **Responder chain**: `setupNextResponder()` is idempotent and applied again before every transition. AppKit may rewrite a view controller's `nextResponder` when its view moves between windows; apps sensitive to the gap can call it from `viewDidAppear` or `windowDidBecomeKey`.
- **`transition(to:in:options:)` is the only correct way to use `NSViewController.transition(from:to:)`**, which raises an exception unless both view controllers are already children of the receiver. The factory adds the incoming one first and detaches the outgoing one on completion. Do not make it a `ViewPresentationMode`; a presentation can never meet that precondition.
- **`TransitionOptions.duration` and `timingFunction` apply only where AppKit hands over the animation**: collapsing and expanding split items, toggling the sidebar or inspector, and, for the duration only, `transition(to:in:options:)`: AppKit has a fixed timing function there, and takes the duration from an animation group around the call, if there is one. `performWithAnimation` runs its changes bare when there is nothing to override, so AppKit's defaults stay in force; `applyAnimationOverrides(to:)` is for transitions that run their own animation group.
- **One popover per window**, not per app (`PopoverRegistry`). `.closePopover()` has no context and closes all; `.closePopoverInContextWindow()` closes one window's and never loads the window.
- **State restoration**, all of it inside `#if StateRestoration`:
  - `@objc(AppKitCoordinatorSceneRestorationHandler)` and `SceneRestorationCoding.routeKey` (`AppKitCoordinatorSceneRestorationRoute`) are part of the saved archive. Renaming either orphans every saved window.
  - The encoding hook must be installed before anything key-value observes the window controller. The check matches `NSKVONotifying_` *anywhere* in the class name, because the KVO subclass of a Swift class is `..NSKVONotifying_<Module>.<Type>`.
  - Restored scenes are kept out of pruning (`isAwaitingRestorationCompletion`, checked first in `isRemovableFromParent`) until one main-actor turn after `NSApplication.didFinishRestoringWindowsNotification`, because their windows are not on screen before that.
  - `invalidateRestorableState()` is called from the completion in `SceneCoordinator.performTransition`, not from `completeTransition(for:)`, which subclasses override without calling `super`.
- **`trigger` captures the coordinator strongly** until the transition ends, so the caller's completion arrives even when the parent drops the coordinator meanwhile.

### UIKit

- **Only `TestHost` may create a `UIWindow`.** Without a host application that brings the test process down. In the hosted tests every wait has a deadline (`HostedTestCase`).
  - `hostWindowScene()` returns the scene the app started with, for windows of a test's own. Do not take one from `connectedScenes`: scenes the test has opened itself, or an earlier run has left open, are among them.
  - `openScene(connecting:)` opens another scene, runs the closure where an app creates its scene coordinator, and closes the scene after the test. It returns the session's identifier: a reference to the scene can keep its windows alive, and hide a leak. It waits until the system has finished opening the scene, because closing it earlier aborts the request, with an error that can arrive during another test. Use `openScene(requestedBy:isRequestFinished:connecting:)` when the test asks for the scene itself.
  - A test that expects a scene, its delegate, its window or the content to be released belongs in `SceneReleaseHostedTests` and is synchronous. On Mac Catalyst two things of the system keep a closed window until the test has ended: an autorelease pool, which an asynchronous test cannot drain, and the event that `NSApplication` has handled last. The helpers there run the main run loop in autorelease pools of their own, and replace that event (`AppKitCurrentEvent`). A failure names everything that is still in memory.
- **`trigger` and `performTransition` capture the coordinator strongly** until the transition ends. A coordinator that dismisses itself is dropped by its parent in the pruning step, often its only owner, and the rest of the completion still has to run.
- **Pruning goes up to the root** (`removeChildrenIfNeededUpToRoot()`): a coordinator that dismisses itself, or is popped by the user, leaves the screen without its parent performing a transition. It runs after each transition and in the navigation controller's `didShow`.
- **A coordinator never becomes a child of its own descendant**: `CoordinatorNode` refuses it, and `holdChildren(of:)` skips the coordinator itself and its ancestors, which `.route(_:on:)` can list among the presentables. Holds on both platforms.
- **UIKit drops the completion handler of what it refuses.** `present` outside a window or while already presenting, and a page change it ignores, never call it. The library must notice and complete the transition itself, with a warning and without `presented(from:)`. A postponed presentation, such as one right after a `dismiss`, looks the same as a refused one when `present` returns (`presentingViewController` is `nil`), so do not decide at that point. `HostSmokeTests` pins this behavior of UIKit.
- **Presenting what is already presented raises an exception**, as do pushing what is on the stack, popping to what is not, and selecting a view controller that is not a tab. Check first, warn and complete.
- **What `.show` and `.showDetail` lead to is found out first** (`showingContainer(for:action:)`), because the container UIKit asks can hand over to another one, or present, with a `nil` completion and without checking anything. A navigation controller passes another navigation controller on to the container around it. A collapsed split view controller without a column style presents for `show`, and has the primary view controller show a detail. Where UIKit would present, the library does. It leaves the choice to UIKit only when nothing public tells: a split view controller's delegate can take over, and a navigation controller in a collapsed one can be allowed to push another.
- **`SceneCoordinator.isRemovableFromParent` looks only at whether the scene has disconnected**, recorded from `UIScene.didDisconnectNotification`. Not at `activationState`: that is `.unattached` while the scene is connecting too, and a coordinator just created would be pruned.
- **After its scene has disconnected, a `SceneCoordinator` must not retain it.** A scene retains its delegate (`UIScene.delegate` is strong), and in an app with a single window the delegate retains the coordinator. With a reference back to the scene, none of them would ever be released, nor the window and its content. So `handleDisconnection(of:)` sets the flag, calls `rootSceneDidDisconnect()`, where overrides can still read the scene, and then sets `rootWindowScene` to `nil`.
  - From then on `transitionTarget` is `nil`: `performTransition` logs a warning, adopts and holds nothing, prunes and completes, so a route still finishes. `.activateScene(_:)` and `.closeScene(_:)` complete with a warning too.
  - The notification is handled once only. The observer is registered for the scene's address, which another scene can get after the release.
- **A scene refers to its coordinator's window only weakly** (`UIWindowScene.coordinatorWindow`, which transitions find the window through, since the key window can be another one). After a scene has disconnected, nothing in the library but the coordinator itself may retain the window: UIKit leaves the content in it, so all of it would stay in memory.
- **A scene request ends with an error or with the release of its error handler.** UIKit reports no success, but releases the handler once it is done with the request. So every request goes through `SceneRequest`, and its `FallbackCompletion` is captured by that handler and nowhere else: another strong reference would keep the release from being noticed. The release is only observed (iOS 26.5 and 27.2, Mac Catalyst 27.2), not documented, so after ten seconds without either the request completes with a warning. That time limit (`FallbackCompletion.expire(after:handler:)`) references the object weakly. The end of closing a scene comes *before* it disconnects.
- **`openScene`, `activateScene` and `closeScene` have no `presentables`.** The coordinator of a new scene does not exist yet, and what is listed is adopted and held: activating a scene would give its coordinator a parent the scene delegate has not chosen, and closing one would keep its coordinator from being pruned.
- **`setRoot(for:)` ends the new root's own presentation first**, for the same reason as on AppKit. UIKit can take the view of a sheet off the screen only after the method has returned, on Mac Catalyst a second time when the sheet's own window is released after the dismissal's completion. The root is set again after that, but not while it presents something itself: that would be dismissed, and a full-screen presentation has only taken the root's view out of the window for as long as it lasts. `UIWindow.putBackView(ofRoot:)` looks again when that has ended, for ten minutes at most, and the transition does not wait for it. The root presents by then when it was made the root twice, and told by one of the two while the other was still waiting.
  - **A new root that is still presented gets `presented(from:)` only after all that**, before the completion; any other one before `setRoot(for:)` returns. A flow that takes over the window and presents something as soon as it is told must be able to: until then UIKit refuses what it presents, or dismisses it as well. It is told once for each `setRoot(for:)` or `.show(_:)`, also when a wait has reached its limit or the scene has disconnected, but not when another root has replaced it.
- **`.show(_:)` on a scene ends only when what the previous content presented is gone**, also when the user had just closed it and the animation is still running. UIKit refuses a second dismissal then, but calls its completion at once, so that does not tell. `ReplacedPresentation` looks at the presentation itself until it has ended, with a limit on every wait: about ten seconds for an animation or for UIKit's answer to a dismissal, a minute while the user drags, two seconds for a window.
  - Find what is presented before setting the new root: UIKit begins to dismiss it by itself in `setRootViewController:`.
  - Wait for a window only when UIKit has made it for the presentation, as for a sheet on Mac Catalyst (`_UISheetHostManagerMac`). Anything else is presented in the presenting view controller's window, which can be one that the application keeps. Nor is it ever the window whose content is replaced, where the presented view is already when `.show(_:)` is called for it a second time.
  - Take the previous root's view off the screen afterwards only when it is still in this window, and neither a child nor presented. The application can have shown it elsewhere in the meantime.
- **Whatever uses `UIApplication.shared` is marked unavailable in app extensions**, for all four platforms: `AppCoordinator` and `SceneTransition.close()`. The rest has to compile with `-application-extension`; no test notices when it does not.
- **Outside a window, navigation stacks and pages change without animation.** UIKit postpones an animated stack change to the next layout pass, which does not come, and later changes with it. The transition would complete before anything has changed, and the coordinator shown would be pruned.
- **UIKit makes changes to a container later, or not at all, while another transition is in progress.** A navigation controller performing a push that cannot be preempted (any custom animation) puts off every change, also one without animation, until that has ended; one being presented may refuse it. The transition coordinator found after the change can then be the earlier transition's. Pushes, pops, `set`, `show`, `showDetail` and tab changes therefore all go through `ContainerChange`, which records the transition coordinators before the change and then decides:
  - in place, and no coordinator of its own (or not animated): complete at once
  - in place, with a coordinator that was not there before: complete when that has ended, also when an interactive one was cancelled
  - not in place: wait for the transition in progress, and look again. UIKit registered its postponed change first, so it has been made by then
  - not in place, and nothing in progress: look again for a few turns of the run loop, because UIKit also puts changes off until the transaction is committed; then warn and complete
  - As long as one is not in place, the library's later changes to the same navigation controller wait (`performAfterPostponedChanges(in:_:)`), and look at the stack only then: UIKit pops what is on top when it gets to it, not what was on top at the call. One that is in place but still animating is not waited for: the stack is known then, and UIKit can often cut its own animations short.
  - Every wait ends. A handler that UIKit releases uncalled counts as called (`FallbackCompletion`), and a coordinator that has ended is never waited for again, since it keeps new handlers without calling them.
  - `presented(from:)` is delivered only for what is then on the stack.
- **`NavigationAnimationDelegate` implements every method of `UINavigationControllerDelegate`** and forwards it, although it does not claim all of them all the time; a test compares it with the SDK's protocol, so a method a new SDK adds fails that test. It claims the two orientation methods only when the application's delegate has them (`responds(to:)`), because UIKit has defaults of its own.
- **`TabBarAnimationDelegate` implements only what it needs** and claims exactly the other methods the application's delegate has, through `responds(to:)` and `forwardingTarget(for:)`: UIKit behaves differently depending on which methods exist.
- **Both containers cache which methods their delegate has** when it is set, and ignore setting the same one again. After the forwarded delegate changes, set the container's delegate to `nil` and back.
- **UIKit refuses its own pop gestures while the navigation controller's delegate implements `navigationController(_:animationControllerFor:from:to:)`**, whatever that returns. (`setDelegate:` records which methods there are; `_shouldUseBuiltinInteractionController` reads that when a touch arrives. The same in iOS 18.7 and 27.) So `NavigationAnimationDelegate` claims the method only when it may be needed: during an animated change with a custom animation, while the top view controller has a custom dismissal, and when the application's delegate or a subclass implements it. The claim is updated before a change, at its end, and in `didShow`. UIKit can ask long after the call that changes the stack, so a change keeps the claim until it has ended. A tab bar controller has no such side effect.
- **Taking over the pop gestures relies on a private action**, `handleNavigationTransition:`, of UIKit's gesture delegate (`InteractivePopGestureHandler`). It happens only while the animation method is claimed or after a custom animation, and is handed back once UIKit has performed an animation of its own (`didShow` without having asked for one) and the claim is gone. When the current delegate does not respond to that selector, whether renamed by UIKit or replaced by the application, the gesture is left alone. Check this on every new major system.
- **Coordinators sharing a navigation controller** share one `NavigationAnimationDelegate`, kept alive by the navigation controller through an associated object. While a coordinator above has the same root view controller, `NavigationCoordinator.isRemovableFromParent` is `false`; the child must be removed explicitly.
- **Coordinators in split view columns and among the pages of a `PageCoordinatorDataSource` are held** (`SplitColumnContents`, `PageCoordinator.holdPageCoordinators(including:)`) for as long as they are there: their view controllers can have neither parent nor window while off screen, and would be pruned. `.show` and `.showDetail` on a split view controller change a column too.
- **`transitioningDelegate` is weak.** The library does not keep a `ViewControllerAnimation` alive; the documentation tells callers to.
- **An interaction controller exists only between `start()` and `cleanup()`.** UIKit makes every transition interactive that has one, so one left behind freezes the next transition. Each `start()` gets one `cleanup()`. Cancelling it before UIKit has asked for it has no effect, so `InteractiveTransition` keeps it and cancels once the interaction has begun. The pop gestures use it too. Before driving, finishing or cancelling, check that the animation still has the same one: another gesture may have started the animation again.

## Transition Factories

### Both platforms, in `Transition+Init.swift` and `Transition+Embed.swift`

- `present`, `presentOnRoot`, `dismiss`, `dismissToRoot`. AppKit takes a `ViewPresentationMode` (`.sheet`, `.modalWindow`, `.popover(relativeTo:of:preferredEdge:behavior:)`, `.animator(_:)`), UIKit a `ViewControllerAnimation?`. The work is done by `presentForTransition` and `dismissForTransition` on the view controller.
- `none`, `multiple`, `route(_:on:)`, `trigger(_:on:)`, `perform(_:)` for code between steps, and `perform` for a transition on another host. `route` prepares its transition when it is created, `trigger` when it is performed.
- `embed(_:in:replacing:)` for a view or a view controller. The parent is the view controller that owns the view, found along the responder chain up to, never past, the window; otherwise the context's. The container is read through closures, so nothing loads before the transition runs.

### AppKit

- `Transition+Init.swift` — `show(_:)` for a `WindowPresentable`, unconstrained so that `AppTransition` can use it
- `Transition+Embed.swift` — `transition(to:in:options:)`, `removeEmbedded`
- `Transition+SplitView.swift` — `set` (a list, or 3 or 4 named columns), `toggleSidebar`, `toggleInspector` (macOS 14), `collapseItem(at:)`, `expandItem(at:)`, `insert(_:kind:at:)`, `removeItem(at:)`
- `Transition+TabView.swift` — `set`, `selectItem(at:)`, `add`, `insert`, `removeItem(at:)`, `remove(_:)`
- `Transition+Window.swift` — `show`, `close`, `makeKeyAndOrderFront`, `orderFront`, `orderOut`, `center`, `cascade(from:)`, `addTabbedWindow`, `selectTabbedWindow`, `removeFromTabGroup`, `beginSheet` (for `WindowPresentable`, `ViewPresentable`, `NSAlert`, `NSSavePanel`), `endSheet`, `endSheetOnTop`, `closePopoverInContextWindow`
- `Transition+Global.swift` — without context, so also on `AppTransition`:
  - `beginModal`, `endModal`: non-blocking sessions, a stack in `ModalWindowManager`
  - `runModal`, `stopModal`, `stopModal(withCode:)`, `abortModal`: a blocking loop. The completion, and so the next step, comes after it ends; closing the window yields `.cancel`
  - `runModal` for an `NSAlert` or `NSSavePanel`. Prefer `beginSheet` when the question belongs to a window
  - `popover`, `closePopover`

### UIKit

- `Transition+Init.swift` — `show(_:)`, `showDetail(_:)`; present when no container handles them
- `Scene/SceneTransition.swift` — `show(_:)` for the content of the window, `close()`, and `present`, `presentOnRoot`, `dismiss`, `dismissToRoot` from the window's root view controller
- `App/AppTransition.swift` — `openScene(userActivity:role:options:)`, `activateScene(_:)`, `closeScene(_:)`
- `Navigation/NavigationTransition.swift` — `push`, `pop`, `pop(to:)`, `popToRoot`, `set`
- `Split/SplitTransition.swift` — `set(_:)`, `set(_:for:)`, `show(_:)` and `hide(_:)` for a column. UIKit reports the end of none, so they complete at once
- `Tab/Transition+TabBar.swift` — `set`, `select(_:)`, `selectItem(at:)`
- `Page/Transition+Page.swift` — `set(_:_:direction:)`

## Rx Bindings

- `router.rx.trigger()` is a `Binder<Route>`, `router.rx.trigger(route)` a `Binder<Void>`: synchronous on the main thread, a hop to the main queue otherwise. `Binder` needs a concrete class as its target and `any Router<Route>` is not one, so a generic helper opens the existential.
- `coordinator.rx` is a `ReactiveCoordinator<Route>`, generic over the route only so that both platforms share it. It offers the same binders, because it hides the router's `rx`, and `completedRoutes`, fed by one `PublishRelay` per coordinator that is registered as a completed-route observer.

## Documentation

- `README.md` — for users of the library.
- `docs/EvolutionMap.html` — one page on how the library got here, where it stands and what comes next. Generated from `docs/EvolutionMap.json`: edit that, and generate the page again after a release or when an item under "next" is done.
- `docs/MigratingToSwiftCoordinator.md` — name tables and changed behavior for code coming from CocoaCoordinator, XCoordinator or an earlier release. Update it when a public name changes.
- `docs/PresentationCallbackDispatch.md` — why `presented(from:)` never reached subclasses, and why the fix is a separate protocol.
- `docs/AppKitSemanticsCorrections.md` — four places where UIKit semantics had been carried over to AppKit by mistake.
- `docs/ReviewAdjudications.md` — review findings that were decided against, with the reasons. Read it before a review and do not report them again.
- `docs/StateRestorationAndDocumentPlan.md` — early notes on state restoration, superseded by proposal 0001, and on `NSDocument` integration, not implemented.
- `docs/architecture-review-2026-06-11.md` — the review the AppKit side's design goes back to.
- `docs/Evolutions/` — proposals for changes headed to `main`, with an index in `README.md`. 0001 to 0003 were written for CocoaCoordinator and use its names; `0004-swift-coordinator.md` covers the move to this library, `0005-uikit-scene-coordinator.md` the scene and application coordinators on UIKit, `0006-example-apps.md` the example apps and the workspace, `0007-appkit-transition-target.md` AppKit's one-parameter `Transition`.

Everything in `docs/` except the migration guide is internal and written in Chinese.
