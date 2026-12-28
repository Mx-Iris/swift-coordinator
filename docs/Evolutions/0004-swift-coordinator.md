# 0004 - swift-coordinator：AppKit 与 UIKit 共用的协调器库

- **状态**: Implemented
- **作者**: JH
- **创建日期**: 2026-12-26
- **最后更新**: 2026-12-28
- **所属愿景**: 无
- **关联提案**: 同批起草：RuntimeViewer 仓库的《迁移到 swift-coordinator》（那边的 0146）。它的试迁排在本提案检查点 C1 之后，本提案的发版与归档排在它的验收之后。本库前序：[协调器核心抽象收敛](0002-core-abstraction-consolidation.md)、[公开 API 细节清理与 Rx 扩展对齐](0003-public-api-surface-cleanup.md)
- **实现分支 / PR**: `feature/uikit-support`
- **配套文档**: [README](../../README.md)、[迁移指南](../MigratingToSwiftCoordinator.md)、[审查裁决清单](../ReviewAdjudications.md)
- **网页版**: 同目录同名的 `.html`

## 摘要

新建仓库 `swift-coordinator`，一套协调器库同时支持 AppKit 与 UIKit。CocoaCoordinator 的内容连同提交历史搬过去；UIKit 端由 XCoordinator 适配而来，类型与写法跟 AppKit 端统一。路由部分单独成一个不含界面类型的模块，跨平台代码只认它就够。首要使用方是 RuntimeViewer（下称 RV）：两端迁完并验收后，归档 CocoaCoordinator 与 XCoordinator fork。

## 动机

RV 在 macOS 上用 CocoaCoordinator，在 iOS / visionOS 上用 XCoordinator fork。两个库同源却各走各的，差异全由 RV 承担：

1. **iOS 的 `Router` 强迫路由器持有视图控制器。** XCoordinator 的 `Router` 继承 `Presentable`（`XCoordinator/Coordinators/Router.swift:23`），后者要求 `viewController: UIViewController!` 与 `router(for:)`。RV 的 AppCore 层不许出现界面类型，却有两个路由器要写返回 `nil` 的空实现（`AppRoute.swift:39` 的 `UnimplementedRouter`、`DocumentState.swift:500` 的 `SelectionRouter`），边界测试为此开了 6 行例外（`AppCoreBoundaryTests.swift:174`）。
2. **关联类型名不同，同一个类型要写平台分支。** AppKit 端叫 `Route`，XCoordinator 叫 `RouteType`；`SelectionRouter` 用 `#if` 各写一份 typealias，空转场上下文也各写一份（`DocumentState.swift:622`、`:627`）。RV 还要靠 `typealias Routable = Route` 才能共用路由枚举。
3. **iOS 的 `async trigger` 重载会被悄悄选中。** 在 `async` 函数里调 `router.trigger(...)`，XCoordinator 会解析到异步版本，不写 `await` 就编不过；RV 为此留了一个同步的中转函数（`SpecializationViewModel.swift:310`），并在 `RuntimeViewerPackages/Sources/AGENTS.md` 里当成坑记着。
4. **UIKit 端的实现没有保护，且已有回归。** fork 的 3.0 重写去掉了 push 与 present 之后的 `presented(from:)` 回调（上游 2.2.1 都有），`BasicCoordinator` 靠这个回调触发初始路由；转场测试整个类被注释掉（`TransitionTests.swift:13-111`）。
5. **CocoaCoordinator 刚做完的收敛，UIKit 端一项都没有。** completion 恰好调用一次的检查、按对象身份比较的协调器树、`completedRoutes()`、`triggerAndWait`，都只在 AppKit 端。

## 前期调研

### 两个库的现状

- **CocoaCoordinator 0.6.0**：约 3,500 行源码、2,200 行测试；tools 6.1、Swift 5 语言模式、macOS 11。34 处 `@available(*, deprecated)`，由提案 0002、0003 引入，原定 0.7.0 删除。
- **XCoordinator fork**（`MxIris-Library-Forks/XCoordinator`，3.0.0-beta.1）：约 5,000 行源码；tools 5.9、iOS 13；由上游未发布的 3.0.0 分支加 `@MainActor` 等改动而来。许可证 MIT（QuickBird Studios）。
- **XCoordinator 的树是闭包拼的**：`registerParent` 把「通知父节点」叠进一个闭包（`BaseCoordinator.swift:118-124`）；`removeChild` 按 `viewController` 比较（`:90`），两个没有视图控制器的子节点会一起被删。
- **XCoordinator 剪枝会向上传**：子节点剪完后请父节点也剪一遍（`BaseCoordinator.swift:80-81`），侧滑返回时由导航控制器的 `didShow` 触发（`NavigationAnimationDelegate.swift:144`）。子流程自己 `.dismiss()` 之后能离开父节点，靠的就是这一条。
- **XCoordinator 在转场完成后才加子节点**（`Coordinator.swift:117`），CocoaCoordinator 在转场之前加。
- **初始路由的时机不同**：CocoaCoordinator 在 `init` 里同步执行；XCoordinator 发现没有 key window 时推迟到第一个 `didBecomeKey` 之后的下一轮主队列（`BaseCoordinator.swift:128`）。

### 下游用法（2026-12-26 在本机查）

| 下游 | 用哪个库 | 规模 | 这次动不动 |
|---|---|---|---|
| RuntimeViewer（`next`） | 两个都用 | macOS 协调器 12 个，iOS 协调器 7 个；要改的调用约 60 处，`.trigger(` 约 400 处不用改 | 迁移 |
| CodeOrganizer | CocoaCoordinator 0.6.0 | 45 个文件 | 不动 |
| StarLight | CocoaCoordinator | 9 个文件 | 不动 |
| NeteaseCloudMusicUploader | CocoaCoordinator | 8 个文件 | 不动 |
| UXKitCoordinator | CocoaCoordinator | 整个库依赖它，RV 已不用 | 不动 |
| FormMaster | 上游 XCoordinator 的固定提交 | 10 个文件，两个 `NavigationCoordinator` | 不动 |

- 没有任何下游用到 XCoordinator 的自定义动画、交互转场、标签页、分页、深链接、Peek、`RedirectionRouter`、Combine 扩展。
- 没有任何下游开启 `StateRestoration` trait，所以状态恢复写进归档的键名与类名可以改。
- 归档后的 GitHub 仓库仍可被 SwiftPM 拉取，不动的下游照常构建。

### 工具链

- Xcode 27.2（Swift 6.4.2）的 SDK 支持的最低部署版本：iOS / tvOS / Mac Catalyst 分别为 15.0 / 15.0 / 13.1，macOS 12.0，visionOS 1.0（读自各 SDK 的 `SDKSettings.json`）。
- FormMaster 的包是 iOS 14：将来换到新库，要先把它提到 iOS 15。

### 初始路由改同步对 RV 的影响

RV 的 iOS 端打开第二个窗口（iPad 多窗口、从文件打开）时已有 key window，XCoordinator 走的就是同步那条路，且带着同样的 `SidebarCoordinator` / `SidebarRootCoordinator` 初始路由，今天工作正常。只有冷启动的第一个窗口走推迟的路。改成一律同步，等于让第一个窗口也走已验证过的路。冷启动的实际表现由 RV 提案在模拟器里验收。

### 验证过什么

- **小实验：共享模块按平台换父类，能否在 Swift 6 模式下编过** —— 做法：一个最小的包，底座在 macOS 上继承 `NSResponder`、在 Catalyst 上继承 `NSObject`，两个平台模块各写一个 `ViewCoordinator<Route, Transition>`，打开新包的默认开关；结论：能，且 `any Router<Route>` 可直接当 `Sendable` 用；证据：`swift test`（macOS）→ 退出码 0，Catalyst `build-for-testing` → 退出码 0。
- **小实验：不开模拟器，用 Mac Catalyst 能不能跑 UIKit 转场测试** —— 做法：同一个包的 XCTest，分成没有窗口、有窗口但不显示、显示窗口三组；结论：没有窗口的一组能跑，只要创建 `UIWindow` 就必须有宿主 App；证据：`xcodebuild test-without-building -only-testing:…/WindowlessTests` → 退出码 0，另两组抛 `NSApplication has not been created yet` 等异常。具体看到的行为：
  - 没有窗口时，push（带不带动画都一样）立即完成，栈里的页数正确；`UISplitViewController` 按列设置、`UITabBarController` 切换标签都正常。
  - **没有窗口时 `present` 会被 UIKit 拒绝，completion 永远不调用**（等 2 秒仍未触发，`presentedViewController` 为 `nil`）。XCoordinator 直接把 completion 交给 UIKit，遇到这种情况整串转场就停在那里。
  - 测试进程崩溃后 `xcodebuild` 可能一直挂着不退出，跑这类测试要自带时限。
- **协调器类的泛型参数 `Transition` 会遮住同名结构体**：在协调器的类体内写 `Transition<X>` 编不过（`cannot specialize non-generic type`），要用 typealias。AppKit 端现状相同，迁移文档里写明。
- **带最小宿主 App 的 Catalyst 测试能跑窗口相关的转场**（步骤 5 实测，`TestHost` 的 11 条冒烟测试通过）。UIKit 在有窗口时的实际行为：
  - 已在呈现时再 `present`，completion 不来，第二个控制器的 `presentingViewController` 一直是 `nil`；`dismiss` 之后紧接着 `present` 则只是推迟，结束后 completion 照常到来。调用刚返回时，两者看起来一样。
  - 不带动画的 `present` 还没结束就 `dismiss`，`present` 的 completion 不来。
  - 不在窗口里做带动画的导航改动，UIKit 会把它和后面的改动一起推迟到下一次布局，所以这时一律不带动画。

## 提议方案

### 仓库

- 新仓库 `Mx-Iris/swift-coordinator`（公开、MIT），本地放 `Personal/Library/Multi/swift-coordinator`。以 CocoaCoordinator 的提交历史为起点，旧 tag 不推，版本从 0.1.0 开始。
- UIKit 端按落地步骤逐个文件改写自 XCoordinator，来源是 `MxIris-Library-Forks/XCoordinator` 的 `1d35f8b`（上游 `QuickBirdEng/XCoordinator` 未发布的 3.0 加 `@MainActor` 改动）；改写来的文件保留原作者的文件头，LICENSE 同时保留 Duc Pham Dinh 与 QuickBird Studios 的版权声明。

### 模块

| 模块 | 内容 | 给谁用 |
|---|---|---|
| `SwiftCoordinator` | 路由：`Routable`、`Router`、`TransitionOptions`、`PresentationHandler`。不 import AppKit / UIKit | 视图模型、跨平台代码 |
| `CoordinatorSupport` | 两端共用的底座：协调器树、`Presentable`、`PresentationObserving`、completion 检查。不作为产品发布，由两个平台模块再导出 | 库内部 |
| `AppKitCoordinator` | CocoaCoordinator 原有内容，含默认关闭的 `StateRestoration` trait | macOS app |
| `UIKitCoordinator` | 由 XCoordinator 适配 | iOS、tvOS、visionOS、Catalyst app |
| `RxCoordinator` | Rx 绑定，两端同一套写法 | 用 RxSwift 的 app |

两个平台模块在另一个平台上编译成空模块，所以依赖方加不加平台条件都能编。它们都再导出 `SwiftCoordinator`，app 只需 import 一个。

### 路由核心的规则

- `Router` 只有一个要求：`trigger(_:with:completion:)`。它不继承 `Presentable`，继承 `Sendable`。没有 `contextTrigger`，没有名为 `trigger` 的异步重载；要等转场结束用 `triggerAndWait`。
- `Routable` 只要求 `Sendable`，去掉现有的 `@MainActor`：路由是普通的值，隔离标注会让它的 `Equatable`、`Codable` 实现也跟着绑到主线程。

### 协调器树的规则（两端相同）

- `parent` 与 `children` 的类型从 `any Coordinating` 改为 `CoordinatorNode`，树不再依赖各平台的协议，也不再需要运行时转换。
- 转场要展示的协调器在转场开始前加为子节点。**转场进行中的子节点不会被剪掉**，直到这次转场的 completion 到来：UIKit 的动画转场要零点几秒，期间另一条路由结束会触发剪枝，而此时后面几步要展示的协调器还不在界面上。
- 其余照旧：按对象身份比较，`isRemovableFromParent` 是唯一的剪枝依据，所有移除路径都会清掉子树。

### UIKit 端的规则

- 词汇与 AppKit 端相同：`ViewCoordinator<Route, Transition>`、`Transition<ViewController>`、`prepareTransition(for:)`、`{ context, completion in }` 闭包、`ViewPresentable`、`PresentationObserving`。对照表见「影响」。
- `context.viewController` 非可选：UIKit 的转场总有宿主控制器。
- 初始路由在 `init` 里同步执行，不带动画。需要窗口的转场（`present`）不能当初始路由，要等根控制器进了窗口再触发；AppKit 端本来就是这条规则。
- completion 在转场真正结束时调用：有动画的等 `transitionCoordinator`，没有动画的立即调用；`presented(from:)` 在 completion 之前送达，push 与 present 补上这个回调。
- `present` 被 UIKit 拒绝时（宿主不在窗口里，或已经在呈现别的控制器），记一条警告并收尾，不送 `presented(from:)`；后面的转场照常继续。宿主正在做别的转场时，UIKit 只是把呈现推迟到那次转场结束，库也等到那时再判断。
- 剪枝发生在每次转场结束、以及导航控制器 `didShow` 之后，并向上传到根节点，沿用 XCoordinator 的行为。
- 工厂方法 `push`、`pop`、`popToRoot`、`set`、`present`、`presentOnRoot`、`dismiss`、`dismissToRoot`、`embed`、`show`、`showDetail` 名字不变；标签与分页容器的参数标签照 AppKit 端已定的规则（`selectItem(at:)`）。
- 导航控制器与标签控制器的 delegate 仍由库占用，用户的 delegate 经协调器的 `delegate` 属性转发。

### 两端都新增

- `Transition.perform(_:)`：在一串 `.multiple` 中间执行一段代码。RV 两端各有自己的写法，共 5 处使用。
- `Transition.show(_ column:)` / `hide(_ column:)` 只在 UIKit 分栏上有，对应 `UISplitViewController` 的同名方法；RV 现在自己写了一份。

### 语言模式

先在 Swift 5 模式下完成搬迁与 UIKit 适配，行为测试通过后，再逐个模块切到 Swift 6 模式并打开新包的默认开关。0.1.0 发布前全部切完。

### 归档

RV 两端验收通过后：两个旧仓库的 README 开头写明去向，然后在 GitHub 上归档。CocoaCoordinator 不再发版。

### 没问就定的假设

- 模块名用 `SwiftCoordinator` / `AppKitCoordinator` / `UIKitCoordinator` / `RxCoordinator`；不设名为 `Coordinator` 的模块，它会与同名类冲突。
- 最低系统：macOS 12、iOS 15、tvOS 15、Mac Catalyst 15、visionOS 1；tools 6.4。
- XCoordinator 的 `Animation` 改名 `ViewControllerAnimation`，避免与 `SwiftUI.Animation` 冲突；调用点的 `animation: .default` 不变。
- 状态恢复的归档键名与 `@objc` 类名改成新库的名字（没有下游开启这个 trait）。
- 不依赖 FrameworkToolbox 的日志宏：默认构建不能带上这个依赖，日志继续用 `os.Logger`。

### 非目标

- **CodeOrganizer、StarLight、NeteaseCloudMusicUploader、UXKitCoordinator、FormMaster 的迁移**：旧仓库归档后照常可用，各自另行安排。
- **弃用 API 的兼容层**：新库从干净的接口起步，靠迁移对照表过渡。
- **深链接、Peek 预览、`BasicCoordinator`、result builder 组件（`Push`、`Pop` 等结构体）、Combine 扩展、`Router.rx` 返回 `Observable` 的 `trigger`**：没有下游使用，且与统一后的写法重复。
- **把 RV 的 AppKitPlus 导航转场收进本库**：它依赖 AppKitPlus，留在 RV；见「后续项」。
- **AppKit 端的剪枝改成向上传**：窗口关闭时已会自行脱离，没有证据表明需要改。

## 改动地图

路径相对新仓库根目录；「移」指从 CocoaCoordinator 的同名文件移来。

| 文件 / 类型 | 动作 | 改什么 | 为什么 | 步骤 |
|---|---|---|---|---|
| `Package.swift` | 改 | 改名、tools 6.4、五个模块、平台、trait；步骤 10 加 Swift 6 与默认开关 | 新包结构 | 1、2、10 |
| `Sources/AppKitCoordinator/**` | 移 | `Sources/CocoaCoordinator` 整体改名 | 模块改名 | 1 |
| `Sources/RxCoordinator/Router+Rx.swift` | 移 | `Sources/RxCocoaCoordinator` 改名 | 模块改名 | 1、9 |
| `Tests/AppKitCoordinatorTests/**`、`Tests/RxCoordinatorTests/**` | 移 | 随模块改名 | 同上 | 1 |
| `Sources/SwiftCoordinator/Routable.swift` · `Routable` | 移、改 | 去掉 `@MainActor` | 路由是值 | 2 |
| `Sources/SwiftCoordinator/Router.swift` · `Router` | 移、改 | 只留一个要求，加 `Sendable`，删 `contextTrigger` | 见动机 1–3 | 2、3 |
| `Sources/SwiftCoordinator/TransitionOptions.swift` | 移、改 | 标 `Sendable`；AppKit 的动画执行方法留在 AppKit 模块的扩展里 | 核心不碰 AppKit | 2 |
| `Sources/SwiftCoordinator/PresentationHandler.swift` | 新增 | `PresentationHandler` 改为 `@MainActor () -> Void` | Swift 6 | 2 |
| `Sources/CoordinatorSupport/CoordinatorNode.swift` · `CoordinatorNode` | 移、改 | 父类按平台选择；`parent` / `children` 改类型；转场中的子节点不剪 | 两端共用一棵树 | 2、4 |
| `Sources/CoordinatorSupport/{Presentable,PresentationObserving,CompletionGuard,Logging}.swift` | 移 | 去掉平台条件；日志 subsystem 改名 | 两端共用 | 2 |
| `Sources/AppKitCoordinator/Coordinators/Coordinating.swift` · `Coordinating` | 改 | 删弃用成员 | 接口清理 | 3 |
| `Sources/AppKitCoordinator/**` 里 34 处弃用声明，含 `TransitionPerformer`、`Container`、`TransitionContext` | 删 | 整段删除，测试改用新写法 | 非目标：不带兼容层 | 3 |
| `Sources/AppKitCoordinator/Transitions/Transition+Init.swift` | 改 | 新增 `perform(_:)` | 见提议方案 | 4 |
| `Sources/AppKitCoordinator/Restoration/{SceneRestorationHandler,SceneRestorationCoding}.swift` | 改 | 归档键名与 `@objc` 名改名 | 新库的名字 | 3 |
| `Sources/UIKitCoordinator/Protocols/ViewPresentable.swift` | 新增 | `UIViewController`、`UIWindow` 的遵循；`setRoot(for:)` | 由 `Presentable.swift` 适配 | 5 |
| `Sources/UIKitCoordinator/Transitions/{Transition,TransitionProtocol}.swift` | 新增 | `Transition<ViewController>` 与上下文 | 由同名文件适配 | 5 |
| `Sources/UIKitCoordinator/Transitions/Transition+Init.swift` | 新增 | `present`、`dismiss`、`show`、`showDetail`、`none`、`multiple`、`route`、`trigger`、`perform` | 合并 11 个组件文件 | 5 |
| `Sources/UIKitCoordinator/Transitions/Transition+Embed.swift` | 新增 | `embed` 的 `UIView` / `UIViewController` 两个重载 | 与 AppKit 端同形 | 5 |
| `Sources/UIKitCoordinator/Coordinators/{Coordinating,ViewCoordinator}.swift` | 新增 | 协调器基类：触发、初始路由、剪枝向上传、完成通知 | 由 `BaseCoordinator` 适配 | 5 |
| `Sources/UIKitCoordinator/Routers/RedirectionRouter.swift` | 新增 | 与 AppKit 端同形 | 由同名文件适配 | 5 |
| `Sources/UIKitCoordinator/Navigation/**` | 新增 | `NavigationCoordinator`、转场、`NavigationAnimationDelegate` | 由 `Navigation/` 适配 | 6 |
| `Sources/UIKitCoordinator/Split/**` | 新增 | `SplitCoordinator`、按列设置、显示与隐藏列 | 由 `Split/` 适配 | 6 |
| `Sources/UIKitCoordinator/{Tab,Page}/**` | 新增 | 标签与分页的协调器、转场、数据源、delegate | 由 `Tab/`、`Page/` 适配 | 7 |
| `Sources/UIKitCoordinator/Animations/**` | 新增 | `ViewControllerAnimation`、`TransitionAnimation`、三种动画、交互转场注册 | 由 `Animations/` 适配 | 8 |
| `Tests/UIKitCoordinatorTests/**` | 新增 | 不需要窗口的行为测试，用 Catalyst 无宿主跑 | XCoordinator 没有可用的测试 | 5–8 |
| `TestHost/TestHost.xcodeproj`、`TestHost/UIKitCoordinatorHostedTests/**` | 新增 | 最小的宿主 App 与需要窗口的测试（呈现、动画、侧滑、交互转场） | 创建 `UIWindow` 必须有宿主 App | 5、6、8 |
| `Tests/SwiftCoordinatorTests/CoreBoundaryTests.swift` | 新增 | 核心模块源码不得 import AppKit / UIKit | 守住模块边界 | 2 |
| `Sources/RxCoordinator/Router+Rx.swift` | 改 | 触发只用 `Router`，完成流只用树；两端各一个 `rx` 入口 | 两端共用 | 9 |
| `README.md`、`CLAUDE.md`、`LICENSE`、`docs/MigratingToSwiftCoordinator.md` | 改 / 新增 | 改写成双平台；迁移对照表；两份版权声明 | 新库文档 | 11 |
| CocoaCoordinator、XCoordinator fork 的 `README.md` | 改 | 开头写明已由新库取代 | 归档前的去向说明 | 13 |

## 架构图

```text
swift-coordinator
+ SwiftCoordinator            Routable, Router, TransitionOptions        (no UI framework)
+   ^
+ CoordinatorSupport          CoordinatorNode : NSResponder | NSObject   (not a product)
+   ^            ^            Presentable, PresentationObserving, CompletionGuard
~ AppKitCoordinator           was CocoaCoordinator, deprecated API removed
~   Coordinator > ViewCoordinator, SceneCoordinator, AppCoordinator
~   Transition<WindowController, ViewController>
+ UIKitCoordinator            adapted from XCoordinator
+   ViewCoordinator > NavigationCoordinator, SplitCoordinator,
+                     TabBarCoordinator, PageCoordinator
+   Transition<ViewController>
~ RxCoordinator               was RxCocoaCoordinator + XCoordinatorRx
                              depends on SwiftCoordinator and both UI modules

- CocoaCoordinator            archived after RuntimeViewer is accepted
- XCoordinator (fork)         archived after RuntimeViewer is accepted
```

```text
RuntimeViewer
  view models (AppCore)  --->  SwiftCoordinator
  macOS app              --->  AppKitCoordinator  ---> SwiftCoordinator
  iOS / visionOS app     --->  UIKitCoordinator   ---> SwiftCoordinator
```

```text
trigger(route), UIKit
  prepareTransition(for:)
  add presentables as children, hold them            (new: held while in progress)
  Transition.perform(on: rootViewController)
    UIKit animates
    notifyPresented(from:)                           (restored for push and present)
  completion, exactly once                           (new: CompletionGuard)
    release the held children
    prune children whose isRemovableFromParent
    prune the parent, up to the root                 (kept from XCoordinator)
    caller's completion
    completeTransition(for:), completed-route observers
```

## 界面原型图

无：本提案是一个库，不新增也不改变任何界面布局。

## 详细设计

### SwiftCoordinator

```swift
public protocol Routable: Sendable {}

public typealias PresentationHandler = @MainActor () -> Void

@MainActor
public protocol Router<Route>: AnyObject, Sendable {
    associatedtype Route: Routable

    func trigger(_ route: Route, with options: TransitionOptions, completion: PresentationHandler?)
}

extension Router {
    public func trigger(_ route: Route, with options: TransitionOptions)
    public func trigger(_ route: Route, completion: PresentationHandler? = nil)
    public func triggerAndWait(_ route: Route, with options: TransitionOptions = .default) async
}

public struct TransitionOptions: Sendable {
    public let animated: Bool
    public let duration: TimeInterval?
    public let timingFunction: CAMediaTimingFunction?
    public init(animated: Bool, duration: TimeInterval? = nil, timingFunction: CAMediaTimingFunction? = nil)
    public static var `default`: TransitionOptions { get }
}
```

`duration` 与 `timingFunction` 只在系统把动画交给库控制的地方有效：AppKit 的分栏收展两者都用，内嵌切换只用 `duration`（AppKit 固定用自己的曲线）；UIKit 端忽略，文档注释写明。`CAMediaTimingFunction` 是不可变对象，若 SDK 未标 `Sendable`，存储属性用 `nonisolated(unsafe)` 并注明理由。

### CoordinatorSupport

```swift
#if canImport(AppKit) && !targetEnvironment(macCatalyst)
public typealias CoordinatorSuperclass = NSResponder
#else
public typealias CoordinatorSuperclass = NSObject
#endif

@MainActor
open class CoordinatorNode: CoordinatorSuperclass {
    public private(set) weak var parent: CoordinatorNode?
    public private(set) var children: [CoordinatorNode]
    public var identifier: String { get }
    open var isRemovableFromParent: Bool { get }

    public func addChild(_ coordinator: CoordinatorNode)
    public func removeChild(_ coordinator: CoordinatorNode)
    public func removeAllChildren()
    public func removeAllChildren<CoordinatorType>(of type: CoordinatorType.Type)
    public func removeFromParent()
    public func removeChildrenIfNeeded()

    // Adopts the coordinators among `presentables` that have no parent, and holds all of them until
    // the hold is ended or released.
    package func holdChildren(of presentables: [any Presentable]) -> ChildHold
    package var isHeld: Bool { get }
}
```

- **一个协调器只有一个父节点。** 显式 `addChild` 把它从旧父节点移过来，子树不动；转场只收养还没有父节点的协调器，已有父节点的留在原处、只加持有。
- 每次转场持有一个 `ChildHold`，记在被持有的协调器自己身上（弱引用），所有持有都结束后才参与剪枝；转场被丢弃时持有随之失效。显式的 `removeChild` / `removeAllChildren` 不受持有限制，并清掉它身上的全部持有。
- 窗口关闭时 `SceneCoordinator` 的自动脱离也遵守持有：被父协调器的转场持有时先不脱离，等那次转场结束再剪。
- `init()` 是 `package`，库外不能直接继承 `CoordinatorNode`，只能继承平台模块里的协调器，与现状一致。
- `Coordinating` 留在两个平台模块里各一份：它的关联类型 `Transition` 在两端要求不同。

### UIKitCoordinator 的转场

```swift
@MainActor
public protocol TransitionProtocol<ViewController> {
    associatedtype ViewController: UIViewController

    var presentables: [any Presentable] { get }
    var animation: (any TransitionAnimation)? { get }

    func perform(on viewController: ViewController, with options: TransitionOptions, completion: PresentationHandler?)
    static func multiple(_ transitions: [Self]) -> Self
}

@MainActor
public struct Transition<ViewController: UIViewController>: TransitionProtocol {
    public struct Context {
        public let viewController: ViewController
        public let options: TransitionOptions
    }

    public init(
        presentables: [any Presentable] = [],
        animation: (any TransitionAnimation)? = nil,
        perform: @escaping @MainActor (_ context: Context, _ completion: @escaping PresentationHandler) -> Void
    )
}

public typealias BasicViewTransition = Transition<UIViewController>
public typealias NavigationTransition = Transition<UINavigationController>
public typealias SplitTransition = Transition<UISplitViewController>
public typealias TabBarTransition = Transition<UITabBarController>
public typealias PageTransition = Transition<UIPageViewController>

extension Transition {
    public static func present(_ presentable: any ViewPresentable, animation: ViewControllerAnimation? = nil) -> Self
    public static func presentOnRoot(_ presentable: any ViewPresentable, animation: ViewControllerAnimation? = nil) -> Self
    public static func dismiss(animation: ViewControllerAnimation? = nil) -> Self
    public static func dismissToRoot(animation: ViewControllerAnimation? = nil) -> Self
    public static func show(_ presentable: any ViewPresentable) -> Self
    public static func showDetail(_ presentable: any ViewPresentable) -> Self
    public static func embed(_ presentable: any ViewPresentable, in containerView: UIView, replacing: Bool = true) -> Self
    public static func embed(_ presentable: any ViewPresentable, in containerViewController: UIViewController, replacing: Bool = true) -> Self
    public static func none() -> Self
    public static func multiple(_ transitions: some Collection<Transition>) -> Self
    public static func route<RoutedCoordinator: Coordinating>(_ route: RoutedCoordinator.Route, on coordinator: RoutedCoordinator) -> Self
    public static func trigger<Route: Routable>(_ route: Route, on router: any Router<Route>) -> Self
    public static func perform(_ action: @escaping @MainActor () -> Void) -> Self
    public static func perform<TransitionType: TransitionProtocol>(_ transition: TransitionType, on viewController: TransitionType.ViewController) -> Self
}

extension Transition where ViewController: UINavigationController {
    public static func push(_ presentable: any ViewPresentable, animation: ViewControllerAnimation? = nil) -> Self
    public static func pop(animation: ViewControllerAnimation? = nil) -> Self
    public static func pop(to presentable: any ViewPresentable, animation: ViewControllerAnimation? = nil) -> Self
    public static func popToRoot(animation: ViewControllerAnimation? = nil) -> Self
    public static func set(_ presentables: [any ViewPresentable], animation: ViewControllerAnimation? = nil) -> Self
}

extension Transition where ViewController: UISplitViewController {
    public static func set(_ presentables: [any ViewPresentable]) -> Self
    public static func set(_ presentable: (any ViewPresentable)?, for column: UISplitViewController.Column) -> Self
    public static func show(_ column: UISplitViewController.Column) -> Self
    public static func hide(_ column: UISplitViewController.Column) -> Self
}

extension Transition where ViewController: UITabBarController {
    public static func set(_ presentables: [any ViewPresentable], animation: ViewControllerAnimation? = nil) -> Self
    public static func select(_ presentable: any ViewPresentable, animation: ViewControllerAnimation? = nil) -> Self
    public static func selectItem(at index: Int, animation: ViewControllerAnimation? = nil) -> Self
}

extension Transition where ViewController: UIPageViewController {
    public static func set(_ firstPage: any ViewPresentable, _ secondPage: (any ViewPresentable)? = nil, direction: UIPageViewController.NavigationDirection) -> Self
}
```

`present` 靠 UIKit 怎样对待 completion 闭包来判断结果：推迟时 UIKit 一直持有它，之后调用；拒绝、或呈现没完成就被关掉时，UIKit 不调用就释放它。库把闭包包进 `FallbackCompletion`，释放而未调用时记警告并在主线程稍后一轮收尾，不送 `presented(from:)`。分页被 UIKit 忽略的换页也用它。被呈现者已在别处呈现时 UIKit 会抛异常，库在调用前拦下。`show` / `showDetail` 没有容器接手时改走同一条呈现路径。

`performTransition` 与 `trigger` 强引用协调器直到转场结束：子协调器自己关闭后会被父节点释放，弱引用会丢掉调用方的 completion。AppKit 端的 `trigger` 同样改为强引用。`.route(_:on:)` 指向自己或祖先时不把它加为子节点，否则树会成环；这条规则放在共用的 `CoordinatorNode` 里，两端都有效。`.route(_:on:)` 的 `presentables` 只列被转交的协调器，它那条转场要展示的由它自己收养。

容器内容的改动（push、pop、set、`show`、`showDetail`、切换标签）共用一个内部实现，因为 UIKit 在别的转场进行中时会推迟改动：改动前记下已有的 `transitionCoordinator`；改动后已经到位、又没有属于自己的动画就立即收尾，有就等它结束；还没到位就等前一个转场结束再看一次。前一个改动没到位时，后一个排在它后面发起，这样 `pop` 取到的总是真实的栈顶。每条路径都会终止，确认改动没有发生时记警告并收尾。`show` / `showDetail` 先找出真正接手的容器；UIKit 会自己呈现的情形改走库的呈现路径。

返回手势：导航控制器的 delegate 只要实现了 `navigationController(_:animationControllerFor:from:to:)`，哪怕返回 `nil`，UIKit 就关掉自己的侧滑返回。所以 `NavigationAnimationDelegate` 平时不声明这个方法，只在用到自定义动画、或用户的 delegate 实现了它时才声明，并在那期间接管手势。`set(_:for:)` 与 `show(_:)` 没有系统回调，改完即收尾。

### UIKitCoordinator 的协调器

```swift
@MainActor
public protocol Coordinating<Route, Transition>: CoordinatorNode, Router {
    associatedtype Transition: TransitionProtocol

    func prepareTransition(for route: Route) -> Transition
    func performTransition(_ transition: Transition, with options: TransitionOptions, completion: PresentationHandler?)
    func completeTransition(for route: Route)
}

open class ViewCoordinator<Route: Routable, Transition: TransitionProtocol>: CoordinatorNode, Coordinating, ViewPresentable, PresentationObserving {
    public let rootViewController: Transition.ViewController

    public init(rootViewController: Transition.ViewController, initialRoute: Route?)
    public init(rootViewController: Transition.ViewController, initialTransition: Transition?)

    open func trigger(_ route: Route, with options: TransitionOptions, completion: PresentationHandler?)
    open func prepareTransition(for route: Route) -> Transition
    open func performTransition(_ transition: Transition, with options: TransitionOptions = .default, completion: PresentationHandler? = nil)
    open func completeTransition(for route: Route)
    open func presented(from presentable: (any Presentable)?)
    public func completedRoutes() -> AsyncStream<Route>

    public func registerInteractiveTransition<GestureRecognizer: UIGestureRecognizer>(
        for route: Route,
        triggeredBy recognizer: GestureRecognizer,
        handler: @escaping @MainActor (_ recognizer: GestureRecognizer, _ startTransition: () -> (any TransitionAnimation)?) -> Void,
        completion: PresentationHandler? = nil
    )
    public func registerInteractiveTransition<GestureRecognizer: UIGestureRecognizer>(
        for route: Route,
        triggeredBy recognizer: GestureRecognizer,
        progress: @escaping @MainActor (GestureRecognizer) -> CGFloat,
        shouldFinish: @escaping @MainActor (GestureRecognizer) -> Bool,
        completion: PresentationHandler? = nil
    )
    public func unregisterInteractiveTransitions(triggeredBy recognizer: UIGestureRecognizer)
}

open class NavigationCoordinator<Route: Routable>: ViewCoordinator<Route, NavigationTransition>
open class SplitCoordinator<Route: Routable>: ViewCoordinator<Route, SplitTransition>
open class TabBarCoordinator<Route: Routable>: ViewCoordinator<Route, TabBarTransition>
open class PageCoordinator<Route: Routable>: ViewCoordinator<Route, PageTransition>
```

- UIKit 端的基类就是 `ViewCoordinator`，没有不带视图控制器的 `Coordinator`：UIKit 的转场总要一个宿主。
- `isRemovableFromParent` 为真的条件：根控制器没有正在呈现或被呈现、没有 `parent`、`viewIfLoaded` 不在窗口里。不会加载视图。

### RxCoordinator

`Router.rx.trigger()` 与 `rx.trigger(_:)` 只用到 `SwiftCoordinator`。具体协调器的 `rx`（`trigger` 与 `completedRoutes`）在两个平台各有一个入口，因此这个模块还依赖两个平台模块；返回同一个只带 `Route` 泛型参数的 `ReactiveCoordinator<Route>`，内部持有 `any Router<Route>` 与 `CoordinatorNode`。入口必须写在类的扩展里：两端的协调器都是 `NSObject`，写在协议扩展里会与 RxCocoa 给 `NSObject` 加的 `rx` 冲突。

## 影响

### 源码兼容性（source compatibility）

新仓库、新模块名，不迁移的下游不受影响。迁移的下游照下表改；完整版写进 `docs/MigratingToSwiftCoordinator.md`。

**从 CocoaCoordinator 来**

| 改前 | 改后 |
|---|---|
| `import CocoaCoordinator` / `RxCocoaCoordinator` | `import AppKitCoordinator` / `RxCoordinator` |
| `contextTrigger(route)`、`contextTrigger(_:with:completion:)` | `trigger(route)`、`trigger(_:with:completion:)` |
| 实现 `contextTrigger` 的自定义路由器 | 实现 `trigger(_:with:completion:)`，completion 不带参数 |
| `mode: .asSheet`、`.asPopover(relativeToRect:ofView:…)` | `mode: .sheet`、`.popover(relativeTo:of:…)` |
| `.select(index:)`、`.remove(at:)` | `.selectItem(at:)`、`.removeItem(at:)` |
| `.expand(itemAt:)`、`.collapse(itemAt:)` | `.expandItem(at:)`、`.collapseItem(at:)` |
| `.route(on: coordinator, to: route)` | `.route(route, on: coordinator)` |
| `Transition(presentables:) { window, view, options, completion in … completion?() }` | `Transition(presentables:) { context, completion in … completion() }` |

**从 XCoordinator 来**

| 改前 | 改后 |
|---|---|
| `import XCoordinator` / `XCoordinatorRx` | `import UIKitCoordinator` / `RxCoordinator` |
| `Route`（协议）、`RouteType` | `Routable`、`Route` |
| `BaseCoordinator<RouteType, TransitionType>` | `ViewCoordinator<Route, Transition>` |
| `ViewCoordinator<RouteType>` | `ViewCoordinator<Route, BasicViewTransition>` |
| `extension Transition where RootViewController: …` | `extension Transition where ViewController: …` |
| `Transition(presentables: [], animationInUse: nil) { rootViewController, options, completion in … completion?() }` | `Transition { context, completion in … completion() }` |
| `Transition { Push { … } }` 等组件写法 | `.push(…)` 等工厂方法 |
| `await router.trigger(route)` | `await router.triggerAndWait(route)` |
| 自定义路由器的 `viewController`、`router(for:)` | 删掉 |
| `Animation` | `ViewControllerAnimation` |

### 下游影响

- **RuntimeViewer**：由它自己的提案迁移，两端一次改完。
- **CodeOrganizer、StarLight、NeteaseCloudMusicUploader、UXKitCoordinator**：继续用归档的 CocoaCoordinator 0.6.0，照常构建；归档后旧库不再修 bug。
- **FormMaster**：用上游 XCoordinator，不受影响。

### 文档与示例

0.1.0 的 release note 写三件事：取代哪两个库、迁移对照表的位置、最低系统与 Xcode 27。

## API 演进与废弃策略

- 34 处弃用声明直接删除，不带进新库；原定在 CocoaCoordinator 0.7.0 做的删除就此完成，旧库不再发 0.7.0。
- 0.x 期间允许破坏性改动。RV 试迁时发现的接口问题，在打 0.1.0 之前改掉。

## 落地步骤

1. **建仓，模块改名（完成）** —— 改动地图 `Package.swift`、三个目录改名
   - 依赖：无
   - 行为：
     - 新仓库带着 CocoaCoordinator 的全部提交历史，没有旧 tag
     - 产品为 `AppKitCoordinator` 与 `RxCoordinator`，弃用 API 仍在，原有测试只改 import 就全部通过
   - 验收：在新仓库跑 `swift test` 与 `swift test --traits StateRestoration` → 两次退出码 0，测试数与 CocoaCoordinator 相同；`git log --oneline | wc -l` 不少于 78，`git tag` 为空
   - 证据：与步骤 2–4 一起验证（改名漏了一处，步骤 2 补上，单独这一步编不过）。`git log --oneline | wc -l` → 82，`git tag` 为空；`swift test` 两种配置 → 退出码 0
2. **抽出 `SwiftCoordinator` 与 `CoordinatorSupport`（完成）** —— 改动地图两个新模块
   - 依赖：步骤 1
   - 行为：
     - 只 import `SwiftCoordinator` 就能声明路由、实现一个自定义路由器
     - 核心模块的源码里没有 AppKit / UIKit 的 import
     - `any Router<Route>` 可以直接当 `Sendable` 值传递
     - 路由枚举可以在非主线程比较与编码
   - 验收：`swift build --target SwiftCoordinator` → 退出码 0；`swift test --filter SwiftCoordinatorTests` → 退出码 0，且往核心里临时加一行 `import AppKit` 时边界测试失败
   - 证据：`SwiftCoordinatorTests` 7 个测试通过；往 `Router.swift` 加 `import AppKit` 后 `CoreBoundaryTests` → 退出码 1，`the core module imports no user interface framework` 失败
3. **删掉弃用 API（完成）** —— 改动地图「34 处弃用声明」、状态恢复改名
   - 依赖：步骤 2
   - 行为：
     - 自定义路由器只实现 `trigger(_:with:completion:)` 即可，漏写会编译报错而不是运行时无限递归
     - 状态恢复在新的键名下照常存取路由
   - 验收：`grep -rn "deprecated" Sources` → 没有输出；两种 trait 配置的 `swift test` → 退出码 0
   - 证据：`grep -rn "deprecated" Sources` → 没有输出；`swift test` → 退出码 0，92 个测试；`--traits StateRestoration` → 退出码 0，114 个。漏写 `trigger` 的路由器类型检查报 `does not conform to protocol 'Router'`
4. **协调器树：换类型，转场中的子节点不剪；AppKit 端加 `perform(_:)`（完成）** —— 改动地图 `CoordinatorNode`、`Transition+Init`
   - 依赖：步骤 2
   - 行为：
     - 转场还没结束时，另一条路由完成不会剪掉它要展示的协调器
     - 同一个子节点出现在两次转场里，两次都结束后才能被剪
     - 转场进行中显式 `removeChild` 立即生效
     - `.multiple(.a, .perform { … }, .b)` 按顺序执行中间的代码
   - 验收：先写第一条的测试并看到它在旧实现上失败，再改实现 → `swift test` 退出码 0
   - 证据：去掉 `holdChildren(of:)` 里计数的一行 → 退出码 1，三种协调器、两次转场、关窗五条测试失败；恢复后随步骤 3 的两次 `swift test` 通过
5. **UIKit 基础：转场、`ViewCoordinator`、呈现、嵌入、重定向路由器（完成）** —— 改动地图 `UIKitCoordinator` 前六行
   - 依赖：步骤 4
   - 行为：
     - 初始路由在 `init` 返回前已执行，且不带动画
     - 每个转场的 completion 恰好调用一次，漏调或多调会被报告
     - present 结束后，被展示者收到 `presented(from:)`，随后才是调用方的 completion
     - 子协调器自己 `.dismiss()` 后，从父协调器的子节点里消失
     - 根控制器还在界面上的子协调器不会被剪
     - 剪枝判断不会加载视图
     - `embed` 默认替换容器里原有的子控制器
     - 宿主不在窗口里时，present 照样 completion 并记警告，`.multiple` 的下一步照常执行
     - 宿主 App 里显示窗口后，present 与 dismiss 都能完成
   - 验收：包的 scheme 以 `platform=macOS,variant=Mac Catalyst` 跑 `xcodebuild test`，再在 `TestHost` 里跑需要窗口的测试（都带 10 分钟时限） → 退出码 0
   - 证据：Catalyst 包测试 → 退出码 0，181 条（`UIKitCoordinatorTests` 166 条）；`TestHost` → 退出码 0，97 条。两次运行覆盖步骤 5–8
6. **导航与分栏（完成）** —— 改动地图 `Navigation/`、`Split/`
   - 依赖：步骤 5
   - 行为：
     - 带动画的 push 在动画结束后才 completion，被推入者收到 `presented(from:)`
     - 不带动画的 push、pop、set 立即 completion
     - 默认情形、用自定义动画、用户的 delegate 提供动画时，侧滑返回都能用
     - 用户侧滑返回后，被移出栈的协调器从子节点里消失
     - 别的转场还在进行时触发的改动，等它真正完成后才 completion，协调器不会被提前剪掉
     - 用户通过 `delegate` 设置的导航 delegate 照常收到回调
     - `.set(_:for:)` 设置指定列，`.show(_:)` 在折叠的分栏里把该列带到前面
   - 验收：同步骤 5 的命令 → 退出码 0
   - 证据：同步骤 5 的两次运行；别的转场进行中的改动由 `testPushWithoutAnimationDuringACustomPush`、`testPopAfterAPostponedPushPopsWhatWasPushed` 等覆盖。侧滑返回用最小 app 在 iPhone 模拟器（iOS 26.5、27.2）上划过
7. **标签页与分页（完成）** —— 改动地图 `Tab/`、`Page/`
   - 依赖：步骤 5
   - 行为：
     - `.selectItem(at:)` 与 `.select(_:)` 切到对应标签
     - 分页协调器按顺序给出前后页，`loop` 时首尾相接
   - 验收：同步骤 5 的命令 → 退出码 0
   - 证据：同步骤 5 的两次运行；窗口测试另查出「更多」里的旧协调器清不掉，修前失败、修后通过
8. **自定义动画与交互转场（完成）** —— 改动地图 `Animations/`
   - 依赖：步骤 6
   - 行为：
     - 带动画的 push 使用给定的动画对象，pop 使用它的返回动画
     - `animation: .default` 清掉之前设置的自定义动画
     - 注销交互转场后，手势不再触发路由
     - 手势完成的交互转场报告路由完成，被取消的不报告；手势先于转场结束时也一样
   - 验收：同步骤 5 的命令 → 退出码 0
   - 证据：同步骤 5 的两次运行。修前失败：手势在转场真正开始前取消时，页面照样推入并被报告；注销时转场冻住

C1. **检查点：两端都能用（完成）** —— 依赖：步骤 3、8
   - 验收：macOS、Mac Catalyst、iOS、visionOS、tvOS 五个目标各编译一次 → 全部退出码 0；macOS 与 Catalyst 的全部测试 → 退出码 0。到这里 RV 提案可以依赖本库的功能分支开始试迁
   - 证据：同一提交上七项：macOS 两种 trait 配置、Catalyst 包测试、`TestHost`、iOS、tvOS、visionOS 编译 → 退出码全为 0，条数见「实测结果」

9. **Rx 绑定合并（完成）** —— 改动地图 `RxCoordinator`
   - 依赖：步骤 5
   - 行为：
     - 两端的 `router.rx.trigger()` 与 `coordinator.rx.completedRoutes` 写法相同
     - 主线程上的事件同步触发路由
   - 验收：macOS 与 Catalyst 各跑一遍 `RxCoordinatorTests` → 退出码 0
   - 证据：macOS `swift test` → 退出码 0，Catalyst `-only-testing:RxCoordinatorTests` → 退出码 0，两端各 8 条，测试本体没有平台分支
10. **切到 Swift 6 模式（完成）** —— 改动地图 `Package.swift`
   - 依赖：步骤 9
   - 行为：所有模块在 Swift 6 模式与新包默认开关下编译，没有并发警告；行为不变
   - 验收：C1 的五个目标重编 → 退出码 0，日志里没有 `warning:`；全部测试 → 退出码 0
   - 证据：七项验证的日志里 `Sources/`、`Tests/` 下 `warning:` 为 0；`swift test` 默认 114 条、带 trait 137 条，Catalyst 181 条，全部通过
11. **文档（完成）** —— 改动地图文档几行
   - 依赖：步骤 10
   - 行为：README 覆盖两个平台的最小示例；迁移对照表覆盖「影响」一节的全部条目；LICENSE 有两份版权声明；`CLAUDE.md` 的约束与现状一致
   - 验收：README 里的两个示例放进测试 target 编译 → 退出码 0
   - 证据：两个示例在 `ReadmeExampleTests.swift` 里，随 macOS 与 Catalyst 的测试编译并通过；`LICENSE` 有两行版权声明

C2. **检查点：RV 试迁通过（完成）** —— 依赖：步骤 11、RV 提案的试迁步骤
   - 验收：RV 提案用本地路径的那一步全部通过 → 试迁中发现的接口问题已改回本库，且 C1 的验收重跑通过
   - 证据：RV 提案的步骤 1–3 与 C1 通过。试迁中查出的侧滑返回失效等问题已改回本库，C1 的七项在最后一个代码提交上重跑 → 退出码全为 0

12. **发布 0.1.0（完成）** —— 无代码改动
   - 依赖：C2
   - 行为：GitHub 上有 0.1.0 tag 与 release note，RV 能按版本拉取
   - 验收：在空目录新建一个依赖 `from: "0.1.0"` 的包并 `swift build` → 退出码 0
   - 证据：空目录里新建的包依赖 `from: "0.1.0"`，用到 `SwiftCoordinator`、`AppKitCoordinator`、`RxCoordinator`，`swift run` → 退出码 0，解析到 0.1.0，路由的 completion 被调用
13. **归档两个旧仓库（完成）** —— 改动地图最后一行
   - 依赖：RV 提案整体验收通过
   - 行为：两个旧仓库的 README 指向新库并处于归档状态；不迁移的下游照常拉取
   - 验收：`gh repo view <仓库> --json isArchived` → 两个都是 `true`；清掉缓存后在 StarLight 的 `Components` 跑 `swift package resolve` → 退出码 0
   - 证据：`gh repo view --json isArchived` → 两个都是 `true`，README 开头指向本库；临时包依赖 CocoaCoordinator 0.6.0 与 XCoordinator fork 3.0.0-beta.1，`swift build` → 退出码 0（没有在 StarLight 的检出里跑，免得改动它的锁定文件）

## 实测结果

提交 `fd15178`，Xcode 27.2，macOS 27.2：

| 验证 | 退出码 | 结果 |
|---|---|---|
| macOS `swift test` | 0 | 114 条 |
| macOS `swift test --traits StateRestoration` | 0 | 137 条 |
| Catalyst 包测试 | 0 | 181 条 |
| Catalyst 窗口测试（`TestHost`） | 0 | 97 条 |
| iOS、tvOS、visionOS 编译 | 0 | 自有代码 0 警告 |

侧滑返回在 iPhone 模拟器（iOS 26.5、27.2）上划过六种情形，结果都正确：系统动画、app 的 delegate 提供动画、自定义动画的完成 / 慢滑取消 / 轻划、自定义动画之后再用系统侧滑。没有在真机上跑。

## 后续项

- **其余下游的迁移**：CodeOrganizer 用量最大（45 个文件），其次 StarLight、NeteaseCloudMusicUploader；FormMaster 要先提到 iOS 15。各自另开提案。
- **AppKitPlus 导航控制器的转场**：RV 的 `Transition+Navigation.swift` 与 UIKit 端的导航转场同形，以后可以用一个 trait 收进 `AppKitCoordinator`；先在 RV 里稳定。
- **随库提供测试替身**：RV 自己写了两个记录路由的 `MockRouter` 和一个「未实现」路由器，以后可以做成一个测试支持产品。
- **放在容器里被一起关掉的子协调器**：根控制器在被呈现的导航控制器里时，子协调器关掉整个导航控制器后，要等父协调器下一次转场才离开 `children`，因为那时它的根控制器还有 `parent`。XCoordinator 相同；要改得重新定义「在界面上」，不能误剪还没进窗口的容器。
- **用户下滑关闭 sheet 后的剪枝**：与 XCoordinator 现状相同，要等下一次转场才剪；需要接管 presentation controller 的 delegate，另行评估。

## 决策日志

| 日期 | 变更 | 说明 |
|------|------|------|
| 2026-12-26 | Created as Draft | 用一个同时支持 AppKit 与 UIKit 的新库取代 CocoaCoordinator 与 XCoordinator fork，首要目标是让 RV 两端用同一套路由写法 |
| 2026-12-26 | 可选工序 | 用了带验收、独立方案对比、做小实验 |
| 2026-12-26 | 独立方案对比 | 差异 6 处：问用户 1 处（动画与分页搬不搬），查证吸收 5 处（先 Swift 5 后 Swift 6、转场中的子节点会被提前剪掉、状态恢复的归档名、RV 里第二个 `MockRouter` 与写死库名的测试、两份版权声明） |
| 2026-12-26 | 模块划分 | 用户选核心加平台模块；否了单模块加条件编译，因为核心类型会与界面类型混在一起 |
| 2026-12-26 | UIKit 端接口 | 用户选与 AppKit 端统一；否了保留 XCoordinator 的名字，因为 RV 仍要写平台分支 |
| 2026-12-26 | 搬运范围 | 用户选四种容器加自定义动画；深链接、Peek、Combine、组件写法不搬 |
| 2026-12-26 | 弃用 API | 用户选不带进新库，RV 迁移时一次改完 |
| 2026-12-26 | 协调器树的位置 | 放进不发布的 `CoordinatorSupport`，父类按平台选择。否了「两端各写一份」（同一套规则维护两遍），也否了「放进核心模块」（核心会因此 import AppKit） |
| 2026-12-26 | 归档与历史 | 用户定：RV 验收后归档两个旧仓库；新仓库延续 CocoaCoordinator 的提交历史 |
| 2026-12-26 | UIKit 测试分两层 | 小实验查明无宿主时不能创建窗口：不需要窗口的跑包测试，需要窗口的放进最小宿主 App |
| 2026-12-26 | `present` 被拒绝时由库收尾 | 小实验查明 UIKit 此时不调用 completion，会让整串转场停住 |
| 2026-12-26 | `present` 区分推迟与拒绝 | 宿主正在转场时呈现只是推迟，此刻 `presentingViewController` 也是 `nil`；改为看 completion 闭包是否被释放，窗口测试证实三种情况都成立 |
| 2026-12-26 | 窗口测试用 Catalyst 加宿主 App | 实测成立，不需要为库的测试启动 iOS 模拟器 |
| 2026-12-26 | 协调器只有一个父节点，持有按次计 | 自审发现同一协调器会同时挂在两个父节点下，任一方移除都拆掉它的子树；两次转场的持有也会互相扣掉 |
| 2026-12-26 | 动画方法按需声明 | RV 在 iPhone 模拟器上侧滑返回失效，逐个变体试出 UIKit 只看 delegate 有没有实现该方法 |
| 2026-12-26 | Accepted | 用户批准，开始实现；可选工序改为再加两道：每步交给 subagent、几步同时做（步骤 6、7、9） |
| 2026-12-27 | 换窗口内容前先关掉旧内容弹出的东西 | 旧内容离开窗口后，它和它的子控制器弹出的 sheet 没有 `.dismiss()` 够得到；`setRoot(for:)` 与 `.show(_:)` 共用一个实现 |
| 2026-12-27 | 不改的审查发现单独留档 | 放在 `docs/ReviewAdjudications.md`，以后的审查先对照它 |
| 2026-12-27 | Implemented | 随 0.1.0 合进 `main`，取号 0004。配套文档是 README 与迁移指南；没有新术语要登记 |
| 2026-12-28 | 归档两个旧仓库 | RV 换到 0.3.0 并经用户验收，步骤 13 完成，全部步骤做完 |
