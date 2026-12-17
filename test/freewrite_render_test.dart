/// 自由写（v2.35 · brief B2）· **真实渲染**自检：浅色 / 深色各一张。
///
/// 要证明的三件事（不是"能跑"）：
/// 1. 自由写页就是 Rf 骨架（RfPage 页头 + 玻璃卡 + 底部 1 个主按钮）；
/// 2. 反馈视图**只有三段**（意思到没到 / 哪里不自然 / 更好的说法）+
///    改一版的**前后对照**；模型就算返回了 `total_score`/`dimensions`，页面上
///    也**一个分数都看不到**（硬标准：0 分数 / 0 维度分 / 0 rubric）；
/// 3. 浅/深都成立、不溢出（`takeException` 空）。
///
/// 不联网：本文件的用例不点提交（未配模型时提交只走"如实提示"分支）。
///
/// 出图：`docs/ui-preview/real/freewrite-screen-{light,dark}.png`
///       `docs/ui-preview/real/freewrite-feedback-{light,dark}.png`
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/output/free_write_screen.dart';
import 'package:readflow/screens/output/widgets/freewrite_feedback_view.dart';
import 'package:readflow/services/output_expression.dart';
import 'package:readflow/services/output_freewrite.dart';
import 'package:readflow/widgets/rf/rf.dart';

const String _ff = 'PreviewCJK';
const String _outDir = r'D:\readflow\docs\ui-preview\real';

/// 模型"真实会返回的样子"：三段 + 额外塞进来的分数（页面必须全忽略）
const String _modelJson = '''
{
  "total_score": 78,
  "band_label": "良好",
  "dimensions": [{"key": "language", "score": 33, "max_score": 40}],
  "expression": {
    "meaning": {
      "passed": true,
      "comment": "你说到了「累」和「想吃点热的」，意思到了",
      "omitted": ["没交代是几点到家"]
    },
    "natural": [
      {"span": "I am very tired", "kind": "搭配",
       "why": "very tired 偏书面，下班口语更常说 exhausted",
       "fix": "I was completely exhausted", "word": "exhausted"}
    ],
    "better": [
      {"original": "I am very tired",
       "suggestion": "I'm completely worn out.",
       "why": "worn out 更像下班后的口语，也更贴合你后面那句"}
    ]
  }
}
''';

const String _before = 'Today I am very tired. I want to eat something hot.';
const String _after =
    'I was completely exhausted today. I wanted something hot to eat.';

FreeWriteFeedback _fixture() => composeFreeWriteFeedback(
      answer: _after,
      expression: parseExpressionFeedback(_modelJson)!,
      previousText: _before,
      previousIssueCount: 2,
    );

Future<void> _font() async {
  for (final String p in <String>[
    r'C:\Windows\Fonts\NotoSansSC-VF.ttf',
    r'C:\Windows\Fonts\Deng.ttf',
  ]) {
    final File f = File(p);
    if (!f.existsSync()) continue;
    final ByteData b = ByteData.sublistView(f.readAsBytesSync());
    await (FontLoader('Roboto')..addFont(Future<ByteData>.value(b))).load();
    await (FontLoader(_ff)..addFont(Future<ByteData>.value(b))).load();
    return;
  }
}

Future<void> _icons() async {
  for (final String p in <String>[
    r'D:\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf',
    r'C:\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf',
  ]) {
    final File f = File(p);
    if (!f.existsSync()) continue;
    await (FontLoader('MaterialIcons')
          ..addFont(
              Future<ByteData>.value(ByteData.sublistView(f.readAsBytesSync()))))
        .load();
    return;
  }
}

ThemeData _theme(bool dark) {
  final ThemeData base = dark ? AppTheme.darkTheme : AppTheme.lightTheme;
  return base.copyWith(
    textTheme: base.textTheme.apply(fontFamily: _ff),
    primaryTextTheme: base.primaryTextTheme.apply(fontFamily: _ff),
  );
}

/// 反馈视图挂在一个真实页骨架里（页头 + 区块标题 + 卡片）
Widget _feedbackShell(FreeWriteFeedback feedback) => RfPage(
      back: false,
      eyebrow: '刚刚 · 第 2 版',
      title: '自由写',
      subtitle: '这一版的人话反馈',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          FreeWriteFeedbackView(feedback: feedback),
          const SizedBox(height: RfGap.xl),
        ],
      ),
    );

Future<void> _shoot(
  WidgetTester tester,
  String name,
  Widget child, {
  bool dark = false,
  Future<void> Function()? afterPump,
}) async {
  final GlobalKey key = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      key: ValueKey<String>(name),
      debugShowCheckedModeBanner: false,
      theme: _theme(dark),
      home: RepaintBoundary(key: key, child: child),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  if (afterPump != null) {
    await afterPump();
    await tester.pump();
  }
  expect(
    Theme.of(key.currentContext!).brightness,
    dark ? Brightness.dark : Brightness.light,
    reason: '主题没生效会让浅/深两张图一模一样',
  );
  expect(tester.takeException(), isNull, reason: '布局不能溢出');
  final RenderRepaintBoundary b =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final ui.Image img = await b.toImage(pixelRatio: 2);
    final ByteData? data = await img.toByteData(format: ui.ImageByteFormat.png);
    final File f = File('$_outDir/$name.png');
    f.parent.createSync(recursive: true);
    f.writeAsBytesSync(data!.buffer.asUint8List());
    img.dispose();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    await _font();
    await _icons();
    tmp = await Directory.systemTemp.createTemp('rf_freewrite_ui');
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
  });

  tearDownAll(() async {
    await Hive.close();
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  setUp(() async {
    await FreeWriteStore.clear();
  });

  testWidgets('自由写页：浅 + 深各一张；底栏只有 1 个主按钮，没有分数/维度分',
      (tester) async {
    tester.view.physicalSize = const Size(393 * 2, 852 * 2);
    tester.view.devicePixelRatio = 2;

    await _shoot(tester, 'freewrite-screen-light', const FreeWriteScreen());
    // 这页该在的东西
    expect(find.text('自由写'), findsWidgets, reason: '页头标题 + 「自由写」话题 chip');
    expect(find.textContaining('写完给你人话反馈'), findsOneWidget);
    // v2.41 去 slop：没写时不摆「没有字数要求，写一句也行」这类自明小字
    expect(find.textContaining('没有字数要求'), findsNothing);
    expect(find.textContaining('写一句也行'), findsNothing);
    expect(find.text('日常'), findsOneWidget);
    expect(find.text('工作'), findsOneWidget);
    expect(find.text('观点'), findsOneWidget);
    // 底部栏:只有 1 个主按钮（主按钮 ≤1 是设计系统硬规矩）
    expect(find.byType(RfPrimaryButton), findsOneWidget);
    expect(find.text('写完了，看看反馈'), findsOneWidget);
    // 0 分数 / 0 维度分 / 0 rubric 文案
    expect(find.textContaining('总分'), findsNothing);
    expect(find.textContaining('维度'), findsNothing);
    expect(find.textContaining('rubric'), findsNothing);
    expect(find.textContaining('评分'), findsNothing);

    await _shoot(tester, 'freewrite-screen-dark', const FreeWriteScreen(),
        dark: true);
  });

  testWidgets('话题 chips 真的生效（不是假按钮）', (tester) async {
    tester.view.physicalSize = const Size(393 * 2, 852 * 2);
    tester.view.devicePixelRatio = 2;
    await tester.pumpWidget(
      MaterialApp(theme: _theme(false), home: const FreeWriteScreen()),
    );
    await tester.pump();
    // 「今早地铁上……」只属于「日常」这个话题(输入框 placeholder + 起头行)
    expect(find.textContaining('今早地铁上'), findsNothing);
    await tester.tap(find.text('日常'));
    await tester.pump();
    expect(find.textContaining('今早地铁上'), findsWidgets,
        reason: '选中话题后要给出起头（可跳过，但点了要有效）');
    // 再点一下取消选中
    await tester.tap(find.text('日常'));
    await tester.pump();
    expect(find.textContaining('今早地铁上'), findsNothing);
  });

  testWidgets('反馈视图：浅 + 深各一张；只有三段 + 改一版对照，78 分不出现',
      (tester) async {
    tester.view.physicalSize = const Size(393 * 2, 852 * 2);
    tester.view.devicePixelRatio = 2;
    final FreeWriteFeedback feedback = _fixture();

    await _shoot(
      tester,
      'freewrite-feedback-light',
      _feedbackShell(feedback),
    );
    // ① 改一版：前后对照（本地 diff）
    expect(find.textContaining('改一版 · 前后对照'), findsOneWidget);
    expect(find.textContaining('比上一版'), findsOneWidget);
    expect(find.text('上一版'), findsWidgets);
    expect(find.text('这一版'), findsWidgets);
    // ②③ 内容 / 语言两块反馈（v2.37 起的真实标题；旧三段标题已下线）
    expect(find.text('内容：说了什么'), findsOneWidget);
    expect(find.text('语言：怎么说'), findsOneWidget);
    expect(find.textContaining('没交代是几点到家'), findsOneWidget);
    expect(find.text('「I am very tired」'), findsOneWidget);
    expect(find.textContaining('可以写成：I was completely exhausted'),
        findsOneWidget);
    expect(find.text("I'm completely worn out."), findsOneWidget);
    // 模型塞进来的 78 分 / 维度分 / rubric 一个字都不能漏到页面上
    expect(find.textContaining('78'), findsNothing);
    expect(find.textContaining('良好'), findsNothing);
    expect(find.textContaining('维度'), findsNothing);
    expect(find.textContaining('评分'), findsNothing);
    expect(find.textContaining('分'), findsNothing,
        reason: '反馈视图里连"分"字都不该出现（三段反馈=人话）');

    await _shoot(
      tester,
      'freewrite-feedback-dark',
      _feedbackShell(feedback),
      dark: true,
    );
  });

  testWidgets('没配模型时提交如实提示，不假装有反馈', (tester) async {
    tester.view.physicalSize = const Size(393 * 2, 852 * 2);
    tester.view.devicePixelRatio = 2;
    await tester.pumpWidget(
      MaterialApp(theme: _theme(false), home: const FreeWriteScreen()),
    );
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'Today was fine.');
    await tester.pump();
    await tester.tap(find.text('写完了，看看反馈'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // 测试环境没配 key：如实说清楚去哪配，而不是转圈或假成功
    expect(find.textContaining('还没配文本模型'), findsOneWidget);
    expect(find.byType(FreeWriteFeedbackView), findsNothing);
  });

  // 「改一版」是这轮改动的核心交互：必须真的能点通（不是声明）
  testWidgets('改一版流程：三段反馈 → 主按钮换语义 → 预填原稿 → 出前后对照',
      (tester) async {
    tester.view.physicalSize = const Size(393 * 2, 852 * 2);
    tester.view.devicePixelRatio = 2;
    await tester.pumpWidget(
      MaterialApp(
        theme: _theme(false),
        home: FreeWriteScreen(service: _FakeFreeWriteService()),
      ),
    );
    await tester.pump();

    // ① 写一段 → 提交：只出内容 / 语言两块反馈
    await tester.enterText(find.byType(TextField), _before);
    await tester.pump();
    await tester.tap(find.text('写完了，看看反馈'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('内容：说了什么'), findsOneWidget);
    expect(find.text('语言：怎么说'), findsOneWidget);
    // 底栏仍然只有 1 个主按钮，且语义变成「改一版」
    expect(find.byType(RfPrimaryButton), findsOneWidget);
    expect(find.text('改一版'), findsOneWidget);

    // ② 点「改一版」：原稿被预填回编辑区
    await tester.tap(find.text('改一版'));
    await tester.pump();
    final TextField field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, _before, reason: '改一版要把原稿填回输入框');

    // ③ 改完再提交：出前后逐句对照
    await tester.enterText(find.byType(TextField), _after);
    await tester.pump();
    expect(find.text('看看改得怎么样'), findsOneWidget);
    // 可回退：改乱了能一键换回提交时的那一版
    // （v2.36：提交后会把用户带到反馈区，"换回原稿"可能在当前视野之外，先滚过去）
    expect(find.text('换回原稿'), findsOneWidget);
    await tester.ensureVisible(find.text('换回原稿'));
    await tester.pump();
    await tester.tap(find.text('换回原稿'));
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      _before,
      reason: '「换回原稿」必须真的把原稿填回来',
    );
    await tester.enterText(find.byType(TextField), _after);
    await tester.pump();
    await tester.tap(find.text('看看改得怎么样'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.textContaining('改一版 · 前后对照'), findsOneWidget);
    expect(find.text('上一版'), findsWidgets);
    expect(find.text('这一版'), findsWidgets);
    // 提交完回到"可以再改一版"的状态，底栏还是 1 个主按钮
    expect(find.byType(RfPrimaryButton), findsOneWidget);
    expect(find.text('改一版'), findsOneWidget);
  });
}

/// 假服务：不联网，回一份固定的三段反馈（只用于验证界面流程与 diff 接线）
class _FakeFreeWriteService extends FreeWriteService {
  _FakeFreeWriteService();

  @override
  bool get isConfigured => true;

  @override
  Future<FreeWriteFeedback?> review({
    required String text,
    FreeWriteTopic? topic,
    String? previousText,
    int previousIssueCount = 0,
    bool save = true,
  }) async {
    final ExpressionFeedback expression = previousText == null
        ? parseExpressionFeedback(_modelJson)!
        : const ExpressionFeedback(
            meaning: ExpressionMeaning(comment: '这一版因果顺了，意思到了'),
            natural: <ExpressionIssue>[],
            better: <ExpressionBetter>[
              ExpressionBetter(
                original: "I'm completely worn out.",
                suggestion: "I'm wiped out.",
                why: '更口语，也更短',
              ),
            ],
          );
    return composeFreeWriteFeedback(
      answer: text,
      expression: expression,
      previousText: previousText,
      previousIssueCount: previousIssueCount,
    );
  }
}
