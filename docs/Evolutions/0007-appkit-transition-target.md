# 0007 - AppKit 端的 Transition 改成单个参数

- **状态**: Implemented
- **作者**: JH
- **创建日期**: 2026-12-27
- **最后更新**: 2026-12-28
- **所属愿景**: 无
- **关联提案**: 前序：[UIKit 端的 SceneCoordinator 与 AppCoordinator](0005-uikit-scene-coordinator.md)，UIKit 端在那里改成 `Transition<Target>`。RuntimeViewer（下称 RV）的正式迁移见它仓库里的《升级到 swift-coordinator 0.3.0》
- **实现分支 / PR**: `feature/appkit-transition-target`
- **配套文档**: [README](../../README.md)、[迁移指南](../MigratingToSwiftCoordinator.md#from-swift-coordinator-020)
- **网页版**: 同目录同名的 `.html`

## 摘要

AppKit 端的 `Transition<WindowController, ViewController>` 改成 `Transition<Target>`，与 UIKit 端同形：参数就是转场作用的那个对象，视图控制器、窗口控制器或 app。声明里不再出现 `Void`，上下文里的对象不再是可选值，用错地方由编译器拦下。这是破坏性改动，随 0.3.0 发布，发布排在 RV 3.1.0 之后。

## 动机

- **第二个参数多半是噪音。** RV 的 Mac 端 13 个协调器里，8 个写成 `Transition<Void, X>`，`Void` 不表达任何东西；5 个窗口协调器里也只有 3 个用得到内容控制器的类型。
- **两个控制器都是可选值。** 每个内置转场都要先判空，判不出来只能记一条警告；自定义转场照样得写 `guard let`。对着没有窗口的协调器写窗口转场，要到运行时才知道。
- **两端写法对不上。** 0.2.0 起两端同是 app、scene、视图三层，自定义转场却要写成两种样子，`perform` 的签名也不同。
- **现在改最便宜。** Mac 端已迁到本库的下游只有 RV，StarLight 等项目还在旧库 CocoaCoordinator 上。

## 前期调研

### 谁在用第二个参数

| RV 的窗口协调器 | 对窗口做的内容转场 |
|---|---|
| `MainCoordinator` | `.set(sidebar:content:inspector:)`，`.expandItem(at:)` 四处 |
| `ExportingCoordinator`、`BatchExportingCoordinator` | RV 自己写的 `.set([…])`、`.select(index:)` |
| `SpecializationCoordinator`、`NamingWordCloudCoordinator` | 没有；只用 `.dismiss()`、`.presentOnRoot(…)` 等对任何内容都成立的转场 |

RV 另有三组自己的转场扩展（导航、标签页、导出），以及一个直接继承基类 `Coordinator` 的 app 路由，它的路由全都返回 `.none()`。

### 内容控制器什么时候读

`Context.viewController` 在没有显式给出时，读取那一刻回退到窗口控制器的 `contentViewController`。但窗口协调器执行转场时，会把当时的内容控制器显式传进去，一串 `.multiple` 从头用到尾。所以 0.2.0 里 `.multiple(.show(B), .present(page, …))` 只有在窗口原本没有内容时才从 B 弹出，否则从已经离开窗口的旧内容弹出。改形之后一律执行到那一步才读。

### 验证过什么

- **小实验：对内容控制器的转场能不能简写** —— 做法：按新形状写一份草图，在窗口协调器里写 `.perform(.set(sidebar:…), on: splitViewController)`；结论：UIKit 端现有的泛型 `perform(_:on:)` 推不出（`type 'TransitionProtocol' has no member 'set'`），加一个参数是具体 `Transition<Other>` 的重载就能推出，和原有的泛型版本不冲突；对分栏控制器写标签页的转场，编译报错并指明原因；证据：`swiftc -typecheck -swift-version 6`，加重载前退出码 1、加后 0、故意写错时 1。
- **小实验：协调器类与旧名字** —— 结论：三种协调器按新约束都编得过；`extension Transition where ViewController: X` 在旧名标为不可用后，报「'ViewController' has been renamed to 'Target'」；双参数写法报「too many type parameters」，没有办法兼容；证据：同上。

## 提议方案

- **一个参数，就是作用的对象。**

  | 协调器 | 作用的对象 | 转场的名字 |
  |---|---|---|
  | `ViewCoordinator` | `NSViewController` 或其子类 | `BasicViewTransition`、`SplitTransition`、`TabTransition`，或 `Transition<X>` |
  | `SceneCoordinator` | `NSWindowController` 或其子类 | `SceneTransition`，或 `Transition<X>` |
  | `AppCoordinator` | `NSApplication` | `AppTransition` |

- **上下文里的对象一定存在。** `context.target` 不是可选值；另按类型提供 `context.viewController`、`context.windowController`、`context.application`。
- **窗口上照样能弹出和关闭。** `present`、`presentOnRoot`、`dismiss`、`dismissToRoot` 对窗口也可用，从窗口当时的内容控制器发起，执行到那一步才去读。窗口没有内容时记警告并收尾。
- **对内容控制器做专有转场，写明是哪个控制器**：`.perform(.set(sidebar:…), on: splitViewController)`。两端都加上能简写的重载。
- **基类 `Coordinator` 不再对外开放继承**，与 UIKit 端一致：作用的对象由三个子类提供，直接继承它没有意义。只转发路由、不做转场的类型直接实现 `Router`。
- **旧名字直接删掉**：`ViewTransition<X>` 写 `Transition<X>`，`BasicSceneTransition` 写 `SceneTransition`。扩展里的旧参数名 `ViewController`、`WindowController` 标为不可用，只为给出改名提示。

### 没问就定的假设

- 上下文里不提供 `window`：读 `NSWindowController.window` 会触发加载，而有几处转场特意只看已加载的窗口，由写转场的人自己选。
- `rootViewController` 与 `rootWindowController` 仍是具体类型；初始路由仍在 `init` 里同步执行；各处的执行顺序与引用强弱照旧，不顺手向 UIKit 端看齐。

### 非目标

- **把两端的 `Transition` 合成一个类型**：UIKit 端多出动画与参与者两项。合并不影响调用方，以后可以不破坏地做。
- **「按窗口当前内容」的转场**（`performOnContent`）：用户选了指明控制器；同一件事不留两种写法。
- **正式迁移 RV**：这里只在分支上试迁，证明接口够用。

## 改动地图

| 文件 / 类型 | 动作 | 改什么 | 为什么 | 步骤 |
|---|---|---|---|---|
| `Sources/AppKitCoordinator/Transitions/{Transition,TransitionProtocol}.swift` | 改 | 单个 `Target`；`Context.target` 非可选；按类型提供的三个别名；旧参数名标不可用 | 形状本身 | 1 |
| `Sources/AppKitCoordinator/Transitions/Common/*.swift` | 改 | `BasicViewTransition`、`SceneTransition`、`AppTransition`，新增 `SplitTransition`、`TabTransition`；删 `ViewTransition`、`BasicSceneTransition` | 与 UIKit 端同名 | 1 |
| `Sources/AppKitCoordinator/Transitions/Transition+{Init,Embed,SplitView,TabView,Global}.swift` | 改 | 约束换成 `Target`，去掉判空；`perform(_:on:in:)` 改成 `perform(_:on:)` | 同上 | 1 |
| `Sources/AppKitCoordinator/Transitions/Transition+Window.swift` | 改 | 约束换成 `Target`；新增窗口版的 `present` 一族 | 窗口也能弹出内容 | 1 |
| `Sources/AppKitCoordinator/Coordinators/{Coordinator,ViewCoordinator,SceneCoordinator,AppCoordinator}.swift` | 改 | 基类持有转场的公共流程，子类提供作用的对象；基类构造器不公开 | 每个协调器都有确定的对象 | 1 |
| `Tests/AppKitCoordinatorTests/*.swift`、`Tests/RxCoordinatorTests/TestSupport.swift` | 改 | 传 `nil` 的地方换成真实对象；测「没有上下文」的用例改测「窗口没有内容」 | 跟着改 | 1 |
| `Sources/{AppKitCoordinator,UIKitCoordinator}/Transitions/Transition+Init.swift` | 改 | `perform(_:on:)` 加具体类型的重载 | 让简写推得出 | 2 |
| `Examples/AppKitExample/Coordinators/*.swift` | 改 | 换成新名字 | 示例 | 3 |
| `README.md`、`docs/MigratingToSwiftCoordinator.md`、`CLAUDE.md` | 改 | 两端统一的写法；从 0.2.0 升级的对照表；约束 | 文档 | 3 |

## 架构图

```text
before                                              after
Transition<WindowController, ViewController>        Transition<Target>
  Context                                             Context
    windowController: WindowController?   -             target: Target             +
    viewController:   ViewController?     -             options
    options

ViewCoordinator   Transition<Void, X>               Transition<X>                 X: NSViewController
SceneCoordinator  Transition<W, X>                  Transition<W>                 W: NSWindowController
AppCoordinator    Transition<Void, Void>            Transition<NSApplication>
```

```text
SceneCoordinator, one .multiple chain
  .show(splitViewController)                      on the window controller
  .perform(.set(sidebar:...), on: splitVC)        on the split view controller, checked by the compiler
  .present(page, mode: .sheet)                    on the window's content, read when the step runs
```

## 界面原型图

无：库的接口改动，不涉及界面布局。

## 详细设计

```swift
@MainActor
public protocol TransitionProtocol<Target> {
    associatedtype Target: AnyObject
    var presentables: [any Presentable] { get }
    func perform(on target: Target, with options: TransitionOptions, completion: PresentationHandler?)
    static func multiple(_ transitions: [Self]) -> Self
}

@MainActor
public struct Transition<Target: AnyObject>: TransitionProtocol {
    public struct Context {
        public let target: Target
        public let options: TransitionOptions
    }
    public init(presentables: [any Presentable] = [], perform: @escaping @MainActor (Context, @escaping PresentationHandler) -> Void)
}

extension Transition.Context where Target: NSViewController { public var viewController: Target { get } }
extension Transition.Context where Target: NSWindowController { public var windowController: Target { get } }
extension Transition.Context where Target: NSApplication { public var application: Target { get } }

public typealias BasicViewTransition = Transition<NSViewController>
public typealias SplitTransition = Transition<NSSplitViewController>
public typealias TabTransition = Transition<NSTabViewController>
public typealias SceneTransition = Transition<NSWindowController>
public typealias AppTransition = Transition<NSApplication>

extension Transition {
    /// Both platforms.
    public static func perform<OtherTarget>(_ transition: Transition<OtherTarget>, on target: OtherTarget) -> Self
}
```

- `presentables` 有了默认值，与 UIKit 端一致。
- `.show(_:)`、`.perform(_:on:)` 标明「谁成为哪个窗口的内容」的机制不变，比较的仍是对象是否同一个。
- `embed` 与 `transition(to:in:)` 约束在视图控制器上；窗口协调器要用时写 `.perform(.embed(…), on: contentViewController)`。
- 基类的构造器收回后，`AppCoordinator` 重新声明自己的两个公开构造器。

自定义转场，两端从此一样：

```swift
extension Transition where Target: NSNavigationController {
    static func push(_ presentable: any ViewPresentable) -> Self {
        Self(presentables: [presentable]) { context, completion in
            context.viewController.pushViewController(presentable.viewController, animated: context.options.animated)
            presentable.notifyPresented(from: context.viewController)
            completion()
        }
    }
}
```

## 影响

### 源码兼容性（source compatibility）

破坏性，只影响 AppKit 端：

| 旧写法 | 新写法 |
|---|---|
| `Transition<Void, X>`、`ViewTransition<X>` | `Transition<X>` |
| `Transition<W, X>`、`SceneTransition<W, X>` | `Transition<W>`；对 X 专有的转场写 `.perform(…, on: x)` |
| `BasicSceneTransition` | `SceneTransition` |
| `extension Transition where ViewController: X` | `where Target: X`；去掉 `context.viewController` 上的可选判断 |
| `extension Transition where WindowController: W` | `where Target: W` |
| `transition.perform(on: nil, in: x, with:completion:)` | `transition.perform(on: x, with:completion:)` |
| `.perform(transition, on: window, in: x)` | `.perform(transition, on: x)` 或 `on: window` |
| 窗口协调器里的 `.embed(…)`、`.transition(to:in:)`、`.removeEmbedded(…)` | `.perform(.embed(…), on: contentViewController)` |
| 自己实现 `TransitionProtocol`，或对它泛型的代码 | 关联类型改成 `Target`，`perform(on:with:completion:)` |
| 直接继承 `Coordinator<Route, AppTransition>` | 继承 `AppCoordinator<Route>`，或直接实现 `Router` |

行为变化：窗口协调器的一串转场里，`.show(_:)` 之后的 `present`、`dismiss` 作用在新内容上，见「内容控制器什么时候读」。

UIKit 端只多一个重载，已有代码不受影响。

### 下游影响

- RV 的 Mac 端要改 11 处类型声明、3 个窗口协调器里的内容转场、3 组转场扩展和 1 个测试文件，步骤 4 试迁。它声明的是 `from: "0.1.0"`，0.3.0 发布后重新解析依赖会自动升上来、编不过，所以发布排在它 3.1.0 之后。

## API 演进与废弃策略

`ViewTransition`、`BasicSceneTransition` 与双参数形式直接移除，不留弃用期；1.0 之前的次版本允许这样做。

## 落地步骤

1. **类型、协调器与内置转场（完成）** —— 改动地图标步骤 1 的各行
   - 依赖：无
   - 行为：
     - 原有行为的测试全部保留，只改写法
     - 窗口上的 `present` 看得到同一串转场里前一步装上的内容
     - 窗口没有内容时，`present`、`dismiss` 记警告并恰好收尾一次
     - 没加载过的窗口，不因为清理弹出框或标签而被加载
     - 初始路由仍在构造器返回前执行
   - 验收：`swift test` 与 `swift test --traits StateRestoration` → 退出码 0，条数不少于 0.2.0 的 123 与 146
   - 证据：`4709bd1`：`swift test` → 退出码 0，129 条；`--traits StateRestoration` → 退出码 0，152 条。把源码改坏三处（加载窗口、`presentOnRoot`、`dismissToRoot`）→ 对应测试都失败；「从新内容弹出」的测试放到 0.2.0 的源码上 → 失败
2. **指明控制器的转场，两端都能简写（完成）** —— 改动地图标步骤 2 的各行
   - 依赖：步骤 1
   - 行为：
     - 窗口协调器里 `.perform(.set(sidebar:…), on: splitViewController)` 编得过并且生效
     - 被展示的协调器成为窗口协调器的子节点，转场期间不被剪掉
     - UIKit 端同样写法编得过，原来写全类型名的代码照常编译
   - 验收：两端各加测试；Catalyst 包测试 → 退出码 0，条数不少于 205
   - 证据：两端各加一条测试；Catalyst 包测试 → 退出码 0，206 条；去掉新重载时简写编不过（小实验）
3. **示例与文档（完成）** —— 改动地图标步骤 3 的各行
   - 依赖：步骤 2
   - 行为：
     - README 示例照抄能编译
     - 迁移指南列出每种旧写法对应的新写法
     - `AppKitExample` 的流程与改动前一致
   - 验收：README 示例所在的测试通过；`AppKitExample` 编译 → 退出码 0，并自动走一遍登录、加书、开窗口、登出，界面与协调器树和改动前相同
   - 证据：README 示例的测试通过；`AppKitExample` 编译 → 退出码 0，自动走完登录、加书、弹出层、开窗口、关窗口、登出，十张截图与协调器树都和改动前相同

C1. **检查点：全平台（完成）** —— 依赖：步骤 3
   - 验收：macOS 两种 trait 配置、Catalyst 包测试、`TestHost`、iOS、tvOS、visionOS 编译 → 退出码全为 0，自有代码没有警告
   - 证据：`d0772c2`（`Sources` 与最终代码相同）：macOS 两种配置、Catalyst、`TestHost` 146 条无跳过、iOS、tvOS、visionOS → 退出码全为 0，自有代码 0 警告

4. **RV 试迁（完成）** —— RV 的一次性分支，依赖指向本分支
   - 依赖：C1
   - 行为：
     - Mac 端 13 个协调器与三组转场扩展都能照对照表改完
     - 分栏、导出步骤、弹出层的行为不变
   - 验收：RV 的 macOS scheme 编译 → 退出码 0；`RuntimeViewerAppUITests` 失败的条目不多于改动前
   - 证据：17 个文件，加 61 行、减 59 行，全部照对照表改完；macOS scheme（不签名）编译 → 退出码 0；iOS scheme 编译 → 退出码 0，协调器代码没有弃用警告；`RuntimeViewerAppUITests` 345 条，失败的 5 条与改动前是同一批。把 3.1.0 合进试迁分支后，与原版 3.1.0 走同样步骤对比界面，没有差别
5. **发布 0.3.0（完成）** —— 排在 RV 3.1.0 发布之后；README 的依赖版本改成 0.3.0，RV 紧接着换过去
   - 依赖：步骤 4
   - 验收：空目录新建一个依赖 `from: "0.3.0"` 的包，声明一个窗口协调器并编译 → 退出码 0
   - 证据：空目录新包按 `.upToNextMinor(from: "0.3.0")` 解析到 0.3.0，一个窗口协调器带 `.perform(.selectItem(at: 1), on: tabViewController)` → 编译退出码 0。RV 五分钟后换到 0.3.0：macOS、iOS、命令行工具编译 → 退出码 0，全套测试没有多出失败，已合进它的 `next`

## 实测结果

最终代码（`4709bd1`；`Sources` 自 `5e238cf` 起没变）：

| 配置 | 结果 |
|---|---|
| macOS，默认配置 | 退出码 0，XCTest 122 条、Swift Testing 7 条 |
| macOS，`StateRestoration` | 退出码 0，XCTest 145 条、Swift Testing 7 条 |
| Mac Catalyst 包测试 | 退出码 0，XCTest 9 条、Swift Testing 197 条 |
| `TestHost`（Mac Catalyst，有窗口） | 退出码 0，146 条，无跳过 |
| iOS、tvOS、visionOS 编译 | 退出码 0，自有代码 0 警告 |

AppKit 端的转场工厂少了约 20 处判空。两个示例的 `BookCoordinator` 除弹出层几行外完全相同。

RV 的界面对比（MacBook，macOS 27.2.1，调试版，两版只差这次试迁）：主窗口、切换运行环境、收起侧边栏后查找与定位、单个与批量导出的每一步、6 个 popover、各个 sheet、设置窗口和词云窗口都看过，只有框架加载失败时才出现的那个 sheet 没看。截图除用时、时间、端口、光标和悬停高亮外相同，两版导出第二遍的文件内容相同。附加进程的 sheet 只比了行为：有一次点取消没有收起，之后 13 次都正常，没有找到原因。

## 后续项

- **合并两端的 `Transition`**：形状相同后，结构体本身可以搬进 `CoordinatorSupport`，动画与参与者留在 UIKit 端。
- **打开 scene 失败时告诉调用方**：UIKit 端的 `.openScene(…)` 失败只记警告。RV 为文件开新窗口时要据此取消预留、弹出提示，所以还不能换用；加一个可选的失败回调不破坏已有代码。
- **RV 的 iOS 端改用 `SceneCoordinator` 与 `AppCoordinator`**：等上一条做完再另起提案。

## 决策日志

| 日期 | 变更 | 说明 |
|------|------|------|
| 2026-12-27 | Created as Draft | 用户提出 AppKit 端的 `Transition` 参考 UIKit 端 |
| 2026-12-27 | 可选工序 | 用了独立方案对比、做小实验、带验收；步骤依次做，在同一个会话里实现 |
| 2026-12-27 | 独立方案对比 | 差异 6 处：问用户 1 处（窗口内容怎么转场），查证吸收 5 处（不提供 `window`、旧参数名标不可用、`AppCoordinator` 重新声明构造器、`embed` 的约束、执行顺序不顺手统一） |
| 2026-12-27 | 窗口内容用「指明控制器」 | 用户选定；否了执行时读窗口内容的 `performOnContent`（要写全类型名，内容不对运行时才知道），也否了两种都给 |
| 2026-12-27 | 旧名字直接删 | 用户选定，与建库时不带弃用写法一致；旧参数名只留改名提示 |
| 2026-12-27 | 发布排在 RV 3.1.0 之后 | 用户选定；RV 声明 `from: "0.1.0"`，提前发布有误升的风险 |
| 2026-12-27 | Accepted，In Progress | 用户让先实现、不发版；做完留在功能分支上 |
| 2026-12-27 | 一串转场里读内容的时机写明是行为变化 | 审查查出 0.2.0 里 `.show(_:)` 之后的 `present` 从旧内容弹出，与提案原先的说法不符；在 0.2.0 上用测试证实，写进迁移指南 |
| 2026-12-27 | 「没加载过的窗口」换成会计数的替身 | 原来的写法用不存在的 nib，窗口被加载了也看不出来；0.1.0 就有的一条同类测试一并改掉 |
| 2026-12-28 | 0.3.0 先看过 RV 的界面再决定发布 | 用户决定；界面已对比完，没有差别 |
| 2026-12-28 | 实现完成，待用户验收 | 自审三轮，最后一轮没有问题；留在功能分支上，等 RV 3.1.0 发布后合进 `main` |
| 2026-12-28 | Implemented | 用户看过界面对比后放行发布；随 0.3.0 合进 `main`，取号 0007。配套文档是 README 与迁移指南；没有新术语要登记 |
