/// 自由写（v2.35 · brief B2）· 服务层验收：三段反馈、**零分数**、改一版 diff、Hive 记录。
///
/// 验收硬标准（`docs/05-2026-12_整理/BRIEF-B2-freewrite.md` §D）：
/// - 只有三段反馈（意思到没到 / 哪里不自然 / 更好的说法）；
/// - **0 个分数 / 0 个维度分 / 0 个 rubric**：不是"界面不显示"，是这一层根本
///   不收分数 —— 模型就算塞了 `total_score`/`dimensions`，落到记录里也没有分数字段；
/// - 「改一版」有前后逐句对比（复用 `RevisionDiff`，本地纯函数，不调模型）。
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/services/output_expression.dart';
import 'package:readflow/services/output_freewrite.dart';

/// 一份"模型真实会返回的样子"（含三段 + 额外被要求别给的分数，验证零分数）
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
      {
        "span": "I am very tired",
        "kind": "搭配",
        "why": "very tired 偏书面，下班口语更常说 exhausted",
        "fix": "I was completely exhausted",
        "word": "exhausted"
      }
    ],
    "better": [
      {
        "original": "I am very tired",
        "suggestion": "I'm completely worn out.",
        "why": "worn out 更像下班后的口语，也更贴合你后面那句"
      }
    ]
  }
}
''';

const String _answer = 'Today I am very tired. I want to eat something hot.';

/// 递归检查一份 JSON 里没有任何分数口径的字段（record 落 Hive 前必须干净）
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
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await Directory.systemTemp.createTemp('rf_freewrite_svc');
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

  // ── 提示词：三段 + 零分数 ──────────────────────────────────────────

  test('提示词只有三段反馈，并明确禁止分数/维度分/rubric/字数要求', () {
    final String system = buildFreeWriteSystemPrompt();
    expect(system.contains('meaning'), isTrue, reason: '缺 ① 意思到没到');
    expect(system.contains('natural'), isTrue, reason: '缺 ② 哪里不自然');
    expect(system.contains('better'), isTrue, reason: '缺 ③ 更好的说法');
    expect(system.contains('照抄用户原句'), isTrue, reason: '必须引用原句');
    expect(system.contains('只输出 JSON'), isTrue, reason: 'JSON 结构要写死');
    // 禁止项要**写在提示词里**，而不是靠解析器丢字段
    expect(system.contains('不许出现任何分数'), isTrue);
    expect(system.contains('字数要求'), isTrue);
    // 话题不是命题作文
    expect(system.contains('跑题不算错'), isTrue);
  });

  test('用户提示词带上话题起头；改一版时复用 revisionNote 的措辞', () {
    final String first = buildFreeWriteUserPrompt(
      text: _answer,
      topic: FreeWriteTopic.daily,
    );
    expect(first.contains('日常'), isTrue);
    expect(first.contains(_answer), isTrue);
    expect(first.contains('第二版'), isFalse);

    final String revised = buildFreeWriteUserPrompt(
      text: _answer,
      topic: FreeWriteTopic.work,
      previousText: 'Yesterday I am very tired.',
    );
    expect(revised.contains('第二版'), isTrue, reason: '改一版要告诉模型这是第二版');
    expect(revised.contains('Yesterday I am very tired.'), isTrue,
        reason: '上一版原文要带给模型对照');
  });

  // ── 三段解析 ─────────────────────────────────────────────────────

  test('解析出三段：意思到没到 / 哪里不自然 / 更好的说法', () {
    final ExpressionFeedback? expression = parseExpressionFeedback(_modelJson);
    expect(expression, isNotNull);
    final FreeWriteFeedback result = composeFreeWriteFeedback(
      answer: _answer,
      expression: expression!,
    );
    expect(result.issueCount, 1);
    expect(result.expression.meaning.passed, isTrue);
    expect(result.expression.meaning.comment, contains('意思到了'));
    expect(result.expression.meaning.omitted.single, contains('几点到家'));
    expect(result.expression.natural.single.span, 'I am very tired');
    expect(result.expression.natural.single.kind, '搭配');
    expect(result.expression.natural.single.fix, 'I was completely exhausted');
    expect(result.expression.better.single.suggestion,
        'I\'m completely worn out.');
    expect(result.revision, isNull, reason: '第一次提交没有对照');
    expect(describeFreeWrite(result), contains('natural(1)'));
  });

  test('模型返回纯文本时降级而不是崩：原文照样给用户看', () {
    final FreeWriteFeedback result = composeFreeWriteFeedback(
      answer: _answer,
      expression: ExpressionFeedback.degraded('写得不别扭，就是有点短。'),
    );
    expect(result.isDegraded, isTrue);
    expect(result.expression.rawText, '写得不别扭，就是有点短。');
    expect(result.isEmpty, isFalse, reason: '降级不该被当成空结果');
  });

  // ── 零分数（硬标准）──────────────────────────────────────────────

  test('零分数：模型塞了 total_score/dimensions，记录里也没有任何分数字段', () {
    final ExpressionFeedback expression = parseExpressionFeedback(_modelJson)!;
    final FreeWriteFeedback result = composeFreeWriteFeedback(
      answer: _answer,
      expression: expression,
    );
    final Map<String, dynamic> json = result.toJson();
    expect(json.keys.toSet(),
        <String>{'answer', 'before', 'expression'},
        reason: '反馈结构里不允许出现分数字段');
    expect(_hasScoreField(json), isFalse,
        reason: '连嵌套的 score/band/dimension 都不许留在记录里');
    // 三段可以序列化回来（复盘用），且仍然没有分数
    final ExpressionFeedback roundTrip =
        ExpressionFeedback.fromJson(json['expression']);
    expect(roundTrip.natural.length, 1);
    expect(roundTrip.better.length, 1);
  });

  // ── 改一版：前后逐句对比 ─────────────────────────────────────────

  test('改一版：给出前后对照 + 一句结论，且段落真的逐句配对', () {
    const String before =
        'Today I am very tired. I want to eat something hot.';
    const String after =
        'I was completely exhausted today. I wanted something hot to eat.';
    final FreeWriteFeedback result = composeFreeWriteFeedback(
      answer: after,
      expression: parseExpressionFeedback(_modelJson)!,
      previousText: before,
      previousIssueCount: 2,
    );
    expect(result.isRevision, isTrue);
    expect(result.before, before);
    final RevisionDiff diff = result.revision!;
    expect(diff.before, before);
    expect(diff.after, after);
    expect(diff.isUnchanged, isFalse);
    expect(diff.digest.trim(), isNotEmpty);
    final List<SentencePair> changed =
        diff.pairs.where((p) => p.isChanged).toList();
    expect(changed, isNotEmpty, reason: '改过就必须能看出哪句变了');
    // 逐词 diff 要真的标出删/增（不是整段重画）
    final List<DiffSegment> segments = diffTokens(before, after);
    expect(segments.any((s) => s.removed), isTrue);
    expect(segments.any((s) => s.added), isTrue);
    expect(diff.digest.contains('处'), isTrue,
        reason: '结论句要能说出"少了几处/还剩几处"');
  });

  test('一字未改也诚实：结论直接说没有变化', () {
    final FreeWriteFeedback result = composeFreeWriteFeedback(
      answer: _answer,
      expression: parseExpressionFeedback(_modelJson)!,
      previousText: '  $_answer  ',
    );
    expect(result.revision!.isUnchanged, isTrue);
    expect(result.revision!.digest.contains('没有变化'), isTrue);
  });

  // ── Hive 记录（稳定 key，不动 DB schema）──────────────────────────

  test('记录落 Hive：最近一条可读回，新记录排在最前', () async {
    final FreeWriteFeedback first = composeFreeWriteFeedback(
      answer: 'The first piece.',
      expression: parseExpressionFeedback(_modelJson)!,
    );
    await FreeWriteStore.append(
      FreeWriteRecord.fromFeedback(first, topic: FreeWriteTopic.daily),
    );
    final FreeWriteFeedback second = composeFreeWriteFeedback(
      answer: 'The second piece.',
      expression: ExpressionFeedback.degraded('第二次的纯文本反馈'),
    );
    await FreeWriteStore.append(
      FreeWriteRecord.fromFeedback(second, topic: FreeWriteTopic.opinion),
    );

    expect(FreeWriteStore.key, 'output_freewrite_v1', reason: 'key 必须稳定');
    final List<FreeWriteRecord> all = FreeWriteStore.loadAll();
    expect(all.length, 2);
    expect(all.first.text, 'The second piece.');
    expect(all.first.topicId, 'opinion');
    expect(all.first.feedback, isNotEmpty, reason: '反馈随记录一起存');
    expect(FreeWriteStore.latest()!.text, 'The second piece.');
    expect(FreeWriteTopic.byId(all.first.topicId), FreeWriteTopic.opinion);
  });

  test('记录只留最近 30 条，坏数据跳过', () async {
    for (var i = 0; i < FreeWriteStore.maxRecords + 5; i++) {
      await FreeWriteStore.append(FreeWriteRecord(
        id: i,
        topicId: '',
        text: 'piece $i',
        createdAt: DateTime(2026, 12, 13, 10, 0).add(Duration(minutes: i)),
      ));
    }
    final List<FreeWriteRecord> all = FreeWriteStore.loadAll();
    expect(all.length, FreeWriteStore.maxRecords);
    expect(all.first.text, 'piece 34');
    expect(FreeWriteRecord.fromJson(<String, dynamic>{'text': '  '}), isNull);
    expect(FreeWriteRecord.fromJson('坏数据'), isNull);
  });

  // ── 小工具 ───────────────────────────────────────────────────────

  test('字词数：英文按词、中文按字，没字数门槛', () {
    expect(freeWriteWordCount(''), 0);
    expect(freeWriteWordCount('   '), 0);
    expect(freeWriteWordCount('Hello world'), 2);
    expect(freeWriteWordCount("I'm worn out"), 3);
    expect(freeWriteWordCount('今天很累'), 4);
    // 中文按字(2) + 英文按词(3)
    expect(freeWriteWordCount('今天 I am tired'), 5);
  });

  test('话题 chips：四个起头，id 稳定可还原', () {
    expect(FreeWriteTopic.values.length, 4);
    expect(FreeWriteTopic.values.map((t) => t.label).toList(),
        <String>['日常', '工作', '观点', '自由写']);
    expect(FreeWriteTopic.byId('daily'), FreeWriteTopic.daily);
    expect(FreeWriteTopic.byId('nope'), isNull);
  });
}
