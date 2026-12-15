# BRIEF · 材料中心分类/频道页重设计 + 搜索材料"活起来"（v2.39.0）

> 执行者：`b4-input`（材料中心 / 输入域熟手）。不 commit；Lead 集成 / 验证 / 构建 / 发布。
> 先读（按顺序，≤ 20 分钟）：
> 1. `docs/05-2026-12_整理/HANDOVER-2026-12-16.md`（根因线索、工作方式）
> 2. `docs/05-2026-12_整理/PLAN-v2.39-2026-12-16.md`（§2 根因、§3 分工、§6 硬标准）
> 3. `docs/05-2026-12_整理/DESIGN-PITFALLS.md`（L1-L8 / V1-V3 / T1-T9 必须守）
> 4. `docs/05-2026-12_整理/DESIGN-SYSTEM-2026-12-12.md` + `RF-DESIGN-RULES.md`（Rf 令牌与页面语言）
> 5. 你要改的文件本身（见 §1）。

## 0 用户原话（2026-12-16）

> 「材料中心"死数据"：每日精读与搜索材料不更新、没有发布时间 → 接上发布时间、刷新/TTL、能真的更新」
> 「材料中心全局 UI + 每个分类页面 UI 重新设计（按 Rf 设计系统，先出真实渲染图再实施）」

你负责：**分类/频道页（按题材 / 按形式 / 按场景 / 按需求，四个方向共用 `MaterialChannelScreen`）重设计**
+ **搜索材料的发布时间 / 刷新 / TTL**。材料中心首页（全局）+ 每日精读由 `b2-freewrite` 负责，别抢他的文件。

## 1 你独占的文件

- `lib/screens/input/material_channel_screen.dart`（2941 行，发现/我的 Tab、筛选条、分组结果、过程卡、分页、换一批/继续找更多/重新找）
- `lib/widgets/material_result_list.dart`（`MaterialResultCard` / 分组 / 分页 / `materialResultFormatDay` 等，频道页与免费搜索共用）
- `lib/screens/input/free_search_screen.dart`（**只加日期**：构造 `MaterialResultItem` 时把发布时间带上；不重设计这个页面）
- `lib/services/material_channel.dart`（快照 store / TTL 纯函数）
- `lib/services/original_search.dart`（`OriginalHit` 加 date；`OriginalSearch.search` 映射 `FeedItem.published`）
- `lib/services/material_discovery.dart`（公开源候选带 `date`；如需要排序按新鲜度）
- `lib/services/material_source.dart`（**仅在必要时**：让 `listItems`/`FeedItem` 的发布时间更可靠，不破现有 API/测试）
- 你新建的 test 文件；`test/material_channel_*.dart`、`test/material_result_list_test.dart`、`test/material_discovery*_test.dart`、`test/material_center_helpers_test.dart`（如涉及）
- 渲染图：`docs/ui-preview/plan/v239-material-channel-*.png`（方案预览）、`docs/ui-preview/real/v239-material-channel-*.png`（真实页面）

**只读不改**：`lib/widgets/rf/**`、`lib/config/**`、`lib/services/database.dart`、`pubspec.yaml`、
`lib/screens/input/material_center_screen.dart`、`material_hub/**`（b2-freewrite）、`material_library.dart`、
`material_hide_ledger.dart`、`material_reader_screen.dart` / `reader_*`（Lead）、`listening/**`（b4-listen）。
需要共享文件改动 → 给 Lead 发一条消息说明，别自己改。

已经由 Lead 加好的东西：`ShelfItem.updatedAt`（DateTime?，来自 `getRecentMaterials` 的 `COALESCE(p.updated_at, m.created_at)`）——
频道「我的」卡片显示"最近更新/入库"可以直接用。

## 2 工作顺序（硬要求：渲染图先行）

### 阶段 1：出**预览渲染图**（改生产 UI 之前）

写一个**只用于预览**的渲染测试（建议 `test/v239_material_channel_preview_test.dart` + 可复用 harness，
参考 `test/reader_style_preview_harness.dart` 的字体/图标加载与 `RepaintBoundary.toImage` 出图方式，
以及 `test/material_channel_render_test.dart` 的假数据/主题做法）。用**真实 `V4Skin` / Rf 组件 / Noto 字体**画，
不是 AI 生图；出 4 张 393×852@2x 到 `docs/ui-preview/plan/`：

- `v239-material-channel-discover-light.png` / `v239-material-channel-discover-dark.png`
- `v239-material-channel-mine-light.png` / `v239-material-channel-mine-dark.png`

预览里必须能看出**新设计**长什么样：页头怎么收、Tab / 子分类筛选怎么排、结果卡与发布时间怎么放、
"上次结果 · 时间 · N 篇"与"正在更新/已过期"状态、分页/继续找更多、我的 Tab 卡片。
设计方向（Lead 已定基调，细节你按 Rf 发挥，但别偏）：

- 全屏用 `RfBackdrop` 淡紫琉璃底；页头是**滚动内容的一部分**（L1：大标题随滚动收起，滚过阈值才用迷你玻璃条接住标题）；
- 分类/子分类用玻璃胶囊 / Rf 分段，选中态用**靛青强调色**（全 App 唯一强调色，不要再出现第二种）；
- 结果卡是玻璃 `RfCard` 或干净的纸面卡：**标题 > 来源/类型/难度/发布时间一行 > 摘要（≤2 行）> 按钮行**
  （`开始读` 只用 1 个 primary，其余 secondary / 文字动作；「不感兴趣」仍是低调一行，不抢主操作）；
- **发布时间必须显眼且统一**（用 `materialResultFormatDay` 口径：今天 / 昨天 / N 天前 / MM-DD / YYYY-MM-DD）；
- 层级清楚：区段标题用 `RfSectionTitle`，卡片之间留 `RfGap`；每屏最多 1 张 `RfHeroCard`、≤1 个 primary 按钮（V3）；
- 不留"杂、无条理、无设计感"的旧痕迹：旧的大色块渐变头、裸字号（<12）、裸 `BoxShadow`、`InkWell` 卡片全部换 Rf 语言（V2、T2）。

出图后：**自己先 `read_image` 看一遍**（浅+深），修掉明显问题，然后给 Lead 发**一行消息**
（`send_message` 给 `lead`：「读 docs/.../BRIEF… 预览图已出：路径…，等确认后改生产 UI」），
接着**先做阶段 2 的数据层**（不依赖看图确认）；Lead 回复确认后再改生产 UI（若 Lead 在你看完前已回复"go"就直接做）。

### 阶段 2：数据层（先做，不等看图）

**2.1 发布时间（"没有发布时间"）**

现状：`OriginalHit` 没有 date；`OriginalSearch.search` 从 RSS `FeedItem.published` 造 hit 时丢掉了它；
`material_discovery.dart` 公开源候选构造 `DiscoveredCandidate` 时 `date` 为 null（只有 DeepSeek 官方搜索填）；
`free_search_screen.dart` 构造 `MaterialResultItem` 时也没传；`MaterialResultCard` 只在 `date != null` 时显示日期。
`material_result_list.dart` 的 `MaterialResultItem.fromCandidate` 已经带 `date: c.date`，快照 9 键里也已有 `date`。

要做的：
1. `OriginalHit` 加 `final DateTime? date`（或 `published` 字符串，二选一但全链路统一成 `DateTime?`）；
   `OriginalSearch.search` 里从 `FeedItem.published` 解析（`DateTime.tryParse` 容错），所有构造 hit 的地方都带上；
2. `OriginalSearch` 调用的公开源（RSS `listItems`、Gutenberg today 等）都要带；没有发布时间的条目保持 null，不编造；
3. `material_discovery.dart` 公开源候选 `date: hit.date`（DeepSeek 候选已有）；
4. `free_search_screen.dart` 构造 `MaterialResultItem` 的地方把 date 带上（至少 `hit.date` 两处；`fromCandidate` 已自动带）；
5. `MaterialResultCard`：有日期就显示（`materialResultFormatDay` 口径），放在 来源/类型/难度/日期 这一行；**去掉旧式"只有一个孤立日期 tag"的随意感**，与卡片元信息一体；
6. 快照/恢复：`_snapshotMapOf` 已有 `date`；`_ChannelItem.fromSnapshot` 已解析；确认公开源结果的日期能跨"重进频道"保留；
7. 纯函数/行为测试：`OriginalHit.date → DiscoveredCandidate.date → MaterialResultItem.date → 卡片上找得到日期文案`；
   跨快照存/读保留日期；无日期的条目卡片不出现空 tag。

**2.2 刷新 / TTL（"搜索材料不更新"）**

现状：`MaterialChannelStore.loadSnapshot` 无 TTL；`_reloadAll` 只读本地快照；进页面不联网；
下拉刷新只 `_reloadAll`（重读本地）；只有点「换一批 / 继续找更多 / 重新找 / 右上刷新」才真的联网。

要做的：
1. `material_channel.dart` 加**纯函数**（可单测）：
   - `const Duration materialChannelSnapshotTtl = Duration(hours: 12);`（理由写注释：太短=频繁花钱，太长=用户看到旧数据）；
   - `bool channelSnapshotIsStale(ChannelRunSnapshot? snapshot, {DateTime? now})`（null、无有效 updatedAt、超过 TTL → true）；
   - 可选 `String channelSnapshotAgeLabel(DateTime updatedAt, {DateTime? now})`（"12 分钟前 / 3 小时前 / 昨天 22:03"）；
2. `material_channel_screen.dart` 进频道（`_reloadAll` 完成、首帧后）：
   - 有快照且**过期** → **立即显示旧结果**，同时**后台自动真的重找一批**（替换当前结果；可复用「换一批」那套替换路径，但要能区分"自动更新"与手动换一批）；
   - 自动更新过程有可见反馈（例如结果区顶部一行"上次结果 · 12-15 22:03 · 已过期，正在更新…" → 完成后"已更新 · 刚刚"），
     失败/无网时**保留旧结果**并如实提示（"更新失败，先看上次结果"），不要清空、不要无限重试（每次进页面最多自动尝试 1 次）；
   - 快照新鲜（< TTL）→ 不自动联网，保持现有行为；
   - 用户在自动更新中改了子分类/切频道 → 丢弃旧频道结果（沿用现有 `channel.id != _channel.id` 保护）；
3. **下拉刷新 = 真的更新**：不再只重读本地快照。发现 Tab 下拉 → 走真刷新（替换当前一批，排除已隐藏；
   已有结果时先确认会重新调用公开源 + 官方搜索、可能计费——保留现有 `_confirmPaidResearch` 的诚实口径；
   结果为空/首次时直接找）；「我的」Tab 下拉 → 重新读本地材料（保持轻量，不联网搜索）；
   进行中不重复触发；失败保留旧结果；
4. 右上刷新 / 重新找一批 / 换一批 / 继续找更多 / 不感兴趣 / 恢复已隐藏：原有能力**全部保留**，
   只统一到新的刷新语义与 UI 上；「继续找更多」仍是追加（append），「刷新/换一批/自动更新」是替换（replace）；
5. 可测性：自动更新与下拉刷新要能在测试里注入假 runner（现有 `debugSwapRunner` / `debugItems` 模式可扩展；
   在 `MaterialChannelScreen` 上加可选构造参数，默认走真实 `MaterialDiscovery`），别在测试里连真网；
6. 行为测试（照用户操作顺序，不写静态字符串守门）：
   - 写一个过期快照（`updatedAt` 距现在 > 12h）→ 进频道 → 旧卡片先显示 → 自动更新跑完 → 新卡片替换旧卡片、页面出现"已更新"或新时间；**旧快照不会被无限循环重跑**；
   - 写一个新鲜快照（< 12h）→ 进频道 → 自动 runner 调用次数 = 0；
   - 下拉刷新 → 触发真刷新（注入 runner 被调用、结果替换、旧结果失败时保留）；
   - 日期：公开源 hit 带 published → 频道发现结果卡上出现日期；重进频道（读快照）日期还在；
   - TTL 纯函数：null / 12h 边界 / 未来时间 / 脏快照；
   - 已有 `material_channel_*` 测试按新行为更新（旧断言"下拉只读快照"要改成新语义），**不要删除有价值的既有覆盖**。

### 阶段 3：分类/频道页 UI 重设计（Lead 确认预览图后）

按阶段 1 的预览图落地到生产代码，范围：
- `MaterialChannelScreen`：页头/紧凑条、发现/我的 Tab、子分类筛选（chips/胶囊）、结果元信息行（上次结果/更新时间/花费/篇数 + 换一批 + 恢复已隐藏）、
  过程卡/时间线、分组标题、`MaterialResultCard` 及按钮行/不感兴趣行、分页控件、继续找更多、介绍卡/空态/错误态、我的 Tab 卡片（含"最近更新/入库"时间）；
- `MaterialResultCard`（`material_result_list.dart`）：Rf 玻璃/纸面语言、日期与元信息、按钮层级（1 个 primary）、无封面时文字版式（保留"无封面不留空位、不画假封面"原则）；
- 保持：分组排序/分页/开始读/保存到我的/打开原文/不感兴趣/恢复/进入阅读器 等行为与回调不变；
- 旧渲染测试（`material_channel_render_test.dart`、`material_channel_w1a_render_test.dart`、`material_hub_button_render_test.dart` 等）如因视觉/结构变化失效，**更新为新行为并重出真实渲染图**：
  `docs/ui-preview/real/v239-material-channel-{discover,mine}-{light,dark}.png`（真实页面/生产组件渲染，非方案稿）；
- 每张图 `read_image` 亲眼看（浅+深），确认：不压字/不截断、按钮不裁、日期清楚、强调色只有靛青、无第二个 primary。

## 3 验收（做完逐条自检）

- [ ] `flutter analyze --no-pub lib`：日志里 **0 error / 0 warning**（退出码不可信，看 `error •` / `warning •`）。
- [ ] 定向测试全绿：`material_channel_*`、`material_result_list_test`、`material_discovery*`、你新增的测试；命令都走
      `tool/lockrun.sh` 且包 `timeout 900`。
- [ ] 行为测试覆盖：TTL 过期自动更新 / 未过期不自动联网 / 下拉真刷新 / 失败保留旧结果 /
      发布时间从 RSS 到卡片 / 快照往返保留日期 / 卡片日期展示 / 不感兴趣与恢复仍生效。
- [ ] 预览图（`docs/ui-preview/plan/v239-material-channel-*.png`）先出、Lead 确认后才改生产 UI；真实渲染图（`docs/ui-preview/real/v239-material-channel-*.png`）浅+深各看过。
- [ ] 新文件 ≤ 20,000 字节（提交钩子）；大函数按功能拆（可 `part`，但不许把 118KB 页面再写大 —— 新 UI 组件建议拆到新文件如 `lib/screens/input/widgets/material_channel_*` 或 `lib/widgets/rf` 之外的局部组件）。
- [ ] 不新增依赖、不改 DB schema、不改 `database.dart`、不 commit、不改版本号。

## 4 命令备忘

```powershell
& "C:\Program Files\Git\bin\bash.exe" -lc "cd /d/readflow && timeout 600 tool/lockrun.sh analyze --no-pub lib"
& "C:\Program Files\Git\bin\bash.exe" -lc "cd /d/readflow && timeout 900 tool/lockrun.sh test test/material_channel_test.dart --no-pub --timeout 180s"
```

- widget 测试真实 I/O（Hive / SQLite / 网络）一律 `tester.runAsync`；`tearDownAll` 不 await `Hive.close()`；
  一个文件里多个"重异步页面"用例会挂（T6）→ 拆文件，公共脚手架放 `test/xxx_harness.dart`。
- 改文件前先 `git status`；别覆盖其它 agent 正在写的文件（尤其 `material_center_screen.dart`、`material_hub/**`、`reader_*`）。
- 别动 Lead 的 `PLAN-v2.39` / 文档；把你要记的坑写进回报，Lead 统一更新 `DESIGN-PITFALLS.md`。

## 5 回报格式（做完停下等 Lead 集成）

1. 预览图路径 + 你 `read_image` 看到的问题与修正；
2. 改动/新增文件清单（含行数/字节数估算）；
3. 新增/更新测试 + 跑的完整命令 + 结果摘要；
4. 真实渲染图路径；
5. 没做到 / 需要 Lead 改共享文件的地方。
