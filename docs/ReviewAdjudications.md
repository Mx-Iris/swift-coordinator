# 已裁决的审查发现

代码审查开始前先对照这份清单：理由仍然成立的条目不再重报；有新证据推翻理由时，更新条目并重新裁决。这里只记**不改**与**误报**，修好的发现由回归测试守住。

| 日期 | 位置 | 发现 | 裁决 | 理由 |
|---|---|---|---|---|
| 2026-12-27 | `UIKitCoordinator/Animations/InteractiveTransitionTarget.swift` · `cancelOnceInteractionBegins()` | 同一个动画对象给两个手势用，前一条交互转场因为别的转场还没真正开始，后一个手势又调了 `start()`：前一条会用上后一条的交互控制器，取消落空 | 不改 | 要同时满足三件事：正在做 UIKit 不能打断的自定义转场、两个手势在这零点几秒里先后开始、两者共用一个动画对象。不会冻住，也不影响后面的改动。每个手势用自己的动画对象就能避免 |
| 2026-12-27 | `UIKitCoordinator/Transitions/Transition+Init.swift` · `.multiple` | 手势取消了链条里的一步，后面的步骤照常执行 | 不改 | 与 `.multiple`「一步完成就做下一步」的规则一致；`registerInteractiveTransition` 的文档注释已写明 |
| 2026-12-27 | `UIKitCoordinator/Page/PageCoordinatorDataSource.swift` · `pages` | 中途加进数据源的页，协调器不会自动成为子节点 | 不改 | 数据源只拿到视图控制器，无从得知协调器；文档注释写明要先 `addChild(_:)` |
| 2026-12-27 | `UIKitCoordinator/Transitions/Transition+Init.swift` · `showingContainer(for:action:)` | 折叠的分栏里，导航控制器 `.show` 另一个导航控制器时，库不判断最后是推入还是呈现 | 不改 | 公开接口判断不出来，只能交给 UIKit 决定；`testShowingANavigationControllerInsideACollapsedSplitViewShowsItOnce` 固定了结果只展示一次 |
| 2026-12-27 | `UIKitCoordinator/Utils/UIViewController+Transition.swift` · `dismissForTransition` | 关闭没有用 `FallbackCompletion` 兜底 | 误报 | 反汇编 iOS 27.2 的 UIKitCore：正在呈现或关闭时 UIKit 拒绝关闭，但仍会调用 completion |
| 2026-12-27 | `UIKitCoordinator/Split/SplitColumnContents.swift` | 折叠且没有列样式的分栏里，`.showDetail` 的协调器在用户返回后仍被持有 | 误报 | UIKit 自己也留着这个详情页，展开时要恢复，所以必须持有 |
| 2026-12-27 | `UIKitCoordinator/Protocols/ViewPresentable.swift` · `setRoot(for:completion:)` | 旧内容的弹窗正在关闭时，几乎同时触发两次 `.show(A)`、`.show(B)`：第二次只看 A 弹出了什么，会在最早那份内容的弹窗消失之前就结束 | 不改 | `.multiple` 里的步骤依次执行，不受影响；只有两条独立触发的路由撞在一起才会遇到，后果只是第二个 completion 略早，第一次 `.show` 结束时照样清理干净 |
| 2026-12-27 | `UIKitCoordinator/App/AppTransition.swift` · `openScene`、`activateScene` | iOS 17 以前打开、激活 scene 的分支没有测试 | 不改 | 现有的测试系统都走不到这个分支；为了能测而改结构不划算 |
