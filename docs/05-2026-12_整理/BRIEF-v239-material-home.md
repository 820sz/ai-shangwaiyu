# BRIEF · 材料中心首页（全局）重设计 + 每日精读"活起来"（v2.39.0）

> 执行者：`b2-freewrite`（本轮复用你，任务换成材料中心首页 / 每日精读）。不 commit；Lead 集成 / 验证 / 构建 / 发布。
> 先读（按顺序）：
> 1. `docs/05-2026-12_整理/HANDOVER-2026-12-16.md`（根因线索、工作方式）
> 2. `docs/05-2026-12_整理/PLAN-v2.39-2026-12-16.md`（§2 根因、§3 分工、§6 硬标准）
> 3. `docs/05-2026-12_整理/DESIGN-PITFALLS.md`（L1-L8 / V1-V3 / T1-T9 必须守）
> 4. `docs/05-2026-12_整理/DESIGN-SYSTEM-2026-12-12.md` + `RF-DESIGN-RULES.md`
> 5. 你要改的文件本身（见 §1）。

## 0 用户原话（2026-12-16）

> 「材料中心"死数据"：每日精读与搜索材料不更新、没有发布时间 → 接上发布时间、刷新/TTL、能真的更新」
> 「材料中心全局 UI + 每个分类页面 UI 重新设计（按 Rf 设计系统，先出真实渲染图再实施）」

你负责：**材料中心首页（全局）= `MaterialCenterScreen` + `MaterialHubHomeView` 重设计** + **每日精读的数据/时间/刷新**。
分类频道页（按题材/按形式/按场景/按需求）和搜索结果卡由 `b4-input` 负责，别抢他的文件。

## 1 你独占的文件

- `lib/screens/input/material_center_screen.dart`（616 行：`_load` / `_loadDaily` / `_shuffleDaily` / `_openDaily` / 大头部 / 紧凑条）
- `lib/screens/input/material_hub/**`（`material_hub_home_view.dart` 1063 行：今日精读 carousel、找材料、方向卡、资源卡、预览弹层；`MaterialHubDaily` 数据类）
- `lib/services/material_library.dart`（**只做增量**：`ShelfItem` 已有 Lead 加好的 `updatedAt`；可加读取方法，别改现有签名/语义）
- `lib/services/material_hide_ledger.dart`（按天编排/上次首屏记录；可扩展，保持既有纯函数与测试）
- 新建的 `lib/services/material_daily*.dart`（建议：把"候选池来源 / 日期 / 当日缓存 TTL"抽成可注入的纯逻辑，便于测试）
- 相关 test：`test/material_hub_test.dart`、`test/material_hub_button_render_test.dart`、`test/material_center_helpers_test.dart`、`test/material_hide_ledger*`（如涉及）、你新建的 test
- 渲染图：`docs/ui-preview/plan/v239-material-home-*.png`（方案预览）、`docs/ui-preview/real/v239-material-home-*.png`（真实页面）

**只读不改**：`lib/widgets/rf/**`、`lib/config/**`、`lib/services/database.dart`、`pubspec.yaml`、
`lib/screens/input/material_channel_screen.dart`、`lib/widgets/material_result_list.dart`、
`material_discovery.dart`、`original_search.dart`、`material_source.dart`（b4-input），`reader_*`（Lead）、`listening/**`（b4-listen）。
需要共享文件改动 → 给 Lead 发消息，别自己改。

**Lead 已给你准备好的共享件（直接用）**：
- `lib/services/feed_date.dart` → `parseFeedPublished(raw)`：RSS 2.0 的 RFC 822 `pubDate` 和 Atom ISO 8601 都能解析成
  **本地时区 DateTime**（`DateTime.tryParse` 解析 RSS 会全 null，这就是"没有发布时间"的根因之一）。别另写一份。
- `ShelfItem.updatedAt`（DateTime?）：`getRecentMaterials` 的 `COALESCE(p.updated_at, m.created_at)`。
- 发布时间显示格式统一用 `materialResultFormatDay`（`lib/widgets/material_result_list.dart`，b4-input 会保留这个函数；
  今天是"今天 / 昨天 / N 天前 / MM-DD / YYYY-MM-DD"口径）。你也可以在 hub 里做同口径封装，但文案要一致，别新造第二套。

## 2 工作顺序（硬要求：渲染图先行）

### 阶段 1：出**预览渲染图**（改生产 UI 之前）

写一个**只用于预览**的渲染测试（建议 `test/v239_material_home_preview_test.dart` + 可复用 harness），
用**真实 `V4Skin` / Rf 组件 / Noto 字体**画（参考 `test/reader_style_preview_harness.dart` 的字体/图标加载 +
`RepaintBoundary.toImage`，以及 `test/material_hub_button_render_test.dart` 的假数据/主题做法），出 393×852@2x 到 `docs/ui-preview/plan/`：

- `v239-material-home-light.png` / `v239-material-home-dark.png`（首屏：大头部 + 今日精读卡 + 找材料 + 方向卡 + 资源卡）
- 可选 `v239-material-home-scrolled-{light,dark}.png`（滚到方向卡/资源卡处的紧凑顶栏）

预览必须能看出**新设计**（旧版：果冻渐变大头部 + 今日精读大卡 + 找材料行 + 2×方向卡 + 1 宽方向卡 + 2 资源卡，被用户说"杂、无条理、无设计感"）：
- 全屏 `RfBackdrop` 淡紫琉璃底；**大头部是滚动内容的一部分**（L1），下滑滚走，滚过阈值用迷你玻璃条接住"材料中心"标题 + 动作；
- 今日精读是**唯一 Hero 级视觉**（每屏最多 1 张 `RfHeroCard` 或 1 张玻璃大卡，V3）：当日日期 + "更新于 HH:mm" 要看得见；
  卡片信息顺序建议：封面/类型角标 → 标题（英文）+ 中文标题 → 来源 · **发布时间** · 难度/词数/时长 → 推荐理由/建议一行 → 主按钮「开始阅读」+ 次动作（换一篇 / 原文）；
  **发布时间必须出现且清楚**（书库条目显示"最近活动/入库"时间，如"3 天前读过"）；
- 「找材料」入口、三个方向（按题材 / 按形式 / 按场景）层级分明（可做成 2 列 tile + 1 宽卡，或统一三行；别挤成"按题/材"两行）；
- 书架 / 材料库两个资源入口 + 「恢复已隐藏」低调一行；
- 强调色只用靛青；`RfType` 字阶（最小 12，badge 11）；无裸 `BoxShadow`/裸色值（V2）；按钮按内容自撑（T9）；
- 与频道页（b4-input 同步重设计）同一套 Rf 语言；Lead 会统一对齐。

出图后：**自己先 `read_image` 看一遍**（浅+深），修掉明显问题，然后给 Lead 发**一行消息**（`send_message` 给 `lead`：
「BRIEF-v239-material-home 预览图已出：路径…，等确认后改生产 UI」），接着**先做阶段 2 数据层**；Lead 回复确认后再改生产 UI。

### 阶段 2：数据层（先做，不等看图）

**2.1 发布时间 + 数据真实**

现状：`_loadDaily` 的候选池 = 书架未读完前 5 篇（`ShelfItem`，无发布日期）+ 仅 `npr` / `gutenberg` 两个源
`listItems(limit: 4)`（6s 超时）；`MaterialHubDaily` **没有日期字段**，`FeedItem.published` 没传；
`_openDaily` 对非书库条目写死 `OriginalHit(sourceId: 'npr', ...)` —— 加了别的源后会走错抓取器（gutenberg 书会当网页抓）。

要做的：
1. `MaterialHubDaily` 加：`DateTime? publishedAt`（公开源发布时间，来自 `FeedItem.published` 经 `parseFeedPublished`）、
   `String sourceId`（打开时用，默认 `'npr'` 兼容旧数据）、书库条目用 `updatedAt` 并区分"书库/最近活动"语义（可加 `bool fromShelf` 或 `DateTime? activityAt`）；
   `metaLine`/卡片/长按预览都要能显示发布时间（或"最近活动"）。
2. 扩大候选池（"每日精读不更新"的真根因是池子基本固定）：
   - 公开源至少 4 个且都是**实测可达**的：`npr`、`nasa`、`sciencedaily`、`gutenberg`、`arxiv`（见 `material_source.dart` 顶部注释）；
   - 并发拉取（每源 `limit` 4–5、各自 6–8s 超时、单源失败**静默跳过**不拖垮整体），全部 `published` 经 `parseFeedPublished` 解析；
   - 公开源候选按发布时间**新→旧**排；无发布时间的排后面；
   - 书架未读完条目保留为**兜底**（离线也能读）：公开源有结果时排后（作为"书库"候选），公开源全失败时才上前；
   - 候选池上限 ~24，别无限大；`arrangeMaterialDailyCandidates`（按天稳定 + 剔隐藏 + 上次首屏后移）继续用；
   - `_openDaily`：书库条目走 `materialId`；公开源条目用 `OriginalHit(sourceId: d.sourceId, sourceId2: d.url, title: d.title, url: d.url)`（**别再写死 npr**）。
3. 建议把「候选池构建 / 缓存读写 / TTL 判断 / 打开参数」抽到 `lib/services/material_daily.dart`（或类似）纯逻辑 +
   可注入的 `listItems` 回调，测试里不连真网；`MaterialCenterScreen` 只负责 UI 状态。
4. 当日缓存 + TTL（"刷新/TTL、能真的更新"）：
   - Hive（settings box）存当日精读缓存：`{day: yyyyMMdd, fetchedAt, items: [...]}`（字段自定，注意容错解析，坏数据当没有）；
   - 进页面：先读缓存 → 同一自然日内 + 未过 TTL（建议 6 小时）→ **立即显示**，同时不阻塞；若已过 TTL 或跨天 → 显示旧缓存的同时**后台真的重新拉**；
   - 拉成功 → 更新缓存与界面（新内容/新时间），拉失败 → **保留缓存**并如实显示"上次更新 · HH:mm"（不假装成功、不清空）；
   - 下拉刷新（RefreshIndicator 已有）→ **强制**重新拉 + 更新；「换一批」（`_shuffleDaily`）→ 先在池里轮换；
     池里已没有未看过的 / 缓存过期时 → 触发强制刷新（换到新条目就替换首屏，不能"点了没反应"）；
   - 连续两次刷新拿到同一批时如实提示（可选："今天公开源还没出新文章"）。
5. 行为测试（照用户操作顺序；重异步页面一个用例一个文件，公共脚手架放 `test/xxx_harness.dart`）：
   - 注入假 `listItems`：两个源各返回带 `published` 的条目（RFC 822 字符串）→ 构建候选池 → 今日精读卡出现、显示日期、`sourceId` 正确、最新的排前面；
   - 缓存 TTL：写一份 7 小时前的当日缓存 → 进页面先显示旧 → 假拉取跑完 → 换成新内容 + 更新"更新于"；写一份 1 小时前的 → 不触发拉取；
   - 跨天缓存 → 触发拉取；拉取失败 → 保留旧卡片 + 时间文案；
   - 下拉刷新 → 触发拉取（强制）；「换一批」→ 首屏卡换人 / 池空触发拉取；
   - 书库条目：`_openDaily` 仍走 `materialId`；公开源条目 `OriginalHit.sourceId` 与 `d.sourceId` 一致（纯函数/参数可测）；
   - 现有 `material_hub_test.dart` / `material_hub_button_render_test.dart` / `material_center_helpers_test.dart` 按新行为更新
     （旧的"只有 npr/gutenberg"、"卡片无日期"断言改成新语义），**保留有价值的既有覆盖**（如「不感兴趣」账本、恢复已隐藏、7 天顺延等纯函数测试别动）。

### 阶段 3：全局页面 UI 重设计（Lead 确认预览图后）

按阶段 1 预览图落地：
- `material_center_screen.dart`：大头部（标题/需求摘要/编辑需求/导入）、紧凑顶栏、RefreshIndicator、加载/空态；
- `material_hub_home_view.dart`：今日精读（标题 + 日期/更新于 + 左右切换箭头/页码 + 卡片 + 长按预览弹层）、
  找材料行、三个方向卡、资源卡、恢复已隐藏行、loading/empty 状态；所有交互回调/参数语义保持不变（页面层仍负责数据与导航）；
- 保持：`onOpenDaily`、`onOpenOriginal`、`onShuffleDaily`、`onHideDaily`、`onRestoreHidden`、`onOpenNeed`、`onOpenDirection`、`onOpenLibrary`、`onOpenBookshelf`、`onScrollOffset` 全部仍可用；
  长按预览、不感兴趣、恢复已隐藏、换一篇 等既有行为不丢；
- 真实渲染测试：更新 `test/material_hub_button_render_test.dart` 或新增 `test/v239_material_home_render_test.dart` 出
  `docs/ui-preview/real/v239-material-home-{light,dark}.png`（生产组件 + 假数据，393×852@2x）并 `read_image` 亲眼看；
  系统字号 1.3 不裁字（T9 的教训）。

## 3 验收（做完逐条自检）

- [ ] `flutter analyze --no-pub lib`：日志里 **0 error / 0 warning**。
- [ ] 定向测试全绿：`material_hub_test`、`material_hub_button_render_test`、`material_center_helpers_test`、新增的每日数据/TTL 测试；
      命令走 `tool/lockrun.sh` 且包 `timeout 900`。
- [ ] 行为测试覆盖：多源候选池（含日期/sourceId/排序）、当日缓存 TTL（新/旧/跨天）、拉取失败保留旧、下拉强制刷新、换一批、
      书库兜底、不感兴趣/恢复仍生效。
- [ ] 预览图（`docs/ui-preview/plan/v239-material-home-*.png`）先出、Lead 确认后才改生产 UI；真实渲染图（`docs/ui-preview/real/v239-material-home-*.png`）浅+深都 `read_image` 看过。
- [ ] 新文件 ≤ 20,000 字节（提交钩子）；新增服务/组件可拆文件，别把 `material_hub_home_view.dart` 写超。
- [ ] 不新增依赖、不改 DB schema、不改 `database.dart`、不改 `material_channel_screen.dart` / `material_result_list.dart`、不 commit、不改版本号。

## 4 命令备忘

```powershell
& "C:\Program Files\Git\bin\bash.exe" -lc "cd /d/readflow && timeout 600 tool/lockrun.sh analyze --no-pub lib"
& "C:\Program Files\Git\bin\bash.exe" -lc "cd /d/readflow && timeout 900 tool/lockrun.sh test test/material_hub_test.dart --no-pub --timeout 180s"
```

- 真实 I/O（Hive / SQLite / 网络）一律 `tester.runAsync`；`tearDownAll` 不 await `Hive.close()`；重异步页面一个用例一个文件（T6）。
- 改文件前先 `git status`；别覆盖 `b4-input` / Lead / `b4-listen` 正在写的文件。
- 别动 Lead 的 `PLAN-v2.39` / 文档；把要记的坑写进回报，Lead 统一更新 `DESIGN-PITFALLS.md`。

## 5 回报格式（做完停下等 Lead 集成）

1. 预览图路径 + 你 `read_image` 看到的问题与修正；
2. 改动/新增文件清单；
3. 新增/更新测试 + 跑的完整命令 + 结果摘要；
4. 真实渲染图路径；
5. 没做到 / 需要 Lead 改共享文件的地方。
