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
2. **手机 shell 的平台事实**（`MobileEnv`：无 hover、声明触摸、安全区如实答 0）；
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

产物：`ios-touch.png` + `ios-touch.console.txt`（**模拟器**那次，配套），`ios-touch.device.console.txt`
（**真机**那次的 console；真机无截图通道，画面靠目视）。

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
iostouch: caps maxTouchPoints=0 supportsTouchEvents=false supportsGestureEvents=false
          supportedGestures=null touchscreenType=none inputMode=touchPoint
iostouch: env hasTouch=true hasHover=false pixelRatio=1 safeArea=0/0/0/0 appHasHover=false
iostouch: scale stage/window = 0.9999999842047691   (模拟器)
iostouch: scale stage/window = 0.9142259686686504   (真机：窗口 440 vs stage 402)
iostouch: tap -> clicks=1 router press=2 taps=2 lastTap=button[btn]
iostouch: drag moved offsetY 0 -> 280.3 (maxOffsetY=725.5 dragStarts=1 dragMoves=1 dragEnds=1)
iostouch: PASS 11 checks
```

**scale 是测出来的，不是写死的。** `Stage.dispatchTouch` 收的是**窗口像素**，而 tour 要
按 stage 坐标瞄准节点 —— 模拟器两者 1:1，真机是 0.914。tour 先注入一次探测触摸、读回引擎
自己算出的 `stageX`，用比值换算；这个比值本身也是对「窗口→舞台换算」的一次检查。

## 触摸是「真实链路」但不是「人手」

`Stage.dispatchTouch` → `sk_touch_inject` → **`SDL_PushEvent`**，进的是**真实 SDL 队列**，
所以整条路径都真的跑了：glue 的归一化→窗口换算、主触点闩锁、`on_touch` 路由、命中测试、
`TouchEvent` 构造，以及 kit 的 `PointerRouter` / `TouchScrollable`。

但它**不是人手触摸**：`simctl` 与 `devicectl` 都无法在 OS 层注入触摸（那需要 XCUITest），
`devicectl` 也没有截图通道（真机画面靠目视）。所以真机这一格验证的是「代码在真机 ABI 上
跑通同一条链路」，不是「手指点上去的手感」。

## 必须知道的三件事

### 1. 两个编译器缺口（绕路已实装，缺口已登记）

`applyIosWindowedArm` 让**任何画文字的 iOS 窗口臂构建**都失败，`run-ios.cjs` 里有两个
绕路。**它们是绕路，不是修** —— 详见 [`compiler-gaps.md`](../../compiler-gaps.md) 的
**G52**（`cfg.sources` 覆盖丢掉 `skia_text_glue.cc`）与 **G53**（`cfg.defines` 未清洗，
`ASC_HAVE_CURL` 留存而 iOS 无 curl 树）。

其中一个绕路会往**共享依赖树**里放文件：
`build-tools/skia-src/out/ios-arm64{,-sim}/libastextglue-asaotui-workaround.a`。
文件名带标记，编译器修好 G52 后直接 `rm` 即可，不会误删真 Skia 归档。

### 2. 安全区目前是 0（不是 bug，是如实）

`MobileEnv` 的 `safeArea` 默认全 0，因为 iOS 窗口臂**没有把 `safeAreaLayoutGuide` 桥接给
AS3**（G54）。截图里能看到后果：appBar 标题贴在状态栏区域。

硬编一个现代 iPhone 的 `(47, 0, 34, 0)` 会更糟 —— 在没有刘海的设备上凭空多出内边距，
而且**静默**。所以答 0 并写明原因；`appBar({ safeArea: "top" })` 这个 opt 已经接好，
编译器一旦桥接真值就自动生效，**库侧零改动**。

### 3. 手势仍不做

`supportsGestureEvents` 恒 `false`、`supportedGestures` 答 `null`，手势三类只有类形状
（`docs/zh-cn/touch.md` §7）。G5 关闭的是**平台输入**，不是手势识别。

## 目录

| 文件 | 作用 |
|---|---|
| `app.xml` | AIR 描述符：402×874（iPhone 16 Pro 逻辑尺寸）、`systemChrome none`、`renderMode cpu` |
| `src/Main.as` | 自检 tour + 模型；`Multitouch.inputMode = TOUCH_POINT`（**必须显式设**，AIR 默认 `gesture` 模式本后端不派发任何东西） |
| `src/TouchView.as` | 手机骨架：`appBar` + `navStack` + `tabBar` + `scrollView` |
| `run-ios.cjs` | 构建（含两个绕路）+ 安装 + attach console + 截图 + 判定 |
| `ios-touch.png` / `ios-touch.console.txt` | **模拟器**运行的证据（截图 + console，配套） |
| `ios-touch.device.console.txt` | **真机**运行的 console（真机无截图通道） |
