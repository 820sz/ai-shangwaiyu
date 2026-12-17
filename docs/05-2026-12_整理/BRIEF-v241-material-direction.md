# BRIEF-v241-material-direction · W2 按方向找：旧快照失效 + 封面回归 + AI 全网选材（b4-input）

> 先读 `PLAN-v2.41-2026-12-17.md` §0/§2-W2 与本 brief；证据原图 `docs/ui-preview/emu/v240-feedback/03-direction-old-snapshot-no-covers.jpg`。
> 基线 v2.40.0+118（HEAD `2fbe0c5`）。用户 2026-12-17 反馈：「按题材和按形式，为什么材料爬图又不见了？材料又没封面了？好的东西你为啥要改歪啊！」「AI 的搜索能力进一步增强，你提供的源只是其中之一；那么多材料途径又不可能穷尽；重要的是质量。」
> 你是 W2 owner；目标是在**保留 v2.40 已做好的**（文章级过滤、中文主标题、slop 清理、TTL/刷新/换一批/我的/隐藏）基础上，把旧快照污染、封面丢失、素材来源面窄三件事修到用户满意，并让 Lead 能在模拟机/真机上看到。

## 1 旧快照污染（P0，图3 根因高度确定）
- 图3 页头是 v2.40 新文案（`公开源：NPR、ScienceDaily、TechXplore 等`/`按方向找只看方向…`），卡片却是旧版 `《自然》新闻与评论` / `Nature News & Comment` / `DeepSeek 搜索 · N… · 12-09` / 7 篇 / 更新于 13:23。这就是 v2.39 的方向快照（12h TTL 内）被 v2.40 新卡片直接读出来；`material_channel.dart` 旧快照无 `titleCn`、无新来源名、无校验，所以旧垃圾原样出现。用户看起来就是「改歪了/没生效」。
- 要做：
  1. 方向快照加**结构版本**（e.g. `schema: 2`，或换 key 带版本；实现简单可靠就行）。读旧版本 → 视为无快照（丢弃旧 key/覆盖）；首次进方向页直接 `正在更新公开源…` 拉新，而不是显示旧垃圾。**不要**让旧快照被当成「0 篇空快照」阻止拉取；保存/隐藏账本/我的等其它数据不要误删。
  2. 读取/映射时再做一次**文章级合法性校验**：标题是栏目名/站点名/`Latest science news…`、来源名是 `DeepSeek 搜索…`、title 为空/占位、URL 非法/首页/栏目路径 → 丢弃；即使快照是损坏的或被手改也不会显示。保留旧测试/契约（但可更新期待）。
  3. 明确升级行为：从 v2.39 升上来，首次进方向页 1 次自动重拉；如果网络失败 → 错误态（可重试），而不是回退展示旧垃圾。若旧快照里只有部分坏条目，至少过滤掉；推荐按版本全部作废最简单。
  4. 测试：构造旧 v2.39 形状快照（`Nature News & Comment` 等）预置 Hive → 打开方向页不显示它、自动拉新（注入 fake pool）显示新条目；刷新/旧版本 key 清理；不影响 need 的旧快照/我的保存。
- 注意：这轮模拟机是全新数据；你要用 widget 测试/真实渲染证明「旧快照场景」，最终模拟机截图 Lead 会用新版流程拍「正常新快照有封面」。

## 2 封面回归（P0，图3 第二问题）
- 现状（v2.40 代码）：`MaterialDirectionArticleCard` 只有 48×48 `_LeadingThumb`（有 `imageUrl` 才显示），feed `imageUrl` 到 snapshot 的链路虽有字段，但旧快照没有；且 48px 太小、用户感知就是「封面没了」。用户明确认为「材料爬图」是好的能力，不能退化成绿图标 / 信息小白卡。
- 要做：
  1. **视觉**：方向结果卡（按题材/按形式/按场景发现页）恢复醒目的真封面图——参考原来材料卡的封面权重，至少是明显的大缩略图（如 88–112px 方图/16:10 顶图，按 Rf 设计，浅/深都好看），卡内标题/来源/日期仍清晰、不拥挤；无图时保留漂亮占位但不画假图；不能把标题压成一行/丢中文主标题。卡片样式可更新但要 Keep v2.40 的「中文主标题+英文副题+来源+日期+开始读/书签/⋯」；新增封面不能导致 slop 小字。
  2. **数据链路**：feed item 的 `imageUrl`（RSS media:content/media:thumbnail/enclosure/itunes:image/og:image）从 `material_direction_*` → `DirectionArticle` → `MaterialDirectionPool` 选池 → `_ChannelItem.imageUrl`（及「我的」`coverUrl`）→ 快照 JSON → 读出 → card 全链路保留；确认当前哪一段丢/没映射，补测试（含快照往返）。
  3. **无图补抓 & 缓存**：feed 没给图时，后台按 `og:image`/正文图抓（复用 `material_cover_backfill.dart` / `MaterialArt` / `OriginalSearch` 已有能力；可新 helper）；选择池时可以优先有图/可补图候选，但不要为了封面牺牲质量/时效。下载可走 `Image.network` 或已有本地缓存；注意 `usableMaterialCoverUrl` 过滤 tracker/坏图；抓图不是首屏阻塞，失败一次冷却/不循环。封面图 403 时尝试解 brightspot 等已有方案；没图就占位。
  4. **落库**：用户点开始读/保存到我的时，`materials.cover_url` 要写入该图（现在 `_rememberCover`/`Doc.coverUrl` 有路径；确认方向新链路补上）；所以 Lead 的 W1 阅读器「标题→插图→正文」能显示同一张图。和 Lead 对齐接口（`w1` 会读 `materials.cover_url`；本 brief 不改 reader）。
  5. 测试/渲染：至少更新 `material_channel_render_test.dart` 8 张实图（浅/深，带真实图片 URL/假图）覆盖有图卡片、无图占位、快照旧→新；封面链路单测；「我的」也显示 cover。渲染源用 fake 但图可用真/本地 fixture（生产组件）；别用 Ahem。最终模拟机实截由 Lead 配合。

## 3 AI 全网选材 / 质量优先（P1）
用户原话：「ai的搜索能力进一步增强，你提供的源只是其中之一明白吗？那么多材料途径你又不可能穷尽完，重要的是质量。」v2.40 我们过度把「按方向找 = 10 个公开源」当答案；需要升级为**公开源基线 + AI 全网发现**，且质量优先。
- 目标行为：
  - **目录源是基础供给侧**（保留已实测可达的 NPR/ScienceDaily/Phys.org/TechXplore/Smithsonian/Ars/The Verge/WIRED/Fast Company/Gutenberg + arXiv + 真题搜索；它们快/免费/稳定）。
  - **AI 全网选材是增量**：按当前方向 + 已选子分类，用已有官方搜索能力（`DeepSeekSearchClient`/`DeepSeekApiService`/`MaterialDiscovery`/`OriginalSearch` 里现成的搜索/查询规划/抓取，不要重造；先读代码选最合适接口）生成质量导向查询，发现**目录之外的任意公开网页**好文章（深度报道、分析、解释性长文、优质博客/杂志/期刊等；不是只看域名白名单）。至少支持 topic/form/scene；真题子分类保持现逻辑（官方搜索只收真题页 ≤8）。
  - **候选进入结果前过质量关**：文章级过滤（不是栏目/首页/标签页/促销/非英文……）、真实正文抓取 + 体检（与 W1 的 `material_content_review.dart` 对齐；Lead 会提供接口，若尚未就绪先用现有 `ContentQuality` + 结构统计，随后接入）、去重（URL/标题归一）、按质量排序/挑选（相关性、正文完整可读、信息密度/长度、新鲜度、来源、是否重复、有无封面；而不是只按时间）。不要为了凑数塞烂文章；少而好可接受。
  - **来源显示**：来源名用站点名（如 `NPR`、`The Atlantic`、`MIT Technology Review`；从 URL/domain/site name 清洗），不要显示 `DeepSeek 搜索` 内部标签；不要新增「来自 10 个公开源」这类把范围说死的文案/数字；页头副标可改为更泛的表达（如「按发布时间与质量排序」/不写数字；避免 slop/夸大）。「公开源：NPR、…等」来源行如果保留也别让用户以为只有这些；可以去掉该行或改为「公开源 + AI 全网选材」？要谨慎、简洁，避免技术词。你能决定最佳文案，原则是用户不关心工程来源，只关心文章质量。
  - **成本/体验**：官方搜索会产生费用。设计必须明确：方向页原为免费；若刷新/换一批触发 AI 搜索，要有清晰、轻量、不烦人的费用确认（首次/每次？用已有 cost 预估/确认组件；不要静默计费），支持「只用免费源」/未配 Key 自动只拉目录源；结果缓存/TTL 沿用；`换一批`优先池内；刷新时 AI 搜索是否跑、跑几条 query 要可控并测试。别让用户点进方向页就自动扣一轮未知费用（或若自动跑，要与现有付费确认一致并明示金额/用途）。请先读现有 `_refreshDirection`/`MaterialDiscovery` 的费用机制，给出你的方案并在开工消息里说一句（Lead 同意即可）。
  - **结果说明**：不要增加长篇说明/过程灰字；保留必要的加载/失败/花费一行（简短）。如有 AI 发现的新来源，来源名就是站点名。
- 数据/可测：
  - 新增/扩展服务（建议 `material_direction_ai.dart` 或复用 `MaterialDiscovery` 的输出适配）；所有网络可注入 fake；测试：目录外候选被 AI 搜索发现→过质量→进入池；低质量/栏目/重复被拒；有/无 Key 两种路径；付费确认只触发一次且不静默；结果按质量/时间合理排序；每源不过度集中；标题中文化走现有 `MaterialTitleTranslation`；封面落 `imageUrl`；`换一批`/刷新/TTL 行为不回退。
  - 真实网络：本机/模拟机无 DeepSeek Key，AI 搜索不能真发计费；用现有官方搜索的真实响应结构做 fixture/注入测试。要在 `MATERIAL-DIRECTION-v241.md` 写明「目录源 + AI 选材」运作方式、质量门、成本确认、无 Key 降级，以及本机没真发计费调用（交给真机用户确认）。
- 旧 `MATERIAL-DIRECTION-v240.md` 无需重写；新增简短 v241 文档即可（<20KB）。

## 4 约束 / 写域 / 交付
- 允许改：`lib/services/material_direction_*.dart`、`material_title_translation.dart`、`material_channel_screen.dart`、`lib/screens/input/widgets/material_direction_card.dart`、`lib/services/material_channel.dart`、`material_cover_backfill.dart`、`material_discovery.dart`/`original_search.dart`/`deepseek_search.dart` 中与方向选材相关部分、相关 tests/renders/plan docs。**不要动** `find_material_screen.dart`/`need_search_screen.dart`/`material_result_list.dart`（b2）、`material_reader_screen.dart`/`reader_*`（Lead）、`listening/**`、`voice/**`、`free_write`。共享 `lib/widgets/rf/**`/`lib/config/**` 不要改，如需先 Lead。
- 保留 `need` 旧搜索链路、按方向 TTL/隐藏/我的/保存/付费确认已有正确行为；改动要跑相关旧测试（`material_channel_*`, `v240_material_direction_*`, `material_hub*` 等）并更新契约测试。
- 新文件 <20KB；所有 flutter 过 `tool/lockrun.sh`；不 commit。Lead 负责最终测试/构建/发布/模拟机实截。你完成后给 Lead 一份简短回报：根因/改了什么/测试结果/渲染图/未做/真机确认点。
- 工作顺序建议：① 先写旧快照失效+封面链路（用户最直接痛点）→ 测试/渲染；② AI 搜索方案调研 + 实现 + 测试；③ 统一渲染 + 文档。若时间/依赖冲突，先通知 Lead。
