/// v2.37 · **反馈渲染行为**验收(照用户操作顺序,不是数代码字符串)。
///
/// 用户原话:
/// > 「不是现在这种随便给一句啥都不全面,给出的意见是两个方面——
/// >  1,内容本身、2,语言层面(词、语法、表达)。」
///
/// 这里用**真实的模型返回样本**喂给解析 + 渲染,断言用户看到什么:
/// 1. 空泛返回("整体不错/继续努力")→ 页面上**看不到这些空话**,
///    而是「这次没给出可执行建议」;
/// 2. 只有语言块 → 明确写「内容这块这次没给到」,不假装完整;
/// 3. 正常两块 → 标题、原句、为什么、怎么改全在页面,且**全屏无分数**;
/// 4. 写译批改(旧链路)与自由写用的是**同一套渲染**。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/output/widgets/expression_feedback_sections.dart';
import 'package:readflow/screens/output/widgets/freewrite_feedback_view.dart';
import 'package:readflow/screens/output/widgets/practice_result_view.dart';
import 'package:readflow/services/output_expression.dart';
import 'package:readflow/services/output_freewrite.dart';
import 'package:readflow/services/output_rubric.dart';

const String _twoBlock = '''
{"expression":{
 "content":{"passed":true,"verdict":"你说到了下班很累、想吃点热的，但没交代时间",
  "evidence":"Today I am very tired",
  "omissions":[{"span":"整篇","why":"读者不知道你是几点到家的","fix":"补一句 When I got home it was already nine."}],
  "structure":[{"span":"I want to eat something hot.","why":"结尾停在愿望上，没有收束","fix":"结尾补一句明天打算"}]},
 "language":[
  {"layer":"word","span":"I am very tired","kind":"搭配","why":"very tired 偏书面","fix":"I was completely exhausted","word":"exhausted"},
  {"layer":"grammar","span":"I want to eat something hot","kind":"时态","why":"已经发生的事要用过去时","fix":"I wanted to eat something hot"},
  {"layer":"expression","span":"That is all I want to say.","kind":"中式表达","why":"直译痕迹重","fix":"That's about it for today."}],
 "better":[{"original":"I am very tired","suggestion":"I'm wiped out.","why":"更口语"}]}}
''';

const String _vague = '''
{"expression":{"content":{"passed":true,"verdict":"整体不错，继续努力","omissions":[]},"language":[]}}
''';

const String _languageOnly = '''
{"expression":{"language":[
  {"layer":"grammar","span":"He go to school","kind":"主谓一致","why":"第三人称单数要加 s","fix":"He goes to school"}
]}}
''';

Future<void> _pump(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: SingleChildScrollView(child: child),
      ),
    ),
  );
  await tester.pump();
}

/// 全屏不许出现的分数口径(数字分/维度分/档位/rubric)
void _expectNoScores(WidgetTester tester) {
  for (final String banned in <String>[
    '总分',
    '维度',
    '档位',
    'rubric',
    '评分',
    '得分',
  ]) {
    expect(find.textContaining(banned), findsNothing,
        reason: '反馈里不该出现「$banned」');
  }
  expect(find.textContaining('78'), findsNothing);
}

void main() {
  testWidgets('空泛返回:不显示"不错/继续努力",只说明没给出可执行建议', (tester) async {
    final ExpressionFeedback feedback = parseExpressionFeedback(_vague)!;
    expect(feedback.hasActionable, isFalse);

    await _pump(tester, ExpressionFeedbackSections(feedback: feedback));

    // 空话一个字都不许露出来
    expect(find.textContaining('整体不错'), findsNothing);
    expect(find.textContaining('继续努力'), findsNothing);
    // 而是明说这次没有可执行建议
    expect(find.textContaining('这次没给出可执行建议'), findsOneWidget);
    expect(find.textContaining('没有可执行的建议'), findsOneWidget);
    _expectNoScores(tester);
  });

  testWidgets('只有语言块:明说"内容这块这次没给到",语言意见照常显示', (tester) async {
    final ExpressionFeedback feedback =
        parseExpressionFeedback(_languageOnly)!;
    await _pump(tester, ExpressionFeedbackSections(feedback: feedback));

    expect(find.text('内容：说了什么'), findsOneWidget);
    expect(find.textContaining('内容这块这次没给到'), findsOneWidget);
    expect(find.text('语言：怎么说'), findsOneWidget);
    expect(find.textContaining('He go to school'), findsOneWidget);
    expect(find.text('He goes to school'), findsOneWidget);
    expect(find.textContaining('第三人称单数要加 s'), findsOneWidget);
    _expectNoScores(tester);
  });

  testWidgets('正常两块:标题/原句/为什么/怎么改都在,全屏无分数', (tester) async {
    final ExpressionFeedback feedback = parseExpressionFeedback(_twoBlock)!;
    await _pump(tester, ExpressionFeedbackSections(feedback: feedback));

    // 两块标题
    expect(find.text('内容：说了什么'), findsOneWidget);
    expect(find.text('语言：怎么说'), findsOneWidget);
    // 内容:判断 + 依据 + 漏点 + 结构(每条都带 why/fix)
    expect(find.textContaining('没交代时间'), findsOneWidget);
    expect(find.textContaining('依据：Today I am very tired'), findsOneWidget);
    expect(find.textContaining('读者不知道你是几点到家的'), findsOneWidget);
    expect(find.textContaining('When I got home it was already nine'), findsOneWidget);
    expect(find.textContaining('结尾停在愿望上'), findsOneWidget);
    // 语言:三层 + 每条原句 + 改法
    expect(find.textContaining('I am very tired'), findsWidgets);
    expect(find.textContaining('very tired 偏书面'), findsOneWidget);
    expect(find.text('I was completely exhausted'), findsOneWidget);
    expect(find.textContaining('已经发生的事要用过去时'), findsOneWidget);
    expect(find.text('I wanted to eat something hot'), findsOneWidget);
    expect(find.textContaining('直译痕迹重'), findsOneWidget);
    // 更好的说法
    expect(find.text("I'm wiped out."), findsOneWidget);
    _expectNoScores(tester);
  });

  testWidgets('自由写反馈:改一版对照 + 两块,仍是零分数', (tester) async {
    final ExpressionFeedback expression = parseExpressionFeedback(_twoBlock)!;
    final FreeWriteFeedback feedback = composeFreeWriteFeedback(
      answer: 'I was completely exhausted today. I wanted something hot.',
      expression: expression,
      previousText: 'Today I am very tired. I want to eat something hot.',
      previousIssueCount: 2,
    );
    await _pump(tester, FreeWriteFeedbackView(feedback: feedback));

    expect(find.textContaining('改一版 · 前后对照'), findsOneWidget);
    expect(find.textContaining('比上一版'), findsOneWidget);
    expect(find.text('内容：说了什么'), findsOneWidget);
    expect(find.text('语言：怎么说'), findsOneWidget);
    _expectNoScores(tester);
  });

  testWidgets('写译批改(旧链路兜底)用的也是同一套两块渲染', (tester) async {
    const ScoredOutput scored = ScoredOutput(
      totalScore: 0,
      bandLabel: '',
      dimensions: <ScoredDimension>[
        ScoredDimension(
          key: 'content',
          label: '内容切题',
          score: 12,
          maxScore: 40,
          evidence: 'It took her the whole afternoon',
        ),
      ],
      issues: <ScoredIssue>[
        ScoredIssue(
          span: 'read the paper',
          type: '搭配',
          reason: 'finish reading 更自然',
          suggestion: 'finish reading the paper',
        ),
      ],
      summary: '意思基本到了，第二句搭配要改。',
    );
    await _pump(tester, const PracticeResultView(result: scored));

    expect(find.text('内容：说了什么'), findsOneWidget);
    expect(find.text('语言：怎么说'), findsOneWidget);
    expect(find.textContaining('意思基本到了'), findsOneWidget);
    expect(find.textContaining('read the paper'), findsWidgets);
    expect(find.textContaining('finish reading 更自然'), findsOneWidget);
    // 分数详情默认折叠 = 页面上没有分数
    _expectNoScores(tester);
  });
}
