# BRIEF · v2.40 材料中心「按方向找」彻底重做（W2，b4-input）

> 用户 2026-12-16 原话（配截图：按题材 · 整个方向 两张 `Nature News & Comment` 卡）：
> 「材料中心的按题材和按材料出来的文字全都是一塌糊涂，有些莫名其妙的标题，甚至主标题和灰色字题的字注释又重复，压根不是中文翻译主标题，子标题英文原文标题；提供的材料也是又少又迷惑——要把『按方向找』这功能彻底重做！这找材料现在到底是这么运作的？什么标准？什么前端？哪些地方的灰字注释是多余的 slop？（skill-ai slop）怎么保证质量、定位、需求这些的体现？——这些都要思考。」
> 背景与实测：`PLAN-v2.40-2026-12-16.md` §2 第 4–7 行、§3-W2。**先读本 brief 再动手；先出设计结论 + 真实预览图给 Lead 过目，再改生产 UI；数据层可同步开工。**

## 0 这次要回答的四个问题（写进 `docs/05-2026-12_整理/MATERIAL-DIRECTION-v240.md`）

1. **现在怎么运作**：按题材/形式/场景的「整个方向」→ `_buildQueries` 产出泛英文词（如 `science technology news`）→ `MaterialDiscovery.discover` 调 DeepSeek 官方搜索 + RSS 关键词搜索 → 候选过滤（公告/非英文/弱相关）→ 抓正文/分析 → 卡片。**为什么出栏目页**：泛词命中官网栏目/频道页（`Nature News & Comment` + RSS 站简介 `# Latest science news…`），`ContentQuality` 只挡三类，不识别「栏目/索引页」；标题未翻译；卡片又叠了 snippet/来源/覆盖率/B2/权威度。
2. **新定位与标准**：按方向找 = 「沿着方向读公开源的新文章」，**不是**关键词网页搜索；每个方向/子分类映射到一组实测可直连的公开源（RSS/Atom、Gutenberg、arXiv），只收**文章级**条目；按发布时间新→旧；来源均衡；中文主标题 + 英文原题；说明「按方向找不按你的需求；按需求去『找材料』」。
3. **前端与灰字 slop 清单**：逐项列旧卡每个元素 → 留/删/移到哪（见 §2）。
4. **质量/定位/需求怎么保证**：源与映射、候选过滤（栏目页/导航/非英文/弱相关/标题不合格/无日期）、正文清理、翻译缓存、去重、来源配额、失败态、测试怎么钉住；需求（按需找）仍只在 `need` 方向。

## 1 范围与边界

- **做**：`MaterialDirection.topic`（按题材）/`form`（按形式，用户口中的「按材料」）/`scene`（按场景）的频道发现页 + 数据层；`need`（按需求）保持现有行为（若共用 `MaterialChannelScreen`，用分支保留原路径：官方搜索、成本、快照、自动更新、我的）。
- **不做**：不改首页 `material_center_screen.dart` / `material_hub/**`（b2-freewrite 负责）；不改 `material_library.dart` / `material_hide_ledger.dart`（只调用）；不改 `lib/widgets/rf/**`、`config/**`、`database.dart`、`pubspec.yaml`；不加第三方包。
- 写作用域：`lib/services/material_direction*.dart`（新）、`lib/services/material_title_translation.dart`（新，可被首页复用）、`lib/services/material_channel.dart`、`lib/services/original_search.dart`、`lib/services/content_quality.dart`、`lib/services/html_text.dart`、`lib/screens/input/material_channel_screen.dart`、`lib/screens/input/widgets/material_channel_*.dart`、`lib/widgets/material_result_list.dart`、相关 `test/material_*`、`test/v240_material_*`、`docs/05-2026-12_整理/MATERIAL-DIRECTION-v240.md`。
- 用户之前强调「先出真实渲染图再实施」：本批同样——先写 `test/v240_material_direction_preview_*.dart` 出浅/深 `docs/ui-preview/plan/v240-direction-*.png`，**发消息给 Lead 等确认**；确认前不要大面积改生产 UI（数据层/服务可以先写）。收到确认后再落生产并出 `docs/ui-preview/real/v240-direction-*.png`。

## 2 新数据层（建议，按实现调整）

### 2.1 源目录（本机实测可达；见 PLAN §2 补充）

- NPR 主题 feed：`1001` 新闻、`1004` 国际、`1006` 商业、`1007` 科学、`1008` 文化、`1013` 教育、`1014` 政治、`1017` 经济、`1018` 个人理财、`1019` 科技、Life Kit `https://feeds.npr.org/510338/podcast.xml`。
- ScienceDaily：`https://www.sciencedaily.com/rss/top/science.xml`、`health_medicine`、`mind_brain`、`earth_climate`、`computers_math`、`all.xml`。
- Phys.org：`https://phys.org/rss-feed/technology-news/`、`earth-news/`、`space-news/`、`biology-news/`。
- Smithsonian：`https://www.smithsonianmag.com/rss/science-nature/`、`arts-culture/`、`travel/`、`history/`、`innovation/`。
- 其它可达：NASA `https://www.nasa.gov/feed/`（429 需容错）、Ars Technica `https://feeds.arstechnica.com/arstechnica/index`、The Verge `https://www.theverge.com/rss/index.xml`、WIRED `https://www.wired.com/feed/rss`、Fast Company `https://www.fastcompany.com/rss`。
- 书籍/论文：Gutenberg（复用 `OriginalSearch.searchGutenberg`：按主题/经典书单）、arXiv（`OriginalSearch.searchArxiv` 或分类 feed）；按形式·外刊/文章 = 上面的文章 feed。
- **不可直连，不要放预置**：Guardian、BBC、VOA、TED、Google News、HBR、CBC、Atlantic、New Yorker。可留 TODO 注释。
- 全部源需 `https`、带浏览器 UA、单源超时 7s、并发拉取、单源失败不影响整体；在页内/notes 如实说「N 个源未连上」。

### 2.2 方向 → 子分类 → 源（建议映射，可微调但每类 ≥2 源/足够 6–10 篇）

- 题材：科学与技术 = NPR 1007+1019、ScienceDaily top+computers_math、Phys.org tech/space、NASA、Ars/Verge/WIRED；商业与政治 = NPR 1006+1014+1017+1001、Fast Company（+WIRED business 若无则不用）；健康与生活 = ScienceDaily health+mind、NPR Life Kit+1018、Smithsonian science；文化与艺术 = NPR 1008、Smithsonian arts+history；旅行与体验 = Smithsonian travel、Gutenberg 旅行经典（+Lonely Planet 若可解析）；语言与学习 = NPR 1013+Life Kit、Smithsonian?、Gutenberg 语言类（如能按主题取；不行就如实少些，别凑）。
- 形式：教材（Gutenberg 语言/学习类或明确标注来源少；若不稳定可合并到书籍，避免假数据）、书籍（Gutenberg 热门/主题）、外刊（全部文章 feed 聚合）、论文（arXiv）、四级/六级/全部真题（**保留搜索路径**，见 2.5）、碎片文章（文章 feed 的短篇/全部）、其他。
- 场景：应试（真题搜索，同 2.5）；出国旅游（Smithsonian travel + Gutenberg travel）；生活聊天（NPR Life Kit + 1018 + ScienceDaily mind）；生产力英语（NPR 1006+1017+1019、Fast Company、WIRED）。
- 「整个方向」= 聚合该方向全部子分类源，**每子分类先保底 1–2 条再按时间排**，防止 NPR 刷屏；最多 ~24 条/批；卡片来源多样。

### 2.3 候选质量与标题

- 纯函数 `isArticleLike` / `cleanFeedTitle` / `rejectDirectionCandidate`（可单测）：
  - 拒绝：栏目/索引页标题（`Home`、`News`、`Science`、`Business`、`Culture`、`Travel`、`Nature News & Comment`、`Latest news`、`Subscribe`、站点名/`| Site` 后只剩站名）；片段以 `#` 开头；URL 是首页/栏目根（路径过短、无文章 slug/id）；标题 < 8 字符或没有字母；标题与来源名相同；HTML 文本为主（`<` 多）；非英文（拉丁非英语）；促销/订阅/招聘/导航。
  - 标题清洗：decode entities、压空白、去尾部 ` - Site`/` | Site`/` — Site` 站点后缀（站点名来自源配置）、去重复半句、去「(Reuters)」等前缀只在明显噪声时。
  - 日期：`parseFeedPublished`（已有）；无日期可收但排最后，不编。
  - 去重：URL 归一（`dedupeKeyOf` 已有）+ 标题小写归一（去标点）双键；同源重复、跨源同题都只留一条（保留更早/来源更权威的一条，简单稳定即可）。
- **中文标题**：`MaterialTitleTranslation`：
  - `translateAll(List<String> titles, {DeepseekApiService? api, ...})`：≤20 条/次调 `api.translateTitles`（已存在，返回 en→cn）；失败/未配置/超时返回已拿到的部分，不抛；Hive 缓存 `key: 归一英文标题 → {cn, at}`（成功 30 天；上限 500；失败短冷却如 6h，避免每次进页重试）；同进程 in-flight 去重；**纯函数解析**可测；测试注入假 translator。
  - 频道拉取后先出英文列表，再异步补中文（拿到就 setState 更新主标题）；卡片：`titleCn`（主，2 行 w700）+ 英文原题（副，2 行，`inkSoft`）；没有中文时只显示英文，不显示「中文（English）」括号拼接，不重复。
  - 入库/保存时：`title` = 英文原题，`title_cn` = 中文（若拿到）；`MaterialImportFlow` 若会再次翻译则跳过（已有 `localizedTitle` 逻辑别重复调用/别把标题变括号拼接）；阅读器暂不强制改标题显示。
- **正文清理（打开时）**：在 `_fetchContentFor` 现有「普通抓取→官方抓取」之后加统一清理：`stripLeadingBoilerplate(text, title)`——删掉开头连续的导航/元信息短行（如 `中文`/`Home`/`CAE in Media`/`Detail`/重复标题/`Published: …`/`Share`/`Advertisement` 等），直到第一段真实正文；删图片说明行；若清理后不够长/导航占比高则按 `ContentQuality.rejectReason` 拒绝并给人话原因；给该清理函数加单测（用截图 1 的残留形态做 fixture）。不要误删正文首段（规则：只删开头连续 ≤6 行且满足「短行/无句末标点/导航词/重复标题/日期元信息」，遇到第一行长度 ≥ 70 或带句末标点即停）。
- 记录：保留 `MaterialChannel`/`MaterialChannelStore` 快照（按频道 id 存），TTL 12h；过期进页先显示旧结果 + 后台刷新；下拉/顶部刷新重新拉 feed；「换一批」= 池内下一页/下一批（不发搜索请求、不花钱），「继续找更多」= 下一批/更多源；池用完提示「已看完 N 篇，可刷新看新文章」；`_sessionSeen`/隐藏账本沿用；不感兴趣/恢复已隐藏/保存到我的/我的 Tab 全部保留；不出现 DeepSeek 成本/搜索来源。

### 2.4 前端（先预览后生产）

先出方案图（浅/深，发现 + 我的）给 Lead 确认，再做生产。要点：

- **频道页头部**：保留 Rf 语言与现有滚动收起/迷你条（可沿用 `MaterialChannelCollapsedBar`），标题「按题材 · 整个方向」；一句说明「来自 NPR、ScienceDaily、Phys.org 等公开源的新文章 · 按发布时间排序」；范围 chips「改范围」保留；结果元信息只留「共 N 篇 · 更新于 HH:mm（或日期）」+ 必要动作（刷新/换一批/恢复已隐藏）。
- **卡片**（`MaterialResultCard` 或频道专用卡；如共用 `MaterialResultCard` 注意别破坏 `free_search_screen` 的付费搜索语义，按场景区分）：
  - 主标题中文（或英文原题，若未翻出）2 行；副标题英文原题 2 行；**不重复**；不显示 snippet 简介（除非是想读/引一句？直接删）。
  - 一行元信息：来源名（如 `NPR` / `ScienceDaily` / `Smithsonian` / `Phys.org` / `NASA`）+ 发布时间（`materialDateFormatDay`；无日期不显示）；**不要** `DeepSeek 搜索 · Nature · 文章`、`覆盖率 74% · B2 · 权威度 4/4`。
  - 动作：主按钮「开始读」+ 收藏图标（保存到我的，选中态）+ 溢出菜单（打开原文 / 不感兴趣）。去掉独立「不感兴趣」文字行、去掉重复的「保存到我的」大按钮（若空间允许收藏图标+文字可，但不要三颗大按钮）。
  - 封面：有真实图才显示（小图 64–72 方图或顶部窄图，按预览定；无图走类型小图标/纯文字版式，**不画假渐变封面**）。
  - 加载/空/失败/源不可达：可读文案；过程区改为简洁「正在更新公开源…」+ 完成「已更新：N 篇（M 个源未连上）」，不显示搜索关键词/成本。
- 「我的」Tab：沿用现有 Rf 卡（标题中文优先 + 英文副题、进度、最近更新）；不改逻辑。
- 真题：保留入口，走现有搜索但收紧到「真题文章页」；失败/少结果如实写；如仍做不稳，在页内提示去「找材料」搜。不要把栏目页凑进来。

## 3 测试与渲染

- 纯函数测试：源映射/配额/合并排序/去重/`isArticleLike`/标题清洗/`stripLeadingBoilerplate`/翻译解析与缓存/`MaterialTitleTranslation`（假 API）。
- 行为测试（按用户操作顺序）：假 feed 注入 → 进按题材整个方向 → 卡片出现中文主标题+英文副题+来源+日期，无「Nature News & Comment」式栏目项、无灰字 slop → 切子分类/改范围 → 换一批出新文章 → 打开/保存/不感兴趣/恢复 → 我的可见；TTL 过期自动刷新、失败保留旧结果；无网络/源超时如实提示；`need` 方向旧行为回归。
- 渲染：`docs/ui-preview/plan/v240-direction-{discover,mine}-{light,dark}.png`（先发 Lead 确认）→ 生产后 `docs/ui-preview/real/v240-direction-{discover,mine,empty,error}-{light,dark}.png`，逐张 `read_image`。
- 旧测试：`material_channel_*`（TTL/发布时间/自动刷新/自动失败/自动切换/新鲜快照/下拉/分页/渲染等）按新语义保留/改写；删除「DeepSeek 搜索」以及「覆盖率/权威度/B2」相关断言；`material_result_*` 若共用卡要跑；`ui_copy_lint`/`theme_test` 必过。
- 文档：`MATERIAL-DIRECTION-v240.md`（四个问题 + 映射表 + slop 清单 + 验收 + 未解决）；更新 `DESIGN-PITFALLS` 若踩新坑（写进你的交付消息，Lead 汇总）。

## 4 验收

- [ ] 按题材/按形式/按场景（整个方向 + 子分类）结果全是**真实文章**：无栏目/索引页、无站点简介当标题、无重复标题/来源名当标题。
- [ ] 每张卡：中文主标题（有则）+ 英文原题副题 + 来源 + 发布时间；无 snippet/覆盖率/B2/权威度/DeepSeek 搜索等 slop。
- [ ] 每批 ≥6 篇、来源多样；换一批有新材料；打开可读；保存/我的/不感兴趣/恢复全部正常。
- [ ] `need` 方向不回归；旧材料频道测试按新语义全绿；`analyze lib` 0 error/0 warning；浅/深渲染图亲眼过。
- [ ] 新文件 ≤20KB；不碰禁区；不 commit。
- [ ] 交付消息：改动文件、测试命令与结果、渲染图路径、`MATERIAL-DIRECTION-v240.md`、未解决项、给 Lead 的复核点。
