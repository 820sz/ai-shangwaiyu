import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/screens/tutor/tutor_home.dart';
import 'package:readflow/services/database.dart';
import 'package:readflow/services/tutor_snapshot.dart';

import 'v240_tutor_home_harness.dart';

/// 行为：首页点「换一批」→ 删今天未完成的 auto、保留用户自建与已完成、按**当前
/// 真实数据**重新排（不再把旧建议原样堆着；不重复；未完成 ≤5）；「开始/继续」按钮
/// 与「自己加一条」仍在。
///
/// 数据：1 条已完成 auto（与当前建议同名 → 不再派）、2 条旧待做 auto（一条同当前
/// 速测建议、一条已不存在的旧建议）、1 条未完成自建 + 1 条已完成自建。
void main() {
  late Directory tmp;
  final DateTime now = DateTime.now();

  setUp(() async {
    tmp = await setUpTutorEnv();
  });

  tearDown(() async {
    await tearDownTutorEnv(tmp);
  });

  testWidgets('换一批：旧未完成 auto 移除、自建/已完成保留、按当前数据重排、不叠加', (tester) async {
    late int doneAutoId;
    late int customOpenId;
    late int doneCustomId;
    late int oldAutoId;
    await tester.runAsync(() async {
      doneAutoId = await seedTask(now,
          kind: 'output',
          title: '写一段:中译英回译或写 3 句',
          minutes: 10,
          goalTag: 'output',
          reason: '近 30 天输出 0 次 —— 输入再多，不写就检验不出有没有学会');
      await DatabaseService.completeTutorTask(doneAutoId);
      // 旧待做 auto：与当前建议同名（重新排时应给新的，不能因旧任务占坑就消失）
      await seedTask(now,
          kind: 'placement',
          title: '做一次词汇量速测',
          minutes: 3,
          goalTag: 'baseline',
          reason: '还没有词汇量基线 —— 速测约 3 分钟');
      // 旧待做 auto：数据已变，这条建议不该再出现
      oldAutoId = await seedTask(now,
          kind: 'review',
          title: '复习 742 个到期词',
          minutes: 75,
          goalTag: 'vocab',
          reason: '今天有 742 个词到期，按约 6 秒/词算约 75 分钟');
      customOpenId = await seedTask(now,
          kind: 'custom', title: '背 20 个单词', minutes: 15, origin: 'custom');
      doneCustomId = await seedTask(now,
          kind: 'custom', title: '整理错题本', minutes: 10, origin: 'custom');
      await DatabaseService.completeTutorTask(doneCustomId);
    });

    late TutorDashboard dash;
    late List<Map<String, Object?>> rows;
    await tester.runAsync(() async {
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

    // 换一批前：5 条里未完成 4 条（速测 / 旧「复习 742 个」/ 自建背单词 / ？）+ 已完成不显示
    expect(find.text('复习 742 个到期词'), findsOneWidget);
    expect(find.text('背 20 个单词'), findsOneWidget);
    expect(find.text('做一次词汇量速测'), findsOneWidget);
    expect(find.text('写一段:中译英回译或写 3 句'), findsNothing, reason: '已完成不在今日列表显示');
    expect(find.text('开始').hitTestable(), findsWidgets);

    await tester.tap(find.text('换一批').hitTestable());
    await tester.pump();
    final bool refreshed = await settleTutor(
      tester,
      () =>
          find.text('复习 742 个到期词').evaluate().isEmpty &&
          find.textContaining('读完一篇 10 分钟的材料').evaluate().isNotEmpty,
    );
    expect(refreshed, isTrue, reason: '换一批后旧建议应消失、当前数据的新建议出现');

    // 旧 auto 被删；自建/已完成保留；按当前数据重排（含速测重新排）
    expect(find.text('复习 742 个到期词'), findsNothing);
    expect(find.text('背 20 个单词'), findsOneWidget, reason: '未完成自建保留');
    expect(find.text('做一次词汇量速测'), findsOneWidget, reason: '缺的建议补上（旧 auto 删后重排）');
    expect(find.textContaining('读完一篇 10 分钟的材料'), findsOneWidget,
        reason: '当前数据的新建议（旧库里没有）');
    expect(find.text('写一段:中译英回译或写 3 句'), findsNothing,
        reason: '已完成同名建议不再派，也不在今日列表显示');
    expect(find.textContaining('已换一批'), findsWidgets, reason: '要有可见反馈 SnackBar');
    expect(tester.takeException(), isNull);

    // 等换一批的 in-flight 落定；查库走 awaitTutor（测试 zone 发起 + 交替 pump），
    // 不用 runAsync 直接查 —— 避免和后台 sync/计划 future 的串行队列互等。
    await settleTutorIdle(tester);
    // 库：旧未完成 auto 已删；已完成/自建保留；未完成 ≤5、无重复标题
    final List<Map<String, Object?>> db = await awaitTutor(
      tester,
      DatabaseService.listTutorTasks(limit: 50),
    );
    final Map<int, Map<String, Object?>> byId = <int, Map<String, Object?>>{
      for (final Map<String, Object?> r in db) (r['id'] as int): r,
    };
    expect(byId.containsKey(oldAutoId), isFalse, reason: '旧未完成 auto 已移除');
    expect(byId[doneAutoId]?['status'], 'done');
    expect(byId[customOpenId]?['status'], 'pending');
    expect(byId[doneCustomId]?['status'], 'done');
    final List<Map<String, Object?>> open = db
        .where((Map<String, Object?> r) =>
            r['status'] == 'pending' || r['status'] == 'active')
        .toList();
    expect(open.length, inInclusiveRange(2, 5), reason: '未完成不超过 5 条');
    expect(open.map((r) => r['title']).toSet().length, open.length, reason: '无重复任务');
    expect(open.any((r) => r['title'] == '背 20 个单词'), isTrue);

    await finishTutor(tester);
  });
}
