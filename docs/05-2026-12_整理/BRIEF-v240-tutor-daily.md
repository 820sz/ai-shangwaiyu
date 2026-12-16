# BRIEF · v2.40 助理「今天做什么」＝真正的每日任务（W4，b2-freewrite）

> 用户 2026-12-16 原话：「助理页的今天做什么、今天的事也不支持清空刷新，没有更新、现在永远都是一大堆堆积的单词任务在那摆着，越堆越多，压根不是每日任务，而且『今天做什么』的显示也很烂，字体显示了一点点后面就省略了，ui 利用率很低。」
> 计划：`PLAN-v2.40-2026-12-16.md` §3-W4。范围：助理首页 + 复盘页「今天的任务」+ 每日计划服务；不改 `database.dart`（需新 DB 方法报 Lead）、不改 `lib/widgets/rf/**`（公共 `RfListRow` 是单行截断的根源，本页改用自定义行，不动公共件）。

## 1 现状根因（已核实）

- `tutor_home.dart:_refresh`：`rows = dash.todayTasks`；只要 `rows.isEmpty && dash.suggestions.isNotEmpty` 就 `insertTutorTask(...)` 插 4 条 suggestion。**没有「今天已排过」标记、没有并发/重入保护**——多次触发/竞态可重复插入；完成后列表空时又可能回填；清空/换一批不存在。同件每轮 `_refresh` 都从 `TutorSnapshotService.load` 重读。
- 旧 pending/active 任务永不结算：`database.dart` 状态机已有 `pending/active ──次日未做──> expired` 的语义与统计（expired 进完成率分母），但没人触发；今天列表只查今天（`listTutorTasks(planDate:)`），但旧任务永久留在库里，复盘/统计越积越多。
- `suggestTutorTasks`（`tutor_insights.dart`）：复习任务标题 `复习 ${due} 个到期词`，分钟 `_reviewMinutes(due)` 有上限但标题用全量；due 很大时天天一个「复习 742 个到期词」的巨型任务，实际不可执行。
- 显示：`_taskRow` 用 `RfListRow`（`title maxLines:1` + `subtitle maxLines:1`，右侧 `trailingText` 分钟 + `RfPillButton`「开始」）→ 390dp 宽下标题只剩「复习 42 个到…」一点点；`_todayList` 取 5 条；信息密度低。
- 复盘页 `tutor_review_screen.dart` 的「今天的任务」只读 `dash.todayTasks`（04 段），没有清空/刷新入口。

## 2 新的每日计划语义（建议实现为 `lib/services/tutor_daily_plan.dart`，纯逻辑 + 注入依赖，便于测试）

建议 API（命名自定，保持可注入 DB/Hive/建议器）：

- `ensureTodayPlan(now, ...)`：首次进今天 → 最多自动排一次；用 Hive/box 记「`tutor_plan_day` = yyyy-MM-dd」（成功插入后写；失败不写，下次可重试）；**同进程并发只跑一次**（in-flight future / bool guard）；已有今天任务（含用户自建/已完成）不自动再插；返回今天任务。
- `refreshTodayPlan(now, ...)`（换一批/刷新）：
  - 删掉**今天未完成的 auto 任务**（`origin='auto'` 且 status ∈ pending/active）；**保留** today 的 custom 任务与已完成/已跳过任务；
  - 用**当前** `suggestTutorTasks`（或等价）重算，按 kind/标题去重后插入，缺的补上；总数 ≤5（含保留的 custom/已完成？建议「未完成最多 5 条」）；
  - 同一时间只跑一次；返回新 today 列表；不产生重复；
  - 由于 due 数/薄弱点/进度已变，新计划要体现当前真实数据。
- `clearTodayPlan(now, ...)`（清空）：把今天未完成（pending/active）任务——无论 auto/custom——置为 `skipped`（保留审计/复盘，已完成的保留），今天列表立刻为空；写「今天已清空/已排过」标记，**之后自动加载不得再回填**；只有用户点「换一批/刷新」或「自己加一条」才重新有任务。
- `expirePastPlans(now)`：加载时把 `plan_date < 今天 00:00` 仍 pending/active 的任务置为 `expired`（调用现有 `updateTutorTaskStatus` 或批量等价；不要动 done/skipped，不碰今天）；避免旧任务永久堆积。若 `DatabaseService` 无批量方法，逐条调用现有方法即可（需确认 `updateTutorTaskStatus` 写事件/审计是否适合；若需新 DB 方法先报 Lead）。
- `buildTodayPlan`（纯函数，可单测）：suggestions → 任务输入；**复习任务限流**：
  - 每日可承受复习量：如 `min(due, 30)`（约 3 分钟；或按用户 dailyMinutes 比例，简单稳定即可）；标题用「先复习 N 个到期词」（N ≤ 30），`minutes` 按 N 估（约 6 秒/词，最少 1 分钟）；reason 如实写「今天有 X 个到期，先清 N 个；还有 X−N 个留到之后再清」；due=0 不出复习任务；
  - 其他 suggestion 继续按 `suggestTutorTasks`（最多 4 条 + 兜底）；总条数 ≤5；同标题去重；
  - **只改「今天计划」的呈现口径**，不改 `suggestTutorTasks` 给其它调用方的默认行为（或加参数 `maxReviewWords` 默认保持旧值，由 daily plan 传 30；需检查 `tutor_briefing`/其他测试）。
- 保持 `TutorSnapshotService.load` 的 `todayTasks` 口径（今天）；首页 `_refresh` 改为调用新服务（ensure → refresh 状态 → load/expire → 更新 `_taskRows`）；复盘页进入/返回也走同一服务。

## 3 UI（先出真实渲染图给 Lead 看过再定稿）

1. **「今天做什么」段头**：标题（01 今天做什么）+ 右侧明确动作：`换一批`（或 `刷新`）与 `清空`（两个小按钮/胶囊，带图标或文字；不要藏进溢出菜单——用户要能一眼看到）。可加 `自己加一条` 入口（现有「更多」里也有，保留）。清空弹确认：说明「未完成的记为跳过，已完成保留；今天不再自动排任务」。
2. **任务行改自定义行**（不用 `RfListRow` 单行截断）：
   - 标题**完整显示**（换行 2–3 行，不省略；390dp 宽下「复习 30 个到期词」等必须全见；极长自定义标题可最多 3 行 + 合理省略，不出现一两个词就省略）；
   - 理由/依据（`payload.reason`）2 行，必要时可读完整（不挤占标题）；
   - 状态/分钟/主操作（开始/继续/加进今天）布局舒展、不挤标题；可参考 Rf 卡片条目语言（左侧完成圆点/图标、右侧小按钮），但不要照抄 `RfListRow` 的窄列；
   - 已完成/已跳过不在今日列表显示（现状如此）；空态：`今天还没有任务` + 「换一批」「自己加一条」（若清空后则提示「今天已清空，换一批或自己加一条」）。
   - 头部 `RfHeroCard`（今天有 N 件事 · 约 M 分钟）与列表不重复堆信息；清空/换一批后 hero 同步（若任务空则「今天还没有排任务」+ 到期词提示）。
3. **复盘页「今天的任务」**：同一批数据；提供同样「换一批/清空」或至少「清空」入口（用同一服务），展示任务状态；不要另写一套逻辑。
4. 渲染图（浅/深，390×844@2x）：`v240-tutor-today-{light,dark}.png`（有任务，标题完整）、`v240-tutor-today-cleared-{light,dark}.png`（清空后空态）、`v240-tutor-today-refreshed-{light,dark}.png`（换一批后，若可区分）；方案图可先放 `docs/ui-preview/plan/` 给 Lead 确认。用真实渲染测试/harness，不伪造。

## 4 测试（行为，按用户操作顺序；注入假 DB/Hive/建议器或真实 sqflite 视现有测试风格）

- 新 `test/v240_tutor_daily_plan_test.dart`（纯逻辑/服务）：
  - 首次 ensure 插 4–5 条；再次 ensure 不重复；并发两次 ensure 只插一份；
  - due 很大（如 742）→ 复习任务标题为限流后数量（如「先复习 30 个到期词」），reason 提及剩余；due=0 不出复习任务；分钟合理；
  - clear：未完成全部 skipped、今天列表空、标记写入；再 ensure 不回填；已完成保留；
  - refresh：删旧 auto 未完成、保留 custom/已完成、按当前数据重生成、不重复；连续 refresh 两次不叠加；
  - expire：昨天 pending → expired；今天不动；done/skipped 不动。
- 新 `test/v240_tutor_home_test.dart`（或现有 `tutor_pages_test` 扩展）：
  - 首页显示任务（标题不截断可用文本内容/宽度断言或渲染图复核）；点「清空」→ 确认 → 列表空、显示空态、不自动回填；
  - 点「换一批」→ 任务变化（假数据/注入）；「自己加一条」仍工作；
  - 复盘页入口/今天任务区正常。
- 保留 `tutor_briefing_test`、`tutor_insights_test`、`tutor_engine_test`、`tutor_pages_test`（按新口径更新必要断言，不删行为）。
- `theme_test`、`ui_copy_lint_test` 必过；`analyze lib` 0 error/0 warning。

## 5 边界与验收

- 不改 `lib/widgets/rf/**`（`RfListRow` 保持单行；本页自定义行）、`database.dart`（缺方法报 Lead）、`pubspec.yaml`、材料/阅读器/听力文件。
- 验收：
  - [ ] 清空/刷新按钮在首页一眼可见、点了有明确反馈；清空不回填；换一批真的更新且不堆叠；
  - [ ] 旧未完成不永久堆积（跨天 expired）；复习任务按每日可承受量限流；不再出现一天多份重复任务；
  - [ ] 390dp 宽标题完整可读、无「一点点就省略」；UI 利用率提升；空态/加载/错误不崩；
  - [ ] 浅/深渲染图亲眼过；测试与 analyze 通过；新文件 ≤20KB；不 commit。
- 交付消息：文件、测试命令与结果、渲染图路径、给 Lead 的复核点、任何对 `database.dart` 的需求。
