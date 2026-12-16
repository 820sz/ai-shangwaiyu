/// v2.40 助理「今天做什么」每日任务 · **真实渲染图 + 版式断言**（生产组件 + 真实 DB，
/// 390×844@2x 写到 `docs/ui-preview/real/`）。
///
/// 用户 2026-12-16 下午：「助理页的今天做什么、今天的事也不支持清空刷新，没有更新…
/// 永远是堆积的单词任务…『今天做什么』显示也很烂，字体显示了一点点后面就省略了」。
///
/// 出图：
/// - `v240-tutor-today-{light,dark}.png`：5 条今天任务（含 1 条自定义长标题 + 1 条
///   进行中）—— 标题完整 2 行不省略、理由 2 行、分钟/进行中、开始/继续；段头
///   显眼「换一批」「清空」+ Hero「今天有 5 件事 · 约 41 分钟」；
/// - `v240-tutor-today-cleared-{light,dark}.png`：清空后空态（今天已清空 + 换一批 /
///   自己加一条；不再出现任务，也不自动回填）；
/// - `v240-tutor-today-refreshed-{light,dark}.png`：换一批后（按当前数据重排的新
///   建议：先复习 12 个到期词 / 本周再写一次 / 读完一篇 / 设置每天时长；旧任务移除）。
///
/// 数据经真实 SQLite/Hive（`tester.runAsync` 里 seed + 调 `TutorDailyPlan`），页面用
/// 生产 `TutorHomeScreen(previewDashboard:, previewTasks:)` 展示（同 tutor_pages_test
/// 的渲染路径）。行为点击见 `v240_tutor_home_*_test.dart`。
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/screens/tutor/tutor_home.dart';
import 'package:readflow/services/database.dart';
import 'package:readflow/services/tutor_daily_plan.dart';
import 'package:readflow/services/tutor_daily_plan_store.dart';
import 'package:readflow/services/tutor_insights.dart';
import 'package:readflow/services/tutor_snapshot.dart';
import 'package:readflow/widgets/rf/rf.dart';

import 'v240_tutor_home_harness.dart';

const List<TaskSuggestion> _refreshedSuggestions = <TaskSuggestion>[
  TaskSuggestion(
    title: '先复习 12 个到期词',
    reason: '今天有 12 个词到期，先清 12 个（约 2 分钟）；先清账再加新词',
    minutes: 2,
    action: TutorActionJumps.review,
    goalTag: TutorGoalTags.vocab,
  ),
  TaskSuggestion(
    title: '本周再写一次(约 10 分钟)',
    reason: '近 30 天只做了 2 次输出练习，还不到一周一次；再写一次就能形成节奏',
    minutes: 10,
    action: TutorActionJumps.output,
    goalTag: TutorGoalTags.output,
  ),
  TaskSuggestion(
    title: '读完一篇 10 分钟的材料',
    reason: '近 30 天读完 0 篇；读完一篇才算一次完整输入',
    minutes: 10,
    action: TutorActionJumps.reading,
    goalTag: TutorGoalTags.reading,
  ),
  TaskSuggestion(
    title: '设置每天可投入的时间',
    reason: '还没设每天能学多久 —— 定了它，每日任务量才按你的时间排',
    minutes: 1,
    action: TutorActionJumps.prefs,
    goalTag: TutorGoalTags.habit,
  ),
];

/// 今天的任务（真实 DB 行）：4 条 auto + 1 条自建长标题；其中「写一段」进行中。
Future<void> _seedToday(DateTime now) async {
  await seedTask(now,
      kind: 'review',
      title: '先复习 30 个到期词',
      minutes: 3,
      goalTag: 'vocab',
      reason: '今天有 742 个词到期，先清 30 个（约 3 分钟）；还有 712 个留到之后再清');
  await seedTask(now,
      kind: 'placement',
      title: '做一次词汇量速测',
      minutes: 3,
      goalTag: 'baseline',
      reason: '还没有词汇量基线 —— 速测约 3 分钟，测完材料难度与题量才按你的水平算');
  final int activeId = await seedTask(now,
      kind: 'output',
      title: '写一段：中译英回写 3 句',
      minutes: 10,
      goalTag: 'output',
      reason: '近 30 天输出 0 次 —— 输入再多，不写就检验不出有没有学会');
  await seedTask(now,
      kind: 'output',
      title: '针对「时态」练 5 句改写',
      minutes: 10,
      goalTag: 'grammar',
      reason: '错误档案里「时态」累计出现 8 次，是目前最集中的语法薄弱点');
  await seedTask(now,
      kind: 'custom',
      title: '把昨天那篇作文重写一遍并对照批改',
      minutes: 15,
      origin: 'custom');
  await DatabaseService.updateTutorTaskStatus(activeId, 'active');
}

Future<GlobalKey> _pumpTutorHome(
  WidgetTester tester, {
  required bool dark,
  required TutorDashboard dash,
  required List<Map<String, Object?>> rows,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final GlobalKey key = GlobalKey();
  await tester.pumpWidget(
    RepaintBoundary(
      key: key,
      child: tutorApp(
        dark: dark,
        home: TutorHomeScreen(previewDashboard: dash, previewTasks: rows),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 320));
  return key;
}

Future<void> _capture(WidgetTester tester, GlobalKey key, String name) async {
  final RenderRepaintBoundary b =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final ui.Image img = await b.toImage(pixelRatio: 2);
    final ByteData? data = await img.toByteData(format: ui.ImageByteFormat.png);
    Directory('docs/ui-preview/real').createSync(recursive: true);
    File('docs/ui-preview/real/$name.png')
        .writeAsBytesSync(data!.buffer.asUint8List());
    img.dispose();
  });
}

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await setUpTutorEnv();
  });

  tearDown(() async {
    await tearDownTutorEnv(tmp);
  });

  setUpAll(() async {
    await tutorLoadFonts();
    await tutorLoadIcons();
  });

  testWidgets('今日任务（浅）：标题完整 2 行不省略、理由 2 行、换一批/清空显眼', (tester) async {
    final DateTime now = DateTime.now();
    late TutorDashboard dash;
    late List<Map<String, Object?>> rows;
    await tester.runAsync(() async {
      await _seedToday(now);
      dash = await loadTutorDash(now: now);
      rows = await loadTutorRows(now: now);
    });

    final GlobalKey key = await _pumpTutorHome(tester,
        dark: false, dash: dash, rows: rows);

    expect(find.textContaining('今天有 5 件事'), findsOneWidget);
    expect(find.text('换一批').hitTestable(), findsOneWidget);
    expect(find.text('清空').hitTestable(), findsOneWidget);
    // 标题完整：不因窄列截成"复习 42 个到…"；长自定义标题可换行（最多 3 行）
    expect(find.text('先复习 30 个到期词'), findsOneWidget);
    expect(find.text('先复习 30 个到期词').evaluate().length, 1);
    expect(find.text('把昨天那篇作文重写一遍并对照批改'), findsOneWidget);
    final Text longTitle =
        tester.widget<Text>(find.text('把昨天那篇作文重写一遍并对照批改'));
    expect(longTitle.maxLines, 3, reason: '自定义长标题允许 2–3 行完整显示');
    final double shortH =
        tester.getSize(find.text('先复习 30 个到期词')).height;
    final double longH =
        tester.getSize(find.text('把昨天那篇作文重写一遍并对照批改')).height;
    expect(longH, greaterThan(shortH * 1.5), reason: '长标题真的折成 2 行而不是省略');
    // 理由 2 行（保留"还有 712 个留到之后再清"的完整口径）
    expect(
      find.textContaining('还有 712 个留到之后再清'),
      findsOneWidget,
    );
    // 进行中：继续 + 进行中标记；自建：开始
    expect(find.text('继续'), findsOneWidget);
    expect(find.text('进行中'), findsOneWidget);
    expect(find.text('开始'), findsNWidgets(4));
    expect(tester.takeException(), isNull);
    await _capture(tester, key, 'v240-tutor-today-light');
  });

  testWidgets('今日任务（深）', (tester) async {
    final DateTime now = DateTime.now();
    late TutorDashboard dash;
    late List<Map<String, Object?>> rows;
    await tester.runAsync(() async {
      await _seedToday(now);
      dash = await loadTutorDash(now: now);
      rows = await loadTutorRows(now: now);
    });
    final GlobalKey key = await _pumpTutorHome(tester,
        dark: true, dash: dash, rows: rows);
    expect(find.text('先复习 30 个到期词'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _capture(tester, key, 'v240-tutor-today-dark');
  });

  testWidgets('清空后（浅/深）：空态「今天已清空」+ 换一批/自己加一条，任务不回填', (tester) async {
    final DateTime now = DateTime.now();
    late TutorDashboard dash;
    late List<Map<String, Object?>> rows;
    await tester.runAsync(() async {
      await _seedToday(now);
      final TutorPlanOutcome out = await TutorDailyPlan.clearTodayPlan(now: now);
      expect(out.skipped, 5);
      dash = await loadTutorDash(now: now);
      rows = await loadTutorRows(now: now);
    });

    for (final bool dark in <bool>[false, true]) {
      final GlobalKey key = await _pumpTutorHome(tester,
          dark: dark, dash: dash, rows: rows);
      expect(find.text('今天已清空'), findsWidgets);
      expect(find.textContaining('今天有 5 件事'), findsNothing);
      expect(find.text('先复习 30 个到期词'), findsNothing);
      expect(find.text('换一批').hitTestable(), findsWidgets);
      expect(find.text('自己加一条').hitTestable(), findsOneWidget);
      // 清空后没有未完成任务 → 段头「清空」按钮置灰不可点（RfSecondaryButton
      // 禁用态仍占位可命中，所以按 onPressed == null 断言，不看 hitTestable）
      final RfSecondaryButton clearBtn = tester.widget<RfSecondaryButton>(
        find.widgetWithText(RfSecondaryButton, '清空'),
      );
      expect(clearBtn.onPressed, isNull, reason: '清空后没有未完成任务 → 清空按钮置灰不可点');
      expect(tester.takeException(), isNull);
      await _capture(
          tester, key, 'v240-tutor-today-cleared-${dark ? 'dark' : 'light'}');
    }
  });

  testWidgets('换一批后（浅/深）：按当前数据重排（先复习 12 个…），旧任务移除', (tester) async {
    final DateTime now = DateTime.now();
    late TutorDashboard dash;
    late List<Map<String, Object?>> rows;
    await tester.runAsync(() async {
      await _seedToday(now);
      final TutorPlanOutcome out = await TutorDailyPlan.refreshTodayPlan(
        now: now,
        suggestions: _refreshedSuggestions,
      );
      expect(out.deleted, 4, reason: '4 条未完成 auto 移除；自建那条保留');
      expect(out.inserted, 4);
      dash = await loadTutorDash(now: now);
      rows = await loadTutorRows(now: now);
    });

    for (final bool dark in <bool>[false, true]) {
      final GlobalKey key = await _pumpTutorHome(tester,
          dark: dark, dash: dash, rows: rows);
      expect(find.text('先复习 12 个到期词'), findsOneWidget);
      expect(find.text('先复习 30 个到期词'), findsNothing);
      expect(find.text('针对「时态」练 5 句改写'), findsNothing);
      expect(find.text('本周再写一次(约 10 分钟)'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _capture(
          tester, key, 'v240-tutor-today-refreshed-${dark ? 'dark' : 'light'}');
    }
  });
}
