import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/screens/tutor/tutor_review_screen.dart';
import 'package:readflow/services/database.dart';
import 'package:readflow/services/tutor_snapshot.dart';
import 'package:readflow/widgets/rf/rf.dart';

import 'v240_tutor_home_harness.dart';

/// 行为：复盘页「今天的任务」与首页同一批数据、同一服务 ——
/// ① 段头也有「换一批 / 清空」，清了要确认；
/// ② 清空后未完成 → 已跳过（审计记录仍在复盘里可见），已完成保留；清空置灰；
/// ③ 再点「换一批」按当前真实数据重排，新任务以待做出现（旧跳过记录仍保留）。
void main() {
  late Directory tmp;
  final DateTime now = DateTime.now();

  setUp(() async {
    tmp = await setUpTutorEnv();
  });

  tearDown(() async {
    await tearDownTutorEnv(tmp);
  });

  testWidgets('复盘页今天任务：清空→全记已跳过（保留记录）→ 换一批→按当前数据重新有待做任务', (tester) async {
    late TutorDashboard dash;
    await tester.runAsync(() async {
      final int done =
          await seedTask(now, kind: 'output', title: '做完的事', minutes: 10);
      await DatabaseService.completeTutorTask(done);
      await seedTask(now,
          kind: 'review',
          title: '旧任务甲',
          minutes: 3,
          reason: '旧口径的复习任务');
      final int active = await seedTask(now,
          kind: 'output',
          title: '做了一半的事',
          minutes: 10,
          reason: '做了一半');
      await DatabaseService.updateTutorTaskStatus(active, 'active');
      await seedTask(now,
          kind: 'custom', title: '自己加的事', minutes: 15, origin: 'custom');
      dash = await loadTutorDash(now: now);
    });

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(tutorApp(
      home: TutorReviewScreen(dashboard: dash),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));

    // 滚到 04 今天的任务
    for (int i = 0; i < 3; i++) {
      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 180));
    }
    expect(find.text('今天的任务'), findsOneWidget);
    expect(find.text('旧任务甲'), findsOneWidget);
    expect(find.text('待做'), findsWidgets);
    expect(find.text('进行中'), findsOneWidget);

    // ① 清空：确认框 → 确认
    await tester.tap(find.text('清空').hitTestable());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 260));
    expect(find.text('清空今天的任务？'), findsOneWidget);
    expect(find.textContaining('记为「跳过」'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '清空'));
    await tester.pump();
    final bool cleared = await settleTutor(
      tester,
      () => find.text('待做').evaluate().isEmpty && find.text('已跳过').evaluate().isNotEmpty,
    );
    expect(cleared, isTrue, reason: '确认清空后今天任务全部记为已跳过');

    // 复盘保留审计：三条旧未完成仍在（已跳过），已完成保留
    expect(find.text('旧任务甲'), findsOneWidget);
    expect(find.text('做了一半的事'), findsOneWidget);
    expect(find.text('自己加的事'), findsOneWidget);
    expect(find.text('已跳过'), findsNWidgets(3));
    expect(find.text('已完成'), findsOneWidget);
    expect(find.text('待做'), findsNothing);
    expect(find.text('进行中'), findsNothing);
    // 清空按钮无未完成可清 → 置灰（onPressed == null）
    final RfSecondaryButton clearBtn = tester.widget<RfSecondaryButton>(
      find.widgetWithText(RfSecondaryButton, '清空'),
    );
    expect(clearBtn.onPressed, isNull);

    // ② 换一批：按当前数据重排（真实建议有「做一次词汇量速测」），新任务以待做出现
    await tester.tap(find.text('换一批').hitTestable());
    await tester.pump();
    // 注意：五维现状里的 actionLabel 含「3 分钟速测词汇量」——不能用 textContaining('速测')
    // 当"换一批完成"的信号；用新任务标题的精确文本。
    final Finder newTask = find.text('做一次词汇量速测');
    await settleTutor(
      tester,
      () => newTask.evaluate().isNotEmpty,
      maxRounds: 140,
    );
    await tester.scrollUntilVisible(
      newTask.first,
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
    expect(newTask, findsOneWidget, reason: '换一批后当前数据的新建议出现');
    expect(find.text('待做'), findsWidgets);
    // 跳过的旧记录仍在（复盘审计保留）
    expect(find.text('旧任务甲'), findsOneWidget);
    expect(find.text('已跳过'), findsWidgets);
    // 库里：未完成 ≤5 条，跳过 + 已完成记录保留
    await settleTutorIdle(tester);
    final List<Map<String, Object?>> rows = await awaitTutor(
      tester,
      DatabaseService.listTutorTasks(limit: 50),
    );
    final List<Map<String, Object?>> open = rows
        .where((Map<String, Object?> r) =>
            r['status'] == 'pending' || r['status'] == 'active')
        .toList();
    expect(open.length, inInclusiveRange(1, 5));
    expect(rows.where((Map<String, Object?> r) => r['status'] == 'skipped').length, 3);
    expect(rows.where((Map<String, Object?> r) => r['status'] == 'done').length, 1);
    expect(tester.takeException(), isNull);

    await finishTutor(tester);
  });
}
