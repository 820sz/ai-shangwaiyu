/// v2.37 · **回译对照页**行为验收(照用户操作顺序)。
///
/// 守的行为:
/// 1. 只有一份文本 → **提交不了**,并且如实说缺哪份(假按钮不允许);
/// 2. 两份都在 → 出现并排对照 + 原文为什么 + 差在哪 + 下一版 + 内容/语言两块;
/// 3. 服务失败 → 如实报错,不假装有结果;
/// 4. 全程零分数。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/output/backtranslate_screen.dart';
import 'package:readflow/screens/output/widgets/backtranslate_compare_view.dart';
import 'package:readflow/services/output_backtranslate.dart';
import 'package:readflow/services/output_expression.dart';

const String _reference = 'It took her the whole afternoon to finish reading '
    'the paper. She had been putting it off for weeks.';
const String _mine = 'She spent the whole afternoon reading the paper. '
    'She delayed it for many weeks.';

const String _modelJson = '''
{
  "feedback": {
    "content": {"passed": true, "verdict": "意思基本对上了，但第二句的时间关系没说清",
      "evidence": "She delayed it for many weeks",
      "omissions": [{"span": "She delayed it for many weeks",
        "why": "原文是过去完成时，你写成了先后顺序",
        "fix": "补一句 She had been putting it off for weeks."}]},
    "language": [{"layer": "word", "span": "She spent the whole afternoon reading",
      "kind": "搭配", "why": "spend time doing 与原文 took her...to do 的视角不同",
      "fix": "It took her the whole afternoon to finish reading the paper."}]
  },
  "intents": [
    {"source": "It took her the whole afternoon to finish reading the paper.",
     "intent": "信息顺序", "why": "先说花了多久，再说是做什么。"}
  ],
  "pairs": [
    {"source": "It took her the whole afternoon to finish reading the paper.",
     "mine": "She spent the whole afternoon reading the paper.",
     "type": "词选得更准",
     "why": "原文 finish reading 强调读完了，你的 reading 不一定读完",
     "fix": "She finished reading the paper in the afternoon."}
  ],
  "nextSteps": [
    {"span": "She delayed it for many weeks.",
     "why": "时间关系靠时态，不靠副词",
     "fix": "She had been putting it off for weeks."}
  ]
}
''';

/// 假服务:只换 analyze,生产链路不变
class _FakeService extends BackTranslateService {
  _FakeService({this.fail = false});

  final bool fail;
  int calls = 0;
  String? lastReference;
  String? lastMine;

  @override
  bool get isConfigured => true;

  @override
  Future<BackTranslateResult?> analyze({
    required String reference,
    required String mine,
    bool save = true,
  }) async {
    calls++;
    lastReference = reference;
    lastMine = mine;
    if (fail) return null;
    return composeBackTranslateResult(
      reference: reference,
      mine: mine,
      parsed: parseBackTranslateResult(_modelJson),
    );
  }
}

Future<void> _pump(WidgetTester tester, BackTranslateService service) async {
  tester.view.physicalSize = const Size(393 * 2, 852 * 2);
  tester.view.devicePixelRatio = 2;
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: BackTranslateScreen(service: service),
    ),
  );
  await tester.pump();
}

Future<void> _fill(WidgetTester tester, String reference, String mine) async {
  final Finder fields = find.byType(TextField);
  await tester.enterText(fields.at(0), reference);
  await tester.pump();
  await tester.enterText(fields.at(1), mine);
  await tester.pump();
}

void main() {
  testWidgets('只有一份文本:提交不了,而且说清缺哪份', (tester) async {
    final _FakeService service = _FakeService();
    await _pump(tester, service);

    // 两份都空:提示 + 点按钮没有任何请求
    expect(find.textContaining('两份都要有内容才能对照'), findsOneWidget);
    await tester.tap(find.text('开始对照'));
    await tester.pump();
    expect(service.calls, 0, reason: '不满足条件时点按钮不能发请求(不是假按钮)');

    // 只填原文:提示缺「我的译文」
    await tester.enterText(find.byType(TextField).first, _reference);
    await tester.pump();
    expect(find.textContaining('还缺「我的译文」'), findsOneWidget);
    await tester.tap(find.text('开始对照'));
    await tester.pump();
    expect(service.calls, 0);
  });

  testWidgets('两份都在:并排对照 + 原文为什么 + 差在哪 + 下一版 + 两块反馈', (tester) async {
    final _FakeService service = _FakeService();
    await _pump(tester, service);
    await _fill(tester, _reference, _mine);

    expect(find.textContaining('还缺'), findsNothing);
    await tester.tap(find.text('开始对照'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(service.calls, 1);
    expect(service.lastReference, contains('whole afternoon'));
    expect(service.lastMine, contains('delayed it'));

    // 对照区的四块
    expect(find.text('并排对照'), findsOneWidget);
    expect(find.text('原文为什么这么写'), findsOneWidget);
    expect(find.text('我和原文差在哪'), findsOneWidget);
    expect(find.text('下一版可以这样写'), findsOneWidget);
    // 原来的改错两块(共用渲染)
    expect(find.text('内容：说了什么'), findsOneWidget);
    expect(find.text('语言：怎么说'), findsOneWidget);
    // 具体内容真的在
    expect(find.text('信息顺序'), findsWidgets);
    expect(find.text('词选得更准'), findsOneWidget);
    expect(find.textContaining('finish reading 强调读完了'), findsOneWidget);
    expect(find.textContaining('She had been putting it off for weeks'), findsWidgets);
    // 结果出来后底部按钮变成「再对照一次」(仍只有一个主按钮)
    expect(find.text('再对照一次'), findsOneWidget);
    // 零分数
    expect(find.textContaining('总分'), findsNothing);
    expect(find.textContaining('维度'), findsNothing);
    expect(find.textContaining('rubric'), findsNothing);
  });

  testWidgets('服务失败:如实报错,不假装有对照', (tester) async {
    final _FakeService service = _FakeService(fail: true);
    await _pump(tester, service);
    await _fill(tester, _reference, _mine);
    await tester.tap(find.text('开始对照'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.textContaining('对照没回来'), findsOneWidget);
    expect(find.byType(BackTranslateCompareView), findsNothing);
    // 两份输入还在(不让用户重填)
    expect(find.text('开始对照'), findsOneWidget);
  });
}
