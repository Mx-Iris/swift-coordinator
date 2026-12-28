# swift-coordinator

A coordinator library for AppKit and UIKit: describe navigation as routes, and let coordinators turn them into window and view controller transitions.

It is the successor of [CocoaCoordinator](https://github.com/Mx-Iris/CocoaCoordinator) on macOS, and adapted from [XCoordinator](https://github.com/quickbirdstudios/XCoordinator) on the UIKit platforms. Coming from either one, start with [Migrating to swift-coordinator](docs/MigratingToSwiftCoordinator.md).

## Requirements

- macOS 12, iOS 15, tvOS 15, Mac Catalyst 15 or visionOS 1
- Swift 6.4 (Xcode 27)

## Installation

Minor releases before 1.0 can contain breaking changes, so stay on one:

```swift
.package(url: "https://github.com/Mx-Iris/swift-coordinator", .upToNextMinor(from: "0.3.0"))
```

To use a version that is not released yet, depend on `branch: "main"` instead.

| Product | Use it in |
|---|---|
| `AppKitCoordinator` | macOS apps |
| `UIKitCoordinator` | iOS, tvOS, visionOS and Mac Catalyst apps |
| `SwiftCoordinator` | View models and other code shared between platforms. Contains routes and routers, and imports neither AppKit nor UIKit |
| `RxCoordinator` | Apps that use RxSwift, in addition to a platform product |

Both platform modules re-export `SwiftCoordinator`, so an app needs one import. On the other platform they compile to an empty module: a target built for both can depend on both, with or without a platform condition.

## Getting started

A route is a value, usually an enum case. A coordinator turns each route into a transition. Everything else holds a router and triggers routes on it.

To see it in an app, open `SwiftCoordinator.xcworkspace` and run `AppKitExample` or `UIKitExample`. [Examples](Examples/README.md) says what to look at.

### AppKit

```swift
import AppKit
import AppKitCoordinator

enum LibraryRoute: Routable {
    case list
    case settings
    case closeSettings
}

final class LibraryCoordinator: SceneCoordinator<LibraryRoute, SceneTransition> {
    init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 320),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: true
        )
        super.init(windowController: NSWindowController(window: window), initialRoute: .list)
    }

    override func prepareTransition(for route: LibraryRoute) -> SceneTransition {
        switch route {
        case .list:
            let listViewController = LibraryViewController()
            listViewController.router = self
            return .show(listViewController)
        case .settings:
            let settingsViewController = SettingsViewController()
            settingsViewController.router = self
            return .present(settingsViewController, mode: .sheet)
        case .closeSettings:
            return .dismiss()
        }
    }
}

final class LibraryViewController: NSViewController {
    weak var router: (any Router<LibraryRoute>)?

    override func loadView() {
        view = NSButton(title: "Settings…", target: self, action: #selector(openSettings))
    }

    @objc private func openSettings() {
        router?.trigger(.settings)
    }
}

final class SettingsViewController: NSViewController {
    weak var router: (any Router<LibraryRoute>)?

    override func loadView() {
        view = NSButton(title: "Done", target: self, action: #selector(finish))
    }

    @objc private func finish() {
        router?.trigger(.closeSettings)
    }
}
```

Create the coordinator in the application delegate and keep it there:

```swift
let libraryCoordinator = LibraryCoordinator()
```

### UIKit

Create a scene coordinator in the scene delegate. It makes the window, and its initial route fills it before the window is first drawn. The app coordinator, kept by the application delegate, is the parent of all scene coordinators and opens further windows:

```swift
import UIKit
import UIKitCoordinator

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene,
              let appDelegate = UIApplication.shared.delegate as? AppDelegate else { return }
        let sceneCoordinator = LibrarySceneCoordinator(windowScene: windowScene, initialRoute: .library)
        appDelegate.appCoordinator.addChild(sceneCoordinator)
        window = sceneCoordinator.window
    }
}

enum SceneRoute: Routable {
    case library
    case close
}

final class LibrarySceneCoordinator: SceneCoordinator<SceneRoute, SceneTransition> {
    override func prepareTransition(for route: SceneRoute) -> SceneTransition {
        switch route {
        case .library:
            return .show(LibraryCoordinator())
        case .close:
            return .close()
        }
    }
}

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    let appCoordinator = LibraryAppCoordinator()
}

enum AppRoute: Routable {
    case newWindow
}

final class LibraryAppCoordinator: AppCoordinator<AppRoute> {
    override func prepareTransition(for route: AppRoute) -> AppTransition {
        switch route {
        case .newWindow:
            return .openScene()
        }
    }
}
```

Inside the window, a coordinator for a container view controller takes over:

```swift
enum LibraryRoute: Routable {
    case list
    case detail(title: String)
    case settings
    case closeSettings
}

final class LibraryCoordinator: NavigationCoordinator<LibraryRoute> {
    init() {
        super.init(initialRoute: .list)
    }

    override func prepareTransition(for route: LibraryRoute) -> NavigationTransition {
        switch route {
        case .list:
            let listViewController = LibraryViewController()
            listViewController.router = self
            return .set([listViewController])
        case .detail(let title):
            let detailViewController = UIViewController()
            detailViewController.title = title
            return .push(detailViewController)
        case .settings:
            let settingsViewController = SettingsViewController()
            settingsViewController.router = self
            return .present(UINavigationController(rootViewController: settingsViewController))
        case .closeSettings:
            return .dismiss()
        }
    }
}

final class LibraryViewController: UIViewController {
    weak var router: (any Router<LibraryRoute>)?

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Settings", primaryAction: UIAction { [weak self] _ in
            self?.router?.trigger(.settings)
        })
    }
}

final class SettingsViewController: UIViewController {
    weak var router: (any Router<LibraryRoute>)?

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in
            self?.router?.trigger(.closeSettings)
        })
    }
}
```

The two delegates replace those of Xcode's app template. Delete the template's storyboard together with the settings that name it, or UIKit makes a window of its own from it. For more than one window, also turn on `UIApplicationSupportsMultipleScenes` in the scene manifest of the Info.plist; `appCoordinator.trigger(.newWindow)` then opens one.

An app with a single window needs no app coordinator. Its scene delegate keeps the scene coordinator itself:

```swift
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var sceneCoordinator: LibrarySceneCoordinator?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let sceneCoordinator = LibrarySceneCoordinator(windowScene: windowScene, initialRoute: .library)
        self.sceneCoordinator = sceneCoordinator
        window = sceneCoordinator.window
    }
}
```

### View models

A view model needs only `SwiftCoordinator`. It holds `any Router<Route>` and does not know which coordinator, or which platform, is behind it:

```swift
import SwiftCoordinator

@MainActor
final class LibraryViewModel {
    private weak var router: (any Router<LibraryRoute>)?

    init(router: any Router<LibraryRoute>) {
        self.router = router
    }

    func select(_ title: String) {
        router?.trigger(.detail(title: title))
    }
}
```

![In MVVM-C, the view model triggers routes on the coordinator, and the coordinator navigates between views](Images/MVVM-C.png)

Hold the router weakly. A coordinator owns the view controllers it shows, directly or through a container, so a strong reference back from one of them, or from its view model, is a cycle.

A router has one requirement, which makes a test double short:

```swift
@MainActor
final class RecordingRouter: Router {
    private(set) var triggeredRoutes: [LibraryRoute] = []

    func trigger(_ route: LibraryRoute, with options: TransitionOptions, completion: PresentationHandler?) {
        triggeredRoutes.append(route)
        completion?()
    }
}
```

Before macOS 13 and iOS 16, Swift cannot use `any Router<LibraryRoute>` as a generic argument, for example as the element of an array. Properties and parameters of that type work on every supported system.

## Triggering routes

```swift
router.trigger(.settings)
router.trigger(.settings, with: TransitionOptions(animated: false))
router.trigger(.settings) { /* the transition has finished */ }
await router.triggerAndWait(.settings)
```

To follow what a coordinator does from outside, iterate the routes it finishes:

```swift
for await route in libraryCoordinator.completedRoutes() {
    analytics.record(route)
}
```

Inside a coordinator, override `completeTransition(for:)`. It does nothing by default, and `completedRoutes()` reports a route whether or not the override calls `super`.

## Transitions

These are available on both platforms:

| Transition | Does |
|---|---|
| `.present(_:…)`, `.presentOnRoot(_:…)`, `.dismiss()`, `.dismissToRoot()` | Present and dismiss view controllers and view coordinators |
| `.embed(_:in:)` | Embeds a view controller in a view or in another view controller |
| `.multiple(_:)` | Performs transitions one after another, each once the previous one has completed |
| `.perform { }` | Runs code between two steps of `.multiple` |
| `.perform(_:on:)` | Performs a transition on another object than the coordinator's, such as a container inside its window |
| `.route(_:on:)`, `.trigger(_:on:)` | Hands over to another coordinator, or to any router |
| `.none()` | Does nothing |

A transition not in the library is a closure. It receives a context, with what the coordinator works on and the options, and a completion. It must call the completion exactly once on every path, early returns included, and after any animation has ended:

```swift
extension Transition where Target: UINavigationController {
    static func scrollToTop() -> Self {
        Self { context, completion in
            let scrollView = context.viewController.topViewController?.viewIfLoaded as? UIScrollView
            scrollView?.setContentOffset(.zero, animated: false)
            completion()
        }
    }
}
```

`Target` is the type of what the coordinator works on, and `context.target` is that object. The context has a name for it by type, too:

| Coordinator | `Target` on AppKit | `Target` on UIKit |
|---|---|---|
| `ViewCoordinator` | A view controller, `context.viewController` | A view controller, `context.viewController` |
| `SceneCoordinator` | A window controller, `context.windowController` | A window scene, `context.windowScene` and `context.window` |
| `AppCoordinator` | The application, `context.application` | The application, `context.application` |

A transition for a split view controller, for example, exists only where that is the target. From the coordinator of the window around it, name it. The compiler takes the type from there:

```swift
.perform(.collapseItem(at: 0), on: splitViewController)
```

A custom transition that shows something passes it as `presentables:` and calls `presentable.notifyPresented(from:)` once it is shown.

### What the library guarantees

- **A completion is called exactly once.** A transition closure that drops its completion or calls it twice is reported: with an assertion in debug builds, with a fault in the log otherwise.
- **Child coordinators manage themselves.** Coordinators a transition shows become children before it starts and stay children while it runs. One that already has a parent stays with it, unless `.show(_:)` makes it the content of a scene's window: the scene coordinator then takes it over, together with its own children. So a flow that the content presents can take over the window. Children that have left the screen are removed when a transition completes, on AppKit also when their window closes, and on UIKit also when their scene disconnects or a navigation controller has shown another view controller.
- **A coordinator has one parent.** `addChild(_:)` moves it from the one it had, together with its own children. What `.route(_:on:)` shows belongs to the coordinator it hands over to.
- **You decide what stays.** A child is removed only when its `isRemovableFromParent` is `true`. Override it to keep a coordinator whose content is off screen on purpose, such as a window hidden for reuse. The override must not load a view or a window.
- **The initial route runs in the initializer**, before it returns. A subclass must set up everything `prepareTransition(for:)` uses before it calls `super.init`.

### Presentation callbacks

A view controller or window controller that wants to know when a transition shows it adopts `PresentationObserving`. Coordinators and `RedirectionRouter` already do, so their subclasses override the method:

```swift
final class DetailViewController: UIViewController, PresentationObserving {
    func presented(from presentable: (any Presentable)?) {
        startObserving()
    }
}

final class DetailCoordinator: ViewCoordinator<DetailRoute, BasicViewTransition> {
    override func presented(from presentable: (any Presentable)?) {
        startObserving()
    }
}
```

A `presented(from:)` in a view controller that does not declare the conformance compiles and is never called.

It is called before the transition's completion. On UIKit, a view controller that is still presented when `.show(_:)` or `setRoot(for:)` makes it the content of a window is told once that presentation has ended, after the call has returned, so that it can present something itself.

## AppKit

| Coordinator | Manages |
|---|---|
| `AppCoordinator` | The application and its windows |
| `SceneCoordinator` | One window, through its window controller |
| `ViewCoordinator` | A view controller inside a window |

Coordinators are part of the responder chain, so a menu or toolbar item can target an action a coordinator implements. By default such an item is enabled whenever the coordinator responds to its action; override `validateUserInterfaceItem(_:)` to decide per item.

In a `SceneCoordinator`, `present` and `dismiss` start at the content view controller the window has when the transition is performed, so a step of `.multiple` can present from what the step before it has shown. `embed` needs a coordinator that works on a view controller, or `.perform(_:on:)`.

Besides the shared transitions there are transitions for windows (`show`, `close`, `center`, `cascade(from:)`, `addTabbedWindow`, …), split view controllers (`set(sidebar:content:inspector:)`, `toggleSidebar`, `collapseItem(at:)`, …), tab view controllers (`set`, `selectItem(at:)`, `insert(_:at:)`, …) and popovers. `.transition(to:in:options:)` replaces embedded content with an animation.

`present` takes a mode: `.sheet`, `.modalWindow`, `.popover(relativeTo:of:preferredEdge:)` or `.animator(_:)`.

The `duration` and `timingFunction` of `TransitionOptions` apply where AppKit hands over control of the animation: split view items, sidebars, inspectors and `.transition(to:in:options:)`, which uses the duration only. Sheets, popovers and modal windows always use the system's animation.

### Choosing a sheet or a modal

| To show | Use | Close with | Completes |
|---|---|---|---|
| A view controller as a sheet, tracked as an AppKit presentation | `.present(viewController, mode: .sheet)` | `.dismiss()` | immediately |
| A view controller in its own sheet window, with a modal response | `.beginSheet(viewPresentable, onEnd:)` | `.endSheet(response:)` | immediately; `onEnd` on dismissal |
| A window controller as a sheet | `.beginSheet(windowPresentable, onEnd:)` | `.endSheet(response:)` or `.endSheet(windowPresentable)` | immediately; `onEnd` on dismissal |
| A view controller in a non-blocking modal window | `.present(viewController, mode: .modalWindow)` or `.beginModal(_:)` | `.dismiss()` or `.endModal()`, respectively | immediately |
| Anything that must be answered before the flow continues | `.runModal(_:onEnd:)` | `.stopModal()`, `.stopModal(withCode:)` or `.abortModal()` | after the modal loop ends |
| A question about one window | `.beginSheet(alert, onEnd:)` | the alert's buttons | immediately; `onEnd` on dismissal |
| A question about the whole app | `.runModal(alert, onEnd:)` | the alert's buttons | after the answer |

The `alert` overloads also take an `NSSavePanel` or `NSOpenPanel`. `.present(…, mode: .modalWindow)` belongs to the view controller that presents it. `.beginModal(_:)` is an application-wide session that needs no context, so it also works in an `AppCoordinator`.

`.popover(…)`, unlike `present` with the popover mode, needs no context either. It keeps one popover per window: a new one replaces that window's and leaves the others alone. `.closePopoverInContextWindow()` closes the one in the coordinator's window, `.closePopover()` closes all of them.

### State restoration

The windows of `SceneCoordinator`s can come back after a relaunch, content included, through AppKit's window restoration. This is behind the `StateRestoration` package trait, which is off by default and adds a dependency on [FrameworkToolbox](https://github.com/Mx-Iris/FrameworkToolbox):

```swift
.package(url: "https://github.com/Mx-Iris/swift-coordinator", .upToNextMinor(from: "0.3.0"), traits: ["StateRestoration"])
```

Give the scene a `restorationIdentifier`, make its route `Codable`, and tell it which route rebuilds its current content. That is the route that leads to the current state, not necessarily the last one triggered:

```swift
enum DocumentRoute: Routable, Codable {
    case list
    case detail(itemIdentifier: UUID)
}

final class DocumentSceneCoordinator: SceneCoordinator<DocumentRoute, SceneTransition> {
    private var selectedItemIdentifier: UUID?

    override func prepareTransition(for route: DocumentRoute) -> SceneTransition {
        switch route {
        case .list:
            selectedItemIdentifier = nil
            return .show(DocumentListViewController())
        case .detail(let itemIdentifier):
            selectedItemIdentifier = itemIdentifier
            return .show(DocumentDetailViewController(itemIdentifier: itemIdentifier))
        }
    }

    override var restorationRoute: DocumentRoute? {
        selectedItemIdentifier.map { .detail(itemIdentifier: $0) } ?? .list
    }
}

let scene = DocumentSceneCoordinator(windowController: DocumentWindowController(), initialRoute: .list)
scene.restorationIdentifier = NSUserInterfaceItemIdentifier("Document")
```

Register how to rebuild the scene no later than `applicationWillFinishLaunching(_:)`, because AppKit restores windows right after it:

```swift
func applicationWillFinishLaunching(_ notification: Notification) {
    appCoordinator.registerSceneRestoration(NSUserInterfaceItemIdentifier("Document"), routeType: DocumentRoute.self) { restoredRoute in
        DocumentSceneCoordinator(windowController: DocumentWindowController(), initialRoute: restoredRoute ?? .list)
    }
}
```

The closure receives the saved route, or `nil` when none was saved or it no longer decodes.

- Set `restorationIdentifier` before anything key-value observes the window controller. Otherwise the window is restored, but not its route, and a fault is logged.
- Setting it loads the window and becomes the window's `identifier`.
- A transition marks the saved state as out of date. When something else changes what `restorationRoute` returns, call `rootWindowController.invalidateRestorableState()`.
- Force-quitting discards the saved state, so test with ⌘Q.
- Document windows are restored by `NSDocumentController` and are not covered.

## UIKit

| Works on | Coordinator | Its own transitions |
|---|---|---|
| The application, `UIApplication` | `AppCoordinator` | `openScene(userActivity:role:options:)`, `activateScene(_:)`, `closeScene(_:)` |
| A `UIWindowScene` and its window | `SceneCoordinator<Route, SceneTransition>` | `show(_:)` for the content of the window, `close()` |
| `UINavigationController` | `NavigationCoordinator` | `push`, `pop`, `pop(to:)`, `popToRoot`, `set` |
| `UISplitViewController` | `SplitCoordinator` | `set(_:for:)`, `show(_:)` and `hide(_:)` for a column, `set` |
| `UITabBarController` | `TabBarCoordinator` | `set`, `select(_:)`, `selectItem(at:)` |
| `UIPageViewController` | `PageCoordinator` | `set(_:_:direction:)` |
| Any other view controller | `ViewCoordinator<Route, BasicViewTransition>` | |

Of the shared transitions, `embed` needs a coordinator that works on a view controller, and `present` and `dismiss` also work in a `SceneCoordinator`, from the root view controller of its window. The others work everywhere.

On a view controller, `.show(_:)` and `.showDetail(_:)` show another one the way the surrounding container does, and present it when there is none that takes it. A navigation controller does not push another one, for example: that goes to the split view controller around it, or is presented.

Transitions complete when their animation has ended, and at once without animation. Only the split view controller's always complete at once, because UIKit does not report their end. While a navigation controller performs a custom animation, UIKit puts off every change to its stack until that has ended; such a transition completes after it has been made, and those after it wait for that. `duration` and `timingFunction` in `TransitionOptions` have no effect on UIKit.

### Scenes

Only the system creates scenes. `.openScene()` asks it for one, and the scene delegate then creates the coordinator, as in [Getting started](#uikit). To tell the new scene what to show, pass a `userActivity`: the scene delegate finds it in `connectionOptions.userActivities`.

- **Create one coordinator for each scene, and retain it**, through a parent or in the scene delegate. To use a window of your own, pass it as `window:`.
- **Disconnected does not mean closed.** The system also disconnects scenes in the background to reclaim memory. Either way the scene coordinator removes its children and leaves its parent. When the user comes back, the system connects a new scene, and the scene delegate creates a new coordinator for it. The old one has let go of its scene: `rootWindowScene` is `nil`, and routes triggered on it log a warning and complete without doing anything. Do not keep it, because it keeps the window and its content in memory. A scene delegate that retains it is no problem: the system releases that together with the scene.
- **Requests can be refused.** An iPhone does not open, activate or close scenes on request. The library then logs a warning and completes the transition, so the next step of `.multiple` still runs. It does the same when the system has not answered after ten seconds.
- **A closed scene disconnects after the transition has completed.** On an iPad that takes about a second, but can take much longer when the scene is in the background. The coordinator stays with its scene until then. To have a background scene closed at once, activate it first.
- **In an app extension**, `AppCoordinator` and the `.close()` of a scene are not available, because an extension has no `UIApplication`. The rest of the library is.

An app that makes its window itself can do without a `SceneCoordinator`: it keeps the coordinator of the content, and calls `libraryCoordinator.setRoot(for: window)`.

### Presenting needs a window

UIKit refuses to present from a view controller that is not in a window, or that is already presenting. The library then logs a warning and completes the transition without calling `presented(from:)`, so the next step of `.multiple` still runs.

The initial route of a coordinator that works on a view controller therefore cannot present: it runs before the view controller is in a window. Trigger such a route later, once the window is visible. A `SceneCoordinator` can present only after a `.show(_:)`.

Changes to a navigation stack or to the pages of a page view controller work outside a window, but without animation.

### Dismissing by swipe

When the user swipes a sheet away, no transition takes place. The coordinator shown in it stays a child until the next transition completes.

### Your own delegates

A `NavigationCoordinator` and a `TabBarCoordinator` are backed by the delegate of their root view controller. Do not replace that delegate. Set yours on the coordinator, which references it weakly and forwards the calls. Animations your delegate provides are used where no transition has set one:

```swift
libraryCoordinator.delegate = self
```

### Sharing a navigation controller

A child flow can continue on its parent's stack: create its `NavigationCoordinator` with the parent's `rootViewController`. The two then share one `delegate`. Because the navigation controller stays on screen, it does not show when the child's flow is over, so the child has to say so:

```swift
childCoordinator.removeFromParent()
```

### Custom animations

The transitions of navigation and tab bar controllers, and those that present and dismiss, take a `ViewControllerAnimation`: one animation for showing, one for taking away again.

```swift
extension ViewControllerAnimation {
    static let fade = ViewControllerAnimation(presentation: makeFade(), dismissal: makeFade())

    private static func makeFade() -> InteractiveTransitionAnimation {
        InteractiveTransitionAnimation(duration: 0.3) { context in
            // There is no destination view when what is underneath stays there, as with a sheet
            // that is dismissed. Then the source view fades out.
            let destinationView = context.view(forKey: .to)
            let sourceView = context.view(forKey: .from)
            if let destinationView, let destinationViewController = context.viewController(forKey: .to) {
                destinationView.frame = context.finalFrame(for: destinationViewController)
                destinationView.alpha = 0
                context.containerView.addSubview(destinationView)
            }
            UIView.animate(withDuration: 0.3) {
                if let destinationView {
                    destinationView.alpha = 1
                } else {
                    sourceView?.alpha = 0
                }
            } completion: { _ in
                context.completeTransition(!context.transitionWasCancelled)
                sourceView?.alpha = 1
            }
        }
    }
}
```

```swift
return .push(detailViewController, animation: .fade)
```

- **Complete the context's transition with `true`** unless it was cancelled, also when a view you expect is missing. With `false`, UIKit takes the transition back: a sheet whose dismissal does that cannot be closed.
- **Keep the animation alive** for as long as what it shows is on screen, here with a static property. UIKit references it weakly, and without it the view controller goes away with UIKit's own animation.
- `animation: nil`, the default, keeps the animation set before. `animation: .default` goes back to UIKit's.
- On visionOS, UIKit has no custom animations between tabs, and the animation is ignored there.

| Class | For |
|---|---|
| `InteractiveTransitionAnimation` | Animations made with `UIView.animate`. A gesture can drive them |
| `InterruptibleTransitionAnimation` | Animations made with a `UIViewPropertyAnimator`. They can also be paused and reversed while running |
| `StaticTransitionAnimation` | Animation code that a gesture cannot drive |

Swiping back from a view controller that was pushed with an animation uses its dismissal animation. UIKit has no public API for this. Once a custom animation is in use, the library takes over the pop gestures, for which it looks up an action of UIKit's by name. If a later system renames that action, swiping back no longer uses the custom animation.

### Interactive transitions

A gesture can trigger a route and drive its transition:

```swift
libraryCoordinator.registerInteractiveTransition(
    for: .detail(title: "Swift"),
    triggeredBy: panGestureRecognizer,
    progress: { recognizer in
        guard let view = recognizer.view else { return 0 }
        return min(max(-recognizer.translation(in: view).x / view.bounds.width, 0), 1)
    },
    shouldFinish: { recognizer in
        recognizer.velocity(in: recognizer.view).x < 0
    }
)
```

The route's transition must be created with an interactive animation, as in `.push(detailViewController, animation: .fade)`. The route is reported as completed unless the gesture cancels it. A closure that uses the coordinator must capture it weakly.

On Mac Catalyst, avoid cancelling an interactive presentation or dismissal that is not full screen: UIKit itself leaves the window of the presented view controller in the wrong state, with or without this library.

## RxSwift

`RxCoordinator` offers the same bindings on both platforms:

```swift
viewModel.route.bind(to: router.rx.trigger())
cancelButton.rx.tap.bind(to: router.rx.trigger(.cancel))
coordinator.rx.completedRoutes.subscribe(onNext: { route in … })
```

`rx.trigger()` returns a `Binder`. It triggers at once when the event arrives on the main thread, and on the main queue otherwise.

## Acknowledgments

- [XCoordinator](https://github.com/quickbirdstudios/XCoordinator) by QuickBird Studios, which the UIKit side is adapted from and the design goes back to
- [ModernCoordinator](https://github.com/phamdinhduc795397/ModernCoordinator) by Duc Pham

## License

swift-coordinator is available under the MIT license. See [LICENSE](LICENSE).
