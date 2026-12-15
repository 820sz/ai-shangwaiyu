# v2.39.0 计划 · 2026-12-16 · 阅读器两套皮肤 + 材料中心活起来 / 重新设计 + 听力封面爬取

> 基线：**2.38.0+116**（tag `v2.38.0`，HEAD `df515b6`，工作区干净已推）；桌面只留 `ReadFlow-v2.38.0.apk`。
> 本批目标版本：**2.39.0+117**，一批一次构建一次发布。
> 必读：`HANDOVER-2026-12-16.md` → `PLAN-READER-v2.40.md` → `DESIGN-PITFALLS.md` → `THEME-ROADMAP-2026-12-16.md`。
> 效果图：阅读器 `docs/ui-preview/plan/reader-style-{A,B,C-toolbox}-{light,dark}.png`（已拍板：默认 A，B 进主题规划）。

## 1 四件事（用户 2026-12-16 原话）

1. **阅读器重做完成**：两套皮肤可切——A「全玻璃阅读」默认 / B「纸面正文 + 玻璃外壳」；
   **工具箱保留**，优化每个工具的定位 / 使用方式 / 交互。
2. **材料中心"死数据"**：每日精读与搜索材料不更新、没有发布时间 → 接上发布时间、刷新 / TTL、能真的更新。
3. **材料中心 UI**：全局页面 + 每个分类页面重新设计（按 Rf 设计系统，**先出真实渲染图再实施**）。
4. **听力材料封面**：有封面的听力材料也要让 AI 爬取（复用 `material_cover_backfill` 的 og:image 抓取思路）。

## 2 已核实的根因（开工前查过，别重查）

| # | 现象 | 根因（文件:位置） |
|---|---|---|
| 1 | 每日精读不更新 | `material_center_screen.dart:_loadDaily` 候选池 = 书架未读完前 5 篇 + 仅 `npr`/`gutenberg` 两个源 `listItems(limit:4)`；`MaterialHubDaily` 无日期字段，`FeedItem.published` 没传；池子基本固定（书架那 5 篇永远在），按天洗牌只在同一池里换顺序 |
| 2 | 搜索材料不更新 | `material_channel_screen.dart:_reloadAll` 只读 `MaterialChannelStore.loadSnapshot`（**无 TTL**）；进页面不自动刷新，只有用户点「换一批/继续找更多/重新找/右上刷新」才联网；下拉刷新也只重读本地快照 |
| 3 | 搜索材料没有发布时间 | `OriginalHit`（`original_search.dart`）无 date；`OriginalSearch` 从 `FeedItem.published` 映射时没带；`material_discovery.dart` 公开源候选用 `DiscoveredCandidate` 时 `date` 为 null（只有 DeepSeek 官方搜索填 `date`）；`free_search_screen.dart` 构造 `MaterialResultItem` 时也没传 `date`；`MaterialResultCard` 只在 `date != null` 时显示日期 tag |
| 4 | 听力没封面就耳机图标 | `ListeningEpisode.imageUrl` 只来自 RSS；`listening_player_screen.dart:_cover` 只认它，否则耳机图标；没有按 `episode.link` 抓 og:image 的链路 / 缓存 / 失败冷却 |
| 5 | 阅读器"腻、AI 味" | 旧 C 方案是独立纸色（砖红强调色）+ 上滑控制台，与全局 Rf 琉璃玻璃不是一套；用户要两套皮肤 + 保留工具箱 |

补充：`ShelfItem` 已加 `updatedAt`（`getRecentMaterials` 的 `COALESCE(p.updated_at, m.created_at)`），
每日精读 / 频道「我的」可显示"最近更新"；`FeedItem.published` 是可用发布时间。

## 3 分工与文件所有权（避免并发冲突）

最多 3 个子代理并发；**复用熟手**：`b4-input`、`b2-freewrite`、`b4-listen`。子代理不 commit。

| 工作流 | 负责人 | 独占文件（可改） | 只读不改 |
|---|---|---|---|
| **W1 阅读器**（①） | Lead | `lib/screens/input/material_reader_screen.dart`、`lib/widgets/reader_*.dart`、`lib/services/reader_settings.dart`、阅读器相关 `test/reader_*`、渲染图 `docs/ui-preview/real/v239-reader-*.png` | 其它 |
| **W2 分类/频道页 + 搜索数据**（②搜索侧 + ③分类页） | `b4-input` | `lib/screens/input/material_channel_screen.dart`、`material_discover_screen.dart`、`free_search_screen.dart`（只加日期）、`lib/widgets/material_result_list.dart`、`lib/services/material_channel.dart`、`original_search.dart`、`material_discovery.dart`（日期映射/排序）、`lib/services/material_source.dart`（若需 listItems 带日期/源扩展）、相关 `test/material_channel_*`、`material_result_*`、`material_discovery_*`、新增测试与预览 | `lib/widgets/rf/**`、`lib/config/**`、`database.dart`、`pubspec.yaml`、`material_library.dart`、`material_hide_ledger.dart`、其它页面 |
| **W3 材料中心首页（全局）+ 每日精读数据**（②每日侧 + ③全局页） | `b2-freewrite` | `lib/screens/input/material_center_screen.dart`、`lib/screens/input/material_hub/**`、`lib/services/material_library.dart`（只增字段/查询，不破现有 API）、`lib/services/material_hide_ledger.dart`、相关 `test/material_hub_*`、`material_center_*`、新增测试与预览 | `lib/widgets/rf/**`、`lib/config/**`、`database.dart`、`pubspec.yaml`、`material_channel_screen.dart`、`material_result_list.dart`、其它页面 |
| **W4 听力封面**（④） | `b4-listen` | `lib/services/listening/**`、`lib/screens/input/listening/**`、相关 `test/listening_*` | `lib/services/material_cover_backfill.dart`（可 import 复用，不改其逻辑；需要抽公共件报 Lead）、`lib/widgets/rf/**`、`lib/config/**`、`pubspec.yaml`、`input_home.dart` |

**Lead 独占**：`lib/widgets/rf/**`、`lib/config/**`、`pubspec.yaml`、`lib/services/database.dart`、文档（本计划、brief、RELEASE、HANDOVER、THEME-ROADMAP、DESIGN-PITFALLS）、版本、构建、发布。
**共享数据约定**：`ShelfItem.updatedAt` 已由 Lead 加好（见上），W2/W3 直接用；`FeedItem.published` 原样在 `material_source.dart`。
**跨 W2/W3 的日期格式**：卡片上"发布时间"统一用 `materialResultFormatDay` 口径（今天 / 昨天 / N 天前 / MM-DD / YYYY-MM-DD）；两处各自实现时保持同一文案，不新造第二套格式。

## 4 各工作流要点

### W1 阅读器（Lead，BRIEF-v239-reader.md）
- 两套皮肤 `ReaderSkin { glass(A, 默认), paper(B) }`，落 Hive `reader_skin`；阅读设置里可切；
  A = 淡紫琉璃底 + 一张玻璃"纸"卡；B = 安静纸面（浅 `#F4F4F1` / 墨夜 `#16181C`，可选纸白 / 米黄 / 墨夜）。
- 顶栏 = 返回圆钮 + 进度胶囊 + Aa；底栏 = 悬浮玻璃工具坞：**翻译 / 追问 / 收词 / 目录 + 工具箱**（顶边 3px 进度线），上滑仍是打开工具箱的快捷方式。
- 工具箱（`ReaderConsoleSheet`）按 `PLAN-READER-v2.40.md` §3 重排：进度卡 / 学习三宫格 / 阅读设置四行 / 目录；标题「工具箱」+ 已收词数角标 + 书架开关 + 收起。
- 所有 chrome / 弹层走 `V4Skin` + `Rf` 令牌；**不出现第二种强调色**（去掉纸色砖红）；B 只切正文容器与纸色 / 墨色。
- 验收：换肤即生效 + 重开保留；工具坞 5 个入口全部 1 次点击可达；正文可视高度 ≥ 屏高 65%；浅/深真实渲染图亲眼看。

### W2 分类 / 频道页 + 搜索数据（b4-input，BRIEF-v239-material-channel.md）
- ③ 分类页重设计：`MaterialChannelScreen`（按题材 / 按形式 / 按场景 / 按需求四方向共用）+ 结果卡 `MaterialResultCard`；先出**真实渲染预览图**（浅 + 深，发现 + 我的）→ 通知 Lead 看图 → 再改生产代码。
- ② 搜索侧：
  - `OriginalHit.date` ← `FeedItem.published`；公开源候选带 `date`；snapshot / 卡片 / 免费搜索都保留并显示发布时间；
  - 快照 TTL（如 12h）：进频道时旧快照立即显示，**过期自动在后台真的重找一批**（保留旧结果直到新结果到，给"正在更新/已更新"可见反馈）；
  - 下拉刷新真的更新（不再只重读本地快照）；找新内容 / 换一批 / 继续找更多原有能力保留。
- 验收：隔 TTL 再进频道 → 自动联网更新；卡片有发布时间；换一批/继续找更多仍正常。

### W3 材料中心首页 + 每日精读（b2-freewrite，BRIEF-v239-material-home.md）
- ③ 全局页重设计：`MaterialCenterScreen` + `MaterialHubHomeView`（大头部 / 今日精读 / 找材料 / 方向卡 / 资源卡 / 恢复已隐藏）；先出真实渲染预览图（浅 + 深）→ 通知 Lead → 再改生产代码。
- ② 每日侧：
  - 今日精读候选池扩源（≥4 个真实公开源，失败容错、单源超时），带 `publishedAt`；按发布时间新鲜度 + 按天稳定编排；
  - 卡片显示发布时间（书库条目显示"最近活动/入库"）；标题区显示当日日期 / "更新于 HH:mm"；
  - 刷新 / TTL：今日精读有当日缓存（Hive，带 TTL 如 6h，跨天失效）；进页面先显示缓存再后台更新，下拉刷新强制刷新，"换一批"真换到池里/新拉的未看过条目。
- 验收：隔天或过 TTL 再进 → 内容/时间真的变；卡片看得到发布时间；下拉刷新有效。

### W4 听力封面（b4-listen，BRIEF-v239-listening-cover.md）
- RSS 已有 `imageUrl` → 直接用；没有 → 按 `episode.link` 抓 og:image（复用 `defaultMaterialCoverFetcher` 的浏览器 UA / 超时 / 校验语义），落 Hive 缓存（成功 + 失败 `{at, reason}` 冷却：临时失败 24h、页面无图 30 天）；
- 抓取不阻塞播放 / 不阻塞列表，失败回落耳机图标；播放页拿到封面后原地换图；列表/单集弹层有封面也显示；
- 行为测试：假 fetcher 注入 → 无 RSS 图的集抓到封面并显示 / 失败不重试直到冷却期 / 已有图不联网。

## 5 顺序与里程碑

| 阶段 | 内容 | 产出/闸门 |
|---|---|---|
| M0 | 写计划 + 4 份 brief；Lead 加 `ShelfItem.updatedAt` | 本文件 + `BRIEF-v239-*.md`，工作区可编译 |
| M1 | 阅读器开工（Lead）；W2/W3 **先出预览渲染图**；W4 直接实施 | 预览图 `docs/ui-preview/plan/v239-material-*.png`；Lead `read_image` 确认后才进 M2（W2/W3 期间可先做数据层） |
| M2 | 各流实现 + 定向行为测试 + 真实渲染图（浅/深） | 各 brief 的验收清单；`analyze lib` 0 error / 0 warning |
| M3 | Lead 集成审查（读 diff、跑定向批次 + analyze）、补齐 `DESIGN-PITFALLS` / `THEME-ROADMAP` | 定向批次全绿、渲染图亲眼过 |
| M4 | 发布 v2.39.0：bump → analyze → 定向测试 → build arm64 → aapt 核对 → sha256 === Release digest → 桌面只留新 APK → mapping 归档 → commit/tag/push → gh release create | RELEASE 文档 + Release |

## 6 发布前硬标准

- `flutter analyze --no-pub lib`：**0 error / 0 warning**（只认日志里 `error •`/`warning •`）。
- 定向测试全绿（阅读器 / 材料中心 / 听力各批次）；行为测试按用户操作顺序，不写静态字符串守门。
- 新文件 ≤ 20,000 字节（提交钩子会拦）；**动前端必须出浅 + 深真实渲染图并 `read_image` 亲眼看**。
- 每个发布说明条目都能在界面上点出来；没做的不写。
- 桌面只留 `ReadFlow-v2.39.0.apk`；`tool/symbols/2.39.0/mapping.txt` 归档；tag `v2.39.0` + GitHub Release。

## 7 纪律（照抄自 HANDOVER）

- 所有 flutter 命令走 `tool/lockrun.sh` 并包 `timeout`：
  `& "C:\Program Files\Git\bin\bash.exe" -lc "cd /d/readflow && timeout 900 tool/lockrun.sh test <文件> --no-pub --timeout 180s"`
- widget 测试真实 I/O 用 `tester.runAsync`，`tearDownAll` 不 await `Hive.close()`；重异步页面一个用例一个测试文件。
- 子代理不 commit；Lead 集成、验证、构建、发布。改文件前 `git status`，别覆盖队友文件。
- 共享文件（`lib/widgets/rf/**`、`lib/config/**`、`database.dart`、`pubspec.yaml`）只 Lead 改；需要就报 Lead。
