/// 助理「今天做什么」每日计划 · **纯逻辑**（v2.40）。
///
/// 用户 2026-12-16 下午原话：「助理页的今天做什么、今天的事也不支持清空刷新，没有
/// 更新、现在永远都是一大堆堆积的单词任务在那摆着，越堆越多，压根不是每日任务，
/// 而且『今天做什么』的显示也很烂，字体显示了一点点后面就省略了，ui 利用率很低。」
///
/// 本文件只放不碰 DB/Hive 的规则（可单测）：
/// - [buildTodayPlan]：建议池 → 今天任务输入。最多 [kTutorPlanMaxTasks] 条；同标题/
///   同 kind+标题去重；[keepTasks]（今天已保留的自建/已完成/已跳过）：
///   * 未完成自建 / 已完成（done）的同名建议**不再派**（不重复）；
///   * 已跳过（skipped）的同名建议**排后**：优先换别的，不够才补（清空后换一批仍能
///     重新有任务，但尽量不把刚跳过的原样端回来）；
/// - [dailySuggestions]：今日计划口径的建议 —— 复习任务按每日可承受量限流（最多
///   先清 [kTutorPlanReviewCap] 个到期词，标题「先复习 30 个到期词」；剩余只在
///   理由里如实说「还有 712 个留到之后再清」；due=0 不出复习任务）；其它分支沿用
///   `suggestTutorTasks`；
/// - 数据结构 [TutorPlanTask] / [TutorPlanOutcome] 与状态判断（[tutorTaskStatusOf]
///   / [isOpenTutorTaskRow]）。
///
/// 生命周期编排（ensure / refresh / clear / expire 的 DB+Hive 实现）在
/// `tutor_daily_plan_store.dart`（`TutorDailyPlan`），它再导出本文件。
library;

import 'tutor_insights.dart';

/// 今天计划最多几条**未完成**任务（自建未完成也占名额）。
const int kTutorPlanMaxTasks = 5;

/// 每日先清的到期词上限：30 个 ≈ 3 分钟（约 6 秒/词）；再多的只在理由里如实说明。
const int kTutorPlanReviewCap = 30;

/// Hive：最近一次自动排 / 手动换批的日期（yyyy-MM-dd）。
const String kTutorPlanDayKey = 'tutor_plan_day';

/// Hive：用户今天点过「清空」的日期（yyyy-MM-dd）——当天不再自动回填。
const String kTutorPlanClearedKey = 'tutor_plan_cleared_day';

/// 一条「今天要做」的计划输入（由 [TaskSuggestion] 映射，纯数据）。
class TutorPlanTask {
  /// 任务类别（沿用 suggestion.action：review / placement / output / reading / prefs）。
  final String kind;
  final String title;
  final String reason;
  final int minutes;

  /// 开始后会跳去的板块（沿用 suggestion.action）。
  final String jump;
  final String goalTag;

  const TutorPlanTask({
    required this.kind,
    required this.title,
    required this.reason,
    required this.minutes,
    required this.jump,
    required this.goalTag,
  });

  Map<String, Object?> payload() => <String, Object?>{
        'reason': reason,
        'jump': jump,
        'jumpArg': null,
      };

  @override
  String toString() => 'TutorPlanTask($kind, $title, ${minutes}min)';
}

/// 一次计划操作的**如实结果**（页面据此提示 + 刷新列表）。
class TutorPlanOutcome {
  /// 今天全部任务（含已完成/已跳过，按 created_at 时间线顺序）。
  final List<Map<String, Object?>> todayTasks;

  /// 本次新插入的 auto 条数。
  final int inserted;

  /// refresh 删掉的旧未完成 auto 条数。
  final int deleted;

  /// clear 置为 skipped 的条数。
  final int skipped;

  /// 本次跨天结算为 expired 的条数。
  final int expired;

  const TutorPlanOutcome({
    this.todayTasks = const <Map<String, Object?>>[],
    this.inserted = 0,
    this.deleted = 0,
    this.skipped = 0,
    this.expired = 0,
  });

  /// 今天还没做完的任务（pending/active）——「今天做什么」列表只显示这些。
  List<Map<String, Object?>> get openTasks => todayTasks
      .where((Map<String, Object?> r) => isOpenTutorTaskRow(r))
      .toList(growable: false);

  /// 今天是否仍有未完成任务。
  bool get hasOpen => openTasks.isNotEmpty;
}

/// 任务行状态（旧数据没写 status 时按 done_at 推断）。
String tutorTaskStatusOf(Map<String, Object?> row) =>
    '${row['status'] ?? (row['done_at'] != null ? 'done' : 'pending')}';

/// 任务行是否「未完成」（pending/active）。
bool isOpenTutorTaskRow(Map<String, Object?> row) {
  final String s = tutorTaskStatusOf(row);
  return s == 'pending' || s == 'active';
}

// ═══════════════════════════════════════════════════════════════════
// 建议 → 今天任务输入（纯函数）
// ═══════════════════════════════════════════════════════════════════

String _titleKey(String raw) => raw.trim().toLowerCase();

String _pairKey(String kind, String title) =>
    '${kind.trim().toLowerCase()}|${_titleKey(title)}';

/// 把建议池映射成今天的计划（纯函数，可单测）。
///
/// - 最多 [max] 条；同标题或同 kind+标题只留一条；
/// - [keepTasks] = 今天已保留的任务（自建 / 已完成 / 已跳过）：
///   * 未完成（自建）与已完成（done）的同名建议**不再派**（不重复）；
///   * 已跳过（skipped）的同名建议**排到后面**：优先换别的建议，不够 max 时再补
///     （清空后点「换一批」仍能重新有任务，但尽量先给没跳过的）。
List<TutorPlanTask> buildTodayPlan(
  List<TaskSuggestion> suggestions, {
  int max = kTutorPlanMaxTasks,
  Iterable<Map<String, Object?>> keepTasks =
      const <Map<String, Object?>>[],
}) {
  if (max <= 0) return const <TutorPlanTask>[];
  final Set<String> keepTitles = <String>{};
  final Set<String> keepPairs = <String>{};
  final Set<String> softTitles = <String>{};
  final Set<String> softPairs = <String>{};
  for (final Map<String, Object?> row in keepTasks) {
    final String title = _titleKey('${row['title'] ?? ''}');
    if (title.isEmpty) continue;
    final String kind = '${row['kind'] ?? ''}';
    final String status = tutorTaskStatusOf(row);
    if (status == 'skipped' || status == 'expired') {
      softTitles.add(title);
      softPairs.add(_pairKey(kind, title));
    } else {
      // pending / active（自建也会保留）/ done：今天已经做过或正在做 → 不再派
      keepTitles.add(title);
      keepPairs.add(_pairKey(kind, title));
    }
  }
  final Set<String> seenTitles = <String>{};
  final Set<String> seenPairs = <String>{};
  final List<TutorPlanTask> out = <TutorPlanTask>[];
  final List<TaskSuggestion> softLater = <TaskSuggestion>[];

  bool blockedHard(TaskSuggestion s) =>
      keepTitles.contains(_titleKey(s.title)) ||
      keepPairs.contains(_pairKey(s.action, s.title));

  void take(TaskSuggestion s) {
    final String t = _titleKey(s.title);
    final String p = _pairKey(s.action, s.title);
    if (t.isEmpty || seenTitles.contains(t) || seenPairs.contains(p)) return;
    seenTitles.add(t);
    seenPairs.add(p);
    out.add(TutorPlanTask(
      kind: s.action,
      title: s.title.trim(),
      reason: s.reason,
      minutes: s.minutes,
      jump: s.action,
      goalTag: s.goalTag,
    ));
  }

  // 第一轮：没做过、也没被跳过的建议（优先级顺序）
  for (final TaskSuggestion s in suggestions) {
    if (out.length >= max) break;
    if (blockedHard(s)) continue;
    final bool soft = softTitles.contains(_titleKey(s.title)) ||
        softPairs.contains(_pairKey(s.action, s.title));
    if (soft) {
      softLater.add(s);
      continue;
    }
    take(s);
  }
  // 第二轮：被跳过的同名建议排后（优先换别的，不够再补）
  for (final TaskSuggestion s in softLater) {
    if (out.length >= max) break;
    take(s);
  }
  return out;
}

/// 今日计划口径的建议：复习任务按每日可承受量限流（[kTutorPlanReviewCap]），
/// 其它分支与 `suggestTutorTasks` 一致；池子拉满（不只取 4 条）供"换一批/去重"挑选。
List<TaskSuggestion> dailySuggestions(InsightSource source) =>
    suggestTutorTasks(source, max: 32, maxReviewWords: kTutorPlanReviewCap);
