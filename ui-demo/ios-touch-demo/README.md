# ui-demo/ios-touch-demo —— asaot.ui 手机测试应用

一个跑在 **iOS 模拟器 / 真机**上的手机测试应用：它用编译器**真实的触摸输入路径**
（`SDL_FINGER*` → `TouchEvent` → kit 的 `PointerRouter` → `TouchScrollable`）驱动
asaot.ui 的手机骨架（`appBar` + `navStack` + `tabBar` + 可拖动 `scrollView`），
启动后自动跑一轮自检 tour，然后留在屏幕上可继续手动操作。

## 为什么是独立应用，而不是「把 air-gallery 搬上手机」

`air-gallery` 是 **1000×700 的桌面文档站**：53 个页面、41 个 kind、121 处 hover 分支，
构建清单指向 macOS 的 Skia/SDL 归档。把它放到手机上测的是**错误的东西**（桌面布局挤进
竖屏），而且它的清单会被 iOS 臂明确拒绝（`applyIosBaseArm` 会丢弃非 iOS 链接集**并报明**）。

这个应用只测手机真正需要的四件事：

1. **编译器的真实触摸链路** —— 这正是关闭 **G5** 所需的那一半（kit 的 `pointer-touch` /
   `touch-scroll` 探针一直明说它们用的是**合成**事件、验证的是路由语义而非平台输入）；
2. **手机 shell 的平台事实**（`MobileEnv`：无 hover、声明触摸、**从 `Screen` 实测的安全区与密度**）；
3. **手机骨架**：`appBar` + `navStack` + `tabBar`（MOBILE.md C1/C2/C3，桌面 demo 从不
   这样组合，因为桌面窗口没有返回栈）；
4. **手指拖动滚动**：按压延迟、slop、1:1 跟随、惯性与回弹。

## 怎么跑

```bash
node run-ios.cjs                 # 模拟器：构建 → 安装 → 捕获 console → 截图
node run-ios.cjs --device        # 真机：构建 → 签名 → 安装 → 捕获 console
node run-ios.cjs --build-only    # 只构建（不需要宿主）
node run-ios.cjs --keep          # 跑完不结束 app（手动接着点）
node run-ios.cjs --timeout 60    # 等 verdict 的秒数（默认 40）
```

产物：模拟器 `ios-touch.png` + `ios-touch.console.txt`，真机 `ios-touch.device.png` +
`ios-touch.device.console.txt`（两套各自配套，互不覆盖）。真机截屏走
`devicectl device capture screenshot`（实测 1320×2868）。

**脚本自己负责启动**，因为编译器的 `--target ios --ios-window` 是 **detached** 启动
（UIKit app 永不退出，`--console` 会一直等），而窗口臂没有文本视图 —— tour 的 `trace()`
进的是进程 stdout，没人 attach。所以脚本不带 `--run` 构建，自己 `simctl launch
--console-pty` / `devicectl … --console`，拿到 verdict 行就收工。

## 实测结果

| 宿主 | 结果 |
|---|---|
| iOS 模拟器（iPhone 16 Pro，SDK 27.3） | **PASS 11 checks** |
| 真机 iPhone 17 Pro Max（iOS 27.3） | **PASS 11 checks** |

```
iostouch: stage 402x874
iostouch: caps maxTouchPoints=0 supportsTouchEvents=true supportsGestureEvents=false
          supportedGestures=null touchscreenType=finger inputMode=touchPoint
iostouch: screen bounds=0,0,402,874 safeArea=0,62,402,778 contentsScaleFactor=3   (模拟器)
iostouch: screen bounds=0,0,440,956 safeArea=0,62,440,860 contentsScaleFactor=3   (真机)
iostouch: env hasTouch=true hasHover=false pixelRatio=3 safeArea=62/0/34/0 appHasHover=false
iostouch: scale stage/window = 0.9999999842047691   (两个宿主都是 1:1)
iostouch: tap -> clicks=2 router press=2 taps=2 lastTap=button[btn]
iostouch: drag moved offsetY 0 -> 280.3 (maxOffsetY=821.5 dragStarts=1 dragMoves=1 dragEnds=1)
iostouch: PASS 11 checks
```

**scale 是测出来的，不是写死的。** `Stage.dispatchTouch` 收的是**窗口像素**，而 tour 要
按 stage 坐标瞄准节点。tour 先注入一次探测触摸、读回引擎自己算出的 `stageX`，用比值换算；
这个比值本身也是对「窗口→舞台换算」的一次检查。它现在两个宿主都是 1:1 —— 真机曾经是 0.914
（窗口 440 vs stage 402），那是 G55 上屏几何修好之前的事，所以这条断言留着比值范围检查，
而不是假设 1。

## 触摸是「真实链路」但不是「人手」

`Stage.dispatchTouch` → `sk_touch_inject` → **`SDL_PushEvent`**，进的是**真实 SDL 队列**，
所以整条路径都真的跑了：glue 的归一化→窗口换算、主触点闩锁、`on_touch` 路由、命中测试、
`TouchEvent` 构造，以及 kit 的 `PointerRouter` / `TouchScrollable`。

但它**不是人手触摸**：`simctl` 与 `devicectl` 都无法在 OS 层注入触摸（那需要 XCUITest）。
所以真机这一格验证的是「代码在真机 ABI 上跑通同一条链路」，不是「手指点上去的手感」。
编译器侧已用 XCUITest 在真机上实测过单点 / 拖拽 / 两指（`docs/zh-cn/ios.md` §7），但那跑的是
编译器自己的探针，不是这个应用 —— **本应用的人手触摸仍未实测**。

## 必须知道的三件事

### 1. 编译器缺口已全部修好，绕路已退役

`applyIosWindowedArm` 曾让**任何画文字的 iOS 窗口臂构建**都失败（G52/G53），安全区也没有真值
（G54）。这些都已在编译器侧修复（`cc2b3dc` = G52+G53；`a0a1276` + `0aaf471` + `8ee13e8` =
G54/G55/G56），`run-ios.cjs` 现在是**纯 `--air-app` + `--target ios --ios-window`**，零绕路：
脚本头部只留下「为什么曾经需要绕路」的说明，共享依赖树里的
`libastextglue-asaotui-workaround.a` 也已删除。若缺口回归，构建会**响亮失败**而不是静默降级。

### 2. 安全区与密度是实测值

`MobileEnv` 的 insets 与 `pixelRatio` 来自编译器桥接的 `Screen.safeArea` /
`Screen.contentsScaleFactor`（UIKit `safeAreaInsets` / `UIScreen.scale`）：两个宿主都读到
`safeArea=62/0/34/0`、`pixelRatio=3`，`appBar({ safeArea: "top" })` 因此真的把标题推到刘海
之下 —— 不再是「如实答 0」。

真机屏幕是 440×956 而描述符舞台是 402×874：帧按 1:1 钉在左上角，**右侧 38pt、下方 82pt 是黑边**
（实测像素边界 x=402 / y=874）。这是编译器「舞台尺寸取描述符而非屏幕」的缺口，已登记为
[`compiler-gaps.md`](../../compiler-gaps.md) 的 **G57**。

### 3. 手势仍不做

`supportsGestureEvents` 恒 `false`、`supportedGestures` 答 `null`，手势三类只有类形状
（`docs/zh-cn/touch.md` §7）。G5 关闭的是**平台输入**，不是手势识别。

### 4. `scrollView` 不写宽度就是 200pt

`ScrollViewWidget.measure` 对 auto 宽度的 scrollView 直接 `setPointSize(DEFAULT_W = 200)`，
**不参与列的 stretch**。本 demo 的列表曾因此只有 200pt 宽、滚动条停在屏幕正中（实测
x=202..212 = 视口 x 12 + 200 − 条厚 10）；现在 `SV` 显式写 `width: pct(1)`，滚动条回到右缘
（实测 x=380..390）。kit 现有探针全部给 scrollView 写死尺寸，所以这条路径**没有回归钉**。

### 5. 高分辨率：编译器修好后，描述符写 `high`（原生 3x）

本 demo 的 `app.xml` 写 `<requestedDisplayResolution>high</requestedDisplayResolution>`，帧按
设备分辨率光栅（模拟器 1206×2622 px），上屏 1:1 落到设备像素。

这条路曾经不可用，根因在编译器（[`compiler-gaps.md`](../../compiler-gaps.md) **G58**，已修
`3e9f42d`）：`ios_present.mm` 把帧的**像素**尺寸当 `layer.bounds` 的**点**，而呈现走的是根视图
自己的 layer —— bounds 就是宿主视图的尺寸。实测开 `high` 时窗口被撑大 → SDL 报 3 倍大的逻辑
尺寸 → `do_resize` 按它重建 3 倍大的 surface → 下一帧再撑大，三帧内
**402 → 1206 → 3618 → 10854 点**，触摸坐标同时被越除越大（探针 1:1，随后的点击
`stageX = 201/9`），tour 的 tap 落到 `appBar[bar]`、drag/tab 全成 no-op。修法：bounds 用点
（帧像素 ÷ 光栅 scale）、`contentsScale = 该 scale`，scale 由 `window_glue.cc` 用
`sk_window_device_scale`（`do_resize` 自己上报给 AS3 侧的口径）传给呈现器。

修好后的实测（iPhone 16 Pro 模拟器）：

| 项 | 不写 `high`（AIR standard） | 本 demo（`high`） |
|---|---|---|
| 帧 | 402×874 px，1x 光栅被放大 3 倍 | 1206×2622 px，原生 3x |
| appBar 标题最强边 | 峰值对比 **78**，过渡带 **6 个中间像素** | 峰值对比 **231**，**0 个中间像素** |
| `s3d_trace resize` | 无 | 无（修前每帧发散） |
| 触摸换算 | 1:1 | 1:1 |
| tour | PASS 11 checks | PASS 11 checks |

不写 `high` 仍是 AIR 的 standard 口径（1 pt = 1 px），清晰度差别是设计使然；`Screen.contentsScaleFactor`
照旧如实答 **3**（`env pixelRatio=3`），库侧按设备像素算的东西**只在写 `high` 时与光栅自洽**。

## 目录

| 文件 | 作用 |
|---|---|
| `app.xml` | AIR 描述符：402×874（iPhone 16 Pro 逻辑尺寸）、`systemChrome none`、`renderMode cpu` |
| `src/Main.as` | 自检 tour + 模型；`Multitouch.inputMode = TOUCH_POINT`（**必须显式设**，AIR 默认 `gesture` 模式本后端不派发任何东西） |
| `src/TouchView.as` | 手机骨架：`appBar` + `navStack` + `tabBar` + `scrollView` |
| `run-ios.cjs` | 构建（零绕路）+ 安装 + attach console + 截图 + 判定 |
| `ios-touch.png` / `ios-touch.console.txt` | **模拟器**运行的证据（截图 + console，配套；当前是 `high`） |
| `ios-touch.1x.png` | 不写 `high`（AIR standard 1x 光栅被 3x 放大）的对照截图 |
| `ios-touch.device.png` / `ios-touch.device.console.txt` | **真机**运行的证据（截图 + console，配套）。**当前这一对仍来自 `high` 之前的 1x 运行** —— `high` 下的真机复验待设备解锁后重跑。真机截图可能被**其它 app 的悬浮视频播放器**盖住上半屏（实测出现过），判定以 console 为准 |
| `ios-touch.highres.console.txt` / `ios-touch.highres.png` | **修复前**开 `high` 的对照证据（FAIL console + 近空白屏）—— G58 的现场 |
