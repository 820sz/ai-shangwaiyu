# MATERIAL-DIRECTION-v240-SOURCES · 源清单 / 可达性 / 验收复现 / 未解决

> 主文档：`MATERIAL-DIRECTION-v240.md`（四问 + 标准 + 前端 + slop + 保证）。
> 本文件记：源 id/URL 映射、2026-12-16 本机可达性实测、验收命令与结果、未解决/风险详版。

---

## A. 可达性实测（2026-12-16，本机 `curl --compressed`，约 14:30–14:50）

**保留（200、结构可解析、文章级、带 pubDate 或可接受）**
- NPR topic feed（10）：`1001` news、`1004` world、`1006` business、`1007` science、`1008` culture、`1013` education、`1014` politics、`1017` economy、`1018` finance、`1019` technology；12–16KB、约 2–3s。
- ScienceDaily（5）：top / health / mind / earth / computers；约 44KB。
- Phys.org / TechXplore（4）：`phys_tech`（techxplore.com）、`phys_earth`、`phys_space`、`phys_bio`；约 32KB。
- Smithsonian（5）：science / arts / travel / history / innovation；约 5–22KB。
- Ars Technica（`ars`）74KB；The Verge（`verge`，Atom）38KB；WIRED（`wired`）42KB；Fast Company（`fastco`）180KB。
- arXiv API（`export.arxiv.org/api/query`，`cat:cs.CL` / `cat:cs.AI`，`sortBy=submittedDate`）：10 条约 2.1s；12s 超时；控制 `max_results=30`。
- Project Gutenberg 站内检索（`searchGutenberg`，4 个查询/书单）：约 20KB、1.7s；HTML 结构 `<li class="booklink">` + `<span class="title">`；返回无发布时间 → 不编日期。

**剔除（实测不满足）**
| 源 | 现象 | 处理 |
|---|---|---|
| NASA `https://www.nasa.gov/feed/` | 多次重试仍 429 | 不收 |
| NPR Life Kit `510338/podcast.xml` | >0.5MB，12s 拉不完；`510338/rss.xml` 只有频道头、0 条目 | 不收 |
| arXiv RSS `https://rss.arxiv.org/...` | 428KB、18.7s；条目字段不稳定 | 改 API |
| Gutenberg `today.rss` | 553B、0 条目 | 不用 |

**抽样（真实源返回）**
- NPR：`Science has debunked the so-called 'curse of the drummer'` 等文章级标题；ScienceDaily：`A scorpion the size of a coffee table roamed Earth before trees existed`；Phys/TechXplore：`Safeguarding journalism requires critical AI literacy`；Smithsonian：`Discover the Wonders of Norway`；Ars：`FDA approves unproven blood test for multiple cancers; experts wary`；Verge：`Sky blue is the future of LG’s RGB LED TVs`；WIRED 前 15 条为 `Vimeo Promo Codes…` / `Gift Ideas…` / `Best Wireless Earbuds I'd Buy…`（→ 原始 30 + 促销过滤）；FastCo 有 `jobs/hiring` 类稿（过滤兜底）；arXiv API 标题/链接/`<published>` 可解析；Gutenberg 返回 `/ebooks/35` 等。
- 实测也曾出现：Verge/FastCo 首次 timeout、重试 0.46s/3.6s 成功 → 单源超时 6–7s、失败只记 `未连上的源` 不阻塞其余。

---

## B. 源目录（`lib/services/material_direction_catalog.dart`，34 条）

字段：`id` / 展示名 `label` / 类型 `kind` / 抓取器 `fetcher`（feed / arxiv / gutenberg）/ 地址或查询 / 超时秒。

| id | 展示名 | 类型 | 抓取 | 地址 / 查询 | 超时 |
|---|---|---|---|---|---|
| npr_news | NPR | news | feed | npr.org/1001/rss.xml | 6 |
| npr_world | NPR | news | feed | 1004 | 6 |
| npr_business | NPR | news | feed | 1006 | 6 |
| npr_science | NPR | news | feed | 1007 | 6 |
| npr_culture | NPR | news | feed | 1008 | 6 |
| npr_education | NPR | news | feed | 1013 | 6 |
| npr_politics | NPR | news | feed | 1014 | 6 |
| npr_economy | NPR | news | feed | 1017 | 6 |
| npr_finance | NPR | news | feed | 1018 | 6 |
| npr_tech | NPR | news | feed | 1019 | 6 |
| sd_top / sd_health / sd_mind / sd_earth / sd_computers | ScienceDaily | news | feed | sciencedaily.com/rss/… | 6 |
| phys_tech | TechXplore | news | feed | techxplore.com/rss-feed/… | 6 |
| phys_earth / phys_space / phys_bio | Phys.org | news | feed | phys.org/rss-feed/… | 6 |
| smith_science / smith_arts / smith_travel / smith_history / smith_innovation | Smithsonian | article | feed | smithsonianmag.com/rss/… | 6 |
| ars | Ars Technica | news | feed | arstechnica.com/feed/ | 6 |
| verge | The Verge | news | feed | theverge.com/rss/index.xml（Atom） | 6 |
| wired | WIRED | news | feed | wired.com/feed/rss | 6 |
| fastco | Fast Company | news | feed | fastcompany.com/rss | 6 |
| arxiv_cl / arxiv_ai | arXiv | paper | arxiv | `export.arxiv.org/api/query`，`cat:cs.CL` / `cat:cs.AI` | 12 |
| gutenberg_popular | Project Gutenberg | book | gutenberg | 热门书单（`allowPopular`） | 6 |
| gutenberg_textbook | Project Gutenberg | book | gutenberg | 查询 `english grammar` | 6 |
| gutenberg_language | Project Gutenberg | book | gutenberg | 查询 `english language` | 6 |
| gutenberg_travel | Project Gutenberg | book | gutenberg | 查询 `travel` | 6 |

> 具体 URL 见源码 `kDirectionSources`；`_excused` 注释记录了 NASA / Life Kit 的剔除原因。

**方向 → 源 id（`kDirectionPlans`，子分类前缀 `topic:` / `form:` / `scene:`）**
- `topic:sci_tech` = npr_science, npr_tech, sd_top, sd_computers, sd_earth, phys_tech, phys_earth, phys_space, ars, verge, wired（11）
- `topic:business` = npr_business, npr_politics, npr_economy, npr_news, fastco（5）
- `topic:health` = sd_health, sd_mind, npr_finance, npr_news, smith_science（5）
- `topic:culture` = npr_culture, smith_arts, smith_history（3）
- `topic:travel` = smith_travel, gutenberg_travel（2）
- `topic:language` = npr_education, gutenberg_language（2）
- `form:textbook` = gutenberg_popular, gutenberg_textbook；`form:book` = gutenberg（热门/教材/语言/旅行）；`form:news` = 24 个文章 feed（NPR/SD/Phys/TechXplore/Smithsonian/Ars/Verge/WIRED/FastCo）；`form:paper` = arxiv_cl, arxiv_ai, phys_earth/space/bio, sd_top/earth/computers, smith_science, …（论文/研究向）；`form:fragment`/`form:other` = 文章 feed 子集
- `form:cet4` = 官方搜索（CET-4 真题类词）；`form:cet6` = 官方搜索（CET-6）；`form:exam` = 官方搜索（四六级/考研/雅思托福真题类词）
- `scene:exam` = 官方搜索；`scene:travel` = smith_travel, gutenberg_travel；`scene:daily` = npr_news, npr_finance, sd_top, sd_health, sd_mind；`scene:productivity` = npr_business, npr_economy, npr_tech, fastco, wired

**聚合口径**：整个方向 = 所有 feed 子分类的**并集**；真题子分类**不会**在"整个方向"自动搜（只在你选中真题子分类 / 场景应试时搜）；选中的子分类里同时含 feed 与真题 → 两者并存（各自限额）。

**来源名（10 个，按题材·整个方向）**：NPR、ScienceDaily、TechXplore、Phys.org、Ars Technica、The Verge、WIRED、Smithsonian、Fast Company、Project Gutenberg。真题候选来源名：`教育考试`（`humanDirectionSourceLabel` 用 `DeepSeek 搜索 · ` 前缀洗掉，不暴露内部标签）。`score`：NPR 10 feed / SD 5 / Smithsonian 5 / Phys 3 / TechXplore 1 / Ars 1 / Verge 1 / WIRED 1 / FastCo 1 / Gutenberg 4 / arXiv 2；按题材·整个方向 feed 源并集 27 个（10 来源名）。

---

## C. 快照 / 缓存 / 落库

| 项 | 位置 | 说明 |
|---|---|---|
| 方向快照 | Hive `material_channel_<channelId>`（`MaterialChannelStore`） | 契约 10 键：v2.39 9 键 + `titleCn`；存**全池**（含被隐藏条目），TTL 12h；上限 120；`apiRequests=0/costCny=0/queriesUsed=[]`（方向页不花钱） |
| 标题译名缓存 | Hive `material_title_translation_cache` | `{entries:{归一标题:{cn,at}}, failed:{归一标题:atMs}, saved_at}`；成功 30 天、失败 6h、上限 500/200、并发 in-flight 去重 |
| 隐藏账本 | `MaterialHideLedger`（沿用） | URL 归一键；`恢复已隐藏` 清账本 + 重读快照 |
| 收藏 / 我的 | `MaterialChannelStore` 保存关系 + `MaterialLibrary` | 方向级 `topic:all`/`form:all`/`scene:all`；兼容旧组合键 |
| 材料标题 | `materials.title`（英文原题）/ `materials.title_cn`（中文译名） | `开始读`/收藏入库后 `DatabaseService.setMaterialTitleCn`；书架/我的/阅读器沿用 `title_cn` |
| 正文 | `MaterialLibrary.ingestText`（普通源）/ `ingestDoc`（Gutenberg/arXiv） | 先 `stripLeadingBoilerplate` + `ContentQuality.rejectReason`；Gutenberg/arXiv 走专属抓取器（保留分块/封面） |

---

## D. 验收复现（2026-12-16，串行，全部 `tool/lockrun.sh`）

```bash
cd /d/readflow

# 静态检查：0 error / 0 warning（info 不计）
timeout 600 tool/lockrun.sh analyze --no-pub lib

# 数据层（5 文件，56 条）
timeout 900 tool/lockrun.sh test \
  test/v240_material_direction_quality_test.dart \
  test/v240_material_direction_text_test.dart \
  test/v240_material_direction_select_test.dart \
  test/v240_material_direction_pool_test.dart \
  test/v240_material_title_translation_test.dart \
  --no-pub --timeout 180s -j 1
# → 19 + 5 + 10 + 10 + 12 = 56 passed

# 旧 channel 行为（9 文件，15 条）+ 新行为（4 文件，4 条）+ quality 19
# 一次串行跑：38 passed（2026-12-16 16:4x 复跑）
timeout 300 tool/lockrun.sh test \
  test/material_channel_paging_test.dart test/material_channel_swap_test.dart \
  test/material_channel_swap_empty_test.dart test/material_channel_hide_test.dart \
  test/material_channel_auto_refresh_test.dart test/material_channel_auto_failure_test.dart \
  test/material_channel_fresh_snapshot_test.dart test/material_channel_pull_refresh_test.dart \
  test/material_channel_auto_switch_test.dart \
  test/v240_material_direction_quality_test.dart \
  test/v240_material_direction_translate_test.dart \
  test/v240_material_direction_open_save_test.dart \
  test/v240_material_direction_exam_test.dart \
  test/v240_material_direction_need_test.dart \
  --no-pub --timeout 200s -j 1

# 新行为（4 文件，各 1 条；已并入上面的 38 条，可单跑）
timeout 900 tool/lockrun.sh test \
  test/v240_material_direction_translate_test.dart \
  test/v240_material_direction_open_save_test.dart \
  test/v240_material_direction_exam_test.dart \
  test/v240_material_direction_need_test.dart \
  --no-pub --timeout 200s -j 1

# 快照契约（38 条；已跟踪文件，单独跑过全绿）
timeout 900 tool/lockrun.sh test test/material_channel_test.dart --no-pub --timeout 180s

# 真实渲染（8 张；建议单用例定位，避免残留进程占锁）
timeout 240 tool/lockrun.sh test test/material_channel_render_test.dart --no-pub --timeout 90s --plain-name '发现'
timeout 240 tool/lockrun.sh test test/material_channel_render_test.dart --no-pub --timeout 90s --plain-name '我的'
timeout 240 tool/lockrun.sh test test/material_channel_render_test.dart --no-pub --timeout 90s --plain-name '空态'
timeout 240 tool/lockrun.sh test test/material_channel_render_test.dart --no-pub --timeout 90s --plain-name '错误态'

# 方案预览（6 张）
timeout 300 tool/lockrun.sh test test/v240_material_direction_preview_test.dart --no-pub --timeout 120s
```

**结果**（2026-12-16 收尾复跑）：`analyze` 0 error/0 warning（17→19 条均为既有/风格 info：2 条 `unnecessary_brace_in_string_interps` + 2 条 `prefer_initializing_formals` + 既有）；数据层 **56 条**全绿（quality 19 / text 5 / select 10 / pool 10 / translation 12）；`material_channel_test` **38 条**全绿；旧 channel 行为 9 文件 **15 条** + 新行为 **4 条** + quality 19 一次串行 **38 passed** 全绿；旧 channel 10 文件 Lead 复跑全绿；`material_channel_render_test` 4 用例 **7s 全绿**出 8 张（已 `read_image`：发现/我的/空态/错误态 × 浅深；error 收成标题+一行+重试；empty 去掉灰换一批）；预览 6 张已重出（`All tests passed`）。
- 真实渲染 `material_channel_render_test` 收尾注意：页面自动拉源/写快照是 fire-and-forget，测试里已把空态改为"0 篇新鲜快照"（不在测试中写 Hive），并在 `tearDown` 对 `DatabaseService.resetForTest()` / `Hive.close()` 加 2s 超时 + 吞错；若整套跑仍偶发挂住，按上面 `--plain-name` 单用例跑（每条 ~2–6s），**不要**让它长时间占锁。
- 出图：`docs/ui-preview/real/v240-direction-{discover,mine,empty,error}-{light,dark}.png`（393×852@2x）；`docs/ui-preview/plan/v240-direction-{discover,mine}-{light,dark}.png` + `v240-direction-discover-bottom-{light,dark}.png`。

**改了/删了哪些旧测试**
- 重写（按新语义保留行为）：`material_channel_paging_test.dart`（换一批=下一批 10+2、无底部分页、滚动收起）、`swap_test`（换一批不联网 / 刷新真拉源）、`swap_empty_test`（池 1 批提示已看完+刷新）、`hide_test`（更多→不感兴趣→重进不复现→恢复）、`auto_refresh_test`（过期→旧卡+更新中→新文章+已更新+快照 titleCn+只试一次）、`auto_failure_test`（保留旧+更新失败·重试+只试一次）、`fresh_snapshot_test`（新鲜不联网+重进中文主标题/日期在）、`pull_refresh_test`（空下拉直接拉/免费；已有下拉失败保留旧）、`auto_switch_test`（自动更新中改子分类→旧结果丢弃）、`material_channel_render_test.dart`（v2.39 4 张 → v2.40 8 张，旧 `v239-material-channel-*` 图保留在盘上不再重出）、`material_channel_test.dart`（快照 9→10 键 + titleCn 往返/容错，`cand()` 加 titleCn）。
- 新增：`channel_hide_harness.dart` 注入 `debugDirectionPool`/`debugTitleTranslation`/`debugFetchContent`/`debugReaderBuilder` + `fakeDirectionPool`/`fakeTitleTranslation`，等待信号从 `全部` 改为 `发现`（兼容 need 无胶囊）；`v240_material_direction_*` 纯测/行为测。
- 未保留的旧断言（按新语义删除）：旧「换一批 = 重新搜索并替换候选 + 排除已见 URL」在方向页改为池内翻页（该语义仍在 `need` 方向测试 `v240_material_direction_need_test` 里验证）；旧「方向页出现 `DeepSeek 搜索`/覆盖率/B2/三颗按钮/平铺不感兴趣」→ 改为断言**不出现**；旧「过期自动更新用 `debugSwapDiscover` 挂起」→ 改 fake pool；旧「方向页底部页码/继续找更多」→ 删除（只留顶部换一批）。

---

## E. 未解决 / 风险（详版）

1. **真机联网端到端未跑**：源可达性/解析以 12-16 本机 `curl` 探测为准（34 条目录：27 个 feed + arXiv 2 + Gutenberg 4 + 真题接口）；App 内真实首启拉取受手机网络/代理影响；单源失败会如实显示并保留旧结果；某源改版/限流需真机观察一次并可能调目录。
2. **标题翻译依赖用户 DeepSeek key**：未配置不报错、保持英文主标题（不重复）；缓存/冷却/批量/坏译文拒收有单测+行为测试；真实模型译文质量未在真机抽样（`isUsableChineseTitle` 只挡明显坏译文）。
3. **真题搜索仍依赖官方搜索与 key**：无 key/搜索失败 → 如实提示 `真题源有限，建议在「找材料」按考试搜索`；候选质量仍受官方结果影响（已做真题信号 + 文章页过滤 + 来源名清洗）。
4. **「换一批」只在池内翻（≤24 篇）**：新文章需刷新；池小（如旅行 2 源）可能只有 1 批 → 提示已看完/刷新。
5. **旧 v2.39 方向快照**：无 `titleCn` 键 → 进页先英文、异步补译；去重/隐藏/收藏/我的仍可用。
6. **封面**：仅真实 og:image/首图；取不到用类型图标，无假封面；测试/渲染注入"抓不到"。
7. **实际来源数**：按题材·整个方向 = 10 个来源名（预览稿曾写 11，已按真实映射改 10）；不同子分类来源数不同，页头由 `resolveDirectionSelection` 动态生成。
8. **真实渲染收尾**：`material_channel_render_test` 曾两次被 Lead kill（空态用例页面自动拉源+写快照的 fire-and-forget 让 tearDown 等不到；旧 `Hive.close()` 无超时）。已改：空态用 0 篇新鲜快照、tearDown 超时吞错；建议 `--plain-name` 单跑定位；若整套仍偶发挂，**以已出的 8 张实图 + 行为测试为准**，不阻塞交付。
9. **未 commit**：按约定不提交；`docs/ui-preview/real/INDEX.md` 由 Lead 维护，本文件未改它。
