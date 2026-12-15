# BRIEF · 阅读器重做（v2.39.0，Lead 自己做）

> 执行者：Lead。方案已由用户拍板（2026-12-16 00:30）：
> **两套皮肤**——A「全玻璃阅读」默认 / B「纸面正文 + 玻璃外壳」；**工具箱保留**并优化定位/使用/交互；
> B 同时写进 `THEME-ROADMAP-2026-12-16.md`。
> 方案：`PLAN-READER-v2.40.md`；效果图（真实令牌渲染）：`docs/ui-preview/plan/reader-style-{A,B,C-toolbox}-{light,dark}.png`
> （渲染源码 `test/reader_style_preview_*.dart`，生产实现以它为准）。

## 1 要改的文件

- `lib/services/reader_settings.dart`：新增 `ReaderSkin { glass, paper }` + Hive key `reader_skin`（默认 glass）+ 读写；保留 5 档字号 / 3 档行距 / 纸张三色。
- `lib/widgets/reader_paper.dart`：纸张调色板改为 B 皮肤服务（纸白改成 `#F4F4F1`、米黄 `#F4EFE3`、墨夜 `#16181C`），强调色统一取 `V4Skin.accent`（**不再用砖红**，全 App 唯一强调色）；
  保留 `contrastRatio` 与纸色对比度测试；`readerTheme()` 不再用于整页换肤（reading body 用显式颜色，chrome / 弹层走全局主题 + Rf）。
- `lib/widgets/reader_action_bar.dart`：用 `ReaderToolDock`（悬浮玻璃工具坞）替换 `ReaderBottomDock`：
  - 顶边 3px 进度线（`ReaderProgressLine`）；5 格：翻译 / 追问 / 收词 / 目录 | 工具箱；
  - 选中态（翻译开 / 追问 / 收词 / 目录）用靛青淡底 + 靛青字；上滑仍打开工具箱（保留快捷方式）；
  - 只占底部 ~68px + 安全区，正文可视高度 ≥ 屏高 65%。
- `lib/widgets/reader_progress.dart`：进度胶囊改玻璃胶囊（`V4Skin.glass` + `RfGlass.edge`，key `reader-rail-percent` 保留）；进度线取 `V4Skin.accent/hairline`；
  去掉右侧竖轨 `ReaderProgressRail`（新方案：顶部胶囊 + 工具坞顶边线，不再悬浮竖轨）。
- `lib/widgets/reader_console.dart`：重排为「工具箱」（按预览 C）：
  标题「工具箱」+ 已收 N 词 `RfTag` + 书架开关 + 收起；进度卡（大数字 + 第 N 段/共 M 段 + 继续阅读主按钮 + 进度条）；
  学习三宫格（`RfGridTile`：翻译/追问/收词）；阅读设置四行（字号与行距 / 模型与思考档 / 丰富形式 / 导出·听写·读完，`ReaderSheetRow` 风格）；
  目录行（当前节 / 共 N 节 / 全部 N 节）。`ReaderConsoleData` 字段沿用并按需增补（如 skin、translation 状态）。
- `lib/widgets/reader_sheets.dart`：弹层外壳 `ReaderSheetSurface` 改 Rf 玻璃：`showModalBottomSheet` 透明底 + 面板色 `s.dark ? s.surface : Colors.white.withValues(alpha: .96)`、
  顶部圆角 `RfRadius.sheet`、细边、柔影、抓手；`ReaderSheetLabel/Title/Row/Tile` 全部读 `V4Skin`（不再吃 `ReaderPalette`）；
  `ReaderSettingsSheet` 加**皮肤选择**（A 全玻璃 / B 纸面）——选 A 显示「浅/深跟随主题」说明，选 B 显示纸张三色卡（纸白/米黄/墨夜）；
  预览卡用当前皮肤效果；`ReaderModelSheet` / `ReaderTocSheet` / `ReaderResumeSheet` / `ReaderPickedSheet` / `ReaderTranslationSheet` / `ReaderActionSheet` 统一 Rf 玻璃。
- `lib/screens/input/material_reader_screen.dart`：
  - 皮肤状态 `_skin`（从 `ReaderSettings.skin()` 读，默认 glass）；A 页面 = `RfBackdrop` + 玻璃纸卡包正文；B 页面 = 纸面底（随 `ReaderPaper`）+ 纸色正文；
  - 顶栏：玻璃圆钮返回（`RfHeaderAction(glass:true)`，保留 `_askShelfOnExit` + 落盘逻辑）+ 进度胶囊（点开跳段菜单）+ Aa 圆钮（开阅读设置）；
  - 工具坞 5 入口接线：翻译 = `_toggleTranslation`（或 `_showTranslationSheet`）、追问 = `_openFollowUp`、收词 = `_showPickedSummary`、目录 = `_showToc`、工具箱 = `_openConsole`；翻译需扩散到 `_showTranslationSheet`（已有进度/整章/重试）——工具坞「翻译」点一下开/关逐段译文（保持现有 `_toggleTranslation` 语义），工具箱里的翻译打开翻译弹层（进度/增量动作）；
  - 工具箱进度/设置行接线：字号与行距 = `_showReaderSettings`、模型与思考档 = `_showModelSheet`、丰富形式 = `_openRichForms`、导出/听写/读完 = `_showMaterialActions`、目录 = `_showToc`、书架 = `_toggleShelf`；
  - 正文 / 译文 / 词高亮颜色：A 取 `V4Skin`（ink / inkSoft / accent）；B 取纸张墨水色 + 全局 accent；译文块用 accent 左竖线 + `s.accent` 极淡底；
  - 保留全部既有行为：翻译队列/逐段流式/重试/取消、点词查词、划句、追问、收词、进度落库、继续/从头、AI 内容块、听写/导出/读完、书架询问、状态栏明暗。
- 测试：更新 `test/reader_c_widget_test.dart`、`reader_c_layout_test.dart`、`reader_c_render_test.dart`、`reader_c_paper_test.dart`、`reader_followup_ui_test.dart` 等；
  新行为测试（按用户操作顺序）：默认 A 皮肤（玻璃纸卡在）；切 B → 纸面容器 + 纸色生效 + 落 Hive + 重开保留；切回 A；工具坞 4 工具 + 工具箱全部 1 次点击可达；
  点翻译 → 译文出现；点目录 → 目录弹层；点工具箱 → 工具箱四组都在；阅读设置里切皮肤/纸色/字号；正文可视高度 ≥ 65%。
- 渲染图（真实生产页，浅 + 深）：
  `docs/ui-preview/real/v239-reader-A-light.png` / `-A-dark.png`、`v239-reader-B-light.png` / `-B-dark.png`、`v239-reader-toolbox-{light,dark}.png`；
  每张 `read_image` 亲眼看（不压字、不截断、无第二强调色、浅色够对比、B 纸面安静）。
- 文档：更新 `THEME-ROADMAP-2026-12-16.md`（B 皮肤已落地 + 纸色口径）、`DESIGN-PITFALLS.md`（本轮新坑）、`HANDOVER`、`RELEASE-2026-12-16-v2.39.0.md`。

## 2 验收

- [ ] 默认 A（全玻璃）：`RfBackdrop` + 玻璃纸卡 + 玻璃工具坞 + 玻璃顶栏；浅/深都好看；
- [ ] B（纸面）：纸面正文（`#F4F4F1` / 墨夜 `#16181C` 等）+ 玻璃外壳；外壳与 A 完全共用同一套组件；
- [ ] 工具坞 4 高频 + 工具箱全部 1 次点击可达；工具箱没有"点了没反应"的行；
- [ ] 正文可视高度 ≥ 屏高 65%；工具坞不压字；
- [ ] 与输入/输出/材料中心同一套 Rf：无第二强调色（砖红下线）、字阶/圆角/玻璃一致；
- [ ] `analyze lib` 0 error / 0 warning；阅读器批次测试全绿；浅/深渲染图亲眼过。

## 3 注意

- 旧测试断言的"C 方案零常驻按钮 / 上滑控制台 / 砖红"全部按新方案更新，**别留静态字符串守门**；
- `theme_test` 的浅色硬编码闸门允许 `widgets/reader_paper.dart`（自带明暗双档）；其它文件不许写裸浅色十六进制；
- 渲染测试字体：`theme.textTheme.apply(fontFamily:)` + `FontLoader`（见 `reader_style_preview_harness.dart`）；
- 重异步页面 widget 测试一个用例一个文件；真实 I/O 用 `tester.runAsync`；`tearDownAll` 不 await `Hive.close()`。
