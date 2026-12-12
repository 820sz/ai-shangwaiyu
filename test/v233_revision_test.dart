/// v2.33.5「改一版」验收：对照块真的渲染 + 流程真的接线（静态守门）。
///
/// 为什么要有静态守门：v2.32 曾经**声明**了「改一版」但流程没接线
/// （只有几个死状态字段，界面上点不出这个功能）。这条测试把"能点出来"钉住：
/// 结果页必须拿到 `revision`，底部必须有「改一版」，状态必须真的被读写。
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/output/widgets/practice_result_view.dart';
import 'package:readflow/services/output_expression_diff.dart';
import 'package:readflow/services/output_rubric.dart';

ScoredOutput _result() => const ScoredOutput(
      totalScore: 20,
      bandLabel: '中等偏上',
      dimensions: <ScoredDimension>[
        ScoredDimension(
          key: 'faithful',
          label: '忠实原文',
          score: 20,
          maxScore: 25,
          evidence: 'the whole afternoon 译对了',
        ),
      ],
      issues: <ScoredIssue>[
        ScoredIssue(
          span: 'read the paper',
          type: '时态',
          reason: 'finish reading 更自然',
          suggestion: 'finish reading the paper',
        ),
      ],
      correction: 'It took her the whole afternoon to finish reading the paper.',
      summary: '整体翻译准确，注意动宾搭配。',
    );

void main() {
  testWidgets('改一版对照块：原句↔新句 + 一句结论 都在页面上', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: SingleChildScrollView(
            child: PracticeResultView(
              result: _result(),
              title: '第 1 题 · 批改结果',
              revision: RevisionDiff(
                before: 'It took her the whole afternoon to read the paper.',
                after:
                    'It took her the whole afternoon to finish reading the paper.',
                digest: revisionDigest(
                  before: 'It took her the whole afternoon to read the paper.',
                  after:
                      'It took her the whole afternoon to finish reading the paper.',
                  prevIssueCount: 1,
                  nextIssueCount: 0,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.textContaining('改一版 · 对照'), findsOneWidget);
    // 结论句必须非空（digest 由本地算法生成，不调模型）
    expect(find.textContaining('比上一版'), findsWidgets);
    // 两版的句子都要能看到（原句/新句对照）
    expect(find.textContaining('afternoon'), findsWidgets);
  });

  test('流程守门：底部有「改一版」，并且真的把上一版喂给对照', () {
    final String flow =
        File('lib/screens/output/practice_flow_screen.dart').readAsStringSync();
    expect(flow.contains('label: \'改一版\''), isTrue,
        reason: '结果页底部必须能点到「改一版」');
    expect(flow.contains('void _startRevise()'), isTrue);
    expect(flow.contains('_previousTexts[_index] = text;'), isTrue,
        reason: '必须把上一版原文存下来，否则对照就是空的');
    expect(flow.contains('revision: _revisions[_index]'), isTrue,
        reason: '结果页必须拿到这一题的对照');
    expect(flow.contains('prevIssueCount: _previousIssues[_index] ?? 0'), isTrue,
        reason: '结论句要用真实的"上一版问题数"');
    // 「再写一遍」降级成结果页文字链，不能和「改一版」并排成两个同级按钮
    expect(flow.contains('onDiscard: _resetAnswer'), isTrue);
  });
}
