# 编译器底层支持缺口登记（asaotui 工作区）

> **本文档的定位（用户 2026-10-22 指示）**：`asaotui` 这套 UI 库走**纯 AS3 实现**；
> 在做库的过程中撞到的「**本项目（as3compiler）缺的底层支持**」，一律登记在**本文档**，
> **不去修改 `as3compiler/` 的代码**、**不去改 `as3compiler/TODO.md`**。
>
> 本文档是这些缺口的**唯一登记处**。将来若其中某一条要真正立项，按编译器项目自己的流程另起
> 阶段（占阶段号 + 升版本 + 全量回归），入口见 §5。
>
> **纪律（AGENTS.md §1.5）**：区分「**遗留欠账**」（AIR 有、我们没有 ⇒ 缺陷）与
> 「**增强/工具链**」（AIR 无对应物）；区分「**已实测**」与「**仅代码事实/待实测**」。
> 凭直觉入表会污染可信度，故每条都带证据与状态。

---

## 0 先说结论：纯 AS3 路径本身**不需要**任何编译器改动

| 事实 | 证据 |
|---|---|
| 库是**纯 AS3**，**零 `flash.*` 导入**（只有内部 `asaot.ui.*`） | `grep -rn "import" seam/asaot/` 只有 `asaot.ui.LayoutEngine` / `asaot.ui.LayoutConstants` |
| **自家 AOT** 已把库编成原生程序并跑通 | [`layout-check/`](layout-check/README.md)：文本半边 **133 checks, 0 failures**（`RESULT: PASS`）+ 视觉半边 **12 checks, 0 failures**；`kit` **十七组控件/交互探针**（19/41/48/41/14/43/43/77/65/25/54/23/26/44/14/26/18 checks）全绿；[`tools/gates.cjs`](tools/gates.cjs) 一条命令复现 **58/58**（含 G16/G19/G20 三道与 `build.sh web` 一道；最近一次全量见 [`reviews/gates-all-39.txt`](reviews/gates-all-39.txt)） |
| **AIR**（`mxmlc`→`adl`）也能编能跑，且数值逐字符一致 | [`air-check/`](air-check/README.md)、[`diff-check/`](diff-check/README.md) |
| **真实用户缺陷**也在这条路上定位（不是猜测） | 2026-10-24 的两份截图报告：弹层被盖住 ⇒ **不是编译器问题**（引擎无 z-index，靠 `UiNode.lifted` 改 reparent，见 `STATUS.md` §3.3 第 19 条）；输入框提示文字/文字复制 ⇒ **一个是库缺陷、一个是本文件 G20** |

⇒ 布局（U1）**一个编译器改动都不需要**。下面这些缺口是「用自家编译器 dogfood 自家库」时
**顺带撞到的**，不该静默丢弃，也不该顺手改编译器，所以集中登记于此。


---

## 1 缺口清单

### G1 —— `flash.system.System.exit(code:uint):void` —— ✅ **已修（阶段二百四十五）**

> **先澄清「退出」这件事（用户 2026-10-22 指出）**：**惯用退出路径我们完全支持**——
> `import flash.desktop.NativeApplication; NativeApplication.nativeApplication.exit();`，已**实测跑通**
> （探针 `EXIT=0`；`src/symbols.ts:1233` 注册 `exit`、`src/emit.ts:10380` 发射）。
> 本项目的 AIR 侧驱动本来就用这条路径（[`air-check/AirMain.as`](air-check/AirMain.as):61、
> [`air-check/Hello.as`](air-check/Hello.as):28），`examples/native-window.as:207` 亦然且被
> `test/examples.ts:475` 回归覆盖。⇒ **这条 G1 不影响「程序能不能正常退出」**，
> 完整证据见 [`reviews/probe-exit-paths-2026-10-22.md`](reviews/probe-exit-paths-2026-10-22.md)。

| 项 | 内容 |
|---|---|
| 现象（我们的编译器） | `System.exit(0);` → `Codegen error at 3:1: undefined variable 'System' at top level` |
| 真因（代码事实） | `System` 是 `src/emit.ts` 里的**手写伪类**，只认 `gc` / `output` / `pauseForGCIfCollectionImminent` / `setClipboard` / `disposeXML` / `useCodePage` 与内存常量（`emit.ts:29446`、`:29801`、`:31799-31810`），**不含 `exit`**；落到通用路径后文案**误导**——读者会以为是 `System` 这个名字不可见，而不是「System 无 exit 成员」 |
| 真参考（**AIR 51.4.1 / `mxmlc` 实测**） | `System.exit()` → **错**「参数个数不正确。需要 1 个」；`System.exit(0)` / `exit(3)` → **过**；`System.exit(true)` → **错**「Boolean 值无法隐式转换为 uint」；`var f:Function = System.exit` → **过**；负对照 `System.definitelyNotAMemberXYZ()` → 错「方法尚未定义」 |
| ⇒ AIR 的签名 | **`flash.system.System.exit(code:uint):void`**（1 个必填 `uint`，无默认值） |
| 判定 | **已修（阶段二百四十五）**。⚠️ 分类在此更正：`mxmlc` 认得这个签名，但 AIR **运行时**对它抛 `#2018`（`The System.exit() method is not supported.`，`adl 51.4.1` 未打包实测，见 `TODO.md` 阶段一百二十五）⇒ 编译面按 `mxmlc` 对齐（1 个必填 `uint`），运行面是**增强**而非补齐：我们记录 `code` 并以它作进程状态码退出。跨端差异已显式登记（`docs/zh-cn/enhancements.md` **E18**） |
| 对 UI 库的影响 | **极低（近乎为零）**。惯用退出路径 `NativeApplication.nativeApplication.exit()` **已通且已实测**（见上框），纯 AS3 库本身不依赖 `System.exit`；AIR 侧驱动用的就是惯用路径（`air-check/AirMain.as:61`）。这条是「补齐 API 面」性质，不是可用性缺陷 |
| 证据落盘 | `air-check/SystemExitProbe.as`（刻意用 0 参数，把「需要 1 个参数」留在仓库里）+ `air-check/README.md` §dogfooding 1 |

> 附带的**独立缺陷**：即使不补 `exit`，把「伪类无此成员」错报成 `undefined variable '<类名>'`
> 本身就是误导性诊断（AGENTS.md §2.5「报错要能定位 + 能理解」）。这条与 G1 分开修也行。
> **对照实测**：`System.gc()` 的 codegen **通过**（一路走到 `[4/4] compile`）⇒ `System` 这个名字我们
> 是认得的，所以「`undefined variable 'System'`」确实是**错的**，真因是「该伪类无 `exit` 成员」。

> **✅ 2026-10-23 修复（阶段二百四十五）**：`System.exit(code:uint)` 已落地，`System` 的未知成员不再误报
> `undefined variable`。两条路都钉住了：`unit: emit/SystemExit`（7 条）+ `unit: diagnostics/Codegen`（2 条），
> 加 `examples/system-exit.as` / `examples/system-exit-status.as` + `test/examples.ts` 的串行用例（断言进程真的以 `7` 退出）。
> **注意分类更正**：这条原本记为「遗留欠账」，实测 `adl` 对该调用抛 `#2018` ⇒ 我们提供的是 **AIR 没有的能力**（增强，
> `enhancements.md` E18），不是对齐。上游说明见 `TODO.md` 阶段二百四十五。

---

### G2 —— `flash.accessibility.*` 整包缺失 → **✅ 已补齐（2026-12-07）**

| 项 | 内容 |
|---|---|
| 现象（当时） | `grep -rn "flash.accessibility\|AccessibilityProperties\|AccessibilityImplementation" src/*.ts` → **零命中**；`grep -rin "accessibility" src/*.ts` 只命中一处无关注释（`src/emit.ts:26272`，讲可见性测试的 `ACCESSIBILITY` 标记） |
| AIR 有的面 | `Accessibility` / `AccessibilityProperties` / `AccessibilityImplementation` / `ISearchableText` / `ISimpleTextSelection` |
| 判定 | **遗留欠账**（AIR 有、我们无） |
| 对 UI 库的影响 | **U6 才需要**；U1（布局）无影响。已在 [`ui-toolkit-feasibility.md`](ui-toolkit-feasibility.md) §7 记为 U6 |
| 证据落盘 | [`ui-toolkit-feasibility.md`](ui-toolkit-feasibility.md) §4 对照表、[`reviews/doc-verify-2026-10-22.md`](reviews/doc-verify-2026-10-22.md):158 |

**补齐记录**（编译器仓 `as3compiler`，均未 push）

| 阶段 | 内容 |
|---|---|
| 四百七十三（v0.4.456） | 编译器侧 **API 面整包落地**：`Accessibility` / `AccessibilityProperties` / `AccessibilityImplementation`（`stub` + `errno` + 12 个可覆盖方法）/ `ISearchableText` / `ISimpleTextSelection`，以及 `DisplayObject.accessibilityProperties` 与 `InteractiveObject.accessibilityImplementation` 两个挂点（tag-11 props 行 + 写屏障 + GC 精确扫描）。口径全部以 `adl 51.4.1` 实测为准，`examples/accessibility.as` 63 条断言。 |
| 四百七十四（v0.4.457） | **Windows MSAA `IAccessible` 平台桥**：`vendor/a11y_win.cc` + `vendor/a11y_ops.h`，由 `withNativeDesktopBackends` 在 Windows native 构建里自动链接（**不需要改任何 build manifest**）。`Accessibility.active` 读桥、`sendEvent` 走 `NotifyWinEvent`、`updateProperties` 发 `EVENT_OBJECT_NAMECHANGE`、`Capabilities.hasAccessibility` 在桥链接时为 `true`。进程内 `WM_GETOBJECT` + `ObjectFromLresult` 白盒探针 **30 pass / 0 fail**（探针还量出并修掉三个 MSAA 缺陷：COM 未初始化、childID 基数、`IEnumVARIANT` 缺失）。 |

**UI 库侧（本仓）**：`A11y`（role→MSAA role 映射 + name/value/state/default action/visual rect）、
`UiAccImpl` / `UiTextAccImpl` / `UiEditableAccImpl`（12 个 MSAA 方法 + 文本契约）、
每个 `UiNode` 挂 `AccessibilityProperties` 与实现；child ID 单调分配且**不复用**；
`probes/widgets/a11y` **8 checks, 0 failures**。

**仍然缺（下一轮不要当作已完成）**

- **macOS `NSAccessibility`**：darwin 构建不链接桥，`hasAccessibility === false`、`active` 恒 `false`。
- **移动端平台桥**（iOS `UIAccessibility` / Android `AccessibilityNodeProvider`）：见 [`MOBILE.md`](MOBILE.md) A2，仍是空缺。
- `ISearchableText` / `ISimpleTextSelection` 在 MSAA 上**没有对应 COM 成员**，经 ops 暴露；平台侧 MSAA 探针因此不覆盖它们（平台边界，不是缺口）。

### G3 —— Tab 序的**实现限制**：硬上限 64 / 扁平 / 每次按键全扫 / 无分组

| 项 | 内容 |
|---|---|
| 现象 | 可聚焦对象超过 **64** 个时，第 65 个起 Tab 不再可达 |
| 代码事实 | `src/emit.ts:10940`：`as_tab_scan((root != NULL) ? root : (DisplayObject*)ASC_root_stage, &ord, tabs, tords, &nt, 64, &focus_ord, &anchor_ord);` —— 上限 **64** 是**硬编码**的；`as_tab_scan` 定义见 `emit.ts:10914`；每次按键从根**全树扫描**重建环 |
| 判定 | **我们的实现限制**（不是「AIR 有我们无」）。**AIR 侧是否也有上限 / 分组语义——本机未实测**，不得凭直觉断言（AGENTS.md §1.5） |
| 对 UI 库的影响 | **U5**（键盘优先与焦点形态）才需要；U1 无影响。U5 的验收已写明「先测 `adl` 在 >64 个 tabbable 下的行为再定口径」 |
| 状态 | **代码事实已确认**；AIR 行为**待 `adl` 实测** |
| 证据落盘 | [`ui-toolkit-feasibility.md`](ui-toolkit-feasibility.md) §1 对照表 L2 行、§7 U5 行 |

### G4 —— C 编译器旗标（如 `-w`）—— ✅ **已修（阶段二百四十六）**

| 项 | 内容 |
|---|---|
| 现象 | 传 `-w` 报 `unknown argument: -w (see \`as-aot --help\` for the full list)`（`src/index.ts:255-256`） |
| 后果 | 生成的 C 会带 clang 的 deprecated 噪音，且**没有标准开关能压掉**（纯噪音，不影响正确性） |
| 判定 | **增强/工具链**（AIR 里没有「透传 C 编译器旗标」这个概念）。✅ **已修（阶段二百四十六）**：`--cflag <flag>` + `-w` 糖 + 清单 `c-flags`，落在**每个**编译与链接步骤上；默认空 ⇒ 不写旗标的产物与以前逐字节相同。`examples/any-add.as` 实测 **69 条 `warning:` → 0 条** |
| 对 UI 库的影响 | **低** |
| 状态 | **已实测** |
| 证据落盘 | [`layout-check/README.md`](layout-check/README.md) §dogfooding 2 |

### G5 —— 窗口后端**不产生触摸事件**（`TouchEvent` 有类、无输入源）—— ✅ **已关闭（编译器阶段四百八十三~四百八十五 + `ui-demo/ios-touch-demo` 端到端实测）**

| 项 | 内容 |
|---|---|
| 现象 | `flash.events.TouchEvent` 的类形状是完整的（`emit.ts:12047` 起，含 `TouchEvent_new`/`createTouchEvent` 等），但窗口后端**不转发触摸输入** ⇒ 拿不到触摸事件 |
| 判定 | **后端缺口**（AIR 在触屏设备上有触摸输入；我们的桌面后端未接输入源）。**AIR 桌面端的确切行为——未实测** |
| 对 UI 库的影响 | UI 库「**不做手势识别**」这条设计决定的部分原因即在此（见主文档「明确不做」） |
| 状态 | ✅ **已关闭**。上游：阶段四百八十三（M1，native `SDL_FINGER*` → `TouchEvent`）与四百八十五（M3，web DOM touch）已把输入源接上。库侧：本条原先记的「`PointerRouter` + 合成 mouse 兼容层 + `TouchScrollable`，验证的是路由/按压/滚动语义、**不是平台输入**」仍是实话（`probes/widgets/pointer-touch` 30 checks / `touch-scroll` 26 checks 走的都是合成事件），但**平台输入这一半现在有了端到端证据**：`ui-demo/ios-touch-demo` 在 **iOS 模拟器与真机 iPhone 17 Pro Max 上均 `PASS 11 checks`** —— 触摸走 `Stage.dispatchTouch` → `sk_touch_inject` → **真实 SDL 队列** → 引擎命中测试 → `TouchEvent` → kit 的 `PointerRouter` → `TouchScrollable`，按压/点击/开关/拖拽滚动（含惯性）/tab 切换全部走通 |
| 关闭时顺带修掉的库缺陷 | **PointerRouter 的坐标口径**（本轮，asaotui 侧）：`acquire()` 一直读 `e.localX/localY`，而 `TouchScrollable` 的契约是 **root（stage）坐标**。探针合成的事件 `target` 恒为 stage，`localX` 恰好就是 root；**真平台命中对象后 `localX` 是目标局部坐标**，只有 `stageX/stageY` 是舞台点。实测：真机上点按钮中心 pick 不到任何节点、四个交互断言全挂（而桌面探针全绿）。改为按 `e.target` 区分（target 是 stage → `localX`；否则 → `stageX`），两条路径都得 root。回归：`pointer-touch` **30/30**、`touch-scroll` **26/26** 全绿（合成事件走 `target==stage` 回退路径） |
| 仍不做 | 本条关闭的是「**平台输入**」，不是手势识别：`supportsGestureEvents` 恒 `false`、`supportedGestures` 答 `null`、手势三类只有类形状（见 `docs/zh-cn/touch.md` §7）。真机上的**人手触摸**仍未实测——`simctl`/`devicectl` 都不能在 OS 层注入触摸（需 XCUITest），本 demo 注入的是真实 SDL 队列里的合成手指事件 |

### G6 —— `--target wasm` + C++ 源**直接 throw**

| 项 | 内容 |
|---|---|
| 现象 | `src/build.ts:1322`：`C++ sources with --target wasm are not yet supported` —— 严格 `--target wasm --package raw`（WASI）走 `buildCompileSteps`，遇到**任何** C++ 源就 throw；而 `--package web`（`buildWebCompileSteps`）支持 C++ |
| 判定 | **构建层限制** |
| 对 UI 库的影响 | **纯 AS3 路径完全不受影响**。只有「将来要链 C++（例如把布局换成 Yoga）」时才撞到 |
| 状态 | **已实测**（代码事实） |
| 证据落盘 | [`u1-implementation-plan.md`](u1-implementation-plan.md) §3.3(c)、[`measurements/u1-yoga-precheck.md`](measurements/u1-yoga-precheck.md) |

---

### G7 —— AS3 的「一个文件只能有一个与文件名同名的 public 顶层定义」**我们不强制**（AIR 硬报错）

| 项 | 内容 |
|---|---|
| 现象 | 把一个公开**包级函数** `hello()` 和一个类 `Lib` 一起放进 `p/Lib.as`：**AIR `mxmlc` 硬错误**「`意外发现一个具有名称"p.hello"的外部可见定义`」并连带该文件**本该提供的类**也报「找不到类型」；**我们的 AOT 不报错**，直接 `Build successful` 且程序跑通（`EXIT 0`）。反证：同一函数放进同名文件 `p/hello.as`，AIR `MRC_EXIT 0` |
| 判定 | **遗留欠账**（AIR 拒绝而我们接受 ⇒ 静默的可移植性陷阱：在我们这里能编的代码到 AIR 上可能编不过，而我们从不提示）。按 `AGENTS.md` §1.5，这属于「错的是我们」的那一半 |
| 对 UI 库的影响 | **实在的**。工具链当前有 **7 个文件**踩中（AIR 侧全部不可编译）：`kit/asaot/ui/Factories.as`（8 个工厂函数、无类）、`Binding.as`（`bindTo`）、`style/Length.as`（`px/rem/pct/auto/rems`）、`style/Fill.as`（`fill`）、`style/Edges.as`（`edges`）、`style/Corners.as`（`corners`）、`style/TextStyle.as`（`textStyle`）。出路（择一）：每个 public 顶层定义一个同名文件，或收成类的 static 方法。**当前状态（实测）**：已按「一同名文件」改造，`ui/` 侧全部完成，`style/` 侧还剩 `Corners.as`/`Edges.as`/`Fill.as`/`TextStyle.as` 四个未改到小写名，`mxmlc` 对这 4 个报硬错 |
| 子规则（实测新增） | **文件名匹配是大小写敏感的，Windows 上也是。** `probes/case-rule/` 三格对照：`p/lower.as` 里放 `lower()` → `MRC_EXIT 0`；`p/Mixed.as` 里放 `mixed()`（仅首字母大小写不同）→ **`错误: 找不到定义 p.mixed`**；`p/Other.as` 里放 `unrelated()` → 同样硬错。（`probes/case-rule/Mixed` 那一格是**反直觉**的一半：文件系统本身不区分大小写，是 `mxmlc`/Java 这一层在拒绝。这条在 macOS/Linux 上更致命——那两个系统的文件系统也区分大小写。） |
| 状态 | **已实测**（两侧同一份输入；包级函数可达性由 `air-check/KitFns.as` 逐符号编出来） |
| 证据落盘 | [`reviews/probe-asmdef-and-name-collision-2026-10-22.md`](reviews/probe-asmdef-and-name-collision-2026-10-22.md)、探针源码 [`probes/asmdef-rule/`](probes/asmdef-rule/)、[`probes/case-rule/`](probes/case-rule/)、[`air-check/KitFns.as`](air-check/KitFns.as) | |

---

### G8 —— 用户符号名**逐字进 C**：保留名表不全，且**前缀改写挡不住 C 宏** —— ✅ **已修（阶段二百四十七）**

| 项 | 内容 |
|---|---|
| 现象 A | 公开包级函数 `bind()` ⇒ 生成的 C 里 `static int bind(int, int)` 与 socket `bind(2)` 冲突：`error: conflicting types for 'bind'` + `too few arguments to function call, expected 3, have 2` ⇒ **编译失败（EXIT 1）** |
| 现象 B | 我们**有**一套保留名改写（`div/free/time/open/close/read/exit` → `_div/_free/…/__exit`，都能编过），但 **`stat` 改写后仍炸**：`_stat` 被 MSVC 的 `stat → _stat64i32` **宏**展开成真声明 ⇒ `error: conflicting types for '_stat64i32'` |
| 判定 | **两个子问题**：① 保留名表是**手工列举**的，`bind` 漏在外面；② 「加下划线前缀」这条现有机制对 **`#define` 类冲突无效**（宏在预处理阶段就替换了） |
| 对 UI 库的影响 | 工具链设计文档里的 `bind(owner, field)` **实测不可用** ⇒ 已退为 `bindTo(...)`（见 `kit/asaot/ui/Binding.as` 顶部 NAME NOTE）。**2026-10-23 复核（G8 已修后）**：保留 `bindTo`，**不改回去**，但理由变了——它不再是「被逼的」而是**主动选择**：① 不再依赖编译器的 C 名剪辑（`bind` 现在是靠机器生成的保留名表 + `__` 后缀才编得过，这条机制一回归就又是 `conflicting types for 'bind'`，而错误文案会把人引向 socket）；② `bindTo` 对读者更像一个动词短语（“bind to X”）。⇒ 已修 + 不改回；`bindTo.as` 顶部注释原写作「compiler limitation」**属陈旧**，已改为「命名选择 + 原因」。（判据：`probes/name-collision/` 现在 4→0 errors；`examples/c-name-collision.as` + `unit: emit/CNameCollision` 16 钉看住） |
| 状态 | **已修（阶段二百四十七，v0.4.211）**——两个子问题分别收口：① 保留名表改为**机器生成**（`scripts/gen-c-reserved.ts` 用 `-Xclang -ast-dump` 取全部 `FunctionDecl` + `-E -dM` 取全部宏，产物 `src/c-reserved.gen.ts`，win32 面 7471 条）；② 文件作用域的消歧从「加 `_` 前缀」改为「加 `__` **后缀**」（C 只保留 `__` **开头**的标识符，`stat__` 不会被任何对象式宏命中）。块作用域的局部量/字段**刻意保持** seed + `_` 前缀——内置类的方法体是手写 C 字符串、字段名逐字写死，把新表并进块作用域会让 `struct ServerSocketConnectEvent` 与它自己的方法体脱节。回归：`examples/c-name-collision.as` + `unit: emit/CNameCollision`（16 钉）；两个探针各 **4 errors → 0**。 |
| 证据落盘 | [`reviews/probe-asmdef-and-name-collision-2026-10-22.md`](reviews/probe-asmdef-and-name-collision-2026-10-22.md) §3、探针源码 [`probes/name-collision/`](probes/name-collision/) |

---

### G9 —— `Boolean(x)` 在 `x` **静态声明为 `Object`** 时退化为指针测试 ⇒ **被装箱的 `false` 读成 `true`** —— ✅ **已修（阶段二百四十八）**

| 项 | 内容 |
|---|---|
| 现象 | `var s:Object = b.get();`（`Binding.get():*`，模型字段为 **`false`**）之后 `Boolean(s)` 得到 **`true`**。**同一份值**只把局部量声明成 `*` 就得到正确的 `false` |
| 机制（生成 C **逐行实读**，非推测） | `Object` 声明的变量落地为 **`static Object* g_sS = NULL;`**；赋值走 **`as_value_to_obj(...)`**，把箱装标量包成 `Object*` 包装体；随后 `Boolean(sS)` 被降级为 **`bool _once381 = (g_sS != NULL);`** —— 包装体非空 ⇒ **恒真**。对照：`as_value g_sA` 的 `Boolean` 走 **`as_v_truthy(g_sA)`**（正确），`bool g_sB` 亦正确 |
| 反证（同一段代码里） | 运行时**本来就会拆箱**：`s is Boolean` 降级为 `as_is_bool_obj(g_sS) \|\| (as_is_number_obj(g_sS) && as_number_obj_val(g_sS) != 0.0)`；而 `String(sS)` 得 `"false"`、`s == null` 得 `false`。四处里**只有 `Boolean()` 走了捷径** |
| 影响半径（**实测 17 格**） | 意外地窄。`Boolean(m.f)`（类型化字段）、`Boolean(m["f"])`、`Boolean(dyn.f)`（`Object` 接收者）、`Boolean(dynStar.f)`（`*` 接收者）、对象字面量、字面量下标、数组元素、`Number 0`、空 `String`、选项包 `Boolean(opts.f)`、**`if (opts.f)`**、**`if (q)`（`Object` 声明的局部量）** —— 15 格**全部正确**。唯一出错的是 **`Boolean(<静态 `Object` 声明的局部量>)`** |
| 判定 | **遗留欠账**（语义错误，不是平台边界；**已用真 AIR 51.4.1 实测确认**，原先是按 §1.5 推断）。`Boolean()` 是 AS3 定义的真值转换，而「`Object` 槽持有箱装标量」在 AS3 里是**常规状态**（`Number`/`Boolean`/`String` 都可以是 `Object` 值）⇒ 此处必须与 `as_v_truthy` 同口径。✅ **已修（阶段二百四十八）**：补齐至此 |
| 对 UI 库的影响 | **实在的**：kit 的绑定路径恰好就是「`*.get()` → 声明成 `Object` → `Boolean()`」。共 **6 处**踩中：`radio.as`/`toggle.as`/`checkbox.as`/`kind/{Radio,Switch,Checkbox}Widget.as`，其中 **`checkbox` 的 2 处是既有隐患**（早于本轮引入，只因从没有「绑定到 `false`」的用例才一直没暴露）。已全部改为 `*` 声明 + 就地注释；另建静态钉子 [`tools/find-bound-truthy.cjs`](tools/find-bound-truthy.cjs)（**已变异证明有牙**：重引入即报 `kit/asaot/ui/kind/RadioWidget.as:62` 并 `SCAN_EXIT=1`） |
| **G9 已修 ⇒ 那 10 处 `*` 声明能不能改回 `Object`？**（2026-10-23 复核） | **不改回去**，而且理由比原来更硬。① **实测计数更正**：全库其实是 **10 处**，不是 6 处——除上面 6 处 `Boolean` 型（`radio/toggle/checkbox` + `kind/{Radio,Switch,Checkbox}Widget`）外，还有 **4 处 `Number` 型**选段读取（`list.as:35`、`tabs.as:29`、`kind/ListWidget.as:59`、`kind/TabsWidget.as:108`）；那 4 处**从来不是 G9 的受害者**（G9 只污染 `Boolean()` 一个降级入口，`Number()` 一向正确），只是当时为了口径一致一起改了。② **`*` 现在有两条独立的好理由**：**（a）省一次装箱**——`var x:Object = binding.get()` 会把读出来的标量经 `as_value_to_obj` 装成 `Object*` 包装体，**每次读一次 GC 分配**；`*` 不装。**（b）躲开 G14**——见下一节：**一个 Array 落进 `Object` 槽会丢身份、继发的 `is <userClass>` 会 SIGSEGV**，而绑定值可以是任何东西。⇒ 即便 G9 修了，`*` 仍是「读绑定/动态来源」的**正确默认**；裁决由**拼写**担着，不靠行为（这也正是「示例绿 ≠ 规则没坏」那条教训的反面用法）。 |
| 回归网 | `probes/widgets/form/Main.as` 直接断言 `r2.checked == false`（模型为 `false` 的绑定），消息里点名 G9 ⇒ 该 bug 复现时会**自报成因**，而不只是表现为一处颜色不对 |
| 状态 | **已实测**（[`probes/bind-truthy/`](probes/bind-truthy/)：17 格真值矩阵 + 生成 C 逐行实读）· ✅ **已修（阶段二百四十八，v0.4.212）**：`src/emit.ts` 的 `Boolean` 分支在 `isRefType` 之前加一条 `className === 'Object'` ⇒ `as_v_truthy(as_obj_to_value((void*)(x)))`，与 `condExpr` 同口径；**具体子类/Array/String/bool/`*` 的发射拼写逐字不变**（子类槽永远不装箱标量）。修复后同一份 26 格用例 AOT 臂 **0 失败**（[`probes/g9-adl/aot-got-fixed.txt`](probes/g9-adl/aot-got-fixed.txt)）。钉子分工：行为归 `examples/object-truthy.as`，**拼写归 `unit: emit/ObjectTruthy`**（9 条）——把守卫放宽到所有 `object` 类型时示例仍绿、钉子红（实测），这正是「示例绿 ≠ 规则没坏」 |
| 与 AIR 的 A/B | **同一份 26 格用例，两条工具链**：修复前 AIR 51.4.1 **0 失败** / 我们 **7 失败**，七条全是 `Boolean(<静态 Object 槽>)`；同一值的 `typeof`/`String()`/`is`/`==`/`===`/`Number()`/`== null`/**`if`** 两臂逐字符相同 ⇒ 缺陷只在 `Boolean()` 一个降级入口。**修复后两臂 0 差异**（AOT 26/0）。附带：`new Boolean(false)` 在 AIR 上 `typeof` 是 `"boolean"`、`Boolean()` 是 `false`（非 ES3），我们两格均一致 |
| 证据落盘 | [`reviews/probe-g9-object-truthy-2026-10-23.md`](reviews/probe-g9-object-truthy-2026-10-23.md)（AOT 侧 17 格）、[`reviews/probe-g9-air-2026-10-23.md`](reviews/probe-g9-air-2026-10-23.md) + [`probes/g9-adl/`](probes/g9-adl/)（真 AIR 51.4.1 A/B 26 格，含原始输出） |

---

### G10 —— `Date.now():Number` **缺失**（但 `new Date().getTime()` / `getTimer()` 都正常）

| 项 | 内容 |
|---|---|
| 现象 | `Date.now()` ⇒ **`Codegen error: undefined static method 'now' on class 'Date'`**（`EXIT 1`）。它在**编译期**就报，属可定位错误，不是静默错 |
| 替代路径（**同一次运行实测两条**） | `new Date().getTime()` = 真 epoch 毫秒（`1792697006620`）；`getTimer()` = 自程序启动的**单调**毫秒。`getTimer()` 一开始读到 `0`，为了排除「是个桩」的可能，用 `new Date().getTime()` 自旋到真实经过 300 ms 再读 ⇒ **`0 → 300`**，证明它真的在走 |
| 判定 | **遗留欠账**（AIR 的 `Date` 有静态 `now()`）。因报错硬、且替代路径齐备，优先级低 |
| 对 UI 库的影响 | 无。反而更好：动画时钟刻意选 **`getTimer()`** —— 单调、不会因系统时钟跳变而回退，已写进 `View.tick` 的注释 |
| 状态 | 已实测 |
| 证据落盘 | [`probes/clock/Clock.as`](probes/clock/Clock.as)（一次运行同时量了三条路径 + 单调性） |

---

### G11 —— ~~同一份源码**两次构建产出不同的 C**：内建类字段被写成**文件作用域拼法**，与手写内建体对不上~~ —— ❌ **不是缺口：那两次构建之间，编译器源码正被另一个进程改写**（2026-10-23 结案）

> **结论先说**：不是「生成器不确定」，而是**在别人的半成品树上测量**。判据是三条互相独立的证据，
> 其中两条是**当时的产物**（不是回忆）：① 失败构建发生在 `阶段二四七` 提交前 **24 分钟**；
> ② 同一个坏法在**同一天 9 秒前后、另一个程序**的产物里原样出现，且两者在 84 秒内**收敛**
> （20 → 1 → 0 条 C 错）；③ 冻结树上连续 5 次构建**逐字节同一份 C**。
> 一条命令复现全部三条：`node probes/g11-nondeterminism/run.cjs`。

| 项 | 内容 |
|---|---|
| 现象（登记时） | `probes/array-scope` 的构建**第一次失败、随后同源同命令又通过**。失败时 `clang` 报的错指向使用者从没写过的生成代码：`no member named '_time' in 'struct Date'`、`no member named '___restrict' in 'struct TextField'`、`no member named 'socket' in 'struct ServerSocketConnectEvent'`。**注（结案时更正）**：当时记为「20 个错」，实际是 **19 条真错 + clang 自己的 `fatal error: too many errors emitted` 哨兵**（`-ferror-limit` 默认 20）；把哨兵当错误、把「上限」当「文件的属性」都是当时的读数误差 |
| 机制（**两份生成 C 逐行对读**，结论保留） | 失败的一份：`struct Date { Date_vtable* vtable; double **time\_\_**; }`，props 表也跟着写 `offsetof(Date, **time\_\_**)` —— 名字本身**自洽**，坏在 `emit.ts` 里**手写内建体**用的是拼接时的字面量 `o->_time` / `o->___restrict` / `o->socket`。通过的一份：`double **_time;**`、`___restrict` 两边一致 |
| 原本的推断（**已推翻**） | 当时推断为「有一趟把保留名表逐个按文件作用域命名并登记的过程跑了，**污染了块作用域的命名缓存**」⇒ 生成不确定。**错的**：真实机制是**改名策略被改到一半**——文件作用域改用 `__` 后缀的那次改动，把**结构体字段**也带上了文件作用域路径，而手写内建体的字面量仍是块作用域拼法。上游最终提交的正是**拒绝**这个中间态：`721e12f` 提交信息写明「`cIdent` **刻意不动** —— 内置类方法体是手写 C 字符串、字段名逐字写死，放宽块作用域会让 struct 与自身方法体脱节」（`src/symbols.ts` 的 `C_RESERVED_SCOPE` 注释给了同型的反例，就是 `socket`）。⇒ **「缓存污染」这个机制不存在** |
| 结案判据 ①：时间线 | 失败的构建 **2026-10-23 04:00:19 +0800**（`probes/array-scope/cc.txt` 的 mtime，同一份坏 C 就在同一目录）；上游 `阶段二四七` 提交于 **04:24:34 +0800**；我复建的通过版 **05:11:26 +0800**。⇒ 失败那次夹在「改名机制正被改写、尚未提交」的 **24 分钟窗口**里 |
| 结案判据 ②：同一状态的另一份产物 | `temp/gapprobe/nc-bind2.c`（**04:00:10**，比我早 9 秒，由**上游会话自己的探针**产出）：`struct Date { double time__; }` + `offsetof(Date, time__)` 而手写体是 `o->_time` —— 与我那份**同型的坏法**，hazard 集逐项相同（`Date._time` / `TextField.___restrict` / `ServerSocketConnectEvent.socket`）。它的兄弟 `nc-bind3.c`（04:00:50）只剩 `socket` 一处、`nc-bind4.c`（04:01:34）**0 错**（并产出 exe）。⇒ 同一程序在 **84 秒**内 20 → 1 → 0 条错：**人在改**，不是「有时会拼错」。三份都留档在 [`probes/g11-nondeterminism/`](probes/g11-nondeterminism/)（`temp/` 会被清理） |
| 结案判据 ③：冻结树上确定性成立 | 同一 HEAD + 同一 **92 份输入的输入哈希**连续 **5 次**构建 ⇒ 产出**逐字节同一份 C**（3698965 B，`sha256/16 = f0ac0ff461e604bf`）。⇒ 生成结果是 **(输入, 编译器源码树) 的确定函数**。「两次构建不同」只能意味着**其中一个因子变了** |
| 判定 | **不是缺口，已结案**。它是**测量在并发改写的编译器树上进行**的可见后果，不是生成器缺陷 |
| 对 UI 库的影响与处置（**已更正**） | 旧处置「**先原样重跑一次构建**」**已废止**：它把「上游树是脏的」这个真因说成随机，还会把真缺陷当偶发吃掉。现在的处置：这批 C 错（`_time` / `___restrict` / `socket`，**指向你没写过的代码**）出现时，**先看编译器树**——`git -C as3compiler status --porcelain`；有**已跟踪文件被修改**就是可复现条件，等它提交或换干净的树再测。两个 runner 的重试循环已按此换成**树状态报告**（不再重试：重试只会把真缺陷伪装成偶发）。一条命令给结论：`node probes/g11-nondeterminism/run.cjs` |
| 残余风险（如实记） | 中间态本身是危险的：**只要把结构体字段也路由到 `sanitizeFileCIdent`**，`struct` 与手写体立刻脱节。这条现在有**双面守卫**：设计注释（`C_RESERVED_SCOPE` 上方，含 `socket` 反例）+ **拼写钉子** `unit: emit/CNameCollision`（16 条，`阶段二四七` 变异实测：`suffix→prefix` 示例仍绿而钉子红）+ `docs/zh-cn/c-naming.md` §8。⇒ 缺口关闭，风险**转为有钉子的设计约束** |
| 复现 / 钉子 | `node probes/g11-nondeterminism/run.cjs`：A 树状态（含 `src/` 内容哈希）· B 5 次构建同一哈希 + **`src/` 内容哈希在每一次构建的紧邻前后各采一次**（首尾各一次看不见「改完又还原」的窗口，见下）· C 拼写钉子（struct / props 表 / 手写体字面量三处一致）· D 三份历史产物 20→1→0 · E 与本次登记失败**同 hazard 集**的交叉核对。变异 [`mutation.cjs`](probes/g11-nondeterminism/mutation.cjs) **10/10** 全抓（6 组：改名元凶单令牌注入 / props 指向不存在的字段 / 一字面改动必须改哈希 / 翻掉期望值必须变红 / **测量期间源码“动过”必须报 INCONCLUSIVE 而不能是绿** / **某次构建撞上在飞的改动时必须归因给「源码动过」而不是「生成器不确定」**），全部 `finally` 还原 + 哈希核对 |
| 状态 | **已实测 · 2026-10-23 结案（非缺口）**；作为一道门持续看住（`tools/gates.cjs` 的 G11 determinism 门）。结案过程中顺带证实了一件本工作区成立的事实：**上游工作树随时可能被另一个会话改写**——我这次测量期间亲眼见到它从 clean 变成 4 个 `M`，随后那 4 个文件被提交成 `1ac26b4`（阶段二五零），之后又被下一轮改动弄脏（`examples/air-native` 下的删除与 `com.zip`）。因此那道门的有效性判据是「**测量期间 `src/` 内容哈希有没有变**」（而不是「树脏不脏」）：稳定但脏的树照样能测（PASS 会点名内容哈希），**测量期间真在动**才报 `[SKIP]`（exit 3），不假绿也不假红。两个分支都有落盘证据：干净树 **16/16 PASS**（`reviews/gates-all-8.txt`）、强制走 SKIP 分支的集成钉子（`reviews/gates-skip-path.txt`） |

---

### G12 —— ~~先分配**大字节缓冲**，随后任何**堆分配**会**挂起**~~ —— ❌ **不是缺口：见证程序自身写错了声明顺序**（2026-10-23 结案）

> **结论先说**：不是运行时缺陷，也不是平台边界。见证程序把 `aBuf` / `aFresh` / `bigBuf`
> 三个脚本作用域变量声明在 `stage.showWindow(...)` **之后**，而该调用**不返回**（把主线程
> 交给帧/消息循环）⇒ 初始化语句永不执行 ⇒ 引用类型停在 `NULL` ⇒ `aFresh.push(1)` 抛
> `TypeError #1009`，`setTimeout` 回调在重新注册自己之前就死了，帧循环继续跑。
> 完整证据与三组 A/B：[`reviews/probe-g12-2026-10-23.md`](reviews/probe-g12-2026-10-23.md)；
> 变体源码 [`probes/g12-ab/`](probes/g12-ab/)。

| 项 | 内容 |
|---|---|
| 现象（登记时） | 进程**还活着**、窗口事件循环还在跑（后续帧号不前进）、日志停在该语句上、不再有任何输出 |
| 现象（实测真相） | 进程**确实活着且帧循环正常**（插桩计时：14 秒 346 帧 ≈24 fps）；停的是 `tick` 定时器回调。**「帧号不前进」是 tick 自己打的，tick 一死它当然不动** —— 当时把它当成「帧循环停了」是错的 |
| 最小触发（真实） | 与 `ByteArray` 大小**无关**。`churn 8: aFresh.push(1)` 只是**第一次读**一个被声明在 `showWindow` 之后的脚本作用域引用变量 |
| 决定性 A/B ①（去掉所谓成因） | `probes/g12-ab/nobuf.as`：删掉 `bigBuf.length = 134400`，全程无大分配 ⇒ 症状**一字不差**（仍停在 `churn 8 enter`，插桩里 `GCT_BYTES >= 128 KB` 分配次数为 **0**） |
| 决定性 A/B ②（保住成因、只改声明顺序） | `probes/g12-ab/fixed.as`：三个容器移到 `showWindow` 之前，134400 大缓冲原封不动 ⇒ `step 8/9/10` 全过 → `DONE`，`PASS` |
| 决定性 A/B ③（拿到真因） | `probes/g12-ab/trycatch.as`：原顺序 + `try/catch` ⇒ `PUSH THREW: 1009` / `TICK THREW: 1009` |
| 当时那条「产生解释」 | 「`gc_in_heap()` 只做地址范围检查，134400 字节 `malloc` 落进 GC 段区间 ⇒ 标记切片走垃圾 `gc_header` 死循环」——**已被推翻**：free-list 全程没有死循环（最长连续只走 113 个节点就命中），`gc_alloc` 的大小分级与 `gc_seg_range` 二分查找都是正常的 |
| 为何会被误判成挂起（**工具缺陷，已修**） | 运行时的未捕获错误行为是 AIR 式的：往 `stderr` 打 `Uncaught exception: …` 然后**不终止进程**。`tools/repro-array-scope.cjs` 当时 `stdio: 'ignore'`，见证程序自己又丢弃 stdout ⇒ 两路输出全没 ⇒ 一个 `TypeError` 长成了「静默挂起」。**现已转发 `stderr` 并新增 `REPRODUCED (uncaught)` 判定**（反证：`reviews/repro-g12-uncaught-branch.txt`） |
| 判定 | **不是缺口**（既非实现缺陷也非平台边界）：同一份源码在 AIR 上也会在 `showWindow` 之后继续执行顶层语句，所以这是**我们的窗口后端「`showWindow` 不返回」这一已知平台事实的后果**，而见证程序踩了它。该平台事实本身见下方"不是缺口"表 |
| 复现 | `node tools/repro-array-scope.cjs`（`asaotui/` 下运行）—— 修正后的见证程序 **`NOT REPRODUCED`**，`reviews/repro-g12-2026-10-23c.txt` |
| 状态 | **2026-10-23 结案**：见证程序已修正（容器移到 `showWindow` 之前，头注释写入真实结论与"日志停 ≠ 进程挂"），`probes/g12-ab/` 留三组变体，`compiler-gaps.md` 本条改为"不是缺口"。**`as3compiler/` 零改动**，无需版本号与回归 |

---

### G13 —— `--air-app` 的类引用闭包**曾不展开**「先被**强制文件**发现的类」⇒ 其父类与被引用类被裁掉，构建报 `unknown superclass`（✅ **阶段二百四十九已修**）

> **状态变更（2026-10-23，同一工作树内由编译器侧完成）**：本缺口已**修复**——
> `src/reach.ts` 把两趟「强制文件」处理**移到排空循环之前**，且非类顶层代码那趟从
> `reachable.add(n)` 改成 `enqueue(n)`。**本工作区独立复核**（只读测量，未改编译器）:
>
> | 测量 | 修前 | 修后 |
> |---|---|---|
> | `node tools/reach-dump.cjs probes/reach-freefn/src p.Main` | kept **3/5**，edges 1 | kept **5/5**，edges 3 |
> | `ui-demo` 的 gallery，`--air-app` 默认面（**不带** `--all-sources`） | `unknown superclass 'Control' of 'asaot_ui_AvatarNode'` | **94/97 reachable，建→链→跑 EXIT 0**（`RESULT: PASS`） |
> | `ui-demo` 的 login，同上 | 同错 | **建→链→跑 EXIT 0**（8 项断言全过，`RESULT: PASS`） |
>
> 两个 runner 已**移除** `--all-sources`（改动见 `run-gallery.cjs` / `build-and-run.cjs` 的
> `REMOVED（阶段二百四十九）` 注释）。探针语义**反转成回归钉**：`probes/reach-freefn/run.cjs`
> 现在断言 **kept 5/5 且默认面能建能跑**，`mutation.cjs` 则**把修法的两半各自撤回一次**
> （M1 `enqueue→reachable.add`、M2 两趟挪回循环之后）来证明钉子有牙。
> ⇒ 下面保留的是**修前**的完整记录（现象/机制/影响半径），作为这条缺陷的档案；
> 其中「当前处置：附加 `--all-sources`」**已被取代**。
>
> 那次修复现已**提交**：`5b47fc1`（阶段二百四十九，v0.4.212 → v0.4.213），改动
> `src/reach.ts` + `test/unit/reach.ts`（`unit: reach/forced` 9 条）；复核用的 `src/reach.ts`
> 哈希为 `sha256[:16] = 4e855c84951f9ecb`（提交后不变）。若后来重新出现
> `unknown superclass '(\w+)' of ...` 且那个 `.as` 就在 `src/` 里 ⇒ **是闭包回归**，
> 去修闭包，**不要**用 `--all-sources` 盖过去。
>
> **编号更正**：同一阶段的复核文档一度写作「阶段二百五十」；按 `TODO.md` 末尾小节
> （上一阶段 = 二百四十八）统一归位为 **阶段二百四十九**，本文件内 3 处已同步。

| 项 | 内容 |
|---|---|
| 现象 | 本工作区的多页 demo 改用 `--air-app` 编译（用户 2026-10-23 指示：让 **AIR 描述符**当窗口属性的唯一真相源，含 `<requestedDisplayResolution>high</requestedDisplayResolution>` 的高分辨率）后，构建在 **codegen** 阶段停住：**`Codegen error at 11:5: unknown superclass 'Control' of 'asaot_ui_AvatarNode'`**，且只读了 **76/96** 个源文件 |
| 机制（**逐行实读 `src/reach.ts` + 探针实测，非推测**） | 闭包的 `while (queue.length > 0)` **排空循环在 609 行就结束了**；紧跟其后的两趟「**强制文件**」处理（612~637 行）——① 把强制文件声明的类 `enqueue()`（推进队列，但**再没人排空队列**）、② 走强制文件的**非类顶层代码**（自由函数/模块语句）并把命中的类 **`reachable.add(n)`**——都**只把类标进可达集，从不展开它**。⇒ 「**首次**由这两趟发现的类」会被**发射**，但它自己的引用（`extends`、字段/参数/局部类型、`new X()`）**永不入队**，于是它的父类与被引用类全被裁掉 |
| 为什么本项目**必然**踩中 | 本工作区的 kit 里，**每个控件都是靠小写工厂自由函数进入的**（`chip.as` → `ChipNode`、`avatar.as` → `AvatarNode`…）⇒ **所有 `*Node` 类都只在「强制文件那趟」被发现**，于是 ① 它们的共同父类 **`Control.as`**、② 它们构造器里 `Widgets.register("chip", new ChipWidget())` 注册的 **`kind/*Widget.as`**、③ 控件绘制用的 **`PaintKit.as`** 全被裁掉。这不是「定位写错」，而是**闭包形状与「工厂自由函数」这种普遍写法不兼容** |
| 最小复现（5 个文件） | [`probes/reach-freefn/`](probes/reach-freefn/)：`src/p/{Main,Fac,Leaf,Base,Helper}.as`。`Main` **刻意不提任何类型**（连 `var l:Leaf` 都没有，否则 Leaf 会走主循环而掩盖缺陷），只调 `Fac.as` 里的自由函数 `make()`；`Leaf extends Base` 且构造器 `new Helper()`。**闭包：kept 3/5，`p/Base.as` 与 `p/Helper.as` 被裁**（`node tools/reach-dump.cjs probes/reach-freefn/src p.Main`）；**构建：同一条命令报 `unknown superclass 'Base' of 'p_Leaf'`** |
| 逃生通道（**同源 A/B，一次跑两只臂**） | **`--all-sources`**（documented：恢复「整包编译」，即阶段一百二十四之前的面）**同一份源码、同一个描述符，构建+链接+运行全过**（`EXIT 0`，`ReachFreeFn rendered`）。⇒ 缺陷在**闭包剪枝**，不在源码。`node probes/reach-freefn/run.cjs` 一条命令同时断言「默认臂必须红 + `--all-sources` 臂必须绿」 |
| 与 AIR/`mxmlc` 的对照 | **`mxmlc` 没有这道剪枝**（它编整包），所以「闭包 ⊇ mxmlc 的闭包」这条 `src/reach.ts` 自己写下的**健全性承诺被违反**：这里得到的闭包**不是超集**，而是**漏集**。⇒ 按 AGENTS.md §1.5 判为**遗留欠账**（AIR 能跑对我们跑不出），不是平台边界 |
| 影响半径 | 任何「**用自由函数当工厂/入口**」的 AIR 应用都会踩：只要某个类的**唯一入口**是自由函数（本项目 kit 的全部控件、以及任何 `createXxx()` 风格代码），它的父类就可能在编译期被裁掉，报错信息还指向一个**作者从没写过的类名** |
| 对 UI 库的影响与当前处置 | **（修前）**`ui-demo` 的 demo 现在**一律 `--air-app` 编译**（启用 HiDPI），因此**一律附加 `--all-sources`** 绕开本缺口。⇒ **（现在）** G13 已修，两个 runner **不再附加** `--all-sources`：**默认面能建，才看得见回归**。（用户指令：不修改编译器源码；修复由编译器侧完成） |
| 状态 | **✅ 已修**（阶段二百四十九，2026-10-23）：默认闭包 5/5（最小复现）/ 94/97（gallery）；两 runner 去掉开关后实测 `RESULT: PASS`。**修前**证据：闭包 3/5 + 构建报错文案 + `--all-sources` A/B + 变异有牙（见 `probes/reach-freefn/mutation-2026-10-23.txt`） |
| 证据落盘 | [`reviews/probe-g13-reach-forced-file-2026-10-23.md`](reviews/probe-g13-reach-forced-file-2026-10-23.md)（修前登记）、[`reviews/probe-air-app-hidpi-2026-10-23.md`](reviews/probe-air-app-hidpi-2026-10-23.md)（改用 `--air-app` 的全程与复核）、探针 [`probes/reach-freefn/`](probes/reach-freefn/)（`run.cjs` 回归钉 + `mutation.cjs` 双变异）、闭包转储工具 [`tools/reach-dump.cjs`](tools/reach-dump.cjs)；已在 `tools/gates.cjs` 作为一道门（`G13 air-app reach`）持续看住 |

---

### G14 —— `Array` 落进 `Object` 槽**不装箱**（Number/String/Boolean 都装）：`is Array` 恒假、`as Array` 得 null、`.length` 得 undefined、**`is <userClass>` 直接 SIGSEGV**（✅ **阶段二百五十三已修**）

> **一句话**：AS3 里 `Number`/`String`/`Boolean`/`Array` 都可以是一个 `Object` 变量里的值。我们的 AOT 把**前三个装箱**（`as_number_new`/`as_string_new`/`as_boolean_new`），却把 **`Array` 原样裸指针 cast 成 `Object*`**（`(Object*)(as_array_make(...))`）。于是凡是要问「这个值是什么」的操作，在 Array 上全错——最重的一条是 **`as_is(<数组指针>, &SomeClass_vt)` 把数组头第一个字当成 vtable 去走，进程 `0xC0000005`**。
>
> **两条臂都是实测**：同一份 **26** 条用例，我们的 AOT（**每条一个进程**，因为其中几条会崩）与真 AIR 51.4.1（`mxmlc`→`adl`）。
> 一条命令：`node probes/obj-array-identity/run.cjs`；变异 `mutation.cjs` **4/4**。
>
> **✅ 已修（阶段二百五十三，v0.4.217）**。修法**不是**把 Array 装箱（那会牵动 `Object*` 与
> `as_array*` 的全部既存隐式转换），而是**让 `Object` 接收者走 `*` 接收者早已走通的那条运行时通路**：
> ① 判定 —— `is Array` / `as Array` / `.constructor` 改发 `as_obj_is_array` / `as_obj_as_array` /
> `as_obj_class_of`（按 GC 堆种类分派，与 tag-6 的 `as_v_is_array` 同口径）；② 调用 —— `Object` 接收者的
> 成员调用**一律** `as_dyn_call`，运行时按堆种类走 `as_arr_call` / `as_vec_call_hook` / vtable，
> **不再**把数组头当 vtable 走；③ 读写删 —— `as_dyn_get` / `as_dyn_del` / `for each` 走
> `as_array_key_get` / `as_dyn_del` / `as_obj_to_value`；④ **两条不变量**兜住「野读」这一类：
> `as_is` / `as_iface_lookup` 先过 `as_has_vtable`（**白名单**：只有真带 vtable 的堆种类才读首字），
> `as_v_is_inst` 不再放行 tag 6 去 `as_is`。
> **验收**：26 格矩阵 0 偏离 0 崩溃；**扩展矩阵 59 例 / 55 行与真 AIR 51.4.1 逐字相同**（`temp/g14/ab.cjs`）；
> 新增示例 `examples/object-array-identity.as`（79 条断言，期望值全部是 adl 实测）+ 单元钉子
> `unit: object/array-identity`（23 条源级/发射级），**变异 8/8 被抓**、源码 sha256 逐字节还原。
> 顺带补齐同一族的其余面：`Dictionary`/`Vector` 也没有 vtable，`Object` 自有的四个方法
> （`toString`/`hasOwnProperty`/`propertyIsEnumerable`/`valueOf`）现在由 `as_dyn_object_builtin`
> **按堆种类**回答（record `[object Object]`、Dictionary `[object Dictionary]`、Vector 用 `join(",")`），
> `as_obj_to_str`/`as_obj_default_str` 也认得这两类——此前 `var o:Object = new Dictionary(); o.toString()`
> 同样是 SIGSEGV。**UI 库（style 层）当时那两处规避已经回退**：G14 一死，为它而做的
> `fromAny`/`fromArray` 形参拆分就没有理由了，已按实测合并（见下表「对 UI 库的影响」行）；
> G9 裁过的『*』读绑定**仍然保留**（那不是躲缺陷，是省一次装箱的正确默认，理由独立于 G14）。
> 修复本身只在编译器侧。

| 项 | 内容 |
|---|---|
| 判定 | **遗留欠账**（AIR 能做对而我们做不出，且不是平台边界——AIR **26/26** 与 AS3 规则逐条一致）。按 AGENTS.md §1.5 属「错的是我们」那一半。**（登记时的判定；已按此立项，阶段二百五十三修完）** |
| AIR 参考臂（**先验证参考本身**） | 期望值**手写**在 `probes/obj-array-identity/expect.json` 的 `truth`（按 AS3 语言规则），AIR 臂**26 条全部相符** ⇒ 「以 AIR 为准」这句话本身是被测过的，不是口号 |
| 现象（**生成 C 逐行实读**，非推测） | `var o:Object = [1,2,3];` 落成 `o = (Object*)(as_array_make(...))` —— **裸数组指针**。于是：① `o is Array` 被**常量折成 `false`**（`as_str_from_bool(false)`）；② `o is Marker` 落成 `as_is(o, &Marker_vt)`；③ `o as Array` 落成 `as_v_obj_val(...)`（Array 的 tag 不是 4 ⇒ **NULL**）；④ `o.length` 走 `as_dyn_get` ⇒ **`undefined`**；⑤ `typeof o` 却是正确的 `"object"` |
| 崩溃的真因 | `as_is(obj, target_vt)` 里读 `((as_object_header*)obj)->vtable` 再沿 `super` 走。运行时**自己知道**这个危险，注释写着「an Array/Vector/Dictionary 的第一个字是数据指针或 mark 回调，读它本身就是崩溃」——但那个守卫只挡 `target_vt == NULL`；`target_vt` 非空时照读 ⇒ 崩溃。`*` 槽也躲不过：`as_v_is_inst(v, vt)` 对 `tag == 6`（Array）**明确放行**去调 `as_is` |
| 影响半径（26 格矩阵，**8 条偏离**） | `Object` 槽：`is Array` **假** / `is <userClass>` **崩** / `as Array` NULL / `.length` undefined；`*` 槽：`is Array` **对**、`is <userClass>` **崩**；`Array` 直声明：`is Array` 对、`is <userClass>` **对**（不崩）；`Number`/`String`/`Boolean` 进 `Object` 槽：**全对**（`is <userClass>` 回 false 不崩；`is Number/String/Boolean` 也对）；真类实例：全对。⇒ 缺口**专属于 Array**，不是「Object 槽普遍丢身份」。**决定性格子 26**：把守卫改成「数组检查在前」**也没用**（`is Array` 照样折成 false，随后 `is Marker` 照样崩）⇒ **修复只能在调用点做**，不能在 `fromAny(o:Object)` 内部做 |
| 对 UI 库的影响 ①（**登记时**的判定） | 当时判「`Size`/`LengthEdges`/`Edges`/`Corners`/`Fill` 的 `fromAny`/`fromArray` 拆分**不能合并**」：`fromAny` 里第一句就是 `o is Length` / `o is Fill`（**用户类**），一旦有 Array 进来就 **SIGSEGV**。⇒ 拆分是**当时的安全要求**（不是省事的临时手段）。**这条判定只在 G14 存活期间成立**，见下一行 |
| 对 UI 库的影响 ②（2026-10-23 当日：**拆分已回退，`fromAny` 全能化**） | G14 修掉后，拆分的前提消失，实测两 runtime 后**合并**：① `Size/Edges/Corners/LengthEdges/Fill.fromAny` 自己 `if (o is Array) return fromX(o as Array);` 分派（**`fromArray` 保留**为显式入口——渐变那条路要它的 `Array` 形参，将来落地时 `.length` 才安全）；② `StyleRefinement.from` 里 6 处 `o.x is Array ? fromX.fromArray(...) : fromX.fromAny(...)` 全部收成 `fromX.fromAny(...)`（`size`/`size` 两组 + `padding`/`borderWidths`/`border`/`margin`/`inset`/`background`/`cornerRadii`），调用点不再知道形参形状；③ `Fill.fromAny` 里那句**曾被折成 `if (false)` 的死守卫**重新变成活代码（不是「加回保护」，是它现在真的会执行）；④ 10 处 `*` 读绑定的**理由注释**重写（G9/G14 均已修，`*` 作为「省一次装箱」的正确默认保留）。**证据**：`probes/style-fromany/`（19 格，AOT 与真 AIR 51.4.1 **逐字一致**，含 `is Array` 进 `Object` 形参这一机制格；变异 **4/4**，源码 sha256 逐字节还原）；库内 End-to-end 钉子 `ui-demo/CheckUi.as` §8（33 格）+ `ui-demo/mutation-checkui-array-bg.cjs` **2/2** |
| 与 G9 的关系 | 两个**不同**的缺陷，别混：G9 = `Boolean(<Object 槽>)` 读错（**已修**，阶段二百四十八，且只影响 `Boolean`）；G14 = `Object` 槽对 **Array 完全不装箱**（**已修**，阶段二百五十三，影响 `is`/`as`/动态属性，修前会崩）。G9 的修复（`Boolean` 分支加 `as_obj_to_value`）**治不了** G14——因为 Array 压根没被装箱，没有箱子可解；两条各自立项、各自修 |
| 状态 | **已实测 · ✅ 已修（阶段二百五十三，v0.4.217）**（登记 2026-10-23；见本条顶部修复记录）。作为一道门持续看住（`tools/gates.cjs` 第 9 道）：偏离集**恰好等于**登记集才绿；**新增**偏离、**消失**的偏离、**少跑**的用例都会红。消失时它会说「可能是真修了，去更新登记与期待值」——不假绿；**这条机制本次当场响了一次**（08:30 复测 ⇒ 偏离集变空） |
| 复现 / 钉子 | **三件**：① 26 格矩阵 `node probes/obj-array-identity/run.cjs` · 变异 `mutation.cjs` **4/4**（翻一条 AS3 规则 / 删一条已登记偏离 / 造一条不存在的偏离 / 砍掉后半段用例）；② **最小复现包**（供转交编译器侧）`node probes/g14-minimal/run.cjs` —— 13 行程序、两 runtime 并排，exit 0 = 复现成功、exit 1 = 已被修（并列出要更新的三处登记）、exit 2 = harness 失败或**参考臂自身与 AS3 规则不符**（此时拒绝下结论）；③ **修复后的能力面**（防「修了但没真解锁」）`node probes/style-fromany/run.cjs` —— 19 格问的是**库真正依赖的那个用法**（`Array` 进 `Object` 形参后 `is Array`），AOT 与真 AIR 逐字一致；变异 `mutation.cjs` **4/4**，全部 `finally` 还原并 sha256 逐字节核对 |
| 库内钉子 | `ui-demo/CheckUi.as` **§8**（5 条断言：数组背景**不崩**且无填充、`Fill.fromAny(Array)` **直接**调用也无填充、标量背景仍是实色、兄弟字段不被吞、`Fill.fromAny(标量)` 仍实色）；变异 `ui-demo/mutation-checkui-array-bg.cjs` **2/2** —— ① 把 `Fill.fromAny` 的数组分支改成返回 `solid(0x000000)` ⇒ 两条数组断言**按名**报红（**注意**：这条变异在 2026-10-23 之前是「改回调用点无分流 ⇒ 当场 `exit 3221225477` 崩溃」，G14 修好后崩溃已经不可能，故判据从**退出码**升级为**断言名**——否则它就成了假钉子）；② 把 `Fill.fromAny` 改成恒不实色 ⇒ 标量断言当场报错（证明它不是同义反复） |
| 证据落盘 | [`reviews/probe-g14-object-slot-array-identity-2026-10-23.md`](reviews/probe-g14-object-slot-array-identity-2026-10-23.md) · 转交材料 [`reviews/handoff-g14-to-compiler-2026-10-23.md`](reviews/handoff-g14-to-compiler-2026-10-23.md) · 探针 [`probes/obj-array-identity/`](probes/obj-array-identity/)（`Cases.as` 单一用例源、两驱动、两臂原始输出）与 [`probes/g14-minimal/`](probes/g14-minimal/) |

> **历史：当初的定位与转交材料**（阶段二百五十三已按此修掉，保留以便回溯）—— 完整转交材料见
> [`reviews/handoff-g14-to-compiler-2026-10-23.md`](reviews/handoff-g14-to-compiler-2026-10-23.md)：
>
> ① **静默假**：`src/emit.ts:32576` 的 `x is Array` 分支只给 `any` 槽发了正确的运行时测试（`as_v_is_array`），`Object` 槽直接落到 `return 'false'`——而**紧接其后的 `is Class`(`:32591`) 与 `is Vector.<T>`(`:32624`) 都有 `o.type.kind === 'object'` 分支**，形状相同（`as_v_obj((void*)(code))` 打箱后再问）；同文件 `is Object`(`:32561`) 还留着长注释说「这里曾经把静态已知的 scalar/array 折成 false，是错的」。⇒ 看起来是**同一类错误的漏网实例**。
> ② **崩溃**：`src/runtime.ts:1178` 的 `as_is` 注释就写着「Array/Vector/Dictionary 的第一个字是数据指针或 mark 回调，读它本身就是崩溃」，但那个守卫只挡了 `target_vt == NULL`；`is <用户类>`（`target_vt` 非空）是第二条路径。运行时**已有可用判据**：`gc_in_heap()`（`:2038` 正是这么区分 Class 值与真实例的）+ GC header 的 `GCT_*` 类型标记。
> ③ `*` 槽也崩：`src/runtime.ts:2026` 的 `as_v_is_inst` 对 `tag == 6` 放行去调 `as_is`。
> ④ 「不装箱」的明文在 `src/runtime.ts:3432`（`case 4: case 6: return v.ptr;`）⇒ `Object*` 与 `as_array*` 在 C 层**同型**。两条修法路线：**(A)** 让判定认得「裸容器指针」（改 ②③，① 顺势好）；**(B)** 让 Array 也装箱（与 `Object*` 的全部既存隐式转换都相关，面更大）。我们**不替他们选**（不了解其表示/性能约束），只报事实：`is Number/String/Boolean` 在 `Object` 槽上**今天是对的**，修法别弄坏它。
> 修完 `run.cjs` 的偏离集会变空 ⇒ 转成 `GAP-CHANGED` 叫我们更新登记（这条设计是故意的）。

---

### G15 —— `getQualifiedClassName(new Dictionary())` 返回 `"Object"`（AIR：`"flash.utils::Dictionary"`）

> 阶段二百五十三修 G14 时**顺带量到**的相邻缺口，**不是** G14 的衍生：`getQualifiedClassName` 不走
> 方法派发，与「Object 槽装 Array」无关。**已确认是既有缺陷**：同一程序在阶段二五二（`a035645`，
> G14 修复前的干净工作树）跑出同样的 `"Object"`。⇒ 单列，不夹带进 G14 的提交。

| 项 | 内容 |
|---|---|
| 现象 | `var d:Object = new Dictionary(); getQualifiedClassName(d)` ⇒ 我们 `"Object"`，AIR `"flash.utils::Dictionary"` |
| 同批对照（**都对**） | `[1]` ⇒ `"Array"`；`new Vector.<int>()` ⇒ `"__AS3__.vec::Vector.<int>"`；`{}` ⇒ `"Object"`（AIR 同） |
| 判定 | **遗留欠账**（AIR 能做对）。影响面：诊断/序列化里按『qcn』分流的代码会把这个 Dictionary 当普通 record |
| 机制（**已定位，未改**） | `as_obj_class_of`（阶段二百五十三新增）对 `dk==1`（Dictionary）返回 `null`，`getQualifiedClassName` 于是退到默认 `"Object"`；Dictionary 没有 vtable，`as_v_class_of` 那条路也拿不到类名 |
| 修法方向 | 与 `as_obj_is_array` 同型：给「无 vtable 的堆种类」一个按种类回答类名的入口（Dictionary 直接 `flash.utils::Dictionary`，另需覆盖 `ByteArray`/`String` 等），并在 `as_obj_class_of` 里接上 |
| 状态 | **已实测 · 未修** |
| 证据落盘 | `temp/g14/DictAot.as`（AOT 14 行）· `temp/g14/DictAir.as` + `temp/g14/dict-air.txt`（AIR 原始输出）· 驱动 `temp/g14/air-run.cjs` |
| 备注 | 同一批里 **13/14 行已与 AIR 逐字一致**，唯一不一致的就是本行 ⇒ 这张小矩阵可以当本条的验收网 |

---

### G16 —— 三元 `cond ? null : X` 条件为假时**丢值**：对象→`null`、数值→`0`、布尔→`false`（仅 **String** 免疫）—— ✅ **已修（阶段二百六十六，v0.4.230）**

> 量这个方法的位置是一次库内小修：`ImageWidget` 里 `o == null ? null : Bitmap(o)` 每帧都重建 Bitmap、从不 fit。
> 我原以为是自己的 `arrange` 写漏了，**最小化到 17 格才看清是三元运算符本身**。它**不止影响 UI 库**：
> 任何 AS3 源码里 `cond ? null : <非 String 表达式>` 在条件为假时都丢值，且**数值/布尔是静默变成 `0`/`false`**
> ——比 `null` 更难发现。按 AGENTS.md §1.5 这属**遗留欠账**（AIR 全对），且是**通用语义缺陷**，不是 UI 特例。

| 项 | 内容 |
|---|---|
| 现象 | `x == null ? null : Bitmap(x)`（`x` 是活对象，条件为假）⇒ 我们返 **`null`**；AIR 返该 Bitmap |
| 触发面（**精确形状**） | **THEN 槽是字面 `null`**，ELSE 槽是**任何非 String** 的表达式，条件为假 ⇒ 结果被折叠成该结果类型的**零值** |
| 实测矩阵（17 格 × 双 runtime） | AOT **12 格偏离**（1,3,4,5,7,8,9,10,14,15,16,17）；AIR **17/17** 与 `expect.json` 的手算逐条一致 ⇒ 参考被检验而非假设。格 11/12/13 = 控制组（全对） |
| 结果类型分档（实测） | 对象型 → `null`（9 格：`Bitmap`/`Object`/属性读/数组元素/`bitmapData`/`{}` 槽读出/函数调用）；**`Number` → `0`**（格 15，期待 42）；**`Boolean` → `false`**（格 16，期待 `true`）；**`int` → `0`**（格 17，期待 7）；**`String` 免疫**（格 11 → `hi` ✓） |
| 根因（**已定位到两行**） | ① `src/emit.ts:28915-28937` `unifyType`（三元的结果类型）：`a` = **THEN 分支**的类型。`a.kind='null'` 与 `b.kind='object'/'int'/'bool'` 时：同 kind ✗、string 规则（`:28920`）✗、`any` 规则（`:28921`）✗、numeric 集合（`:28932`）**不含 `'null'`** ✗ ⇒ 落到 `:28936` 的 `return a; // fallback: keep the then-branch type` ⇒ **整个三元的静态类型被定成 `null`**。② `src/emit.ts` 的 `convert`：静态类型是 `null` 的表达式被当成「它**就是** null 值」直接发射成常量 —— `:33985-33997`（`number`→`0.0`、`int/uint/int64/uint64`→`0`、`bool`→`false`、`string`/`object`/引用族→`NULL`）+ `:34057`（`object` 槽 → `NULL`）⇒ **运行期真的会跑的那一支被整段丢掉** |
| 模型可预测性（自检） | 上面两行**精确预测了全部 12 格偏离与 5 格通过**，包括「String 免疫」「`then` 不是 null 就正常」「`x==null ? Bitmap(x) : null` 正常」三件反直觉现象 ⇒ 不是「碰巧」，是机制 |
| 为什么 String 免疫 | `unifyType:28920` 的 `if (a.kind === 'string' \|\| b.kind === 'string') return { kind: 'string' }` 在 fallback **之前**命中；引用/数值/布尔族没有这条规则 |
| 为什么格 12（`x == null ? 0 : 42`）正常 | 两侧都是 `int` ⇒ `:28916` 的 `a.kind === b.kind` 命中，根本没走到 fallback（它**不是** null 字面量用例，是「同一形状但不含 null」的对照） |
| 为什么格 2（`x == null ? Bitmap(x) : null`）正常 | `a` = object ⇒ fallback 返回 **object** ⇒ 类型对；null 侧转成 `NULL` 本来就对。⇒ 说明**故障与「null 是哪一支」强相关**，而不是「三元遇 null 就坏」 |
| 影响半径 | **不限 UI 库**：任何用户的 `cond ? null : <非 String>` 都丢值；对象型见 `null` 至少还会**崩**在 `#1009`，而**数值/布尔是静默 0/false**（最危险的一档：算出来的数悄悄变 0） |
| 对 UI 库的影响 | 全库审计命中 **1 处**：`kit/asaot/ui/kind/ImageWidget.as` 的 `bitmapOf(o)` ⇒ 已绕行 |
| 绕行（库内，G16 期间） | `if (o == null) return null;\n return Bitmap(o);`（**if/return 形式**，实测两臂都对——格 13 是同形对照）；注释指向本条 + `probes/g16-ternary-null/` |
| 修法方向（**不替他们选实现，只报事实**） | 首选 `unifyType` 补一条族规则：一侧 `null`、另一侧是**引用/数值/布尔**族 ⇒ 返回**另一侧**的类型（与 `:28920` 的 string 规则同型）。可复用的邻居：`:29005` 的 `fam()` 已把 kind 分成 `num/bool/str/null/ref`，同一个分类思想。**只改 `convert` 不够**：那只能保住值，三元的**静态类型**仍然错，后续 `is`/`as`/成员访问/参数类型仍会按 `null` 处理 |
| 状态 | ✅ **已修（阶段二百六十六，v0.4.230）**：`src/emit.ts` 的 `unifyType` 在 `any` 规则**之前**补了 null 家族规则（`void` 侧返对侧；数值/布尔/`\*` 侧装箱成 `any`；指针型对侧保持具体类型），探针 20 格双 runtime **20/20**、`G16_KNOWN` 已清空（任何偏离都算回归）。库内 if/else 绕行**保留**（两种写法都对，实测同值） |
| 修后验收 | 探针 **20/20**（新增 case 18-20 = `x != null ? null : 42/true/7`，结果类型 `*` 保 null）；`mutation.cjs` **4/4**；AIR 参照 A/B（`as3compiler/temp/g16g19g20/ab-g16.cjs`）**27/27 与 adl 51.4.1 逐字节相同**；`examples/ternary-null.as` 27 断言；`unit: ternary/null-join` 13 条 |
| **库侧回退（2026-10-24）** | 修好之后「绕行」只剩历史意义，逐处复核后：**4 处换回三元**——`ImageWidget.bitmapOf`（`return o == null ? null : Bitmap(o);`）、`table` 的单元格取值、`breadcrumb` / `pagination` 的 `n.style = n.style == null ? dirRef : n.style.withPatch(dirRef);`。**3 处选项守卫保留**（`combo` / `datePicker` / `virtualList` 的 `if (opts.x != null) n.x = …`）：它不是绕行，是「作者给了值才覆盖默认」的最短写法，注释已从「G16 是活缺陷」改写成「这个形状曾中招、已修、钉在哪」。证据：`probes/g16-ternary-null` 20 格双 runtime 全绿且偏离集为空；同一份库代码过 41 页 tour + 8 道控件探针 |
| 证据落盘 / 复现 | [`probes/g16-ternary-null/`](probes/g16-ternary-null/)：`node run.cjs`（一命令两臂，exit 0=一致 / 1=不一致 / 2=构建错）；`NullCases.as` 17 格单一用例源；`expect.json` 手算规则（含逐格推导）；变异 `mutation.cjs` **4/4**（① 把格 1 改成 if/return 绕行形 ⇒ 该格必须**不再**报 NULL；② 改 `expect.json` 声称格 1 是 `NULL` ⇒ runner 必须报「参考与规则不符」；③ 把**能用的**格 6 改坏 ⇒ 该格必须**加入**失败集；④ 让格 3 两分支都返 null ⇒ 实测 **AIR 臂中途死掉**，runner 必须报「AIR 臂只写了 2/14 行」——这条顺带证明**崩溃检测也有牙**），全部 `finally` 还原 + sha256 逐字节核对 |

### G17 —— Windows 上**生成的 C 语法错**：`as_job_dir_push` 的 Win32 分支把 C 字符常量写坏 —— ✅ **已修（上游，2026-10-24）**

| 项 | 内容 |
|---|---|
| **判定** | **构建/工具链缺陷**（AIR 无对应物，但对**本机 Windows 构建**是硬阻塞，属「增强/工具链」类） |
| **症状** | 任何**走到 `File` 目录列举**的程序（两个窗口 demo 都用到）在 Windows 上 clang 报 `missing terminating ' character`——即**生成的 `.c` 本身不是合法 C**。macOS/Linux 不进该分支，所以上游 CI（arm64 macOS）看不见 |
| **根因** | `src/runtime.ts` 的 `RUNTIME_PREAMBLE` 是 **TS 模板字符串**，里面的 `'\\'` 经 TS 转义后交给 C 的是 **`'\'`**（单反斜杠 + 单引号）⇒ 未终止的字符常量。`'\0'` 同理在转义层被吃掉 |
| **本地改法** | 3 处加倍：TS 源写 `'\\\\'`（C 得 `'\\'`）、`'\\0'`（C 得 `'\0'`）；`git -C as3compiler diff src/runtime.ts` 可逐字核对 |
| **证据** | 本工作区 `ui-demo/build-air.cjs` 与 `probes/widgets/overlay` 的窗口臂在本机全链路可建可跑；回退该补丁即回到 clang 语法错 |
| **状态** | ✅ **已修（上游，2026-10-24）**：本地补丁已从工作树撤除；`node tools/compiler-fingerprint.cjs` 在 HEAD `480b81c` 报 **`0 files`（CLEAN）** |

### G18 —— 非 Cocoa 后端的**应用菜单钩子未定义** —— ✅ **已修（上游，2026-10-24）**

| 项 | 内容 |
|---|---|
| **判定** | **后端缺口占位**（`sk_menu_supported()` 返回 0 是刻意的，但两个钩子--**帧循环上的 `sk_menu_ensure()`** 与 **事件循环里的 `sk_menu_flush()`**--是无条件调用的） |
| **症状** | Windows clang 链接 `window_glue.cc` 报未定义符号；**任何**窗口程序都链不上（与 P1 是两道独立的闸） |
| **根因** | `vendor/window_glue.cc` 的 `#else`（非 Cocoa）分支只定义了 `sk_menu_supported` / `sk_menu_install_app` / `sk_menu_install_dock`，漏了两个无参钩子（Cocoa 分支有，第 2967/2978 行） |
| **本地改法** | 在 `sk_menu_supported` 前补两个显式空桩（带注释说明为何是 no-op） |
| **证据** | `git -C as3compiler diff vendor/window_glue.cc`；调用点：第 807 行（帧）与第 1263 行（事件循环） |
| **状态** | ✅ **已修（上游，2026-10-24）**：同上，工作树 CLEAN；本机窗口程序仍可全链路构建（`ui-demo/build-air.cjs`、八道窗口门全绿） |

> **这两条的来历值得留着**：2026-10-23 本工作区为了让 Windows 上能构建窗口程序，在编译器树里
> 打了两个补丁，并如实披露「`asaotui` 不动 `as3compiler/` 一行」这句话**当时不成立**。2026-10-24
> 上游并发会话把两条都修好并提交，本地补丁随即撤除，`node tools/compiler-fingerprint.cjs` 在
> HEAD `480b81c` 报 `0 files`——**这句话现在重新成立（零个文件）**。
> 修之前本机无法构建任何窗口程序（浮层与六页画廊的验收全都跑不了），所以这不是排版洁癖。

---

### G19 —— `Graphics.drawRoundRect` **静默丢弃两个椭圆半径**，只画直角矩形（AIR 画圆角）—— ✅ **已修（阶段二百六十七，v0.4.231）**

| 项 | 内容 |
|---|---|
| **判定** | **遗留缺陷**（AIR 能跑对我们跑不对，符合 AGENTS.md §1.5 的硬判据）——而且是**静默**的：不报错、不提示后端不支持，圆角就这么消失 |
| **症状** | 任何带 `cornerRadii` 的样式（`asaot.ui` 的按钮、卡片、对话框面板、输入框……**几乎每一个控件**）在 AOT 产出的原生窗口里都是**直角**；同一份 `.as` 用 `mxmlc`+`adl` 跑出来是圆角。探针侧的具体表现：`probes/widgets/motion` 把 `cornerRadii` 从 0 动画到 12，帧缓冲里 `(20,20)` 全程是 `#3366cc`（方角），而样式侧 `resolved.cornerRadii.topLeft` 确实是 `12` |
| **根因** | 生成的内建方法是个**桩**（`as3compiler/src/emit.ts:18186`）：`void Graphics_drawRoundRect(void* _this, double x, double y, double w, double h, double ew, double eh) { (void)ew; (void)eh; Graphics_drawRect(_this, x, y, w, h); }` |
| **为何是「静默」而不是「未支持」** | 相邻的 `drawCircle`/`drawEllipse` 都走 `as_skia_path_add_*`（真几何），只有圆角矩形是直角回退；调用方（我们的 `PaintKit`）**无从得知**，它按 AIR 语义传了半径 |
| **证据** | ① 代码：上一行 `drawRect` 用 `as_skia_path_add_rect`、下一行 `drawEllipse` 用 `as_skia_path_add_oval`，本该有 `as_skia_path_add_round_rect` 的位置是空的；② 实测：`probes/widgets/motion`（`(20,20)` 恒为 `#3366cc`，半径 0→12 像素无变化），`motion.samples.txt` 的 `rest radius=0` / `final radius=12` 与像素对照即为反证 |
| **本地怎么办** | **不改编译器**（本工作区边界）。库侧只做两件事：① 本文件登记；② 探针把这件事**钉成可见事实**——`probes/widgets/motion` 的 `(20,20)` 期望值写 `#3366cc` 并注明「若此像素变白说明 G19 已修」，于是上游修好那天这道门会**当场变红**并指出该改期望值，而不是让圆角静默复活 |
| **影响面** | 纯视觉。布局、命中、事件均不受影响（圆角从不参与 flexbox 与拾取）。若将来要做像素级 AIR 对齐，这是第一优先 |
| 状态 | ✅ **已修（阶段二百六十七，v0.4.231）**：`Graphics_drawRoundRect` 换成真实现（NaN 契约 / 负宽高镜像 / 半径=椭圆宽高的一半 / 各自夹到半个盒子 / 0 尺寸走直角）；`ellipseHeight` 默认值由 `0` 改为 `NaN`；Skia seam 新增 `sk_path_add_rrect`（真身与 no-op 桩两支都在）。**A/B：`probes/g19-roundrect/` 292 行逐字节相同 / 27 行在 AA 容差内 / 0 行分歧 / 40 行已登记**，另有解析椭圆自检 |
| 修后唯一偏差 | **负半径**：AIR 对它自己的 cubic 自交会把墨溢出盒子 1~2 px（e.g. `ew=eh=-8` 在 40×40 上首行 span `8,10,51,49`，即 −2..41），几何上不合理；我们夹到 0（直角）。行级对照记为 `known`，不参与 PASS 判定也**不被静默忽略** |
| 连带更新 | `probes/widgets/motion` 的 `(20,20)` 期望像素由 `#3366cc`（直角）改为 `#ffffff`（半径 12 的圆角已被切掉、露出根背景）—— 这正是该探针当初钉住这个像素的目的：修好那天**当场变红**并指出该改哪里。现 `23 checks, 0 failures` |
| **库侧回退（2026-10-24）** | **无需回退任何库代码**：`asaot.ui` 从不绕开 `drawRoundRect`（`PaintKit.drawBox/drawBoxFor` 一直把 `r * 2` 传给引擎），所以本缺口从未在库内留下绕行。唯一随修复改动的是**探针**：motion 的期望像素（上一条已改）与 `Main.as` 里一句「drawRoundRect ignores it, so there is no pixel to read」的陈旧注释——那句在修好后是**自相矛盾**的（同一个文件下方断言的就是「圆角把角落切成了背景」），已于 2026-10-24 改写 |

---

### G20 —— `TextField.setTextFormat()` **追加** run 而不替换范围 ⇒ 重画 N 次就把字符串画 N 份 —— ✅ **已修（阶段二百六十八，v0.4.232）**

| 项 | 内容 |
|---|---|
| **判定** | **遗留缺陷**（AIR 上 `setTextFormat` 替换目标范围，我们追加）——而且**不用改任何几何断言就能看到**：`textWidth` 自己就跟着重画次数线性长 |
| **症状** | 输入框里敲 `1111`，字宽是 **28.88**；失焦再聚焦、或任何一次重绘之后变成 **56.73**（两倍），再重绘变 84（三倍）；屏幕上字形挤成一串往外长，用户报的是「输入过的字被复制一遍」。症状与字体无关，可稳定复现（`probes/widgets/typing` 变异 M3） |
| **根因** | 生成的内建方法只**追加**：`as3compiler/src/emit.ts:20417` 的 `TextField_setTextFormat` 往 `tf->_runs` 追一条、`_runs_gen++`，**不按 beginIndex/endIndex 裁剪旧 run**（`TextField_set_text` 则会 `_runs_gen++; _runs = NULL`，所以重赋 `.text` 能清掉累积）。排版侧 `vendor/skia_text_glue.cc:495` 的 `sk_textlayout_new_runs` 对**每条 run** 都 `pushStyle/addText/pop`，于是模型里的同一个字符串被 `addText` N 遍 |
| **为何很难自己发现** | 单次调用是对的（第一次 `setTextFormat` 后宽度正常），**只在多次重绘后**才暴露；而用 `dispatchEvent(new Event(Event.CHANGE))` 直接改模型的探针（早期 `probes/widgets/interact` 相位 E）根本不经过这条路径，于是**同时盖住了两个缺陷**（本缺口 + 缺口 20 的 ghost），直到用真实文本管线（`Stage.dispatchText`）写 `probes/widgets/typing` 才看见 |
| **证据** | ① 代码：`emit.ts:20417`（只追加）+ `skia_text_glue.cc:495`（每 run 一遍字节）；② 实测：`probes/widgets/typing` 变异 M3（把 `setTextFormat` 放回 `paint`）⇒ `blurred: textWidth is 56.7265625 for '1111', a fresh field measures 28.8828125 (runs accumulated)`、`the glyphs run to x=84, past one copy's 57.8828125`；原样运行时真实字段与现场新建的干净字段逐字相等（`28.8828125`） |
| **本地怎么办（G20 期间）** | **不改编译器**（本工作区边界）。库侧规避很干净：**单格式字段一律不调 `setTextFormat`**——`defaultTextFormat`（新建字段时生效）+ `textColor` 就够，`paint` 里**不碰 run**。只有真要做「一行多种格式」时才需要它，那时必须先在上游修掉本缺口 |
| **影响面** | 任何**在重绘路径里**调 `setTextFormat` 的代码（本库目前为 0 处）。`defaultTextFormat` 不受影响（只写默认值，不进 `_runs`） |
| 状态 | ✅ **已修（阶段二百六十八，v0.4.232）**：`TextField_setTextFormat` 改为**重建** run 表（完全在新区间之前的保留、横跨边界的切两半、被覆盖的丢弃、新 run 插在「第一条触及 `begin` 的 run」处以保持按 `start` 有序；空区间与 `format == null` 为 no-op），顺带**治好**已累积重复项的字段。**A/B：`probes/g20-settextformat/` 12 格关系式双 runtime 全绿（修前 7 格红，46.66 → 91.53 → 136.41 px）**；`mutation.cjs` 5/5；`examples/settextformat-runs.as` 12 断言；`unit: text/settextformat` 15 条 |
| 相邻的读回偏差 | 同一探针 case 10/11 顺带量出的 **G21**（`getTextFormat()` 忽略 run 表）已于**阶段二百七十**修好，见下 |
| **库侧处置（G20 已修后，2026-10-24）** | ① `InputWidget.paint` **仍然不调** `setTextFormat`——但这是**设计选择**（单格式字段由 `defaultTextFormat` + `textColor` 就描述完了），不再是禁令；文件头与 `paint` 的注释已改写成这个意思（“如今调它只是每帧多余的工作量”）。② 唯一的调用点 `PaintKit.measureField`（**测量**，不在 paint 路径）依赖**替换**语义，已加注释指回本条。③ `probes/widgets/typing` 的变异 **M3 曾靠本条取牙**（“paint 再调 `setTextFormat`” ⇒ 文本翻倍）；修好后那个变异变成**绿跑**（已实测：`M3 MISSED`），已**重指**为「paint 把字符串写两遍」，判据改成探针的最终文本断言；换行累积的宽度/墨迹钉子仍由 M1 与 `probes/g20-settextformat` 覆盖。**这是本轮唯一一条“修好之后测试自己失去牙”的真实发现** |

---

### G21 —— `TextField.getTextFormat()` **曾忽略 run 表**，恒返回 `defaultTextFormat` —— ✅ **已修（阶段二百七十，v0.4.234）**

| 项 | 内容 |
|---|---|
| **判定** | **遗留缺陷**（AIR 返回该区间**生效的**格式，我们返回字段的默认格式）—— 阶段二百七十正面修掉 |
| **症状** | 用 `setTextFormat(fmt(30, 0x0000FF))` 给整段上色/定字号后，`getTextFormat().color` 仍是 `0`、`size` 仍是 `20`；任何按「读回来 = 我设的值」写的逻辑都会读错 |
| **根因** | `src/emit.ts` 的 `TextField_getTextFormat` 曾是一句 `return tf->defaultTextFormat;`，注释自述「This subset stores ONE format per field」—— 那句写在 run 表存在之前，而 G20 之后 `_runs` 已经是 `(begin, end, TextFormat)` 三元组表，函数却没跟上 |
| **实测（修复前）** | `probes/g20-settextformat/` 的 case 10/11（`three.setTextFormat(fmt(30, 0x0000FF))` 后读回）：**AIR `color=255 size=30`，我们 `color=0 size=20`**。两端同源、同一进程 |
| **AIR 口径（30 格实测，`probes/g21-gettextformat/`）** | ① 无 run ⇒ 非空范围一律回答 `defaultTextFormat`；② 完全落在一条 run 内 ⇒ 该 run 的格式；③ **跨 run 边界 / 反序 / 空区间 ⇒ 空 TextFormat（所有建模字段 null）**；④ 相邻两条 run **数值相同** ⇒ 仍回答该格式（比较的是值，不是 run 身份，case 27）；⑤ `(0,0)`、空文本、`begin >= length`、`end > length` ⇒ `RangeError #2006`，而文本内部的空区间（如 `(3,3)`）回答空格式且不抛；⑥ 任一端点给 `-1` 表示「未提供」，不做越界检查（`(-1,-1)` 在空文本上回答空格式，`(0,0)` 才抛） |
| **修法（两半）** | ① **结构**：`TextFormat` 的 `size/color/bold/italic/underline/leading/kerning/letterSpacing/leftMargin/rightMargin` 由具体 C 类型改为**装箱**（`kind` 为 `any`）—— AIR 把这些字段声明成 `Object` 正是为了「未设置 = `null`」，不装箱就**无法表达**空格式（这是旧一行代码看起来还说得通的根本原因）。全部读写点同步换成 `as_v_num_val` / `as_v_bool_val`，排版与指纹路径逐处适配。② **语义**：`TextField_getTextFormat` 改为按 run 表**分段走查**——推 `i` 到覆盖 `pos` 的 run、gap 用 `defaultTextFormat`、切到下一个边界，逐段用 `as_tf_fmt_eq`（严格 `as_v_eq`，非宽松）比对，全同则 `as_tf_fmt_clone` 返回**副本**，否则 `as_tf_fmt_empty`；越界走 `#2006` |
| **状态** | ✅ **已修（阶段二百七十，v0.4.234）**。**A/B：`probes/g21-gettextformat/` 30 格双 runtime 逐字相同（0 分歧）**；`mutation.cjs` **5/5**（3 条改 `emit.ts` 的空格式/越界/比对，2 条改探针真值与 AIR 源）；`examples/gettextformat.as` 11 组断言；`unit: text/getTextFormat` **31 条**（含「生成体必须读 `_runs`」「空格式十个字段全 null」「旧的一行已消失」） |
| **证据落盘 / 复现** | [`probes/g21-gettextformat/`](probes/g21-gettextformat/)（`node run.cjs` = 双 arm + 生成 C 审计；`node mutation.cjs` 5/5） |
| **影响面** | 只影响**读回**；`setTextFormat` 写进去的格式照样参与排版（这一点 G20 修好后就是对的）。现在「读回来 = 我设的值」成立 |
| **库侧影响（2026-10-24 复核）** | **零**：全库 `getTextFormat()` 的调用点 = **0**（`kit/` / `ui-demo/` 均无），因此没有绕行要撤。修复后作者可以按「读回来 = 我设的值」写逻辑；探针 `probes/g21-gettextformat`（30 格）与 `probes/g20-settextformat`（12 格）两臂都以它为正式断言 |

---

### G22 —— 闭包里的**静态字段读取**曾丢掉该类的 `_cinit()` 惰性初始化 —— ✅ **已修（阶段二百六十九，v0.4.233）**

| 项 | 内容 |
|---|---|
| **判定** | **遗留缺陷**（同一份数据、同一个类，只把读点从普通方法挪进闭包，语义就变）—— 阶段二百六十九正面修掉 |
| **症状** | 类把数据放在 `private static const NAMES:Array = [...]`，而**读点全在演示闭包里**（`function ():Node { return table(NAMES, ...) }`）⇒ `NAMES` 恒为 `NULL`，`NAMES[0]` 抛 `TypeError #1009`。同样的读点放进普通方法就完全正常 |
| **根因** | 静态字段初始化是惰性的：`sfRead(owner, name)` 只在 `cinitClasses.has(owner)` 时发出 `(owner_cinit(), owner_NAME)` 这种守卫读。而 **`cinitClasses` 此前只由 `emitClassRegistry` / `emitStaticFields` 填充，两者都跑在 `emitFunctionValues`（闭包体发射器）之后** ⇒ 发闭包体时那个集合还是空的，`sfRead` 于是裸读 `CONSTS_NAMES`。生成的 C 里能直接看到：`CONSTS_cinit` 有 forward-decl、有定义、**调用点 0 处**，而读点是 `as_array_get((as_array*)as_req_obj(CONSTS_NAMES), 0)` |
| **触发条件** | 读点**只在闭包里**。若同一个类的任一静态字段也被**普通方法**读过，那一处会调 `_cinit()`，而它是「整类一次」的开关 ⇒ 其余闭包读点**看起来正常**。这正是它难发现的理由：库里的 `DocsStyle` / `DocsDemo` 恰好有普通方法读点，所以 41 页文档站一直好，只有 `DocsData`（纯闭包读点）崩 |
| **实测** | `temp/g21g22/` 的最小复现（与 `probes/g22-closure-statics/` 同构）：静态数组在**普通方法**里读 ⇒ 带守卫；同一数组**只在闭包**里读 ⇒ 裸读；跨类 + 同类都从闭包读 ⇒ 两条都裸读。判据不必跑 exe：生成 `.c` 后数 `_cinit()` 出现次数，0 处即中招 |
| **修法（两半，缺一不可）** | ① 在 `run()` 里把 `collectCinitClasses()` 提到 `emitFunctionValues()` **之前**（集合必须先齐）；② 在 `emitModuleVars()` 之后、`emitFunctionValues()` 之前补一轮 **`static void <Cls>_cinit(void);` 前向声明** —— 只有守卫没有声明，C 会直接拒绝这份程序（隐式声明） |
| **状态** | ✅ **已修（阶段二百六十九，v0.4.233）**。**A/B：`probes/g22-closure-statics/` 10 格双 runtime 逐字相同**，且探针对**生成的 C** 做源码审计（每个运行时初始化的静态读都必须带 `(Owner_cinit(), ...)`，前向声明必须先于首次调用）；`mutation.cjs` **4/4**（删任一半都变红，M2 是构建失败 exit 2）；`examples/closure-statics.as` 11 断言；`unit: closure/statics` 9 条 |
| **证据落盘 / 复现** | [`probes/g22-closure-statics/`](probes/g22-closure-statics/)（`node run.cjs` = 双 arm + 生成 C 审计；`node mutation.cjs` 4/4） |
| **影响面** | 把静态度量 / 样式 / 数据表写成类常量、读点又在工厂闭包里的代码 —— 也就是**任何按「页面即闭包」写的 UI**。这是语义错（不是缺功能）：它把初始化悄悄跳过了 |
| **库侧绕行已作废** | 阶段二百六十九修好后，`DocsStyle` / `DocsDemo` / `DocsStart` / `DocsLayout` / `DocsText` / `DocsPickers` / `DocsData` 的 `warmUp()` 及其调用已删除（它们只是等这个修复的临时脚手架）。**2026-10-24 复核：全仓 `warmUp` 命中 0 处**（只剩本文件和探针 README 里的历史叙述） |

---

### G24 —— `DisplayObjectContainer.setChildIndex()`：**越界索引被夹紧，不抛 `#2006`**（AIR 抛）✅ 已修（阶段二百七十五，v0.4.239）

| 项 | 内容 |
|---|---|
| **判定** | **遗留缺陷**（同一份 AS3，AIR 报错我们静默继续 ⇒ 运行时语义**比 AIR 宽松**，属 §2.4 红线「对齐 AIR 是底线」的违背；方向与 G1~G22 相反：不是「AIR 能跑我们跑不了」，而是「AIR 拦住了我们的错，我们放行」） |
| **症状（用户报的）** | 文档站 `select` / `combobox` / `datePicker` 三页，**点一下下拉框**就每帧抛一次<br>`RangeError: Error #2006: The supplied index is out of bounds.`<br>`at flash.display::DisplayObjectContainer/setChildIndex()` → `asaot.ui::Reconciler/fixDisplayOrder()` → … → `UiApp/reflow()`；页面静止不动（reconcile 在那一帧被打断，后续节点（含代码块）从未排好序） |
| **真因（库侧）** | `Reconciler.fixDisplayOrder` 曾用 `setChildIndex(c.backing, internalCount + <描述下标>)`。**弹出的下拉框会把 owner 节点 `lifted` 到 stage container**（`UiNode.lifted`，为了越过后续兄弟的 z 序），它**仍占描述树的一个槽位、但已不在父 backing 里** ⇒ 下标按描述位计数会**每有一个被抬起的兄弟就多算一**，`index == numChildren` 即越界 |
| **为什么我们的 AOT 全绿**（**阶段二百七十五之前**的旧实现，现已删除） | `src/emit.ts` 的 `DisplayObjectContainer_setChildIndex` 曾对越界做了 `if (index >= length) index = length - 1;`，且「不是孩子」时 `return` —— **夹紧而非抛错**。而夹紧到末尾恰好是最后一个孩子的正确落点 ⇒ 画面**逐像素相同**，41 页截图扫描、全部 AOT 探针、gate 套件都不可能看见；只有真 AIR 会抛 |
| **真参考（AIR 51.4.1 / `adl` 实测）** | 越界 ⇒ `RangeError #2006`；`child` 不是调用者的孩子 ⇒ `ArgumentError #2025`（我们那边同样是 `return`，见 `getChildIndex` 已按 #2025 修、`setChildIndex` 未修） |
| **修法（库侧，已落地）** | `fixDisplayOrder` 改成**「只数在用的孩子」的槽位计数器**：`slot = internalCount`，只有 `backing.parent == n.backing` 的孩子才 `setChildIndex(..., slot++)`。末位最多落在 `numChildren-1`（有 `aboveContent` 时少一），**结构性**不可能越界；`lastIndex` 仍是**描述下标**（那是未带 key 的兄弟的身份 token，不是显示位） |
| **状态** | **两侧都已修**。库侧 ✅ 阶段二百六十九前（槽位计数器）。编译器侧 ✅ **阶段二百七十五，v0.4.239** |
| **编译器侧修法（已落地）** | `src/emit.ts` 的 `DisplayObjectContainer_setChildIndex` 换成 AIR 的判据与**判据顺序**：`child == NULL` → `TypeError #2007`「Error #2007: Parameter child must be non-null.」；`index < 0 || index >= n`（`n` = **当前** `numChildren`，空容器任意索引都算越界）→ `RangeError #2006`「Error #2006: The supplied index is out of bounds.」；不是调用者的孩子 → `ArgumentError #2025`「Error #2025: The supplied DisplayObject must be a child of the caller.」；`cur == index` 直接返回。**夹紧分支已删除**，且三条判据都在任何写入之前 ⇒ 被拒的调用不可能移动过东西 |
| **判据来源（adl 51.4.1 实测，`temp/g242526/air-sem.txt`）** | `hi_eq_count` / `hi_gt_count` / `neg` / `empty_0` / `nonchild_99` / `getChildAt_neg` / `getChildAt_hi` / `removeChildAt_neg` → `RangeError #2006`；`nonchild_0` / `getChildIndex_nonchild` → `ArgumentError #2025`；`null_0` → `TypeError #2007`。**关键一条**：`setChildIndex(nonchild, 99)` 报的是 `#2006` 而不是 `#2025` ⇒ 索引判定**先于**孩子判定（反直觉，但实测如此）；`setChildIndex(null, 0)` 报 `#2007` ⇒ null 判定最前 |
| **本轮证据** | `examples/child-index-errors.as`（`node src/index.ts examples/child-index-errors.as -o … --run` ⇒ `child-index-errors: OK`）：7 个负例在 `try/catch` 里逐条比对 `name` + `errorID` + **原文文案**（null / `==numChildren` / `>numChildren` / 负数 / 非孩子在界内 / 非孩子在界外 / 空容器），再验两次合法移动（后挪 / 前挪）与一次同下标空操作；`unit: display/SetChildIndex` **7 条**源级断言钉住顺序（null < index < is-my-child）、「按当前长度判定而非夹紧」、「拒绝前无写入」 |
| **对编译器的主张** | 建议把 `setChildIndex` 对齐 AIR：越界 → `RangeError #2006`；非孩子 → `ArgumentError #2025`。这条**不只是洁癖**：它正是「库 bug 只能靠 AIR 才测得出来」的根因 —— 修好后，任何一个 AOT 探针只要碰到同样的错法就会**当场以具名错误**变红，而不必等 41 页扫描之后的人工复现 |
| **证据落盘 / 复现** | 新门 `tools/air-sweep.cjs`（**唯一跑参考运行时**的门）：41 页 × `adl`、每页把 10 个可弹层开关打开再关掉，任何 AIR 报的错都算失败。变异 `tools/mutation-air-sweep.cjs` **5/5**：把槽位计数改回 `internalCount + i` ⇒ 立刻在 `select` / `combobox` / `datePicker` 上报 `#2006`；去掉「打开弹层」这一步 ⇒ `OPENED` 缺失（扫得全绿但已经瞎了）；少走一页 ⇒ 页数不足；去掉 `releaseListeners()` ⇒ 145 个 `#1009`（见 G25）；只悬停不投递 ⇒ 指针钻报 `0/41`。见 [`reviews/air-sweep-2026-10-24.md`](reviews/air-sweep-2026-10-24.md)、[`reviews/listener-lifetime-2026-10-24.md`](reviews/listener-lifetime-2026-10-24.md) |

---

### G25 —— AOT 侧**从不向对象派发** `mouseOver` / `mouseOut` / `rollOver` / `rollOut`（AIR 派发）✅ 已修（阶段二百七十五，v0.4.239）

| 项 | 内容 |
|---|---|
| **判定** | **遗留缺陷**（AIR 能给的应用反馈我们没有 ⇒ §2.4 「对齐 AIR 是底线」）；比 G24 更隐蔽的是它的**二阶后果**：它让「监听器生命周期」这一类缺陷在我们的 AOT 上**结构性不可观测** |
| **症状（用户报的）** | 文档站连着点几下，控制台（AIR）刷 `TypeError: Error #1009: Cannot access a property or method of a null object reference.`<br>`at asaot.ui::UiNode/setHover()` ← `at Function/UiNode.as$1::anonymous()`（即节点自己挂的 `mouseOut` 监听器）；`air-trace.txt` 上出现在 `accordion` / `dialog` / `drawer` / `menu` 四页（分别是 1 / 4 / 3 / 3 次） |
| **真因（库侧，已修）** | `destroySubtree()` 把节点的 backing 从显示列表摘掉、并把 `app` / `extra` / `backing` 置空，但**摘不掉它自己挂在那张 backing 上的匿名监听器**。AIR 的投递时序是**晚一拍**：先结束这一帧（节点已死），再重算指针目标 ⇒ `mouseOut` 落在尸体上，闭包读到已置空的字段。〔AIR 契约另有一条：**按下期间指针“属于”按下目标**，所以按住按钮时移出不会投递 leave〕 |
| **为什么我们的 AOT 看不见**（**阶段二百七十五之前**的旧实现，现已补齐） | `src/emit.ts` 里曾 **`mouseOver` 字符串出现 0 次**（`rollOver` 只出现在注释里）：AOT 的鼠标派发只发 `mouseDown`/`mouseUp`/`click`/`wheel` 与 Stage 的 `mouseLeave`，**逐对象的 roll-over/roll-out 这对事件从未发出**（`_mouse_in` 只用来驱动 MovieClip 的按钮态，见 `emit.ts:17702-17713` 的实测注释与 `TODO.md` 的 rollOver/rollOut 残留项）⇒ 在我们的 AOT 上那个监听器**永不执行**，因此「执行到尸体上」也不可能发生 |
| **影响面（对使用者）** | 用我们 AOT 编出来的应用，**`addEventListener(MouseEvent.MOUSE_OVER / MOUSE_OUT / ROLL_OVER / ROLL_OUT, …)` 永不触发** —— 作者自己挂的 hover 反馈在 AOT 上是死的，在 AIR 上是活的。**库不再踩这个坑**（第十五轮）：`UiApp` 只接**一个** stage `MOUSE_MOVE`（两个臂都派发、`bubbles=true`、没命中时 target 退化为 stage），命中判定**复用运行时的 `as_pick_hit`**（与点击同一套规则——自算矩形就是第二套规则，“亮着但点不到”正是它的后果），再经 `backing → UiNode` 的 `Dictionary` 把**整条祖先链**置 hover（对应 AIR 冒泡语义），`Mouse.cursor` 也随之按链推导。逐对象的 `MOUSE_OVER`/`MOUSE_OUT` 监听已从 `UiNode.createBacking` **移除**（留两个会说谎的来源没有意义），`probes/widgets/pointer`（23 项）钉住这条合成路径，`probes/lifecycle` 反而继续**故意派发** `mouseOver`/`mouseOut` 当负控（它们现在什么也不该做） |
| **修法（库侧，已落地）** | `UiNode` 增加 `wired:Array` + `listen(target, type, fn)`（登记三元组）+ `releaseListeners()`；`destroySubtree()` **先** `releaseListeners()` 再置空字段；全库 24 处监听器（含 `n.tf` 上的两个编辑事件）从裸 `addEventListener` 改为 `n.listen(...)`（16 个 widget 文件）。**STAGE 监听器不在此列**：它们属于某次手势，保留 widget 自己 teardown 里的显式 add/remove 对 |
| **库侧处置（第十五轮；十九轮复核后仍保留）** | hover **不依赖逐对象事件**：`UiApp.onStageMouseMove` + `nodeAt(e.target)`（沿命中目标**向上**找最近的已注册 backing）+ 祖先链置 hover；`nodeBackingBuilt`/`nodeBackingGone` 维护 `backing → UiNode` 注册表。**G25 修好后这条仍然是设计选择，不是绕行**：① 命中判定**必须**与 click 同源（`as_pick_hit`），否则 hover 与 click 会分叉——“亮着但点不到”在任何截图里都看不见；② 一个窗口一个监听器，比每个节点挂一对少 N 个可能晚于节点死去的闭包。**新增的约束**：既然引擎现在也会派发 `mouseOver`/`rollOver`，两者必须说同一件事 —— `probes/widgets/pointer` 在 stage 上接引擎自己的 `MOUSE_OVER`，拿**原始 `e.target`**（不经过 UiApp 的注册表）比对“它是否落在 app 认为 hover 的节点里”，并验证 `rollOver` 到达进入节点**及其祖先**、不到达兄弟子树。两边一旦分叉，该探针变红；变异 **6/6**（M6 把探针自己的引擎监听删掉，证明这一半不是摆设） |
| **对编译器的主张** | 把对象的 `mouseOver`/`mouseOut`/`rollOver`/`rollOut` 补上（含 AIR 的两条时序契约：①移除对象的**下一帧**仍要投递 roll-out；②按下期间不投递 leave）。**这不只是补功能**：补上之后，「死节点上的监听器」这类缺陷会被任何 AOT 探针**当场具名抓到**，而不必依赖 `adl` |
| **状态** | **✅ 已修（阶段二百七十五，v0.4.239）**。`src/emit.ts` 新增 `as_hover_target` 状态 + 六个助手（`as_hover_holds` / `as_hover_fire` / `as_hover_next` / `as_hover_move` / `as_hover_flush` / `as_hover_on_remove`），挂在五处：`Stage_dispatchMouse` 的 `mouseLeave` 分支、普通指针通知（`as_pick_hit` 之后）、`removeChild`、`Stage_dispatchFrame`（帧边界补发）、`gc_mark_user_roots`（两个永久根）。**库侧第十五轮的绕行保留**（它本来就比逐对象监听器更省，且命中判定必须与点击同源） |
| **AIR 契约（真光标实测，`temp/g242526/mouse2-air.txt`）** | 进入：`rollOver`（`bubbles=false`，`eventPhase=2`，自目标**逐个向祖先**，**不含 Stage**）→ `mouseOver`（`bubbles=true`，**自内向外冒泡**）。离开：`mouseOut`（bubbles）→ `rollOut`（不冒泡，自内向外）。目标不变时**零事件**。**只对「指针不再位于其子树内」的节点发 leave**，**只对「指针原先不在其子树内」的节点发 enter**（`as_hover_holds` 就是这条判据，`anchor` 参数把「刚被移出显示树的那段祖先链」也算作「指针原先在里面」）。 |
| **时序契约（实测）** | ① handle 从显示树摘掉的**下一拍**仍要对该（已脱离的）节点投递 leave；② 窗口退出时离开对的坐标是 `-1,-1`；③ 按下期间指针「属于」按下目标（本实现沿用它：拖动时不重算 leave）。`as_hover_flush` 的实现是「在记录的指针位置**重跑一次普通 transition**」，因此「移除后同一拍把 `mouseOver` 给新目标」自然成立，不需要单独的补发路径 |
| **本轮证据** | AOT 对照探针 `temp/g242526/MouseAot.as` + `cmpmouse.cjs`：同一棵树、同一条 `steps2.txt` 坐标序列，**AIR rows=108 / AOT rows=108 / mismatches=4**，且**事件顺序、`type`、`target`、`currentTarget`、`bubbles`、`eventPhase` 逐行相同**；`examples/roll-over.as` 14 段断言（首入 / 进兄弟子树 / 钻两层 / 同目标零事件 / 逐层退 / 退回背景 / 换兄弟 / 跳到最深处 / 按住拖动 / 移除补离开 / 离开窗口 / 重新进入）⇒ `roll-over: OK`；`unit: display/RollOverContract` **12 条**源级断言（四事件顺序、冒泡位、零事件、两条 holds 判据、链止于 Stage、帧边界补发、GC 根） |
| **残留分歧（如实登记）** | 那 4 行差异全是坐标：AIR 对「已脱离节点的补发离开对」报 `stageX/stageY = 3,3`（既不等于最后的窗内坐标，也不等于移除位置，AIR 自身无解释），我们报**真实指针位置** `60,60`。判定：**AIR 这条行为不可复现也无从解释**，我们取可解释的那个（真指针位置），不模仿。登记于此，不视为待修 |
| **证据落盘 / 复现** | 库侧：`probes/lifecycle/`（10 种 kind × 5 种指针事件版本：节点销毁后派发不抛、`state.hover` 保持 0、无游离 `onClick`，同时证明活节点上这道闸**不改变行为**）；静态门 `tools/listener-wiring.cjs`（`kit/` 里禁止裸 `x.backing.addEventListener(`，且要求 `destroySubtree` 里有 `releaseListeners()`，扫到 0 处也算失败）；变异 `probes/lifecycle/mutation.cjs` **4/4**、`tools/mutation-listener-wiring.cjs` **3/3**。AIR 侧：`tools/air-sweep.cjs` 的**指针钻**（每页离开前悬停该页 3107 个叶子中的每一个，切页后**下一拍**投递 roll-out；实测 348 个悬停对象真的已销毁）——去掉 `releaseListeners()` 立刻 145 个 `#1009` |

---

### G26 —— `Graphics.cubicCurveTo` 与 `Graphics.drawPath` **整条缺失**（AIR 有）⇒ 图标的曲线画不出来 ✅ 已修（阶段二百七十五，v0.4.239）

| 项 | 内容 |
|---|---|
| **判定** | **遗留缺陷**（AIR 有、我们没有；且是**编译期就报错**，不是静默画错——所以它不会伪造画面，只会让「作者想画图标」这条路**直接走不通**） |
| **症状** | 想给库加一条**图标通道**（`icon(svgPathData)`，图标字体/矢量集都靠它）时发现：路径数据里的曲线段只有**二次**可画，**三次**与 `drawPath` 根本没有成员。<br>`Codegen error at 9:13: undefined method 'cubicCurveTo' on class 'Graphics'`<br>`Codegen error at 12:13: undefined method 'drawPath' on class 'Graphics'` |
| **实测面** | `src/emit.ts` 里 `Graphics_` 发射的成员共 **17 个**：`ctor` / `moveTo` / `lineTo` / `curveTo` / `beginFill` / `endFill` / `lineStyle` / `beginBitmapFill` / `beginGradientFill` / `drawRect` / `drawRoundRect` / `drawCircle` / `drawEllipse` / `drawTriangles` / `clear`（另两个是内部助手）。全文 `cubicCurveTo` / `drawPath` 命中 **0**；Skia 桥（`as_skia_path_*`）也只有 `move_to` / `line_to` / `quad_to` / `close`，**没有 `cubic_to`** ⇒ 这不只是 AS3 面缺两个方法，C 桥也要加一行 |
| **影响面（对使用者）** | ① 三段式贝塞尔（`C`/`S` 命令，Lucide/Material/Feather 绝大多数图标都有）**画不出来**；② 圆弧（`A` 命令）也画不出来，而且**不是同一个原因**：AIR 自己也没有 arc 方法，SVG 的弧必须先转成三次贝塞尔——所以「弧」这条路**同时**被缺失与缺三次堵死；③ `drawPath`（`GraphicsPath` 那套批量路径）同样不存在，作者无法用「命令数组 + 坐标数组」绕开前两条 |
| **库侧处置（第十七轮，已于十九轮撤除）** | 当时图标通道**只用引擎已有的二次曲线**：`M/L/H/V/Z` 直译，`Q/T` 直译，`C/S` 用**自适应细分转成二次段**（偏差上界 `(√3/36)·|P0−3P1+3P2−P3|`，超过 **0.25 viewBox 单位**就二分），`A` **抛错并自报 G26**。当时写下的理由是「转换在 AS3 侧 ⇒ 两臂跑同一串二次段 ⇒ 跨臂逐像素一致」——那条理由成立，但**代价是真的**：每个三次段变成 1～8 个二次段，几何是近似的，`A` 直接不可用，`parse()` 还带一个只服务细分的 `tolerance` 参数 |
| **库侧现状（第十九轮，2026-10-25 复核 G26 已修后）** | **细分与拒绝全部删除**：`C/S` 直发 `Graphics.cubicCurveTo`（一段一个命令，控制点原样透传），`A` 走 SVG 1.1 F.6.5/F.6.6 的端点→圆心参数化、按 **≤90°** 切段、每段一根 `4/3·tan(d/4)` 手柄（误差 ≤ **2.7e-4·r**，48px 图标上是四十分之一像素），`tolerance` 参数因此取消。语法面只剩「未知命令」会抛。**当时预测「修好之后细分可以保留」是错的**，实测后不成立：原生三次之后细分毫无价值，弧也不需要经过二次，直接转三次 |
| **对编译器的主张** | ① `Graphics.cubicCurveTo(cx1,cy1,cx2,cy2,ax,ay)` + 桥里一行 `SkPath::cubicTo`（控件、包络、图标全受益）；② `Graphics.drawPath(commands, data, winding)`（批量路径，省掉每次 `moveTo/lineTo` 的 JS↔C 往返）。两条都已落地 |
| **状态** | **两侧都已可用**。库侧 ✅ 十七轮绕行 → **十九轮撤除**（原生三次 + 弧转三次）。编译器侧 ✅ **阶段二百七十五，v0.4.239**：`Graphics.cubicCurveTo` / `Graphics.drawPath` / `GraphicsPathCommand`（补 `NO_OP=0`）/ 新类 `GraphicsPathWinding` 全部落地，Skia 桥补 `sk_path_cubic_to` + `as_skia_path_cubic_to` |
| **AIR 契约（adl 51.4.1 实测）** | 常量：`NO_OP=0 MOVE_TO=1 LINE_TO=2 CURVE_TO=3 WIDE_MOVE_TO=4 WIDE_LINE_TO=5 CUBIC_CURVE_TO=6`；`GraphicsPathWinding.EVEN_ODD="evenOdd"` / `NON_ZERO="nonZero"`，构造器不 public（只当常量袋）。签名：`cubicCurveTo.length == 6`、`drawPath.length == 3`（第三参默认 `evenOdd`）。错误：非法 winding ⇒ `ArgumentError #2008`「Error #2008: Parameter winding must be one of the accepted values.」；`data.length` 为**奇数** ⇒ `ArgumentError #2004`「Error #2004: One of the parameters is invalid.」——**两条都在画之前**抛。短数据 / 空数据 / `null` 向量 / 未知命令值 / `NO_OP` 均不抛 |
| **紧包围盒（这条推翻了旧注释）** | AIR 的 `width/height` 是**曲线的紧包围盒**，不是控制点凸包：`moveTo(10,50)+cubicCurveTo(10,0, 90,0, 90,50)` ⇒ **80x37.5**（凸包会给 80x50）；`curveTo(10,0, 90,50)` ⇒ **80x25**。实现取**导数零点**（二次解一次方程，三次解 `A t²+B t+C`，`t∈(0,1)` 才取），纯 C 构建与 Skia 构建因此一致（`as_gpath_quad` / `as_gpath_cubic`） |
| **像素口径（已对齐部分）** | `node cmpcell.cjs`（**阈值无关**的 coverage 积分）对齐 `pix6/7-air.bmp` 与 `pix6/7-aot.bmp`：`cell0` 平 API 填充、`cell2` `[MOVE,CUBIC,LINE]`（曲线鼓包计入填充）、`cell5` 同形**描边**、`cell4` `[MOVE,CUBIC]` **纯填充 = 0 ink**（**`drawPath` 独有**的怪癖，见下）、`pix7` 嵌套方块 `evenOdd` vs `nonZero`、wide 三命令给足 12 数字仍 0 |
| **`drawPath` 的「单段曲线不填」怪癖（Pix8 定案）** | Pix8 七格把规则量清了：`[MOVE,LINE]` 填充 0（单条直线本就退化）；**`[MOVE,LINE,LINE]` 未闭合三角形填充 248226** ⇒ AIR **会**填未闭合轮廓；`[MOVE,CURVE]` / `[MOVE,CUBIC]` 填充 **0**；`[MOVE,CUBIC,CUBIC]` 填充 **232198**；平 API 的未闭合三角形同样 248226（与 `drawPath` 孪生格一致）。**决定性一格**：同样的单段三次曲线改走**平 API**（`moveTo` + `cubicCurveTo`）**会填** ⇒ 这不是渲染器规则、不是「未闭合不填」，而是 **`drawPath` 独有的指令流怪癖**：命令表只有 `MOVE_TO` + 一段曲线时不产生填充面（但**描边照画**，236 ink） |
| **残留分歧（如实登记）** | ① **上面这个形状我们会多填一块**（`[MOVE,CUBIC]` AIR 0 / 我们 296310 的覆盖率积分）：要精确复刻得把「填充路径」与「描边路径」拆成两条 SkPath 再按轮廓分段投递（描边要画、填充要跳），为一段退化输入重写绘制路径的代价与回归面都不成正比 ⇒ **明确选择不复刻，登记为已知分歧**；② `cell5` 描边 coverage 我们比 AIR 低 **6.9%**（47510 → 44215）：曲线的**平顶处两侧都精确量到 2.00 设备像素宽**，缺口全在陡峭段，是 Flash 把细斜描边略微喂胖的光栅器风格差（与 AA 开关无关：开 AA 前 43860、开后 44215）；③ 其余各格在 1% 内（AA 阈值，非几何差） |
| **本轮证据** | `examples/graphics-path.as` 六段（常量表 / `drawPath`==平 API 且 **80x37.5** / 二次曲线 **80x25** / `NO_OP` 透明 + 未知命令截断 80x0 + `WIDE_*` 0x0 + 空与 null 向量 / 两种 winding + 非法 `#2008` / 奇数长度 `#2004` / `drawPath` 扩展当前组）⇒ `graphics-path: OK`；`unit: render/GraphicsPath` **13 条**源级断言（常量值、winding 类形、两个签名、两处错误在画前、`NO_OP` continue、未知命令 break 保留已建几何、数据耗尽 break、三次走 cubic 桥不入二次近似、紧包围盒走极值而非控制点） |
| **证据落盘 / 复现** | 两条**编译期**取证（上面两行原文，`node src/index.ts <file>.as` 即可复现）；库侧实证：`node tools/probe.cjs probes/widgets/icon` ⇒ **66 checks / 0 failures**（三次曲线 t=0.5 点、**距最佳单二次逼近最远的那一点**（t=0.789，⚠️ 旧探针钉不住“被二次逼近”就是因为只采 t=0.5）、**双弧拼成的整圆**四个采样点、三档描边宽度、12-viewBox 缩放；`A` 已不再是负例，改为钉几何）；变异 `probes/widgets/icon/mutation.cjs` ⇒ **7/7 CAUGHT**（新增“三次被发成单二次”、“弧旗按数字读”两条），每次按 sha256 逐字节还原。另附一条**推翻旧结论**的测量：`lineStyle` 的描边宽度在本后端**精确生效**（2/4/6/8/12 ⇒ 2/4/6/8/12 行） |

---

### G24 / G25 / G26 修好之后的**库侧妥协编码审计**（2026-10-25，第十九轮）

> 口径：缺口修好后，凡是为「这件事引擎做不到」而写的**近似、拒绝、自算、绕路**都必须重新判一次 ——
> 要么撤掉换回原语，要么留下并写明它现在属于**设计选择**。留下却仍写着「因为引擎没有」的注释，
> 是比缺陷更难查的谎言：注释会当作事实被后来的人引用。

| 位置 | 修缺口之前做了什么 | 判定 | 本轮处置 |
|---|---|---|---|
| `kit/asaot/ui/PathData.as` 的 `C`/`S` | 自适应二分把三次段转成二次段（`(√3/36)·\|D\|` 上界，0.25 viewBox 单位容差） | **真妥协**（几何是近似的） | **删除细分**，直发 `Graphics.cubicCurveTo`，控制点原样透传 |
| 同上，`A`（椭圆弧） | **抛错并自报 G26** | **真妥协**（整类图标不可用） | **实现**：SVG 1.1 F.6.5/F.6.6 端点→圆心，≤90° 一段，`4/3·tan(d/4)` 手柄，误差 ≤ 2.7e-4·r；两个弧标志按**单字符**读（紧凑写法 `011 1` 在真实数据里存在） |
| 同上，`parse(data, tolerance)` | 容差只服务细分 | **死参数** | **取消第二参**，调用点 3 处跟改 |
| `kit/asaot/ui/kind/IconWidget.as` | 只认 MOVE/LINE/QUAD/CLOSE | 结构妥协 | 增加 `CUBIC` 的缩放与 `replay`（→ `cubicCurveTo`），缓存键与注释同步 |
| `kit/asaot/ui/IconNode.as` / `icon.as` | 注释写「引擎没有三次」「弧会抛」 | **过期注释** | 重写 |
| `probes/widgets/icon` | 断言「`A` 抛错且消息里要有 G26」；三次只断言「被细分过」 | **把妥协钉成了契约** | 负例改为钉**几何**（双弧拼整圆 4 个采样点、紧凑弧标志）；三次改为钉 `CUBIC` 命令 + 控制点 + **距最佳单二次最远的那一点**（t=0.789 → (111,35)）；变异 I1/I4/I7 重指；57 → **66 checks**，6/6 → **7/7** |
| `kit/asaot/ui/UiApp.as` 的 hover 块 | 「引擎从不派发 `mouseOver`，所以只能自己算」 | 结论对、**理由过期**；做法保留 | 保留合成 hover（命中必须与 click 同源 + 一窗口一监听器），注释换成这两条理由；新增**跨流一致性**断言（见 G25 行） |
| `kit/asaot/ui/UiNode.as` 的 `createBacking` / `listen` 注释 | 「逐对象 roll 监听在我们自己的构建里是死的」 | 过期注释 | 重写；`listen()`/`releaseListeners()` 机制不动（它对任何后加的监听都成立） |
| `probes/lifecycle` | 前提写「G25：AOT 不派发 roll，所以看不见」 | 过期注释（机制仍有效） | 重写前提；负控制（手工派发 `mouseOver`/`mouseOut`）保留，并说明它现在验的是「没人再按对象挂 hover」 |
| `probes/widgets/interact`、`probes/widgets/callback` | 同上 | 过期注释 | 重写 |
| `kit/asaot/ui/Reconciler.as` 的 `fixDisplayOrder` | 槽位计数器（当时为了绕开「越界被夹紧所以看不出错」） | **不是妥协，是正确的修法** | 代码不动；注释改为「现在运行时会替我们抛 `#2006`，计数器因此被运行时守卫」 |
| `ui-demo/demo/DocsAir.as`、`tools/air-sweep.cjs`、`tools/gates.cjs` | 「我们的 AOT 比 AIR 宽容：夹紧 / 不派发 roll」 | 过期理由（门本身仍要留） | 重写为「AIR 是参考运行时；对齐过一次不等于一直对齐」 |
| `kit/asaot/ui/kind/TableWidget.as` | 「gallery 的弹层就是这个 bug（G25 的兄弟）」 | 过期引用 | 改为直述（监听器晚于节点死去） |

**刻意不做（并在此登记）的两处：**

1. **填充仍走 `beginFill`，没有换成 `drawPath(..., "nonZero")`。** SVG 的默认填充规则是 nonzero，
   `beginFill` 是 even-odd，所以自交 / 重叠子路径的**填充**图标理论上与源图不同。这不是
   「当时不支持」的妥协（`beginFill` 一直有），换过去也不免费：`drawPath` 有一条**独有的怪癖**
   （整条命令表 = `MOVE_TO` + 一段曲线时不产生填充面，见 G26 的 Pix8），而图标既要填充又要描边，
   换过去得拆成两条路径。**没有真实图标数据踩到它之前不动**，登记在此，免得下次当成新发现。
2. **hover 不改成逐对象 `mouseOver`/`mouseOut`。** 见上表 UiApp 行：这是设计选择，不是等待撤销的绕行。

---

### G27 —— Windows 上 `--package web` 直接 spawn 不了 `emcc`（POSIX 脚本 + `:` 拼的 PATH）✅ **已修**（阶段二百七十六，v0.4.240）

| 项 | 内容 |
|---|---|
| **判定** | **工具链缺陷**（不是 AIR 语义缺口：AIR 没有「编译到浏览器」这个目标，所以这里对照的不是 `adl`，而是「同一台机器上 `emcc.bat --version` 明明能跑」） |
| **症状** | `as-aot --air-app … --target wasm --package web` 在 Windows 上直接失败：`cannot build for --package web: emcc not found: C:/…/emsdk/upstream/emscripten/emcc`。**文案报「not found」而文件就在那里**，所以第一反应会去查路径，实际是**没法启动**（`spawnSync` 拿到 `ENOENT`/`EINVAL`） |
| **根因（两处，都在 `src/build.ts`）** | ① `emccPath()` 固定返回 `<EMSDK_HOME>/upstream/emscripten/emcc`——那是一份 `#!/bin/sh` 脚本，Windows 没有 `/bin/sh`（实测 `spawnSync` ⇒ `ENOENT`），SDK 在同一目录里给的是 **`emcc.bat`**（直接 spawn 它 ⇒ `EINVAL`，Node 不肯在没有 shell 的情况下跑 `.bat`）与 `emcc.py`；② `webCompileEnv()` 用 **`:`** 拼 PATH（POSIX 分隔符），Windows 上等于交出一条无效的 PATH（而且 `emcc.bat` 还需要 `EMSDK_PYTHON`/`EM_CONFIG` 才跑得起来，这两个没人给） |
| **影响面** | Windows 上 `--target wasm --package web` 这条路**完全不可用**；WASI（`--target wasm` raw）不受影响（走 clang），原生臂不受影响 |
| **库侧处置（第十八轮）** | ~~不动 `as3compiler/`，在**运行器侧**补一个 **PE 转发器**：`tools/emcc-launcher.c`（手写 C，`clang -O2` 编成 4.5 KB 的 `emcc.exe`）——它读同目录 4 行的 `emcc-launcher.txt`（`EM_CONFIG` / `EMSDK_PYTHON` / `emcc.bat` 路径 / Windows 形状的 PATH），恢复这些环境变量后用 `cmd /c` 把 argv 原样转给 `emcc.bat`。`ui-demo/web-gallery.cjs` 把它编到 `.scratch/emcc-shim/upstream/emscripten/emcc.exe`，再把 `EMSDK_HOME` 指到那个 shim 根~~ ⇒ **第十九轮已整体删除**（见下一行）。历史保留：它当时确实跑通了 `emcc 3.1.44` 与三次完整链接 |
| **库侧收口（第二十轮，2026-10-25）** | G27 在**编译器侧**修掉之后，这些「当时只能那样」的代码全部撤除，一处不留：① 删 `tools/emcc-launcher.c` 与 `shimHomeForWindows()` / `shimHome` / `launcherSrc` / `isWindows`，`EMSDK_HOME` 重新就是**真 SDK**；② `--check` **不再自己 spawn `emcc`**（旧实现还刻意用 `:` 拼 PATH 去复刻坏环境，那只是把 G27 的错逻辑抄了一份），改成问编译器：`as-aot doctor --json --target wasm --package web` 走的是构建开跑前同一个 `webToolchainError()`，报告它**实际会启动的那个程序**；③ `findEmsdk()` 由「`emcc` 或 `emcc.bat`」改为**按平台只认一个**，与 `emccPath()` 逐字对齐；④ 门 `tools/buildsh-web.cjs` **25 → 26 项**：旧 A1 钉「三连版本号」（那只证明 launcher 活着），新 A1 钉「编译器说 ok **且**那个程序恰好是 `$EMSDK/upstream/emscripten/emcc(.bat)`」——**中间不许有东西**，即反 shim 断言；另加反面用例「`emcc.bat` 存在但退出 1 必须被判不可用」；⑤ 变异 **6/6 → 7/7**：旧 M3（launcher `return 127`）换成「门不再相信编译器的结论」，新增 M7「又把 SDK 外面的 emcc 报出来」（= shim 复辟的形状） |
| **对编译器的主张** | `emccPath()` 在 `win32` 上要走**带了 shell 的 `cmd /c …\emcc.bat`**（光换成 `emcc.bat` 不够：实测直接 spawn ⇒ `EINVAL`），或 `emcc.py` + SDK 自带的 python；同时用 `path.delimiter` 拼 PATH、补上 `EM_CONFIG`/`EMSDK_PYTHON`。`webToolchainError()` 的文案应区分「文件不在」（`ENOENT`）与「在但起不来」（`EINVAL`/非零退出）——现在两种都报 `emcc not found`，正好把人往错方向带 |
| **状态** | ✅ **已修，库侧绕行已删除**。编译器侧（阶段二百七十六，v0.4.240）：Windows 上选 `emcc.bat` 并经 `cmd /d /s /c` 启动、`PATH` 用 `path.delimiter`、子进程环境继承宿主、诊断区分「不在」与「在但起不来」、`doctor` 打印实际程序；实测（**不经 shim**，本机 emsdk 3.1.44）：`--air-app temp/g27/webapp/app.xml --target wasm --package web` ⇒ `G27Web.html/.js/.wasm`（wasm 2875808 B），页面在真浏览器里画出矩形；钉子 `build/WebToolchain` **14/14**。库侧（第十九轮）：`.scratch/emcc-shim/`、`tools/emcc-launcher.c`、`shimHomeForWindows()` 整体删除，`--check` 改问 `as-aot doctor`；门 **26 项**、变异 **7/7**；真编译 `cd ui-demo/air-gallery && ./build.sh web --no-serve` 在**没有 shim** 的情况下跑通（本机实测，见下） |
| **证据落盘 / 复现** | ① 一行取证（本机实测，**修复前**）：`node -e "const{spawnSync:s}=require('child_process');const e='<emsdk>/upstream/emscripten/';console.log(s(e+'emcc',['--version']).error.code, s(e+'emcc.bat',['--version']).error.code)"` ⇒ **`ENOENT EINVAL`**（同一份 SDK 里 `cmd /c emcc.bat --version` 正常输出 `emcc 3.1.44`）；② 编译器自报（**现在**）：`node src/index.ts doctor --json --target wasm --package web` ⇒ `web.emsdk: ok`，`detail` 是 `…\emsdk\upstream\emscripten\emcc.bat`；③ **无 shim** 真编译：`cd ui-demo/air-gallery && ./build.sh web --no-serve` ⇒ exit 0（产物 `GalleryApp.{html,js,wasm,data}`，wasm 7.02 MB），页面在 Chromium 里真画出 Getting started 页；日志里编译器直接 exec 的就是 `…\emcc.bat`；④ 门与变异：`node tools/buildsh-web.cjs` ⇒ **26 checks, 0 failures**（~0.3 s），`node tools/mutation-buildsh-web.cjs` ⇒ **7/7 CAUGHT**（其中 M3 把门改成「任何 toolchain 状态都算过」，于是门里那条「存在但退出 1 的 `emcc.bat` 必须被判不可用」变红；M7 把报告的 emcc 换回 shim 路径，反 shim 断言变红） |

---

### G28 —— `TextFormat.underline` / HTML `<u>` **只被解析、不被绘制** —— ✅ **已修（阶段三百四十二，v0.4.303）**

| 项 | 内容 |
|---|---|
| 现象（我方实测） | 给 `TextField` 的 `defaultTextFormat.underline = true`（或 `htmlText` 里的 `<u>`）后，**文字照常出现在正确位置，颜色/字号/粗斜体都对，只是没有那条线**。`probes/widgets/textfx` 的装饰相位在「本应是横线的那一行」取到 `#ffffff`（同一行在库自绘之后是 `#111827`）—— 即**渲染器从未画过它**，不是我方取样点的问题 |
| 代码事实（**修前**，保留作证据） | `src/emit.ts:20901-20903`：`as_tf_html_emit_run(... bool underline)` 的第一句就是 `(void)underline; // underline not yet modeled by the TextStyle subset`。`TextFormat.underline` 字段本身是**存在**的（构造见 `:20124`，`equals`/`clone`/`reset` 都带上它，`:21269`/`:21283`/`:21293`）—— 所以「设得上、读得回、复制得走」，**唯独布局与绘制路径没有任何一处读它** |
| 判定 | **遗留欠账**（AIR 有、我们无）。分类依据：`flash.text.TextFormat.underline` 是 AIR 的**已定义属性**，AIR 会渲染它 ⇒ 属对齐缺口，不是「AIR 没有所以算增强」。~~⚠️ AIR 侧未跑 `adl` 逐像素对照~~ ⇒ **2026-10-30 补测完毕，且 air 的画法与任何直觉都不同**（见下一行的「AIR 口径」） |
| **AIR 口径（2026-10-30 补测，`adl 51.4.1`，证据台 `as3compiler/temp/g28/`）** | ① **一条 1 设备像素**的横线，8/12/24/48/96 五种字号**全都一样**（AIR **不用**字体自带的 underline metrics —— 那会给出 `size/14`，@48 就是 3.4 px）；② 落点 `floor(2 + ascent + descent/2)`（12px `_typewriter` ⇒ **y=15**、24px ⇒ 25），`TextFormat.leading` 只抬行盒、**不移动**它；③ 横向覆盖该范围的**整个前进宽度**（含行尾空格），颜色取 run 自己的 `color`；④ 每个**视觉行**一条（硬换行 + 每一处自动换行）；⑤ **对布局零影响** —— `textWidth`/`textHeight`/`getLineMetrics` 有/无该 flag **逐位相同**；⑥ `underline=false` 的 run 把线**断开**（`htmlText` 读回 `"<U>ab</U>cd<U>ef</U>"`，两段）；⑦ `htmlText` 里没有被标签覆盖的文字**继承** `defaultTextFormat` 的 `underline`（`bold`/`italic` 同结论） |
| 影响面 | 纯文本表现层。**布局不受影响**（行高/断行不因下划线变化），所以既不影响命中测试，也不影响任何几何断言 —— 这也正是它一直没被发现的原因：**每一个属性断言都是对的** |
| 库侧处置（第三十一轮，2026-10-25） | **不走 `TextFormat.underline`**，改用 `getLineMetrics()` **逐行自绘**：`TextStyle.textDecoration`（取 `none` / `underline` / `line-through` / `overline`，默认 `none`，随 `inheritFrom`/`copy` 级联）→ `PaintKit.decorate(n)` 在 14 个 kind 的 `paint()` 末尾画。**为什么自绘是对的而不是绕行**：`getLineMetrics` 与文字绘制同源（同一套排版结果），所以线画在第几行、从哪个 x 起、有多宽，都跟字形**同一次**布局算出来；等编译器补上 underline 只是把 1px 线的工作交接回去，库侧的形状与像素位置不变 |
| 对编译器的主张 | ① `as_tf_html_emit_run` 把 `underline` 落到 run 上（现有 run 表已经是「begin, end, TextFormat」三元组，直接 `f->underline` 置 true 即可，不必加字段）；② `as_tf_paragraph`/绘制阶段按行画 1px 线（`getLineMetrics` 已有 `x/width/ascent/descent`，与 AIR 的落点一致）；③ `htmlText` 的 `<u>` **已经**解析到那个 bool（`:21193` `strcmp(nm,"u")==0`），缺的只是「传下去 + 画出来」 |
| **编译器侧落地（阶段三百四十二，v0.4.303）** | **画在我们自己的绘制 pass 里，不用 Skia 的 `TextDecoration`** —— 后者按 `fontSize/14` 与字面的 `underlinePosition` 画，与上表的 1px 口径**不可能**对齐。`sk_text_run` 加 `int underline`（`src/runtime.ts` 与 `vendor/skia_text_glue.cc` 两份**同序**，单元钉按字段名序列比对防漂移；**不进**段落缓存键，因为它不是排版输入）；新增生成侧 `as_tf_paint_underline(tf, canvas, ox, oy)`，在 `as_skia_textlayout_paint` **之后**、选区反色层**之前**调用（字形在上、选区也要盖住这条线）；先快出（基准格式与 run 表都没有下划线就直接返回），再把「哪些字节被下划线」解析成区间（run 上 `underline` **显式设置过**（`tag != 0`）就以它为准，没设过的 run 与空隙取基准格式），每行按行盒算 y（Skia 的 `fBaseline - fAscent` 比 AIR 的盒高半个 leading，故行偏移以第一行为基准），glue 用 `getRectsForRange(kMax,kTight)` 取每行前进框、按竖直中线匹配、画 `1.0f` 高矩形。**顺带修了两处**：① `getLineMetrics` 的行盒此前取「行首字符的 run」，实测应为「该行**最高**的 run」（12px 与 24px 混排报 `20/6 h=26`，与 run 顺序无关），新增 `as_tf_line_fmt()` 供两处共用；② `htmlText` 未被标签覆盖的文字此前丢 `bold`/`italic`/`underline`（`as_tf_html_set` 硬编码 `false`），改为与 `font/size/color/leading` 一样继承基准格式。**库侧可撤可不撤**：`PaintKit.decorate` 画在同源 `getLineMetrics` 上，形状与位置不变；要不要把那 1px 交接回运行时属库的取舍（**`line-through`/`overline` 仍必须自绘**，AIR 的 `TextFormat` 没有这两个属性）。口径全文 `as3compiler/docs/zh-cn/flash-text.md` §15，钉子 `as3compiler/examples/text-underline.as`（12 断言）+ `unit: display/Underline`（17 钉） |
| 证据落盘 | `probes/widgets/textfx`（**18 checks**：shadow/gradient/wrap/ellipsis/textArea 之外，新增 `underline` 与 `line-through` 的像素断言 —— 在**字形够不到的四空格空隙**里取样，并用同页一个无装饰节点做负例，才排除「这段像素其实是字形」）；变异 `probes/widgets/textfx/mutation.cjs` **8/8**（M6 不画、M7 画错位置、M8 忽略行首 `lm.x`） |
| 附带的增强（AIR 没有对应物） | `line-through` 与 `overline` **不在** `TextFormat` 里（AIR 的 TextFormat 无 strikethrough 属性）⇒ 这两档是**增强**，按 AGENTS.md §1.5 的要求 **opt-in**（默认 `none`，不写就与 AIR 同构）且**不静默**（未知拼写直接 THROW） |
| 状态 | ✅ **已修（阶段三百四十二，v0.4.303）**：`TextFormat.underline` 与 `htmlText` 的 `<u>` 都真的画出来了，口径逐条按上表 `adl` 实测；`as3compiler` 全量回归 **582/582** |

---

### G29 —— 样式字段 `overflow` **被接受、被校验、也进了布局引擎，但两侧画笔都不裁剪** —— ✅ **已判定：不是编译器缺口**（阶段三百四十三，v0.4.304）；缺的是**库侧消费**

| 项 | 内容 |
|---|---|
| 现象（实测，2026-10-26） | 在 `style` 里写 `overflow: "hidden"` 的 120×28 box 里放一个 200×28 的子件：**子件照样按 200px 画出来**（截图取样：`x 691..989`，即 200 逻辑 px），与 `overflow: "visible"` 的邻格逐像素同宽。`box` 自己的灰底被子件整条盖住 |
| 代码事实 | 字段是齐全的：`style/Style.as:69` `public var overflow:String`、`As3LayoutEngine.as:409 setOverflow()` 逐值校验（非法值 THROW）、`LayoutConstants.OVERFLOW_VISIBLE/HIDDEN/SCROLL` 三档。缺的是**消费端**：`kit/asaot/ui/PaintKit.as` 里 grep 不到 `overflow`/`clip`/`scrollRect`/`mask` 任何一处；`As3LayoutEngine.as:27` 的注释自己写着「overflow (stored only; clipping happens in the painter)」—— 画笔那一步从来没写 |
| 影响面 | **纯观感**：布局尺寸、命中测试、滚动位置全都不受影响（`overflow` 不改任何 rect），所以每一个几何断言都是对的 —— 这正是它一直没被发现的原因。反过来说，**用它当遮罩的写法会静默失效**：内容照旧溢出、盖住邻居 |
| 库侧处置（2026-10-26） | **不假装能演**：`style` 页的 overflow 一节改为「`overflow`: accepted, not yet painted」，两格故意做成一模一样，文案直说两条都是 200px 且指向本文档。同时给出**今天真能裁剪**的两条路：`scrollView`（viewport 自己裁剪）与 `image({ scaleMode: "cover" })`（`scrollRect` 裁切） |
| 另一条同源陷阱 | 同一格最初的写法是 `flexShrink: 0` + `flexBasis: 200`（因为「任何 flex 字段都会替换 item 的 base size」）。结果在 `overflow: hidden` 的父盒里，子件把那个 basis 落到了**错的轴**上：实测 `200×28` 的条子画成了 **200 高**（截图取样 y 506..805） |
| 对编译器的主张（**2026-10-30 收窄：①那一条作废**） | ① ~~原生画笔（`as_ui_*`，C++ 侧）~~ —— **`as_ui_*` 只存在于 `u1-prototype/`（旧的 Yoga 原型），当前库里根本没有第二个画笔**，两臂（AOT 与 `adl`）跑的是**同一份纯 AS3 `kit/asaot/ui/PaintKit.as`**，故这一条无对象；② 库侧 `PaintKit`/`UiNode` 用 `DisplayObject.scrollRect` 或 `mask` 做裁剪（**这两条路编译器早就给全了**，见下一行）；③ 钉子落在「同一个 200px 子件在 120px 父盒里，像素只画到 120」这条断言上 |
| **编译器侧取证（阶段三百四十三，v0.4.304）** | 十格双端**逐像素相同**（`as3compiler/temp/g29/`：`src/Main.as`…`src4/Main.as` 四份 `adl 51.4.1` 探针 + `ours.as`…`ours4.as` 镜像，父盒 120×28、子件 200×28，全部 `BitmapData.draw` 采样）：不裁剪对照 `x=20..219`；`scrollRect=(0,0,120,28)` → `20..139`（第 120 个像素在内、第 121 个在外）；`mask` 同尺寸形状 → 与 `scrollRect` 逐像素相同；孙件（`inner.x=50`）→ `70..139`（**整棵子树**都裁，不是只裁直接子件）；`BlurFilter(8,8)` 的**外溢被切掉**；`cacheAsBitmap` 先烘后裁边界不变；嵌套（外 120、内 `x=70` 宽 80）取交集 `90..139`；300 宽 `TextField` 子件 → `20..139`；跨界的 4px 描边只剩 `20..23`；**50% alpha 的绿遮罩不削弱内容**（仍 `0xFF0000`，二值模板口径）。⇒ **编译器侧无缺口**，`overflow: hidden` 今天就能在纯 AS3 里做出来。钉子：`as3compiler/examples/overflow-clip.as`（上表十格）+ `unit: render/OverflowClip`（6 条**作用域**钉子）；口径全文 `as3compiler/docs/zh-cn/skia.md` §6.16 |
| **库侧落地（2026-10-30，已完成）** | 计划里的写法只对了一半，实施时改了一处、加了两条钉子：① 窗口由 `UiNode.applyOverflowClip()` 在 **`arrangeSelf`** 里写（裁剪是几何，不是装饰），`hidden`/`scroll` ⇒ `backing.scrollRect = rect(0,0,absW,absH)`（`x/y` 恒 0 = 只裁不平移），`visible` ⇒ `scrollRect = null`；矩形缓存在 `extra["clipLast"]`，**只在两条边长变化时重写** —— 不只是为了 AGENTS §2.4 的「不许每帧分配」：`scrollRect` 的 setter **存的是拷贝**，所以「读回来比对」根本检测不出未变，必须自己留一份；② **边界从 padding box 改成 BORDER box**（原计划错了）：`box` 自己的 `background`/`borderColor` 画在**同一个 backing 里**，按 padding box 裁会把底色/描边一起削掉（`overflow:"hidden"` + `padding:8` 会让表面明显内缩）。CSS 能在 padding 边裁，是因为它把底色与描边画在裁剪**之外**；这里只有一颗 sprite，边框盒是唯一能让盒子看起来还像个盒子的边。代价是子件仍可画进 padding/border 区 —— 而这正是「裁到盒子为止」的正常预期；③ 三条后果都写进了 `style` 页正文与代码注释：**命中测试跟着裁**（`as_pick_hit_m` 走同一窗口 ⇒ 溢出的子件不再可点，与 CSS 一致）、**节点自身的 box shadow 也被裁**（阴影是 backing 内的滤镜 ⇒ 两者都要就挂在 wrapper 上）、**圆角不参与裁剪**（`scrollRect` 是矩形；异形才需要 `mask`）；④ 判定用 **`lastStyle.overflow`（本节点自己的声明）**，不是 `resolved.overflow`：这套级联**每个字段都沿父链解析**，祖先的 `hidden` 会落到后代的 resolved 上；照 resolved 裁，就会给作者没要求裁剪的节点装上窗口，而恰恰有两个节点自带 `scrollRect` —— `scrollView` 在**内容节点**上用它滚动、`image({scaleMode:"cover"})` 用它裁切，`scrollRect` 是**单槽不是栈**，第二个窗口会把它顶掉。CSS 也不继承 `overflow`；今天没有任何 kind 默认值设它，所以「作者自己的 refinement」就是全部真相；⑤ 钉子 `probes/widgets/clip`（已进 `tools/gates.cjs` 名单）：三行同尺寸 120×28 盒子各装一条 200×28 条子，`hidden`/`scroll`/`visible`（**对照组**），断言 = 窗内像素 + **窗外 4px 像素**（牙）+ 子件 rect（裁剪不是缩尺寸）+ `scrollRect` 恰为 `(0,0,120,28)` + 缓存矩形不重分配 + **窗内点击到达 / 窗外点击不到**；⑥ 变异已实测：删掉 `arrangeSelf` 里那一行 `applyOverflowClip()`，**6 条断言全红**（两处窗外像素变回条子色、两条 `scrollRect` 检查、缓存同一性、以及窗外点击数 1→2），随后已还原 |
| **顺带量到的独立残差（已入编译器 `遗留待开发`，与 G29 无关）** | 裁剪边恰为 `.5` 时 AIR 用**银行家舍入**（`100.5→100`、`120.5→120`、`122.5→122`、`121.5→122`、`123.5→124`），AOT 走 Skia `clipRect`（半上入）⇒ 整数部分为**偶**的那一半 `.5` 场合**多画 1 设备像素**。整数几何、`.25/.75/.9` 等非 `.5` 小数**逐位相同** ⇒ 对本行「120 vs 200」这类判据零影响 |
| 状态 | ✅ **已结案**：编译器侧**不是缺口**（阶段三百四十三，v0.4.304 —— AOT 与 `adl 51.4.1` 十格**逐像素相同**，子树裁剪两条路 `scrollRect` / `mask` 都在）；**库侧消费已于 2026-10-30 落地**（上一行），`style` 页的 overflow 一节从「accepted, not yet painted」改为「画到哪儿停」，演示两格现在**真的不一样**。⚠️ 证据等级：**本轮已经补上 AIR 臂的逐像素取样**（旧登记的「AIR 臂未实测」作废），两臂也确实共用同一份 `PaintKit.as` —— 推论与实测现在同向 |

---

### G30 —— `cacheAsBitmap` 子树内容变化走「完整重绘」而非 `bake_patch`（脏矩形增量被 `Graphics_clear` 的完整失效抹掉）—— ✅ **已完成（增强 · 后端性能优化，v0.4.343 / 阶段三百七十八）**

| 项 | 内容 |
|---|---|
| 现象（实测，2026-11-06） | asaotui 探针 `probes/widgets/repaint-boundary`（动态相位）：给 `stable` 设 `backing.cacheAsBitmap = true`，随后改其子节点 `s1` 的 `background` 颜色（`Dirty.VALUE` → `Style.diffFlags` 只 `f&4` 纯 paint，不触发 arrange ⇒ 不重设 `backing.x/y`）。`ASC_BAKE_TRACE=1` 显示改色后 `stable` **既无 `bake_patch` 也无 `bake_rebuild`**——走了「完整重绘」分支（`_dirty_full`，该分支无 trace）；像素层 `.done=PASS` 证明 bake surface 确实更新了。即 cacheAsBitmap 的**边界隔离**收益已生效（surface 未重新分配），但**增量重烘焙**收益（只重绘脏矩形）被抹掉 |
| 代码事实 | `bake_patch`（`emit.ts` Stage C）触发条件 = `o->_render_dirty && !o->_dirty_full && 无 filter && _cache_surface != NULL`；精确脏矩形只由 `as_mark_dirty_rect` 产生，且只有 `Graphics` 的自包含形状（`drawRect`/`drawCircle` → `as_gpath_mark_rect`，`emit.ts:22214`）走这条路。但 asaotui 的 `PaintKit.drawBox`/`drawBoxFor` 改色是 `g.clear()` + `beginFill` + `drawRect`：`Graphics_clear`（`emit.ts:22651`）第一句 `if (g->_owner != NULL) as_mark_dirty(g->_owner)` 先把 owner 标 `_dirty_full = 1`，随后 `drawRect` 的 `as_gpath_mark_rect` 走到 `as_dirty_merge`（`emit.ts:29369`）见 `_dirty_full` 已置位直接 `return`，不再窄化 ⇒ 冒泡到 cacheAsBitmap 边界的是 `_dirty_full`，走「完整重绘」分支 |
| 判定 | **增强（后端性能优化，语义不变）**。完整失效本身语义**正确**（只是保守）；`bake_patch` 增量是「我们的 AOT 后端」独有的内部优化，AIR/adl 的 `cacheAsBitmap` 是黑盒、无可对照口径 ⇒ 归「增强/工具链」，非「遗留欠账」。因为是**内部优化**（输出像素不变、不新增对外能力），不涉及 opt-in / 静默报明 |
| **对编译器的主张（核心改动两处）** | `Graphics_clear` 里把 `as_mark_dirty(g->_owner)` 换成**旧 bounds 的精确脏矩形**：`if (g->_owner != NULL && g->_has_b) { double half = g->_max_sw * 0.5; as_mark_dirty_rect(g->_owner, g->_bl - half, g->_bt - half, g->_br + half, g->_bb + half); }`。**为什么可行**：clear 的 dirty 标记在 `g->_has_b = 0`、`g->_max_sw = 0.0` 重置**之前**执行，所以 `_has_b`/`_bl/_bt/_br/_bb`/`_max_sw` 仍是旧内容（含 stroke spread）的累积值；旧内容被清除 = 旧 bounds 区域需重绘（擦除），后续 `drawRect` 的新 bounds 在 `as_dirty_merge` 里与它合并成「旧 ∪ 新」的有限 AABB ⇒ 走 `bake_patch`。**第二处（实测补充，2026-11-06）**：asaotui `UiNode.paintSelf` 每帧无条件写 `backing.alpha = 1.0`，而 render-input 标量字段写尾（x/y/rotation/scaleX/scaleY/alpha/visible）无条件 `as_mark_dirty` ⇒ 同样把精确脏矩形抹成 `_dirty_full`。修复：标量字段写点加「值不变就不标脏」变化检测（RHS 副作用先 hoist；指针/boxed 字段保持无条件标脏），asaotui 侧 `backing.alpha` 改「值变了才写」 |
| 边界正确性 | ① clear 空 graphics（`_has_b = 0`）→ 不标 dirty（无内容变化，比原 `as_mark_dirty` 更精确）；② clear 后接 `moveTo`/`lineTo`（无界路径）→ `as_gpath_mark` 仍走完整失效，与精确脏矩形合并后退化为 `_dirty_full`（语义正确）；③ `as_mark_dirty_rect` 同样 `ASC_dirty_epoch++`（Present-skip 不受影响）并逐祖先 `as_bounds_xform` 变换（脏矩形正确落到 cacheAsBitmap 边界的局部空间） |
| 验证方式 | 改完后 `ASC_BAKE_TRACE=1 ASC_NO_OPEN=1` 跑 `asaotui/probes/widgets/repaint-boundary`（动态探针），改 s1 颜色后 `stable` 应出现 `bake_patch`（含 clip 矩形），且 `bake_rebuild` 次数不增长（surface 不重新分配）。当前 A/B 证据：`asaotui/temp/rb-ab/bake-A-no-cache.log`、`bake-B-cache.log`、`bake-dyn-cache.log` |
| 状态 | ✅ **已完成（v0.4.343 / 阶段三百七十八）**：核心改动**两处**——`Graphics_clear` 精确脏矩形 + render-input 标量写点变化检测，外加 asaotui 侧 `backing.alpha` 有条件写（**修正**了「asaotui 侧无需改 paint」的原判断，实测需改）。`ASC_BAKE_TRACE=1` 探针验证 `bake_patch` 出现；全量 `node test.ts` **636/636** |

### G31 —— 12pt 下 `A` 后面的空格被画**窄 2px**（词距随字母漂），文档正文读起来像连字 —— ⚠️ **已精准定位：AIR 的 advance 是整数值（GDI），Skia 的 kSlight 留分数**

> **本条复核过三次。** ① 「空格整块消失」**不成立**（放大截图当量具的误读）；
> ② 「整行总宽与 AIR 相等 ⇒ 只有空格错」**也不成立** —— 用逐串两臂探针（`temp/g31w/`）量到 `1` 这类字形同样偏小；
> ③ 现在有**逐字号 × 逐字形的两臂实测**，结论是**字形 advance 的量化口径不同**：AIR 给整数，Skia 的 `kSlight` hinting 留分数。

| 项 | 内容 |
|---|---|
| 实测（A/B，`temp/g31w/run.cjs`，Arial，`autoSize = LEFT`） | 无空格串**逐项相等**：`A` 11=11、`i` 7=7、`W` 15=15、`AAAA` 32=32、`iiii` 16=16、`WWWW` 48=48、`Xy` 16=16、`Ab` 18=18、`Abox` 30=30 ⇒ 多数常用字形**已经对齐** |
| 实测（同探针，分歧项） | `11`：AIR **18** / 我们 **17.11**（每个 `1` 6.555 vs 7）；`A `：14 / **13.34**；`A  `：17 / 16.34；`A box`：33 / 32.34 ⇒ **差异不止空格**，只是空格最显眼 |
| 空格逐字号（同探针） | AIR：11pt **3** / 12pt **3** / 13pt **4** / 14pt **4** / 16pt **4** —— 恰为 `round(0.278 × size)`（Arial 的 space 是 278/1000 em）；我们：2.39 / 2.34 / 3.28 / 3.23 / 3.12（Skia hinted 的分数） |
| 关键对照：总宽 | 12pt `A box` AIR 33 / 我们 32.34；`A card is a box` 79 / 78 ⇒ 「近似相等」掩盖了**逐字形**的分歧 |
| 与换行无关 | 同一串在「不换行」与 `wrap=408` / `wrap=200` 下首行间隙逐项相同 ⇒ 不是断行或尾随空白裁剪 |
| 与库无关 | 全部来自**裸 `TextField`**，不经 `asaot.ui` 任何代码 |
| 已试方案 ①：`kNone` hinting | 改 Skia 的 `TextLine.cpp` / `OneLineShaper.cpp`（都硬编码 `kSlight`）⇒ 空格间隙变 4px（**G31 的表象修好**），但所有字形的 advance 回到未量化值 ⇒ 整串宽度整体漂移（`A box` 29→30、`A card is a box` 79→78），**不是纯改善** |
| 已试方案 ②：`kNone` + `setLinearMetrics(true)` | `textWidth` 全线上浮约 12%（16→18.0039、19→20.34、22→22.67，AIR 是 16/19/22）⇒ 更差；两个开关不可叠加 |
| 已试方案 ③：`TextStyle::setWordSpacing` 补偿（**代码已回滚**） | **不可行，两条独立原因**：① SkParagraph 只对「空格后紧跟非空格」应用 wordSpacing（`ParagraphImpl` 的 `wordSpacingPending` + `soFarWhitespacesOnly`），**行尾空格**（`textWidth` 量的正是它）永远拿不到；② 修正量无法在本地求出 —— `SkFont::measureText(" ")` 报 **3.0**（正好等于 AIR），而段落自己推进 **2.34**，没有任何本地测量能给出这个差 |
| 判定 | **后端保真缺口（遗留欠账）**：AIR 有、我们没有。但根因是**渲染后端的 hinted 度量口径**，不是某个可调参数 |
| 真正的修法（未做） | 在 Skia 内把 hinting 改成「整数化 advance」（改 `TextLine.cpp` / `OneLineShaper.cpp` 的设置并在簇级取整），使每个 glyph 的 advance 都落到整像素 —— 这是**全文本排版的量化改动**，须按 `vendor/skia/patches/README.md` 立补丁并全量验证，不能当参数改 |
| 库侧是否绕路 | **不绕**。文档照旧写 `"A …"`，不换词、不插 NBSP |
| 复现 | `node temp/g31w/run.cjs`（一条命令两臂并排）；历史视觉探针 `node probes/g31-space/run.cjs` |
| 状态 | ⚠️ **已精准定位（逐字形 advance 量化口径），未修**（2026-11-07 三度复核，两臂逐项数据；`as3compiler` 未因此改动） |

### G32 —— `TextFormat.letterSpacing` 被接受但**完全不参与排版**（静默无效）—— ✅ **已修（阶段三百八十六，v0.4.353）**

| 项 | 内容 |
|---|---|
| 现象（修前） | 设 `TextFormat.letterSpacing` 对 `textWidth`/`textHeight`/绘制**没有任何影响**：`emit.ts` 把该字段存了、复制了、比较了，但 `as_tf_paragraph` 只把 `size/bold/italic/leading/color/font` 交给 shim，`sk_text_run` 也没有这个字段 |
| 误判风险 | 曾登记为「待实测确认（仅代码事实）」；实测后确认 **AIR 侧生效**（`adl` 的 `abcd` 在 ls 0/2/4 下是 31/39/47）⇒ 是**我们没接**，属 AGENTS §1.5 的**遗留缺陷**，不是增强项 |
| 修法 | 全链按**像素**直通（AIR 的 `TextFormat.letterSpacing` 是 px，SkParagraph 的 `TextStyle::setLetterSpacing` 由 `Run::addSpacesEvenly` 逐簇加上，同为 px，接缝处不做换算）：`TextFormat.letterSpacing` → `sk_text_run.letterSpacing`（C 侧 `runtime.ts` 与 C++ 侧 glue 两份结构同步）→ `TextStyle::setLetterSpacing`（富文本 run 与单样式 flat **两条路径都要**）→ `TextField._para_ls`（**进段落缓存键**，否则改了字距仍复用旧排版） |
| 实测（A/B 修后，`temp/g31w/`） | `abcd`：31 / **39** / **47**；`abcdefgh`：55 / **71** / **87**（ls 0/2/4）—— 两臂**逐项相等**，增量 = 字符数 × 字距，与字形无关 |
| 回归钉 | `examples/text-letterspacing.as`（关系式 `Δwidth = 字符数 × letterSpacing` + 活体编辑路径）；`test/unit/display.ts` 四组：读入本地、写到 run 与默认 run、进缓存键、两个构建器都按 px 直通；`sk_text_run` 两侧结构同步钉扩到 10 字段并新增 `letterSpacing` 位次 |
| 库侧 | `asaot.ui` 目前未使用 letterSpacing，故修复前无可视缺陷 —— 但这是**静默降级**，现已被能力补齐 |
| 状态 | ✅ **已修（阶段三百八十六，v0.4.353）**；`as3compiler` 改动 = `src/emit.ts`、`src/runtime.ts`、`vendor/skia_text_glue.cc`、`test/unit/display.ts`、`test/examples.ts` + 新示例 |

### G33 —— 单行文本的**行高被算成 `fontSize`**（AIR 是 ≈1.25×），居中文字上移 1.5px、多行段落整体偏矮 —— ⚠️ **已定位：AIR 用的是 GDI hinted 的整数量度，无法从 Skia 度量推导**

| 项 | 内容 |
|---|---|
| 实测（A/B，Arial 单行 `"Xy"`，`autoSize = LEFT`） | `height / textHeight / textWidth`：12pt AIR **19 / 15 / 16** 我们 **16 / 12 / 16**；14pt AIR **20 / 16 / 19** 我们 **17 / 13 / 19**；16pt AIR **22 / 18 / 22** 我们 **19 / 15 / 22** ⇒ **宽度全对，只有高度差恒定 3px** |
| 影响面 | 垂直居中就是 `(rowH - h) / 2`：26pt 行里 12pt 文字 AIR 落 **77.5**、我们落 **79**（`probes/widgets/choice` 原先就红在这里）；多行段落每行矮 3px |
| 复现 | `node temp/air-text-h/run.cjs`（同一仪器两臂：AIR `mxmlc` → `adl`，我们 `--air-app`） |
| 代码事实 | 我们走 `sk_air_line_metrics` 的 `round_half(ascent) + round_half(descent)`（Arial 12pt 得 9+3=12）；Skia 报的**整盒**（ascent+descent+lineGap）是 14/15/17 |
| 已试方案（**代码已回滚**） | 把 model 改成「整盒 + 1」⇒ **Arial 三档全中**（14/15/17 → 15/16/18），`height/textHeight/textWidth` 与 AIR **逐项相同**；但它是**拟合不是规则**：Monaco 12pt 的 AIR 行高是 **15**，而它的整盒是 **16.002** ⇒ 同一公式给 17。Arial(15/16/18)、Monaco(15)、Times(12)、Helvetica(12)、Courier(12) **没有任何单一公式同时成立** |
| 判定 | **后端保真缺口（遗留欠账）**。AIR 的数字来自 GDI 的 hinted 整数量度（Flash 经典值：Arial 12 → 行高 15），Skia 的 `SkFontMetrics` 给的是另一套（且 Arial 走 typo 而非 usWin）⇒ **不可推导** |
| 可能的修法（未做） | 要么按「字体族 × 字号」实测建表（对齐彻底，但要覆盖所有面）；要么在 Skia 侧取 usWin 度量 —— 需先确认 face 接口能否拿到 `usWinAscent`/`usWinDescent` |
| 库侧是否绕路 | **不绕**。居中一律 `(row - h) / 2`，不写死偏移量 |
| 状态 | ⚠️ **已定位（2026-11-07 三档实测 + 反例），未修**；回滚后 `as3compiler` 无残留改动 |

### G34 —— `TextField` 的**渲染边界不套用 autoSize**：文字一变长，第一次重画就被按**旧宽度**建的烘焙面裁掉（末字/末段"晚一点才出现"）—— ✅ **已修（阶段三百八十七，v0.4.354）**

| 项 | 内容 |
|---|---|
| 现象（2026-11-08 报） | 左侧换页后，标题/正文的**新**文字第一次画出来时**右端被切**（只剩前一段），下一次重画才完整。与用户两帧截图一致：同一行、同一位置，只是短了一截 |
| 先排除的方向 | **不是**库侧 `measureField` 的测量缓存：缓存命中只表示"文本没变、可跳过重写"，而每次渲染都发生在写入之后；也**不是**"跳过无变化的呈现"（`ASC_NO_PRESENT_SKIP=1` 仍复现） |
| 最小确定性复现 | `node temp/repro-bake/build.cjs`（`temp/repro-bake/Main.as`）：`autoSize=left` 的 TextField 放在**会被 auto-bake** 的 Sprite 里，心跳图形让窗口每帧 present（22 帧后烘焙面已就位）；**同一个 timer 回调里**改文字后连做两次整舞台 `bd.draw`，中间不插帧。读数 `DRAW1 ink.right=49 / DRAW2 ink.right=358`（旧文本 `"ab"` 的盒宽 30，落在 x=20 ⇒ 只能画到 50；新文本宽 338）⇒ 第一次重画**只画出前 30px**，第二次完整；连跑多次逐项同值 |
| A/B（同一 exe，只改环境） | `ASC_NO_AUTO_BAKE=1` ⇒ `DRAW1=358`（不再裁）；`ASC_NO_PRESENT_SKIP=1` ⇒ 仍 `DRAW1=49` ⇒ 元凶是**自动烘焙** |
| 代码事实 | `tf.text = …`（`TextField_set_text`，`emit.ts:25934`）只作废段落，**不动** `_fieldWidth`；`_fieldWidth` 由 `as_tf_apply_autosize` 更新，而它只在**绘制**（`emit.ts:30532`）与 `width/height`（`as_do_extents`，`emit.ts:29095`）里被调用。两个**算盒**的入口都只读裸 `_fieldWidth`：`as_bounds_walk` 的 TextField 分支（`emit.ts:29006-29013`）和 `as_render_bounds` 的 TextField 分支（`emit.ts:29189-29203`，其注释自己写明"这块盒专用于烘焙/滤镜面尺寸与父级并集"）⇒ 自身与父级的烘焙面都按**上一段文字**的宽度建，画进去的却是新文字 ⇒ 右端被裁 |
| 为什么库是触发者、不是责任方 | 库写 `.text` 之后依赖 autoSize（AIR 允许：`width`/`getBounds` 立刻反映新盒，`adl 51.4.1` 实测见 `emit.ts:29088-29094` 的注释与 `temp/tfswc` 6/7）⇒ 每次改文字都踩中。同一份库代码在 AIR 上无此现象 |
| 修法（已落地） | 两个 TextField 分支在读 `_fieldWidth` 之前各加一行 `as_tf_apply_autosize(tf);`（与 `as_do_extents` 里既有的那一行同因）。修后同一复现程序 `DRAW1=358 / DRAW2=358`。落地提交 `99e1523`（阶段三百八十七，v0.4.354），随行钉子 `examples/tf-grow-bake.as` + `unit: render/TextFieldBoundsAutosize` |
| 回归证据（补丁临时在树上时） | `asaotui` 全量门 **70/70 PASS（515.6s）**：`layout-check text half`（133 检查）、`layout-check visual half`、`gallery tour` 60 页手算矩形、`widgets/textfx`、`widgets/static-layer`、`descriptor DPI A/B`、G19/G20/G21 的 AIR 逐项对照均绿；`examples/tf-autosize-empty|tf-scale-metrics|textwidth-trailing` PASS，`textfield-dyn-set` 全检通过，`textfield-align` 无光栅后端跳过（后两条本机需要 `--cc clang`，测试框架默认 `cc` 不在 PATH） |
| 与 G31/G32/G33 的区别 | 那三条是**度量口径**（宽度数字本身不对）；这条的**数字全对**，错的是"用哪个宽度去建烘焙面" |
| 状态 | ✅ **已修（阶段三百八十七，v0.4.354，提交 `99e1523`）**：`node test.ts` 651 tests / 629 pass / 19 fail / 3 skipped（19 个失败 = 上一阶段同一批，8 个失败示例在未打补丁的树上复跑同样全红）；`asaotui` 门 70/70 |
### G35 —— 交互期**帧成本被 GC 长暂停吞掉**：窗口拖拽时 `describe`/`reconcile` 从 ~2ms 涨到 22–32ms，最坏 `69ms/帧`（14fps）—— ⚠️ **已定位，未立项（运行时 GC 策略，非语义缺口）**

| 项 | 内容 |
|---|---|
| 现象（2026-11-08 报） | `ui-demo/air-gallery` 的 `live` 页（22 行情 + 22 sparkline，10Hz tick）在 AOT 原生 / `--gpu gl` / web 三臂只有 15–60 帧，AIR 臂流畅；**最省事的复现是对窗口做 resize** |
| 真实条件 | 高分模式（`ASC_DISPLAY_HIGH=1`，manifest 从 `GalleryApp.build.json` 派生，不手抄）：1000×700 逻辑 = 1501×1050 物理，150% 缩放 |
| 复现（真实窗口，非改 stage） | `temp/perf-live/resize.cs` 的 `SetWindowPos` 驱动（40 步 × 25ms，820–1080 物理宽循环）+ `temp/perf-live/ab-hud.cjs`；读数取自 **app 自己的 FPS HUD**（客户区右上角像素抓取，`FromRight`） |
| 读数（HUD 截图） | 静止 **60 fps / 16.8 ms / max 27**；拖拽中最坏 **14 fps / 69.0 ms / max 122**（同一串中途还有 43 fps / 23.1 ms / max 104） |
| 两侧拆账（`UiApp.profile` + 自量帧间隔） | **光栅+呈现（rest/frame）11–15ms，全程稳定** ⇒ 崩点不在后端；AS3 侧每帧 0.6–27ms 且忽高忽低，`rnd` 与 `rec` **同涨同落**（最坏同帧 23ms / 32ms） |
| 先排除的方向（都已实测否掉） | ① `DocsWrap` 换行缓存冷启动：每次 describe 只有 40–70 次 `widthOf`（单价 ≤0.027ms，合计 ≤1.9ms），且存在 `wrapcalls+=0` 却 `doc=15ms` 的样本；② `TextField.textWidth` 单价：同串 0.005 / 新串 0.027 / 增长前缀 0.009 ms；③ 页面构建器：`DocsCatalog.sections()` = **0ms** |
| 实测真因 | 堆在 **5MB ↔ 27MB 每秒锯齿**一次，全量回收 **avg 3.8 ms / max 26 ms**（`System.gc` ×10）；坏帧精确落在 mem 高位样本上（`mem=25MB → rec=31.7ms` 同帧）。拖拽时 describe 频率翻倍 ⇒ 分配速率翻倍 ⇒ 回收更密，长暂停直接落进 `describe`/`reconcile` |
| FPS 面板本身 | 静止 **+0.4ms（两边都 60fps）**，不是负担；但拖拽中把 as3/帧从 **5.5ms 抬到 12.8ms**（2.3×），且 `desc+` 合计几乎不变（84 vs 78）⇒ 它不产生渲染工作量，只是**把堆更快推到回收阈值**（mem 均值 13→16MB） |
| 为什么是「runtime 策略」而非语义缺口 | 语义、数字、API 全对；缺的是**分配量 → 回收频率 → 单次暂停**这条链上的预算/分代/sweep 策略（`docs/zh-cn/gc.md` §4.2.1 的增量标记已有，sweep 与整堆收集仍是同步的） |
| 状态 | ⚠️ **部分缓解，未验证**：编译器侧 **v0.4.356（提交 `0a7a962`）** 已落地 `System.gc()` 帧边界 defer（不再 mid-frame 停机）+ 增量切片墙钟封顶（`ASC_GC_TIME_BUDGET_MS` 默认 3ms）。堆锯齿/分配开销（根在 G36）与 `gc_mark_roots`/`gc_finish_cycle` 一次性步骤仍未动 |
| 编译器侧进展（2026-11-08，A/B 实测） | 旧 v0.4.355 vs 新 v0.4.356（40 步×25ms resize，60 sample/臂，`temp/perf-live/gc-ab.cjs`）：`as3/frame` max **14.5 / 16.1** ms、p95 12.5 / 11.1、avg 3.3 / 3.3；fps min 37 / 35；mem max 24 / 31 MB。**两臂均未复现本条记录的 22–32ms / 69ms 坏帧**，差异在单次运行噪声内 ⇒ 改动是「部分缓解」，未被证明消除坏帧；封顶也未覆盖 `gc_mark_roots`/`gc_finish_cycle` 一次性步骤 |
| 证据文件 | `temp/perf-live/{hud-00-rest,hud-04-drag,fast-38-drag,fast-40-drag}.png`（HUD 截图）、`perf-live.txt`、`ab-off.txt` / `ab-on.txt`（A/B 原始采样）、`DocsView.as.orig` / `DocsWrap.as.orig` + `api/*.instr`（临时插桩与还原） |

---

### G36 —— **每个对象/字符串的分配开销过大**：类实例 ≈110B + 8B/字段，5 字符字符串 ≈200B —— ⚠️ **已定量，待上游（编译器仓库有其它工作，暂不立项）**

| 项 | 内容 |
|---|---|
| 为什么值得单独立案 | G35 把帧损失归到「堆锯齿 + 26ms 全量回收」。本节回答**垃圾从哪来**：不是数据，是**每个对象本身的固定开销**。同一份 UI 在 AIR 上不颤，差的就是这一项 |
| 计量方法 | `System.totalMemory` 在 Windows 上有一个陷阱：它**只在新堆段提交时跳变**（先拿 8MB `ByteArray` 标定：报 **8192 KB**，准）。所以不能按散件量；方法是**留引用 + 放大到 2 万件**：`temp/perf-live/Main.as` 的 `unit()`，每项 20 000 个全留在一个数组里，不被回收 |
| 实测单价（AOT 原生 / `clang -O2`，高分模式） | `Length`（2 字段）**139.8 B**；`Size`（2 引用）**251.9 B**；`Edges`（4 double）**284.0 B**；`StyleRefinement`（~30 可空字段）**1070.7 B**；`text("hello", …)`（1 个 TextNode）**654.4 B**；字符串 `"b" + i + ":p3"`（5 字符）**281.5 B** |
| 拟合 | 类实例 ≈ **110 B 固定 + 8 B/字段**（`Length` 2 字段 = 140、`Size` = 252、`Edges` = 284、`StyleRefinement` 30 字段 = 1071 均落在线上，且每对象带 vtable 引用）；字符串 ≈ **200 B 固定 + 字节** —— 一个 5 字符串 281 B，即 56 字符的键就要 280 B |
| 一次 describe 的总量 | live 页 **408 个描述节点 = 558–571 KB**（`start` 页 203 节点 = 220 KB，≈1.1KB/节点 + ~100KB 固定）；其中 **demo 的数据构建 `DocsCatalog.sections()` 只占 2 KB**，剩下的全在「数据 → 节点」那一步 |
| 账目对得上 | 408 节点 ≈ 265 KB（节点本体 650B）+ 114 KB（每节点 key 字符串 280B）+ 56 KB（`Length`）+ 43 KB（`StyleRefinement`）+ 14 KB（`Size`/`Edges`）≈ 490 KB，与实测 558 KB 同量级 |
| 与 AIR 的差距 | AIR/AVM2 的一个对象约 24–48 B、短字符串约 40–64 B ⇒ 同一棵树 AIR 只要 ~60–90 KB。分配量差 6–9 倍，回收频率与暂停自然差同量级 |
| 库侧能做的（已做，见下） | `Length.px/pct` 共享实例（全库只有构造函数写 `unit`、`value` 从无赋值 ⇒ 实例事实上不可变）—— 能拗回约 10%，扭不动根本 |
| 状态 | ⚠️ **已定量，暂不立项**（用户 2026-11-08：编译器仓库此刻有其它工作在进行）。本条是给上游的**可复现数据**；立项时以 `temp/perf-live/Main.as` 的 `unit()` 为验收尺 |

---

### G37 —— 闭包捕获**接口类型**的变量时，生成的 C 把结构体当指针（编译失败），env 分配器的局部量还会撞捕获名 —— ✅ **已修（编译器阶段三百八十九，v0.4.360）**

| 项 | 内容 |
|---|---|
| 现象（2026-11-09 报） | 给 `I18n.followEnv(env:Env)` 写回调：`return env.subscribe(function (d:int):void { var tag:String = env.locale; … });` ⇒ `as-aot` 的 C 能生成，但 `clang` 编译失败 |
| 报错原文 | `Main.c:48382:22: error: operand of type 'asaot_ui_Env' (aka 'struct asaot_ui_Env') where arithmetic or pointer type is required`，行内容为 `gc_mark_ptr((void*)e->env);` |
| 最小复现（与库无关，13 行） | [`reviews/g37-closure-iface/Repro3.as`](reviews/g37-closure-iface/Repro3.as)：`function follow(e:IEnv):void { e.subscribe(function (d:int):void { trace(e.locale + d); }); }`，配一行接口与一行实现类。`node src/index.ts … ` ⇒ **7 条 clang 错误**（`operand of type 'IEnv' …`、`redefinition of 'e' with a different type: '_fn0_env *' vs 'IEnv'`、`no member named 'mark' in 'struct IEnv'`） |
| 触发条件（**原判断已修正**） | 原记「必须是把闭包当实参交给捕获对象自己的方法」。**不成立**：`Repro.as`/`Repro2.as` 能编过，是因为那里的 `t:IThing` 是**顶层变量**（模块级、非捕获），不是「接口型局部量被捕获」。只要**闭包捕获的是接口型的局部量或形参**就会踩中（`temp/g37/T1.as`：13 行、只读一次 `v.locale`，同样 2 条 clang 错误）。两个独立缺陷叠加才让 Repro3 报 7 条 |
| 生成的 C 哪里错了 | ① 闭包 env 结构体里该捕获字段的类型是 **`struct IEnv` 值**（接口在 C 侧是 `{ void* obj; <Iface>_vtable* vt; }` 结构体），但 `gc_mark_ptr` 按**指针**发成 `gc_mark_ptr((void*)e->f)`；② `_fnN_env_make` 的形参表就是捕获名本身，而 env 指针局部裸写 `e`，`function follow(e:IEnv)` 于是让 `IEnv e` 与 `_fn0_env* e` 同域，后续 `e->field` 全写进形参结构体 |
| 修法 | ① `captureMarkKind` 为 `interface` 单独返回 `'iface'`，统一走新助手 `emitCaptureMark()` 发 `gc_mark_ptr((void*)(e->f).obj)`（类字段与 Vector 接口元素早就是这么标的）；② env 局部改名为保留拼写 `_envp` 并登进 `isGeneratedLocalName`，**形参名不动**（它同时是 env 字段名来源） |
| AIR 对照（硬判据） | **`adl`/`mxmlc` 接受同一形状**：`D:/Adobe/Flex_Sdk/AIRSDK_51.4.1/bin/mxmlc.bat -output=Repro3Air.swf Repro3Air.as` ⇒ **成功，661 字节 SWF**（`reviews/g37-closure-iface/Repro3Air.as`，日志 `mxmlc3.log` 同目录）。按 AGENTS.md §1.5，`mxmlc` 能编而我们编不过 = **遗留缺陷**，不是「增强」 |
| 修后对照 | 同一份程序（`reviews/g37-closure-iface/AotRun.as` vs `AirRun.as`，后者用 `File` 落盘取证因为 `adl` 的 `trace` 不进 stdout）两臂输出**逐行相同**：`start` / `cb zh-CN1` / `end`（见同目录 `air-result.txt`） |
| 验收 | `examples/closure-iface-capture.as`（参数 / 局部 / 嵌套 / GC 存活 / cell 五形状）+ `unit: emit/ClosureIfaceCapture`（14 钉）；全量 `node test.ts` **660 / 638 / 19 / 3**，失败集与基线（`temp/node-test-388b.log`）**逐条相同** |
| 库侧现状（可撤回的绕路） | `I18n.followEnv` 当前是**静态字段 + 静态回调**（`_env` + `onEnvChanged`）。那不是绕路了：订阅时不分配闭包对象，本来就该这么写。**要不要改回闭包由库侧自己决定**，编译器这边已不再限制 |
| 状态 | ✅ **已修（编译器阶段三百八十九，v0.4.360，提交 `f83b586`）**；口径全文 `as3compiler/docs/{zh-cn,en}/gc.md` §6.21 + `c-naming.md` §7 |

### G38 —— `String.length` / `charCodeAt` / `charAt` / `indexOf` / `substr` 对**非 ASCII** 是 **UTF-8 字节偏移**（AS3 是 UTF-16 码元）—— ✅ **上游已修（阶段三百九十，v0.4.361）：索引改按 UTF-16 码元，存储仍 UTF-8；库侧字节游标已迁回自然写法**

| 项 | 内容 |
|---|---|
| 现象（2026-11-09 报） | `"行令由应用自身…"`（60 个汉字）的 `.length` 是 **180**；`charCodeAt(0)` 回的是首字节 **0xE8**，不是 `0x884C`。于是任何 `charCodeAt(i) >= 0x2E80` 式的 CJK 判断**永远为假**，任何 `substr(i, 1)` 取字符会切在 UTF-8 序列中间 |
| 根因位置（上游源码） | `runtime.ts` 的 `as_str_charCodeAt` 为 `return (unsigned char)s[i];`，`as_str_charAt` 只分配 2 字节并拷贝 1 字节，`length`/`indexOf` 直接是 `strlen`/`strstr` 指针差。上游自己已把这条登记在 `emit.ts` 的 `displayAsPassword` 注释里（"this runtime models strings as UTF-8 BYTES (String.length/charCodeAt/indexOf are byte offsets …) registered limitation"） |
| 在库里造成的真实缺陷 | `ui-demo` 的中文折行第一版按 `charCodeAt(i)` 判 CJK、按字符切片：**一个汉字都没认出来**，每个中文段落变成一整条「词」，`DocsMain` 的 zh 扫描报 `61 页 / 71 个块` 的行画得比盒子宽（实测最宽 `1432pt` 画在 `678pt` 盒子里，`b2:p1 paints 757.22pt` 等）|
| 库侧绕法（~~已落地，不是修复~~ → **已被下面的「修复」取代，仅作历史记录**） | `ui-demo/demo/DocsWrap.as` 全部改为 **UTF-8 字节游标**：`leadLen(byte)` 定码点字节数、`head()/tail()` 取首尾码点、`segment()` 一个多字节码点一个 token、`hasCJK()` 判 `byte >= 0x80`。`tools/demo-i18n.cjs` 与 `tools/i18n-check.cjs` 在 Node 侧跑，不受影响 |
| 其它受影响面 | 任何对**已翻译文本**做截断/省略号的功能都会切坏：`textOverflow: "ellipsis"`、`maxLines`、`displayAsPassword`（上游已按字节发星号）。库内现有 demo 没有对中文做省略号截断，故本轮未见视觉缺陷；但新增这类功能前必须先按字节游标处理 |
| AIR 对照（硬判据） | AS3 规范与 `adl` 都是 **UTF-16 码元**（`"中文".length == 2`）。所以这是**遗留缺陷**而非「增强」；正确修法在上游（`as_str_*` 改成按码点走，或内部改存 UTF-16），不适合在库里逐点打补丁 |
| 处置 | **已修**（2026-11-09，上游阶段三百九十）：索引空间按 UTF-16 码元，存储不动；`DocsWrap`/`PaintKit`/`AvatarWidget` 的字节游标已迁回自然写法。下面的实测评估记录的是「换存储」这笔账，修复用的是设计 **B2**（码元索引层 + ASCII 快路），并额外加了**长度记忆**与两槽游标 —— 见本节末「修复」小节 |

#### G38 评估：内部改存 UTF-16 会提升还是降低性能？（2026-11-09 实测）

**结论先说：换成 UTF-16 存储，端到端是"降"，不是"升"。** 它赢下的两项（`length`/`charCodeAt`）今天已经是 1–5ns 的绝对小量；它输掉的是**每根字符串每次跨 C 边界**的转码，而那才是热路径（Skia 量/画文本、`printf`/`trace`、路径、HTTP、JSON/XML、正则）。

计量方法：`as3compiler/temp/g38/bench.c`（`clang -O2`，同一份逻辑字符串 60 个码元、两种内容：纯 ASCII 与纯 CJK，各 200000 次，索引走 `volatile` 以阻止 `clang` 把调用当循环不变量外提）。四种设计：**A** = 今天（UTF-8 字节 + `s[i]`）、**B** = 仍存 UTF-8 但 API 按 UTF-16 码元索引、**C** = 改存 UTF-16。单位 ns/次：

| 操作（60 码元） | A 今天 | B 码元索引层 | C UTF-16 |
|---|---|---|---|
| `.length` | **3.0**（ASCII）/ **5.5**（CJK） | 17 / 94 | **1.5 / 1.5** |
| `charCodeAt(末位)` | **1.5 / 1.0** | 24.5 / 48.5 | **1.0 / 1.5** |
| `is_ascii()` 探测（B 的快路前提） | — | 2.0 / 1.0 | — |
| `indexOf`（针在末尾） | **2.0 / 2.0** | 3.0 / 2.0 | 4.0 / 2.5 |
| 跨 C 边界转码（u16↔u8） | **0** | **0** | 24+34 / 36+58 |
| 内存 | 1 B/ASCII、3 B/CJK | 同 A | **2 B/码元**（ASCII ×2、CJK ×0.67） |

怎么读这张表：

- **C 的唯一优势是把 O(1) 从"对字节"变成"对码元"**。而 A 的 `length` 虽为 O(n)（`strlen`，SIMD 加速），60 码元的串只要 3–5.5ns；`charCodeAt` 本来就是 1ns 级。所以 C 买到的是**把 1–5ns 变成 1–1.5ns**。
- **C 的代价落在调用频次最高的一侧**。一根字符串每进入一次 Skia（量文本/画文本）、一次 `printf`、一次 HTTP/JSON，都要付出 24–58ns 的单向转码；一个 60 汉字段落来回一趟约 **94ns**。一帧里几十根字符串就是几十微秒，而 `.length` 一帧通常只被调几次。
- **C 还会把 ASCII 字符串的内存翻倍**。UI 里绝大多数字符串是 ASCII（属性名、`for-in` key、数字、英文标签），而 G36 刚刚把"每个对象/字符串的固定开销"立成了帧成本问题——翻倍和那条正好逆向。反过来 CJK 从 3 B 降到 2 B（×0.67），但 CJK 文本在 GC 量里的占比远低于 ASCII 标识符/键。
- **爆炸半径不可控**。`runtime.ts` 里 `char*` 出现 **1074** 处（`strcmp` 153、`sprintf` 140、`strlen` 83、`memcpy` 70、`snprintf` 62、`strcpy` 25、`strncmp` 23、`strstr` 5），`emit.ts` 里 **1746** 处，`as_str_*` 助手 43 个。更关键的是**反射 ABI**：`as_prop.name` / `as_method.name` / `as_vtable_header.name` 全是 `const char*`，而 `for-in`、`describeType`、JSON key、`Dictionary` key 全按字节比——它们要么跟着换成 UTF-16（整个 SWC/embed/反射管线重写），要么每次动态访问都转码（`obj[key]` 是热路径）。

**该修的话怎么修**：用 **B + ASCII 快路**（设计 B2），不动存储。ASCII 串先过一次 `is_ascii()`（实测 2ns）→ 码元下标 == 字节下标，`charCodeAt` 保持 O(1)，**与今天相比只多 1–2ns**；只有非 ASCII 串才付 O(i) 的码元游标（60 汉字末位 48.5ns）。语义全对，内存不动，边界不动。代价是"非 ASCII 的 `charCodeAt` 从 O(1) 变 O(i)"，所以库内现有的 UTF-8 字节游标（`DocsWrap`、`PaintKit` 截断）**依然是最快写法，不动**。

**什么情况下该重新算这笔账**：① 真需要 `String` 长度参与每帧热路径（例如每帧拿 `.length` 做布局循环上界）；② 需要在每帧里对大量中文字符串做逐字符运算（此时 O(i) 会真的变成 O(n²)）；③ 把 Win32 路径层从"UTF-8 转 UTF-16 再调 W 版"反向收编——这一项 C 反而**省**一次转码（`as_p_wide` 今天就在做 `MultiByteToWideChar(CP_UTF8)`），但那是薄薄一层，撑不起全量改造。

#### G38 修复（2026-11-09，上游阶段三百九十 / v0.4.361）

**做法 = 设计 B2，但补了两处让"B 很慢"这个结论不再成立的东西。** 上表 B 一列量的是**逐字符调用的朴素码元层**（ASCII 17ns、CJK `.length` 94ns），照那个实现，`.length` 写进 `for` 条件就会把 O(n) 变 O(n²)。实际落地的三件套：

1. **长度按指针记忆**（`as_str_len` 的两项 memo，命中即 1–2 次比较）。这是把 `.length` 拉回 1.25ns 的关键，也是**取代「emit 侧做循环不变量外提」**的更好办法：`while` 循环、第三方代码、动态接收者全都自动受益，且不必动 codegen 的结构。
2. **两槽游标**（`as_u16_locate`）：顺序扫描（词法、折行、逐字符处理）从 O(n²) 回到 O(n)——游标命中时只走新增的那一段；只有**下标回退**才重扫。
3. **ASCII 快路**：`as_str_len` 先用字级 `0x8080…` 探测，纯 ASCII 直接回 `strlen` 的答案。

**实测（`as3compiler/temp/g38/bench2.c`，200 码元，`clang -O2`，`volatile` 下标）**：

| 操作 | 旧（字节域） | 新（码元域） |
|---|---|---|
| `.length` ASCII | 1.50 ns | **1.30 ns** |
| `.length` CJK | 1.28 ns —— 但**答案是错的**（报 600 字节，应为 200） | **1.25 ns**（答案对） |
| 整串扫描 CJK | 808 ns | **591 ns** |
| 分词 CJK | 316 ns | **328 ns**（同一量级） |

即：**没有一个操作变慢**，两处变快，且答案从错变对。

**行为契约**（`adl 51.4.1` 同源双端 44 条断言，`as3compiler/temp/g38u16/air/AirT2.as`，两臂逐行相同）：BMP 中文 `length/charCodeAt/charAt/substr/substring/slice/indexOf/lastIndexOf/split("")` 全部按码元；astral 字符算 **2 个码元**，`charAt` 取到其中一半时得到 **1 码元**的串（C 侧 CESU-8），`charAt(half).charCodeAt(0)` 原样读回那个代理值 —— `length`/`charAt`/`charCodeAt` 因此是同一个索引空间。

**库侧改动（必须同批提交，否则旧编译器 + 新写法会错）**：

| 文件 | 改法 |
|---|---|
| `ui-demo/demo/DocsWrap.as` | 删掉 `leadLen`/字节版 `head`/`tail`；`head`→`charAt(0)`、`tail`→`charAt(len-1)`、`segment` 一个码元一个 token。折行不变量复测：`zh sweep: pages=61 badPages=0 overflowingBlocks=0`（与修复前同数） |
| `kit/asaot/ui/PaintKit.as` | `ellipsize` 的 `atCodepoint` 从"回退 UTF-8 续字节"改成"跨代理对时回退 1" |
| `kit/asaot/ui/kind/AvatarWidget.as` | `initialsOf` 取首字母不再按 lead byte 扩到 2/3/4 字节（旧逻辑在新语义下会**一次吃两个汉字**），改为跨代理对时取 2 码元 |

**残留（未做，已登记上游）**：

- `TextField` 的**编辑索引**（`caretIndex`/选区/行表）仍是 UTF-8 字节域 —— 那是另一处索引域，`getLineText` 走字节切片 `as_str_substring_b` 保持自洽。⇒ 对非 ASCII，`tf.text.length`（码元）与 `tf.caretIndex`（字节）现在**不同域**，做「光标按字符移动」一类逻辑前必须自己换算。
- `charCodeAt` 越界：AIR 给 **NaN**，我们给 **0**（上游已记为 G39 级小项，本轮不混改）。
- 折行对 **astral** 文本偏保守：一个 emoji 现在贡献 2 个 token（各取一个 em），修复前是 1 个 —— 只会更早折行，不会溢出（`overflowingBlocks=0` 已复测）。
### G40 —— wasm/web 的字体管理器**没有逐字符回退**：混合脚本的页面只能装**一个**覆盖全脚本的字体，否则缺失字形画成 `.notdef` —— ⚠️ **上游后端缺口；库侧已用「单字体子集」绕开（代价已如实写明）**

> 编号说明：**G39** 是 §G38 末「残留」里那条上游小项（`charCodeAt` 越界 AIR 给 NaN、我们给 0），本节顺延为 **G40**。

| 项 | 内容 |
|---|---|
| 现象（2026-11-09 报） | gh-pages 的 web 页面切到 `中文` 后，**每一段中文都画成空心方框**（侧栏组名、正文、连切换器自己的「中文」二字都是），而**同一个 app 的 native 臂完全正常**。两者只差「字体从哪来」：native 走宿主系统字体栈，web 走沙箱内注入的字体字节流 |
| 根因（上游源码） | `vendor/skia_glue.cc` 的 web 后端用 `SkFontMgr_New_Custom_Data(...)`（`sk_fontmgr_register_data` 由宿主 JS 注入字节流）。`TextField` 的 family 默认 `"Arial"`（`kit/asaot/ui/PaintKit.as:192`）。Arial **没有汉字**（实测该 ttf 的 cmap：U+6C49/U+4E2D/U+6587/U+7EC4/U+4EF6 全映射到 **gid 0**），于是 SkParagraph 请求**逐字符回退**，而这个 font manager 不提供 cascade ⇒ 画 `.notdef` |
| 实测三格（同一份构建、只改注入的字体集合） | ① 只装 `arial.ttf` ⇒ 中文全为方框（`temp/shot-zh.png`）；② `arial.ttf` + MiSans 子集 ⇒ **仍然全为方框**（family 命中 Arial 后回退到不了第二个面，`temp/shot-zh-misans-only.png` 之前的那次）；③ 只装一个**覆盖 Latin + CJK** 的 MiSans 子集 ⇒ 中文与英文**都正常**（`temp/shot-zh2.png`，1536×2317 整页） |
| 库侧处置（已落地，不是修复） | `tools/web-font.cjs`：用本机 fontTools 从 `../as3compiler/examples/air-native/fonts/MiSans-Regular.ttf` 切出**覆盖「源码里出现过的全部字符 + ASCII + Latin-1 + 少量标点」**的子集（**0.24 MB**，全字体 7.56 MB），入库为 `ui-demo/fonts/MiSans-DemoSubset.ttf`；`ui-demo/web-gallery.cjs` 暂存时**只装这一个面并删掉任何别的面**；`node tools/web-font.cjs --check` 用纯 Node 读 cmap 复核「源码字符 ⊆ 字体」——加了一条新译文而字体没有对应字形时门会红，而不是页面静默变方框 |
| 代价（如实写，不隐藏） | web 端英文从此是 **MiSans**，不是 Arial（字形与字宽略有差别）；native 臂不受影响（仍用宿主字体栈）。这一条是**已知且已写进文档**的取舍，不是意外 |
| 正确修法在上游 | 给 `SkFontMgr_New_Custom_Data` 包一层实现 `onMatchFamilyStyleCharacter`（或改用带 cascade 的 data fontmgr），让「同一 family 缺码点」能落到已注册的其它面。修好后 `web-gallery.cjs` 的 3a 可以直接回到「系统 Latin 面 + CJK 面」两件套，英文也就回到 Arial |
| AIR 对照 | 无 `adl` 对照可言：AIR 桌面端用系统字体栈，天然回退。这是**后端能力缺口**（web/wasm），按 §1.5 归「增强/后端缺口」而非 AS3 语义缺陷 |

---

### G41 —— live 场景的 paint 相位 89% 是 **TextField 整形**，不是光栅化 ⇒ 「增量光栅化」不是下一步的正确杠杆 —— ✅ **已实现（HarfBuzz 快路径 9324353；残留回归见 G42）**

| 项 | 内容 |
|---|---|
| 现象（2026-11-09 实测） | 子树级 measure 落地后（`Style.diffFlags` 拆分 + `TextWidget` 固定尺寸内容变化只标 `M_PAINT`），`probes/live/scan-rows.cjs` 显示 200 行 measure 10.46→0.40ms、solve 3.77→0.28ms，但 total 21.32→16.87ms 只降 20–28%——整形成本转移到了 paint（0.35→11.59ms） |
| paint 相位拆分（`probes/live/dissect-paint.cjs`，200 行，sha256 还原） | **M1 无文本整形**：paint 11.61→**1.22ms**（省 10.39ms = **89%**）；**M2 无 sparkline 路径**：11.61→10.38ms（省 1.23ms = 10%）；**M3 无 paintbox/decorate**：11.61→11.22ms（省 0.39ms = 3%） |
| 89% 是什么 | `field.text = text`（重建 run table）+ `setTextFormat`（G20 后 REBUILD run table）+ 读 `textWidth`（强制同步整形）——每 tick 400 个变化文本（价格 + 涨跌）真的变，整形是**语义刚性成本**，不是失效颗粒问题 |
| 已否掉的微优化 | reshape 时跳过 `setTextFormat`（依赖 `field.defaultTextFormat` 已应用）：paint 11.63 vs 11.61ms，**无收益** ⇒ `field.text=` + `textWidth` 读才是主导，不是二次 run table 重建 |
| runtime 侧现状（`ASC_PASS_TRACE` 的 `live`/`cached`） | baseline `live=444 cached=23723`——运行时**已有** cacheAsBitmap 增量 re-bake（G30），`live` 是真正变化的对象、`cached` 是缓存命中。没有「没变却重画」的浪费可省 |
| 结论 | **增量光栅化（Skia tile hash-diff）对这个 live 场景收益有限**：sparkline 命令记录 10% + paintbox 3% = 最多 ~14% 的 paint 相位，且 Graphics 是累积的（增量需 clear + 全重录，无法真正 tile）。瓶颈是文本整形，优化它在**编译器 runtime 侧**（run table 复用 / 布局缓存 / 短数字串的轻量 shape 路径），或**库侧虚拟化**（gallery 已虚拟化，`probes/live/Main.as` 刻意不虚拟化以量上界） |
| 状态 | ✅ **已实现**（v0.4.366 / `9324353`，`perf(text): G41 HarfBuzz fast path for short pure-ASCII single-line fields`）：短纯 ASCII 单行单样式无 wrap 字段走 HarfBuzz glyph id + `SkFont::getWidths`，跳过 SkParagraph（~25x）。⚠️ 快路径 advance 与 SkParagraph 的 subpixel 度量不一致、且编辑中字段丢 `selectionIndex` —— 两个回归登记在 **G42**，修好后本仓 `typing`/`tabbar` 两道门应自绿 |

---

### G42 —— 上游 `9324353`（G41 HarfBuzz 快路径）落地后，本仓两个门变红：**文本宽度从分数变整数**（+5.3pt）与**可编辑字段光标复位** —— ✅ **已修（v0.4.367）**

| 项 | 内容 |
|---|---|
| 触发 | 编译器 `HEAD` 从 `bf30a16`（v0.4.365）前进到 `9324353`（v0.4.366, `perf(text): G41 HarfBuzz fast path for short pure-ASCII single-line fields`）。**本仓 `kit/` 保持 Git HEAD** 测两态，唯一变量是编译器 |
| 红一：宽度改变**性质** | `probes/g20-settextformat` 同字符串实测：`tw1/tw2/tw3` 由 `46.65999984741211`（SkParagraph 分数 advance）变成 **`52`（整数）**，`ink` 由 45 → 50；`plain` 由 `39.54999923706055` → `44`。不是同一测量的四舍五入（+5.34pt），而是 hinted 整数 advance 与 SkParagraph 的 subpixel advance 对不上。仍走 SkParagraph 的用例（带 run table 的 `sub`/`splitTail`/`splitMid`、`ab`）**逐位不变** —— 两态可辨认 |
| 红二：可编辑字段光标复位 | `probes/widgets/typing`：`11111` 续打 `9` 得 **`91111`**（光标被送回 0）。机制未证（猜测：快路径在字段下重建了 run table / 段落，`selectionIndex` 随之丢失），但 A/B 只调编译器就够翻红 |
| 可见后果 | 一次全量门（9324353）重写了 **16 张已入库的画廊截图**（8 页 × 2 个 DPI 臂），与 `bf30a16` 采的图逐字节不同 ⇒ 漂移已到像素 |
| 与本仓子树级 measure 无关 | 上述红在 `kit/` 回滚到 Git HEAD 后**原样复现**；子树级 measure（`cui-borrow-map.md` §3.8）在 9324353 上是 73/75，红的就是这两道（本轮实测） |
| 证据 | [`reviews/compiler-9324353-asaotui-ab.txt`](reviews/compiler-9324353-asaotui-ab.txt)（两臂命令与逐条输出、`g20` 数字对照、截图重写清单） |
| 上游要改什么 | ① 快路径的 advance 必须与 SkParagraph **同口径**（未 hint 的分数 advance，或一律走 SkParagraph 的度量结果），否则任何依赖 `textWidth` 的居中/截断/行数都会漂移；② 编辑中的字段不得被任何「paint 期重整形」路径碰到（`tf.text=` 会丢 `selectionIndex`）。修好后本仓两道门应自绿，无需改库 |
| 状态 | ✅ **已修**（v0.4.367）：① 快路径 advance 改用 `SkFont::getWidths` 桥接 HarfBuzz（skhb funcs）+ sub font `scale=size×65536`，从 `hb_buffer_get_glyph_positions` 读含 GPOS kern 的 advance（不再裸 getWidths 累加）；② paint 的 SkFont 对齐 `kAntiAlias+kSlight+subpixel`（与度量同口径，否则默认 hinting 把 advance 取整、label 居中漂 3.33pt）；③ fast guard 排除 `input` 字段（`!as_tf_is_input`）。修后本仓 `typing`/`tabbar` 两门自绿，`g20` 关系式双 runtime 全绿、`tw1` 回 `46.65625`；上游全量 669/647/19/3 与 baseline 逐项一致 |
| 本仓独立核实（2026-11-10） | ① `probes/widgets/typing` **18/0 PASS**、`probes/widgets/tabbar` **13/0 PASS**（单跑）；② 全量 **75/75 PASS, 561.3 s** → [`reviews/gates-windows-2026-11-10.txt`](reviews/gates-windows-2026-11-10.txt)（e 轮 73/75，唯一变化就是这两道转绿）；③ `g20` 原始度量：`tw1/2/3 = 46.65625`（修前 52）、`ink1/3 = 45`（修前 50）、`plain = 39.546875  formatted = 46.65625`；④ 宽度值从入库的 `46.65999984741211` 微移到 `46.65625`（−0.0037pt）：与 SkParagraph 当前值同口径、`ink` 一字未变，属可接受 |

---

### G43 —— 快路径的**纵向**仍与 SkParagraph 差 ~1.2pt：纯 ASCII 单行定宽文本整行下移（字形位图逐位相同，仅平移） —— ⚠️ **已定位，未直接 A/B（可能有上游）**

| 项 | 内容 |
|---|---|
| 现象 | G42 修后重建画廊：16 张已入库截图仍与当前构建有像素差，但**差异带很少**——页 1..7 只有一处：品牌字 `asaot.ui`（1500×1050 轴上 `x 22..132`，`y 23..47 → 25..47`），**整行下移 2 设备像素**（即 1500-wide 的 150% DPI 下 ~1.33pt；1000-wide 臂为 **1px**）。行墨迹计数逐行相同 ⇒ 字形位图完全相同，只是被放下去了 |
| 页 0 多两处 | `y307..329 x553..1307`（页面标题行）与右列 `x1350..1417` 上 10 个小块（`~50×16`，列表文字）：这两处不是纯平移（行墨迹计数对不上任何 dy）⇒ 抗锯齿级差异，同一根因 |
| 与库无关 | 把 `kit/` 退到 `08a23d4`（子树级 measure 之前）重建画廊：差异**带与逐带样本数完全相同**（页 1：`25 rows / 1 band / 1071 samples`）⇒ 不是 `TextWidget`/`Style` 引起的 |
| 时间窗收窄 | 已入库截图由 `60e678c`（2026-11-09）采，当时编译器是 `4d657aa`（**快路径尚未存在**）。`4d657aa → 9324353` 之间的两个提交（`8b411e5` 密码星号按码元、`bf30a16` 媒体 #2068）都不可能挪动一行字的基线 ⇒ 指向快路径的**纵向定位/行度量**（`sk_air_line_metrics` 与 SkParagraph 的 ascent 不同口径） |
| 为何没直接证 | 直接 A/B 需要把编译器回退到 `bf30a16` 重建画廊，而编译器树当前有**未提交**的 G42 修复，我没动它（不把别人的工作树当实验台）。上一条是「时间窗 + kit 排除」的推导，不是 A/B |
| 为什么门没抓到 | 所有文本类的门都比 **rect / 墨迹中心 / 关系式**（并且有 ±1.5..2pt 容差），整行下移 1.2pt 落在容差内；只有**逐像素比图**能看见，而本仓从不把「画廊截图逐字节相同」当门（截图是展示图，不是断言） |
| 影响 | 纯 ASCII、单行、定宽的文本框（品牌、按钮标签、表格单元格）在快路径下整体低 ~1pt；非快路径（wrap/多 run/非 ASCII/可编辑）不受影响。对 61 页文档站与组件画廊属可见但很难自测的级差 |
| 建议 | 要么让快路径的 `y` 与 SkParagraph 的 `layoutY` 同源（取 SkParagraph 算好的行度量/首行基线，而不是另一份 `sk_air_line_metrics`），要么在快路径里把首行基线**量**出来而不是**算**出来；修完应能以「画廊 16 张截图逐字节回到 `60e678c` 的版本」作为验收（本仓现成可比） |
| 状态 | ⚠️ **已定位，未修**。登记在此，不粉饰：当前 75/75 是**门全绿**，不包含「与基线图逐像素一致」这一条 |

---

### G44 —— web 后端的滚轮 delta 是**浏览器像素**而不是「格」：一格就把页面顶到底（或顶到顶） —— ✅ **已修（上游 `abe60a1`）**

| 项 | 内容 |
|---|---|
| 现象 | 线上文档站用滚轮：**向下拨一格直接到底，向上拨一格直接到顶**；native（AIR/adl/AOT）正常，一格就是 `wheelStep` px |
| 契约是什么 | `Stage_dispatchWheel` 的 delta 单位是**一格**：对 TextField 是 `scrollV - (int)delta`（emit.ts:28896，注释写的「one delta unit moves exactly one line」，adl 实测口径）；对 kit 的滚动视图是 `-e.delta * wheelStep`（`ScrollViewWidget.onWheel`），文档也写着「one wheel notch is `wheelStep` px」 |
| native 为何对 | `window_glue.cc:2101` 转发 SDL 的 `e.wheel.y`，SDL 已把 WM_MOUSEWHEEL 的 120 归一成 **1**
| web 为何错 | `vendor/web_glue.cc` 直接把 DOM 的 `WheelEvent.deltaY` 透传（只取反了方向）。DOM 的 delta 按 `deltaMode` 给：Chrome/Edge 是像素模式、一格 **100**；Firefox 是行模式、一格 **3**；page 模式一条 **1** ⇒ 一格 = `100 × 40 = 4000px`，必然 clamp 到 max |
| 实测（probe，修复前 → 修复后） | `deltaY=100 pixel → delta -100 → -1`；`-100 pixel → +100 → +1`；`300 pixel → -300 → -3`；`3 line → -3 → -1`；`1 page → -1 → -1`；`40 pixel → -40 → -0.4`（触控板保留小数） |
| probe 怎么做的 | temp 一次性探针：白底 sheet + `stage.addEventListener(MouseEvent.MOUSE_WHEEL)` 把 `e.delta` trace 出来（wasm 页面没 stdout，但页面把 `print` 收进 `window.__ascStdout`），再用合成 `WheelEvent` 派发不同的 `deltaY`/`deltaMode`。与 `--package web` 同一套构建参数，只是 `--air-app`/`--main-class`/`-o` 不同 |
| 修法 | `web_glue.cc` 新增 `wheel_notches()`：`DOM_DELTA_LINE → /3`、`DOM_DELTA_PAGE → 原值`、其余（像素）`→ /100`，**保留小数**（触控板是一串小 delta，逐个四舍五入会把滑动变成一抽一抽）。`EmscriptenWheelEvent` 自带 `deltaMode`（`emscripten/html5.h` 有 `DOM_DELTA_*`），所以只改这一处：AS3 侧、kit、native 三面一字未动 |
| 为何门没抓到 | 所有滚动类门都是 AS3 侧`stage.dispatchWheel(x,y,delta)`（已经是「格」，两态都对）；唯一能区分的是**真浏览器的真滚轮事件**，而本仓门禁是纯 Node。合成事件的 `targetX/targetY` 在 emscripten 里落成 `0,0`（探针实测 `stage=0,0`），能拿到 delta 但**拿不到命中点**，所以只能验单位、不能验位移——这就是为什么这条按「具体单位探针」验，而不是按「页面滚了多少」测 |
| 发布 | web 重编（同一编译器源码，wasm 只多 **59 B**）→ gh-pages `55cf9b7 → 807c3ec`，`publish-pages --check` 六个文件逐字节一致 |
| 以后怎么防 | 改动 `web_glue.cc` 的输入路径后，重跑上面那个探针的三行（`100/-100/3/1/40`）；跨后端契约写在这里：**`MouseEvent.delta` 的单位是「格」，不是像素、也不是行** |

**本轮附带发现（不属 G44，已知未处理）**：并发会话正在把 `ui-demo/air-gallery/app.xml` 的 `renderMode` 从 `cpu` 改成 `direct`。web 构建会把这个描述符字段变成 `ASC_RENDER_GPU=1`（wasm 9.04 → 9.93 MB、渲染路径改成 WebGL 合成器）。本次发布**刻意用 cpu 臂**（与上一版同一种渲染路径，只多滚轮修复），该字段临时换回 cpu 构建后再按 sha256 原字节还原；GPU 臂是否上 web 是另一个决定，没在这里顺手做。


### G46 —— `loadPCMFromByteArray` 的 PCM 注册表**固定 64 槽、程序生命周期不可回收**，第 65 次抛 `#2068` —— ✅ **阶段四百三十二已修（按需增长）**

| 项 | 内容 |
|---|---|
| 现象 | 长会话里反复 `Sound.loadPCMFromByteArray`（换个音色或声部就要重新渲染一次）到第 65 次，程序抛 `ArgumentError` 退出，且**没有任何 API 能回收旧映像** |
| 实测（temp/hymn-audio/CapProbe.as） | 0.1 s / 22.05 kHz 的小映像连续注册：`registered=64 firstFailAt=64 msg=ArgumentError 2068: Error #2068: Invalid sound.`，第 64 个 `Sound.length=100.0` 正常。**探针必须把 `vendor/audio_glue.c` 一起链上**——不链后端时 `as_snd_accept_undecoded` 会接管（`length=0`、不抛），同一份源码两种结论 |
| 契约（AIR） | AIR 没有槽数上限：`Sound` 在可及期间持有解码数据，超限的是内存而不是一个计数表；AIR 也不提供显式释放（`Sound.close()` 只对流式 `load()` 有意义） |
| 我们怎么做 | `vendor/audio_glue.c:102` 的 `static as_pcm_buf g_bufs[64]`；`as_audio_register_pcm` 在 `g_buf_count >= 64` 时返回 `-1`，成功时 `memcpy` 一份 `malloc` 的副本**永不 free**；`as_audio_voice_reap` 只回收**声道**，不碰缓冲区 |
| 失败形态 | `src/emit.ts:16239` 的 `o->_snd_buf = as_audio_register_pcm(...)`：注册失败且 `as_snd_accept_undecoded` 不接管（**有**后端时）⇒ `#2068 "Error #2068: Invalid sound."`。这是 `throw`，不是可处理的返回值 |
| 实测代价（hymn-demo） | 一趟 37 s / 22.05 kHz / 单声道 float32 = **3.29 MB**；64 槽 = 最坏 **211 MB** 常驻 + 一次必崩。`HymnAudio.regs` 在 beacon 里可见（`play`=1、`muteS`=2、`flute`=3） |
| 库侧绕行（已撤） | 上游修好后，`hymn-demo/HymnAudio.as` 的 `IMAGE_CAP = 56` 封顶与 `regs >= IMAGE_CAP` 守卫（含 `audio images full (…)` 状态）**已删除**，注册表按需增长、旧块永不 free。hymn tour 实测 `regs=3/4` 按需增长无封顶。`pick()` 仍采纳上游「`load()` replaces the tune and **stops playback**」语义（这是 AIR 契约，非绕行） |
| 建议的上游修法 | ① 表按需增长；② 给出可回收路径（`Sound` 不可达时回收其 `buf`，或让 `close()` 对 PCM 映像生效）；③ 至少让注册失败返回可处理状态而不是 `throw` |
| 为何不算本仓 bug | 「一个 `Sound` 的生命周期内不能丢数据」是对的；不对的是**上限被写死成 64 且不可回收**——这是 `g_bufs` 的实现选择，不是 AIR 的契约。登记在此，等上游决定 |
| 状态（阶段四百三十二已修） | ✅ **上游已修**：`vendor/audio_glue.c` 的 `g_bufs` 改为按需倍增的指针表（`as_buf_reserve`，初值 64），**旧块永不释放**——实时音频线程无锁读 `g_bufs[voice.buf]`，持旧指针仍安全（poor-man's RCU，O(log N) 保留）；新条目写完再 `__atomic_store_n` 发布。4 处注册路径（decode/register_pcm/stream/buffered）统一改 `if (!as_buf_reserve()) return -1;`，硬 64 上限消除。示例 `examples/audio-pcm-registry.as` 注册 80 个映像（>64）全过；钉 `unit: transport/ProgressiveSound`（4 条）。**回收路径（建议②）仍未做**——`Sound` 不可达时回收其 buf 属增强，另议 |


### G47 —— `focusNode(null)` 抛 `Error #1009`：真因是**编译器把短路逻辑的 impure 臂急切提升**（违反短路红线）—— ✅ **编译器缺陷，已修（提升 gating 到 guaranteed）**

| 项 | 内容 |
|---|---|
| 现象 | kit 的 `UiApp.focusNode(null)`（「把焦点交还给舞台」）抛 `TypeError: Error #1009`。**与是否聚焦过 TextField 无关**——全新会话（从未聚焦）`focusNode(null)` 同样抛（本轮 `probes/widgets/blur-null` 的 FRESH 相位实证） |
| 真因（本轮逐行取证，纠正旧判定） | 崩在 `focusNode` 的**守卫**而非 `applyStageFocus`：`if (n != null && (n.inert() || !n.visible || n.app != this)) return;`。生成 C 把 `&&` 右侧的 `||` 链**急切提升**成前导临时语句：`bool _sc747 = inert(as_req_obj(n)); bool _sc748 = (_sc747 || ...); bool _sc749 = (_sc746 && _sc748);`——`n=null` 时 `_sc746=false` 本应短路跳过右侧，但 `as_req_obj(n)` 已被急切求值 ⇒ 对空 `n` 调 `inert()` 抛 #1009 |
| 最小复现（`temp/g47-min/`） | `f != null && f.bar()`（简单守卫）**存活**；`f != null && (f.bar() || f.baz())`（复合 `||`）**抛 #1009**。⇒ 缺陷专属「短路逻辑的 impure 臂被提升」，与 TextField/焦点无关 |
| 编译器根因 | `src/emit.ts` `sequenceValueExpr` 的 Binary 分支：提升条件 `if (logical && (!isPureExpr(left) || (guaranteed && !isAtomicExpr(left))))` 把 `!isPureExpr(left)` 放在 `guaranteed` 门**外** ⇒ 被短路跳过的分支也发前导语句。违反 AGENTS.md §2.4「短路 `&&`/`||` 不提升」红线 |
| 修法（已落地） | 提升条件 gating 到 `guaranteed`：`if (logical && guaranteed && (!isPureExpr(left) || !isAtomicExpr(left)))`。双 bool 的 `&&`/`||` 走 `emitBinary` 的 C 快路径（每操作数恰一次、短路），非 guaranteed 不发前导语句。最小改动，不动快路径，避免双求值/值语义回归 |
| 旧判定为何错（诚实记录） | 阶段四百三十二的复核用 adl 探针测的是 `stage.focus=null` **直接赋值**（那条路径确实 null 安全、与 AIR IDENTICAL），但**没测到真正崩的守卫**——`focusNode` 的 `n != null && (...)` 被误编译。故「非编译器缺陷（库侧 blur）」是**误判**：库代码是正确 AS3，编译器违反了短路语义。本轮以最小复现 + 生成 C 逐行坐实并根治 |
| 回归钉 | 编译器 `examples/short-circuit-guard.as`（8 组：null 守卫复合 `||` 不抛、跳过分支 impure 操作数零调用、到达时恰一次、`||` 真左跳右、三项 focusNode 形状、对象 `||` 值语义同一性、嵌套跳过）；**有牙验证**：回退修复 ⇒ `Uncaught #1009`，恢复 ⇒ 全过。编译器全量 **711/0**（4 skip）。库侧 `probes/widgets/blur-null`（8 checks：未聚焦 no-op / TextField 持焦后清焦 / 失焦到另一节点）入 `tools/gates.cjs` |
| 库侧绕行已撤 | `hymn-demo/HymnMain.as` 的 `focusNode(this.app.findByKey("reader"))` 改回 **`focusNode(null)`**（正确 AS3，编译器修好后无需绕路）。hymn tour 实测 `fieldGuard 3->3`（持焦守卫）+ `down,down 3->9`（失焦后 DOWN 走列表）全过 |

### G48 —— `TextField.textColor` 不覆盖**全段 run 格式**：只改颜色的重绘在屏幕上看不见（主题切换后整套文字停在旧调色板） —— ✅ **阶段四百三十二已修（adl 逐像素一致）**

| 项 | 内容 |
|---|---|
| 现象 | 切主题后底/边框都换了，**文字却还是上一个调色板的颜色**（例：亮→暗后正文 `#14161C` 画在 `#121419` 上，整页「消失」） |
| 复现（hymn-demo） | 跑起来后用真实点按点一次标题栏右上角的太阳图标（亮→暗）。`hymn-rects-dark2.txt` 的 `ink` 行逐个节点三个值并列：`brandName=eeeff2/eeeff2/14161c`（= resolved / `tf.textColor` / `tf.getTextFormat().color`） |
| 出在哪儿 | 渲染侧取色优先级：生成代码的排版入口把 `textColor` 只在**字段没有 run 时**才当颜色用（`fcol = (tf->textColor != 0u && frn == 0) ? tf->textColor : run->color`），而 `setTextFormat` 装的就是 run。`PaintKit.measureField` 必须调 `setTextFormat`（`defaultTextFormat` 只对**之后**赋的文本生效），于是每个被测过的字段都有一个全段 run，`textColor` 永久失效 |
| 量化 | 亮→暗后 **86/86 个文字节点** `resolved` 与 `textColor` 都是新值、`getTextFormat().color` 全是旧值；同一帧的 `Fill` 全部正确。反方向（暗→亮）不发作，因为那一帧的 measure 顺带重贴了格式 |
| 库侧绕行（已撤，简化为单通道） | 上游修好后 `textColor` 已覆盖全段 run，`PaintKit.applyInk(n, field, color)` 的**双通道写已简化为单通道**：`if (field == null) return; if (field.textColor == color) return; field.textColor = color;`（删去第二通道 `formatFor`+`setTextFormat`）。13 个画文字标签的 widget 仍走它。`tools/ink-guard.cjs` PASS、`mutation-ink-guard` 8/8、`probes/widgets/theme` 75/0 |
| 闸门 | `run-hymn.cjs` 的像素色板闸门新增第三态（亮→暗快照 `hymn-dark2.png`）与**品牌带墨色亮度**扫描。修前该闸门红：`back to dark: brand ink peaks at luma 22, want > 200`；修后 `palette canary OK` |
| 是否为运行时缺陷 | **待 `adl` 校验**：`textColor` 在 AIR 里是否覆盖已有 run。**注意：**“本机无 AIR SDK”这句旧结论已推翻（见 §2）——现在 `mxmlc`/`adl` 均能在本机跑（本轮实测 `air-sweep` 61/61 页），所以这一条从“没法验”变成了“还没验”：要做的是在 AIR 上布一张“先 `setTextFormat` 再 `textColor`”的图，看像素跟 run 还是跟 `textColor`。若跟 run ⇒ 我们的运行时与 AIR 一致，G48 直接关闭为「非缺口」；若 AIR 覆盖 ⇒ 上游应让全段 run 也吃 `textColor`，库侧双通道仍无害但可简化 |
| 状态（阶段四百三十二已修） | ✅ **adl 定性 + 上游已修**：探针 `temp/g48/` 实测 AIR 的 `textColor` setter **覆盖全段 run**（case A：`setTextFormat(红)`后 `textColor=蓝` ⇒ 墨色蓝且 `getTextFormat().color=蓝`；case B 后写的 `setTextFormat` 生效）。修法：`TextField_set_textColor` 镜像 AIR——`as_tf_fmt_blank()` 造 color-only 格式后 `TextField_setTextFormat(_this,f,0,-1)` 全段施加（merge 保留字号/字体）。AOT 5 例与 AIR **逐像素 IDENTICAL**。示例 `examples/textcolor-run.as`；钉 `unit: render/TextColorRun`（5 条）+ 重锚 render/text-input 旧 setter 钉。库侧 `PaintKit.applyInk` 双通道仍无害可简化 |

### G49 —— 数组/对象字面量**缺逗号**时我们不报错（mxmlc 报 `BRACKET_CLOSE`）—— ✅ **阶段四百三十二已修（对齐 mxmlc）**

| 项 | 内容 |
|---|---|
| 现象 | `[ a` 换行 `b ]`（中间没逗号）在我们这里**当两个元素**接受、照常编译运行；`mxmlc` 直接语法错误 |
| 现场 | 第五十二轮给文档站 `theme` 页加两节 `DocSection` 时，插入处漏了一个逗号：我们的 AOT 臂**照常构建、61 页 tour 全绿**，而 `tools/mxmlc-check.cjs` 一跑就红在 `ui-demo/demo/DocsSystem.as:594 语法错误: 应为 BRACKET_CLOSE，而实际为"new"` |
| 为什么危险 | 这是**单向**的：我们宽、它严 ⇒ 违反「同一输入 `adl` 能跑对而我们跑不出」的反面（我们能跑而它跑不了）看起来无害，但它让**作者调用的参考编译器口径失效**——`mxmlc` 是本仓唯一能校准 AIR 语义的工具，一行漏逗号会把十几道 AIR 门全部变红，而根因被我们自己的宽容性埋着 |
| 复现 | `temp/gapcheck/nocomma.as`（`var a:Array = [1` 换行 `2];`）→ `node src/index.ts` 接受并行 codegen |
| 是否为运行时缺陷 | **是解析器宽容性**（不是 AIR 差异）：`parser.ts` 的数组字面量循环应当 `expect(',')`，或者在缺逗号时抛错而不是继续收一个元素 |
| 状态（阶段四百三十二已修） | ✅ **上游已修，对齐 mxmlc**：mxmlc 51.4.1 实测（`temp/g49/`）数组缺逗号拒（`应为 BRACKET_CLOSE`）、对象缺逗号拒（`应为 SCOPE_CLOSE`）、**数组尾逗号允许**、**对象尾逗号拒**。`parser.ts` 的 `parseArrayLit`/`parseObjectLit` 改 `if (!this.at(',')) break; this.next();`，对象逗号后遇 `}` 抛 `expected a property name but found '}'`。负例钉 `test/unit/diagnostics.ts`（p6/p7/p8 精确文案+行列）。向量字面量本就是 while-comma 模式，无需改 |

---

### G50 —— 用 `Shape` 遮罩**位图内容**（`Bitmap` 或含 `Bitmap` 的容器）疑似**双影**：揭示边缘出现偏移的浅色副本，读作模糊+抖动 —— ✅ **复核：非缺口（D1 后逐像素证实无偏移/重影）**

| 项 | 内容 |
|---|---|
| 现象 | 第五十四轮 A1 换肤过渡（circle/sweep）最初用「旧快照位图 + 新快照位图 + `Shape` 圆/矩形 mask」做揭示。中途帧在揭示边缘出现**偏移约 2px 的浅色重影**（标题/色块双重），用户读作「模糊、抖动」。1x 与 1.5x HiDPI 下都出现 |
| 隔离实证 | ① 旧/新快照本身**干净、对齐、不透明、同尺寸**（逐像素 dump 比对）；② 静态把快照位图 alpha=1 叠在活树上**完全对齐干净**；③ 去掉 mask 赋值重影消失；④ `cacheAsBitmap=true`（像素 mask DstIn 路径）**无效**；⑤ 把 mask 施于 `Sprite` 包裹层**仍双影**；⑥ `BitmapData.draw` **离屏栅格化**带 mask 的包裹层**也双影** ⇒ 缺陷在 mask 对**位图内容**的栅格化本身，屏上/离屏两条路径都中招 |
| 对照 | kit 的 overflow 裁剪用 mask 作用于**矢量容器**（`probes/widgets/clip` 33/33）正常 ⇒ 缺陷**专属于位图内容**，不是 mask 普遍坏 |
| 影响 | 任何「位图快照 + 形状 mask 揭示」的动效（换肤圆形揭示、扫光、GIF 遮罩切换）都会边缘双影 |
| 库侧绕路（已撤，回退 idiomatic mask） | G50 既经逐像素证实**非缺口**、G51 alpha mask 已修，`ThemeTransition` **回退到 display-list Shape mask**：`_old` 在下、`_new` 在上 + `_mask:Shape` 每帧 `clear/beginFill/drawCircle|drawRect/endFill`，`_new.mask = _mask`；fade 仍 alpha 1→0。成本＝每帧一个 Shape 重绘，**无逐像素 AS3 循环**（比向量合成更简更省）。探针 `probes/widgets/theme-transition` 13/13、变异门 6/6（M2 钉「圆永不长」、M6 钉「遮罩脱落首帧全覆盖」） |
| 证据强度（诚实声明） | 上述①～⑥均为**视觉判读**。而「圆边界穿过文字」本身就会呈现旧深字/白底 vs 新浅字/深底的分裂，极易被误读为「偏移重影」——**向量合成版**曾被同样误读，后经逐像素判定（comp[i] 恰为 old[i]/new[i]/同坐标混合，120000 像素 0 异常）证明是**正确揭示**。mask 版**未做**该逐像素判定，故「双影」是**疑似**、不是已证实的缺陷。要立案须把 mask 版中途帧与向量参考逐像素比对（偏移坐标匹配才算真重影） |
| 建议（上游） | 若逐像素证实 mask 对位图内容有栅格化偏移（屏上合成与 `BitmapData.draw` 离屏两条路径同源）再修；验收＝「带 mask 的位图揭示中途帧与无 mask 向量参考逐像素一致」 |
| 状态（阶段四百三十二复核：非缺口，关闭） | ✅ **D1 后逐像素证实无偏移/重影**：探针 `temp/g50/`（锐利非对称位图 + Shape mask，`BitmapData.draw` 离屏）——全覆盖 mask 与原图 **0 差异**；部分矩形 mask 与向量参考 **0 差异、mask 外 0 重影**；圆形 mask 内圈 **0 差异**、外圈 **0 重影**。⇒ 文档自警的「圆边界穿字被误读为偏移重影」成立，mask 对位图内容栅格化**无偏移**。按本文档纪律（逐像素证实才立案）**关闭为非缺口**；库侧向量合成绕路可保留（已逐像素证明正确）也可回退 mask |

---

### G51 —— `BitmapData.copyPixels` 的 **alpha 遮罩参数被忽略**（`alphaBitmapData`/`alphaPoint`/`mergeAlpha` 全 `(void)`）—— ✅ **阶段四百三十二已修（adl 实测）**

| 项 | 内容 |
|---|---|
| 现象 | `copyPixels(src, srcRect, dest, alphaBmp, alphaPt, mergeAlpha)` 应当用 `alphaBmp` 的 alpha 通道调制源像素（做软遮罩合成），实际**整块矩形直 blit**，alpha 遮罩完全不起作用 |
| 实证 | `temp/asc-head/src/emit.ts` `BitmapData_copyPixels`（约 24409 行）开头即 `(void)alphaBmp; (void)alphaPt; (void)mergeAlpha;`，循环体只做 `bd->pixels[..] = src->pixels[..]` ⇒ 三个参数从未参与 |
| 影响 | 想用 `copyPixels` 的 alpha 遮罩做逐帧揭示合成（G50 的第一版绕路方案）会**整块覆盖**而非按遮罩揭示 |
| 库侧绕路（已撤） | 同 G50：alpha mask 修好后 `ThemeTransition` 回退 display-list Shape mask，不再用 `getVector`/`setVector` 逐像素合成（两者仍已实现、row-major ARGB，它处可用） |
| 建议（上游） | 实现 `copyPixels` 的 alpha 遮罩与 `mergeAlpha` 语义（AIR 有）；属遗留欠账，立项须先补 `adl` 实测 |
| 状态（阶段四百三十二已修） | ✅ **adl 实测 + 上游已修**：探针 `temp/copyprobe/` 锁定 AIR 语义——alpha 调制 `modA = maskA==255 ? srcA : (srcA*maskA)>>8`（m255 特例，44 点扫描全匹配）；`mergeAlpha=false` 直拷 RGB + 调制 alpha 替换、alpha=0 整像素清零；`mergeAlpha=true` 调制后 source-over。`BitmapData_copyPixels` 实现三参数（含 `alphaPoint` 偏移采样、越界读透明）。**false 路径 12 例+扫描逐像素 IDENTICAL**；**true 路径 64 例 ±1 取整容差**（AIR 内部 premul 取整极精细，视觉不可察，如实记录）。示例 `examples/copypixels-alpha.as`；钉 `unit: render/CopyPixelsAlpha`（8 条） |


---

### G52 —— `--target ios --ios-window` **覆盖 `cfg.sources`，把 `--air-app` 注入的 `vendor/skia_text_glue.cc` 丢了**（`ASC_HAVE_TEXT` 却留在 defines 里）⇒ 任何画文字的 iOS 窗口臂构建链接失败 —— ✅ **已修（上游 `cc2b3dc`，已推送）**

| 项 | 内容 |
|---|---|
| 现象 | `applyIosWindowedArm`（`src/ios.ts:103` 起）无条件执行 `cfg.sources = [skia_glue.cc, window_glue.cc, ios_present.mm]`，而 `src/index.ts:1153` 在此之前刚把 `vendor/skia_text_glue.cc` push 进 `cfg.sources`（因为程序用了 `flash.text`）并加上 `ASC_HAVE_TEXT`。源丢了、define 留着 ⇒ 生成的 C 引用 `_sk_textlayout_*`，链接期报一串 undefined symbol |
| 实证 | `ui-demo/ios-touch-demo`（纯 asaotui 库，kit 大量用 `text()`）首次构建：`ld: symbol(s) not found: _sk_textlayout_new_paragraph / _sk_textlayout_paint / _sk_textlayout_rects_for_range …`，全部来自 `o0-IosTouchApp.c.o` |
| 影响 | **任何画文字的 iOS 窗口臂 app 都构建不出来**——而 `asaotui` 没有一个页面不画文字。`examples/ios`（阶段四百八十八的探针）没撞到，只因为它不画字 |
| 库侧绕路（已实装，**上游修好后待退役**） | `ui-demo/ios-touch-demo/run-ios.cjs` 用同一 triple/defines 预编译 `skia_text_glue.cc`，做成 `libastextglue-asaotui-workaround.a` 放进 `build-tools/skia-src/out/ios-arm64{,-sim}/` —— `applyIosWindowedArm` 会枚举该目录**所有** `.a` 进链接行，名字又排在 `libskparagraph.a` 之前（静态库顺序刚好正确）。**这是绕路，不是修**：它往共享依赖树里放了一个文件，故文件名带 `-asaotui-workaround` 标记，编译器修好后 `rm` 掉即可。**现状**：两份归档已从两个 skiaOut 移出；`run-ios.cjs` 的生成逻辑还在（缺归档时仍会重编一份）⇒ **退役 = 删掉该段 + 去掉 `--cflag -UASC_HAVE_CURL`**。已实测：归档在场时与编译器自编的 text glue **不产生重复符号**，故留着也不会坏 |
| 建议（上游） | `applyIosWindowedArm` 保留 `cfg.sources` 里已存在的 `skia_text_glue.cc`（或与 `ASC_HAVE_TEXT` 同口径：有 define 就必须有源）。属**工具链缺口**，不涉 AIR 语义 |
| 状态（上游 `cc2b3dc` 已修） | ✅ **工具链缺陷，已修**：`applyIosWindowedArm` 不再无条件 `cfg.sources = [三个固定文件]` —— 源表里已有 `vendor/skia_text_glue.cc`、或 defines 里有 `ASC_HAVE_TEXT` / `ASC_HAVE_TEXT=*` 时**保留/补上**该源（`as3compiler/src/ios.ts`）。与 G53 合并为一条规则：**define 不得活得比它的翻译单元久**。实测（iPhone 16 Pro 模拟器，绕路归档**不在场**）：只画文字的窗口臂构建成功；文字 + 仅声明 `URLRequest` 的窗口臂构建成功并运行（`iosgap: ready req=true` / `frames ok`）。修前同一探针：`ld: symbol(s) not found for architecture arm64`（一串 `_sk_textlayout_*`）。回归钉 `as3compiler/test/unit/ios.ts`（3 条）；全量 `node test.ts`：examples **369/369**、unit **415/415** |
| 证据落盘 | `ui-demo/ios-touch-demo/README.md`、`ios-touch.console.txt` |

### G53 —— `--target ios --ios-window` **不清洗 `cfg.defines`**，`ASC_HAVE_CURL=1` 留存 ⇒ iOS 无 curl 树，编译期就失败 —— ✅ **已修（上游 `cc2b3dc`，已推送）**

| 项 | 内容 |
|---|---|
| 现象 | `applyIosWindowedArm` 覆盖了 `sources` / `objects` / `includePaths` / `linkPaths` / `linkLibs` / `frameworks`，**唯独没动 `cfg.defines`**。`--air-app` 的 `detectNetworking`（`src/air-app.ts`）只要在编译面里扫到 `URLRequest` 或 `air.net.WebSocket` 就加 `ASC_HAVE_CURL=1` + curl include/lib —— 而 iOS **没有** curl 树：`vendor/curl/lib` 只有 `macos-arm64` / `windows-x64` / `windows-x86`，iOS SDK 也不带 libcurl |
| 实证 | `ui-demo/ios-touch-demo` 构建：`fatal error: 'curl/curl.h' file not found`（生成的 C 在 `#if defined(ASC_HAVE_CURL)` 里无条件 include）；补上 include 后链接期报 `_curl_global_init / _curl_share_init / _curl_slist_append …` undefined。触发源是 kit 的 `ImageWidget.as`（`flash.net.URLRequest`），**本 app 一个网络调用都没写** |
| 影响 | 只要编译面里有任何 `URLRequest`（asaotui 的 `ImageWidget` 就是），iOS 窗口臂就构建不出来。注意 `applyIosBaseArm`（非窗口形态）**已经**做了链接集清洗并报明丢弃项，窗口臂漏了同一件事 |
| 库侧绕路（已实装，**上游修好后待退役**） | `run-ios.cjs` 传 `--cflag -UASC_HAVE_CURL`。`cfg.cFlags` 落在**每个编译步骤的 `defineArgs` 之后**（`buildIosSteps`），而生成的 C 把整个 curl 后端包在 `#if defined(ASC_HAVE_CURL)` 里 ⇒ 取消定义后走「无后端」诚实路径（`as_job_run` 报 `AS_JOB_ERR_UNSUPPORTED`，不静默假装成功）。**链接步骤不含 `cfg.cFlags`**，所以这只能靠 `-U`，补 `-L`/`-l` 是无效的。**现状**：上游已在 `cfg.defines` 层丢弃该宏（并报明），这个 `-U` 现在是**无害冗余**，退役时一并删掉 |
| 建议（上游） | iOS 窗口臂与 `applyIosBaseArm` 同口径清洗 `cfg.defines` 中的 `ASC_HAVE_CURL`（并**报明**丢弃）；若将来真要 iOS 网络，应先补 iOS curl 树再保留该 define。属**工具链缺口** |
| 状态（上游 `cc2b3dc` 已修） | ✅ **工具链缺陷，已修**：新增 `dropIosHostOnlyDefines(cfg)`，**两个 arm**（`applyIosWindowedArm` 与 `applyIosBaseArm`）都丢弃 `ASC_HAVE_CURL` / `ASC_HAVE_CURL=*` / `CURL_STATICLIB*` 并**报明**：`[ios] no iOS curl tree: dropped ASC_HAVE_CURL=1 -- flash.net networking reports "no backend" on iOS`。`flash.net` 因此走运行时诚实的「无后端」路径（不静默假装成功）。实测（模拟器）：修前 `fatal error: 'curl/curl.h' file not found`（补 include 后链接期再报 `_curl_global_init / _curl_share_init / _curl_slist_append …` undefined）⇒ 修后同一探针构建成功并运行。回归钉 `as3compiler/test/unit/ios.ts` |
| 证据落盘 | `ui-demo/ios-touch-demo/README.md`、`ios-touch.console.txt` |

### G54 —— iOS 窗口臂**没有把安全区 insets（与 pixelRatio）桥接给 AS3** ⇒ `MobileEnv` 只能如实答 0，页面会画进刘海/状态栏 —— ✅ **已修（上游 `a0a1276` + `0aaf471`，已推送）**

| 项 | 内容 |
|---|---|
| 现象 | `vendor/ios_entry.mm:139` 确实取了 `vc.view.safeAreaLayoutGuide`，但**只用于 UIKit 文本宿主自己的日志视图约束**（`#else` 分支，非窗口臂）。窗口臂走 SDL，AS3 侧没有任何通道能读到 insets；`pixelRatio` 同理（`window_glue.cc` 只有 macOS 的 `backingScaleFactor`，iOS 走 SDL 查询，AS3 看不见） |
| 实证 | `ui-demo/ios-touch-demo` 在真机 iPhone 17 Pro Max 上报 `env … safeArea=0/0/0/0`，截图里 appBar 标题贴在状态栏区域——`appBar({ safeArea: "top" })` 这个 opt **写了但不生效**，因为没人告诉它 inset 是多少 |
| 影响 | **手机 app 的第一道坎**：`Env.safeArea` 是 kit 唯一的平台事实入口（`Env.as` 的设计就是「平台事实一个接口、一个消费点」），答 0 意味着 `safeArea: true` 的容器不做任何避让。`MobileEnv` 因此只能**如实答 0**——硬编一个现代 iPhone 的 `(47,0,34,0)` 会在没有刘海的设备上凭空多出内边距，且**静默** |
| 库侧现状（不是绕路，是诚实） | `kit/asaot/ui/MobileEnv.as` 把 `safeArea`/`pixelRatio` 做成**构造参数、默认 0/1**，并在文件头写明「没人数过就答 0，不猜」。`appBar`/`tabBar` 的 `safeArea` opt 已经接好，编译器一旦桥接真值就自动生效，**库侧零改动**。⚠️ **订正**：最后半句不准确 —— `MobileEnv` 是**构造参数制**，真值要由**壳**读 `Screen.mainScreen.safeArea` / `.contentsScaleFactor` 再传进去，**库侧不是零改动**。`ui-demo/ios-touch-demo/src/Main.as:96` 现在仍是 `new MobileEnv(1, 0, 0, 0, 0)`（硬编）⇒ **接线是库侧剩余项**（另见 `MOBILE.md` B9「安全区 / `pixelRatio` 查询」仍标着「**增强**（AIR 无此 API）」，该判定已随本条订正失效） |
| 建议（上游） | `ios_present.mm` 把 `safeAreaLayoutGuide` 的四边 insets（换算成逻辑点）与 backing scale 暴露给运行时（与 `Capabilities.screenDPI`/`touchscreenType` 同级的平台查询），供 `Env` 消费。~~属**增强/工具链**（AIR 在 iOS 上由平台视图自动避让，本项目自绘 ⇒ 必须自己拿）~~ ⇒ **原判定已订正：这是遗留欠账，不是增强**。AIR 官方参考：`flash.display.Screen.safeArea`（**AIR 50.0**，只读 `Rectangle`：「排除刘海/曲面边等内容可能不可见的区域；无刘海设备上等于 `visibleBounds`」）、`Screen.contentsScaleFactor`（**AIR 50.0**）。AIR **不**自动避让 —— 它给的是**查询 API**，由开发者自己处理。按本文档纪律（AIR 有、我们无 ⇒ 缺陷）本条归 `### 遗留待开发`，**不是** `### 增强待做` |
| 状态（上游已修：`a0a1276` + `0aaf471`） | ✅ **遗留欠账，已修**。① `Screen.safeArea`（AIR 50.0）：符号表 + `Screen_get_safeArea` + `_safe_area` 槽（进 GC props 表）+ `Screen_mk` 缓存**第三个活 `Rectangle`**（AIR 重复读是同一对象）+ `as_screen_safe_area`；桌面/web 答 `visibleBounds`，iOS 经 `ios_safe_area_insets` 读 UIKit `safeAreaInsets` 并按 `bw/ww`、`bh/wh` 折进 `Screen` 显示空间。**iPhone 16 Pro 模拟器实测**：`bounds=0,0,402,874` / `visible=0,0,402,874` / `safe=0,62,402,778`（灵动岛 62pt + home indicator 34pt）。② 选窗规则按**面积**优先、foreground-active scene 加小分、`keyWindow` 加更小分、**隐藏窗口不淘汰**（实测 SDL 那个窗口 `hidden=1 key=0` 却带着正确 insets；「跳过隐藏 + 只认 keyWindow」的第一版会退回 `bounds`）。③ `Screen.contentsScaleFactor`（AIR 50.0）：macOS `NSScreen.backingScaleFactor` / Windows 物理÷逻辑显示比 / iOS `UIScreen.scale` / web `window.devicePixelRatio` / 无后端答 `1.0`（不答 0）。④ 顺带补齐 AIR 31.0 的 `Screen.mode`/`modes` + `flash.display.ScreenMode`（四个只读 int，无公开构造器 ⇒ `new ScreenMode()` **响亮报错**）与 AIR 2.6 的软键盘面（`SoftKeyboardEvent` 三常量 + 五参全必填构造、`InteractiveObject.needsSoftKeyboard` / `requestSoftKeyboard()`）。**实测抓到并修掉一处「半空对」**：`Screen_get_mode` 原先只判查询成败、不判后端是否支持，而 SDL 在 iOS 上仍答得出当前模式 ⇒ 出现 `mode=402x874` 配 `modes=null`（AIR 从不产生）；现在两个 getter 共用同一个支持开关。**实测**：宿主窗口臂 `contentsScaleFactor=2` / `mode=1800x1169 rr=120 cd=32` / `modes=88`；宿主无窗口 `scale=1` / `mode=null modes=null`；iPhone 16 Pro 模拟器 `scale=3` / `mode=null modes=null` / setter 无效果（AIR 移动端口径）。示例 `as3compiler/examples/screen-mode.as` + 清单；钉 `as3compiler/test/unit/screenmode.ts`（39 条）+ `platform.ts`（5 条 safeArea）；全量 `node test.ts`：examples **370/370**、unit **416/416** |
| 证据升级（2026-12-22，本轮） | ✅ **本机装有 AIR SDK 51.4.1**（`~/Documents/Software/AIRSDK/AIRSDK_51.4.1`，`mxmlc` + `adl` 均可用；`air-check/README.md` 里那份 `/d/Adobe/...` + `mxmlc.bat` + `adl.exe` 是 Windows 机器上的旧记录）⇒ 本条**已从「只读官方参考」升级为 adl 实测**（探针 `as3compiler/temp/g54-air/`）。实测同时抓出并**修掉 7 处与 AIR 不符**（此前全部只按参考实现）：① 刘海屏上 `safeArea` **不等于** `visibleBounds` —— AIR 把左、上两条边各内缩 `NSScreen.safeAreaInsets.top`（实测 38pt）、右/下不动，无刘海屏才等于 `visibleBounds`（外接 2560×1440 实测）；② `ms.mode === ms.mode` 在 AIR 为 **true**（原先每次读新建）；③ `getQualifiedClassName(mode)` 是 `flash.display::ScreenMode`（原先裸名）；④ 设 `mode` 在 AIR **不抛也不生效**（非全屏与全屏都是；参考写的「非全屏抛异常」在本机不成立）—— 原先抛 `Error`；⑤ `new ScreenMode()` 是 `ArgumentError #2012`、文案恰为 `Error #2012`（原先 `Error` + 自造文案；带参构造两边都是**编译期**错）；⑥ `SoftKeyboardEvent.toString()` 有自己的形状（原先继承 `Event`）；⑦ `clone()` 返回 `SoftKeyboardEvent` 并保留 `relatedObject` 身份与 `triggerType`（原先返回 `Event`）。回归钉 `test/unit/screenmode.ts` **43 条**（39 → 43）+ `platform.ts` 新增 macOS safe-area 钉 |
| 如实报明的遗留 | ① **移动端 `mode` / `modes` 同时为 `null` 仍属参考口径**：桌面 adl 的 `-profile mobileDevice` 仍报宿主屏幕（实测），无法这样验证。② `modes` 是 **SDL 枚举口径**（本机 88 条、含当前模式），AIR 自己枚举 60 条且**不含**当前模式；桌面 `ScreenMode.width/height` 是 SDL 口径（macOS 为点）。③ macOS `safeArea` 只在 `safeAreaInsets.top` 非零这一种组合上实测过，其它 inset 组合未测。④ 无后端弹虚拟键盘 ⇒ `SoftKeyboardEvent` **只成型、不派发**；`requestSoftKeyboard()` 如实答 `false`、**不伪造焦点**（AIR 文档写它会把焦点给该实例）。⑤ `softKeyboard` / `softKeyboardInputAreaOfInterest` 仍未实现。⑥ 非 `InteractiveObject` 的 `relatedObject` 两边都是 `TypeError #1034`，但我们的文案比 AIR 的裸 `Error #1034` 更详细（全局既有差异，未在本轮改）。⑦ iOS 舞台尺寸仍来自描述符（`440x956`）而非屏幕（`402x874`）—— AIR 在 iOS 上舞台即屏幕，单列一条 |
| 证据落盘 | `kit/asaot/ui/MobileEnv.as` 文件头、`ui-demo/ios-touch-demo/ios-touch.png`、`README.md`；上游 `as3compiler/docs/{zh-cn,en}/ios.md`、`TODO.md` |

---

### G55 —— iOS 窗口臂**上屏几何把舞台顶部裁掉 82 点**（曾被误判为「文字引擎 / 字体 / ICU 缺口」）—— ✅ **已修（上游 `a0a1276`，已推送）**

> 本条是在验证 G52 时顺带撞到并修掉的：G52 修好后「能构建、能跑、帧能上屏」，但**文字零字形**。它当时不在登记范围内，故补登于此，免得下一位再往字体/ICU 方向查。

| 项 | 内容 |
|---|---|
| 现象 | iOS 窗口臂上 `TextField` 零字形，而深色底等图形正常上屏 |
| 排除链（都实测过） | ① 排版度量与 macOS **完全一致**（`textWidth=129.41015625` / `textHeight=24` / `numLines=1`）⇒ 字体解析、ICU、shaping、paragraph 全对；② paint **确实被调用**（light 路径 `drawGlyphs`），typeface 解析成功、10 个 glyph、颜色正确，canvas 读回有墨（`ink=412/4096`）；③ 上屏缓冲里**也有**那抹绿（`greenInk=824`，RGBA premul、alpha 全 255、样本像素 `05aa05ff`）且位置正确（bbox `[23,43..150,61]`）；④ 但屏幕整图**零绿像素**，而整图主色 `(16,16,16)` 证明那层深色**确实是我们的帧** |
| 根因 | 帧 `440x956`，root view/layer `402x874`。`contentsGravity = kCAGravityTopLeft` + `masksToBounds` 在该宿主下**实测为底对齐** ⇒ 顶部 `956 − 874 = 82` 点被裁，所有 `y < 82` 的内容（含 `y=40` 的 `TextField`）落在屏幕外。**决定性隔离**：文字挪到 `y=400` **正常显示**，而顶部 `(20,40)` 的绿矩形**不显示** ⇒ 是**位置**问题，不是文字问题 |
| 修法 | 不依赖 gravity，每帧**显式摆几何**：`layer.bounds = (0,0,w,h)`、`layer.position = (w/2,h/2)`（默认 anchor `0.5/0.5` ⇒ 左上角钉在视图原点）、`masksToBounds = NO`；attach 不再依赖 `contentsGravity` 与 layer 裁剪 |
| 实测 | 12 条标尺带精确落在屏幕点 `0,40,…,440`，参考带 `760/800/840`，舞台 `y` 与屏幕点 **1:1**；超尺寸内容改在**右/下**裁（对齐 AIR 的顶左 1:1 语义）；原 `y=40` 的 `TextField` 正常显示，点坐标 bbox `[23.0,43.0..150.7,61.3]` |
| 教训（写给下一位） | 度量一致 + canvas 有墨 + present 缓冲有墨 ⇒ 剩下只可能是**上屏几何**，不要再往字体/ICU 归因。临时诊断已全部清掉（`vendor/skia_text_glue.cc` 回到提交态、`vendor/ios_present.mm` 无探针、构建零 `trace-*` 输出），清理后文字仍正常 |
| 遗留 | iOS 舞台尺寸仍来自描述符（`440x956`）而非屏幕（`402x874`）—— AIR 在 iOS 上舞台即屏幕，**单列一条**，与本条（上屏几何）无关 |
| 状态 | ✅ 已修；钉 `as3compiler/test/unit/ios.ts` 2 条（显式 `layer.bounds`/`layer.position`；`masksToBounds = NO` 且全仓无 `= YES`）；全量回归 examples **369/369**、unit **415/415** |

### G56 —— `--air-app` + `--ios-headless` **define 活得比翻译单元久**（`ASC_USE_WINDOW` 留存）⇒ 链接失败 —— ✅ **已修（上游 `a0a1276`，已推送）**

| 项 | 内容 |
|---|---|
| 现象 | `--air-app` + `--ios-headless` 构建在链接期失败：`applyIosBaseArm` 已把 `window_glue.cc` 连同 SDL2 / host 预编译对象一起丢掉，但 `--air-app`（`src/air-app.ts`）注入的 `ASC_USE_WINDOW=1` 还留在 `cfg.defines` 里 ⇒ 生成的 C 引用 `_sk_menu_install_app` / `_sk_dock_bounce` / `_sk_clipboard_get_text` / `_sk_display_usable_bounds` 等一串符号 |
| 根因 | 与 G52/G53 **同一类**：define 不得活得比它的翻译单元久。`effectiveDefines` 不会把被丢的 define 补回来，所以 base arm 直接丢就是正解 |
| 修法 | `applyIosBaseArm` 在「无 Skia 早退」**之前**丢弃 `ASC_USE_WINDOW` / `ASC_USE_WINDOW=*`，并报明：`[ios] no window backend in this shape: dropped ASC_USE_WINDOW=1 -- menus, Dock, clipboard, screen queries and touch answer their no-backend values -- a program that needs the window backend must be built with --ios-window` |
| 实测 | 构建 exit 0；运行 `headless: screens=1 bounds=0,0,0,0 visible=0x0 colorDepth=32` / `headless: ok`；剪贴板明确报 `not implemented by this build: Clipboard.setData (this build has no clipboard backend; the value stays in the Clipboard object)` ⇒ **诚实答复，不静默降级** |
| 状态 | ✅ 已修；钉 `as3compiler/test/unit/ios.ts` 2 条（ios 组 36 → 38） |

### G57 —— iOS 窗口臂**舞台尺寸取描述符而非屏幕** ⇒ 舞台小于屏幕的设备上**右/下留黑边**（AIR 在 iOS 上舞台即屏幕）—— ✅ **已修（上游 `as3compiler`）**

> G55 的「遗留」行当时就写明「舞台尺寸仍来自描述符而非屏幕 —— **单列一条**，与本条（上屏几何）无关」。本条即那条：G55 修好上屏几何之后，它才第一次**看得见**（此前表现为「顶部被裁」，被误归到几何问题里）。

| 项 | 内容 |
|---|---|
| 现象 | 描述符舞台小于设备屏幕时，帧按 1:1 钉在左上角，**右侧与下方是纯黑**。真机 iPhone 17 Pro Max（屏幕 440×956）跑 `ui-demo/ios-touch-demo`（描述符 402×874）：实测像素边界 **x=402pt / y=874pt 起全黑**（`ios-touch.device.png`，1320×2868）。模拟器 iPhone 16 Pro（屏幕 402×874 = 舞台）**无黑边** |
| 排除链（都实测过） | ① 不是坐标换算：同一条 tour 实测 `scale stage/window = 0.9999999842047691`（G55 修好后触摸与上屏都是 1:1）；② 不是安全区：`Screen.safeArea = 0,62,440,860` 已如实桥接、`env safeArea=62/0/34/0`；③ 不是系统把窗口缩小了：`Screen.mainScreen.bounds = 0,0,440,956` 就是全屏，黑边恰好从舞台右/下缘起算 |
| 根因 | `stage.stageWidth/Height` 仍取描述符宽高，层按帧尺寸上屏（G55 的显式几何），屏幕剩余部分**没有任何像素来源** ⇒ 黑 |
| AIR 口径 | AIR 在 iOS 上**舞台即屏幕**。`as3compiler/docs/zh-cn/ios.md` §5 末段已改写为「已修」，§8 的缺口条目同步划掉 |
| 修法（已实施，编译器侧） | 初始窗口的逻辑尺寸在 iOS 上改取 `UIScreen.bounds`（点、当前接口方向）：`vendor/ios_present.mm` 新增 `ios_screen_bounds`，`vendor/window_glue.cc` 新增 `sk_window_stage_size`（**仅 `ASC_IOS`** 改写这一对，其余平台与取不到屏幕时答 0、**不动调用者的数**），`src/runtime.ts` 的 `as_window_initial_stage_size` 包一层（无窗口后端 / 纯 C 各有 0 桩），`src/emit.ts` 的 `Stage_showWindow` 在记下 `design_w/h` **之后**、定 `w->lw/lh` **之前**用它。描述符宽高仍是 design 尺寸与兜底；**桌面 / web / 纯 C 的描述符语义不变**（web 胶水提供同名符号并答 0） |
| 舞台坐标系（口径澄清） | 舞台尺寸仍由 `scaleMode` 决定：noScale ⇒ 舞台就是屏幕（1:1）；showAll ⇒ 仍是描述符 design 尺寸、内容按 `min(lw/dw, lh/dh)` 铺满。**两者都不再有黑边**。本 demo 显式声明 `NO_SCALE` + `TOP_LEFT`（它要量真实手机几何），根容器与 `navHeight()` 都改为从屏幕推导 |
| 实测（修后） | 真机 iPhone 17 Pro Max（屏幕 440×956）：`stage 440x956`、`scale stage/window = 1.0000000298`、tour **PASS 24 checks**（多一条「舞台 == 屏幕」断言）；`--standard` 臂同样 PASS。截屏右/下边缘采样 **0/40 黑**（`edge-check.cjs`；修前 standard 口径 x≥402 pt / y≥874 pt 全黑）。模拟器（屏幕 402×874 = 描述符）两种口径均 PASS 24 |
| 回归 | 上游 `node test.ts` **370/370 examples + 416/416 单元组**；`as3compiler/test/unit/ios.ts` 新增 6 条不变量（含「纯 C 运行时必须有 0 桩」——缺它全量 examples 编译不过，已实测踩过）；`test/unit/platform.ts` 的 seam 对称钉要求 web 胶水提供同名符号（已补） |
| 证据 | `ui-demo/ios-touch-demo/ios-touch.device.png` + `.console.txt`（真机 high）、`ios-touch.device.standard.png` + `.console.txt`（真机 standard）、`ios-touch.png` / `ios-touch.standard.png`（模拟器两口径）、`edge-check.cjs` |
| 状态 | ✅ **已修**（编译器侧，随本仓一起推送）；库侧 demo 已改为由屏幕推导 |

### G58 —— iOS 窗口臂**高分辨率没接上**：默认 1x 光栅被 CoreAnimation 放大 3 倍（模糊），而 `Screen.contentsScaleFactor` 仍答 3；开 `high` 则**上屏几何与触摸/命中都不自洽** —— ✅ **已修（上游 `e453999`）**

> 与 G57 同一处现场（`ui-demo/ios-touch-demo`），但**不是同一件事**：G57 是舞台尺寸，G58 是光栅分辨率与 scale 口径。两件都因为新接的真机截屏通道才第一次看得见。

| 项 | 内容 |
|---|---|
| 现象（默认，无 `high`） | 帧按 **1 pt = 1 px** 光栅（402×874 px），CoreAnimation 放大 3 倍 ⇒ 模糊。实测：滚动条直边（x=380pt 整数像素边界）在**两个宿主**上都是 **2 个中间像素 `248/242`**；appBar 标题边峰值对比 78、过渡带 6 个中间像素 |
| 现象（开 `high`） | 帧变 3x，但上屏几何与触摸都不自洽：tour 实测 **FAIL** —— `tap -> clicks=1 router press=2 taps=2 lastTap=appBar[bar]`、`drag offsetY 0 -> 0`、`tab still 0`；截图整屏近空白 |
| 根因（实测定位四处） | ① `ios_present.mm` 把帧**像素**尺寸当 `layer.bounds` 的**点**，而呈现走的是**根视图自己的 layer**（bounds = 宿主视图尺寸）⇒ 窗口被撑大 → SDL 报 3 倍大逻辑尺寸 → `do_resize` 重建 3 倍大 surface → 再撑大：`ASC_S3D_TRACE=1` 实测三帧内 **402 → 1206 → 3618 → 10854 点**，触摸坐标同时被越除越大（探针 1:1，随后 `stageX = 201/9`；kit 布局两分辨率下逐字节相同 ⇒ 是窗口换算/命中错，不是布局错）。② 即使尺寸换算成点，**每帧写宿主视图几何**仍与 SDL 的 UIKit 布局打架 ⇒ 窗口逻辑尺寸在注入帧与泵出帧之间漂移，触摸往返 **1.0011**。③ 只靠 `contentsGravity` 不够：真机实测**底对齐**（顶部 82 pt 黑）。④ 光栅 scale 不能一刀切：真机 high 的帧是**窗口像素**（1320×2868 对应 440×956 pt 窗口）而入口 w/h 仍是描述符 402×874 ⇒ 一律 `pw / w` 答 3.28，1320 px 的帧被缩进 1206 设备像素（字形边平均中间像素 2.79 vs 模拟器 1.64）；一律「帧像素 ÷ 窗口逻辑宽」在 standard 下答 0.914，会把 402 px 帧拉伸铺满 440 pt |
| 修法（上游 `e453999`） | 帧画到**自建 sublayer**（显式 `frame` 用点、`contentsScale` = 光栅 scale、`masksToBounds = NO`），**绝不写宿主视图几何**；`window_glue.cc` 在帧像素尺寸确立处记 `c->scale`（帧像素 == 窗口像素 ⇒ 按窗口逻辑宽；否则 `pw / w`；resize 后用 `do_resize` 量出的那一对），呈现时直接取它。单元钉子换成新不变量（sublayer 点几何 + contentsScale、不得写根 layer 几何、scale 两种口径、呈现时不得反推 scale） |
| 修后实测 | 模拟器（帧 1206×2622）：无 `s3d_trace resize`、触摸往返 1.0、tour **PASS 11**；标题边峰值 231 / 0 个中间像素（1x 时 78 / 6 个）。真机（iPhone 17 Pro Max，帧 1320×2868）：标题边平均中间像素 1.49、峰值 229、触摸往返 1.0、tour **PASS 11**。上游全量 `node test.ts` 416/416 |
| 库侧现状 | demo 的 `app.xml` 写 `requestedDisplayResolution=high`；kit 侧按 `pixelRatio` 做的设备像素计算**只在写 `high` 时**与光栅自洽（不写 `high` 时 `Screen.contentsScaleFactor` 仍如实答 3） |
| 与 G57 的关系 | 修 G58 时 high 下帧是**窗口尺寸**的，窗口臂按 `pw / w` 把描述符舞台铺满窗口 ⇒ high 下先看不到 G57 的右/下黑边；standard 口径下帧仍是舞台尺寸，黑边照旧。**G57 现已单独修好**（舞台取屏幕），两种口径都不再有黑边 |
| 证据 | 修复前：`ios-touch.highres.console.txt` / `ios-touch.highres.png`；修复后：`ios-touch.png` / `ios-touch.console.txt`（模拟器 high）、`ios-touch.device.png` / `ios-touch.device.console.txt`（真机 high）、`ios-touch.1x.png`（不写 high 的对照） |
| 状态 | ✅ **已修**（上游 `e453999`，编译器侧）；本条关闭 |

### G59 —— **三层嵌套闭包**把后代 cell 的指针**向上传播越过拥有它的函数体** ⇒ `Codegen error: undefined variable 'cellN'` —— ✅ **已修（上游 `src/emit.ts`，本轮提交）**

> 现场同样是 `ui-demo/ios-touch-demo`：给手机 demo 加「控件页」自检（checkbox → radio → slider 三段
> `setTimeout` 嵌套）时**编译不过**。与 G57/G58 不同，这条与 iOS 无关，是闭包 cell 传播的通用缺陷。

| 项 | 内容 |
|---|---|
| 现象（我们的编译器） | `Codegen error at 394:7: undefined variable 'cell93' in class iostouch_Main` —— 报在**最外层**闭包的第一句 |
| 触发形状 | 三层：方法 → 闭包 A → 闭包 B → 闭包 C，且**最内层捕获中间闭包 B 的局部**。方法级捕获**不是**必要条件（去掉它照样红），两层嵌套则一律没事 —— 最小复现 `temp/celllab/R2.as`（编译器仓 `temp/`，未入库） |
| 根因（代码事实） | `src/emit.ts` 的 `buildVarCells()` Pass B 把「后代需要的 cell」并进**每一个**祖先的 `needed`，再据此给祖先的 env 注入 cell 指针捕获。但 `cellN` 这个局部**只在拥有它的函数体里声明** ⇒ 位于拥有者**之上**的祖先拿到指针后，发射时引用了一个未声明的变量 |
| 修法 | Pass B 吸收后代需求时加 `isStrictAncestorBody(b, fn.body.body)` 过滤：cell 指针只沿「拥有者 → 需要它的闭包」这条链**向下**穿，不再向上越过拥有者 |
| 语义核对 | 深层捕获**仍按引用**（不是这次修出来的）：三层 + 只在最内层捕获外层局部，写回能被声明体看到（实测 `b=2 c=3;after-inner c=30;after-middle b=20;`） |
| 回归 | `examples/reg-closure-ref.as` 新增第 9 段（三层 + 中间体拥有 cell + 写回可见）；上游全量 `node test.ts` **416/416** |
| 库侧现状 | demo 的 Controls 自检三段嵌套闭包现在照常编译运行（模拟器与真机 tour **PASS 23 checks**） |
| 状态 | ✅ **已修**（上游 `as3compiler/src/emit.ts`，本轮提交）；本条关闭 |

### G60 —— `Multitouch.mapTouchToMouse`（AIR 3）**没有实现** ⇒ 触摸优先的框架**没有合法手段**关掉运行时映射出来的鼠标事件 —— ✅ **已修（上游，本轮提交）**

> 现场是 `ui-demo/ios-touch-demo` 的 **XCUITest 真手指臂**：一次真实点击之后按钮的 `click`
> 触发了**两次**、勾选框翻了**两次**（回到原状）。合成触摸（`Stage.dispatchTouch`）永远看不到这个
> 缺陷 —— 它只推手指事件，没有映射出来的鼠标事件。

| 项 | 内容 |
|---|---|
| 现象 | 真手指一次 tap：按钮 `clicks=2`、开关 `toggles=2`、勾选框 `cbA` 翻两次回到 `false`（应为 `1` / `1` / `true`） |
| 根因（代码事实） | SDL 自己就在做触摸→鼠标映射（`build-tools/sdl2-src/src/events/SDL_touch.c:278-283`，那些事件带 `mouseID == SDL_TOUCH_MOUSEID`），而 `vendor/window_glue.cc` 的泵把 `SDL_MOUSEBUTTONDOWN/UP` 与 `SDL_MOUSEMOTION` **原样**转给 AS3；AIR 3 的开关 `Multitouch.mapTouchToMouse`（默认 `true`，「the AIR runtime dispatches a mouse event in addition to a touch event for touch inputs」）在 `src/symbols.ts` 里**根本没有** ⇒ 库**关不掉**它 |
| 为什么合成探针看不见 | `Stage.dispatchTouch` → `sk_touch_inject` 只入队 `SDL_FINGER*`；SDL 的映射只对**真实**手指事件发生 ⇒ demo 自检 tour 与全部门都绿 |
| 修法（上游） | ① `src/symbols.ts` 补 `mapTouchToMouse` 静态 getter/setter；② `src/emit.ts` 生成访问器（默认 **1**，与 AIR 一致）并在 setter 里把值推给胶水；③ `src/runtime.ts` 新增 `as_touch_set_map_to_mouse`（窗口后端转发；**纯 C 另给桩**，否则非窗口 example 全红 —— 与 G57 同一个坑）；④ `vendor/window_glue.cc` 持 `g_map_touch_to_mouse`（默认 1），按 `SDL_TOUCH_MOUSEID` 过滤 **motion / down / up 三个相位**；⑤ `vendor/web_glue.cc` 补同名 seam 符号（DOM 本来就不映射，空桩） |
| 为什么按 mouseID 过滤、而不是关掉 SDL 的 hint | 过滤点在**我们读事件的地方**，不依赖 hint 的生效时机；而且**真实鼠标的 id 是设备 id**，永远不受影响 ⇒ 桌面 hover / press / click 一字不变 |
| 回归 | `test/unit/touch.ts` 新增 11 条不变量（默认 true、访问器往返且推胶水、两条 `as_touch_set_map_to_mouse`、三个相位都过滤、过滤不得自己翻旗、web seam）；上游全量 `node test.ts` **370/370 examples + 416/416 单元组** |
| 库侧现状 | `UiApp.mount()` 置 `Multitouch.mapTouchToMouse = false`；钉子 `probes/widgets/pointer-touch`（新增断言 + 变异 **M8**，**8/8 caught**）。修后 XCUITest 臂 `clicks=1` / `toggles=1` / `cbA=true`，**31 项全绿** |
| 状态 | ✅ **已修**（上游 `as3compiler`，本轮提交）；本条关闭 |

---

## 2 不是缺口：已澄清 / 已关闭

| 事项 | 结论 | 证据 |
|---|---|---|
| **「透明容器 / 纯文字行点不到」是缺口吗** | **不是缺口：这是 AIR 的命中语义**。命中测试走的是**画出来的东西**（`as_pick_hit_m` 逆序下探子件的绘制目录 + `mouseEnabled`/`mouseChildren` + `_scroll_rect` 裁剪），**不是布局矩形**。AIR 同理 —— 反过来，「alpha 0 的填充仍然吃鼠标」正是 Flash 时代做**隐形点击区**的经典写法，我们两臂都自洽 | **实测（2026-10-26，`probes/widgets/inputs`）**：`tree` 每一行只画了文字，`DIAG row1 backing chain={null:0,20,18x16}` ⇒ 在 `x=30`（文字右侧）点下去命中链直接落到根 `{null:0,0,560x640}`，行永远选不中；把每行 style 加上 `background: Fill.fromArgb(0, 0, 0, 0)` 铺满整行后，同一坐标命中 `tr:ta1`。⚠️ 库侧代价：这个 alpha-0 填充是**契约的一部分**（见 `kit/asaot/ui/tree.as` 行 style 的注释），不是装饰 —— 拿掉它，探针的 tree 点击断言当场红（本轮最初那条红就是这么来的） |
| **命中测试用 bbox 而不是逐形状** | **疑似保真差异，未实测，故不入 G 清单**：我们按「绘制目录里的边界盒」判定，AIR 按**填充几何**判定 ⇒ 一个三角形/圆角的填充在我们这里整块 bbox 都算命中（更宽松，方向是「多点得中」而不是「点不中」）。UI 场景里几乎不可见，但**不能凭直觉断言 AIR 也一样** | 要判清需一条探针：画一个三角形 `beginFill` + `moveTo/lineTo`，在 bbox 内、三角形外派发 `dispatchMouse`，两臂对照命中目标（AIR 侧靠 `hitTestPoint`）。**证据到手前不立案** |
| **AS3 无 FFI**（纯 AS3 源调不到 C 函数） | **是我方设计前提，不是缺口**。正因如此，UI 库坚持纯 AS3 就**不需要** FFI。若将来要把布局换成 native Yoga，才需要「内建类 implements 用户 `.as` 接口」 | `as3compiler/docs/zh-cn/enhancements.md` E11（未排期） |
| **内建类 implements 用户 `.as` 接口** | **已实测通过**（正例 `x=120`、`is` 为真；反证报 `does not implement method 'bogus'`）⇒ 若走 native 路径，架构也无需回退 | [`reviews/probe-builtin-implements-user-iface-2026-10-22.md`](reviews/probe-builtin-implements-user-iface-2026-10-22.md) |
| **`System.exit` 是否 AIR 也没有** | **不是「也没有」**：用真 AIR（51.4.1）判清，AIR **有** `exit(code:uint):void` ⇒ 归 G1（欠账），不是「平台边界」 | `air-check/SystemExitProbe.as` |
| **「退出要调 `System.exit`、所以我们缺了就没法退出」** | **前提就不成立**：惯用路径是 `NativeApplication.nativeApplication.exit()`，**我们已支持且实测跑通**（AOT `EXIT=0`；AIR 侧驱动一直这么写） | [`reviews/probe-exit-paths-2026-10-22.md`](reviews/probe-exit-paths-2026-10-22.md) |
| **「本机无 AIR SDK」** | **旧结论已推翻**：本机装有 **AIR SDK 51.4.1**，`mxmlc`（Java 正常）与 `adl.exe` 均可本地运行 | [`air-check/README.md`](air-check/README.md)、[`README.md`](README.md)「本机环境」 |
| **`-w` 之外，库用到的写法** | **全部原生支持、无需绕路**（见 §3） | [`layout-check/README.md`](layout-check/README.md) §dogfooding 3 |
| **G12「大字节缓冲后堆分配挂起」** | **不是缺口，已结案**：实证是见证程序把三个脚本作用域容器声明在 `showWindow()` 之后（该调用不返回 ⇒ 初值永不执行 ⇒ 引用变量停在 `NULL` ⇒ `push` 抛 `#1009`）。去掉 134400 大缓冲症状不变；把声明顺序修好后带大缓冲也能跑完 | [`reviews/probe-g12-2026-10-23.md`](reviews/probe-g12-2026-10-23.md)、[`probes/g12-ab/`](probes/g12-ab/) |
| **G11「同源两次构建产出不同的 C」** | **不是缺口，已结案**：不是生成器随机，而是**测量在另一个进程正改写的编译器树上进行**。失败构建在 `阶段二四七` 提交前 **24 分钟**；同一个坏法在**同一分钟、另一个程序**的产物里原样出现，且两者 84 秒内**收敛**（20→1→0 条 C 错）；冻结树上 5 次构建**逐字节同一份 C**。旧处置「先重跑一次」已废止，改为**先看编译器树状态** | [`reviews/probe-g11-nondeterminism-2026-10-23.md`](reviews/probe-g11-nondeterminism-2026-10-23.md)、[`probes/g11-nondeterminism/`](probes/g11-nondeterminism/) |
| **`Array(x)` 是「复制数组」吗** | **不是缺口，是 AS3 事实**：`Array(3)` 得长度 3 的空位数组、`Array([1,2])` 得**长度 1** 且 `[0]` 就是那个数组、`Array(a) === a` 为 false。双臂实测一致（8 格 AGREE；门 §7b）⇒ 库内**禁止**用 `Array(v)` 做「单值/列表归一」，一律 `OptionSupport.list(v)` | [`probes/array-coerce/`](probes/array-coerce/) |
| **`stage.showWindow()` 不返回**（而是把主线程交给帧/消息循环） | **是我方窗口后端的已知平台事实，不是缺口**（要改成非阻塞得动整个事件循环架构）。但它的后果必须写明：**顶层语句在 `showWindow` 之后永不执行，包括 `var x = …` 的初值**；`setTimeout` 也必须在它之前注册。AIR 桌面端不阻塞 ⇒ 同一份源码在 AIR 里这些变量会被正常初始化。⇒ 写窗口程序时**所有 setup 前置** | `probes/array-scope/Main.as` 头注释（SETUP ORDER）、`examples/*window*.as` |
| **G29「`overflow` 存了不画」是编译器缺口吗** | **不是缺口，已结案**：编译器**早就有**做这件事的两条路 —— `DisplayObject.scrollRect` 与 `mask`，`adl 51.4.1` 与我们 AOT 十格**逐像素相同**（子树/孙件/跨界描边/滤镜外溢/`cacheAsBitmap` 烘焙/嵌套/`TextField` 子件/半透明遮罩）。缺的只是**库侧消费**（`UiNode.applyOverflowClip()`，2026-10-30 已落地）。⚠️ 顺带量到一条**真**差异但与裁剪无关：裁剪边恰为 `.5` 且整数部分为偶时 AIR 取银行家舍入、我们半上入 ⇒ 多画 1 设备像素（已按 `遗留待开发` 入编译器仓库） | [`as3compiler/examples/overflow-clip.as`](../as3compiler/examples/overflow-clip.as)、[`as3compiler/temp/g29/`](../as3compiler/temp/g29/)、`probes/widgets/clip` |
| **「节点的布局盒是 26×219，为什么只有文字那一段可点」** | **不是缺口，是 AIR 的规则**：拾取问的是**绘制内容区域**（`as_pick_hit_local` → `as_obj_region_hit_local(o, lx, ly, 1)`，`emit.ts:17966`），不是布局盒 —— 画了填充/描边的 Sprite 才算命中，空 Sprite 再大也穿过去。编译器自己的注释就是按 `adl 51.4.1` 实测写下的（`emit.ts:17969-17982`）。**库侧的应对不是绕路，而是正确写法**：行的底噪用 `Fill.fromArgb(0, 0, 0, 0)` 铺满（alpha 0 也是「画了」，因为这不是像素测试），`tooltip`/`menu` 一类纯文字浮层同理 | `probes/widgets/inputs`（`tree` 每行的可点区域）、`STATUS.md` 缺陷 #24 |

---

## 3 正面结论：库用到的写法**全部原生支持、无需绕路**

（用自家编译器编自家库时逐项确认，见 [`layout-check/README.md`](layout-check/README.md)）

- 接口 `implements` + 经接口变量分派；接口 vtable 与一致性检查都覆盖（含内建类）
- `Boolean(obj.prop)` **动态属性读** —— ⚠️ **此条曾被写得过宽**：17 格真值矩阵实测后收窄为「作者侧各种拼写全对」，唯独 **`Boolean()` 用在*静态声明为 `Object` 的局部量*上**会退化成指针测试 ⇒ **见 G9**（✅ 阶段二百四十八已修，26 格 A/B 现 0 差异）
- `Math.*`、`isNaN`、`toFixed`
- 数组字面量 / `push` / 下标；**数组进 `Object`（或 `*`）槽后仍保持身份与派发**（`is Array` / `as Array` / `.length` / 下标 / `join` / `String()`）—— ✅ 阶段二百五十三已修（修前 `is Array` 被折成 `false`、`is <用户类>` 直接崩，见 G14；回归钉 `probes/style-fromany/`）
- `switch`、`for` / `while`、`?:`、`&&` 值语义
- 字符串 + 数字拼接
- `as` 转换、顶层脚本、多文件编译
- `flash.filesystem.File` / `FileMode` / `FileStream`（AIR 侧驱动写结果文件用；编译器 stage 64 已支持）

---

## 4 与编译器仓库的边界

- 本文档位于 **`asaotui/`（工作区）**，**不是** `as3compiler/` 仓库的一部分。
- 本文档只**登记**。登记的缺口一旦立项修复，**代码改动落在 `as3compiler/`（含 `TODO.md`、版本号、全量回归）**，本文档只回写判定与状态（G1/G4/G8/G9 均按此办理）。

## 5 将来若某条要立项（备查，不进编译器仓库）

登记项的立项入口按 AGENTS.md §1.5 的硬判据分流：

| 判定 | 入口（`as3compiler/TODO.md`） |
|---|---|
| **遗留欠账**（AIR 有、我们无）——G1、G2 | `### 遗留待开发` 表（附「`adl` 实测证据」一栏） |
| **增强 / 工具链**——G4、G6 | `### 增强待做` 表（须 opt-in、绝不静默、跨端差异显式列出） |
| **实现限制 / 后端缺口**——G3、G5 | 先补 `adl` 实测，再按上两行之一归类（**不得凭直觉入表**） |

立项 = 占阶段号 + 升版本 + 全量回归，属**项目级承诺**，须先取得项目负责人同意。
