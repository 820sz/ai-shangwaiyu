import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/screens/tutor/tutor_home.dart';
import 'package:readflow/services/database.dart';
import 'package:readflow/services/tutor_daily_plan.dart';
import 'package:readflow/services/tutor_daily_plan_store.dart';
import 'package:readflow/services/tutor_snapshot.dart';

import 'v240_tutor_home_harness.dart';

/// 行为（照用户操作顺序）：首页看到今天 5 条任务 → 点「清空」→ 弹确认（取消
/// 不动；确认后未完成记跳过、已完成保留）→ 列表变「今天已清空」空态 → 自动加载
/// 不再回填 → 点「自己加一条」加的自定义任务才重新出现。
///
/// 真实 SQLite + Hive；页面用 `previewDashboard/previewTasks` 展示真实数据（避免
/// 首屏重异步装配干扰动作断言），按钮走生产 `TutorDailyPlan`（真实库）。
void main() {
  late Directory tmp;
  final DateTime now = DateTime.now();

  setUp(() async {
    tmp = await setUpTutorEnv();
  });

  tearDown(() async {
    await tearDownTutorEnv(tmp);
  });

  Future<void> seed(DateTime at) async {
    final int doneId =
        await seedTask(at, kind: 'output', title: '已完成的事', minutes: 10);
    await DatabaseService.completeTutorTask(doneId);
    await seedTask(at,
        kind: 'review',
        title: '先复习 30 个到期词',
        minutes: 3,
        goalTag: 'vocab',
        reason: '今天有 742 个词到期，先清 30 个（约 3 分钟）；还有 712 个留到之后再清');
    await seedTask(at,
        kind: 'placement',
        title: '做一次词汇量速测',
        minutes: 3,
        goalTag: 'baseline',
        reason: '还没有词汇量基线 —— 速测约 3 分钟');
    final int active = await seedTask(at,
        kind: 'output',
        title: '写一段：中译英回写 3 句',
        minutes: 10,
        goalTag: 'output',
        reason: '近 30 天输出 0 次 —— 输入再多，不写就检验不出有没有学会');
    await DatabaseService.updateTutorTaskStatus(active, 'active');
    await seedTask(at,
        kind: 'custom',
        title: '背 20 个单词',
        minutes: 15,
        origin: 'custom');
  }

  testWidgets('清空：确认(取消不动) → 未完成记跳过/已完成保留 → 空态不回填 → 自己加一条才有任务', (tester) async {
    late TutorDashboard dash;
    late List<Map<String, Object?>> rows;
    await tester.runAsync(() async {
      await seed(now);
      dash = await loadTutorDash(now: now);
      rows = await loadTutorRows(now: now);
    });

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(tutorApp(
      home: TutorHomeScreen(previewDashboard: dash, previewTasks: rows),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));

    // 初始：5 条里 4 条未完成（1 条进行中）+ 1 条已完成（不在列表显示）
    expect(find.text('先复习 30 个到期词'), findsOneWidget);
    expect(find.text('背 20 个单词'), findsOneWidget);
    expect(find.text('已完成的事'), findsNothing, reason: '已完成不在今日列表显示');
    expect(find.textContaining('今天有 4 件事'), findsOneWidget);
    expect(find.text('清空').hitTestable(), findsOneWidget);

    // ① 点「清空」→ 确认框；点取消 → 任务原样不动
    await tester.tap(find.text('清空').hitTestable());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 260));
    expect(find.text('清空今天的任务？'), findsOneWidget);
    expect(find.textContaining('记为「跳过」'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '取消'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 260));
    expect(find.text('先复习 30 个到期词'), findsOneWidget);
    expect(find.text('清空今天的任务？'), findsNothing);

    // ② 再点「清空」并确认 → 未完成记跳过、已完成保留、列表空态、有可见反馈
    await tester.tap(find.text('清空').hitTestable());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 260));
    await tester.tap(find.widgetWithText(TextButton, '清空'));
    await tester.pump();
    final bool cleared = await settleTutor(
      tester,
      () =>
          find.text('今天已清空').evaluate().isNotEmpty &&
          find.text('先复习 30 个到期词').evaluate().isEmpty,
    );
    expect(cleared, isTrue, reason: '确认后列表应立刻变「今天已清空」空态');
    expect(find.text('今天已清空'), findsWidgets);
    expect(find.textContaining('今天有 4 件事'), findsNothing);
    expect(find.text('背 20 个单词'), findsNothing);
    expect(find.textContaining('已清空今天'), findsOneWidget, reason: '要有可见反馈');
    expect(find.text('换一批').hitTestable(), findsWidgets);
    expect(find.text('自己加一条').hitTestable(), findsOneWidget);

    // 库：4 条未完成 → skipped；已完成保留 done
    // （查库走 awaitTutor：在测试 zone 发起 + 交替 pump，别用 runAsync 直接查 ——
    //  清空后 WidgetService.sync 的查库还在队列里时，runAsync 会死等它的续体）
    final List<Map<String, Object?>> afterClear =
        await awaitTutor(tester, loadTutorRows(now: now));
    expect(afterClear.where((Map<String, Object?> r) => r['status'] == 'skipped').length, 4);
    expect(afterClear.where((Map<String, Object?> r) => r['status'] == 'done').length, 1);
    expect(afterClear.where((Map<String, Object?> r) => r['status'] == 'pending' || r['status'] == 'active'), isEmpty);

    // ③ 自动加载（ensure）不回填：今天已清空标记生效
    final TutorPlanOutcome ensureOut = await awaitTutor(
      tester,
      TutorDailyPlan.ensureTodayPlan(now: now, source: dash.source),
    );
    expect(ensureOut.inserted, 0, reason: '清空后当天不再自动排任务');
    expect(ensureOut.openTasks, isEmpty);

    // ④ 只有用户动作才重新有任务：自己加一条 → 进入今天列表
    await tester.pump(const Duration(seconds: 5)); // 让"已清空"SnackBar 退场
    await tester.tap(find.text('自己加一条').hitTestable());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 260));
    expect(find.text('加一条自己的任务'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '把昨天的作文重写一遍');
    await tester.tap(find.text('加入今天'));
    await tester.pump();
    final bool added = await settleTutor(
      tester,
      () =>
          find.text('把昨天的作文重写一遍').evaluate().isNotEmpty &&
          find.text('今天已清空').evaluate().isEmpty,
    );
    expect(added, isTrue, reason: '自己加一条后应出现在今天任务里');
    expect(find.text('把昨天的作文重写一遍'), findsOneWidget);
    expect(find.text('背 20 个单词'), findsNothing, reason: '清空掉的任务不会跟着回来');
    final List<Map<String, Object?>> finalRows =
        await awaitTutor(tester, loadTutorRows(now: now));
    expect(
      finalRows.where((Map<String, Object?> r) => r['status'] == 'pending').map((r) => r['title']),
      <Object?>['把昨天的作文重写一遍'],
    );
    expect(tester.takeException(), isNull);

    await finishTutor(tester);
  });
}
