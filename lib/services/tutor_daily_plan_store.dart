/// 助理「今天做什么」每日计划 · **生命周期编排**（DB + Hive；v2.40）。
///
/// 规则/纯函数在 `tutor_daily_plan.dart`（本文件再导出）。旧实现
/// （`tutor_home._refresh`）的根因：只要今天任务为空就插 4 条 suggestion ——
/// 没有「今天已排过」标记、没有并发保护（重复堆）、旧 pending 永不结算（跨天越积
/// 越多）、复习任务标题用全量 due（「复习 742 个到期词」根本做不完）。
///
/// 这里把「今天计划」的生命周期收成一处（页面只调用、不自己算）：
/// - [TutorDailyPlan.ensureTodayPlan]：首次进今天最多自动排一次（Hive
///   `tutor_plan_day` 标记 + 并发 in-flight 合并；已有今天任务（含自建/已完成/
///   已跳过）不插；写库失败不写标记，可重试）；
/// - [TutorDailyPlan.refreshTodayPlan]（换一批）：删今天未完成的 **auto** 任务，
///   保留自建 custom 与已完成/已跳过；按**当前真实数据**重算建议后补齐（未完成最多
///   [kTutorPlanMaxTasks] 条，同标题/同 kind 去重；已完成/自建不重复派，跳过的优先
///   换别的、不够再补）；
/// - [TutorDailyPlan.clearTodayPlan]（清空）：今天未完成（pending/active，auto+custom）
///   置 `skipped`（保留审计/复盘；已完成保留），写「今天已清空」标记 → 之后 ensure
///   不回填；
/// - [TutorDailyPlan.expirePastPlans]（跨天）：昨天及更早仍 pending/active 的任务
///   结算为 `expired`；不动今天、不动 done/skipped（防旧任务永久堆积）。
///
/// DB 只用 [DatabaseService] 既有方法（**不新增表/不改 schema**），标记走 Hive
/// settings box。测试：`test/v240_tutor_daily_plan_test.dart`。
library;

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:hive_flutter/hive_flutter.dart';

import '../config/constants.dart';
import 'database.dart';
import 'tutor_daily_plan.dart';
import 'tutor_insights.dart';
import 'tutor_snapshot.dart';

export 'tutor_daily_plan.dart';

/// 助理每日计划服务（静态入口；并发保护是进程级的，同一天只跑一次）。
class TutorDailyPlan {
  TutorDailyPlan._();

  static Future<TutorPlanOutcome>? _ensureInFlight;
  static Future<TutorPlanOutcome>? _refreshInFlight;
  static Future<TutorPlanOutcome>? _clearInFlight;

  /// 测试用：清掉进程内并发保护（不碰 Hive/DB）。
  static void resetInFlightForTest() {
    _ensureInFlight = null;
    _refreshInFlight = null;
    _clearInFlight = null;
  }

  /// 测试用：是否还有 ensure/refresh/clear 在跑（含"在 fake-async zone 发起、
  /// 续体还没被 pump 推进"的那次）。测试在 `runAsync` 里直接查库/调服务前先用
  /// `settleTutor` 等到它为 false，避免跨 zone 等同一个 Future 死锁。
  @visibleForTesting
  static bool get hasInFlightForTest =>
      _ensureInFlight != null || _refreshInFlight != null || _clearInFlight != null;

  /// 测试用：轮询等到没有 in-flight 计划操作（在测试区/真实区都可 await；
  /// fake-zone 下仍需外部 pump 推进续体，通常配合 `settleTutor` 条件使用）。
  @visibleForTesting
  static Future<void> waitForIdleForTest() async {
    while (hasInFlightForTest) {
      await Future<void>.delayed(const Duration(milliseconds: 8));
    }
  }

  /// 测试用：清掉「已排过 / 已清空」标记。
  static Future<void> clearMarkersForTest() async {
    final Box<dynamic>? box = _settingsBox();
    if (box == null) return;
    try {
      await box.delete(kTutorPlanDayKey);
      await box.delete(kTutorPlanClearedKey);
    } catch (e) {
      debugPrint('ReadFlow 清理助理计划标记失败: $e');
    }
  }

  /// 今天是否被用户清空过（空态文案用；纯读 Hive 标记）。
  static bool isTodayCleared({DateTime? now}) {
    final DateTime at = now ?? DateTime.now();
    return _marker(kTutorPlanClearedKey) == _dateKey(at);
  }

  /// 今天是否已自动排过（诊断/测试用）。
  static bool isTodayPlanned({DateTime? now}) {
    final DateTime at = now ?? DateTime.now();
    return _marker(kTutorPlanDayKey) == _dateKey(at);
  }

  /// 当前今天的任务行（created_at 时间线顺序，含已完成/已跳过）。
  static Future<List<Map<String, Object?>>> todayTasks({DateTime? now}) =>
      DatabaseService.getTutorTasks(now ?? DateTime.now());

  /// 把最新今天的任务行套回已组装好的 dashboard（页面据此更新 hero/复盘口径）。
  static TutorDashboard withTodayTasks(
    TutorDashboard dash,
    List<Map<String, Object?>> todayTasks,
  ) =>
      TutorDashboard(
        snapshot: dash.snapshot,
        prefs: dash.prefs,
        source: dash.source,
        insights: dash.insights,
        suggestions: dash.suggestions,
        review: dash.review,
        todayTasks: todayTasks,
        reviewStats: dash.reviewStats,
        outputStats: dash.outputStats,
      );

  /// **首次进今天最多自动排一次**（换一批/清空之外的加载路径都走它）。
  ///
  /// 顺序：跨天结算 → 已有今天任务则原样返回 → 今天已排过/已清空则不动 →
  /// 按当前数据排一次（≤[kTutorPlanMaxTasks] 条）→ 全部写成功才记「今天已排过」。
  /// 并发调用（同进程）共享同一个 Future，只插一份。
  static Future<TutorPlanOutcome> ensureTodayPlan({
    DateTime? now,
    InsightSource? source,
    List<TaskSuggestion>? suggestions,
  }) {
    final Future<TutorPlanOutcome>? running = _ensureInFlight;
    if (running != null) return running;
    late final Future<TutorPlanOutcome> future;
    future = _ensureImpl(now: now, source: source, suggestions: suggestions)
        .whenComplete(() {
      if (identical(_ensureInFlight, future)) _ensureInFlight = null;
    });
    _ensureInFlight = future;
    return future;
  }

  static Future<TutorPlanOutcome> _ensureImpl({
    DateTime? now,
    InsightSource? source,
    List<TaskSuggestion>? suggestions,
  }) async {
    final DateTime at = now ?? DateTime.now();
    final int expired = await expirePastPlans(now: at);
    final String today = _dateKey(at);
    final List<Map<String, Object?>> rows = await _todayRows(at);
    if (rows.isNotEmpty) {
      return TutorPlanOutcome(todayTasks: rows, expired: expired);
    }
    if (_marker(kTutorPlanDayKey) == today ||
        _marker(kTutorPlanClearedKey) == today) {
      return TutorPlanOutcome(expired: expired);
    }
    final List<TaskSuggestion> pool = await _resolveSuggestions(
      now: at,
      source: source,
      suggestions: suggestions,
    );
    final List<TutorPlanTask> plan = buildTodayPlan(pool, max: kTutorPlanMaxTasks);
    final int inserted = await _insertPlan(at, plan);
    // 全部写成功（含"本来就没建议可排"）才记；写失败不标记 → 下次可重试
    if (inserted == plan.length) {
      await _writeMarker(kTutorPlanDayKey, today);
    }
    final List<Map<String, Object?>> next = await _todayRows(at);
    return TutorPlanOutcome(todayTasks: next, inserted: inserted, expired: expired);
  }

  /// **换一批 / 刷新**：按当前真实数据重排今天。
  ///
  /// 删今天未完成的 auto；保留自建 custom 与已完成/已跳过；重算建议并补齐空位
  /// （未完成总数 ≤ [kTutorPlanMaxTasks]；已完成/自建同名不再派；跳过的优先换别的）。
  /// 同一时间只跑一次；并发调用共享同一个 Future。
  static Future<TutorPlanOutcome> refreshTodayPlan({
    DateTime? now,
    InsightSource? source,
    List<TaskSuggestion>? suggestions,
  }) {
    final Future<TutorPlanOutcome>? running = _refreshInFlight;
    if (running != null) return running;
    late final Future<TutorPlanOutcome> future;
    future = _refreshImpl(now: now, source: source, suggestions: suggestions)
        .whenComplete(() {
      if (identical(_refreshInFlight, future)) _refreshInFlight = null;
    });
    _refreshInFlight = future;
    return future;
  }

  static Future<TutorPlanOutcome> _refreshImpl({
    DateTime? now,
    InsightSource? source,
    List<TaskSuggestion>? suggestions,
  }) async {
    final DateTime at = now ?? DateTime.now();
    final int expired = await expirePastPlans(now: at);
    final String today = _dateKey(at);
    final List<Map<String, Object?>> rows = await _todayRows(at);

    // ① 删今天未完成的 auto（保留 custom / done / skipped）
    int deleted = 0;
    final List<Map<String, Object?>> kept = <Map<String, Object?>>[];
    for (final Map<String, Object?> r in rows) {
      final String origin = '${r['origin'] ?? 'auto'}'.trim();
      if (isOpenTutorTaskRow(r) && origin != 'custom') {
        final Object? id = r['id'];
        if (id is int && id > 0) {
          final int n = await DatabaseService.deleteTutorTask(id);
          if (n > 0) deleted++;
        }
      } else {
        kept.add(r);
      }
    }

    // ② 空位 = 5 - 保留的未完成（自建未完成占名额；已完成/已跳过不占）
    final int openKept =
        kept.where((Map<String, Object?> r) => isOpenTutorTaskRow(r)).length;
    final int slots = kTutorPlanMaxTasks - openKept;
    final List<TutorPlanTask> plan = slots <= 0
        ? const <TutorPlanTask>[]
        : buildTodayPlan(
            await _resolveSuggestions(
              now: at,
              source: source,
              suggestions: suggestions,
            ),
            max: slots,
            keepTasks: kept,
          );
    final int inserted = await _insertPlan(at, plan);
    if (inserted == plan.length) {
      await _writeMarker(kTutorPlanDayKey, today);
      if (inserted > 0) await _clearMarker(kTutorPlanClearedKey);
    }
    final List<Map<String, Object?>> next = await _todayRows(at);
    return TutorPlanOutcome(
      todayTasks: next,
      inserted: inserted,
      deleted: deleted,
      expired: expired,
    );
  }

  /// **清空今天**：未完成（pending/active，无论 auto/custom）置 `skipped`
  /// （保留审计/复盘；已完成原样保留）；写「今天已清空」标记，之后 ensure 不回填，
  /// 只有换一批/自己加一条才会重新有任务。
  static Future<TutorPlanOutcome> clearTodayPlan({DateTime? now}) {
    final Future<TutorPlanOutcome>? running = _clearInFlight;
    if (running != null) return running;
    late final Future<TutorPlanOutcome> future;
    future = _clearImpl(now: now).whenComplete(() {
      if (identical(_clearInFlight, future)) _clearInFlight = null;
    });
    _clearInFlight = future;
    return future;
  }

  static Future<TutorPlanOutcome> _clearImpl({DateTime? now}) async {
    final DateTime at = now ?? DateTime.now();
    final String today = _dateKey(at);
    final List<Map<String, Object?>> rows = await _todayRows(at);
    int skipped = 0;
    for (final Map<String, Object?> r in rows) {
      if (!isOpenTutorTaskRow(r)) continue;
      final Object? id = r['id'];
      if (id is! int || id <= 0) continue;
      await DatabaseService.updateTutorTaskStatus(id, 'skipped');
      skipped++;
    }
    await _writeMarker(kTutorPlanClearedKey, today);
    // 也记「今天已排过」：即使这些行以后被手动删掉，今天也不会被自动回填
    await _writeMarker(kTutorPlanDayKey, today);
    final List<Map<String, Object?>> next = await _todayRows(at);
    return TutorPlanOutcome(todayTasks: next, skipped: skipped);
  }

  /// **跨天结算**：昨天及更早仍 pending/active 的任务 → `expired`（进复盘分母，
  /// 不再永久堆积）；今天不动、done/skipped 不动。返回本次结算条数。
  static Future<int> expirePastPlans({DateTime? now}) async {
    final DateTime at = now ?? DateTime.now();
    final DateTime todayStart = DateTime(at.year, at.month, at.day);
    int expired = 0;
    for (final String status in const <String>['pending', 'active']) {
      List<Map<String, Object?>> rows;
      try {
        rows = await DatabaseService.listTutorTasks(
          status: status,
          limit: 500,
        );
      } catch (_) {
        continue;
      }
      for (final Map<String, Object?> r in rows) {
        final String raw = '${r['plan_date'] ?? ''}'.trim();
        final DateTime? parsed = DateTime.tryParse(raw);
        if (parsed == null) continue;
        final DateTime day = parsed.isUtc ? parsed.toLocal() : parsed;
        if (!DateTime(day.year, day.month, day.day).isBefore(todayStart)) {
          continue; // 今天（或未来）不结算
        }
        final Object? id = r['id'];
        if (id is! int || id <= 0) continue;
        await DatabaseService.updateTutorTaskStatus(id, 'expired');
        expired++;
      }
    }
    return expired;
  }

  // ── 内部 ─────────────────────────────────────────────────────────

  static Future<List<Map<String, Object?>>> _todayRows(DateTime at) async {
    try {
      return await DatabaseService.getTutorTasks(at);
    } catch (_) {
      return const <Map<String, Object?>>[];
    }
  }

  static Future<List<TaskSuggestion>> _resolveSuggestions({
    required DateTime now,
    InsightSource? source,
    List<TaskSuggestion>? suggestions,
  }) async {
    if (suggestions != null) return suggestions;
    InsightSource? src = source;
    if (src == null) {
      try {
        src = (await TutorSnapshotService.load(now: now)).source;
      } catch (_) {
        src = null;
      }
    }
    if (src == null) return const <TaskSuggestion>[];
    return dailySuggestions(src);
  }

  static Future<int> _insertPlan(DateTime at, List<TutorPlanTask> plan) async {
    int inserted = 0;
    for (final TutorPlanTask t in plan) {
      try {
        final int id = await DatabaseService.insertTutorTask(
          planDate: at,
          kind: t.kind,
          title: t.title,
          targetMinutes: t.minutes,
          origin: 'auto',
          goalTag: t.goalTag,
          payload: t.payload(),
        );
        if (id > 0) inserted++;
      } catch (e) {
        debugPrint('ReadFlow 今日计划写任务失败: $e');
      }
    }
    return inserted;
  }

  static String _dateKey(DateTime at) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${at.year}-${two(at.month)}-${two(at.day)}';
  }

  static Box<dynamic>? _settingsBox() {
    try {
      if (!Hive.isBoxOpen(AppConstants.hiveBoxSettings)) return null;
      return Hive.box(AppConstants.hiveBoxSettings);
    } catch (_) {
      return null;
    }
  }

  static String? _marker(String key) {
    final Box<dynamic>? box = _settingsBox();
    if (box == null) return null;
    try {
      final Object? v = box.get(key);
      if (v == null) return null;
      final String s = '$v'.trim();
      return s.isEmpty ? null : s;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _writeMarker(String key, String day) async {
    final Box<dynamic>? box = _settingsBox();
    if (box == null) return;
    try {
      await box.put(key, day);
    } catch (e) {
      debugPrint('ReadFlow 写助理计划标记失败: $e');
    }
  }

  static Future<void> _clearMarker(String key) async {
    final Box<dynamic>? box = _settingsBox();
    if (box == null) return;
    try {
      await box.delete(key);
    } catch (e) {
      debugPrint('ReadFlow 清助理计划标记失败: $e');
    }
  }
}
