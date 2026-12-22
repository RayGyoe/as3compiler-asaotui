# ui-demo/ios-touch-demo —— asaot.ui 手机测试应用

一个跑在 **iOS 模拟器 / 真机**上的手机测试应用：它用编译器**真实的触摸输入路径**
（`SDL_FINGER*` → `TouchEvent` → kit 的 `PointerRouter` → `TouchScrollable`）驱动
asaot.ui 的手机骨架（`appBar` + `navStack` + `tabBar` + 可拖动 `scrollView`），
启动后自动跑一轮自检 tour，然后留在屏幕上可继续手动操作。

四个页签：**Home**（触摸基础：按钮 / 开关 / 可拖动列表）、**Detail**（第二页 + 资料卡）、
**Controls**（表单与状态控件）、**Contacts**（带头像与徽标的人员列表）。后两页是按手机
尺寸排的控件展示页 —— 不是把桌面 `air-gallery` 压进竖屏，见下文。

## 为什么是独立应用，而不是「把 air-gallery 搬上手机」

`air-gallery` 是 **1000×700 的桌面文档站**：53 个页面、41 个 kind、121 处 hover 分支，
构建清单指向 macOS 的 Skia/SDL 归档。把它放到手机上测的是**错误的东西**（桌面布局挤进
竖屏），而且它的清单会被 iOS 臂明确拒绝（`applyIosBaseArm` 会丢弃非 iOS 链接集**并报明**）。

这个应用只测手机真正需要的五件事：

1. **编译器的真实触摸链路** —— 这正是关闭 **G5** 所需的那一半（kit 的 `pointer-touch` /
   `touch-scroll` 探针一直明说它们用的是**合成**事件、验证的是路由语义而非平台输入）；
2. **手机 shell 的平台事实**（`MobileEnv`：无 hover、声明触摸、**从 `Screen` 实测的安全区与密度**）；
3. **手机骨架**：`appBar` + `navStack` + `tabBar`（MOBILE.md C1/C2/C3，桌面 demo 从不
   这样组合，因为桌面窗口没有返回栈）；
4. **手指拖动滚动**：按压延迟、slop、1:1 跟随、惯性与回弹；
5. **控件展示页**：`Controls`（checkbox / radio 组 / slider / progress / spinner / badge /
   avatar / chip / tabs / accordion / textField / numberInput）与 `Contacts`（list + avatar +
   badge），按手机单列卡片排版。其中四个由 tour 真按（checkbox、radio、slider、列表行），
   其余只展示。

## 怎么跑

```bash
node run-ios.cjs                 # 模拟器：构建 → 安装 → 捕获 console → 截图
node run-ios.cjs --device        # 真机：构建 → 签名 → 安装 → 捕获 console
node run-ios.cjs --standard      # 同上，但去掉 <requestedDisplayResolution>high
node run-ios.cjs --build-only    # 只构建（不需要宿主）
node run-ios.cjs --keep          # 跑完不结束 app（手动接着点）
node run-ios.cjs --timeout 60    # 等 verdict 的秒数（默认 40）
node run-ios.cjs --device --xcuitest   # 真机：XCUITest 驱动真实 UIKit 触摸
node run-ios.cjs --xcuitest            # 模拟器：同一条 UIKit 触摸投递链（不是人手）
```

`--standard` 与 `--device` 可叠加（`node run-ios.cjs --device --standard`）：它把描述符里的
`<requestedDisplayResolution>high</requestedDisplayResolution>` 去掉后另建一个描述符与产物
（bundle id `com.example.iostouchappstd`），证据写 `*.standard.png` / `*.standard.console.txt`，
不覆盖 high 的那一对。G57 的黑边是 **standard 口径**的症状（high 的帧是窗口尺寸，本来就铺满），
所以这条臂是验证舞台尺寸的唯一手段。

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
| iOS 模拟器（iPhone 16 Pro，SDK 27.3） | **PASS 23 checks** |
| 真机 iPhone 17 Pro Max（iOS 27.3） | **PASS 23 checks** |

```
iostouch: stage 402x874
iostouch: caps maxTouchPoints=0 supportsTouchEvents=true supportsGestureEvents=false
          supportedGestures=null touchscreenType=finger inputMode=touchPoint
iostouch: screen bounds=0,0,402,874 safeArea=0,62,402,778 contentsScaleFactor=3   (模拟器)
iostouch: screen bounds=0,0,440,956 safeArea=0,62,440,860 contentsScaleFactor=3   (真机)
iostouch: env hasTouch=true hasHover=false pixelRatio=3 safeArea=62/0/34/0 appHasHover=false
iostouch: scale stage/window = 0.9999999842047691   (两个宿主都是 1:1)
iostouch: tap -> clicks=2 router press=2 taps=2 lastTap=button[btn]
iostouch: drag moved offsetY 0 -> 288 (maxOffsetY=821.5 dragStarts=1 dragMoves=1 dragEnds=1)  # 距离随拖动帧数变化（实测 177~288），断言的是「动了」
iostouch: list row 0 -> 2                 # 列表页：点第 3 行，选中行真的变了
iostouch: slider vol 0.4 -> 0.75          # 控件页：点在轨道 75% 处，值跟手
iostouch: PASS 23 checks
```

tour 现在有 7 段：`scale`（换算探测）→ `tap` → `toggle` → `drag` → `tab` → `list`（切到
Contacts、点第 3 行）→ `controls`（切到 Controls、依次点 checkbox / radio / slider）。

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
人手那一格由 `--xcuitest` 负责，见下一节。

## 真手指：XCUITest（`--xcuitest`）

```bash
node run-ios.cjs --device --xcuitest   # 真机：XCUITest 驱动真实 UIKit 触摸
node run-ios.cjs --xcuitest            # 模拟器：同一条 UIKit 投递链，但不是人手
```

XCUITest 是唯一能在 OS 层注入触摸的入口。它必须由 runner 自己 `launch()`（`devicectl` 起的
进程没有给 XCTest 的 accessibility server，`activate()` 会报 `kAXErrorServerNotFound`），代价
是 `launch()` 断掉 console —— 所以 app 把收到的每个 `TouchEvent`（id / stage 坐标 / primary
闩锁 / 当时的应用状态）写进自己的 Documents，宿主再用 `devicectl device copy from
--domain-type appDataContainer` 取回判定。

- **坐标不写死在测试里**：app 布局稳定后自己把**瞄准点**写进 `Documents/xcuitest-aims.txt`
  （checkbox 的方框、slider 的比例位、switch 的胶囊都偏离中心），宿主取回后生成
  `uitest/iOSTouchUITests/Plan.swift`（跑完恢复成提交版默认值）。硬编码坐标会把一台机器的
  布局钉死。
- **计划是有序的**：拖拽瞄的是 Home 页的滚动区，只有 Home 是当前页时才有意义。
- **`xcuitest-mode.txt` 是内容标记**（`manual` / `off`）：设备拷贝能覆盖文件但删不掉，所以
  recorder 模式必须能显式关掉，一次中断的运行不会把 app 永久留在 recorder 模式。
- **计划不能走环境变量**：实测 xcodebuild **不会**把调用方的环境传给 UI 测试进程
  （`IOS_TOUCH_PLAN` 到达时 `steps=0`，app 的触摸日志是空的），所以计划编译进测试包。

### 这一格抓到的真缺陷（合成触摸永远看不到）

真手指一次点击会同时产生 **TouchEvent** 与运行时映射出来的 **MouseEvent**（AIR 的
`Multitouch.mapTouchToMouse`，默认 true）。kit 自己就是触摸策略（`PointerRouter` 从触摸流决定
press / tap / drag，再合成节点级 mouse 事件），于是**一次点击触发两次**（修前实测）：

| 一次 tap 之后 | 修前 | 应为 |
|---|---|---|
| `clicks`（按钮） | `2` | `1` |
| `toggles`（开关） | `2` | `1` |
| `cbA`（勾选框） | `false`（翻两次 = 回到原状） | `true` |

修法分两半（2026-12-23）：

- **编译器（G60）**：`Multitouch.mapTouchToMouse` 之前**根本没实现** —— SDL 自己就在做触摸→鼠标
  映射（`src/events/SDL_touch.c`，那些事件带 `SDL_TOUCH_MOUSEID`），运行时原样转发，AIR 3 的
  这个开关**关不掉**。现在它生效：默认 `true`（与 AIR 一致），置 `false` 时按 mouseID 过滤掉映射
  出来的 motion / down / up，**真实鼠标不受影响**（鼠标是设备 id，不是 `SDL_TOUCH_MOUSEID`）。
- **kit**：`UiApp.mount()` 置 `Multitouch.mapTouchToMouse = false`。钉子：
  `probes/widgets/pointer-touch`（新增一条断言 + 变异 M8，**8/8 caught**）。

修后同一条 XCUITest 臂：`clicks=1`、`toggles=1`、`cbA=true`，**31 项全绿**
（8 次 tap 落点误差 < 0.2pt、拖拽 12 个 `touchMove` 且滚动区真的滚了、两指到达为两个 id 且
只有一个 primary）。**模拟器与真机两臂都是这 31 项全绿**：真机（iPhone 17 Pro Max，stage
440×956）证据在 `ios-touch.device.xcuitest.*`，模拟器在 `ios-touch.xcuitest.*`。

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

真机屏幕是 440×956 而描述符写的是 402×874：修之前帧按 1:1 钉在左上角，**右侧 38pt、下方 82pt 是
黑边**（实测像素边界 x=402 / y=874）。这是编译器「舞台尺寸取描述符而非屏幕」的缺口，登记为
[`compiler-gaps.md`](../../compiler-gaps.md) 的 **G57** —— **现已修复**：初始窗口的逻辑尺寸在
iOS 上取 `UIScreen.bounds`，本 demo 报 `stage 440x956` = 屏幕，tour 多一条断言专门钉它，
两种分辨率口径的截屏右/下边缘采样均为 **0/40 黑**（`edge-check.cjs`）。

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
设备分辨率光栅，上屏 1:1 落到设备像素。

这条路曾经不可用，根因在编译器（[`compiler-gaps.md`](../../compiler-gaps.md) **G58**，已修
`e453999`），实测定位到四处：

1. `ios_present.mm` 把帧的**像素**尺寸当 `layer.bounds` 的**点**，而呈现走的是**根视图自己的
   layer** —— bounds 就是宿主视图的尺寸 ⇒ 窗口被撑大 → SDL 报 3 倍大的逻辑尺寸 → `do_resize`
   重建 3 倍大的 surface → 下一帧再撑大，三帧内 **402 → 1206 → 3618 → 10854 点**，触摸坐标同时
   被越除越大（探针 1:1，随后的点击 `stageX = 201/9`），tour 的 tap 落到 `appBar[bar]`。
2. 就算尺寸换算成点，**每帧写宿主视图几何**仍与 SDL 的 UIKit 布局打架 ⇒ 窗口逻辑尺寸在「注入
   触摸的帧」与「泵出触摸的帧」之间漂移，触摸往返实测 **1.0011**。⇒ 改为**自建 sublayer**
   （显式点几何 + `contentsScale`），绝不动宿主视图。
3. 只靠 `contentsGravity` 不够：真机实测**底对齐**（顶部 82 pt 黑），必须显式几何。
4. 光栅 scale 不能一刀切：帧像素 == 窗口像素时（iOS + `high`，探针答的是**窗口**像素）按窗口
   逻辑宽换算，否则按 `pw / w`（standard：402×874 px 的舞台放进 440×956 的窗口）。一律 `pw / w`
   在真机 high 下答 3.28，1320 px 的帧被缩进 1206 设备像素（字形边平均中间像素 2.79 vs 模拟器
   1.64）；一律「帧像素 ÷ 窗口逻辑宽」在 standard 下答 0.914，会把 402 px 的帧拉伸铺满 440 pt。

修好后的实测：

| 项 | 不写 `high`（AIR standard） | 本 demo（`high`） |
|---|---|---|
| 帧 | 1 pt = 1 px 光栅，被放大 3 倍 | 原生 3x（模拟器 1206×2622 / 真机 1320×2868） |
| appBar 标题边 | 峰值对比 **78**、**6 个中间像素** | 模拟器峰值 **231**、**0 个**；真机平均 **1.49** 个、峰值 229 |
| `s3d_trace resize` | 无 | 无（修前每帧发散） |
| 触摸往返 | 1.0 | 1.0（修前 1.0011） |
| tour | PASS 24 checks | **PASS 24 checks**（两个宿主；含 G57 的「舞台 == 屏幕」断言） |

不写 `high` 仍是 AIR 的 standard 口径（1 pt = 1 px），清晰度差别是设计使然；`Screen.contentsScaleFactor`
照旧如实答 **3**（`env pixelRatio=3`），库侧按设备像素算的东西**只在写 `high` 时与光栅自洽**。

**G57 已修：舞台即屏幕（两种口径都不再有黑边）。** 编译器现在按 `UIScreen.bounds` 定初始窗口的
逻辑尺寸（描述符宽高仍是 design 尺寸与兜底）。真机 iPhone 17 Pro Max 实测：`stage 440x956`、
`scale stage/window = 1.0`、tour **PASS 24 checks**；`--standard` 臂同样 PASS，截屏右/下边缘
0/40 黑（修前 standard 口径 x≥402 pt / y≥874 pt 全黑）。

**本 demo 显式声明 `NO_SCALE` + `TOP_LEFT`**（AIR 默认是 `showAll`）：这个应用要量的是**真实手机
几何**，所以舞台坐标系必须就是屏幕。showAll 会保留描述符的 402×874 作为坐标系、再把内容按
`min(lw/dw, lh/dh)` 放大铺满（真机 1.094x）—— 那正是这个 demo 要测的东西被缩放掉。根容器尺寸也
不再写死：`TouchView.rootStyle()` 与 `navHeight()` 都从屏幕推导，换更大的屏不会再出现「舞台
铺满、布局没跟上」。

## 两个展示页：Controls / Contacts

`src/Widgets.as` 里按手机单列卡片排的两页，**不改动桌面 `air-gallery`**。

| 页 | 内容 | tour 是否真按 |
|---|---|---|
| **Controls** | 表单卡（checkbox ×2、radio 组 ×3、slider）+ 折叠卡（accordion）+ 滚动区（Status：progress ×2 / spinner / badge ×3 / avatar ×2；Pickers：chip ×3 + tabs；Input：textField + numberInput） | ✅ checkbox / radio / slider（都在**滚动区之外**，所以是一次普通按压） |
| **Contacts** | 标题 + 提示 + `list`（8 行：avatar 缩写 + 姓名 + 角色 + badge） | ✅ 点第 3 行，断言选中行变化 |

排版上踩到并写清的三件事：

1. **`scrollView` 的子节点必须有显式高度**（容器不自我测量，`ScrollViewWidget` 会**抛错**，
   不是静默压扁）。所以滚动区里是**一个** `column`，高度写实测值 **459pt**（三张静态卡片 +
   两个 10pt 间距）；accordion 是唯一高度会变的卡片，**放在滚动区之外**。
2. **卡片标题不占布局位**：`card({ title })` 的标题画在内容盒左上角，会压住第一个子节点 ——
   这是 `STATUS.md` §3.3 已登记的**已知边界（登记，不修）**，其给出的规避正是本 demo 用的：
   标题写成一个真正的 `text(...)` 子节点。
3. **样式键写错会被静默丢弃**：`StyleRefinement.from` 不认识 `borderRadius` / `borderBottom`
   （kit 里没有这两个键），本 demo 早期样式写的正是它们 ⇒ 圆角与行分隔线**从来没画出来**。
   现在一律写真键：圆角 `cornerRadii`，单边 `borderWidths: [上, 右, 下, 左]`
   （`padding: [h, v]` / `[t, r, b, l]` 同理）。

## 本轮为展示页修掉的两处上游缺陷

展示页要真按控件，于是撞到两处**上游**缺陷（都已修、已回归）：

| 位置 | 症状 | 修法 |
|---|---|---|
| **编译器**（[`compiler-gaps.md`](../../compiler-gaps.md) **G59**，✅ 已修） | 三层嵌套闭包（方法 → 闭包 → 闭包 → 闭包，且最内层捕获中间闭包的局部）**编译不过**：`undefined variable 'cellN'`。根因是后代 cell 的指针被向上传播、越过了拥有它的函数体 | `emit.ts` 的 `buildVarCells()` Pass B 加「只沿拥有者向下穿」的过滤；`examples/reg-closure-ref.as` 新增第 9 段；上游全量 `node test.ts` **416/416** |
| **kit**（`STATUS.md` §3.3 第 **31** 条） | 触摸下**滑块按下去恒跳到 0**、**列表点哪行都只选第一行**：`Slider`/`RangeSlider`/`ColorWheel`/`ScrollView` 滚动条/`List` 读 `e.stageX`/`e.stageY`，而指针路由合成的 `MouseEvent` **没有 stage 坐标**（只读、构造器留 0）；`List` 读的 `e.localY` 又是**目标相对**的，而触摸命中的常是行的子节点 | 新增 `UiNode.localPointOf(e)`（目标相对坐标 → 全局 → 本节点坐标系，`TableWidget` 原来的私有 `localOf` 就是它），六个 widget 统一改走它 |

**kit 侧已补专门的探针** [`probes/widgets/pointer-local`](../../probes/widgets/pointer-local)
（`tools/gates.cjs` 已注册；变异 `mutation.cjs` **6/6**，含「只回退拖动那一半」）：
合成 touch 驱动滑块**按下 + 拖动**、range slider、列表两次点击（**先断言 `pickAt` 落在
子节点上** —— 标签与徽标各一次，否则测的是列表自己的 backing），外加一条**真鼠标**对照臂。
行为面另有本 demo 的 tour（`list row 0 -> 2`、`slider vol 0.4 -> 0.75`，两个宿主）。

## 目录

| 文件 | 作用 |
|---|---|
| `app.xml` | AIR 描述符：402×874（iPhone 16 Pro 逻辑尺寸）、`systemChrome none`、`renderMode cpu` |
| `src/Main.as` | 自检 tour + 模型；`Multitouch.inputMode = TOUCH_POINT`（**必须显式设**，AIR 默认 `gesture` 模式本后端不派发任何东西） |
| `src/TouchView.as` | 手机骨架：`appBar` + `navStack` + `tabBar` + `scrollView`，以及 Home / Detail 两页 |
| `src/Widgets.as` | 展示页：`Controls`（表单 / 状态 / 选择器 / 折叠 / 输入）与 `Contacts`（列表），Detail 页复用的资料卡也在此 |
| `run-ios.cjs` | 构建（零绕路）+ 安装 + attach console + 截图 + 判定 |
| `ios-touch.png` / `ios-touch.console.txt` | **模拟器**运行的证据（截图 + console，配套；当前是 `high`） |
| `ios-touch.1x.png` | 不写 `high`（AIR standard 1x 光栅被 3x 放大）的对照截图 |
| `ios-touch.device.png` / `ios-touch.device.console.txt` | **真机**运行的证据（截图 + console，配套；当前是 `high`）。真机截图可能被**其它 app 的悬浮视频播放器**盖住上半屏（实测出现过），判定以 console 为准 |
| `ios-touch.highres.console.txt` / `ios-touch.highres.png` | **修复前**开 `high` 的对照证据（FAIL console + 近空白屏）—— G58 的现场 |
| `uitest/` | XCUITest 工程（`iOSTouchUITests.xcodeproj` + `TouchTests.swift` + 提交版默认 `Plan.swift`）；`DEVELOPMENT_TEAM` 留空，真机臂由 `run-ios.cjs` 从 app 的 entitlements 读出后传进去 |
| `ios-touch.xcuitest.touch.log` / `ios-touch.device.xcuitest.touch.log` | **XCUITest 臂**的证据（模拟器 / 真机）：app 自己记下的每个 `TouchEvent`（id / stage / primary / 当时状态） |
| `ios-touch.xcuitest.aims.txt` / `ios-touch.device.xcuitest.aims.txt` | app 写出的瞄准点（宿主据此生成计划） |
| `ios-touch.xcuitest.xcodebuild.log` / `ios-touch.device.xcuitest.xcodebuild.log` | `xcodebuild test` 的完整输出（含 `UITEST:` 行） |
