# v2.40.0 计划 · 2026-12-16 · 阅读器滚动与翻译 / 按方向找重做 / 助理每日任务 / 听力同步文稿与大图

> 状态：**已发布 v2.40.0（2026-12-16）**。基线：**2.39.0+117**（tag `v2.39.0`，commit `4616b46`，文档 `d90a015`；工作区干净已推）。
> 本批目标版本：**2.40.0+118**；一批一次构建一次发布、一个 GitHub Release。
> 必读：`HANDOVER-2026-12-16-v2.39.md` §5 → 用户 13:24–13:45 截图 4 张 → `DESIGN-PITFALLS.md` → 本页。
> 团队复用 b4-input / b2-freewrite / b4-listen（不新建）；§5 写工作流与共享任务板。

## 1 用户原话（2026-12-16 下午，随 4 张截图）

1. **阅读器**：UI 还行，但往下滑时顶部 UI 一直挂着，「我要的是顶部 UI 会随着内容往下滑自然收起」，不然阅读器里很挤、很小。工具箱里的「丰富形式」等点了之后没有系统提示「正在生成，请在文章末尾查看」「生成完毕」。阅读器里中文翻译的 UI 利用率和布局也挺烂。
2. **材料中心**：「按题材」和「按材料（按形式）」出来的文字全一塌糊涂——莫名其妙的标题（截图：两张 `Nature News & Comment` + 灰字 `# Latest science news, discoveries and analysis`），主标题与灰字注释重复，压根不是「中文翻译主标题 + 英文原文子标题」；材料又少又迷惑。**要把「按方向找」彻底重做**：这功能现在到底怎么运作？什么标准？什么前端？哪些灰字注释是多余 slop？怎么保证质量、定位、需求？——都要思考。今日精读有所好转，但原来「轮播横览」UI 挺好，不该砍掉。
3. **助理**：「今天做什么」「今天的事」不支持清空/刷新、没有更新；永远是「一大堆堆积的单词任务」越堆越多，压根不是每日任务；「今天做什么」的文字显示一点点就省略号，UI 利用率很低。
4. **听力**：要支持原文全文的录音稿，并随播放进度展示/高亮录音稿文字（读到 "i love you" 时文中对应处有颜色等变化）；听力图片继续做，尤其点进去后的大图最好能爬取原文图片。

## 2 已核实的根因（开工前查过，别重查）

| # | 现象 | 根因（文件:位置） |
|---|---|---|
| 1 | 顶栏一直挂着 | `material_reader_screen.dart:_buildReaderBody` 把 `_readerTopBar()` 放在 `Column` 第一行，列表在下面；`_onScroll` 只更新进度/翻译，不含收起逻辑 |
| 2 | 译文窄、利用率低 | `_buildTranslationArea` 用 `Row`：左侧「中译」竖列 + 右侧 `…` 菜单各占一列；13.5 号字 + 1.8 行高在窄列里被挤成长条；无整块留白/全宽标题 |
| 3 | 丰富形式没提示 | `_generateBlock` 开始只 setState 一个块内骨架（`_blockWaiting`）不弹提示；完成/失败只 `SnackBar` 一句；骨架可能在屏外，用户看不到任何「正在生成」 |
| 4 | 按方向找＝频道页 | `material_channel_screen.dart:_buildQueries` 把 `topic:sci_tech` 等泛词（`science technology news`）交给 `MaterialDiscovery.discover`；DeepSeek 官方搜索对泛词返回的是**频道/栏目页**（`Nature News & Comment` + RSS 栏目标题/简介），不是文章；`ContentQuality.rejectCandidate` 只挡公告/非英文/弱相关，挡不住栏目页 |
| 5 | 卡片文字 slop | `MaterialResultCard` 同时显示标题 + snippet（站点简介）+「DeepSeek 搜索 · Nature · 文章」+「覆盖率 74% · B2 · 权威度 4/4」+ 三颗按钮 + 「不感兴趣」；同一来源/身份反复出现；`DiscoveredCandidate.title` 没有中文标题字段（注释明说「中文标题需要另一条 AI 链路，不在本批」），`DeepseekApiService.translateTitles` 已存在却只用于导入单篇 |
| 6 | 材料少 | 每频道一次只 `maxFetch: 8` 且质量过滤后常剩 1–2 条；`_runReplace` 的公开源用泛词搜 RSS，命中极少；没有「按方向浏览公开源最新文章」的稳定供给 |
| 7 | 轮播被砍 | v2.39 首页重设计把 `PageView.builder(viewportFraction: 0.96)` 横滑轮播（旧 `material_hub_home_view.dart:254/307`）换成了单张 Hero 大卡；数据层 `MaterialHubDaily` 还在 |
| 8 | 今日任务堆积/不更新 | `tutor_home.dart:_refresh` 只要 `rows.isEmpty` 就调 `insertTutorTask` 插入 `suggestTutorTasks`（4 条），**没有「今天已排过」标记、没有并发/重入保护**；旧 pending 任务永不结算（`database.dart` 有 `expired` 状态与「次日结算」语义，但无人调用）；没有清空/换一批；`suggestTutorTasks` 的复习任务标题直接用全量到期数（`复习 742 个到期词`），日复一日越看越大 |
| 9 | 今天做什么截断 | 任务行用 `RfListRow`：`title maxLines:1` + `subtitle maxLines:1`，右侧还占 `trailingText`（分钟）+ `RfPillButton`（开始）→ 390dp 宽下标题只剩一点点；`RfListRow` 是公共组件，不能为单个页面改成多行 |
| 10 | 听力没文稿 | 听力层完全没有 transcript：`ListeningEpisode` 只有 title/summary/link/audioUrl；`listening_ai_text.dart` 明确写「AI 扩写不是逐字稿」 |
| 11 | 听力大图占位 | ①`FeedParser.imageOf` 用 `.jpg/.png` 扩展名判断图片，NPR 的 `itunes:image` 是 `.../format/jpg/?url=...`（无扩展名）→ 被丢弃；②即使拿到图，NPR `brightspotcdn` 对 App 的直连 403，而 URL 里编码的 S3 直链 200；③播放页只认 RSS 图，不抓 `episode.link` 的原文 og:image/正文图；④页头标题 `NPR · Life Kit` 28 号 + 返回 + 两个动作槽被 `RfPageHeader` 单行省略成 `NPR · …`；⑤`published` 直接显示 RFC822 原文（`Fri, 27 Nov 2026 08:00:01 +0000`） |

补充事实（已实测，2026-12-16 14:00 左右，本机直连）：
- **NPR 节目页**含 `has-transcript` 与 `https://www.npr.org/transcripts/<storyId>` 链接；约六成近期 Life Kit 有文稿，旧重播集没有。`/transcripts/` 直连在本机被 Akamai 403；App 已有 DeepSeek 官方 `fetch`（`deepseek_search.dart`）可服务端抓页，作为回退。
- **可直连的英文 RSS**：NPR 主题 feed（1001 新闻 / 1004 国际 / 1006 商业 / 1007 科学 / 1008 文化 / 1013 教育 / 1014 政治 / 1017 经济 / 1018 个人理财 / 1019 科技 / 510338 Life Kit）、ScienceDaily（top/health/mind/earth/computers 等）、Phys.org（tech/earth/space/biology）、Smithsonian（arts-culture/travel/science/history/innovation）、NASA、Ars Technica、The Verge、WIRED、Fast Company、Gutenberg、arXiv。
- 不可直连（别放进预置）：Guardian / BBC / VOA / TED / Google News / HBR / CBC / Atlantic / New Yorker。
- 封面：NPR 的 `itunes:image` 与 `og:image` 都可能是 `brightspotcdn.com/dims3/...?...url=<encoded S3>`；解码 `url=` 得到 S3 直链可 200 下载（实测 5.4MB / 1.7MB 原图）。

## 3 四块方案与验收

### W1 阅读器（Lead，BRIEF-v240-reader.md）

- **顶栏随滚动收起**：顶栏改为叠在正文之上的浮层（Stack）；下滑超过阈值（约 24px 且持续向下）→ 顶栏上滑 + 淡出（约 220ms），`IgnorePointer`；上滑或回到顶部附近 → 立即回来。正文初始顶部留出顶栏高度（玻璃卡与纸面都适用）；收起后正文自然占用该区域，不跳内容。阅读/布局测试要断言：下滑后顶栏不可点/不可见、上滑回来；页面其他按钮与进度照常。
- **译文布局重做**：去掉左侧「中译」竖列 + 右侧单独 `…` 列。改为**整宽译文卡**（淡 accent 底 + 细边/圆角或左侧 2px accent 线均可），头部一行：`中译`（强调色小标）+ 右侧两个小动作（追问 / 重翻），正文 15 号/1.7 行高、`inkSoft`、整宽；骨架/失败/取消同样整宽。点译文仍=追问；保留每段重翻/取消/失败重试；互动与原测试语义不变。
- **丰富形式生成提示**：`_generateBlock` 开始即 `SnackBar`：`正在生成「表格」…，生成后排在文章末尾`（若在中间节则「本节末尾」）；成功：`「表格」生成完毕` + 动作 `查看`（滚到该块）；失败：`生成失败：…` + 动作 `重试`。生成中的块内骨架保留；给 `MaterialBlockService` 加仅测试用的生成器注入，行为测试真实走「点工具箱→丰富形式→选表格→看到正在生成→完成提示」。
- 验收：模拟拖拽下滑→顶栏收起、正文可利用高度增加；上滑→顶栏回来；译文卡整宽、字够大、无竖列浪费；丰富形式有开始/完成系统提示；浅/深真实渲染图看过；`analyze` 0/0。

### W2 材料中心「按方向找」彻底重做（b4-input，详见 BRIEF-v240-material-direction.md）

- 定位：按方向找 =「沿着方向读公开源的新文章」；按题材/按形式/按场景（含整个方向）改为**精选公开源聚合**（NPR 主题 feed、ScienceDaily、Phys.org、Smithsonian、NASA、Ars/Verge/WIRED/Fast Company、Gutenberg、arXiv；均已实测可达）；`need` 按需求保留原搜索链路。
- 只收文章级条目（拒栏目/索引页、站点简介当标题、非英文/促销/导航/无链接）；去重 + 来源配额 + 发布时间新→旧；**中文主标题 + 英文原题副标题**（批量 `translateTitles` + Hive 缓存；未配置/失败保持英文、不阻塞）；打开时清理正文首部导航/重复标题/Published 残留。
- 卡片删 slop：不再显示 snippet/站点简介、`DeepSeek 搜索 · X · 文章`、覆盖率/B2/权威度、重复来源行；只留：封面(可选) / 中文主标题 / 英文原题 / 来源 + 日期 / 开始读 + 收藏 + 溢出（打开原文·不感兴趣）。
- 保留：我的 Tab、保存到我的、不感兴趣/恢复已隐藏、快照 TTL 12h、下拉刷新、换一批（池内下一页，不再花搜索费）、继续找更多、空/失败/源不可达如实提示；`need` 方向不回归。真题保留入口但收紧到真题文章页；不稳定就在页内引导去「找材料」。
- 先出预览图（discover/mine × light/dark）→ Lead 确认 → 落生产 + 真实渲染；设计文档 `MATERIAL-DIRECTION-v240.md` 回答用户四问（旧机制/新标准/slop 清单/质量与需求）。
- 验收：无栏目页、无重复/站点名标题、无那些灰字；每批 ≥6 篇且来源多样；打开可读；旧行为不回归。

### W3 材料中心首页：今日精读恢复横滑轮播（b2-freewrite，详见 BRIEF-v240-material-home.md）

- 真 `PageView.builder(viewportFraction ~0.93)` 跟手横滑 + 下一张露边 + 头部箭头/`1/N` 计数 + 换一批；保留 v2.39 的日期/来源/理由/封面/开始读/不感兴趣/长按预览；单条不露边；`material_hub_daily.dart` 先拆再加。
- 预览图已过 Lead 确认（`v240-home-carousel-*`）；落生产时去掉封面重复类型标签 slop；出 `v240-material-home-*` 实图 + 行为测试。

### W4 助理「今天做什么」＝真正的每日任务（b2-freewrite，详见 BRIEF-v240-tutor-daily.md）

- 新每日计划服务：ensure 每天只自动排一次（并发/标记）；refresh 换一批（删今天未完成 auto，保留 custom/已完成，按当前数据重生成，不重复）；clear 清空（今天未完成置 skipped、已完成保留、当天不再自动回填）；跨天旧 pending/active → expired（不再永久堆积）。
- 复习任务按每日可承受量限流（≤30 词；标题「先复习 30 个到期词」+ 理由写明剩余），不再天天巨型「复习 742 个」；同 kind/标题去重、总数 ≤5。
- 首页段头显眼「换一批」「清空」+ 确认；任务行改自定义行（不再用单行截断的 `RfListRow`）：标题完整 2–3 行、理由 2 行、分钟/状态/开始按钮舒展；复盘页共用同一服务；空态/加载/错误齐全。
- 验收：清空后不回填、换一批真的更新、不再堆叠、标题不截断；浅/深渲染图；行为测试。

### W5 听力：同步文稿 + 原文大图（b4-listen，详见 BRIEF-v240-listening-transcript.md）

- 文稿：`ListeningTranscriptService` 抓真实公开文稿（NPR：单集页 `has-transcript` + `/transcripts/<id>`；先直连，403/空回退 `DeepSeekSearchClient.fetch`；`div.transcript.storytext`/`h1.transcript` 或 Markdown 解析；Hive 缓存/失败冷却/并发合并/切集 epoch）；按朗读权重把句子映射到音频时长（无官方时间戳时按字数+标点估算）；无文稿如实说「这一集没有公开文稿」，不 AI 编造。
- UI：播放页新增「录音稿」区（全文列表、随播放高亮当前句、自动跟随可关、点句 seek、当前句强调色+加粗/淡底；可开全文；加载/失败/无文稿态）；不阻塞播放、切集不串。
- 图片：修 `FeedParser.imageOf` 对无扩展名 `itunes:image` 的丢弃（截图集正因此没图）；封面候选 RSS→`og:image`/正文图；解 `brightspotcdn...?url=<S3>` 直链；**下载字节本地缓存**（浏览器 UA/超时/大小/类型校验），播放页大图优先本地文件；RSS 有图也后台升级原文大图；失败回落耳机；封面放大（~200）。
- 顺手：页头标题拆成「来源 + 节目名」不截成 `NPR · …`；`published` 不再显示 RFC822（播放页 + 选集弹层统一日期）；列表缩略图可选。
- 验收：有文稿集随播放高亮/点句跳转；无文稿如实；截图中那集大图能出；失败不空白；浅/深渲染图；测试。
### 共享边界与不做

- Lead 独占：`lib/widgets/rf/**`、`lib/config/**`、`database.dart`、`pubspec.yaml`；本批不加新依赖。
- 不做：听力 AI 自动转写（ASR 120s/8MiB 且需转 WAV）；方向页不恢复 DeepSeek 关键词搜索；助理不引入任务模板/周期体系。

## 4 分工与文件所有权

最多 3 个子代理并发；**复用熟手**；子代理不 commit；Lead 集成/验证/构建/发布。

| 工作流 | 负责人 | 独占文件（可改） | 只读/不改 |
|---|---|---|---|
| W1 阅读器 | Lead | `lib/screens/input/material_reader_screen.dart`、`lib/widgets/reader_*.dart`、`lib/services/material_blocks.dart`（只加测试注入）、`test/reader_v240_*`、`test/reader_v239_*` 按需、渲染图 `v240-reader-*` | 其它 |
| W2 按方向找 | b4-input | 新 `lib/services/material_direction*.dart`、`lib/services/material_title_translation.dart`（新）、新/改 `lib/screens/input/material_channel_screen.dart` 与 `lib/screens/input/widgets/material_channel_*.dart`、`lib/widgets/material_result_list.dart`、`lib/services/material_channel.dart`、`lib/services/original_search.dart`、`content_quality.dart`、`html_text.dart`（质量修复）、相关 `test/material_*`、`test/v240_material_channel_*`、设计文档 `MATERIAL-DIRECTION-v240.md` | `lib/widgets/rf/**`、`config/**`、`database.dart`、`pubspec.yaml`、`material_center_screen.dart`、`material_hub/**`、`material_library.dart`、`material_hide_ledger.dart`、其它页面 |
| W3 首页轮播 | b2-freewrite | `lib/screens/input/material_center_screen.dart`、`lib/screens/input/material_hub/**`、`test/material_hub_*`、`test/material_center_*`、`test/v240_material_home_*`、渲染图 `v240-material-home-*` | `material_channel_*`、`material_result_list.dart`、`material_direction*`、`material_hub_daily.dart` 超 20KB 前先拆、其它页面 |
| W4 助理每日任务 | b2-freewrite | 新 `lib/services/tutor_daily_plan.dart`（或等价）、`lib/screens/tutor/tutor_home.dart`、`lib/screens/tutor/tutor_review_screen.dart`、`lib/services/tutor_briefing.dart`（只读/窄改）、`lib/services/tutor_insights.dart`（只读/窄改）、`test/tutor_*`、`test/v240_tutor_*`、渲染图 `v240-tutor-*` | `database.dart`（需新方法报 Lead）、`lib/widgets/rf/**`、其它页面 |
| W5 听力文稿+大图 | b4-listen | `lib/services/listening/**`（新增 transcript/cover/image 服务）、`lib/screens/input/listening/**`、`lib/services/feed_parser.dart`（只改 `imageOf`）、`test/listening_*`、`test/feed_parser_test.dart`、`test/v240_listening_*`、渲染图 `v240-listening-*` | `lib/widgets/rf/**`、`material_cover_backfill.dart`（可复用不改）、`pubspec.yaml`、其它页面 |
| 集成/发布 | Lead | `pubspec.yaml`、`AGENTS.md`、文档、`lib/widgets/rf/**`、`database.dart`、版本、构建、Release | — |

**文件顺序**：b2-freewrite 先做 W3 首页（独立、小），再做 W4 助理（大）。b4-input 与 b4-listen 并行。Lead 做 W1，并按需在共享任务板回帖/合并。所有渲染/SOP 图放 `docs/ui-preview/real/`，方案图放 `docs/ui-preview/plan/`。

## 5 工作流（团队与共享任务板）

1. **Brief**：本页 + 5 份 `BRIEF-v240-*.md`（每份含验收清单/边界/测试与渲染要求）。
2. **共享任务板**：`team_task_create` 建 5 个任务（W1–W5），写清写作用域（write_scopes）与验收；子代理开工先 `team_task_get` → `claim`（带 revision），完成后 `complete` 并在任务里写验证命令/结果。Lead 是集成/发布任务的 owner。
3. **实现**：每个子代理在自己独占目录改；动共享文件前先报 Lead；不 commit、不 push。
4. **自证**：行为测试按用户操作顺序（不是静态字符串守门）；动前端必须出浅/深真实渲染图并自己 `read_image` 看过；`timeout N tool/lockrun.sh test <files> --no-pub --timeout 180s -j 1`；截图/渲染不得把失败藏起来。
5. **Lead 复核**：每块交付后 Lead 看 diff、跑定向批次、看渲染图；有问题回给同一代理修，不带病集成。
6. **集成**：全量定向批次（阅读器/材料/助理/听力/theme/ui_copy_lint 等）+ `analyze lib` 0 error/0 warning；更新 `DESIGN-PITFALLS.md`（本轮新坑）与 `HANDOVER`；补 `docs/ui-preview/real/INDEX.md`；必要时更新 `THEME-ROADMAP`。
7. **发布**：bump `pubspec.yaml` 2.40.0+118 → analyze → 定向测试 → build arm64 → `aapt` 核对 versionName/Code → APK sha256 与 Release digest 对齐 → 桌面只留 `ReadFlow-v2.40.0.apk` → `tool/symbols/2.40.0/mapping.txt` 归档 → commit/tag/push → `gh release create`。文档：`PLAN-v2.40-2026-12-16.md`、`RELEASE-2026-12-16-v2.40.0.md`、`HANDOVER-2026-12-16-v2.40.md`。

## 6 发布前硬标准

- `bash tool/lockrun.sh analyze --no-pub lib`：**0 error / 0 warning**（info 可留；只认日志 `error •`/`warning •`）。
- 定向批次全绿；行为测试按用户操作顺序（点/滑/切/返回），不写「源码里含某字符串」守门。
- 新文件 ≤ 20,000 字节（pre-commit 钩子拦）；要加内容先拆文件。
- 动前端出浅 + 深真实渲染图，至少：阅读器轮播收起前后/译文/丰富形式提示、按方向找频道（发现/我的）、材料首页轮播、助理今天做什么（普通/清空后/换一批后）、听力播放页（文稿高亮/无文稿/大图）。
- 每个发布说明条目都能在界面上点出来；没做的诚实写进 HANDOVER。
- 桌面只留 `ReadFlow-v2.40.0.apk`；tag `v2.40.0` + GitHub Release。

## 7 纪律

- 所有 flutter 走 `tool/lockrun.sh` 并包 `timeout`：
  `& "C:\Program Files\Git\bin\bash.exe" -lc "cd /d/readflow && timeout 900 tool/lockrun.sh test test/xxx_test.dart --no-pub --timeout 180s -j 1"`
- 重异步页面测试一个用例一个文件（T6/T10）；真实 I/O 放 `tester.runAsync`；`tearDownAll` 不 await `Hive.close()`；有界 `pump` 代替 `pumpAndSettle`。
- 渲染测试字体：`textTheme.apply(fontFamily:)` + `FontLoader`；390×844@2x 真实令牌。
- 全量串行 `-j 1`；已知渲染类偶发（每次挂的用例不同，单独跑必过）先单独复核。
- 改文件前 `git status`，别覆盖队友文件；子代理不 commit。
- 不碰 `lib/widgets/rf/**`、`lib/config/**`、`database.dart`、`pubspec.yaml`（Lead 独占）；需要改动先报 Lead。
