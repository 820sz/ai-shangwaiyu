# BRIEF-v241-find-need · W3「找材料」入口 + 「按我的情况找」重做（b2-freewrite）

> 先读 `PLAN-v2.41-2026-12-17.md` §0/§2-W3。基线 v2.40.0+118（HEAD `2fbe0c5`）。用户截图：`docs/ui-preview/emu/v240-feedback/06-need-search-english-title-crowded.jpg`、`07-find-material-hub-unclear.jpg`。
> 用户原话：「4，'按我的情况找'标题依然是英文、而且ui很挤，不同材料之间缺少轻微的分隔。5，'找材料'界面整体也是不够清爽。」这轮所有前端改动都要让 Lead 能在模拟机复验（widget 渲染先过关，Lead 负责最终实截）。
> W3 owner = b2-freewrite。写域与 b4-input/Lead 分开（见 §4），不要碰 direction 页面/服务、reader、listening。

## 1 「按我的情况找」结果页（P0，图6）
### 现状问题（截图）
- 卡片标题 `Insights and implications of AI f…` 是英文原始论文标题；下面一大段 `# Bulletin of Chinese Academy of Sciences (Chin…` 是被截断的原始 snippet/栏目名，`#` 裸露；UI 像把搜索元数据全倒出来：
  - `DeepSeek 搜索 · Bulletin o…`（内部来源名+截断）
  - `文章 · 覆盖率 70% · C1 · 权威度 4/4`（缩写/评分堆叠）
  - `为什么推:难度 70% · 落在你选的 i+1 · 命中目标「兴趣阅读」`（内部标签）
- 两张卡视觉上贴得近、卡片内要素多而挤，标题只能看到一小段；用户在手机上看不出「这是哪篇、为什么值得读」。

### 目标
- **中文主标题 + 英文原题副题**（与方向页一致）：复用 `MaterialTitleTranslation`（已有批量译名/缓存/并发去重/上限；先读它的公共 API 与调用方式，必要时注入 translator 测试；若需要 b4-input 配合，发消息给 lead/b4-input）。`title` 英文原题 + `titleCn` 中文译名；没译出时只显示英文主标题（不显示 `英文（英文）`），真题中文原题不重复；不要显示截断的原始 `# …` 摘要当副标题。标题可 2 行，宽度要给够，不出现「一点点后面就没了」。
- **信息减法**：清除内部/工程字段（`DeepSeek 搜索`、`覆盖率`、`C1`、`权威度`、`i+1`、`为什么推:` 这种标签式堆叠）。保留对用户有用的最少信息：
  - 来源站名（清洗成人话，e.g. `NPR`/`教育考试`；不要 `DeepSeek 搜索 · …`）、类型（文章/论文/书）、日期（相对/MM-DD，已有 `materialDateFormatDay` 可复用）、可选的难度/「适合你」这种人话；
  - 推荐理由若保留，必须是一句**大白话**（例如「按你的水平挑的 · 兴趣阅读」/「刚好在你选的难度上」），一行以内，不要缩写、不要把「难度 70%」和「i+1」同时堆出；如果你认为删掉更清爽，可去掉，但「按我的情况找」的个性化价值要能看出来（标题/副标/少量标签都可承担）。
  - 封面：如果结果有 `imageUrl/coverUrl`，可显示真封面（与 W2 方向卡风格协调）；没图不要假图。用户没特别要求这页封面，但「不同材料之间缺少轻微分隔」需要解决：卡片之间明确留白/间距（如 12–16px）或有轻柔分隔；卡片本身有足够内边距，不贴边。
  - 用户动作保持可用：`开始读`、`保存到我的`、`打开原文`；不要因为精简把主行动挤没；如改为一个 primary + 书签/⋯ 也可（与方向卡一致）但需保留用户能完成任务、测试更新。
- 其他已有功能不回退：按情况找的查询流程/过程卡/重试/换需求/空态/分页/继续找更多/缓存结果；只是结果卡的呈现瘦身。`MaterialResultCard` 还被**自由搜**使用（同一 `material_result_list.dart`）；改它要保证自由搜也变好/不坏，或按场景参数化。付费确认、开始读抓正文、保存、收藏行为保持。
- 页面头部/加载/结果 top 的拥挤也可顺手减（但不要动用户主要抱怨之外的大功能）。保留必要错误/付费信息，不新增说明小字。
- 验收：浅/深两套、390/393 宽、系统字号 1.3 不裁字；卡片间分隔清楚；标题中文主标题+英文副题；无内部术语堆叠；真实渲染图（`v241-need-*`）给 Lead + 模拟机/真机路径说明。渲染测试/行为测试用注入 translator + 真实 `MaterialResultCard` 路径；不要只测字符串。

## 2 「找材料」入口页（P0，图7）
### 现状问题
- 顶部「找材料」大字 + 副标「两条路:自己搜,或者让软件按你的情况找。」（可有但偏解释）；下面两张并排小卡：左「自由搜」/右「按我的情…」标题截断、每张塞 4 个小标签（关键词/来源/类型/难度；i+1/兴趣阅读/词汇）、中间一块「上次搜过 原子习惯」/「基线 已掌握 4,250 词」、「去搜 →」/「按情况找 →」；「最近搜过」两个大胶囊；「上次找的结果还在 6 篇 · 刚刚 继续看 >」；底部一长段说明「两张卡各进一个独立页面:自由搜只找公开源原文,不花 AI 钱;按情况找会读学习助理的统计(没数据的地方写「待测」,不编数字)。」——整页信息块很多、层级散、内容截断。
- 目标：**清爽、层级清楚、能一眼选两条路**。推荐方向（你可再优化，先出预览）：
  - 保留「找材料」标题与两条路的核心：自由搜（输关键词）、按我的情况找（按学习情况/统计挑）。
  - 把两个入口做成不截断、留白充足的大卡（可上下排列/或并排但足够宽）、每张只留：图标/标题/一句短说明/一个 action（或整卡可点）；不再塞 4+ 个标签、不再塞「上次搜过/基线」两块小数据（放进各自页面或省掉）。标题必须完整显示（`按我的情况找` 不截成 `按我的情…`）。
  - `最近搜过` 胶囊若保留：只留短行/1 行横向滚动，别成第二主角；「上次找的结果还在」可保留但瘦身或并入最近；底部整段解释删除（用户知道点了会怎样；这是典型 slop）。
  - 右上历史入口保留；去自由搜/按情况找的功能、付费确认、筛选不弱化。返回/滚动/暗色/1.3 字号都要好。
  - 要出 `docs/ui-preview/plan/v241-find-*` 预览（浅/深）并在生产渲染 `v241-find-*` 实图；对齐 Rf 全局设计（玻璃语言/靛青强调）。
  - 现有测试可能断言旧文案，同步更新但别删功能测试。避免新增工程说明文字。

## 3 这些页面的 slop（须一起清）
- find/need 范围内的自明说明/工程汇报全删或精简（如底部两句、过程/结果附近多余解释）；需要保留：错误原因+可操作下一步、付费/费用金额与确认、空态下一步、真实必要的加载状态、数据「待测」如实说明如果仍展示。删前想「没它用户会迷路/受损失吗？」不会 → 删。其他页面（free write/tutor/profile/reader/direction/listening）的 slop 由各自 owner/copy-auditor 处理，不越权。
- 不要新增小字说明/备注/脚注；新增文案必须短、能帮行动。

## 4 写域 / 协作 / 交付
- 你拥有：`lib/screens/input/find_material_screen.dart`、`lib/screens/input/need_search_screen.dart`、`lib/widgets/material_result_list.dart`、`lib/screens/input/free_search_screen.dart`（只在共用卡片兼容/必要 slop 时）、相关 preview/harness/tests、`docs/ui-preview/{plan,real}/v241-find-*`/`v241-need-*`。
- **不要动**：`material_channel_screen.dart` 与 `material_direction_*`/`material_title_translation.dart`（b4-input；你只调用公共翻译服务）、`material_reader_screen.dart`/`reader_*`（Lead）、`listening/**`（b4-listen）、`free_write_screen.dart`/tutor/profile（copy-auditor）、`material_hub/**`（保留不动）、`lib/config/**`/`lib/widgets/rf/**`（Lead 共享，需改先消息）。如 `MaterialResultCard` 改接口而 `free_search_screen` 有调用，你负责兼容两处并跑 `free_search*`/`material_result*` 相关测试。
- 建议顺序：① 读现有 `find_material_screen.dart`/`need_search_screen.dart`/`material_result_list.dart` 与相关 tests，给 Lead 发一条简短「现状+方案」消息；② 出方案预览（plan 图）供 Lead 看；③ 实现 + 渲染 + 行为测试；④ 回报改动/测试/图/未做。
- 所有 flutter 命令走 `tool/lockrun.sh`；不 commit；新文件 <20KB（大的渲染/测试文件拆）。跑相关旧测试（find/need/free search/result list）确保不回退。中文标题翻译在无 Key 测试里用注入；模拟机/真机真实翻译 Lead 会跟用户确认。最终完成标准：截图上的英文标题、拥挤、无分隔、信息堆叠全部消失，页面清爽可用。
