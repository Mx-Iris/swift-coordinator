# Migrating to swift-coordinator

swift-coordinator 0.1.0 replaces two libraries:

- **CocoaCoordinator** (AppKit). The architecture is the same. The deprecated API is gone, and the modules have new names. See [From CocoaCoordinator](#from-cocoacoordinator).
- **XCoordinator** (UIKit). The code is adapted from the unreleased 3.0 of XCoordinator and uses the vocabulary of the AppKit side, so more names have changed, and some behavior. See [From XCoordinator](#from-xcoordinator).

Code that already uses an earlier version of swift-coordinator has less to change:

- On AppKit, the types of transitions, and extensions of `Transition`. See [From swift-coordinator 0.2.0](#from-swift-coordinator-020).
- On UIKit, code written for 0.1.0 may need a constraint in extensions of `Transition` and in generic code. Coordinators and routes stay as they are. See [From swift-coordinator 0.1.0](#from-swift-coordinator-010), also for one thing that behaves differently on AppKit since then.

The library needs macOS 12, iOS 15, tvOS 15, Mac Catalyst 15 or visionOS 1, and Swift 6.4 (Xcode 27).

## From CocoaCoordinator

Upgrade to CocoaCoordinator 0.6.0 first and fix its deprecation warnings: everything deprecated there does not exist here, and the warnings name the replacements. After that, only the first seven rows of the table are left to do. CocoaCoordinator has no warnings for those.

| CocoaCoordinator | swift-coordinator |
|---|---|
| Package `CocoaCoordinator` | Package `swift-coordinator` |
| `import CocoaCoordinator` | `import AppKitCoordinator`, or `import SwiftCoordinator` in code that only uses routes and routers |
| `import RxCocoaCoordinator` | `import RxCoordinator` |
| `parent` and `children` as `any Coordinating` | `CoordinatorNode` |
| `ReactiveCoordinator<Route, Transition>` and its `base` | `ReactiveCoordinator<Route>`. `base` is not public any more; keep the coordinator itself |
| `TransitionContext`, `ContextPresentationHandler` | No replacement. Use `PresentationHandler` |
| `Transition<Void, MyViewController>`, `Transition<MyWindowController, MyViewController>`, `ViewTransition`, `BasicSceneTransition` | One parameter, `Transition<MyViewController>` or `Transition<MyWindowController>`. See [From swift-coordinator 0.2.0](#from-swift-coordinator-020) for this and for what follows from it |
| `contextTrigger(_:with:completion:)` | `trigger(_:with:completion:)` |
| A router that implements `contextTrigger` | Implement `trigger(_:with:completion:)`. Its completion takes no argument |
| `mode: .asSheet`, `.asModalWindow` | `mode: .sheet`, `.modalWindow` |
| `mode: .asPopover(relativeToRect:ofView:preferredEdge:behavior:)` | `mode: .popover(relativeTo:of:preferredEdge:behavior:)` |
| `mode: .animator(animator:)` | `mode: .animator(_:)` |
| `NSViewController.PresentationMode` | `ViewPresentationMode` |
| `NSViewController.present(onRoot:_:mode:options:completion:)`, `dismiss(toRoot:completion:)` | The `present`, `presentOnRoot`, `dismiss` and `dismissToRoot` transitions |
| `.select(index:)`, `.remove(at:)` | `.selectItem(at:)`, `.removeItem(at:)` |
| `.expand(itemAt:)`, `.collapse(itemAt:)` | `.expandItem(at:)`, `.collapseItem(at:)` |
| `.route(on: coordinator, to: route)` | `.route(route, on: coordinator)` |
| `Transition(presentables:) { windowController, viewController, options, completion in … completion?() }` | `Transition(presentables:) { context, completion in … completion() }` |
| `Container` | Pass the `NSView` or `NSViewController` to `embed(_:in:)` or `transition(to:in:options:)` |
| `TransitionPerformer` | `Coordinating` |
| `registerParent(_:)`, `unregisterParent()` | `addChild(_:)`, `removeChild(_:)`, `removeFromParent()` |
| `removeAllChild()`, `removeAllChild(with:)` | `removeAllChildren()`, `removeAllChildren(of:)` |
| `identifer` | `identifier` |
| `init(…initialTranstion:)` | `init(…initialTransition:)` |
| `coordinator.rx.didCompleteTransition()` | `coordinator.rx.completedRoutes` |

### What behaves differently

- **A child is kept while a transition is about to show it.** Before, another route that finished in the meantime could remove it.
- **A coordinator has one parent.** `addChild(_:)` moves it from the one it had, together with its own children; before, it was in the `children` of both. A transition does not move a coordinator that has a parent already, except to the scene coordinator whose window `.show(_:)` gives it to as its content. And `.route(_:on:)` no longer adds what the route shows to the coordinator performing it, only to the one it hands over to.
- **Routes are not isolated to the main actor.** `Routable` requires only `Sendable`, so the `Equatable` and `Codable` conformances of a route work on any thread.
- **Completion handlers are isolated to the main actor.** `PresentationHandler` is `@MainActor () -> Void`.
- **`trigger` keeps the coordinator alive until the transition has ended.** When its last owner lets go of it in the meantime, for example because it closes itself, the completion and `completeTransition(for:)` are now called all the same. Before, neither was.
- **`.show(_:)` of a view controller, and `setRoot(for:)`, dismiss what the previous content presents,** its children included. Before, a sheet stayed on screen where no `.dismiss()` reached it.
- **`.transition(to:in:options:)` honors `duration`.** Before, it ignored the duration of the `TransitionOptions`.
- **Saved window state is not carried over.** With the `StateRestoration` trait, the names in the archive have changed. Windows saved by a version of your app built with CocoaCoordinator are not restored on the first launch after the update.

## From XCoordinator

The UIKit code is adapted from commit `1d35f8b` of [MxIris-Library-Forks/XCoordinator](https://github.com/MxIris-Library-Forks/XCoordinator), a fork of the unreleased 3.0 of [QuickBirdEng/XCoordinator](https://github.com/QuickBirdEng/XCoordinator).

The table refers to that unreleased 3.0. In 2.x some of the old names differ, for example `StrongRouter`, `WeakRouter` and `UnownedRouter`, which `any Router<Route>` with `weak` or `unowned` replaces.

### Names

| XCoordinator | swift-coordinator |
|---|---|
| `import XCoordinator` | `import UIKitCoordinator`, or `import SwiftCoordinator` in code that only uses routes and routers |
| `import XCoordinatorRx` | `import RxCoordinator` |
| `Route` (the protocol) | `Routable` |
| `RouteType` | `Route` |
| `TransitionType` | `Transition` |
| `RootViewController` | `Target` in transitions, `Transition.Target` in coordinators |
| `Coordinator` (the protocol) | `Coordinating` |
| `BaseCoordinator<RouteType, TransitionType>` | `ViewCoordinator<Route, Transition>` |
| `ViewCoordinator<RouteType>` | `ViewCoordinator<Route, BasicViewTransition>` |
| `ViewTransition` | `BasicViewTransition` |
| `any Presentable` as the parameter of a transition | `any ViewPresentable` |
| `PresentationHandler` as `() -> Void` | `PresentationHandler` as `@MainActor () -> Void` |
| `contextTrigger(_:with:completion:)` | `trigger(_:with:completion:)` |
| `await router.trigger(route)` | `await router.triggerAndWait(route)` |
| `viewController` and `router(for:)` in a router of your own | Remove them. A router has nothing to do with view controllers |
| `Animation` | `ViewControllerAnimation`. Calls such as `animation: .default` stay the same |

### Transitions and coordinators

| XCoordinator | swift-coordinator |
|---|---|
| `extension Transition where RootViewController: …` | `extension Transition where Target: …` |
| `extension Transition { … }` with view controller transitions of your own | `extension Transition where Target: UIViewController { … }`. A transition is not always performed on a view controller here, so `.present`, `.dismiss`, `.show`, `.embed` and `context.viewController` need the constraint |
| `Transition(presentables: [], animationInUse: nil) { rootViewController, options, completion in … completion?() }` | `Transition { context, completion in … completion() }`, with `context.viewController` and `context.options` |
| `animationInUse:` | `animation:` |
| `ViewCoordinator(rootViewController:)` without an initial route | `ViewCoordinator(rootViewController:initialRoute: nil)`. `initialRoute` has no default value any more |
| `coordinator.setRoot(for: window)` | Unchanged. Or let a `SceneCoordinator` make the window, and show the coordinator with `.show(_:)`; see [Windows](#windows) |
| `.select(index:)` | `.selectItem(at:)` |
| `TabBarCoordinator(tabs:select:)` with an `Int` | `TabBarCoordinator(tabs:selectItemAt:)` |
| `PageCoordinator(pages:…)` with the default `rootViewController` | Unchanged: the initializer that takes a `transitionStyle` creates the page view controller. The initializer that takes a `rootViewController` has no default for it any more |
| `Container` | Pass the `UIView` or `UIViewController` to `embed(_:in:)` |
| `chain(routes:)` | `.multiple(routes.map(prepareTransition))` |
| `addChild(_:)`, `removeChild(_:)` with any presentable | Coordinators only |
| `registerParent(_:)`, `childTransitionCompleted()` | Remove them. The coordinator tree sets the parent and removes children itself |
| `TabBarAnimationDelegate` | Not public. Set your delegate as `TabBarCoordinator.delegate` |
| `NavigationAnimationDelegate.setupPopGestureRecognizer(for:)`, `handleInteractivePopGestureRecognizer(_:)` and `gestureRecognizerShouldBegin(_:)` | Not available. Override `velocityThreshold` or `transitionProgressThreshold` to change when swiping back succeeds |

### Windows

A scene delegate that makes the window itself works as before. It retains the window and the coordinator, and calls:

```swift
coordinator.setRoot(for: window)
```

XCoordinator has no coordinator for the window or its scene. Here a `SceneCoordinator` can take them over, so that a route can replace the content of the window or close the scene. It makes the window, and its initial route shows the coordinator:

```swift
case .library:
    return .show(LibraryCoordinator())
```

The scene delegate then creates and retains only the scene coordinator, and is released with it when the scene disconnects. An `AppCoordinator` above it opens, activates and closes scenes. The [README](../README.md#uikit) has a complete example.

Coordinators of your own that are called `AppCoordinator` or `SceneCoordinator` can keep their names: inside your module they hide those of the library, which are then `UIKitCoordinator.AppCoordinator` and `UIKitCoordinator.SceneCoordinator`.

### Animations

| XCoordinator | swift-coordinator |
|---|---|
| `StaticTransitionAnimation(duration:performAnimation:)` | Unchanged |
| `InteractiveTransitionAnimation(duration:transition:generateInteractionController:)` | `InteractiveTransitionAnimation(duration:performAnimation:makeInteractionController:)` |
| `InteractiveTransitionAnimation(transitionAnimation:generateInteractionController:)` | `InteractiveTransitionAnimation(_:makeInteractionController:)` |
| `InterruptibleTransitionAnimation(duration:generateAnimator:generateInteractionController:)` | `InterruptibleTransitionAnimation(duration:makeInterruptibleAnimator:makeInteractionController:)` |
| `generateInteractionController()` | `makeInteractionController()` |
| `generateInterruptibleAnimator(using:)` | `makeInterruptibleAnimator(using:)` |
| Overriding `InteractiveTransitionAnimation.interactionController` | Not possible any more. Override `makeInteractionController()` |

The parameter for the interaction controller is optional everywhere and defaults to a `UIPercentDrivenInteractiveTransition`. The closures run on the main actor.

### What was not carried over

| XCoordinator | Use instead |
|---|---|
| Deep links: `deepLink(_:_:)`, `DeepLink` | `.multiple` with one `.trigger(_:on:)` for each route, naming the router that handles it |
| Peek: `RegisterPeek` | UIKit's `UIContextMenuInteraction`, triggering a route from its delegate |
| `BasicCoordinator` and its typealiases | A subclass that overrides `prepareTransition(for:)`. For the initial route of `.presented`, override `presented(from:)` and trigger the route there |
| The result builder, `prepare(for:)`, and components such as `Push`, `Pop` and `Present` | The factory methods: `.push(_:)`, `.pop()`, `.present(_:)`, … |
| `Run` | `.perform { }`. For asynchronous work, a `Transition` closure that calls its completion when the work is done |
| `Redirect` | `.route(_:on:)`. Unlike `Redirect`, it reports the route to the coordinator's `completeTransition(for:)` |
| `XCoordinatorCombine`: `triggerPublisher(_:with:)`, `publishers` | `triggerAndWait(_:with:)`, or a `Future` around `trigger(_:with:completion:)` |
| `router.rx.trigger(_:with:)` returning an `Observable` | `router.rx.trigger(_:)`, which is a `Binder`. To continue after the transition, use the completion of `trigger`, `triggerAndWait`, or `coordinator.rx.completedRoutes` |

A deep link becomes, for example:

```swift
case .openArticle(let identifier):
    return .multiple(
        .trigger(.articles, on: self),
        .trigger(.article(identifier), on: articlesCoordinator)
    )
```

`.trigger(_:on:)` prepares its transition when its turn comes. `.route(_:on:)` prepares it at once, when the chain is created, so it cannot depend on what an earlier step does.

### What behaves differently

- **The initial route runs in the initializer.** XCoordinator postponed it until the app had a key window. Now it always runs before `init` returns, without animation, so:
  - it cannot be a `present`, which needs a window. Trigger such a route after `setRoot(for:)`;
  - whatever `prepareTransition(for:)` uses must be set up before `super.init`;
  - `completeTransition(for:)` is called for it, which XCoordinator did not do.
- **Children are added before a transition, not after it**, and are not removed while it runs. In `prepareTransition(for:)` they are not children yet; in the transition's closure they are.
- **A coordinator has one parent.** `addChild(_:)` moves it from the one it had, together with its own children. A transition leaves a coordinator that has a parent already where it is. Only a `SceneCoordinator` takes one over, with `.show(_:)`, because what becomes the content of its window belongs to it. When the scene disconnects, that coordinator leaves the tree together with the scene coordinator, and its own children are removed. To keep it for another window, retain it yourself, and add it and its children again with `addChild(_:)` after that.
- **A transition completes even when UIKit refuses to present.** XCoordinator never called the completion then, and the rest of a `.multiple` chain did not run. Now a warning is logged and the chain goes on. `presented(from:)` is not called.
- **`presented(from:)` is called again after a push and a present**, as in XCoordinator 2.x. It arrives before the transition's completion. If you worked around the missing call, remove the workaround.
- **View controllers have to ask for `presented(from:)`.** Declare `PresentationObserving` on the view controller. Coordinators keep overriding the method.
- **`embed` replaces what is embedded.** View controllers embedded in the same view before are removed. Pass `replacing: false` to keep them.
- **`.route(_:on:)` reports the route.** The coordinator it hands over to now gets `completeTransition(for:)`, which XCoordinator did not call.
- **An interactive transition reports its route.** `completeTransition(for:)` is called when it finishes, but not when it was cancelled. The `completion` given to `registerInteractiveTransition` is called in both cases.
- **Outside a window, changes to a navigation stack or to pages are not animated.** UIKit would otherwise put them off until the view controller is in a window.
- **`removeChild(_:)` compares identity.** XCoordinator compared view controllers, so it also removed other children with the same one. It no longer removes any other children that have left the screen; call `removeChildrenIfNeeded()` for that.
- **Coordinators that share a navigation controller** share one `delegate`, too. The child stays until you call `removeFromParent()`.
- **An animation needs a transition.** Pushing a view controller on the navigation controller yourself uses UIKit's animation, even if you set a `ViewControllerAnimation` as its `transitioningDelegate`. Popping it uses the dismissal animation in any case. Keeping the delegate ready for such a push would disable UIKit's gestures for swiping back.
- **The velocity needed to swipe back** depends on the width of the navigation controller's view, not on the width of the screen.

## From swift-coordinator 0.2.0

On UIKit nothing changes. On AppKit, `Transition` has one generic parameter instead of two, as on UIKit: `Target`, the type of what the transition is performed on. That is the view controller of a `ViewCoordinator`, the window controller of a `SceneCoordinator`, or the application.

| 0.2.0 | Now |
|---|---|
| `Transition<Void, MyViewController>`, `ViewTransition<MyViewController>` | `Transition<MyViewController>` |
| `Transition<MyWindowController, MyViewController>`, `SceneTransition<MyWindowController, MyViewController>` | `Transition<MyWindowController>` |
| `BasicSceneTransition` | `SceneTransition` |
| `AppTransition` | Unchanged. It stands for `Transition<NSApplication>` now |
| `extension Transition where ViewController: …`, `extension Transition where WindowController: …` | `extension Transition where Target: …` |
| `extension Transition where WindowController: …, ViewController: …` | One of the two: `where Target:` with the class of what the transition changes. If that is the content of the window, perform it with `.perform(_:on:)` |
| `extension Transition { … }` that uses `context.windowController` or `context.viewController` | Add `where Target: NSWindowController` or `where Target: NSViewController`. Without the constraint the context has only `target` |
| `guard let viewController = context.viewController else { … }` | `context.viewController`. It is not optional any more, and neither is `context.windowController` |
| `context.viewController` in a transition for a window | `context.windowController.contentViewController` |
| `transition.perform(on: nil, in: viewController, with:completion:)` | `transition.perform(on: viewController, with:completion:)` |
| `.perform(transition, on: windowController, in: viewController)` | `.perform(transition, on: windowController)` or `.perform(transition, on: viewController)`, whichever the transition is for |
| `associatedtype` `WindowController` and `ViewController` of `TransitionProtocol`, in a type of your own or in generic code | `Target`, and `perform(on:with:completion:)`. A generic subclass of `ViewCoordinator` needs `where MyTransition.Target: NSViewController`, one of `SceneCoordinator` `where MyTransition.Target: NSWindowController` |
| A subclass of `Coordinator<MyRoute, AppTransition>` | A subclass of `AppCoordinator<MyRoute>`, or a type that conforms to `Router` when it only hands routes on. `Coordinator` itself can no longer be subclassed outside the library |

### Containers inside a window

The coordinator of a window could perform the transitions of a split or tab view controller on the window itself, because the second parameter named the type of its content. Now it says which view controller it means:

```swift
// 0.2.0
.set(sidebar: sidebarCoordinator, content: editorCoordinator, inspector: inspectorCoordinator)

// Now
.perform(.set(sidebar: sidebarCoordinator, content: editorCoordinator, inspector: inspectorCoordinator), on: splitViewController)
```

The same goes for the transitions you have written for a container yourself: once their extension says `where Target: MyTabViewController`, the coordinator of the window calls them with `.perform(_:on:)`. And for `embed(_:in:)`, `transition(to:in:options:)` and `removeEmbedded(_:)`, which belong to the view controller that contains the view:

```swift
.perform(.embed(detailCoordinator, in: detailView), on: contentViewController)
```

`present`, `presentOnRoot`, `dismiss` and `dismissToRoot` need no such change. They work on any content.

### What behaves differently

- **In the coordinator of a window, `present` and `dismiss` use the content the window has when their turn comes.** Before, the coordinator read the content once, before the first step of a `.multiple` chain. So `.multiple(.show(newContent), .present(page, mode: .sheet))` presented from the content that had just been replaced, unless the window had none before. Now it presents from the new content, and `.dismiss()` after `.show(_:)` closes what the new content presents.
- **`dismiss` in a window without content logs a warning.** It completes as before.

## From swift-coordinator 0.1.0

On UIKit, a transition can now be performed on a window scene or the application too, not only on a view controller. So the generic parameter of `Transition`, and the associated type of `TransitionProtocol`, are called `Target` instead of `ViewController`. `context.viewController` stays.

| 0.1.0 | Now |
|---|---|
| `extension Transition where ViewController: …` | `extension Transition where Target: …`. The old name still compiles, with a warning that offers the fix. It will be removed before 1.0 |
| `extension Transition { … }` that uses `.present`, `.dismiss`, `.show`, `.embed` or one of their variants, or `context.viewController` | `extension Transition where Target: UIViewController { … }`. Without the constraint it does not compile, because these exist only for transitions on a view controller. `.multiple`, `.route`, `.trigger`, `.perform` and `.none` need none |
| `where SomeTransition.ViewController == …` in code that is generic over `TransitionProtocol` | `where SomeTransition.Target == …`. The old name does not compile |
| `class MyCoordinator<SomeTransition: TransitionProtocol>: ViewCoordinator<MyRoute, SomeTransition>` | Add `where SomeTransition.Target: UIViewController` |
| A type of your own that implements `TransitionProtocol`, and names its `ViewController` | Name it `Target`. Where only `perform(on:with:completion:)` tells the type, there is nothing to change |

`ViewCoordinator` now inherits from `Coordinator`, which it shares with the new `SceneCoordinator` and `AppCoordinator`. Subclasses and their overrides stay the same.

### What behaves differently

- **On AppKit, a `SceneCoordinator` takes over the coordinator that `.show(_:)` makes the content of its window,** also from another parent, and together with its own children. Before, a coordinator that the previous content had presented stayed with the coordinator of that content. It was removed along with it, and released unless something else retained it, while its content was on screen. The new `SceneCoordinator` on UIKit does the same. No other transition moves a coordinator that has a parent.

  So when the window closes, that coordinator leaves the tree together with the scene coordinator, and its own children are removed. To keep it for another window, retain it yourself, and once the window has closed, add it to a coordinator again with `addChild(_:)`, and its children to it.

- **On UIKit, `setRoot(for:)` tells a new root that is still presented later,** for example a sign-in flow that takes over the window from the content that presented it. It gets `presented(from:)` once its presentation has ended, not before `setRoot(for:)` returns. Before, UIKit refused or dismissed what it presented there. Every other root is still told before the method returns.

## `Transition<…>` inside a coordinator

In a coordinator class, `Transition` is the class's generic parameter and hides the struct of the same name. This does not compile:

```swift
final class MapCoordinator: ViewCoordinator<MapRoute, Transition<MapViewController>> {
    // error: cannot specialize non-generic type
    override func prepareTransition(for route: MapRoute) -> Transition<MapViewController> { … }
}
```

Use a typealias declared outside the class:

```swift
typealias MapTransition = Transition<MapViewController>

final class MapCoordinator: ViewCoordinator<MapRoute, MapTransition> {
    override func prepareTransition(for route: MapRoute) -> MapTransition { … }
}
```

The library has typealiases for the common cases: `BasicViewTransition`, `SplitTransition`, `SceneTransition` and `AppTransition` on both platforms, `TabTransition` on AppKit, and `NavigationTransition`, `TabBarTransition` and `PageTransition` on UIKit.
