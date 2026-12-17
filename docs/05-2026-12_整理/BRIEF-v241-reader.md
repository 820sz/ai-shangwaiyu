# BRIEF-v241-reader · W1 阅读器：内容体检 + 深色可读 + 正文开头封面 + 设置去 slop（Lead）

> 先读 `PLAN-v2.41-2026-12-17.md` 的 §0/§2-W1。基线 v2.40.0+118（HEAD `2fbe0c5`，干净）。日期 2026-12-17。
> 用户原图：`docs/ui-preview/emu/v240-feedback/01-reader-dark-list-word-per-line.jpg`、`02-reader-light-nasa-nav-junk.jpg`、`04-reader-dark-unreadable-text.jpg`、`05-reader-settings-slop-footnote.jpg`。
> 这轮你不是「只改代码」：**每项都要在模拟机上截到修复后的真实页面**（别人不可用模拟机，Lead 独占）。模拟机是 `emulator-5554`，已启动；v2.40 release 是 arm64 装不上，需 x64 debug 包。

## 1 深色可读（P0，图4 根因已定位）
- `lib/widgets/reader_paper.dart` 的 `paperPalette(paper, s)`：
  - `white`: `ink = s.ink`（深色 App 主题时 s.ink 是浅色）→ 白纸 + 浅字；
  - `night`: `ink = s.ink`（浅色 App 主题时 s.ink 是深色）→ 墨夜纸 + 深字 = 图4。
  - `accent/onAccent/inkSoft/inkFaint/hairline/transBg` 也直接取当前 App 的 `s`，跨纸面同样可能不达标。
- 要求：**纸白/米黄/墨夜的字色/强调色只由纸张明暗决定，不跟 App 主题走**；A 全玻璃仍跟随 App 主题。让 8 种组合 `{glass,白,黄,夜}×{浅色主题,深色主题}` 正文/译文/强调/选中态全部 WCAG AA（正文≥4.5；小的辅助文字按实际使用 ≥4.5 或至少 3:1 但以现有测试口径为准）；B 墨夜在浅色 App 下必须像正常深色阅读、B 纸白在深色 App 下必须像正常浅色纸。
- 建议：抽 `V4Skin` 可用的亮/暗 token（查 `lib/config/v4_theme.dart` 的 `V4Skin` 是否可取 `V4Theme.light/dark` 或直接用已有 `brief`/`paper` 固定色），不要在 `paperPalette` 里混 `s.dark` 与纸张暗。`readerPaletteFor` 的调用点、状态栏图标逻辑（`material_reader_screen.dart:2302` 附近）与弹层/预览（`reader_sheets.dart`）都要与「纸面明暗」一致，不能只修正文。
- 测试：`test/reader_v241_palette_test.dart`（或更新现有）覆盖 8 组合 + 实际 `ReaderPaper` 渲染下的文字颜色；模拟机浅色 App 下打开阅读设置→纸面正文→墨夜，截阅读页（真实可读，非灰字）；切回/深色各一张。
- **不要**在纸面上留下「皮肤、纸张与字号存进本机设置…」/A 皮肤下的工程解释（见 §4）。

## 2 内容体检（P0，图1/2）
用户原话：「部分材料阅读排版会有内容、排布的错乱，如图1和图2，完全不知所云，而且是一个单词一行，ai爬的材料一定要在用户点击转换阅读器加载时，对原文进行审视呀，图1明显是材料爬错了还是什么哦」。图1是 `Asteroids, Comets & Meteors / The Kuiper Belt / The Oort Cloud / … / Galaxies / Black Holes` 的目录/栏目串；图2是 `Multimedia / NASA+ / Highlights / 5 min read / NASA's Chandra… / article / 7 days ago / 9 min read / …` 的列表页。

- **统一加载时体检**：所有入口进 `MaterialReaderScreen`（方向/按需/自由搜/今日精读/我的/书架/导入/保存）都走同一条：「材料正文 → 审视」。不要只在搜索抓取时判。可新建 `lib/services/material_content_review.dart`（纯函数 + 可注入 AI 判官）并在 reader 加载材料时先跑；后续 b4-input 在候选筛选/导入时可复用。
- **确定性判定（必须能抓住上述两类）**：
  - 拆行/断句统计：平均段长、只有标题式短句的段落占比、单词/极短行占比（考虑中文）、句子完整度（句末标点/动词/长句）；
  - 导航/列表残渣：连续短标题（`Kuiper Belt`…）、`Multimedia`、`NASA+`、`Highlights`、`5 min read`、`article`、`7 days ago`、`Read More`、`Share`、`Sign up` 等行密度；`#`/日期/链接堆叠；重复标题；纯链接；
  - 对正文过短（<某词数/句数）、标题/正文重复、整页像目录者 → 判非文章。阈值要保守，不能误杀正常短文/新闻/诗歌/列表式文章（加正常样本测试：NPR 文章、Gutenberg 章节、arXiv 摘要/正文、带小标题的科普文、对话体/访谈）。
  - 如果 `material_blocks` 或旧抓取器把软换行拆成段，体检前/正文重建时合并软换行、去掉导航/阅读时长/日期残渣、把「标题→副题→正文」归正；若页面结构既然像列表/导航，**不要硬读**，直接拦截。
- **AI 审视（可选）**：当本机配置了 DeepSeek 文本 Key 时，对确定性分数处于边界/可疑的材料调一次轻量判定（prompt 要输出「正文/栏目页/列表页/导航页/付费墙/空」+ 一句原因；超时 8–12s、失败降级为确定性结果、不阻塞正常文章；结果缓存避免每次进都花钱；注入 fake 可测）。无 Key 时纯确定性也要可靠。成本/隐私：只用已配置的官方文本接口，不传无关数据。
- **拦截页（不要正文）**：给一页可读说明，例如标题「这篇没抓到正文」（或同等人话），一句原因「抓到的内容像是栏目/目录页，不是文章正文」，动作「重新抓正文」「打开原文」+ 返回；重抓（调用已有正文抓取，或从原文链接重新走 `fetchAnyUrl`/`MaterialArt` 等）成功且体检通过 → 进入正常阅读；仍失败给原因，不显示垃圾，也不静默显示 AI 改写冒充原文。保留原文 URL；从「我的/书架」进来时别删掉用户材料，只是不给读垃圾。
  - 已保存的旧材料也可能正文是垃圾：同样拦截+重抓；重抓后回写正文/分段（注意不要破坏已有进度，合理处理）。
- **测试样本**：可把用户截图里的标题/URL 形态做成 fixture（先搜真实 NASA 页面：`Asteroids, Comets & Meteors`/`NASA+ Highlights`；若网络可达抓 HTML 存 fixture 但注意 <20KB/文件）。写 `test/material_content_review_test.dart` 等；reader 行为测试证明垃圾材料打开后显示拦截页而非正文、点「重新抓正文」通过后显示正常正文、存旧库的材料也拦截、正常文章不被误杀。模拟机要用真实可重现的垃圾材料（见 qa brief；可用测试数据/导入文本/DB seed）。

## 3 正文开头插图（P1，新需求）
- 用户：「凡是所有材料爬到封面的，在阅读器正文的开头都要插入，最好按标题——插图——正文的格式爬。」
- 实现：
  - `materials.cover_url` 已是 DB 字段（`DatabaseService` 有 `setMaterialCover`；`material_cover_backfill`/`MaterialArt` 可查/抓 og:image）；reader 读 `_material['cover_url']`（或现有 material row 字段）。
  - 阅读正文开头顺序：**文章标题（去重，不出现两遍）→ 封面图（整宽、16:9 或自然比例裁切、圆角，有加载/失败占位但不画假图）→ 正文**。若第一个 chunk 自带标题，和 material title 相同则只显示一次；保留原有第一屏排版美感。无封面 → 不占位，照旧直接正文。
  - 若 `cover_url` 为空：打开时后台静默补抓一次（复用 `MaterialArt`/`material_cover_backfill` 的 og:image 逻辑，从 `url` 抓；有超时，成功 `setMaterialCover` 并更新状态，失败不重试循环、不显示假图）。老材料也能补；加载到后标题→图→正文平滑出现（别造成阅读跳动/强制重排；可以预留高度前先显示 shimmer 或图到位后插入——要在模拟机看效果，避免闪跳）。
  - 新导入的正文保存时：b4-input 会让方向 feed 的 `imageUrl` 落 `cover_url`；Lead 确保 reader 里 `imageUrl` 为空时从页面抓。和其它导入路径（`material_import_flow`、`material_result_list`、`material_discover` 等）尽量统一保存 cover_url（如果已有则复用，不重复下载）。
  - 封面 URL 可能 403/防盗链/无扩展名：复用 `usableMaterialCoverUrl`/`fetchCover`/`MaterialArt` 的已有兼容；不新增依赖（如必须可用 `Image.network` + `errorBuilder`；本地缓存可选）。
- 测试：有 cover_url 时结构顺序（标题→`Key('reader-cover')`→正文）、无 cover 不占位、空 cover 时补抓成功写回用图、抓失败不显示假图/不崩；模拟机用真实页面看到封面在正文开头。

## 4 阅读设置去 slop（P0，图5）
- `lib/widgets/reader_sheets.dart`：
  - 删除句尾小字「皮肤、纸张与字号存进本机设置，下次打开还是这个样子。」（整段删）。
  - 删除 A 全玻璃下面那段解释「全玻璃阅读的纸面颜色跟随 App 的浅色 / 深色主题；工具坞与弹层始终是玻璃。」（它只是工程说明；删掉后留白自然）。
  - 保留：`阅读设置`、`立即生效`、`皮肤` 两张卡（`全玻璃阅读`/`纸面正文` 标题及一行简短说明）、纸张三色、字号/行距、预览、各按钮（必要操作信息）。不要再新增说明小字。
  - 更新任何断言旧文案的测试；加 reader 行为测试「不再出现这些 slop」不要只靠静态守门，可看设置打开后的文案/结构。
- 全 App 其他页面由 `copy-auditor` 处理；本 brief 只负责 reader 这两处。

## 5 写域 / 交付
- 允许：`lib/screens/input/material_reader_screen.dart`、`lib/widgets/reader_paper.dart`、`lib/widgets/reader_sheets.dart`、`lib/widgets/reader_*.dart`（除 `reader` 相关其它共用 widgets 先告知）、新 `lib/services/material_content_review.dart` 及 reader 专用 helper、`lib/services/material_blocks.dart`（如需正文重建）、`lib/services/database.dart` 的 cover 读写已有则可不动、相关 tests/renders/emu 截图。
- **不要动**：`material_channel_screen.dart`/方向服务（b4-input）、`find_material_screen.dart`/`need_search_screen.dart`/`material_result_list.dart`（b2）、`listening/**`（b4-listen）、`lib/screens/output/free_write_screen.dart`（copy-auditor）。与 b4-input 共享封面契约时直接消息协调。
- 完成前：`analyze` 0 error/0 warning；`reader_v241_*` + 旧 reader 行为回归；渲染输出检查文件大小；模拟机实截 4 类（深色阅读可读、垃圾正文拦截+重抓/原文、封面 hero 标题→图→正文、设置无 slop）。在 `HANDOVER` 里记录证据。
- 不 commit；新建文件 <20KB；所有 flutter 命令走 `tool/lockrun.sh`（但模拟机 adb 不占 build lock）。所有真实 UI 修复以模拟机截图为准。
