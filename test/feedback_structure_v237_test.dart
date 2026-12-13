/// v2.37 · **反馈结构化**验收(内容 / 语言两块,零分数)。
///
/// 用户原话(方向纠正):
/// > 「只是说不要打分、不要有应试评分标准,而不是现在这种随便给一句啥都不全面,
/// >  给出的意见是两个方面——1,内容本身、2,语言层面(词、语法、表达)。」
///
/// 这里守的是**行为**(不是数代码字符串):
/// 1. 两块都能解析出来,每条都有 span + why + fix;
/// 2. **只给评价、没给改法**的条目被丢弃并计入 `rejected`(不合格);
/// 3. 一份全是空话的返回 → `hasActionable == false`(界面据此不显示空话);
/// 4. 缺哪块能看出来(`contentProvided` / `languageProvided`),不假装完整;
/// 5. 仍然零分数(序列化结果里没有任何 score/band/dimension 字段);
/// 6. 旧三段结构仍能读(历史记录不白屏)。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/screens/output/widgets/practice_result_view.dart'
    show synthesizeExpressionFeedback;
import 'package:readflow/services/output_expression.dart';
import 'package:readflow/services/output_rubric.dart';

/// 一份"模型按新规格返回的样子":两块 + 三层语言 + 更好的说法
const String _twoBlock = '''
{"expression":{
 "content":{"passed":true,"verdict":"你说到了下班很累、想吃点热的，但没交代时间",
  "evidence":"Today I am very tired",
  "praise":"",
  "omissions":[{"span":"整篇","why":"读者不知道你是几点到家的","fix":"补一句 When I got home it was already nine."}],
  "structure":[{"span":"I want to eat something hot.","why":"结尾停在愿望上，没有收束","fix":"结尾补一句明天打算，比如 Tomorrow I will leave earlier."}]},
 "language":[
  {"layer":"word","span":"I am very tired","kind":"搭配","why":"very tired 偏书面，下班口语更常说 exhausted","fix":"I was completely exhausted","word":"exhausted"},
  {"layer":"grammar","span":"I want to eat something hot","kind":"时态","why":"叙述已经发生的事要用过去时","fix":"I wanted to eat something hot","word":""},
  {"layer":"expression","span":"That is all I want to say.","kind":"中式表达","why":"直译痕迹重，英语母语者少这么说","fix":"That's about it for today.","word":""}],
 "better":[{"original":"I am very tired","suggestion":"I'm wiped out.","why":"更口语，也更短"}]}}
''';

/// 一份**空泛**返回:只有"不错/继续努力",没有一条可执行意见
const String _vague = '''
{"expression":{"content":{"passed":true,"verdict":"整体不错，继续努力","omissions":[]},"language":[]}}
''';

/// 只有语言块、没有内容块
const String _languageOnly = '''
{"expression":{"language":[
  {"layer":"grammar","span":"He go to school","kind":"主谓一致","why":"第三人称单数要加 s","fix":"He goes to school"}
]}}
''';

/// 有意见但**没给改法** → 不合格,应被丢弃并计数
const String _noFix = '''
{"expression":{
 "content":{"verdict":"还行","omissions":[{"span":"整篇","why":"漏了细节"}]},
 "language":[{"layer":"word","span":"I am very tired","kind":"搭配","why":"偏书面"}]}}
''';

/// 旧三段结构(历史记录/老链路),必须仍然能读
const String _legacy = '''
{"expression":{
 "meaning":{"passed":true,"comment":"意思到了","omitted":["没交代是几点到家"]},
 "natural":[{"span":"I am very tired","kind":"搭配","why":"偏书面","fix":"I was exhausted"}],
 "better":[{"original":"I am very tired","suggestion":"I'm worn out.","why":"更口语"}]}}
''';

/// 递归检查:序列化结果里没有任何分数口径的字段
bool _hasScoreField(Object? node) {
  const List<String> banned = <String>[
    'score',
    'total_score',
    'band',
    'dimension',
    'rubric',
    'grade',
    'percent',
  ];
  if (node is Map) {
    for (final MapEntry<Object?, Object?> e in node.entries) {
      final String key = '${e.key}'.toLowerCase();
      if (banned.any(key.contains)) return true;
      if (_hasScoreField(e.value)) return true;
    }
    return false;
  }
  if (node is List) return node.any(_hasScoreField);
  return false;
}

void main() {
  test('两块都能解析:每条意见都有 原句 + 为什么 + 怎么改', () {
    final ExpressionFeedback? feedback = parseExpressionFeedback(_twoBlock);
    expect(feedback, isNotNull);

    // ① 内容块
    expect(feedback!.contentProvided, isTrue);
    expect(feedback.content.verdict, contains('下班很累'));
    expect(feedback.content.evidence, 'Today I am very tired');
    expect(feedback.content.omissions, hasLength(1));
    expect(feedback.content.omissions.single.isActionable, isTrue);
    expect(feedback.content.omissions.single.span, '整篇');
    expect(feedback.content.omissions.single.fix, contains('already nine'));
    expect(feedback.content.structure, hasLength(1));
    expect(feedback.content.structure.single.isActionable, isTrue);

    // ② 语言块:词 / 语法 / 表达 三层都在
    expect(feedback.languageProvided, isTrue);
    expect(feedback.wordIssues, hasLength(1));
    expect(feedback.grammarIssues, hasLength(1));
    expect(feedback.expressionIssues, hasLength(1));
    for (final ExpressionIssue issue in feedback.natural) {
      expect(issue.isActionable, isTrue,
          reason: '每条语言意见都必须能照着改');
      expect(issue.span.trim(), isNotEmpty);
      expect(issue.why.trim(), isNotEmpty);
      expect(issue.fix.trim(), isNotEmpty);
    }
    // 层是模型标的那层,不是按 kind 瞎猜
    expect(feedback.wordIssues.single.kind, '搭配');
    expect(feedback.grammarIssues.single.kind, '时态');

    // ③ 更好的说法
    expect(feedback.better.single.suggestion, "I'm wiped out.");
    expect(feedback.hasActionable, isTrue);
    expect(feedback.rejected, 0, reason: '这份都是合格意见');
    expect(feedback.actionableCount, 5, reason: '2 条内容 + 3 条语言');
  });

  test('空泛返回:只有"不错/继续努力" → 没有任何可执行意见', () {
    final ExpressionFeedback? feedback = parseExpressionFeedback(_vague);
    expect(feedback, isNotNull, reason: '结构合法就要解析出来,由界面决定不显示空话');
    expect(feedback!.hasActionable, isFalse,
        reason: '只给评价没给位置/改法 = 没有可执行建议');
    expect(feedback.actionableCount, 0);
    expect(feedback.content.verdict, contains('不错'));
  });

  test('只给评价没给改法 → 解析层丢弃并计入不合格', () {
    final ExpressionFeedback? feedback = parseExpressionFeedback(_noFix);
    expect(feedback, isNotNull);
    expect(feedback!.rejected, 2, reason: '1 条漏点 + 1 条语言意见都缺 fix');
    expect(feedback.natural, isEmpty);
    expect(feedback.content.omissions, isEmpty);
    expect(feedback.hasActionable, isFalse);
  });

  test('缺哪块看得出来:只有语言块 → contentProvided=false', () {
    final ExpressionFeedback feedback = parseExpressionFeedback(_languageOnly)!;
    expect(feedback.contentProvided, isFalse,
        reason: '界面据此明说"内容这块这次没给到",不许假装完整');
    expect(feedback.languageProvided, isTrue);
    expect(feedback.grammarIssues.single.fix, 'He goes to school');
  });

  test('零分数:序列化结果里没有任何 score/band/dimension 字段', () {
    final ExpressionFeedback feedback = parseExpressionFeedback(_twoBlock)!;
    final Map<String, dynamic> json = feedback.toJson();
    expect(_hasScoreField(json), isFalse);
    expect(json.containsKey('content'), isTrue);
    expect(json.containsKey('language'), isTrue);
    // 回读也不会多出分数
    final ExpressionFeedback roundTrip = ExpressionFeedback.fromJson(json);
    expect(roundTrip.wordIssues, hasLength(1));
    expect(roundTrip.content.structure, hasLength(1));
  });

  test('旧三段结构仍能读(历史记录不白屏),且不误判为不合格', () {
    final ExpressionFeedback? feedback = parseExpressionFeedback(_legacy);
    expect(feedback, isNotNull);
    expect(feedback!.contentProvided, isTrue, reason: 'meaning 折成内容块');
    expect(feedback.content.verdict, '意思到了');
    expect(feedback.content.omissions.single.why, contains('几点到家'));
    expect(feedback.natural.single.fix, 'I was exhausted');
    expect(feedback.languageProvided, isTrue);
    expect(feedback.rejected, 0, reason: '旧数据宽松读,不按新不合格规则丢弃');
  });

  test('提示词:两块规格只有一处出处,评分链路与自由写共用', () {
    final String spec = expressionBlockSpec();
    for (final String need in <String>[
      '内容',
      '语言',
      'span',
      'why',
      'fix',
      'word / grammar / expression',
      '不合格',
    ]) {
      expect(spec.contains(need), isTrue, reason: '规格里缺「$need」');
    }
    // 评分链路追加的段落必须包含同一份规格
    expect(expressionPromptSection().contains(spec), isTrue);
    // 自由写提示词也必须是同一份(不许两处各写一份再漂移)
    expect(buildFreeWriteSystemPrompt().contains(spec), isTrue);
    // 明确禁止空泛
    expect(spec.contains('整体不错'), isTrue);
    expect(spec.contains('具体位置'), isTrue);
  });

  test('旧链路兜底(synthesizeExpressionFeedback)也产出两块', () {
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
    final ExpressionFeedback feedback = synthesizeExpressionFeedback(scored);
    expect(feedback.contentProvided, isTrue);
    expect(feedback.languageProvided, isTrue);
    expect(feedback.content.verdict, contains('意思基本到了'));
    expect(feedback.natural.single.span, 'read the paper');
    expect(feedback.natural.single.isActionable, isTrue);
    expect(feedback.hasActionable, isTrue);
  });

  test('语言分层:模型没标层时按 kind 反推', () {
    expect(ExpressionLayer.forKind('搭配'), ExpressionLayer.word);
    expect(ExpressionLayer.forKind('拼写'), ExpressionLayer.word);
    expect(ExpressionLayer.forKind('时态'), ExpressionLayer.grammar);
    expect(ExpressionLayer.forKind('主谓一致'), ExpressionLayer.grammar);
    expect(ExpressionLayer.forKind('中式表达'), ExpressionLayer.expression);
    expect(ExpressionLayer.forKind(''), ExpressionLayer.expression);
  });

  test('解析容错:乱答/空串不会抛异常', () {
    expect(parseExpressionFeedback('今天写得不错'), isNull);
    expect(parseExpressionFeedback(''), isNull);
    expect(parseExpressionFeedback('{坏 JSON'), isNull);
    expect(parseExpressionFeedback(<String, dynamic>{}), isNull);
    final ExpressionFeedback degraded =
        parseExpressionFeedback('''{"expression":{"raw":"整段原始反馈"}}''') ??
            ExpressionFeedback.degraded('整段原始反馈');
    expect(degraded.rawText, '整段原始反馈');
    expect(degraded.isDegraded, isTrue);
  });
}
