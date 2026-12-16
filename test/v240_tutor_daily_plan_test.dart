import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/database.dart';
import 'package:readflow/services/tutor_daily_plan.dart';
import 'package:readflow/services/tutor_daily_plan_store.dart';
import 'package:readflow/services/tutor_insights.dart';

import 'v240_tutor_home_harness.dart';

/// v2.40 助理「今天做什么」每日计划：**纯逻辑 + 真实 DB/Hive 生命周期**。
///
/// 旧实现（`tutor_home._refresh`）只要空就插 suggestion：无「今天已排过」标记 →
/// 重复堆；旧 pending 永不结算 → 跨天越积越多；复习任务用全量 due（742 个）。
/// 这里逐条钉：
/// ① 复习限流（≤30 词、标题「先复习 30 个到期词」、剩余只在理由里、due=0 不出）；
/// ② buildTodayPlan（同标题/同 kind 去重、≤max、已完成/自建不重复派、跳过的排后）；
/// ③ ensure：首进今天排一次、再次不重复、并发只插一份、跨天旧任务 expired；
/// ④ clear：未完成（auto+custom）→ skipped、已完成保留、不回填、换一批能回来；
/// ⑤ refresh：删旧未完成 auto、保留自建/已完成、按当前数据重生成、不叠加。
void main() {
  late Directory tmp;
  final DateTime now = DateTime(2026, 12, 16, 10, 0);

  setUp(() async {
    tmp = await setUpTutorEnv();
  });

  tearDown(() async {
    await tearDownTutorEnv(tmp);
  });

  TaskSuggestion s(String title, String action,
          {String reason = '真实理由', int minutes = 5, String goalTag = 'vocab'}) =>
      TaskSuggestion(
        title: title,
        reason: reason,
        minutes: minutes,
        action: action,
        goalTag: goalTag,
      );

  // 数据丰富：due 742（限流后 30）、无词量基线、输出 0 次、时态薄弱、在读写 1 篇、
  // 没设每日时长 → 6 条建议（每日计划取前 5）。
  const InsightSource rich = InsightSource(
    dueWords: 742,
    outputAttempts30d: 0,
    writeLogs30d: 0,
    errorTagCounts: <String, int>{'时态': 8},
    materialsReading: 1,
    dailyMinutes: null,
    streakDays: 0,
  );

  List<TaskSuggestion> richSuggestions() => dailySuggestions(rich);

  group('复习任务限流（每日可承受量）', () {
    test('due=742 → 标题「先复习 30 个到期词」/3 分钟；剩余只在理由里如实说', () {
      final List<TaskSuggestion> all = dailySuggestions(rich);
      final TaskSuggestion review =
          all.firstWhere((TaskSuggestion t) => t.goalTag == 'vocab');
      expect(review.title, '先复习 30 个到期词');
      expect(review.minutes, 3);
      expect(review.reason, contains('742 个词到期'));
      expect(review.reason, contains('先清 30 个'));
      expect(review.reason, contains('712 个留到之后再清'));
      expect(review.action, TutorActionJumps.review);
      // 每日计划池其余分支照旧：速测 / 写一段 / 时态专项 / 泛读
      expect(all.map((TaskSuggestion t) => t.title), containsAll(<String>[
        '做一次词汇量速测',
        '写一段:中译英回译或写 3 句',
        '针对「时态」练 5 句改写',
        '把在读的 1 篇各读 10 分钟',
      ]));
    });

    test('due=12（≤30）→ 先复习 12 个到期词；due=0 不出复习任务', () {
      final List<TaskSuggestion> s12 = dailySuggestions(const InsightSource(
        dueWords: 12,
        vocabEstimate: 4200,
        outputAttempts30d: 5,
        writeLogs30d: 5,
        materialsFinished30d: 1,
        dailyMinutes: 30,
        streakDays: 3,
      ));
      final TaskSuggestion r12 =
          s12.firstWhere((TaskSuggestion t) => t.goalTag == 'vocab');
      expect(r12.title, '先复习 12 个到期词');
      expect(r12.minutes, 2);
      expect(r12.reason, isNot(contains('留到之后')));

      final List<TaskSuggestion> s0 = dailySuggestions(const InsightSource(
        dueWords: 0,
        vocabEstimate: 4200,
        outputAttempts30d: 5,
        writeLogs30d: 5,
        materialsFinished30d: 1,
        dailyMinutes: 30,
        streakDays: 3,
      ));
      expect(s0.any((TaskSuggestion t) => t.goalTag == 'vocab'), isFalse);
      expect(s0.any((TaskSuggestion t) => t.title.contains('到期词')), isFalse);
    });

    test('不传 maxReviewWords 的旧调用方行为不变（全量 due）', () {
      final List<TaskSuggestion> legacy =
          suggestTutorTasks(const InsightSource(dueWords: 742));
      expect(legacy.first.title, '复习 742 个到期词');
      expect(legacy.first.reason, contains('今天有 742 个词到期'));
      expect(legacy.first.minutes, 75);
    });
  });

  group('buildTodayPlan（纯函数）', () {
    test('同标题/同 kind+标题去重；≤max；max=0 → 空', () {
      final List<TaskSuggestion> pool = <TaskSuggestion>[
        s('A', 'review'),
        s('B', 'output'),
        s('A', 'output'), // 同标题
        s('C', 'reading'),
        s('D', 'prefs'),
      ];
      expect(
        buildTodayPlan(pool, max: 3).map((TutorPlanTask t) => t.title),
        <String>['A', 'B', 'C'],
      );
      expect(
        buildTodayPlan(pool, max: 9).map((TutorPlanTask t) => t.title),
        <String>['A', 'B', 'C', 'D'],
      );
      expect(buildTodayPlan(pool, max: 0), isEmpty);
    });

    test('已完成 / 未完成自建的同名建议不再派（不重复）', () {
      final List<TaskSuggestion> pool = <TaskSuggestion>[
        s('A', 'review'),
        s('B', 'output'),
        s('C', 'reading'),
        s('D', 'prefs'),
      ];
      final List<TutorPlanTask> plan = buildTodayPlan(
        pool,
        keepTasks: <Map<String, Object?>>[
          <String, Object?>{'title': 'B', 'kind': 'output', 'status': 'done'},
          <String, Object?>{'title': 'C', 'kind': 'reading', 'status': 'pending', 'origin': 'custom'},
        ],
      );
      expect(plan.map((TutorPlanTask t) => t.title), <String>['A', 'D']);
    });

    test('已跳过的同名建议排后：优先换别的，不够 max 才补', () {
      final List<Map<String, Object?>> skippedA = <Map<String, Object?>>[
        <String, Object?>{'title': 'A', 'kind': 'review', 'status': 'skipped'},
      ];
      expect(
        buildTodayPlan(
          <TaskSuggestion>[s('A', 'review'), s('B', 'output'), s('C', 'reading')],
          max: 2,
          keepTasks: skippedA,
        ).map((TutorPlanTask t) => t.title),
        <String>['B', 'C'],
      );
      expect(
        buildTodayPlan(
          <TaskSuggestion>[s('A', 'review'), s('B', 'output')],
          max: 2,
          keepTasks: skippedA,
        ).map((TutorPlanTask t) => t.title),
        <String>['B', 'A'],
      );
    });
  });

  group('ensureTodayPlan：每日最多自动排一次', () {
    test('首进今天按当前数据排 5 条（复习 30 个在前）；再次 ensure 不重复', () async {
      final TutorPlanOutcome first = await TutorDailyPlan.ensureTodayPlan(
        now: now,
        suggestions: richSuggestions(),
      );
      expect(first.inserted, 5);
      expect(first.openTasks.map((Map<String, Object?> r) => r['title']), <String>[
        '先复习 30 个到期词',
        '做一次词汇量速测',
        '写一段:中译英回译或写 3 句',
        '针对「时态」练 5 句改写',
        '把在读的 1 篇各读 10 分钟',
      ]);
      expect(first.openTasks.first['target_minutes'], 3);
      expect(first.openTasks.first['origin'], 'auto');
      expect(TutorDailyPlan.isTodayPlanned(now: now), isTrue);

      final TutorPlanOutcome again = await TutorDailyPlan.ensureTodayPlan(
        now: now,
        suggestions: richSuggestions(),
      );
      expect(again.inserted, 0, reason: '同一天第二次 ensure 不能重复插');
      expect(again.todayTasks.length, 5);
      final List<Map<String, Object?>> rows =
          await DatabaseService.getTutorTasks(now);
      expect(rows.length, 5, reason: 'DB 里确实只有 5 条');
    });

    test('并发两次 ensure 共享一次执行：只插一份', () async {
      final List<Future<TutorPlanOutcome>> calls = <Future<TutorPlanOutcome>>[
        TutorDailyPlan.ensureTodayPlan(now: now, suggestions: richSuggestions()),
        TutorDailyPlan.ensureTodayPlan(now: now, suggestions: richSuggestions()),
      ];
      final List<TutorPlanOutcome> out = await Future.wait(calls);
      expect(out[0].inserted, 5);
      expect(identical(calls[0], calls[1]), isTrue, reason: '同进程并发合并为同一个 Future');
      final List<Map<String, Object?>> rows =
          await DatabaseService.getTutorTasks(now);
      expect(rows.length, 5, reason: '并发不能插出 10 条');
    });

    test('已有今天任务（自建/已完成）→ 不自动再插', () async {
      await seedTask(now,
          kind: 'custom', title: '背 20 个单词', minutes: 15, origin: 'custom');
      final TutorPlanOutcome out = await TutorDailyPlan.ensureTodayPlan(
        now: now,
        suggestions: richSuggestions(),
      );
      expect(out.inserted, 0);
      expect(out.todayTasks.length, 1);
      expect(out.todayTasks.single['title'], '背 20 个单词');
    });

    test('跨天：昨天 pending/active 结算为 expired；今天自动排不受影响', () async {
      final DateTime y = DateTime(2026, 12, 15, 9, 0);
      final int yPending = await seedTask(y,
          kind: 'review', title: '昨天的复习', minutes: 3);
      final int yActive = await seedTask(y,
          kind: 'output', title: '昨天写了一半', minutes: 10, status: 'active');
      final TutorPlanOutcome out = await TutorDailyPlan.ensureTodayPlan(
        now: now,
        suggestions: richSuggestions(),
      );
      expect(out.expired, 2);
      expect(out.inserted, 5);
      final List<Map<String, Object?>> all =
          await DatabaseService.listTutorTasks(limit: 50);
      String statusOf(int id) => '${all.firstWhere((Map<String, Object?> r) => r['id'] == id)['status']}';
      expect(statusOf(yPending), 'expired');
      expect(statusOf(yActive), 'expired', reason: '昨天进行中的也算过期（第二天不续命）');
      expect(out.openTasks.every((Map<String, Object?> r) => '${r['plan_date']}'.startsWith('2026-12-16')), isTrue);
    });
  });

  group('clearTodayPlan：清空（记为跳过、不回填）', () {
    test('未完成 auto+custom → skipped；已完成保留；列表空；ensure 不回填；换一批可回来', () async {
      final int doneId =
          await seedTask(now, kind: 'output', title: '已完成的事', minutes: 10);
      await DatabaseService.completeTutorTask(doneId);
      await seedTask(now, kind: 'review', title: '旧待做 A', minutes: 3);
      await seedTask(now, kind: 'output', title: '旧待做 B', minutes: 10, status: 'active');
      await seedTask(now, kind: 'custom', title: '自己加的事', minutes: 15, origin: 'custom');

      final TutorPlanOutcome out = await TutorDailyPlan.clearTodayPlan(now: now);
      expect(out.skipped, 3);
      expect(out.openTasks, isEmpty, reason: '今天列表立刻为空（只剩跳过/已完成）');
      expect(TutorDailyPlan.isTodayCleared(now: now), isTrue);
      final List<Map<String, Object?>> rows =
          await DatabaseService.getTutorTasks(now);
      expect(rows.where((Map<String, Object?> r) => '${r['status']}' == 'skipped').length, 3);
      expect(rows.firstWhere((Map<String, Object?> r) => r['id'] == doneId)['status'], 'done');

      // 自动加载（ensure）不能把清掉的任务重新排回来
      final TutorPlanOutcome again = await TutorDailyPlan.ensureTodayPlan(
        now: now,
        suggestions: richSuggestions(),
      );
      expect(again.inserted, 0, reason: '清空后当天不再自动回填');
      expect(again.openTasks, isEmpty);

      // 只有用户点「换一批」才重新有任务（当前数据重排）
      final TutorPlanOutcome back = await TutorDailyPlan.refreshTodayPlan(
        now: now,
        suggestions: richSuggestions(),
      );
      expect(back.inserted, 5);
      expect(back.openTasks.length, 5);
      expect(TutorDailyPlan.isTodayCleared(now: now), isFalse);
    });
  });

  group('refreshTodayPlan：换一批（删旧未完成 auto、保留自建/已完成、按当前数据重排）', () {
    // 当前真实数据口径：无词量基线 / 输出 0 / 不在读 / 没读完 → 3 条建议：
    // 速测 / 写一段 / 读完一篇 10 分钟的材料。
    const InsightSource sparse = InsightSource(
      dueWords: 0,
      vocabEstimate: null,
      outputAttempts30d: 0,
      writeLogs30d: 0,
      materialsFinished30d: 0,
      dailyMinutes: 30,
      streakDays: 3,
    );

    test('换一批：保留自建与已完成、同名不再派、旧未完成移除、连续两次不叠加', () async {
      final int doneAuto = await seedTask(now,
          kind: 'output', title: '写一段:中译英回译或写 3 句', minutes: 10);
      await DatabaseService.completeTutorTask(doneAuto);
      await seedTask(now, kind: 'placement', title: '做一次词汇量速测', minutes: 3);
      await seedTask(now, kind: 'output', title: '旧建议·今天不再给', minutes: 10);
      final int openCustom = await seedTask(now,
          kind: 'custom', title: '背 20 个单词', minutes: 15, origin: 'custom');
      final int doneCustom = await seedTask(now,
          kind: 'custom', title: '整理错题本', minutes: 10, origin: 'custom');
      await DatabaseService.completeTutorTask(doneCustom);

      final TutorPlanOutcome out = await TutorDailyPlan.refreshTodayPlan(
        now: now,
        suggestions: dailySuggestions(sparse),
      );
      expect(out.deleted, 2, reason: '删掉两条未完成 auto（速测 + 旧建议）');
      expect(out.inserted, 2, reason: '速测重新排 + 读完一篇；已完成「写一段」不再派');
      expect(
        out.openTasks.map((Map<String, Object?> r) => r['title']).toSet(),
        <String>{'背 20 个单词', '做一次词汇量速测', '读完一篇 10 分钟的材料'},
      );
      expect(out.openTasks.length, 3, reason: '未完成 = 1 自建 + 2 新排（≤5）');
      expect(
        out.openTasks.any((Map<String, Object?> r) => '${r['title']}' == '旧建议·今天不再给'),
        isFalse,
      );
      final List<Map<String, Object?>> all =
          await DatabaseService.getTutorTasks(now);
      expect(all.length, 5, reason: '2 已完成 + 1 自建 + 2 新排 = 5 行，不叠加');
      expect(all.where((Map<String, Object?> r) => r['id'] == doneAuto).single['status'], 'done');
      expect(all.where((Map<String, Object?> r) => r['id'] == openCustom).single['status'], 'pending');
      expect(all.where((Map<String, Object?> r) => r['id'] == doneCustom).single['status'], 'done');

      // 连续再换一次：删掉刚排的 2 条再补 2 条；行数/未完成数不变、无重复
      final TutorPlanOutcome again = await TutorDailyPlan.refreshTodayPlan(
        now: now,
        suggestions: dailySuggestions(sparse),
      );
      expect(again.deleted, 2);
      expect(again.inserted, 2);
      expect(again.openTasks.length, 3);
      final Set<String> openTitles =
          again.openTasks.map((Map<String, Object?> r) => '${r['title']}').toSet();
      expect(openTitles.length, again.openTasks.length, reason: '未完成里没有重复标题');
      expect((await DatabaseService.getTutorTasks(now)).length, 5,
          reason: '连续 refresh 不叠加');
    });

    test('数据变了：新标题/新数量按当前建议重排（不是把旧任务原样留着）', () async {
      // 先试一下：旧任务池与现在完全不同 → 旧未完成全被替换
      await seedTask(now, kind: 'review', title: '复习 742 个到期词', minutes: 75);
      await seedTask(now, kind: 'reading', title: '按「四六级」目标读 1 篇材料', minutes: 15);
      final TutorPlanOutcome out = await TutorDailyPlan.refreshTodayPlan(
        now: now,
        suggestions: dailySuggestions(rich),
      );
      expect(out.deleted, 2);
      expect(out.inserted, 5);
      expect(
        out.openTasks.map((Map<String, Object?> r) => r['title']).first,
        '先复习 30 个到期词',
        reason: '按当前 due=742 限流后的口径重排，不沿用旧的「复习 742 个」',
      );
      expect(out.openTasks.length, 5, reason: '未完成上限 5 条');
    });
  });

  group('expirePastPlans：跨天结算', () {
    test('昨天 pending/active → expired；done/skipped 与今天任务不动', () async {
      final DateTime y = DateTime(2026, 12, 15, 9, 0);
      final int yPending = await seedTask(y, kind: 'reading', title: '昨天待做', minutes: 10);
      final int yActive = await seedTask(y,
          kind: 'output', title: '昨天进行中', minutes: 10, status: 'active');
      final int yDone = await seedTask(y, kind: 'output', title: '昨天做完', minutes: 10);
      await DatabaseService.completeTutorTask(yDone);
      final int ySkipped = await seedTask(y, kind: 'review', title: '昨天跳过', minutes: 3);
      await DatabaseService.updateTutorTaskStatus(ySkipped, 'skipped');
      final int todayPending = await seedTask(now, kind: 'reading', title: '今天待做', minutes: 10);
      final int todayActive = await seedTask(now,
          kind: 'output', title: '今天进行中', minutes: 10, status: 'active');

      final int expired = await TutorDailyPlan.expirePastPlans(now: now);
      expect(expired, 2);
      final List<Map<String, Object?>> all =
          await DatabaseService.listTutorTasks(limit: 50);
      String st(int id) => '${all.firstWhere((Map<String, Object?> r) => r['id'] == id)['status']}';
      expect(st(yPending), 'expired');
      expect(st(yActive), 'expired');
      expect(st(yDone), 'done', reason: '已完成不动');
      expect(st(ySkipped), 'skipped', reason: '已跳过不动');
      expect(st(todayPending), 'pending', reason: '今天不误伤');
      expect(st(todayActive), 'active');

      // 再结算一次是幂等的
      expect(await TutorDailyPlan.expirePastPlans(now: now), 0);
    });
  });
}
