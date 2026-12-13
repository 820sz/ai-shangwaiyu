/// 输出反馈「① 内容 / ② 语言」两块（v2.37）· 行为测试。
///
/// 用户原话：「只是说不要打分、不要有应试评分标准，而不是现在这种随便给一句
/// 啥都不全面，给出的意见是两个方面——1，内容本身、2，语言层面（词、语法、表达）。」
///
/// 这里守三件事（都是用户看得见的行为，不是代码里有某个字符串）：
/// 1. 两块都齐 → 标题「内容」「语言」都在，语言的条能被分到 词/语法/表达；
/// 2. 内容块缺 → 界面**明说**"这块这次没给到"，不假装完整；
/// 3. 整份是空话（"不错/继续努力"、没改法）→ 不显示空话，改成"没给出可执行建议"。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/output/widgets/expression_feedback_sections.dart';
import 'package:readflow/services/output_expression.dart';

/// 两块齐全的一份模型返回
Map<String, Object?> _full() => <String, Object?>{
      'content': <String, Object?>{
        'passed': true,
        'verdict': '你想说"通勤太累、想吃点热的"，意思到了',
        'evidence': '开头交代了下班、结尾提到想吃热的',
        'omissions': <Object?>[
          <String, Object?>{
            'span': 'I want to eat something hot',
            'why': '没说为什么想吃热的（冷、饿、还是想放松）',
            'fix': '加一句 I was freezing after the long ride home',
          },
        ],
      },
      'natural': <Object?>[
        <String, Object?>{
          'span': 'I am very tired',
          'kind': '搭配',
          'why': 'very tired 偏书面，下班口语更常说 exhausted',
          'fix': 'I was completely exhausted',
        },
        <String, Object?>{
          'span': 'I want to eat',
          'kind': '时态',
          'why': '叙述已经发生的一天，用过去时更一致',
          'fix': 'I wanted to eat',
        },
      ],
      'better': <Object?>[
        <String, Object?>{
          'original': 'I want to eat something hot',
          'suggestion': 'I was dying for something hot',
          'why': '更口语，也更贴合"累到极致"的语气',
        },
      ],
    };

Future<void> _pump(WidgetTester tester, Map<String, Object?> json) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: ExpressionFeedbackSections(
            feedback: ExpressionFeedback.fromJson(json),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('两块齐全：内容/语言都在，语言的条分到 词/语法/表达', (tester) async {
    await _pump(tester, _full());

    expect(find.textContaining('内容'), findsWidgets);
    expect(find.textContaining('语言'), findsWidgets);
    // 内容块的具体判断与改法
    expect(find.textContaining('意思到了'), findsWidgets);
    expect(find.textContaining('I was freezing'), findsWidgets);
    // 语言块按 kind 分组：搭配 → 词，时态 → 语法
    expect(find.text('词'), findsWidgets);
    expect(find.text('语法'), findsWidgets);
    // 每条都带原句与改法
    expect(find.textContaining('I am very tired'), findsWidgets);
    expect(find.textContaining('I was completely exhausted'), findsWidgets);
    // 零分数
    expect(find.textContaining('分'), findsNothing,
        reason: '反馈里不该再出现任何分数口径');
  });

  testWidgets('内容块缺：明说"没给到"，不假装完整', (tester) async {
    final Map<String, Object?> onlyLanguage = Map<String, Object?>.of(_full())
      ..remove('content');
    await _pump(tester, onlyLanguage);

    expect(find.textContaining('内容'), findsWidgets);
    expect(find.textContaining('没给到'), findsWidgets,
        reason: '内容这块缺了要如实说，不能静默省略');
    // 语言块照常显示
    expect(find.textContaining('I was completely exhausted'), findsWidgets);
  });

  testWidgets('整份空话：不显示"不错/继续努力"，改成没给出可执行建议', (tester) async {
    await _pump(tester, <String, Object?>{
      'content': <String, Object?>{
        'passed': true,
        'verdict': '不错',
      },
      'natural': <Object?>[
        <String, Object?>{'span': 'I am very tired', 'kind': '用词', 'why': '继续努力'},
      ],
    });

    // 空话不能被当成"判断"或"问题"显示出来
    //（界面自己的降级说明里会引用"不错/再努力"这几个字来解释丢了几条，那是说明不是意见）
    expect(find.text('不错'), findsNothing);
    expect(find.textContaining('继续努力'), findsNothing);
    expect(find.textContaining('可执行'), findsWidgets,
        reason: '没有改法的意见要明说"没给出可执行建议"');
  });

  test('解析契约：content 块与不合格意见计数', () {
    final ExpressionFeedback fb = ExpressionFeedback.fromJson(_full());
    expect(fb.contentProvided, isTrue);
    expect(fb.languageProvided, isTrue);
    expect(fb.wordIssues, hasLength(1));
    expect(fb.grammarIssues, hasLength(1));
    expect(fb.expressionIssues, isEmpty);
    expect(fb.hasActionable, isTrue);

    // 一条没有 fix 的意见 = 不合格，计进 rejected
    final ExpressionFeedback weak = ExpressionFeedback.fromJson(<String, Object?>{
      'natural': <Object?>[
        <String, Object?>{'span': 'abc', 'kind': '用词', 'why': '不够正式'},
        <String, Object?>{
          'span': 'def',
          'kind': '用词',
          'why': '不够正式',
          'fix': 'ghi',
        },
      ],
    });
    expect(weak.rejected, 1);
    expect(weak.contentProvided, isFalse);
  });
}
