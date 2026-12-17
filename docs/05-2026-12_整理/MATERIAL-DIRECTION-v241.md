# MATERIAL-DIRECTION-v241 · 按方向找：旧快照失效 / 封面回归 / AI 全网选材（质量优先）

> 版本：v2.41 W2（2026-12-17）｜范围：材料中心「按题材 / 按形式 / 按场景」方向页
> 基线：v2.40.0+118（`2fbe0c5`）｜**未 commit**（Lead 统一发布）
> 证据：用户图3 `docs/ui-preview/emu/v240-feedback/03-direction-old-snapshot-no-covers.jpg`；本轮真实渲染 `docs/ui-preview/real/v241-direction-{discover,mine,upgrade,empty,error}-{light,dark}.png`（10 张，已逐张 `read_image`：cover 真图来自 `test/fixtures/v241/cover_1..6.jpg` 本地照片，经 `MemoryImage` 注入；生产走 `Image.network`）。
> 一句话：**旧快照全部作废重拉；有图就有 104px 真封面并写进 `cover_url`；公开源只是基线，手动刷新可选「用 AI 去全网找好文章」，质量优先、明示费用、绝不静默计费、无 Key 自动免费。**

---

## 1. 图3 根因与修复：旧 v2.39 快照污染

### 根因
- v2.39/v2.40 的方向快照（Hive `material_channel_<channelId>`）**没有结构版本、没有读侧校验**；v2.40 只要 `updated_at` 在 12h 内就 `fromSnapshot` 原样渲染。
- 旧快照里是 v2.39 关键词搜索的垃圾：`Nature News & Comment`（栏目页）、`Latest science news, discoveries and analysis`（站点 tagline）、`sourceLabel: DeepSeek 搜索 · 自然…`、没有 `imageUrl`；v2.40 甚至把旧标题异步翻成了 `《自然》新闻与评论` → 用户看到「新页头 + 旧垃圾卡 + 无封面」=「好的东西为啥改歪了」。

### 修复（`material_channel.dart` / `material_direction_quality.dart` / `material_channel_screen.dart`）
1. **结构版本**：`ChannelRunSnapshot.schema`（旧快照无字段 → 0）；方向快照 `saveRun(schema: kDirectionSnapshotSchema = 2)`；方向加载 `loadSnapshot(minSchema: 2)`：无版本/低版本/脏 JSON → 当**没有快照**并删旧快照 key（只删发现快照，不碰 `@@saved`/`@@hidden`/材料库/译名缓存）。首次进页 `firstDirectionLoad` 直接自动重新拉公开源（免费），不会把旧快照当「0 篇空快照」阻止拉取。
2. **读侧逐条复检** `rejectDirectionSnapshotItem`：即使 schema=2 且被手改也拦——空标题/标题=链接、`DeepSeek 搜索` 来源标签、栏目名/站点名/tagline/促销/非英文标题（`exam` 真题中文放行）、首页/栏目根/标签/搜索/订阅/归档列表 URL。schema 对但条目全被拒 → 同样当无快照、删 key 重拉（不显示旧垃圾也不显示假空态）。
3. **失败不退回旧垃圾**：旧快照无效且全部源失败 → 错误态 `公开源这次都没连上` + 一行说明 + `重试`；重试/下拉重新拉。
4. **`need` 不回归**：按需求方向用 `minSchema: 0`（默认）→ 旧按需快照（schema 0、`DeepSeek 搜索` 来源）照常显示、不自动搜、不删 key。
5. 测试：`v241_material_direction_{old_snapshot,snapshot_guard,snapshot_allbad,error_old,need_snapshot}_test.dart` + 纯逻辑 `v241_material_channel_schema_test.dart`；真实渲染 `v241-direction-upgrade-*` 就是「旧图3快照 → 自动重拉 → 带封面新文章」的真页面。

---

## 2. 封面回归（真封面 + 补抓 + 落库 + 同图）

### 断点
- 映射层本来通：feed `imageUrl` → `DirectionArticle` → `_ChannelItem.imageUrl` → 快照 `imageUrl` → `fromSnapshot` → 卡片。真正断点：① 卡片只画 48px `_LeadingThumb`，观感=没封面；② 旧快照根本没 `imageUrl`（上条修复）；③ `imageUrl` 未按可用封面口径清洗；④ feed 没图时无补抓；⑤ Gutenberg/arXiv/补抓图没兜底写 `materials.cover_url`。

### 修复
- **卡片**（`material_direction_card.dart`）：左侧 **104×104 圆角真封面**（`_LeadingCover`）；有可用图（`usableMaterialCoverUrl`：仅 http(s)、拒 data:/file:/空）→ `Image` 裁切铺满；加载中/失败 → 类型渐变占位；**没图只显示类型占位，不画假封面/不留破图**。保留中文主标题（17 w700，最多 3 行）+ 英文原题副题（2 行）+ 站名 + 日期 + 开始读/书签/⋯。
- **全链清洗**：`directionCoverUrl`（协议相对 // 补 https、坏地址 → null）用于 feed、真题、AI 候选；快照往返/Hive JSON 不丢 `imageUrl`。
- **无图补抓**（`material_direction_covers.dart`）：进页/刷新后对首页缺图条目后台补抓 `og:image`/正文首图（复用 `defaultMaterialCoverFetcher`/`articleCoverUrl`，单批 ≤8、并发 2、单 URL 失败冷却 24h、页面无图 30d、失败表上限 300、成功后清记录并回写快照 + 原地 `setState` 换卡）。不阻塞首屏、失败不循环；测试/渲染注入 fake（`debugCoverFetcher`/`debugCoverImageProvider`），测试可 `debugSkipCoverBackfill` 跳过。
- **落库 `materials.cover_url`**：`开始读`/`保存到我的` 入库时把卡片同一张图写进 `cover_url`——`ingestText(coverUrl:)` + 显式 `DatabaseService.setMaterialCover` 兜底；`ingestDoc`（Gutenberg/arXiv）有 `item.imageUrl` 时也覆盖/补齐同一张（无则保留 doc 自带官方封面）。阅读器 hero（W1 读 `cover_url`）与「我的」卡显示同一张图。
- **「我的」**：`MaterialChannelMineCard` 在 `cover_url` 有值时原本就画 `MaterialResultCoverThumb`（58×76），本轮只加可选 `coverImageProvider`（仅渲染注入；生产 `Image.network`），渲染 `v241-direction-mine-*` 3 张卡全真封面。
- 测试：`v241_material_direction_cover_test.dart`（8 条：可用性/feed 映射/快照往返/冷却/上限/补抓成功·失败·冷却内不重抓·异常）；`v241_material_direction_cover_flow_test.dart`（真实页面全链：有图卡真封面、无图后台补抓→换卡+回写快照、保存/开始读 `cover_url` 同图、「我的」卡封面）。

---

## 3. AI 全网选材 / 质量优先 / 费用

### 接口（复用现有，不新造 API/Key）
- `material_direction_ai.dart`：
  - `directionAiQueries`：按方向+子分类生成 **≤2 条质量导向查询**（如 `in-depth science and technology reporting`、`explainers on how technology is changing society`；整个方向用方向级查询；真题子分类不生成、不跑 AI）。
  - `researchDirectionWithAi`：`DeepSeekSearchClient`（官方 Search/Fetch，¥5/千次成功请求）+ `MaterialDiscovery.discover(usePublicSources:false, useSearchApi:true, enableRefine:false, queries:≤2, maxFetch:≤4)` → 返回候选 + 成功请求数 + 估算花费 + 说明。
  - 成本上限：**2 次搜索 + 4 次抓取 = 6 次成功请求 ≈ ¥0.03**（`kDirectionAiMaxCostCny`；仅成功请求计费；失败/空不计费）。
- 不改变目录源基线（仍 10 来源名 / 27 feed + arXiv + Gutenberg，免费、每源一次），AI 是**增量**：目录之外的深度报道/分析/解释性长文/优质博客杂志（任意域名，不设白名单）。

### 质量闸（宁缺勿滥，不为凑数塞烂文章）
1. 文章级：`rejectDirectionCandidate`（英文标题、文章页 URL、非栏目/促销/公告/商品；修了 `archive` 误杀：`theatlantic.com/ideas/archive/2026/12/slug/` 这类真实文章 URL 放行，仅 `/archive` 结尾才拒）；来源名洗成**站点名**（`DeepSeek 搜索 · The Atlantic` → `The Atlantic`；只剩内部标签时回落域名，永不显示 `DeepSeek 搜索`）。
2. 正文：`MaterialContentReview.evaluate(content)`（Lead 结构体检，`isArticle && !suspicious`）+ `ContentQuality.rejectReason` + 正文 ≥800 字符。
3. 质量分 `directionAiQualityScore`（0~102，阈值 **45**）：正文信息量 40（≥4000 字 40 / ≥2500 34 / ≥1500 28 / ≥800 22）+ 相关性 `rerankScore`×0.25（≤25）+ 权威度 12 + 新鲜度 12（≤48h 12 / ≤7d 8 / ≤30d 4 / 更旧 2）+ 有封面 5 + 可读性（已知词覆盖）×8。
4. `aiArticlesFromResearch`：通过者按质量分高→新排序，最多留 8 条供选池。

### 选池（`selectDirectionArticles`）
- AI 精选**最多 4 条**（`kDirectionAiMaxPicked`；`maxItems<8` 时取一半）、质量分高→低**排在最前**；同一来源名 ≤2 防刷屏；质量分 <45 不选；与目录源同 URL/同标题由去重保留目录（不重复入选）。
- 目录源部分：预算 = `maxItems - AI 条数`，仍按来源均衡（每源 `ceil(预算/源数)`、每来源名 `ceil(预算/来源名数)`）+ 多子分类每类保底 2 + 时间新→旧；合计 ≤24。
- 选进池后 `换一批` 照常翻批消费；AI 与目录同处池内、AI 在前；隐藏/恢复/收藏/我的/TTL 全部沿用。

### 触发与费用（不静默计费）
- **免费且不跑 AI**：进页首载、TTL 过期自动更新、`换一批`（池内翻批）。
- **手动刷新**（右上刷新 / 下拉 / 空态刷新）：
  - 未配 DeepSeek 官方 Key（且无测试注入）→ **不弹任何确认**，直接免费拉公开源；
  - 已配 Key 且当前有非真题子分类 → 弹轻选择 sheet：
    - `用 AI 去全网找好文章` — 副标题 `另用官方搜索与抓取，本次最多约 ¥0.03（按成功请求计费）`；
    - `只用公开源（免费）` — 副标题 `重新拉公开源的最新文章，不调用付费搜索`；
    - 取消/下滑 = 不刷新、不花钱；**每次手动刷新都问**；
  - 只有真题子分类（cet4/cet6/exam）→ 保持现有官方真题搜索刷新逻辑，不提供额外 AI 选项。
- **AI 跑完只加一行**（元信息卡 notes，不写工程说明）：`AI 精选 N 篇 · 本次约 ¥0.0xx`；0 篇 → `AI 没找到合适的文章 · 本次约 ¥0.0xx`；失败 → `AI 选材没成功，已用公开源结果`（+成本）。AI 失败/0 篇**仍返回目录结果**；全源失败走错误态且若有 AI 花费在错误页附一行。成本/请求数写入快照 `api_requests`/`cost_cny`；重进不重复收费。
- **未真发计费调用**：本机无 DeepSeek 官方 Key；AI 路径全部用注入 fake（`debugAiResearcher`）测行为，默认研究者只在用户确认后才会被调用（代码审查可核对）。真机有 Key 时请确认首笔 `api_requests/cost_cny` 与「本次约 ¥0.0xx」一致。

---

## 4. 文案变化（按 Lead 定稿，避免工程 slop）
- 方向页头副标题：`按质量与发布时间排序`（**删掉** `来自 N 个公开源 · 按发布时间排序` 与范围下方 `公开源：NPR、…` 汇总行；来源站名只在卡片上出现一次；`directionSourceIntro` 统一返回该句，`directionSourceLine` 已移除）。
- 保留定位说明：`按方向找只看方向，不按你的需求；按需找去「找材料」`。
- 卡片：中文主标题 + 英文原题 + 站名 + 日期 + 开始读/书签/⋯；无 snippet/覆盖率/权威度/B2/`DeepSeek 搜索`/三颗按钮/平铺不感兴趣。
- 空/错态：`这次没有找到新文章` / `公开源这次都没连上` + 一行说明 + 操作；0 篇不显示灰 `换一批`。
- 只在确认 sheet 与成本行出现「AI」字样；不出现「公开源 + AI 全网选材」这类工程组合词。

---

## 5. 文件清单

**新增（lib）**：`lib/services/material_direction_ai.dart`（14.3KB）、`lib/services/material_direction_covers.dart`（8.1KB）。
**修改（lib）**：`lib/services/material_channel.dart`（schema/minSchema）、`lib/services/material_direction_pool.dart`（AI 字段/选池/`DirectionAiRunner`/`directionCoverUrl`）、`lib/services/material_direction_quality.dart`（`rejectDirectionSnapshotItem`、`requireArticleSlug`、archive 修正）、`lib/screens/input/material_channel_screen.dart`（schema 读取/读侧复检/AI 确认与成本/补抓/入库 cover_url/文案）、`lib/screens/input/widgets/material_direction_card.dart`（104px 真封面+占位）、`lib/screens/input/widgets/material_channel_cards.dart`（`MaterialChannelMineCard` 仅加可选 `coverImageProvider` 供渲染注入）+ `lib/services/material_direction_catalog.dart`（副标题文案）。
**新增（测试/夹具）**：`test/v241_material_direction_{old_snapshot,snapshot_guard,snapshot_allbad,error_old,need_snapshot,ai,ai_flow,cover,cover_flow}_test.dart`、`test/v241_material_channel_schema_test.dart`；`test/fixtures/v241/cover_1..6.jpg`（本地真实照片，仅渲染/测试；二进制不进大小钩子）。
**修改（测试）**：`test/channel_hide_harness.dart`（schema 2 seed、默认跳补抓、`coverFetcher/coverImageProvider/aiResearcher` 注入）、`test/material_channel_render_test.dart`（v240 8 张 → v241 10 张：discover/mine/upgrade/empty/error × 浅深）、`test/material_channel_paging_test.dart`（英文测试夹具 + 收尾超时保护）、`test/material_channel_swap_test.dart`、`test/v240_material_direction_quality_test.dart`（副标题新口径）、`v240_material_direction_exam_test.dart`（新文案）、`material_channel_test.dart`（schema 0 兼容仍绿）。
**文档**：本文件。

---

## 6. 验收（2026-12-17 凌晨，串行 `tool/lockrun.sh`）

| 范围 | 命令（均 `tool/lockrun.sh test ... --no-pub -j 1`） | 结果 |
|---|---|---|
| 静态检查 | `timeout 400 tool/lockrun.sh analyze --no-pub lib` | **0 error / 0 warning**（20 issues 均为既有/风格 info） |
| 数据层纯逻辑 | `v240_material_direction_{quality,text,select,pool}_test` + `v240_material_title_translation_test` + `v241_material_channel_schema_test` + `v241_material_direction_ai_test` + `v241_material_direction_cover_test`（8 文件，`--timeout 60s`） | **80 passed**（quality 19 / text 5 / select 10 / pool 10 / translation 12 / schema 3 / AI 13 / cover 8） |
| 行为/频道 | `material_channel_test` + `paging/swap/swap_empty/hide/auto_refresh/auto_failure/fresh/pull_refresh/auto_switch` + `v240_material_direction_{translate,open_save,exam,need}_test` + `v241_material_direction_{old_snapshot,snapshot_guard,snapshot_allbad,error_old,need_snapshot,ai_flow,cover_flow}_test`（21 文件，`--timeout 100s`） | **62 passed**（90s；旧 channel 全量回归按新 schema/文案更新后全绿） |
| 真实渲染 | `material_channel_render_test.dart --timeout 100s` | **4 passed（15s）**；出 10 张 `v241-direction-{discover,mine,upgrade,empty,error}-{light,dark}.png`；已 `read_image`：discover 浅/深、mine 浅、upgrade 浅、empty 浅、error 浅（其余为同布局对应深/浅色） |
| 其它回归 | `v240_material_direction_preview_test` + `material_channel_ttl_test` + `material_channel_query_test` | **30 passed**（预览 6 张；TTL/query 纯口径仍绿） |

### 真实渲染图（均已 `read_image`）
- `v241-direction-discover-light/dark.png`：页头 `按质量与发布时间排序`；首卡 104px 真照片封面 + 次卡无图渐变占位；中文主标题 + 英文副题（2 行省略）+ `Phys.org / ScienceDaily` + 今天/昨天；`共 11 篇 · 第 1/2 批 · 更新于 02:27` + 换一批/恢复已隐藏（1 条）；无来源数量/汇总行/旧 slop。
- `v241-direction-mine-light/dark.png`：3 张我的卡全带真封面（`cover_url`）+ 中文主标题 + 英文副题 + 进度/最近更新；单页无分页条。
- `v241-direction-upgrade-light/dark.png`：Hive 预置图3 同款旧快照（无 schema、Nature/DeepSeek、旧日期）→ 不显示；自动重拉后 2 篇带真封面新文章 + `已更新 · 刚刚`。
- `v241-direction-empty-light/dark.png`：0 篇新鲜快照 → `共 0 篇 · 更新于 HH:mm` + 空态 + 刷新（无灰换一批）。
- `v241-direction-error-light/dark.png`：全源失败 → 标题一句 + 一行说明 + 重试（无三句重复）。

---

## 7. 未解决 / 需真机确认

1. **AI 真实计费调用未实测**：本机无 DeepSeek 官方 Key，没有真发 `/tools/search`、`/tools/fetch`；行为/费用确认/成本行/快照记录均用 fake runner 测。真机首刷请核对：确认弹层出现、选 AI 后 `api_requests`（≤6）与成本（≤¥0.03）、成本行数字；点「只用公开源（免费）」不应产生请求；无 Key 不弹层。
2. **真实源封面加载率**：feed 自带的 `imageUrl`（含 itunes:image/media:thumbnail/enclosure/正文首图，复用 `FeedParser.imageOf`）与无图补抓（og:image）依赖公网/站点策略；部分站点 403 或没有 og:image 时保持类型占位（不画假图）。真机以实际 403/慢网为准；失败有冷却不会反复拖慢。测试/渲染里的封面是本地照片 fixture，不是线上图。
3. **AI 选材质量**：质量闸/评分/限额/排序有单测；真实官方搜索结果质量需真机抽样（可能 0 篇/全是目录内站点，此时仍返回目录结果、成本照记）。`MaterialDiscovery` 官方 fetch 对部分站点可能拿不到正文 → 被 `rejectReason`/结构体检丢弃。
4. **旧快照的一次性代价**：升级后首次进每个方向频道会重新拉一轮公开源（免费）；若当时断网 → 错误态 + 重试（不显示旧垃圾）。v2.40 快照同样无 schema → 也会重拉一次（带出封面/新来源名）。
5. **补抓与保存竞态**：用户若在补抓完成前就点保存，入库用当时的 `imageUrl`（可能为空）；之后补抓成功会尽量按 URL 回写 `_mine` 里同 URL 且无封面的材料 `cover_url`（已入库 materialId 同步写）。**阅读器 hero 只显示已保存的 `cover_url`；W1 实际未做自动补抓**——若刚保存时补抓尚未完成导致 `cover_url` 为空，阅读器不会补图；待方向页补抓成功回写后，重新进入阅读器/「我的」才看到封面。
6. **`material_direction_pool.dart` 22.7KB / `material_channel.dart` 23.9KB / `material_channel_render_test.dart` ~25KB**：均为已跟踪文件（大小钩子只拦新增 A 文件）；新增文件全部 <20KB（ai 14.3KB / covers 8.1KB / 新测试 2.4–18.9KB / 本文件 <20KB）。如需全库 <20KB 需后续拆分（本轮未动跟踪文件结构）。
7. **未做**：AI 结果跨刷新持久化（AI 文章随刷新替换，快照只存当前批）；`换一批` 不触发 AI/新文章（需手动刷新）；AI 高级筛选/排除已有 URL 列表未传（靠去重/选池）；`material_channel_w1a_render_test.dart` 旧 W1a 历史测试仍过期（上轮已报，本轮未动）。
