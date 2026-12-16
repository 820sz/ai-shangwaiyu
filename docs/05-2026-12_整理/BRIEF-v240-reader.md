# BRIEF · v2.40 阅读器（W1，Lead 自己做）

> 用户 2026-12-16 下午原话（配 4 张截图，第 1、4 张是阅读器）：
> ① 下滑时顶部 UI 一直挂着，「我要的是顶部 UI 会随着内容往下滑自然收起」，不然阅读器内挤、阅读器小；
> ② 工具箱的「丰富形式」等点了之后没有系统提示「正在生成，请在文章末尾查看」「生成完毕」；
> ③ 中文翻译的 UI 利用率和布局挺烂。
> 方案：`PLAN-v2.40-2026-12-16.md` §3-W1。基线：v2.39.0 的 A 全玻璃 / B 纸面两套皮肤与工具箱全部保留。

## 1 改什么

文件：`lib/screens/input/material_reader_screen.dart`、`lib/widgets/reader_paper.dart`（仅译文令牌/调色板如需）、`lib/services/material_blocks.dart`（只加测试注入）、阅读器测试与渲染。

### 1.1 顶栏随滚动自然收起（overlay + slide/fade）

- 现状：`_buildReaderBody` 里 `Column([_readerTopBar(), ..., Expanded(list)])`，顶栏永远占 52px；`_onScroll` 无收起。
- 目标：
  - 顶栏（返回 / 进度胶囊 / Aa）变为**叠在正文上的浮层**（`Stack` + `Positioned(top:0,left:0,right:0)`），初始内容顶部留出顶栏高度；玻璃卡 A / 纸面 B 均适用。
  - 下滑（offset > ~24 且向下 delta > 4）→ 顶栏上滑 + 淡出（~220ms easeOutCubic），隐藏时 `IgnorePointer`；上滑（delta < -4）或 offset ≤ 8 → 立即滑回。只在可见性变化时通知，不随每帧 setState 整页。
  - 翻到中间/底部后顶栏不应再遮正文；隐藏时顶部区域由内容占用（不跳内容、不留一条空白）。跳段/回顶/切皮肤/打开弹层后，回顶应可见。
  - **不要**让顶栏收起影响：系统返回、阅读进度落盘、翻译进度线、工具坞、追问/目录/工具箱弹层。
- 关键：`_onScroll` 里进度计算保持不变；新增轻量 `ValueNotifier<bool> _topBarVisible` + `AnimatedSlide/AnimatedOpacity`；避免每次滚动 setState 整页（性能）。
- 保留 key：`reader-top-back`、`reader-top-aa`、`reader-rail-percent`。

### 1.2 译文区布局重做（去掉竖标签列，整宽卡片）

- 现状：`_buildTranslationArea` 用 `Row(中译竖列 + 译文 + …菜单)`，13.5 号/1.8、窄列，左标签+右菜单各占一列（截图 4 显示文字被挤成细长条）。
- 目标（整宽卡片，约 `padding 12–14`，圆角 14 或左侧 2px accent 线 + 极淡 accent 底，二选一并保证浅/深对比）：
  - 头部一行：`中译`（accent 小标/标签）+ Spacer + 两个小动作（`追问`、`重翻`；也可一个「…」但**不要再单独占一列**）；可加「AI 译文」小字但不堆 slop。
  - 正文：**整宽**（无左侧竖列），字号 15（base 17 下；`ReaderType.translation` 由 13.5 → 15），行高约 1.7，`inkSoft`；长段自然换行，不在 60% 宽度里折行。
  - 点译文仍=追问这段（带原文+译文上下文）；重翻/取消/失败重试语义保持；骨架/失败/取消态用同一整宽卡片（骨架不转圈）。
  - `ReaderType` 相关：`translation` 改 15、`translationHeight` 约 1.7；更新 `reader_v239_palette_test` 等断言（旧断言 13.5 按新值改，不要守旧）。
- 不改变译文生成/队列/落库/逐段流式/取消逻辑。

### 1.3 丰富形式：生成开始/完成/失败都要有系统提示

- 现状：`_openRichForms` → `_RichFormsSheet` → `_generateBlock`；开始只把 `_blockWaiting=key` 画在块内骨架（可能在屏外），完成/失败才 SnackBar 一句，失败还没提示？确认并补全。
- 目标：
  - 点选形式后立刻 `SnackBar`（floating，可保留 3–4s）：`正在生成「表格」… 生成后排在文章末尾`（如果目标不是最后一块，用「第 N 节末尾」）；不自动跳滚动位置（保留现有「别把用户拽走」语义）。
  - 成功：`「表格」生成完毕` + 动作 `查看`（点击滚到目标块/目标段；新增 `_scrollToBlock` 或复用 `_scrollToChunk` 到目标节末尾附近）；保留 `result.note` 时拼在后面。
  - 失败：`「表格」生成失败：<人话原因>` + 动作 `重试`（直接再 `_generateBlock`）。
  - 同段同类型覆盖生成（已有语义）也走同一提示。
  - 生成中的块内 `AiWaitingTimeline` 保留（真实三步进度）。
  - 测试注入：在 `lib/services/material_blocks.dart` 的生成入口加 `@visibleForTesting` 可注入 generator（或等价）；测试里用 Completer 控制「生成中」「完成」两个时点。
- 不把生成改成写死文案/假进度；三步时间线继续真实。

### 1.4 测试与渲染

- 新测试（`test/reader_v240_*.dart`，行为按用户操作顺序；一个重异步页面一个用例一个文件，可复用 `reader_v239_harness.dart`）：
  1. 顶栏：打开阅读页 → 向下拖拽/滚动 → 顶栏收起（不可点/滑出）→ 向上滚 → 顶栏回来；正文可视高度/顶栏不压字（必要时量位置）。注意真实 I/O 与动画有界 pump。
  2. 译文：开翻译 → 译文出现 → 译文卡宽度 ≥ 视口 ~80% / 字号 15 /「中译」与动作同一行；点译文→追问、点重翻→重新入队（可用原测试/新注入）。
  3. 丰富形式：工具箱 → 丰富形式 → 选「表格」→ 立即看到「正在生成」提示 → 假生成器完成 → 看到「生成完毕」+「查看」→ 点查看滚到块。
- 更新：`reader_v239_palette_test`（译文令牌）、`reader_v239_layout_test`、`reader_v239_render_test`、`reader_followup_ui_test` 等受影响的。
- 渲染图（真实生产页，390×844@2x，浅+深）：`v240-reader-topbar-visible-{light,dark}.png`、`v240-reader-topbar-hidden-{light,dark}.png`、`v240-reader-translation-{light,dark}.png`、`v240-reader-richform-toast-{light,dark}.png`；逐张 `read_image` 看（不压字/不截断/浅色对比/深色不发灰）。

## 2 验收

- [ ] 下滑顶栏自然收起、上滑回来；隐藏时正文利用顶部空间、不跳内容、不压字；返回/进度/Aa 仍可用。
- [ ] 译文整宽、15 号左右、字号/行高/对比舒适；无左侧竖列浪费；追问/重翻/取消/失败重试都还在。
- [ ] 丰富形式开始/完成/失败都有系统提示，且「查看」能跳到生成块。
- [ ] 阅读器 A/B 两套皮肤、工具箱、翻译、追问、收词、目录、进度、AI 块、导出/听写/读完不回归。
- [ ] `analyze lib` 对阅读器改动 0 error/0 warning；阅读器定向批次全绿；渲染图亲眼过。
- [ ] 不改 `lib/widgets/rf/**`、`config/**`、`database.dart`、`pubspec.yaml`。
