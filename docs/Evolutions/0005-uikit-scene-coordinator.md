# 0005 - UIKit 端的 SceneCoordinator 与 AppCoordinator

- **状态**: Implemented
- **作者**: JH
- **创建日期**: 2026-12-27
- **最后更新**: 2026-12-27
- **所属愿景**: 无
- **关联提案**: 前序：[swift-coordinator：AppKit 与 UIKit 共用的协调器库](0004-swift-coordinator.md)。RuntimeViewer（下称 RV）改用新类型的提案排在本提案发布 0.2.0 之后，另行起草
- **实现分支 / PR**: `feature/uikit-scene-coordinator`
- **配套文档**: [README](../../README.md)、[迁移指南](../MigratingToSwiftCoordinator.md)、[审查裁决清单](../ReviewAdjudications.md)
- **网页版**: 同目录同名的 `.html`

## 摘要

UIKit 端现在只有管视图控制器的协调器，窗口和 scene 由 app 自己在 scene delegate 里拼。本提案补上另外两层：`SceneCoordinator` 管一个 `UIWindowScene` 和它的窗口，`AppCoordinator` 管整个 app 的多个 scene，并负责打开、激活、关闭它们。两端从此同是三层结构。已有的协调器与路由不用改，个别转场扩展要加约束，发 0.2.0。

## 动机

- **两端不对称。** AppKit 端有 `ViewCoordinator`、`SceneCoordinator`、`AppCoordinator` 三层，UIKit 端只有第一层。0.1.0 的目标是两端同一套写法，窗口这一层却没有对应物。
- **每个 app 都在重写同一段代码。** RV 的 `SceneDelegate` 手写了：建 `UIWindow`、设根控制器、`makeKeyAndVisible`、持有协调器、关闭时销毁 scene。scene 断开后协调器什么时候释放，全靠 delegate 自己被释放。
- **开新窗口不走路由。** RV 在 iPad 上为文件开新窗口时，`FileController` 直接调 `UIApplication`，视图模型没法用一条路由表达「在新窗口打开」。
- **scene 生命周期已是必选项。** 用 iOS 27 SDK 编译、又没有采用 scene 生命周期的 app 启动即崩（TN3187），所以每个使用本库的 UIKit app 都有 scene delegate，都会碰到上面的问题。

## 前期调研

### 两端的根本差别

- AppKit 的窗口控制器由协调器自己创建，再用转场显示出来。`UIWindowScene` 不能自己创建，只能由系统创建后交给 scene delegate 的 `scene(_:willConnectTo:options:)`。所以 UIKit 的 `SceneCoordinator` 只能在那里建立，不能由父协调器预先造好再 `show`。
- 断开不等于关闭。系统为回收内存也会断开 scene，之后用同一个 `UISceneSession` 重新连接，给的是新的 `UIWindowScene`。
- UIKit 的响应链是 `UIWindow` → `UIWindowScene` → `UIApplication` → app delegate，`next` 只读，协调器插不进去。

### 现有类型装不装得下

- `Transition<ViewController: UIViewController>` 与 `TransitionProtocol.ViewController` 只接受视图控制器。
- UIKit 端没有不带视图控制器的 `Coordinator` 基类，触发、完成通知、`completedRoutes()` 都写在 `ViewCoordinator` 里。
- 下游里直接写泛型参数名的只有两处：RV 的 `SidebarNavigatorViewController.swift`（`extension Transition where ViewController == …`）和本库 README 的示例。没有人自己实现 `TransitionProtocol`。

### 验证过什么

- **小实验：转场按「作用的对象」统一，类型上成不成立** —— 做法：把 `Transition` 的参数放宽成任意对象，三种协调器各约束成 `UIViewController`、`UIWindowScene`，或直接用 `UIApplication`；结论：成立，iOS 15、tvOS 15、visionOS 1 都编得过，`context.viewController` 可以原样保留；证据：`swiftc -typecheck -swift-version 6` 三个平台都没有报错。
- **小实验：旧的泛型参数名还能不能用** —— 做法：给 `Transition` 加一个弃用的 `typealias ViewController = Target`；结论：能，`extension Transition where ViewController == X` 照常编译，只多一条带自动修正的警告；证据：同上，退出码 0。
- **小实验：系统怎样回应打开、激活、关闭 scene 的请求** —— 做法：一个最小 app，在 Mac Catalyst 27.2、iPhone 模拟器 26.5 与 27.2、iPad 模拟器 27.2 上依次请求并记时间；结论如下，iPhone 的两个系统版本、清单里开不开多窗口，结果都一致：

  | 情形 | 系统的回应 |
  |---|---|
  | iPhone（不支持多窗口）打开、激活、关闭 | 请求返回之前就在主线程回报 `UISceneErrorDomain` 0，app 照常运行 |
  | Catalyst 打开 | 成功没有回调；约 10 毫秒后新 scene 连接 |
  | Catalyst 关闭 | 成功没有回调；约 10 毫秒后先 `didDiscardSceneSessions`，再断开 |
  | Catalyst 关闭一个已经关掉的 | 没有错误，也没有任何通知 |
  | iPad 打开 | 约 0.2 秒后新 scene 连接，激活后请求才算处理完 |
  | iPad 关闭前台的 scene | 约 1 秒后断开 |
  | iPad 关闭后台的 scene | 请求立即算处理完，但 10 秒后仍连着 |
  | 以上全部 | **请求处理完，UIKit 就释放错误处理闭包**：打开是在新 scene 连接之后，关闭是在断开之前 |

  同时看到：`willConnect` 时 scene 的激活状态是 `unattached`，和断开后一样，所以不能用它判断 scene 是否还在；断开后只要没有别的强引用，scene delegate 与窗口随即释放。
- **关掉 iPad 上唯一的前台 scene 后，app 进入后台**，几秒内会被挂起；另一个 scene 不会自动来到前台。

## 提议方案

### 转场按作用的对象统一

`Transition` 的泛型参数从「视图控制器」放宽成「转场作用的对象」，改名 `Target`：

| 协调器 | 作用的对象 | 转场 |
|---|---|---|
| `ViewCoordinator` 及四种容器协调器 | 视图控制器 | `NavigationTransition` 等，不变 |
| `SceneCoordinator` | `UIWindowScene` | `SceneTransition` |
| `AppCoordinator` | `UIApplication` | `AppTransition` |

`none`、`multiple`、`route`、`trigger`、`perform` 对三者都可用。旧的参数名 `ViewController` 留一个弃用别名。

### SceneCoordinator

- 在 scene delegate 收到 scene 时建立，持有这个 scene 和它的 `UIWindow`。窗口默认由库创建；app 要用自己的窗口子类、或在显示前先配置窗口，就传进来。
- 初始路由在 `init` 里同步执行，窗口第一次显示时已有内容。
- `.show(_:)` 把内容设成窗口的根并让窗口可见，名字与 AppKit 端一致，规则沿用 `setRoot(for:)`：旧内容弹出的东西一并关掉，新内容收到 `presented(from:)`；全部关完才算结束，用户刚点了关闭、动画还在播的也等。
- 新内容自己还处在被呈现中时（接管窗口的流程），等那次呈现结束再通知它，这样它在 `presented(from:)` 里就能马上弹出别的界面。`setRoot(for:)` 同样处理。
- **成为窗口内容的协调器归 `SceneCoordinator` 管**，哪怕它已有父节点：旧内容弹出的流程（例如登录）接管窗口时，旧内容的协调器离开屏幕会被剪掉，新内容的协调器不能跟着没。AppKit 端的 `.show(_:)` 有同样的问题，用同一套机制一起修。
- `present`、`presentOnRoot`、`dismiss`、`dismissToRoot` 也能直接用，作用在窗口的根控制器上；窗口还没有根时记警告并收尾。
- `.close()` 请求系统关闭这个 scene。

### scene 断开

- 收到这个 scene 的断开通知后，协调器清掉子节点并离开父节点；正被父协调器的转场持有时，等那次转场结束再离开。
- **「是否还在」只看有没有断开过，不看激活状态**，否则刚建好、还没激活的协调器会被剪掉。
- **断开后协调器放开 scene**，`rootWindowScene` 变为 `nil`。scene 强持有 delegate，单窗口 app 的 delegate 又持有协调器，不放开就成环，窗口和内容永远不释放。之后再触发的路由记警告、照常完成，不展示任何东西。
- 重连时 app 在 scene delegate 里建一个新的协调器，旧的不复用。

### AppCoordinator

- 作用在 `UIApplication` 上，由 app delegate 持有。scene delegate 建好 `SceneCoordinator` 后用 `addChild` 交给它。
- `.openScene(userActivity:role:options:)` 请求新窗口，`.activateScene(_:)` 把已有的带到前面，`.closeScene(_:)` 关闭指定的一个。
- 新 scene 要显示什么，经 `NSUserActivity` 传给它的 scene delegate，这是 UIKit 自己的通道，库不另造一条。

### 请求类转场什么时候算结束

系统处理完请求就算结束：报错，或释放错误处理闭包，用库里现成的 `FallbackCompletion` 承接。释放闭包是实测到的行为、不是文档保证的，所以另设 10 秒兜底。报错时记一条警告，completion 照常调用，后面的转场继续。所以在 iPhone 上触发「打开新窗口」不会让一串转场停住。

### 没问就定的假设

- 泛型参数叫 `Target`：转场「作用在」它上面，与 `perform(on:)` 读得通。
- 窗口在协调器上叫 `window`，scene 叫 `rootWindowScene`，与 AppKit 端的 `rootWindowController` 对应。
- `SceneCoordinator` 保留 `<Route, Transition>` 两个泛型参数，与 AppKit 端同形，跨平台的路由类型可以共用一份协调器声明的写法。

### 非目标

- **状态恢复**：用户定这次不做，见「后续项」。
- **响应链**：UIKit 的 `next` 只读，不做 AppKit 端那种插入。
- **scene 上的手势交互转场**：手势仍注册在 `ViewCoordinator` 上。
- **`UIHostingSceneDelegate` 桥接的 SwiftUI scene、CarPlay 等非窗口 scene**：没有下游使用。
- **代替 scene delegate**：系统只认 delegate，库不提供基类，免得占掉 app 自己的继承位置。
- **在本提案里改 RV**：用户定先合 RV 当前的迁移，改用新类型另起一份。

## 改动地图

| 文件 / 类型 | 动作 | 改什么 | 为什么 | 步骤 |
|---|---|---|---|---|
| `Sources/UIKitCoordinator/Transitions/TransitionProtocol.swift` | 改 | 关联类型 `ViewController` 改为 `Target: AnyObject`；`perform(on:)` 跟着改 | 容纳 scene 与 app | 1 |
| `Sources/UIKitCoordinator/Transitions/Transition.swift` | 改 | `Transition<Target>`；`Context.target`；`Context.viewController` 移到约束扩展；弃用别名 | 同上，旧写法照常编译 | 1 |
| `Sources/UIKitCoordinator/Transitions/Transition+Init.swift`、`Transition+Embed.swift` | 改 | 视图相关的工厂约束成 `Target: UIViewController`，其余不加约束 | 同上 | 1 |
| `Sources/UIKitCoordinator/{Navigation,Split,Tab,Page}/*Transition*.swift` | 改 | `where ViewController:` 换成 `where Target:` | 改名 | 1 |
| `Sources/UIKitCoordinator/Coordinators/Coordinator.swift` · `Coordinator` | 新增 | 从 `ViewCoordinator` 抽出触发、完成通知、`presented(from:)`、`completedRoutes()` | 三种协调器共用，与 AppKit 端同名 | 1 |
| `Sources/UIKitCoordinator/Coordinators/ViewCoordinator.swift` | 改 | 继承 `Coordinator`，只留根控制器、初始化、剪枝条件 | 同上 | 1 |
| `Sources/UIKitCoordinator/Protocols/ScenePresentable.swift` · `ScenePresentable` | 新增 | `windowScene`；`UIWindowScene` 与 `SceneCoordinator` 遵循 | `activateScene`、`closeScene` 的参数 | 2 |
| `Sources/UIKitCoordinator/Coordinators/SceneCoordinator.swift` | 新增 | 见详细设计 | 管一个 scene | 2 |
| `Sources/UIKitCoordinator/Scene/SceneTransition.swift` | 新增 | `show`、`present` 一族、`close` | 同上 | 2 |
| `Sources/CoordinatorSupport/{WindowContent,CoordinatorNode}.swift` | 新增、改 | 转场标明谁成为窗口内容，执行它的 scene 协调器把它连子树移过来 | 接管窗口的流程不能跟着旧内容被剪掉 | 2 |
| `Sources/AppKitCoordinator/{Coordinators/SceneCoordinator,Transitions/Transition+Window}.swift` 等 | 改 | `.show(_:)` 用同一套机制 | 0.1.0 就有的同一个问题 | 2 |
| `Sources/UIKitCoordinator/Scene/SceneRequest.swift` | 新增 | 打开、激活、关闭请求的收尾，含 10 秒兜底 | 三种请求共用 | 2 |
| `Sources/UIKitCoordinator/Utils/FallbackCompletion.swift` | 改 | 新增 `expire(after:handler:)`，只持弱引用 | 兜底用 | 2 |
| `Sources/UIKitCoordinator/Protocols/ViewPresentable.swift`、`Utils/ReplacedPresentation.swift` | 改、新增 | `setRoot(for:)` 多一个带 completion 的内部版本；等旧呈现真正结束 | `.show(_:)` 要等旧内容关完 | 2 |
| `Sources/UIKitCoordinator/Scene/UIWindowScene+CoordinatorWindow.swift` | 新增 | 从 scene 找到协调器的窗口 | 转场只拿得到 scene | 2 |
| `Sources/UIKitCoordinator/Coordinators/AppCoordinator.swift` | 新增 | 见详细设计 | 管多个 scene | 3 |
| `Sources/UIKitCoordinator/App/AppTransition.swift` | 新增 | `openScene`、`activateScene`、`closeScene` 与请求的收尾 | 同上 | 3 |
| `Sources/RxCoordinator/Router+Rx.swift` | 改 | UIKit 的 `rx` 入口从 `ViewCoordinator` 移到 `Coordinator` | 三种协调器都有 `rx`，两端写法合一 | 4 |
| `TestHost/TestHost/SceneDelegate.swift` | 改 | 测试可以接管新连接的 scene；多窗口本来就开着 | 测开、关、断开 | 2、3 |
| `TestHost/UIKitCoordinatorHostedTests/{Scene,App}CoordinatorHostedTests.swift` | 新增 | 需要真 scene 的行为 | 没有 scene 造不出 `SceneCoordinator` | 2、3 |
| `Tests/UIKitCoordinatorTests/TransitionTests.swift` | 改 | 旧参数名仍能编译；`multiple`、`perform` 对任意对象可用 | 守住兼容 | 1 |
| `README.md`、`docs/MigratingToSwiftCoordinator.md`、`CLAUDE.md` | 改 | UIKit 起步示例改用 `SceneCoordinator`；从 XCoordinator 迁来的窗口写法；新约束 | 文档 | 4 |

## 架构图

改了什么（`+` 新增，`~` 修改）：

```text
UIKitCoordinator
  CoordinatorNode                                   (CoordinatorSupport, unchanged)
+   Coordinator<Route, Transition>                  trigger, completeTransition, completedRoutes
~     ViewCoordinator        Target: UIViewController
        NavigationCoordinator, SplitCoordinator, TabBarCoordinator, PageCoordinator
+     SceneCoordinator       Target: UIWindowScene  owns one UIWindow
+     AppCoordinator         Target: UIApplication  parent of the scenes

~ Transition<Target>                                was Transition<ViewController>
    where Target: UIViewController                  push, present, embed ...   (unchanged)
+   where Target: UIWindowScene                     show, present, close
+   where Target: UIApplication                     openScene, activateScene, closeScene
```

一个 scene 从连接到断开：

```text
UIKit                     app's scene delegate         library
  |  willConnectTo(scene)  |                             |
  |----------------------->|  SceneCoordinator(scene)    |
  |                        |---------------------------->|  UIWindow(windowScene:)
  |                        |                             |  initial route: .show(content)
  |                        |  appCoordinator.addChild    |  window visible before the first frame
  |                        |---------------------------->|
  |                                                      |
  |<------------------- .close() ------------------------|  requestSceneSessionDestruction
  |  error, or the error handler is released             |
  |----------------------------------------------------->|  completion
  |  didDisconnectNotification                           |
  |----------------------------------------------------->|  prune children, leave the parent
```

## 界面原型图

无。本提案是库，不涉及界面布局。

## 详细设计

### 转场

```swift
@MainActor
public protocol TransitionProtocol<Target> {
    /// The type of the object the transition is performed on: a view controller, a window scene, or the application.
    associatedtype Target: AnyObject

    var presentables: [any Presentable] { get }
    var animation: (any TransitionAnimation)? { get }

    func perform(on target: Target, with options: TransitionOptions, completion: PresentationHandler?)
    static func multiple(_ transitions: [Self]) -> Self
}

@MainActor
public struct Transition<Target: AnyObject>: TransitionProtocol {
    @available(*, deprecated, renamed: "Target")
    public typealias ViewController = Target

    public struct Context {
        public let target: Target
        public let options: TransitionOptions
    }
}

extension Transition.Context where Target: UIViewController {
    public var viewController: Target { get }
}

extension Transition.Context where Target: UIWindowScene {
    public var windowScene: Target { get }

    /// The window the scene's coordinator shows its content in; without a coordinator, the scene's key window.
    public var window: UIWindow? { get }
}

public typealias SceneTransition = Transition<UIWindowScene>
public typealias AppTransition = Transition<UIApplication>

extension Transition where Target: UIWindowScene {
    public static func show(_ presentable: any ViewPresentable) -> Self
    public static func present(_ presentable: any ViewPresentable, animation: ViewControllerAnimation? = nil) -> Self
    public static func presentOnRoot(_ presentable: any ViewPresentable, animation: ViewControllerAnimation? = nil) -> Self
    public static func dismiss(animation: ViewControllerAnimation? = nil) -> Self
    public static func dismissToRoot(animation: ViewControllerAnimation? = nil) -> Self
    public static func close() -> Self
}

extension Transition where Target: UIApplication {
    public static func openScene(
        userActivity: NSUserActivity? = nil,
        role: UISceneSession.Role = .windowApplication,
        options: UIScene.ActivationRequestOptions? = nil
    ) -> Self
    public static func activateScene(_ presentable: any ScenePresentable) -> Self
    public static func closeScene(_ presentable: any ScenePresentable) -> Self
}
```

- `context.window` 靠 `SceneCoordinator` 建立时在 scene 上留的弱引用查到。转场只拿得到作用的对象，而一个 scene 可以有多个窗口，`keyWindow` 可能是键盘或 app 自己的浮层窗口。
- `openScene` 与 `activateScene` 在 iOS 17 起用 `activateSceneSession(for:errorHandler:)`，更早的系统用 `requestSceneSessionActivation(_:userActivity:options:errorHandler:)`。旧系统不能指定 `role`，传 `.windowApplication` 以外的值时记警告并收尾，不打开窗口。
- 三种 app 转场都不列 `presentables`：归谁管由 scene delegate 的 `addChild` 决定，被关闭的协调器也不能因为持有而留在树里。
- 关闭的 completion 到来时，协调器通常还在父节点下，要等 scene 真正断开才离开。iPadOS 可以让后台的 scene 继续连着，这时它的协调器也留着：协调器的去留始终跟着 scene。

### 协调器

```swift
@MainActor
open class Coordinator<Route: Routable, Transition: TransitionProtocol>: CoordinatorNode, Coordinating, PresentationObserving {
    open func trigger(_ route: Route, with options: TransitionOptions, completion: PresentationHandler?)
    open func prepareTransition(for route: Route) -> Transition
    open func performTransition(_ transition: Transition, with options: TransitionOptions = .default, completion: PresentationHandler? = nil)
    open func completeTransition(for route: Route)
    open func presented(from presentable: (any Presentable)?)
}

@MainActor
public protocol ScenePresentable: Presentable {
    /// `nil` for a coordinator whose scene has disconnected.
    var windowScene: UIWindowScene? { get }
}

open class SceneCoordinator<Route: Routable, Transition: TransitionProtocol>: Coordinator<Route, Transition>, ScenePresentable
where Transition.Target: UIWindowScene {
    /// `nil` once the scene has disconnected; `rootSceneDidDisconnect()` can still read it.
    public private(set) var rootWindowScene: Transition.Target?
    public let window: UIWindow

    /// Pass `window` to use a window subclass, or one that has been configured; it must belong to `windowScene`.
    public init(windowScene: Transition.Target, window: UIWindow? = nil, initialRoute: Route?)
    public init(windowScene: Transition.Target, window: UIWindow? = nil, initialTransition: Transition?)

    /// `true` once UIKit has disconnected the scene.
    open override var isRemovableFromParent: Bool { get }

    /// Called when UIKit has disconnected the scene. Prunes the children and leaves the parent.
    open func rootSceneDidDisconnect()
}

open class AppCoordinator<Route: Routable>: Coordinator<Route, AppTransition> {
    public init(initialRoute: Route? = nil)
}
```

- `Coordinator` 的构造器不公开：作用的对象由子类决定，直接继承它没有意义。
- 传入的 `window` 不属于这个 scene 时触发 `precondition`，这是写错代码。
- `AppCoordinator` 与 `SceneTransition.close()` 用到 `UIApplication.shared`，标成在 app extension 里不可用；其余部分在 extension 里照常可用。
- `UIWindowSceneDelegate.window` 仍由 app 决定设不设；README 的示例会设，因为部分第三方 SDK 从那里找窗口。

### 调用点

```swift
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let sceneCoordinator = LibrarySceneCoordinator(windowScene: windowScene, initialRoute: .library)
        appCoordinator.addChild(sceneCoordinator)
        window = sceneCoordinator.window
    }
}

final class LibrarySceneCoordinator: SceneCoordinator<SceneRoute, SceneTransition> {
    override func prepareTransition(for route: SceneRoute) -> SceneTransition {
        switch route {
        case .library: .show(LibraryCoordinator())
        case .settings: .present(SettingsCoordinator())
        case .close: .close()
        }
    }
}
```

## 影响

### 源码兼容性（source compatibility）

- 已有的协调器、路由和内置转场的用法不用改。
- 不带约束的 `extension Transition { … }`，里面用到 `.present`、`.dismiss`、`.show`、`.embed` 或 `context.viewController` 的，要加 `where Target: UIViewController`，不加编不过。RV 没有这种写法。
- `extension Transition where ViewController …` 照常编译，多一条弃用警告，可以自动修正为 `Target`。
- 对 `TransitionProtocol` 泛型的代码要改：`where X.ViewController …` 改成 `X.Target`；泛型的 `ViewCoordinator` 子类补上 `where X.Target: UIViewController`。自己实现 `TransitionProtocol` 的类型，只有明写了 `ViewController` 的才要改名。已知没有这样的下游。
- `ViewCoordinator` 多了一层父类，子类的 `override` 不受影响。
- 行为变化（AppKit）：`SceneCoordinator` 的 `.show(_:)` 会把已有父节点的内容协调器移到自己名下。以前它留在原处，原父节点被剪掉时一起释放。

### 下游影响

- RV 按 `from: "0.1.0"` 依赖，更新后会自动用上 0.2.0：有一处弃用警告，行为不变。改用 `SceneCoordinator` 另起提案。

## API 演进与废弃策略

`Transition.ViewController` 别名在 0.2.0 标弃用，1.0 之前删除。

## 落地步骤

1. **转场的参数改成 `Target`，抽出 `Coordinator` 基类（完成）** —— 改动地图标步骤 1 的各行
   - 依赖：无
   - 行为：
     - 原有测试不改就全部通过
     - 用旧参数名写的转场扩展照常编译
     - `multiple`、`perform`、`none` 可以用在任意对象的转场上
     - 四种容器协调器的 `completedRoutes()` 与完成通知不变
   - 验收：Catalyst 包测试与 `TestHost` → 退出码 0，条数不少于 0.1.0 的 181 与 97；iOS、tvOS、visionOS 各编译一次 → 退出码 0
   - 证据：提交 `1fe7cb7`：Catalyst 包测试 → 退出码 0，190 条（原有 181 条加新增 9 条）；`TestHost` → 退出码 0，97 条；iOS、tvOS、visionOS 编译 → 退出码 0，自有代码 0 警告
2. **`SceneCoordinator` 与 scene 转场（完成）** —— 改动地图标步骤 2 的各行
   - 依赖：步骤 1
   - 行为：
     - 初始路由在 `init` 返回前执行，窗口已有根控制器并且可见
     - scene 还没激活时，协调器不会被父协调器剪掉
     - scene 断开后，协调器离开父节点，它和窗口、子协调器都被释放；协调器由 scene delegate 持有时也一样
     - scene 断开后再触发的路由照常完成一次，不展示、不收养
     - 断开时正被父协调器的转场持有，等那次转场结束再离开
     - `.show(_:)` 结束时，旧内容弹出的东西已经关掉，新内容收到过 `presented(from:)`
     - 旧内容弹出的流程经 `.show(_:)` 接管窗口后，它的协调器归 scene 协调器，不随旧内容被剪掉（两端）
     - 接管窗口的流程在 `presented(from:)` 里弹出的界面留得住
     - 窗口没有根时 `present` 记警告，completion 照常到来
     - 传入自己的窗口时用它，不另建
     - `.close()` 的 completion 恰好一次，随后协调器离开父节点
     - 同一个 scene 里另有浮层窗口是 key 时，`.show(_:)` 仍改协调器自己的窗口
   - 验收：先写「没激活时不被剪掉」的测试，用激活状态判断的写法跑出失败，再换成断开标记；`TestHost` → 退出码 0
   - 证据：判断改成看激活状态 → 对应测试失败，还原后 `TestHost` 全过；AppKit 端换回修复前的代码 → 接管窗口的 4 条测试失败，修复后全过；释放测试连跑 20 遍 → 100 次全过，故意不放开 scene → 该失败的 2 条失败；`TestHost` 全量（`6e40e36`）→ 退出码 0，146 条，无跳过
3. **`AppCoordinator` 与打开、激活、关闭（完成）** —— 改动地图标步骤 3 的各行
   - 依赖：步骤 2
   - 行为：
     - `openScene` 之后新 scene 连接，它的 delegate 拿到传入的 `NSUserActivity`
     - `activateScene`、`closeScene` 作用在指定的 scene 上，别的不受影响
     - 不支持多窗口的设备上，三者都记警告，`.multiple` 的下一步照常执行
     - 关闭一个已经断开的 scene 照常收尾
     - 系统既不报错也不释放处理闭包时，10 秒后记警告并恰好收尾一次
   - 验收：`TestHost`（Catalyst，多窗口）→ 退出码 0；最小 app 在 iPhone 模拟器（26.5、27.2）上触发三条路由 → 每条的 completion 都到、app 没退出；在 iPad 模拟器上打开、激活、关闭前台的那个各一次 → 新窗口出现，关闭后 `AppCoordinator` 的子节点减一
   - 证据：`TestHost` 同步骤 2；最小 app 在 iPhone 模拟器 26.5、27.2 上 → 三条路由都被系统拒绝，各完成一次，app 照常运行；在 iPad 模拟器 27.2 上 → 打开后新窗口出现，激活、关闭前台的那个之后 `AppCoordinator` 的子节点由 2 变 1
4. **Rx 入口与文档（完成）** —— 改动地图标步骤 4 的各行
   - 依赖：步骤 3
   - 行为：
     - 三种 UIKit 协调器都有同一个 `rx`
     - README 的 UIKit 示例从 scene delegate 写起，能编译
     - 迁移文档写明 XCoordinator 的 `setRoot(for:)` 对应什么
   - 验收：README 示例放进测试 target 编译通过；`RxCoordinatorTests` 在 macOS 与 Catalyst 上 → 退出码 0
   - 证据：README 的 UIKit 示例编进测试 target；`RxCoordinatorTests` 9 条 → macOS、Catalyst 都是退出码 0

C1. **检查点：全平台（完成）** —— 依赖：步骤 4
   - 验收：与 0.1.0 相同的七项：macOS 两种 trait 配置、Catalyst 包测试、`TestHost`、iOS、tvOS、visionOS 编译 → 退出码全为 0，自有代码没有警告；RV 的 iOS scheme 指向本分支编译 → 退出码 0
   - 证据：macOS 两种配置、Catalyst 包测试、`TestHost`、iOS、tvOS、visionOS 七项 → 退出码全为 0，自有代码 0 警告，条数见「实测结果」；RV 的 iOS scheme 指向本分支 → 退出码 0，只多一条弃用警告（`927f447`，`Sources` 与最终代码相同）

5. **发布 0.2.0（完成）** —— 无代码改动，README 的依赖版本已改成 0.2.0
   - 依赖：C1，用户确认发布说明
   - 行为：RV 能按版本拉取
   - 验收：空目录新建一个依赖 `from: "0.2.0"` 的包，声明一个 `SceneCoordinator` 子类并编译 → 退出码 0
   - 证据：空目录的新包按 `from: "0.2.0"` 解析到 0.2.0，`SceneCoordinator`、`AppCoordinator` 子类与 scene delegate 以 iOS 模拟器为目标编译 → 退出码 0

## 实测结果

最终代码（`6e40e36`，`Sources` 与 `dc43b36` 相同）：

| 配置 | 结果 |
|---|---|
| macOS，默认配置 | 退出码 0，XCTest 116 条、Swift Testing 7 条 |
| macOS，`StateRestoration` | 退出码 0，XCTest 139 条、Swift Testing 7 条 |
| Mac Catalyst 包测试 | 退出码 0，XCTest 9 条、Swift Testing 196 条 |
| `TestHost`（Mac Catalyst，有窗口） | 退出码 0，146 条，无跳过 |
| iOS、tvOS、visionOS 编译 | 退出码 0，自有代码 0 警告 |

没做的：打开、激活、关闭 scene 没在真机上试过；比 iOS 26.5 更早的系统，以及 tvOS、visionOS，只编译、没运行。请求的收尾万一与新系统不同，靠 10 秒兜底。

## 后续项

- **RV 改用新类型**：`SceneDelegate` 建窗口、持有协调器、销毁 scene 的代码换成 `SceneCoordinator`；`FileController` 为文件开新窗口改走 `AppCoordinator` 的路由。
- **状态恢复**：把 Codable 路由存进 scene 的 `stateRestorationActivity`，重连时还原，对应 AppKit 端的 `StateRestoration` trait。RV 目前用不上。
- **容器替换内容时的同类情形**：导航的 `.set`、标签页的 `.set`、`embed` 的新内容若正好是旧内容协调器的子节点，仍可能随它一起被剪掉。0.1.0 就是这样，要先想清楚容器里的内容归谁管。
- **按路由开新窗口**：让 `openScene` 直接接收新 scene 的初始路由，由库编码进 `NSUserActivity`。与状态恢复共用一套编码，一起做更合适。

## 决策日志

| 日期 | 变更 | 说明 |
|------|------|------|
| 2026-12-27 | Created as Draft | UIKit 端补上与 AppKit 端对应的 scene 与 app 两层，`SceneCoordinator` 对应 `UIWindowScene` |
| 2026-12-27 | 可选工序 | 用了做小实验、带验收；没做独立方案对比 |
| 2026-12-27 | 范围 | 用户选 scene 加 app 两层；否了只做 `SceneCoordinator`，也否了这次带上状态恢复 |
| 2026-12-27 | 先后 | 用户选先合 RV 当前的迁移，RV 改用新类型另行安排 |
| 2026-12-27 | 转场按作用的对象统一 | 否了给 scene 另写一个转场结构体（`none`、`multiple`、`route` 等要重写一遍），也否了照 AppKit 端加第二个泛型参数（现有的 `Transition<X>` 全部要改） |
| 2026-12-27 | 保留旧参数名作弃用别名 | RV 与 README 各有一处直接写了参数名，别名让它们照常编译 |
| 2026-12-27 | 用断开通知判断 scene 是否还在 | 小实验查明刚连接时激活状态也是 `unattached` |
| 2026-12-27 | 请求以闭包释放为结束信号 | 小实验查明成功时没有回调，但错误处理闭包总会被释放；否了只靠计时器 |
| 2026-12-27 | Accepted | 用户批准；每步交给 subagent，四步依次做；同意用 iPad 模拟器验收开、关窗口 |
| 2026-12-27 | 关闭只跟着系统走 | iPad 模拟器上查明后台的 scene 收到关闭请求后仍连着；协调器不提前离开，免得窗口还在、协调器先没了。写进文档注释 |
| 2026-12-27 | 等旧呈现时看状态，不等回调 | 自审查出旧内容正在播关闭动画时 `.show` 提前结束；UIKit 对第二次关闭可能立刻调用 completion，所以改为看呈现是否还在，每种等待都有上限 |
| 2026-12-27 | 窗口内容归 scene 协调器管 | 自审查出：弹出的流程接管窗口后，协调器随旧内容被释放，界面还在、按钮没反应。否了「剪枝时把还在屏上的子节点交给祖父」：会把不显示界面的辅助协调器也留下来 |
| 2026-12-27 | 请求加 10 秒兜底 | 释放闭包只在新系统上实测过，库支持到 iOS 15；兜底只持弱引用，不影响正常收尾 |
| 2026-12-27 | 自审三轮结束 | 查出并修好 1 条严重、8 条一般；最后一批修复（新内容正弹出别的界面时不重设窗口的根）没有再复审，只有测试把关 |
| 2026-12-27 | 断开后放开 scene | 发布前的窗口测试与对照程序查出单窗口写法成环、永不释放；三轮自审没看出来。`rootWindowScene` 因此是可选值。这处修复在自审之后，由释放测试与对照程序把关 |
| 2026-12-27 | 接管窗口的内容就位后才通知 | 窗口测试查出：呈现还没结束就通知，它在回调里弹出的界面会被系统一起关掉。UIKit 端 `setRoot(for:)` 在这种情形下不再同步通知，写进迁移文档 |
| 2026-12-27 | 释放测试改成同步，自己转主循环 | 内存快照查明 Mac Catalyst 上有两样系统的东西把关掉的窗口留到测试结束：自动释放池（异步测试清不掉）与 `NSApplication` 的当前事件。引用树里没有本库的对象，正常 app 不受影响。否了「在窗口收到事件前就关闭」：连跑 60 次有 6 次赶不上；也否了只替换当前事件：仍全部失败 |
| 2026-12-27 | Implemented | 用户确认发布说明，随 0.2.0 合进 `main`，取号 0005。配套文档是 README 与迁移指南；没有新术语要登记 |
