# 0006 - 两端的示例 app 与 SwiftCoordinator workspace

- **状态**: Implemented
- **作者**: JH
- **创建日期**: 2026-12-27
- **最后更新**: 2026-12-27
- **所属愿景**: 无
- **关联提案**: 前序：[UIKit 端的 SceneCoordinator 与 AppCoordinator](0005-uikit-scene-coordinator.md)，示例用到的三层协调器在那里补齐
- **实现分支 / PR**: `feature/examples`
- **配套文档**: [Examples/README.md](../../Examples/README.md)、[README](../../README.md)
- **网页版**: 同目录同名的 `.html`

## 摘要

仓库里多了两个能直接运行的小 app，一个用 AppKit、一个用 UIKit，做同一件事：登录、浏览书库、加一本书、把书开到单独的窗口。两者共用路由和视图模型，只有协调器和界面不同。根目录的 `SwiftCoordinator.xcworkspace` 把库、示例和 `TestHost` 放在一起打开。库的代码没有改动。

## 动机

- **没有能运行的例子。** README 的示例代码都编进了测试，保证编得过，但看不到效果；`TestHost` 只是跑窗口测试的空壳，打开是一个空窗口。
- **两端同一套写法，没有地方能对照着看。** 0.2.0 之后两端都是 app、scene、视图三层，这是库的主要卖点，却只写在文字里。
- **改库的时候没有现成的 app 可以试。** 库、测试宿主各开各的工程。

## 前期调研

- **根目录放 workspace 后，`xcodebuild` 会自动用它**，而且只列出共享的 scheme：文档里 Catalyst 测试命令用的 `swift-coordinator-Package` 是自动生成的，随即消失。证据：放入 workspace 前后各跑一次 `xcodebuild -list`。
- **swift-navigation 的做法**：根目录 `SwiftNavigation.xcworkspace`，引用包本身和 `Examples/Examples.xcodeproj`，共享 scheme 放在 workspace 的 `xcshareddata` 里。
- **Mac Catalyst 上，窗口的根从标签页控制器换成别的控制器后，标题栏里的标签还在**，标签页控制器已经释放。证据：一个不用本库的最小程序，换根一秒后截图仍有标签；`setTabBarHidden(true)` 或 `titlebar.toolbar = nil` 都能清掉，清空 `viewControllers` 不行。

## 提议方案

- **一套路由，两个 app。** `Shared` 只引用 `SwiftCoordinator`，放路由、视图模型和数据；某条路由在各平台长什么样，由各自的协调器决定。
- **每一层都有代表。** app 层开新窗口、让所有窗口一起换内容；scene 层决定一个窗口显示什么；视图层管分栏、标签页、导航栈；`BookCoordinator` 既嵌在书库里用，也单独占一个窗口。
- **挑能说明问题的转场。** 登录成功后直接换掉窗口内容，弹着的登录表单随之关闭；加完书先关表单再显示新书，用 `.multiple` 串起来；Mac 端的菜单和工具栏项不设 target，靠响应链找到协调器。
- **workspace 照 swift-navigation 的布局**，共享 scheme 随 workspace 提交，库的测试在里面也能直接跑。
- **两个 app 各有图标**，用 Icon Composer 格式：同一个「一点通向两处」的图案，Mac 端通向两个窗口，UIKit 端通向两个手机屏幕。

### 没问就定的假设

- 部署目标是 macOS 14、iOS 17，高于库的最低要求：示例可以用较新的系统接口，写得更短。
- 登录是假的，任何名字都行；数据只在内存里。

### 非目标

- **演示全部转场**：README 已逐项列出，示例只挑两端对照得上的。
- **给示例写测试**：它们展示的行为，库自己的测试已经覆盖。
- **state restoration、RxSwift、交互转场**：各自要额外的依赖或较多代码，会淹没主线。

## 改动地图

| 文件 / 类型 | 动作 | 改什么 | 为什么 | 步骤 |
|---|---|---|---|---|
| `Examples/Shared/{Routes,ViewModels,Session,Book}.swift` | 新增 | 四组路由、视图模型、共享状态、样例数据 | 两端共用 | 1 |
| `Examples/AppKitExample/Coordinators/*.swift` | 新增 | app、scene、书库（分栏）、单本书四个协调器 | AppKit 端示例 | 1 |
| `Examples/AppKitExample/{AppDelegate,MainMenu}.swift`、`Screens/*.swift` | 新增 | 入口、主菜单、各界面 | 同上 | 1 |
| `Examples/UIKitExample/Coordinators/*.swift` | 新增 | app、scene、标签页、书库（导航栈）、单本书五个协调器 | UIKit 端示例 | 1 |
| `Examples/UIKitExample/{AppDelegate,SceneDelegate}.swift`、`Info.plist`、`Screens/*.swift` | 新增 | 入口、scene 清单、各界面 | 同上 | 1 |
| `Examples/{AppKitExample,UIKitExample}/AppIcon.icon` | 新增 | Icon Composer 图标 | 用户要求有图标 | 1 |
| `Examples/Examples.xcodeproj` | 新增 | 两个 app target，按相对路径依赖本库 | 能直接运行 | 1 |
| `SwiftCoordinator.xcworkspace` | 新增 | 引用包、示例、`TestHost`；共享 scheme `swift-coordinator-Package` | 一处打开，库的测试也能跑 | 2 |
| `Examples/README.md`、`README.md`、`CLAUDE.md` | 新增、改 | 看什么、怎么打开；workspace 对 `xcodebuild` 的影响 | 文档 | 2 |

## 架构图

```text
SwiftCoordinator.xcworkspace
├─ swift-coordinator (package)
├─ + Examples/Examples.xcodeproj
│    ├─ + Shared            imports SwiftCoordinator only
│    ├─ + AppKitExample ──> AppKitCoordinator
│    └─ + UIKitExample  ──> UIKitCoordinator
└─ TestHost/TestHost.xcodeproj
```

```text
AppRoute      ExampleAppCoordinator            opens windows, signs every window in or out
SceneRoute    └─ MainSceneCoordinator          one per window: welcome, library, or one book
                 AppKit                        UIKit
LibraryRoute     ├─ LibraryCoordinator (split) ├─ HomeCoordinator (tabs)
                 │                             │  └─ LibraryCoordinator (navigation stack)
BookRoute        │  └─ BookCoordinator         │     └─ BookCoordinator
                 └─ BookCoordinator            └─ BookCoordinator          alone in a window
```

## 界面原型图

```text
AppKit                                        UIKit
┌─ + NSWindow "Library" ──────────────────┐   ┌─ + UIWindow ────────────────────────────┐
│ [toggleSidebar] | Library        [ + ]  │   │      ( Library | Settings )             │
├─ + NSSplitViewController ───────────────┤   ├─ + UITabBarController ──────────────────┤
│ + BookList     │ + BookContainer        │   │ + UINavigationController           [ + ]│
│ NSTableView    │   BookViewController   │   │   BookListViewController                │
│ (.sourceList)  │   title, author, text  │   │   UICollectionView (.insetGrouped)      │
│                │   [Facts] [New Window] │   │   ── push ──> BookViewController        │
└────────────────┴────────────────────────┘   └─────────────────────────────────────────┘
```

```text
+ AppKit: NSWindow
+   NSToolbar                            newBook(_:), no target: the responder chain finds LibraryCoordinator
+   NSSplitViewController                LibraryCoordinator
+     BookListViewController             NSTableView, diffable data source
+     BookContainerViewController        NoBookViewController or BookViewController
+   sheet: SignInViewController, NewBookViewController
+   popover: FactsViewController         from BookViewController.factsButton
+ UIKit: UIWindow
+   UITabBarController                   HomeCoordinator
+     UINavigationController             LibraryCoordinator
+       BookListViewController           UICollectionView, diffable data source
+       BookViewController               BookCoordinator
+     UINavigationController
+       SettingsViewController           new window, sign out in every window
+   sheet: SignInViewController, NewBookViewController
+   popover, sheet when narrow: FactsViewController
```

## 详细设计

四组路由按「谁处理得了」分层，视图模型只拿自己那一层的 `any Router<…>`：

```swift
enum AppRoute: Routable { case newWindow, bookWindow(Book), signIn, signOut }
enum SceneRoute: Routable { case welcome, signInForm, cancelSignIn, library, book(Book), close }
enum LibraryRoute: Routable { case list, book(Book), newBook, cancelNewBook, finishNewBook(Book) }
enum BookRoute: Routable { case facts, openInNewWindow, closeWindow }
```

让所有窗口一起换内容，靠协调器树找到每个窗口，再把路由逐个交过去：

```swift
.multiple(
    .perform { [session] in session.isSignedIn = isSignedIn },
    .multiple(sceneCoordinators.map { .trigger(route, on: $0) })
)
```

- UIKit 端由 scene delegate 建立 scene 协调器，新窗口要显示哪本书经 `NSUserActivity` 传过去；AppKit 端由 app 协调器直接建立并显示。
- AppKit 的窗口会跟着新内容改变大小，`MainSceneCoordinator` 在换内容前把新视图设成窗口现有的大小。
- UIKit 端在 Mac 上回到欢迎页时清掉标题栏的工具栏，绕开调研里那处系统问题。

## 影响

### 源码兼容性（source compatibility）

库的源码没有改动，不发新版本。

### 对开发流程的影响

- 根目录的 `xcodebuild` 命令从此走 workspace，只认共享 scheme；新增测试 target 要同时加进 `swift-coordinator-Package`。文档里原有的命令不用改。
- 依赖本库的项目不受影响：示例不是包的 target。

## 落地步骤

1. **两个示例 app、共享代码与图标（完成）** —— 改动地图标步骤 1 的各行
   - 行为：
     - 登录后窗口内容换成书库，登录表单随之关闭
     - 加完一本书，表单先关，再显示这本书
     - 书能开到单独的窗口，关掉后协调器离开树
     - 登出时每个窗口都回到欢迎页
     - iPhone 上不出现开新窗口的按钮
2. **workspace 与文档（完成）** —— 改动地图标步骤 2 的各行
   - 行为：
     - workspace 里能选到两个示例、库测试和 `TestHost`
     - 文档里的 Catalyst 测试命令照常能用

## 实测结果

| 验证 | 结果 |
|---|---|
| 两个示例经 workspace 编译，Debug 与 Release（macOS、iOS 真机与模拟器、Catalyst） | 退出码 0 |
| `xcodebuild test -scheme swift-coordinator-Package`（Catalyst，根目录） | 退出码 0，205 条，与 0.2.0 发布时相同 |
| 自动走一遍登录、加书、开窗口、关窗口、登出、再登录，逐步截图并打印协调器树 | 界面与协调器树一致，没有残留的节点 |
| 图标 | 两个包里都有，浅色、深色、单色齐全 |

没做的：流程由代码触发路由走完，没有逐个点过按钮和菜单；UIKit 端只在 Mac 上运行过，iPhone 与 iPad 只编译。

## 后续项

- **在 iPhone 与 iPad 上看一遍**：标签页、表单变成抽屉、iPad 上开新窗口。
- **示例里的 AppKit 转场类型**：AppKit 端的 `Transition` 若改成与 UIKit 端同形的单个参数，两端协调器的签名就能完全对上，示例随之更新。

## 决策日志

| 日期 | 变更 | 说明 |
|------|------|------|
| 2026-12-27 | 做两端各一个 | 用户选定；否了只做 UIKit 端 |
| 2026-12-27 | 加 workspace 与图标 | 用户要求；workspace 命名为 `SwiftCoordinator`，布局照 swift-navigation |
| 2026-12-27 | 共享 scheme 放进 workspace | 否了放在 `.swiftpm` 里：要在 `.gitignore` 里开口子，与 swift-navigation 也不一致 |
| 2026-12-27 | 登录状态由 app 协调器统一改 | 登录、登出影响所有窗口，正好演示一条路由分发到每个窗口 |
| 2026-12-27 | 提案补写 | 先按「示例不算新功能」直接做了，收尾时照实际代码补上 |
| 2026-12-27 | Implemented | 合进 `main`，取号 0006，不发版。配套文档是 `Examples/README.md`；没有新术语要登记 |
