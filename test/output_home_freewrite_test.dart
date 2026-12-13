/// 自由写（v2.35 · brief B2）· **首页入口可达性**验收。
///
/// 硬标准（`docs/05-2026-12_整理/BRIEF-B2-freewrite.md` §D）：
/// - 从输出首页 **2 次点击**能进自由写（实测：首屏 Hero 的「开始写」= 1 次点击）；
/// - 四阶练习**没被删**，只是降级到「系统练习」section；
/// - 考试冲刺原样保留。
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/output/free_write_screen.dart';
import 'package:readflow/screens/output/output_home.dart';
import 'package:readflow/screens/output/widgets/output_tier_card.dart';
import 'package:readflow/services/database.dart';
import 'package:readflow/widgets/rf/rf.dart';

/// 固定节奏 pump：让 post-frame 的串行异步（模型/进度/到期词/草稿）落地。
/// 不用 pumpAndSettle：首页有循环骨架动画，settle 会死等。
/// 用"读到 RfLoading 消失"当收敛条件，避免真机负载不同导致 flake。
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 80; i++) {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)));
    await tester.pump(const Duration(milliseconds: 40));
    if (i > 3 && find.byType(RfLoading).evaluate().isEmpty) break;
  }
  await tester.pump(const Duration(milliseconds: 200));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('rf_freewrite_home');
    await databaseFactory.setDatabasesPath(tmp.path);
    await DatabaseService.resetForTest();
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
  });

  tearDown(() async {
    await DatabaseService.resetForTest();
    await Hive.close();
    try {
      await databaseFactory
          .deleteDatabase('${tmp.path}/${AppConstants.dbName}');
    } catch (_) {}
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  testWidgets('输出首页：Hero 是自由写，「开始写」点一次就进写页', (tester) async {
    tester.view.physicalSize = const Size(393 * 2, 852 * 2);
    tester.view.devicePixelRatio = 2;
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.lightTheme, home: const OutputHomeScreen()),
    );
    await _settle(tester);

    // 首屏 Hero = 自由写（默认主入口）
    expect(find.text('自由写 · 日常表达'), findsOneWidget);
    expect(find.text('随便写点什么，我给你人话反馈'), findsOneWidget);
    expect(find.text('开始写'), findsOneWidget);

    // 第 1 次点击就进自由写页（硬标准：≤2 次）
    await tester.tap(find.text('开始写'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(FreeWriteScreen), findsOneWidget);
    expect(find.text('自由写'), findsWidgets);
    expect(find.textContaining('随便写，写完我给你人话反馈'), findsOneWidget);
  });

  testWidgets('四阶降级但没删：系统练习 section 里四格都还在', (tester) async {
    tester.view.physicalSize = const Size(393 * 2, 852 * 2);
    tester.view.devicePixelRatio = 2;
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.lightTheme, home: const OutputHomeScreen()),
    );
    await _settle(tester);

    expect(find.text('系统练习'), findsOneWidget);
    expect(find.byType(RfLoading), findsNothing, reason: '进度没读完就不该断言四阶');
    expect(find.byType(OutputTierCard), findsNWidgets(4),
        reason: '四阶 i+0 → i+3 必须保留（只是降级成第二入口）');
    for (final String title in <String>['写词', '写句', '写段', '写篇']) {
      expect(find.text(title), findsOneWidget, reason: '$title 这一阶不能被删');
    }
    expect(find.text('i+0 → i+3'), findsOneWidget);
  });

  test('静态守门：首页 Hero 直达自由写，考试冲刺原样保留', () {
    final String home =
        File('lib/screens/output/output_home.dart').readAsStringSync();
    expect(home.contains("import 'free_write_screen.dart';"), isTrue);
    expect(home.contains('const FreeWriteScreen()'), isTrue,
        reason: 'Hero 动作必须真的 push 自由写页');
    expect(home.contains("actionLabel: '开始写'"), isTrue);
    expect(home.contains("title: '系统练习'"), isTrue,
        reason: '四阶降级到「系统练习」section');
    expect(home.contains('outputTierCatalog'), isTrue,
        reason: '四阶阶梯不能被删');
    // 考试冲刺不该被这轮改动碰掉
    expect(home.contains("OutputMode.exam => '可选模式 · 默认收起'"), isTrue);
    expect(home.contains("title: '真题作文'"), isTrue);
    expect(home.contains("title: 'rubric 维度分'"), isTrue);
  });

  test('静态守门：自由写页没有分数口径的标识符', () {
    final String screen =
        File('lib/screens/output/free_write_screen.dart').readAsStringSync();
    final String view = File(
            'lib/screens/output/widgets/freewrite_feedback_view.dart')
        .readAsStringSync();
    for (final String banned in <String>[
      'totalScore',
      'ScoredOutput',
      'OutputRubric',
      'RfMetricRow',
      'bandLabel',
      'showScoreDetails',
    ]) {
      expect(screen.contains(banned), isFalse,
          reason: '自由写页不该引入评分模型：$banned');
      expect(view.contains(banned), isFalse,
          reason: '反馈视图不该引入评分模型：$banned');
    }
  });
}
