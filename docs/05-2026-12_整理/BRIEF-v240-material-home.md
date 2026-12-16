# BRIEF · v2.40 材料中心首页：今日精读恢复横滑轮播（W3，b2-freewrite）

> 用户 2026-12-16 原话：「今日精读材料有所好转，不过我觉得原来那种轮播横览 ui 挺好的，不知道你为什么砍掉了。」
> 计划：`PLAN-v2.40-2026-12-16.md` §3-W3。范围只在「材料中心首页」的今日精读区块，不改频道页/结果卡（b4-input 负责 W2），不改材料服务数据层语义。

## 1 现状与旧版

- 旧版（`git show 4616b46^:lib/screens/input/material_hub/material_hub_home_view.dart` 254–540 行）：
  `PageView.builder(controller: PageController(viewportFraction: 0.96), itemCount: daily.length)`，一屏一张主卡 + 可横滑到下一张；页头有左右箭头 + `1/N` 计数；「换一批」在头部/卡内；卡片高度/内容固定；横滑有跟手与相邻卡露边。
- 现版（`lib/screens/input/material_hub/material_hub_daily.dart`，19,648B）：单张 `AnimatedSwitcher` 卡 + `onHorizontalDragEnd` 手势翻页 + 头部箭头/计数；**没有 PageView 的跟手横滑与露边**；用户感知为「不是轮播」。数据层 `MaterialHubDaily`（日期/来源/标题/中文标题/封面/理由/进度）与缓存/换一批/隐藏账本/长按预览都还在。
- 约束：`material_hub_daily.dart` 19,648B **离 20KB 钩子只差 352B**——先拆（如把卡片/预览/时间标签或按钮拆成 `material_hub_daily_card.dart` 等），再加内容；新文件 ≤20KB。

## 2 要做的

1. **真 PageView 横滑轮播**（恢复旧「轮播横览」手感）：
   - `PageController(viewportFraction: ~0.88–0.94)`，相邻卡露边，跟手横滑；一屏一张主卡 + 下一张露边；页头保留 `1 / N` 计数与左右箭头（点箭头 `animateToPage`）；支持页面拖拽后同步 `_page`（`onPageChanged`）。
   - 保留「首项变了（换一批/刷新/隐藏）→ 回第 1 张」语义；`daily.length == 1` 时不露边/不显示箭头，仍占满整宽（避免空半张）。
   - 卡片信息沿用 v2.39 已确认内容，按轮播卡重排：封面/类型（ArtCover）、主标题（中文优先或现有口径）、副题（若 `titleCn` 存在）、来源 · 发布时间（今天/昨天/N 天前/MM-DD）· 词数/时长、建议一行、主按钮「开始阅读」、次动作「换一篇/原文」、低调「不感兴趣」、ⓘ 长按/点开完整信息与推荐理由。**不复活旧版 slop**（不要再写「今日精选」副标题堆叠/未验证文案）。
   - 「换一批」入口继续在区块（头部或卡内均可，用户要能一眼看到）；`onShuffleDaily` 接线不变；加载/空态/旧缓存提示继续用现有 `materialDailyUpdatedLabel`。
2. **页面层接线**：`material_hub_home_view.dart` 与 `material_center_screen.dart` 如有需要只做传参/回调适配；`_shuffleDaily`（池内轮换/强制拉）、隐藏当前项、打开阅读/原文、长按预览不变。不要改 `material_daily*` 的 TTL/5 源/缓存/隐藏逻辑。
3. **视觉**：Rf 玻璃语言，浅/深；轮播卡与首页整体不挤；390dp 宽下标题 2 行、元素不重叠；卡片高度可随内容略变但不导致 PageView 高度抖动（建议固定最小高度或统一内容高度，按预览确认）。
4. **先出真实渲染图**：`test/v240_material_home_preview_*.dart` → `docs/ui-preview/plan/v240-home-carousel-{light,dark}.png`（含第 2 张露边/滑到第二张）发给 Lead 过目；确认后落生产并出 `docs/ui-preview/real/v240-material-home-{light,dark}.png` + `v240-material-home-page2-{light,dark}.png`（有旧缓存/加载态也可加一张）。

## 3 测试（行为，按用户操作顺序）

- 新 `test/v240_material_home_carousel_test.dart`（或按现有 `material_hub_*` 风格）：
  - 首页出现今日精读 → 第一张可见、第二张露边（或可横滑）→ 拖拽/滑动 → 第二张成为当前、计数变 `2 / N` → 点左箭头回第一张；
  - 点「换一批」→ 列表顺序/首项变化后回到第 1 张（注入 harness/数据，不连真网）；
  - 点卡/开始阅读触发 `onOpenDaily`；点「不感兴趣」/长按预览仍然工作；
  - 单条结果时无露边、无箭头、不报错；
  - 滚动页面时轮播不抢纵向滚动（PageView 横滑优先即可）。
- 保留/跑：`material_hub_test.dart`、`material_hub_button_render_test.dart`、`material_hub_daily_test.dart`、`material_center_*` 相关；必要时按新结构更新（别删行为）。
- `theme_test`、`ui_copy_lint_test` 必过；`analyze lib` 0 error / 0 warning。

## 4 边界与验收

- 不改：`material_channel_screen.dart`、`material_result_list.dart`、`material_direction*`、`lib/widgets/rf/**`、`config/**`、`database.dart`、`pubspec.yaml`、`material_hub_daily.dart` 的 20KB 红线（先拆）；`material_hub_header.dart` 只读（除非需要极小的文案/间距改动，先报 Lead）。
- 验收：真 PageView 跟手横滑 + 露边 + 箭头/计数同步；换一批/隐藏/加载/空态/旧缓存提示正常；卡片中文/英文/日期/来源信息不重复；浅/深渲染图亲眼过；新文件 ≤20KB；不 commit。
- 交付消息：改了哪些文件、拆了哪些文件、测试命令与结果、方案图/实图路径、给 Lead 的复核点。
