# Examples

Two small apps that do the same thing, one with AppKit and one with UIKit. Open `swift-coordinator.xcworkspace` in the root of the repository, choose the scheme `AppKitExample` or `UIKitExample`, and run it. The UIKit app also runs on the Mac, with Mac Catalyst.

The user signs in, browses a library, adds a book, and opens books in windows of their own.

| Folder | Contains |
|---|---|
| `Shared` | Routes, view models and the model. Imports `SwiftCoordinator`, and neither AppKit nor UIKit |
| `AppKitExample`, `UIKitExample` | `Coordinators`, which decide what a route looks like on the platform, and `Screens` |

## What to look at

| To see how to | AppKit | UIKit |
|---|---|---|
| Open windows, and change all of them at once | `ExampleAppCoordinator` | `ExampleAppCoordinator`, `SceneDelegate` |
| Decide what a window shows | `MainSceneCoordinator` | `MainSceneCoordinator` |
| Replace the content of a window together with the sheet above it | signing in | signing in |
| Manage a container | `LibraryCoordinator`, a split view | `HomeCoordinator`, tabs, and `LibraryCoordinator`, a navigation stack |
| Use a coordinator inside another one, or alone in a window | `BookCoordinator` | `BookCoordinator` |
| Perform one transition after another | `LibraryRoute.finishNewBook` | `LibraryRoute.finishNewBook` |
| Show a popover | `BookRoute.facts` | `BookRoute.facts`, a sheet on an iPhone |
| Let menu and toolbar items reach a coordinator | `MainMenu`, `LibraryCoordinator.newBook(_:)` | |

An iPhone has one window, so the UIKit app offers no new ones there.
