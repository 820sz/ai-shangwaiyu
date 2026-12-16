# MATERIAL-DIRECTION-v240 · 「按方向找」重做：怎么运作 / 什么标准 / 什么前端 / 哪些灰字是 slop

> 版本：v2.40 W2（2026-12-16）｜范围：材料中心「按题材 / 按形式 / 按场景」三个方向
> 状态：已落生产 + 真实渲染 + 测试；**已随 v2.40.0 发布（2026-12-16）**。实图：`docs/ui-preview/real/v240-direction-{discover,mine,empty,error}-{light,dark}.png`；方案稿：`docs/ui-preview/plan/v240-direction-*`。
> 源清单 / 可达性 / 验收命令 / 未解决详版：见 **`MATERIAL-DIRECTION-v240-SOURCES.md`**。
> 一句话：**按方向找 = 沿着方向读公开源的新文章（feed 聚合）；按需求 = 原搜索链路不动。**

---

## 1. 旧机制为什么出 `Nature News & Comment` + 一堆灰字（用户 12-16 投诉）

旧「按方向找」不是"读方向"，而是**拿子分类关键词去搜网页**：`MaterialDiscovery` 把 `按题材 · 科学与技术` 变成 `"science technology news"` 这类词走官方搜索 + 公开源抓取。网页搜索结果里**栏目页、首页、标签页、站点简介和文章长得一样**，旧卡片又不做文章级判断，于是：

| 用户看到的 | 它其实是什么 | 为什么会出现 |
|---|---|---|
| 两张 `Nature News & Comment` | `nature.com` 的栏目页 | 关键词搜索命中的是栏目页；旧流水线只做正文抓取/打分，不判断"这是不是一篇文章" |
| 灰字 `# Latest science news, discoveries and analysis` | `nature.com` 的站点 tagline / 频道描述 | 搜索摘要或页面 description 被原样当 snippet 显示 |
| 灰字「DeepSeek 搜索」「覆盖率 93%」「B2」「权威度 3」 | 内部来源标签 / 打分字段 | 旧卡 `MaterialResultCard` 为"按需求搜索"设计的元信息被复用到方向页；这些不是文章属性 |
| 材料又少又迷惑 | 子分类聚合成一个关键词去搜；结果被栏目页/摘要占位 | 没有"源 → 最新文章"的稳定供给；没有来源均衡/子分类保底/日期排序 |
| 三颗大按钮 + 平铺「不感兴趣」 | 为"深读/保存/跳出"设计的搜索结果卡 | 与"浏览最近有什么可读"的场景不匹配，视觉噪音大 |

根因一句话：**用"搜索"回答"这个方向最近有什么值得读的"，输入（关键词）与输出（网页结果）都不是文章级、也不是按方向组织的。**

---

## 2. 新定位与标准（什么算"材料"、什么算"好"）

### 2.1 两条链路各司其职

| | 按方向找（topic / form / scene） | 按需求（need） |
|---|---|---|
| 回答的问题 | 这个方向**最近有什么值得读的** | **按我的情况**（难度/形式/目标/需求）找学习材料 |
| 数据来源 | **公开源最新文章**：NPR / ScienceDaily / Phys.org / TechXplore / Smithsonian / Ars Technica / The Verge / WIRED / Fast Company / arXiv / Project Gutenberg（RSS/Atom/API/站内检索） | 原搜索链路（官方搜索 + 公开源检索 + 正文抓取/打分）——**v2.39 行为完整保留** |
| 付费 | **不发起官方搜索**（真题子分类除外）；刷新/换一批免费 | 会调官方搜索，保留付费确认与成本行 |
| 卡片 | 中文译名主标题 + 英文原题副题 + 来源 + 日期 + 开始读/收藏/更多 | 旧 `MaterialResultCard`（开始读/保存到我的/打开原文） |
| 排序 | 发布时间新→旧 | 相关性/难度匹配 |

### 2.2 选源标准（摘要；实测明细见 SOURCES）

- **实测可达、结构可解析、文章级、带 pubDate** 才进目录：NPR 10 个 topic feed、ScienceDaily 5、Phys.org/TechXplore 4、Smithsonian 5、Ars、The Verge（Atom）、WIRED、Fast Company、arXiv API（cs.CL/cs.AI）、Project Gutenberg 站内检索。
- **实测剔除**：NASA feed（持续 429）、NPR Life Kit（podcast >0.5MB 拉不完 / rss 无条目）、arXiv RSS（428KB/18.7s → 改 API + 12s 超时）。
- **促销/导购源**：WIRED 前 15 条是优惠码/礼物导购 → 原始取 30 条 + 促销过滤；Fast Company 偶发招聘稿同套过滤。
- **Gutenberg 无发布时间**：允许 `publishedAt == null`，排序放最后，**不编日期**；卡片不显示日期（不留空占位）。

### 2.3 文章级标准（`material_direction_quality.dart` / `material_direction_text.dart`）

1. **标题**：去标签/实体/开头 `#`/`(arXiv:…)`/`[cs.XX]`/站点后缀；≥8 字符；不是栏目/站点名/频道描述（`Nature News & Comment`、`NPR News`、`ScienceDaily`、`Smithsonian Magazine`、`The Verge`、`Latest science news, discoveries and analysis`、`Home`…）；不是促销/优惠码/导购/订阅（`Promo Codes`、`% off`、`Best … I'd Buy`、`Gift Ideas`、`newsletter`…）；不是公告/商品/下载页；非英文拒收（真题中文原题允许）。
2. **URL**：必须是文章路径；首页、`/sections/…` 栏目根、`/tags/…`、`/author/…`、`/search`、RSS/feed、`/category/…` 都拒；`arXiv /abs/<id>`、`gutenberg /ebooks/<id>` 放行。
3. **真题（cet4/cet6/exam/scene:exam）**：必须带真题信号（CET-4/6、四级/六级、真题/考试卷…）+ 文章页 URL；只收真题文章页（栏目页、下载/网盘聚合页、商品页拒收）；每批最多 8 条；来源名洗成人话（`DeepSeek 搜索 · 教育考试` → `教育考试`）。
4. **去重**：URL 归一（去 `utm_*`/尾斜杠/大小写）+ 标题归一（跨源同题只留先出现的）。
5. **数量与均衡（选池 `selectDirectionArticles`）**：
   - 每批最多 24 篇（`kDirectionMaxItems`），页面一次展示 10 篇为一批；
   - 单子分类：每源最多 `ceil(24/源数)`（如 11 源 → 3），每来源名最多 `ceil(24/来源名数)`（如 7 → 4）；NPR 多 feed 不刷屏；
   - 整个方向：每源最多 1、每来源名最多 3；**每个子分类先保底 2 篇**（偏旧的旅行/语言也进池），再按时间填满；
   - 真题另算（≤8），不占 feed 配额；
   - 最终统一按发布时间新→旧（无日期最后，稳定排序）。
6. **中文主标题 + 英文原题副题**：`title` 恒为英文原题（快照/DB `title`）；`titleCn` = 中文译名（快照第 10 键 + DB `materials.title_cn`）。译名异步补（`MaterialTitleTranslation`）：每批 ≤20、Hive 缓存成功 30 天 / 失败冷却 6h / 上限 500 条、并发 in-flight 去重、坏译文（与英文相同/无汉字/太短）拒收且不写成功缓存。**没译出时先显示英文主标题，绝不显示 `英文(英文)` 重复**；已有中文（真题）不再翻译。

### 2.4 正文标准（打开「开始读」时）

Gutenberg → `fetchDocument('gutenberg')` 全文；arXiv → `fetchDocument('arxiv')`；其它 → `fetchAnyUrl` → `stripLeadingBoilerplate`（删开头 ≤6 行导航/元信息/重复标题/`Published:`/图片说明/分享行；遇到长段或带句末标点的首句即停，不误删正文）→ `ContentQuality.rejectReason`；失败再退官方 Fetch（同样清理）。抓不到正文给一句可读原因，不把导航页当正文；全部失败保留旧结果。

---

## 3. 怎么运作（数据流 / 状态机 / 前端）

### 3.1 数据流

```
方向 + 已选子分类
  → resolveDirectionSelection（material_direction_catalog）：feed 源并集 + 真题子分类 + 搜索词
  → MaterialDirectionPool.load：每源一次（并行，单源 6–12s 超时）
       fetchDirectionFeed：feed GET+FeedParser / arXiv API / Gutenberg 站内检索
       articleFromFeedItem：清洗标题、文章级过滤、URL 校验、发布时间解析
       （真题子分类）MaterialDiscovery.discover → examArticleFromCandidate → 只留真题文章页
  → dedupeDirectionArticles → selectDirectionArticles（配额/保底/时间排序）
  → 首页 10 条/批 → MaterialDirectionArticleCard
  → 异步 _ensureDirectionTranslations → setState 换中文主标题 → 写回快照
```

### 3.2 进频道 / 刷新状态机

| 状态 | 触发 | 界面 |
|---|---|---|
| 快照新鲜（< 12h） | 进频道 | 直接显示旧结果，**不联网**；缺 `titleCn` 的条目走缓存/批量补译（不阻塞首帧） |
| 快照过期 | 进频道（每频道本页只自动尝试 1 次） | 旧卡先显示 + `已过期（N 小时前）· 正在更新公开源…` → 拉到后替换 + `已更新 · 刚刚`；失败保留旧 + `更新失败，先看上次结果（N 小时前）· 重试` |
| 无快照（首次/换子分类） | 进频道 | 首帧直接拉公开源（免费）；`正在更新公开源…` 过程行 |
| 部分源失败 | 拉取完成 | 结果照出 + 状态行 `M 个源未连上（NPR）· 重试`（整行可点重试），不另起灰字 |
| 全部源失败 + 无旧结果 | 拉取完成 | 错误态：标题 `公开源这次都没连上` + 一行 `可能网络不通；稍后重试或下拉刷新。文章都还在源站，没有丢。` + `重试`；不写空快照（下次再试） |
| 源通但 0 篇 + 无旧结果 | 拉取完成 | `共 0 篇 · 更新于 HH:mm` + 空态 `这次没有找到新文章` + `刷新`（0 篇不显示灰掉的换一批）；写空快照（12h 内不重复拉） |
| 换一批 | 点顶部「换一批」 | 池内下一批 10 条（替换当前批；**不联网**）；最后一页提示 `已看完 N 篇，点刷新看新文章` |
| 刷新 | 右上图标 / 下拉 | 重新拉公开源（免费、**无付费确认**）；替换池并回到第 1 批 |
| 改子分类（含自动更新中） | 点胶囊 | 不锁；`_searchEpoch` 丢弃旧频道在途结果（旧 feed 回来不污染新频道） |
| 隐藏 / 恢复 | 更多 → 不感兴趣；顶部「恢复已隐藏（N 条）」 | URL 账本；当前列表立刻移除；重进不复现；恢复清账本 + 重读快照（快照存全池，能找回） |
| 我的 | 收藏图标 / 切 Tab | 中文主标题 + 英文原题 + 进度 + 最近更新；只有 1 页时**不显示**分页条 |

### 3.3 前端（`MaterialDirectionArticleCard` / `MaterialDirectionMetaCard` / `MaterialDirectionUpdatingCard`）

- **卡片只有**：类型小图标/真封面缩略图（无假图）+ 中文译名主标题（17 w700，2 行）+ 英文原题副题（12.5 inkSoft，2 行）+ 来源名 + 发布时间（今天/昨天/N 天前/MM-DD，强调色）；动作 = 主按钮「开始读」+ 书签图标（tooltip `保存到我的`/`已在我的`）+「⋯」溢出菜单（`打开原文` / `不感兴趣`）。抓不到正文时给一句原因（非常驻）。
- **元信息卡最多两行**：行 1 `共 11 篇 · 第 1/2 批 · 更新于 16:22`；行 2 状态（更新中/已更新/失败/`1 个源未连上（NPR）· 重试`，整行可点）；动作 `换一批` + 有隐藏时 `恢复已隐藏（N 条）`；0 篇时不显示换一批。
- **页头**：标题 `按题材 · 整个方向` / `按题材 · 科学与技术`；副标题 `来自 10 个公开源 · 按发布时间排序`；范围胶囊下方一行 `公开源：NPR、ScienceDaily、TechXplore 等`（不重复数字/排序）+ 定位说明 `按方向找只看方向，不按你的需求；按需找去「找材料」`；来源名/排序文案全文各出现一次。
- **只留一套翻批**：顶部「换一批」；删掉底部分页条/`继续找更多`/`还有 N 页`。我的页多页才显示分页条。
- 保留：分段 Tab（发现/我的）、子分类胶囊、滚动收起后的迷你玻璃条、Rf 玻璃语言、暗色模式。

---

## 4. 灰字 slop 清单（旧 → 新）

| # | 旧界面（v2.39 / 搜索链路混入方向页） | 判定 | 新界面（v2.40 方向页） |
|---|---|---|---|
| 1 | 卡片标题 `Nature News & Comment`、`# Latest science news, discoveries and analysis` | **slop（栏目页/站点简介）** | 映射层直接拒收，永不上卡 |
| 2 | 卡片 snippet 摘要（含站点简介、搜索摘要） | slop（非文章内容） | 删除；卡片只有译名+原题+来源+日期 |
| 3 | `覆盖率 93%` / `B2` / `权威度 3` / 估算难度 | slop（打分字段伪装成文章属性） | 方向卡删除；按需求链路保留（那有官方检索依据） |
| 4 | `DeepSeek 搜索` / `DeepSeek 搜索 · 教育技术` | slop（内部来源标签） | 洗成来源名（`NPR`、`ScienceDaily`、`教育考试`…） |
| 5 | 三颗大按钮 `开始读` / `保存到我的` / `打开原文` | 视觉噪音 | `开始读` 唯一 primary + 书签图标 + ⋯ 菜单（打开原文） |
| 6 | 平铺一行 `不感兴趣` | 视觉噪音 | 收进 ⋯ 菜单 |
| 7 | 搜索过程行/关键词/成本/`官方搜索 N 次 · 约 0.015 元` | slop（方向页没搜索） | 无；只有一句更新状态/更新中行 |
| 8 | 底部分页 `上一页/第 1/2 页/下一页` + `继续找更多` + `还有 N 页` 与顶部 `换一批` 并存 | 重复/迷惑（Lead 复核） | 只留顶部 `换一批`（= 下一批；池完提示刷新）；我的单页隐藏分页 |
| 9 | 页头 `来自 NPR、ScienceDaily、Phys.org、Te…` 截断 + 下方再写一遍 `…等 11 个公开源 · 按发布时间排序` | 重复 + 截断 | 页头短版 `来自 10 个公开源 · 按发布时间排序`；下方 `公开源：NPR、ScienceDaily、TechXplore 等`（无数字/无排序） |
| 10 | 元信息三行：`共 18 篇 · 更新于…` + `已更新：18 篇（1 个源未连上）` + `1 个源未连上（NPR）` | 重复 | 两行：`共 N 篇 · 第 x/y 批 · 更新于 HH:mm` + 状态行（失败/未连上/已更新/更新中） |
| 11 | 空态还摆一颗灰掉的 `换一批` | 多余控件 | 0 篇不显示换一批，只留空态里的 `刷新` |
| 12 | 错误态同一句说三遍：标题「公开源这次都没连上」+ 正文又「公开源这次都没连上（…），稍后重试或下拉刷新」+ 再一行「稍后重试或下拉刷新…」 | 重复 | 标题 `公开源这次都没连上`；正文一行 `可能网络不通；稍后重试或下拉刷新。文章都还在源站，没有丢。`；一个 `重试` |
| 13 | 抓不到正文时的导航页正文（`中文/Home/CAE in Media/Detail/Published:` 开头） | slop（脏正文） | `stripLeadingBoilerplate` 清掉；仍不合格给原因不入库 |

**允许保留的灰字（有信息量、不重复）**：来源行 `公开源：…`；定位说明；元信息摘要/状态/失败源；空/错误态一行解释；`开始读` 抓不到正文时的一句原因。

---

## 5. 怎么保证质量 / 定位不跑偏 / 需求不被丢

- **质量四道闸**：① 映射层（标题/URL/促销/栏目/英文/真题）② 选池（配额/保底/去重/时间排序）③ 打开正文（清开头残渣 + `rejectReason` + 官方 Fetch 兜底）④ 译名（`isUsableChineseTitle` + 缓存/冷却/上限/并发去重）。失败/空/部分失败都**如实说 + 保留旧结果**；不编日期、不画假封面、不假装更新。
- **定位不跑偏**：方向页头 `材料中心 · 按方向找` + 定位说明；方向页不发官方搜索（真题子分类除外，且只收真题文章页）；「按需求」入口/行为完全留给「找材料」；页头/来源行各说一次"来源与排序"，不堆说明。
- **需求不被丢**：`need` 走原 `MaterialDiscovery` + `MaterialResultCard` + 付费确认 + `继续找更多` + 自动更新（v2.39 原样）；`resolveDirectionSelection` 只在 topic/form/scene 用；方向页保留「我的」、收藏、隐藏/恢复、快照/TTL、换一批/刷新、分页（我的）；`开始读` 后中文主标题落 `title_cn`，书架/我的/阅读器都见中文主标题 + 英文副题。
- **可复现/可测**：feed、真题搜索、翻译、正文抓取、阅读器都留 `debug*` 注入；测试不连真网；真实渲染用 fake pool（不联网）出 8 张；真实源以本机 curl 实测为准（见 SOURCES）。

---

## 6. 来源映射（方向 → 来源名；id/URL 明细见 SOURCES）

| 方向 · 子分类 | 公开源（来源名） | 源数 |
|---|---|---|
| 题材 · 科学与技术 `sci_tech` | NPR、ScienceDaily、Phys.org、TechXplore、Ars Technica、The Verge、WIRED | 11 feed |
| 题材 · 商业与政治 `business` | NPR、Fast Company | 5 feed |
| 题材 · 健康与生活 `health` | ScienceDaily、NPR、Smithsonian | 5 feed |
| 题材 · 文化与艺术 `culture` | NPR、Smithsonian | 3 feed |
| 题材 · 旅行与体验 `travel` | Smithsonian、Project Gutenberg | 2 源 |
| 题材 · 语言与学习 `language` | NPR、Project Gutenberg | 2 源 |
| 形式 · 整个方向 | 全部文章 feed（24 src：NPR/SD/Phys/TechXplore/Smithsonian/Ars/Verge/WIRED/FastCo）+ Gutenberg（热门/教材）+ arXiv（cs.CL/cs.AI）；**不含**真题子分类（不自动搜） | — |
| 形式 · 四级/六级/全部真题、场景 · 应试 | **官方搜索**（真题词；只收真题文章页、≤8；来源名 `教育考试`） | 1 接口 |
| 场景 · 旅行 / 日常 / 效率 | 旅行=题材 travel 源；日常=NPR+ScienceDaily；效率=NPR（business/economy/tech）+ Fast Company + WIRED | 复用实测源 |

按题材·整个方向 = **10 个来源名**（NPR、ScienceDaily、TechXplore、Phys.org、Ars Technica、The Verge、WIRED、Smithsonian、Fast Company、Project Gutenberg）。

---

## 7. 验收摘要 / 改动清单 / 未解决

- **检查**：`tool/lockrun.sh analyze --no-pub lib` → **0 error / 0 warning**（19 条 info：15 条既有 + 本批新代码 4 条风格提示）。
- **测试**：数据层 5 文件 **56 条**（quality 19 / text 5 / select 10 / pool 10 / translation 12）+ 快照契约 `material_channel_test` **38 条** + 旧 channel 行为 9 文件 **15 条**（paging 7 含 5 纯函数 + swap/swap_empty/hide/auto_refresh/auto_failure/fresh/pull/auto_switch 各 1；Lead 复跑旧 channel 10 文件全绿）+ 新行为 4 文件 **4 条** + 真实渲染 4 用例（出 8 张，已 `read_image`）+ 预览 6 张；明细命令/结果见 **SOURCES §D**。
- **新增（生产）**：`lib/services/material_direction_{catalog,quality,text,fetcher,pool}.dart`、`material_title_translation.dart`；`lib/screens/input/widgets/material_direction_card.dart`。
- **修改（生产）**：`lib/screens/input/material_channel_screen.dart`（方向聚合/状态机/正文清理/译名落库/need 保留）、`lib/services/material_channel.dart`（快照契约 +`titleCn`）。
- **新增（测试/文档）**：`test/v240_material_direction_{quality,text,select,pool,title_translation,preview,preview_harness,translate,open_save,exam,need}_test.dart`；本文件 + `MATERIAL-DIRECTION-v240-SOURCES.md`。
- **重写/调整（测试）**：`test/channel_hide_harness.dart`（pool/translation/fetch/reader 注入 + fake 构造器）、`material_channel_paging_test.dart`、`swap_test`、`swap_empty_test`、`hide_test`、`auto_refresh_test`、`auto_failure_test`、`fresh_snapshot_test`、`pull_refresh_test`、`auto_switch_test`、`material_channel_render_test.dart`（v2.39 4 张 → v2.40 8 张）、`material_channel_test.dart`（10 键契约）。
- **未动**（W2 范围内）：`material_center_screen.dart`/`material_hub/**`、`material_library.dart`、`material_hide_ledger.dart`、`material_result_list.dart`（`MaterialResultCard` 仍服务按需求/自由搜）、`lib/widgets/rf/**`、`lib/config/**`、`database.dart`、`pubspec.yaml`、阅读器；已随 v2.40.0 发布。
- **未解决/风险（简版，详版见 SOURCES §D）**：① 真机联网端到端未跑（源可达性以本机 curl 为准）；② 译名依赖用户 key，真实模型译文质量未抽样；③ 真题仍依赖官方搜索/key；④ 「换一批」只翻池内（≤24），新文章需刷新；⑤ 旧 v2.39 方向快照无 `titleCn` → 先英文再补译；⑥ 封面仅真图；⑦ 真实渲染 `material_channel_render_test` 的接口收尾有超时保护（见 SOURCES）。
