# BRIEF · v2.40 听力：同步录音稿 + 原文大图（W5，b4-listen）

> 用户 2026-12-16 原话：「听力要支持原文全文的录音稿，并且随录音进度展示录音稿里的文字——比如读到了『i love you』时，录音稿里的字体也做一些颜色呀或者其他方式的变动，总之就是录音稿随着录音来；听力的图片工作继续做，尤其是点进去后的大图最好能爬取原文图片。」
> 计划：`PLAN-v2.40-2026-12-16.md` §2 第 10–11 行、§3-W5。本批不做 AI 自动转写（DeepSeek ASR 限 120s/8MiB 且需 WAV，成本与转码复杂度不适合本批）；**只做来源公开的真实文稿**，找不到就如实说，绝不拿 AI 扩写冒充逐字稿。

## 0 已核实事实（别重查）

- 截图那集：`How to avoid counterfeit and unsafe products online`（NPR Life Kit，Nov 27 2026，rerun；feed item **有 `itunes:image`**，URL 形如 `https://npr.brightspotcdn.com/dims3/default/strip/false/crop/3000x3000+0+0/resize/3000/quality/66/format/jpg/?url=<encoded S3>`）。`FeedParser.imageOf` 用 `.jpg/.png` 扩展名判定，`format/jpg/?...` 不含 `.jpg` 结尾 → 被丢弃 → 播放页只有耳机占位。
- 该集页面 `has-transcript` **为 false**（旧重播集没有公开文稿）；Dec 14 的 Life Kit 等约六成近期集有 `has-transcript` 与 `https://www.npr.org/transcripts/<storyId>` 链接。
- NPR 文稿页结构（来自公开 scraper 源码，`npr.org/transcripts/<id>`）：正文容器 `div.transcript.storytext`，标题 `h1.transcript`；段落含说话人 `NAME, ROLE:`；无时间戳。
- 本机直连 `npr.org/transcripts/...` 被 Akamai 403；但 App 已有 `DeepSeekSearchClient.fetch(url)`（官方 `/v1/tools/fetch`，服务端抓页，返回 markdown）可作回退。节目页本体（`episode.link`）直连 200。
- 封面 CDN：`npr.brightspotcdn.com/dims3/...?url=<encoded>` 直连 403；解码 `url=` 得到 `npr-production-npr.s3.us-east-1.amazonaws.com/...jpg` 直链 200（实测约 1.7–5.4MB）。`og:image` 也常是这种 `brightspotcdn` 包装 URL。
- 其它预置源（BBC/VOA/TED）本机不可达；NPR 是实测可达主源。实现要「NPR 走通 + 通用回退」，不可达不假装。

## 1 录音稿（真实原文 + 同步高亮）

### 1.1 服务（新 `lib/services/listening/listening_transcript.dart`，纯逻辑可测 + 注入）

- 模型：`ListeningTranscript { sentences: List<TranscriptSentence>, sourceUrl, fetchedAt, ... }`；`TranscriptSentence { text, start, end, speaker? }`；句子来自段落切分（按 `.?!` + 换行；保留引号/缩写如 Mr./U.S. 的合理切分；单句过长可再按分号/逗号切，最长 ~220 字符；空/噪声句丢弃）。
- 获取顺序（每步可注入/超时）：
  1. 取单集页 `episode.link`（直连；失败可回退官方 fetch）：找 `has-transcript`、`/transcripts/<id>`、`podcast:transcript` 或页面里的 transcript 区块/链接；没有 → 「这一集没有公开文稿」，写失败冷却缓存。
  2. 抓文稿页：先直连（浏览器 UA），403/空/失败 → `DeepSeekSearchClient.fetch(transcriptUrl)`（若可用；返回 markdown）。解析：
     - HTML：取 `div.transcript.storytext`（或 class 含 transcript 的主块 / `#storytext` 内含 transcript 的块）里的段落；去掉 script/style/nav/footer/audio player/“Sponsor Message”/订阅/版权/“Read more”/链接列表；保留 `NAME, ROLE:` 前缀（可作为说话人标签展示或并入文本）。
     - Markdown：去标题/元信息/导航，保留正文段落；优先 `Transcript` 标题后的内容；过滤 `Sponsor Message`、`Subscribe`、`Support for NPR`、版权等行。
     - 通用回退：页面无 transcript 区块但 `has-transcript` 或明显是 BBC/VOA/TED 文稿页时，取正文段落；校验句数/词数（如 ≥ 120 词、≥ 8 句、字母占比、句末标点比例）；不达标 → 无文稿。
  3. 缓存：Hive key（如 `listening_transcript_cache`）：成功 `{at, sourceUrl, sentences:[{t,start,end}]}`，30 天；失败 `{at, reason}`，临时失败 24h / 无文稿 30 天；上限 ~120 集；in-flight 合并（同集并发只抓一次）；`debugDisableWrites` 供 widget 测试；缓存命中不联网。
- **时间对齐**：官方文稿无时间戳 → 用朗读权重估算：每句 `weight = words + 0.6*punctuationCount`（标点=停顿）；累计权重 / 总权重 × 音频总时长 → `start/end`（首句 0；最后一句到时长）；若将来有真实时间戳/start 字段直接用。音频时长未知时，组件拿到 `_duration` 后再算（或服务返回比例 `frac`，UI 用 `frac * duration`）；句子时间表缓存相对比例也行，避免音频时长变化失效。
- 并发/切集：与封面一样带 epoch 保护，切集/退出作废旧结果；绝不抛、不阻塞播放；失败可重试（绕过冷却或冷却短）。

### 1.2 UI（播放页 `listening_player_screen.dart`；可新 `listening_transcript_panel.dart`）

- 放在播放器卡之后、`ListeningPlayerNotes` 之前（播放页是 `SingleChildScrollView`）：新增「录音稿」区：
  - 头部：`录音稿` + 状态说明（`随播放同步 · 点句子跳转` 或 `按播放进度估算对齐` 一行小字，别堆 slop）+ 右侧 `跟随播放` 开关（默认开；用户手动滚动后是否暂停跟随，由实现定，但必须能关）。
  - 加载：`正在获取这一集的录音稿…`（骨架/一行）；失败：人话原因 + `重试`；无文稿：`这一集的来源没有公开文稿（只有节目简介）`，不要显示假逐字稿；`听写几句/跟读` 原有功能不变。
  - 有文稿：正文句子列表（全文）——建议固定高度（如 280–340）可滚动区域，**自动滚到当前句**（`Scrollable.ensureVisible`/计算 offset，动画 200–300ms，不抢用户手动滚动；`跟随播放` 关闭时不自动滚）；当前句：强调色（`s.accent`）+ w700/淡 accent 底/左侧小条，三种以上视觉变化可选，但**一眼能看出读到哪**；已读句 `inkFaint`/未读 `inkSoft` 或反之；点任意句 → `_audio.seek(sentence.start)` + 立刻更新 _position；当前句变化由 `_position` 流驱动（不额外 setState 整页过于频繁：只在该句 index 变化时更新）。
  - 全屏 `文稿`（可选但推荐）：头部 `全文 · 第 k/N 句` + 句子列表（更大字、同样高亮/自动滚/点句跳转）；按钮可从区块头 `全文` 打开 `showModalBottomSheet`/整页；至少保证全文都能看（区块本身可滚动到所有句）。
  - 切集：清空上一集文稿/句子状态；按新集重新 resolve；`key` 用 episode.id；不要串。
  - 位置驱动：`_position` 已有 80ms 左右刷新；用 `_transcriptAt(position)` 计算 active index；暂停时保持当前句高亮；seek 拖动时同步。
- 说明文案：不写「逐字稿」除非来源确实是；可以写「来源公开文稿 · 非 AI 生成」；无文稿时诚实。

## 2 听力大图（原文图片 + 可用）

### 2.1 RSS 图修复

- `lib/services/feed_parser.dart` `imageOf`：`itunes:image` / `media:thumbnail` / `media:content` 若带 `href`/`url` 且 http(s)，**不要只靠扩展名**：`itunes:image`（href）直接收；`media:content` 有 `type=image/*` 或图片扩展名收；`enclosure type=image` 收。仍排除 1x1 追踪像素（复用现有）。
- 单测：`test/feed_parser_test.dart` 加 `itunes:image href="...format/jpg/?url=..."` 用例；确保 `audioOf` 不把 itunes:image 当音频（现有排除逻辑看 type/扩展，注意 `format/jpg/` 无扩展名但要排除 `itunes:image` 标签——`audioOf` 只扫 enclosure/media:content，不扫 itunes:image，应安全）。
- 注意：改 `feed_parser.dart` 后跑材料列表/每日/听力全部 `feed` 相关测试，避免影响封面/音频选择。

### 2.2 封面解析升级（`listening_cover.dart` 或新 `listening_artwork.dart`）

- 目标：播放页**大图**（如 200×200 或按预览 180–220；圆角 20–24，保持 Rf 风格）优先显示「原文图片」，而不是只靠 RSS：
  - 解析顺序：RSS `episode.imageUrl`（立即可用）→ 单集页 `og:image` / `twitter:image` / JSON-LD image / 正文最大或首张内容图（排除 logo/icon/avatar/追踪像素/小图）；抓页面可复用现有 `defaultMaterialCoverFetcher` 的 HTML 获取或自建（同一 UA/超时）。
  - **解 CDN 包装**：对 `brightspotcdn.com/dims3/...` 等含 `url=` 查询参数的 URL，`Uri.queryParameters['url']` 解出原始 http(s) 直链（解码后校验），优先用直链；通用函数 `unwrapCoverUrl` 可单测。其它站点保留原 URL。
  - **下载字节并本地缓存**：用现有 Dio + 浏览器 UA 下载（有限大小如 ≤6MB、超时 12s、校验 content-type image/* 或 magic bytes），保存到应用缓存目录（`getApplicationSupportDirectory()/listening_artwork/<hash>.bin` 或已有缓存目录；`path_provider` 已是依赖）；Hive 记录 `{file, url, at}`；播放页优先 `Image.file`，失败回退 `Image.network(url)`（用解析/解链后的 URL），再失败耳机占位。缓存成功 30 天；失败冷却 24h/30d 沿用；并发合并/epoch 保留。
  - 打开播放页：**即使 RSS 有图**，也后台抓一次原文图（若无缓存/过期）用于「大图」；抓到更好/更大的原文图可原地替换（不要把已有图闪成加载态）；抓不到保留 RSS/网络图。切集不串。
  - 失败/无图：保留耳机占位（不空白），提供重试？播放页封面不一定要按钮；可在失败缓存过期前不重试；「去原文」在底部已有链接（保留）。
  - 列表/选集缩略图（可选，时间够再做）：只用 RSS `imageUrl` 或已下载缓存（不批量联网）；`RfListRow` 没有图片槽——先报 Lead，同意后可加 `leading` 槽或本页自建行；不做也不算失败。
- 播放页其他修复：
  - 页头标题别截成 `NPR · …`：如 eyebrow `听力 · NPR`（或 `听力 · 播放`）+ title = 节目名（`Life Kit`），或等价拆分；`sourceLabel` 是 `NPR · Life Kit` 时拆成网络 + 节目；长标题不截断/最多一行合理处理。`RfPage` 标题 28 号单行，别硬塞全来源。
  - 日期：`_episode.published` 用 `parseFeedPublished` → 本地 `materialDateFormatDay` 或 `YYYY-MM-DD`（不要原始 RFC822）；`listening_source_sheet.dart` 的 `published` 也改同一格式。
  - 播放页元信息行（第 8/30 集 · 作者 · 日期）排版保持；`已缓冲` 等不动。

## 3 测试与渲染

- 服务单测：
  - `listening_transcript_test.dart`：HTML fixture（含 `div.transcript.storytext`、`h1.transcript`、说话人、Sponsor Message、页脚）→ 句子/说话人/去噪正确；markdown 回退解析；无 `has-transcript` → 无文稿；直连 403 → 回退官方 fetch（注入假）；缓存命中/失败冷却/30 天/上限；切集 epoch/in-flight；时间对齐：把句子权重按比例映射到 120s，位置 0/中/末的 active index 正确；单调、覆盖全句。
  - `listening_artwork_test.dart`：`imageOf` itunes:image 无扩展名 URL；`unwrapCoverUrl` brightspot→S3；候选选择；下载字节成功→本地文件/缓存；下载失败→回退/占位；RSS 有图仍可升级原文图；`resize` 不是必须。
  - `listening_player_cover_test.dart` 更新/扩展：假 resolver 返回本地图 → 显示；失败 → 占位；日期格式；页头标题拆分。
- 行为测试（widget，按用户操作顺序）：
  - 播放页有文稿：注入假 transcript + 假 audio 位置流（逐步推进）→ 初始句 0 高亮 → 推进到第 k 句时间 → 高亮句变化（字体颜色/粗细/背景任一可断言：查 Text.style/找 key）→ 点某句 → fake audio 收到 seek 到该句 start → 全文可滚；`跟随播放` 关闭后不自动滚；
  - 无文稿集：如实提示；失败：重试；
  - 打开截图中那集（fake data：RSS itunes:image 无扩展名）→ 封面显示（不再只有耳机）；背景升级原文图成功后换图；失败保留；
  - 切集清空旧文稿/旧图；页头标题/日期正确。
- 渲染图（真实 UI，390×844@2x，浅/深）：`v240-listening-transcript-{light,dark}.png`（旧根播放页带文稿高亮/当前句）、`v240-listening-artwork-{light,dark}.png`（带大图；可用本地真实图作注入）、`v240-listening-no-transcript-{light,dark}.png`（无文稿如实态）；逐张 `read_image`。
- 跑：`listening_*` 全套、`feed_parser_test`、`material_daily*`（feed 解析受影响）、`theme_test`、`ui_copy_lint`；`analyze lib` 0/0。

## 4 边界与验收

- 不改：`lib/widgets/rf/**`（缩略图需要的 `leading` 槽先报 Lead）、`material_cover_backfill.dart`（可复用/可 import，逻辑改动先报）、`database.dart`、`pubspec.yaml`、材料/阅读器/助理页面。
- 验收：
  - [ ] 有公开文稿的集（如 Dec 14 Life Kit）能抓到全文并显示；随播放进度高亮当前句并自动跟随/可关；点句跳转；无文稿如实说；不编造。
  - [ ] 截图中那集（RSS `itunes:image` 无扩展名、CDN 403）打开播放页能看到大图；无 RSS 图集能抓原文 og:image/正文图；下载失败不空白。
  - [ ] 页头不再 `NPR · …` 截断；日期不再是 RFC822 原始串；浅/深渲染图亲眼过；测试全绿；`analyze` 0/0；新文件 ≤20KB；不 commit。
- 交付消息：文件、测试命令与结果、渲染图路径、给 Lead 的复核点、文稿抓取的实测结论（本机 403/官方 fetch 回退/无文稿集数量）、任何未做项（如列表缩略图）。
