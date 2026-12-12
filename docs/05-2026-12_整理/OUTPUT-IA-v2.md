# 输出 tab · IA v2 可执行清单（v2.32 实施用）

> 依据：`docs/05-2026-12_整理/DESIGN-SYSTEM-2026-12-12.md` §2.5/§3.2/§4/§5；目标视觉 = `test/v232_design_mockup_render_test.dart` 的 `_ScreenOutput`（P1 mockup）。现状基线：2026-12-12 工作区（v2.31 后，`paper_kit` 深色已修）。**只读代码 + 文档，不含生产改动。**
>
> 一句话：输出首页从 **13 个可点入口 / 6 种触发形态** 收到 **「1 Hero + 4 四阶卡 + 1 待办行 + 3 写译行」/ 卡与行 2 种形态**；练习中心 sheet 删除；旧计划页收进四阶出题页的「自定义」；页头统一成 `RfPageShell`。

---

## 0. 结论与计数（先看这个）

| 指标 | 现状 | v2 目标 | 说明 |
|---|---|---|---|
| 首页可点元素（数据齐时） | **13 个**（见 §4 映射表；另有 3 个条件入口：继续练习/2 条今日建议动作） | **9 个**：Hero 1 + 四阶卡 4 + 复习行 1 + 写译行 3 | 见 §8 风险 #4 对 §5「≤7」口径的说明与建议 |
| 唯一目的地（首页可直达） | **7 个**，但被 13 个入口重复指向（平均 1.9 入口/目的地；旧计划页 4 入口、出题页 5 入口、写译批改 2 入口） | **6 个**：练习中心（出题/自定义，四阶卡共 1 个）、练习流（Hero）、复习、写译批改、写译记录、题库 | 同一动作只留 1 个入口；`DrillPlanScreen` 降为练习中心内部二级页，不再从首页直达 |
| 触发形态 | 6 种（V4PillButton / AppCard 整卡 / PaperRow / TextButton / AppActionTile / PaperCard 阶卡） | **2 种**：RfCard 类（Hero + 四阶卡）、RfListRow（行） | §2.5「一级入口 = 卡片/列表行」 |
| 首页 sheet | 2 个（练习中心、口语说明） | **0 个**（选择类 sheet 都在内页） | §2.5 |
| 页面骨架 | `Scaffold + 果冻 hero + 纸面 body` 两套皮肤混用 | `RfPageShell(paper: true)` 单骨架 | §2.1「一屏内禁止混两套皮肤」 |

---

## 1. 目标结构落位 ↔ 现有代码（`lib/screens/output/output_home.dart`，777 行）

| # | v2 结构（§3.2） | 现有代码 file:line | v2 动作 |
|---|---|---|---|
| 1 | **Hero：继续上次练习**（无草稿 →「从四阶开始」） | 字段 `_resumable:71`、加载 `:110-116`、`_continuePractice:120-129`、现状行 `PaperRow:486-498` | 换成 `RfHeroCard`（eyebrow「继续练习」、title=题组标题、meta=`progressLabel · answeredLabel`、primary CTA「继续练习」→ `PracticeFlowScreen`）。**无草稿时**：eyebrow「从四阶开始」、title「选一阶开始练」、CTA 滚动到 01 四阶（`GlobalKey` + `Scrollable.ensureVisible`），**不新开 push**（避免多一个练习入口） |
| 2 | **主行动：四阶 4 卡（唯一练习入口）** | `PaperSectionHead(01 四阶):508`、`GridView:514-555`、卡组件 `widgets/output_tier_card.dart`、进度 `_progressOf:286-297` | `RfSectionTitle(index:'01', title:'四阶练习')` + 2×2 `RfCard` 阶卡（index/标题/进度 meta），保留 `_openPractice(tier)` → `PracticeSetupScreen(tier)` |
| 3 | **复习到期词（次入口，真实数）** | `_dueWords:67`、加载 `:90-95`、现状「去写词」`_adviceRow:657-664` → `_openReview:208-213` | 新 `RfSectionTitle(index:'02', title:'待办')` + `RfCard(RfListRow)`：「复习到期词」sub「今天到期 $due 个」value `$due` → `ReviewScreen`；**保留 `_dueWords` 读取** |
| 4 | **写译与复盘（3 行）** | 写译批改 `AppActionTile:584-594`；写译记录 `:604-615`；题库现为 TextButton `:570-576`；组头 `:581` | 新 `RfSectionTitle(index:'03', title:'写译与复盘')` + `RfCard` 内 3 条 `RfListRow`：写译批改（value「本周 N 篇」可选）→ `WriteReviewScreen`；写译记录（「共 N 篇」）→ `WritingLogsScreen`；题库 → `PracticeHistoryScreen` |
| 5 | **口语收进「更多」/不显示** | `AppActionTile:617-640` + `_explainSpeaking:217-284` | v2.32：**从首页删除**；代码先保留（不挂入口），v2.33「更多」页再收；`_explainSpeaking` 暂不删方法，只删引用（避免无用 import 报错时再清） |
| 6 | （新增）页头统一 | 现品牌头图 `ClipRRect+Stack+光斑:334-406`、`_dateLine:55-59` | 换 `RfPageShell(paper: true, eyebrow: _dateLine(), title:'输出', actions:[RfCircleAction(更多)])`；删除自绘 hero（§2.1 禁止页面自画顶栏） |
| 7 | （删除）方向卡 | `AppCard:408-479`（onTap `_openPlan:412`） | 删除。目标/水平/词汇量/时长信息并入 `RfSectionTitle(01)` 的 trailing 文案（如「四级+考研 · 进阶」），**不可点**；改目标走「我的 → 学习偏好」 |
| 8 | （删除）今日建议 | 调用 `:500-505`；`_buildTodayAdvice:650-721`；`_adviceRow:722-751` | 整段删除：到期词并入 §1.3 待办行；「近 7 天写译篇数」不再单独占卡（写译批改行 value 可复用 `_writes7d`，也可去掉该查询） |

> 页头依赖：`RfPageShell/RfHeroCard/RfSectionTitle/RfCard/RfListRow/RfCircleAction` 目前**只存在于 mockup 测试**
> `test/v232_design_mockup_render_test.dart:137/247/289/317/409/218`，v2.32 需先在生产落 `lib/widgets/rf_kit.dart`（见 §5 Step 0）。
> 纸面皮肤：`RfPageShell(paper:true)` 的页面底色/卡片色必须从 `paperThemeOf(context)` 的纸面令牌取
> （`paper_kit.dart` v2.31 已提供 light/dark 双档 + `V4Skin` 注入），**不要重写一套浅色纸常量**。

---

## 2. 删除清单（精确到行，v2.32 直接照删）

| # | 代码段（当前 file:line） | 内容 | 删除理由 / 去向 |
|---|---|---|---|
| D1 | `output_home.dart:556-578` | 三个 `TextButton`：写词·拼写计划 `:561`、写句·回译计划 `:565`、题库 `:570` | 前两个 = `DrillPlanScreen` 的第 3/4 个入口（与练习中心重复），收进 §3「自定义」；题库移到 §1.4 写译与复盘行 |
| D2 | `output_home.dart:595-603` | 「按目标考试真题练」`AppActionTile` | 与 04 写篇卡同目的地（`_openPractice(OutputTier.essay)`），§3.2 明确删除 |
| D3 | `output_home.dart:144-197` | `_openPracticeCenter()` 练习中心两级 sheet（2 行：四阶练习→`_openPractice(word)`、旧版计划→`_openPlan`） | §3.2 删除；四阶练习 = 4 卡；旧版计划 = setup 内「自定义」 |
| D4 | `output_home.dart:395-400` | hero 里的「练习中心」`V4PillButton` | 随 D3/§1.6 删除；页头只留 ≤2 个圆形 action（建议「更多」） |
| D5 | `output_home.dart:408-479` | 方向卡（含 onTap `_openPlan`） | 并入 section trailing 文案（§1.7） |
| D6 | `output_home.dart:500-505, 650-751` | 今日建议调用 + `_buildTodayAdvice` + `_adviceRow` | 到期词 → 待办行；写译篇数不再单独建议（§1.8） |
| D7 | `output_home.dart:617-640` | 口语 `AppActionTile` | 未开放，收「更多」/不显示（§1.5）；`_explainSpeaking:217-284` 先留代码 |
| D8 | `output_home.dart:334-406` | 自绘果冻 hero（光斑 + 大标题 + CTA） | 由 `RfPageShell` 页头替代（§2.1） |
| D9 | `output_home.dart:131-140` | `_openPlan` | 迁到 `practice_setup_screen.dart`（§3）；home 不再引用 |
| D10 | `output_home.dart:96-103,107` | `_writes7d` 读取（`getWritingLogs` 近 7 天） | 若 §1.4 写译批改行不需要「本周 N 篇」就整段删（省一次查询）；需要则改名为写译行 value |

> 删除后 `output_home.dart` 预计 777 → **≈620 行**；引用清理：`WritingLogsScreen` import 保留（§1.4 仍用）、`DrillPlanScreen` import 移除（迁去 setup）、`appPush` 若不再用则清。

---

## 3. DrillPlanScreen 收进「练习中心 · 自定义」

### 3.1 定位变化

- `DrillPlanScreen`（`lib/screens/output/drill_plan_screen.dart:286`，`initialMode` 参数 `:288/290`）从「首页第 3/4 个入口」降为
  **四阶出题页（`PracticeSetupScreen`）内部的「自定义」二级页**。
- `PracticeSetupScreen`（`lib/screens/output/practice_setup_screen.dart:44`）正式承担 §3.2 的「练习中心 = 出题/自定义」：
  - 页头：`PaperTopBar(eyebrow:'出题来源'):652` → `RfPageShell(paper:true, showBack:true, title:'练习中心', eyebrow:_tierTitle)`；
  - 删除页内大标题 `PaperTitle:658`（标题进页头，§2.1）；
  - 现有 01 按目标练 `:674`、02 从你读过的材料出题 `:994` 保留；
  - **新增 03 自定义**（放在 02 材料列表之后、底部主 CTA 之前）：
    `RfSectionTitle(index:'03', title:'自定义')` + `RfCard(RfListRow(icon:tune, title:'自定义练习计划', sub:'按周计划 / 今日包 / 自适应', value:'>'))`。

### 3.2 入口 / 参数 / 返回

| 项 | 定义 |
|---|---|
| 从哪进 | 输出首页 4 张四阶卡任一 → `PracticeSetupScreen(tier)` → 页内 03「自定义练习计划」行 |
| 可见性 | **仅 `OutputTier.word` / `OutputTier.sentence` 显示该行**（旧计划只覆盖 拼写/回译 两种 DrillMode；写段/写篇显示会造成死入口）；其余两阶不渲染 03 整段 |
| 带什么参数 | `DrillPlanScreen(initialMode: tier == word ? DrillMode.spelling : DrillMode.translation)` —— 与现首页 `_openPlan(mode:)` 一致（`output_home.dart:562/566` 的原参数直接搬过来） |
| 进入方式 | `Navigator.push`（与 `_openPlan` 现实现一致，`:132-137`）；**不再用 home 的 `appPush` 包装**（保持与 setup 页其它 push 一致） |
| 返回落点 | `Navigator.pop` 回 `PracticeSetupScreen`（同一 tier，状态保留：`_levelOverride`/`_busy` 不受影响）；用户再返回 → 输出首页 `_openPractice` 的 `await` 返回后自动 `_load()`（`output_home.dart:203-206`），四阶卡进度与「继续练习」Hero 随之刷新 |
| 完成后 | `DrillPlanScreen` 内「开始练习」仍 push `DrillScreen`（`drill_plan_screen.dart:602`）；DrillScreen pop 回 DrillPlanScreen，不跨级回到首页；drill_logs 由首页 `_load → loadDrillSummary` 读回 |
| 为什么不做 sheet | §2.5：折叠/选择用 sheet，**一整页计划（含生成/进度/目标编辑）属于 push 页**；sheet 里塞会变成第二个"练习中心两级菜单" |

---

## 4. 触发形态 6 → 2：逐入口 old → new

| 现入口（file:line） | 现形态 | v2 形态 | 新落位 |
|---|---|---|---|
| hero「练习中心」`:395-400` | V4PillButton | **删除** | D4（页头只留圆形 action） |
| 方向卡 `:408-479` | AppCard 整卡 | **删除**（信息转静态文案） | D5 |
| 继续上次练习 `:486-498` | PaperRow | **RfHeroCard（卡类）** | §1.1 |
| 今日建议「去写词」`:657-664` | TextButton（行内） | **RfListRow（行）** | §1.3 待办 |
| 今日建议「去写篇」`:674-682` | TextButton（行内） | **删除** | 写译批改行替代 |
| 四阶卡 01-04 `:522-553` | PaperCard（阶卡） | **RfCard 阶卡（卡类）** | §1.2 |
| 写词·拼写计划 `:561-564` | TextButton | **删除** → setup 03 自定义行 | D1/§3 |
| 写句·回译计划 `:565-568` | TextButton | **删除** → setup 03 自定义行 | D1/§3 |
| 题库 `:570-576` | TextButton | **RfListRow（行）** | §1.4 |
| 写译批改 `:584-594` | AppActionTile | **RfListRow（行）** | §1.4 |
| 按目标考试真题练 `:595-603` | AppActionTile | **删除** | D2 |
| 写译记录 `:604-615` | AppActionTile | **RfListRow（行）** | §1.4 |
| 口语 `:617-640` | AppActionTile（disabled） | **删除**（收「更多」） | D7 |

结果：**卡类** = RfHeroCard 1 + RfCard 阶卡 4；**行类** = RfListRow 4（复习到期 / 写译批改 / 写译记录 / 题库）。其余触发形态 0。

---

## 5. 交互统一（对照 §2.5）

| 类型 | 内容（v2 目标） |
|---|---|
| **push 页** | 四阶卡 → `PracticeSetupScreen(tier)`（练习中心）；Hero 继续 → `PracticeFlowScreen`；待办行 → `ReviewScreen`；写译批改 → `WriteReviewScreen`；写译记录 → `WritingLogsScreen`；题库 → `PracticeHistoryScreen`；setup 内「自定义」→ `DrillPlanScreen`；DrillPlan 内开始 → `DrillScreen`。返回手势统一 `PaperTopBar`/`RfPageShell.showBack` |
| **底部 sheet（选择/筛选，标题 17 w700 + 右上关闭 + 内容 padding 16 + 底部主按钮）** | `practice_setup_screen.dart:371` 写作/翻译选择；`:475` 真题年份/套数选择；`practice_flow_screen.dart:348` 答题卡；`drill_plan_screen.dart:37` 目标多选、`:622` 计划模式说明、`:671` 水平补充输入 |
| **Dialog（确认/危险，一句问句 + 取消/确认）** | `practice_flow_screen.dart:318` 未批改就完成；`practice_history_screen.dart:79` 重建题源标签；`drill_screen.dart:635/727` 中途退出 |
| **删除的 sheet** | `output_home.dart:144-197` 练习中心两级菜单（D3）；`output_home.dart:217-284` 口语说明（D7，随入口一起不显示） |
| **不允许出现** | 首页页内 sheet、两级 sheet、折叠藏一级功能、同一动作两个入口（四阶/写译/题库各自唯一） |

---

## 6. 数据口径（不新增 DB 变更）

- Hero：`ResumablePractice`（`services/output_draft.dart`，`loadResumablePractice`）—— title / progressLabel / answeredLabel；**不编"上次得分"**（草稿没存分数；mockup 的「上次 78 分」仅示意）。
- 四阶卡进度：`_progressOf(mode)`（`output_home.dart:286-297`，来自 drill_logs 的 `DrillSummary`）。
- 待办：`_dueWords`（`DatabaseService.getDueReviewCount`，`:90-95`）。
- 写译行 value：`_writes7d`（近 7 天写译篇数）或 总篇数（`getWritingLogs`），二选一；若只做静态标题可直接不显示 value（**该行仍是 RfListRow，不加新查询**）。
- 不新增/不改：`exercise_sets/output_attempts/rubrics` 结构、`dbVersion`、Hive 键；`paper_kit` 深色一行不动。

---

## 7. 迁移顺序与验证点（每步可独立回滚）

**Step 0 · 前置依赖：`rf_kit` 生产化**（owner：D/设计系统线，output 线只等它）
- 从 `test/v232_design_mockup_render_test.dart` 移出全部 `Rf*` 组件（Font/Gap/Colors/PageShell/CircleAction/SectionTitle/Card/HeroCard/ListRow/Primary/Secondary/Tertiary）→ `lib/widgets/rf_kit.dart`；`paper` 参数接 `paperThemeOf` 令牌（纸面 light/dark 双档），`dark` 默认取 `Theme.of(context).brightness`。
- 验证：新增 `test/rf_kit_test.dart`（组件 smoke + 浅/深颜色断言 + 12px 字号下限），`bash tool/lockrun.sh test test/v232_design_mockup_render_test.dart --no-pub` 不动（P1 证据保留），analyze 0/0。

**Step 1 · 输出首页换骨架**（单文件：`output_home.dart`）
- 按 §1 + §2 改：`RfPageShell(paper)` + RfHeroCard + RfSectionTitle×3 + RfCard(阶卡×4、行组×2)，删 D1-D8 段与方法。
- 验证：
  - `test/output_impl_render_test.dart`：`输出首页` 测试改为新结构（浅/深），**删除「练习中心弹层」测试 + 从 `outputImplRenderFiles` 删 `output-impl-practice-center.png`**；
  - 新增 `test/output_home_ia_test.dart`：①可点入口数 = 9；②同一目的地唯一（按 NavigationObserver/push 计数）；③Hero 有草稿/无草稿两态；④点击「写译批改/写译记录/题库/复习到期」分别 push 预期路由；⑤无 sheet 弹出（点完不出现 BottomSheet）；
  - `bash tool/lockrun.sh test test/practice_flow_test.dart test/output_draft_test.dart --no-pub` 保持绿。

**Step 2 · 练习中心（setup 页）+ 自定义入口**（`practice_setup_screen.dart`）
- 页头换 `RfPageShell(title:'练习中心')`、删 `PaperTitle`、加 03 自定义行（仅 word/sentence）、把 `_openPlan` 迁入本页（`DrillMode` 映射）。
- 验证：`output_impl_render_test.dart` 的 setup 浅/深图更新（无溢出、底部 CTA 不遮最后一项）；新增 widget test：`PracticeSetupScreen(tier:sentence)` → 点「自定义练习计划」→ 断言 `DrillPlanScreen.initialMode == DrillMode.translation`；pop 回 setup。

**Step 3 · 清理 + 全量回归**
- 删无用 import/字段（`_writes7d` 若不用、`DrillPlanScreen`、`appPush`）；更新 `docs/04-2026-11下_.../前端/输出/四阶练习/OUTPUT-IMPLEMENT.md` 渲染清单与入口说明。
- 验证：`bash tool/lockrun.sh analyze --no-pub lib` **0 error/0 warning**；`bash tool/lockrun.sh test --no-pub -j 1` 全量（重点：`output_impl_render_test` / `practice_flow_test` / `output_draft_test` / `output_paper_meta_test` / `theme_test`）；重出 7 屏浅 + 7 屏深（home/setup/answer/result/history/plan/write），首页前后对照 + 深浅对照各一套。

**Step 4 · 验收（设计文档 §5 口径）**
- 4 屏并排（输入/输出/词汇本/任务详情）页头同款；输出首页浅/深各 1 张；
- 入口计数表（本文件 §0）与点击路径清单；全屏 grep 无 <12px 非 badge 文本（`AppFont.tagStyle` 里 10.5 的日期眉标改 `RfFont.badge` 11）；
- 真机点一遍主路径：Hero 继续 → 四阶任一 → 写译批改/记录 → 题库 → 自定义计划，确认"无找不到/无两个入口"。

---

## 8. 风险与边界（实施时逐条核对）

1. **不要动 `paper_kit` 深色**：v2.31 已修好的 `PaperPalette` light/dark、`paperThemeOf` 的 cardTheme/textTheme/appBarTheme/bottomSheetTheme 全部保留；本版只换 `output_home` 骨架与入口。`RfPageShell(paper:true)` 的底色/卡片色**必须**取 `paperThemeOf` 的 `V4Skin` 令牌，不得新写 `Color(0xFFF...)`（`theme_test` 新闸门会红）。
2. **深色不要再造混搭**：`output_home.dart:322-329` 的 `Scaffold.backgroundColor + ColoredBox(paper bg)` 是 v2.31 修"深底浅纸"的关键，换成 `RfPageShell` 时保持"整页一个 paper 底色"，别把 Scaffold 留在纸面主题外。
3. **现有测试会红的地方（要同步改）**：
   - `test/output_impl_render_test.dart:530-539`「练习中心弹层」测试与 `:673+` `outputImplRenderFiles` 里的 `output-impl-practice-center.png`；
   - 首页渲染测试（结构变化 → 图必须重出）；
   - 全库 grep：`'练习中心'`/`'真题练'` 等旧文案只在历史 preview/mockup 测试中出现（`test/output_preview_render_test.dart`、`test/ui_v4_preview_test.dart`、`test/v232_design_mockup_render_test.dart`）——**历史 mockup 不动**，只改当前生产对应的 `output_impl_render_test.dart`。
4. **§5「输出 ≤7 入口」口径冲突**：目标结构按 mockup 是 **9 个可点元素**（Hero+4 卡+待办 1+写译 3），但**唯一目的地 = 7**。建议验收用"唯一目的地 ≤7 + 同一动作仅 1 入口"，可点元素 9 记录在案；若坚持"可点 ≤7"，唯一可行是「写译与复盘」3 行合成 1 行入口 → 二级页（多一层，不做）。
5. **Hero 无草稿 fallback 不能新增练习入口**：CTA 只能滚动到四阶区 / 打开第 1 阶出题页二者选一，推荐滚动（保持"4 卡唯一入口"）。
6. **旧计划页文案**：`DrillPlanScreen` 顶部眉标「练习中心 · 旧版计划」（`drill_plan_screen.dart:752` 的 `paperAppBar`）改成「练习中心 · 自定义」，避免"旧版"作为用户可见词；`paper_kit` 深色不动。
7. **不做**：不在本版做 `RfPageShell` 全 tab 迁移（输入/我的/助理由各自 owner）；不改输出内页（answer/result/history/plan/write）的纸面布局，只改首页与 setup 页头/加行。

---

## 9. 交付物清单（v2.32 实施时）

`lib/widgets/rf_kit.dart` + `test/rf_kit_test.dart`；`output_home.dart`（≈620 行，13→9 入口/6→2 形态）；`practice_setup_screen.dart`（RfPageShell 页头 + 03 自定义 + `_openPlan` 迁入）；新增 `test/output_home_ia_test.dart`（入口数/唯一目的地/Hero 两态/无 sheet）；更新 `test/output_impl_render_test.dart`（删 practice-center）+ 7 屏浅/深图重出；更新 `OUTPUT-IMPLEMENT.md` 渲染与入口表；点击路径清单（§0）+ 真机验收记录。
