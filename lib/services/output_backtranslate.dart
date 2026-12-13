/// 输出 · **回译对照**(v2.37 · B4-4):原文 vs 我的译文 / 我的写法,**差异化分析**。
///
/// 用户原话:
/// > 「需要增加回译功能——即,用户可上传原英文或者译文,然后再上传自己写的答案,
/// >  ai 进行原来的作文改错的基础上增加一个原文对比环节即——原文为什么好,
/// >  原文和我写的表达有什么区别?——这种差异化分析。」
///
/// 所以一次提交拿四块东西(零分数、不排名):
/// 1. [ExpressionFeedback](内容 / 语言两块,= "原来的作文改错",渲染与自由写共用);
/// 2. **并排对照**:按句对齐,左原文 / 右我的([backTranslateAlignment],复用
///    [alignSentencePairs],不另造 diff);
/// 3. [OriginalIntent]:**原文为什么这么写**(逐句点出选词/信息顺序/连接词/语气/省略);
/// 4. [BackTranslatePair]:**我和原文差在哪**(同一意思两种表达并排 + 差异类型 + 怎么改);
/// 5. [ExpressionPoint] 列表:**下一版可以这样写**(2–3 条可直接照抄的改法)。
///
/// 纪律:
/// - 两份文本都有内容才能提交([backTranslateMissingHint] 给出同一句提示);
/// - 提示词强调**基于两份文本**比较,禁止"没读原文就夸原文";
/// - 记录落 Hive(稳定 key [BackTranslateStore.key]),不改 DB schema、不加依赖;
/// - 模型乱返回 → [BackTranslateResult.degraded],原文照样展示,不白屏。
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'deepseek_api.dart';
import 'output_backtranslate_store.dart';
import 'output_expression.dart';

export 'output_backtranslate_store.dart';

// ═══════════════════════════════════════════════════════════════════════
// 数据
// ═══════════════════════════════════════════════════════════════════════

/// 「原文为什么这么写」的一条:引用原文原句 + 写法意图 + 一句解释。
class OriginalIntent {
  /// 原文原句(照抄)
  final String source;

  /// 写法意图:选词更准 / 信息顺序 / 连接词 / 语气 / 省略 / 其他
  final String intent;

  /// 为什么这么写(中文一句)
  final String why;

  const OriginalIntent({
    required this.source,
    required this.intent,
    required this.why,
  });

  bool get isEmpty => source.trim().isEmpty && why.trim().isEmpty;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'source': source,
        'intent': intent,
        'why': why,
      };

  static OriginalIntent? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final item = OriginalIntent(
      source: _text(raw['source'] ?? raw['原文'] ?? raw['sentence']),
      intent: _text(raw['intent'] ?? raw['type'] ?? raw['意图']),
      why: _text(raw['why'] ?? raw['reason'] ?? raw['为什么']),
    );
    if (item.isEmpty) return null;
    return OriginalIntent(
      source: item.source,
      intent: item.intent.isEmpty ? '其他' : item.intent,
      why: item.why,
    );
  }
}

/// 「我和原文差在哪」的一条:同一意思的两种表达 + 差异类型 + 怎么改。
class BackTranslatePair {
  /// 原文这一句
  final String source;

  /// 我写的这一句
  final String mine;

  /// 差异类型:词选得更准 / 信息顺序 / 连接衔接 / 冗余 / 语气正式度 / 漏译 / 多译 / 其他
  final String type;

  /// 差在哪(必须引用两边的具体片段)
  final String why;

  /// 下一版可以怎么写(可直接抄)
  final String fix;

  const BackTranslatePair({
    required this.source,
    required this.mine,
    required this.type,
    required this.why,
    this.fix = '',
  });

  bool get isEmpty => source.trim().isEmpty && mine.trim().isEmpty && why.trim().isEmpty;

  bool get isActionable => why.trim().isNotEmpty;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'source': source,
        'mine': mine,
        'type': type,
        'why': why,
        'fix': fix,
      };

  static BackTranslatePair? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final pair = BackTranslatePair(
      source: _text(raw['source'] ?? raw['reference'] ?? raw['原文']),
      mine: _text(raw['mine'] ?? raw['answer'] ?? raw['我的']),
      type: _text(raw['type'] ?? raw['diff_type'] ?? raw['差异类型']),
      why: _text(raw['why'] ?? raw['reason'] ?? raw['差在哪']),
      fix: _text(raw['fix'] ?? raw['suggestion'] ?? raw['怎么改']),
    );
    if (pair.isEmpty) return null;
    return BackTranslatePair(
      source: pair.source,
      mine: pair.mine,
      type: pair.type.isEmpty ? '其他' : pair.type,
      why: pair.why,
      fix: pair.fix,
    );
  }
}

/// 一次回译对照的全部结果。
class BackTranslateResult {
  /// 原来的作文改错(内容 / 语言两块)
  final ExpressionFeedback feedback;

  /// 原文为什么这么写(逐句)
  final List<OriginalIntent> intents;

  /// 我和原文差在哪
  final List<BackTranslatePair> pairs;

  /// 下一版可以这样写(2–3 条可直接照抄)
  final List<ExpressionPoint> nextSteps;

  /// 并按句对齐的原文 ↔ 我的(本地算,复用 alignSentencePairs)
  final List<SentencePair> alignment;

  /// 降级:模型没按 JSON 返回时的原文
  final String rawText;

  const BackTranslateResult({
    this.feedback = const ExpressionFeedback(),
    this.intents = const <OriginalIntent>[],
    this.pairs = const <BackTranslatePair>[],
    this.nextSteps = const <ExpressionPoint>[],
    this.alignment = const <SentencePair>[],
    this.rawText = '',
  });

  factory BackTranslateResult.degraded(String text) =>
      BackTranslateResult(rawText: text.trim());

  bool get isDegraded => rawText.trim().isNotEmpty;

  /// 有没有真正可看的对照内容(只有"原文为什么"也算)
  bool get hasComparison =>
      isDegraded ||
      intents.isNotEmpty ||
      pairs.isNotEmpty ||
      nextSteps.isNotEmpty ||
      feedback.hasActionable;

  int get differenceCount => pairs.where((p) => p.isActionable).length;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'feedback': feedback.toJson(),
        'intents': <Map<String, dynamic>>[for (final i in intents) i.toJson()],
        'pairs': <Map<String, dynamic>>[for (final p in pairs) p.toJson()],
        'next': <Map<String, dynamic>>[for (final p in nextSteps) p.toJson()],
        if (rawText.trim().isNotEmpty) 'raw': rawText,
      };
}

// ═══════════════════════════════════════════════════════════════════════
// 提示词(纯函数)
// ═══════════════════════════════════════════════════════════════════════

/// 回译对照的系统提示词。**必须基于两份文本比较**:
/// 禁止"没读原文就夸原文",禁止空泛形容词,反馈里没有分数。
String buildBackTranslateSystemPrompt() => '''
你是回译对照教练。用户给两份文本:
- 【参考原文】一篇英文原文(或别人给定的中文译文——以用户给的语言为准);
- 【我的写法】用户自己写的译文/英文。
你**必须逐句对着两份文本比较**再说话:不许没读原文就夸原文,不许只给"不错/还行"。

${expressionBlockSpec()}

【回译对照额外要求】
1. 并排对照由系统按句切分,你**不用重复整段**;但要按"句对"给差异分析:
   pairs 里每条 {"source":"原文这一句(照抄)","mine":"我写的对应这句(照抄)",
   "type":"词选得更准|信息顺序|连接衔接|冗余|语气正式度|漏译|多译|其他",
   "why":"差在哪(必须引用两边具体片段,中文一句)","fix":"下一版这句怎么写(可直接抄)"};
   - 只写**确实有差异**的句子;完全对应的句子不要凑数;
   - 差异类型只能从上面那个列表里选一个。
2. intents:原文为什么这么写(0~4 条,选最值得学的)——
   {"source":"原文原句(照抄)","intent":"选词更准|信息顺序|连接词|语气|省略|其他","why":"为什么这样写更好(中文一句)"}.
   - 只在原文**确实处理得比用户版本好**时写;不要为了夸而夸。
3. nextSteps:下一版可以这样写(2~3 条,可直接照抄)——
   {"span":"我写的原句(照抄)","why":"这条改法的理由(引用两边)","fix":"改后的写法(能直接抄)"}.
4. 你还要给原来的作文改错:用 feedback 字段装「内容 / 语言」两块
   (结构同上,language 里可以用 fix 指出这条在"我的写法"里怎么改)。

【不要做的事】
- 不许出现任何分数、档位、百分比、评分标准、rubric、排名;
- 不许编造原文没有的信息/原文里没有的表达;
- 不许"整体不错/继续努力/有待提高"这类空话;
- 中文解释,英文示例(用户写的是中文就中文示例)。

【输出格式(只输出 JSON)】
{"feedback":{"content":{"passed":true,"verdict":"...","evidence":"...","praise":"...",
  "omissions":[{"span":"...","why":"...","fix":"..."}],"structure":[{"span":"...","why":"...","fix":"..."}]},
  "language":[{"layer":"word|grammar|expression","span":"...","kind":"搭配|用词|语法|时态|中式表达|冗余|其他","why":"...","fix":"...","word":"..."}],
  "better":[{"original":"...","suggestion":"...","why":"..."}]},
 "intents":[{"source":"...","intent":"选词更准","why":"..."}],
 "pairs":[{"source":"...","mine":"...","type":"词选得更准","why":"...","fix":"..."}],
 "nextSteps":[{"span":"...","why":"...","fix":"..."}]}''';

/// 回译对照的用户提示词(纯函数,可单测)。
String buildBackTranslateUserPrompt({
  required String reference,
  required String mine,
}) =>
    '【参考原文】\n${reference.trim()}\n\n'
    '【我的写法】\n${mine.trim()}\n\n'
    '请按「原文为什么这么写 / 我和原文差在哪 / 下一版可以这样写 / 内容+语言两块」'
    '四项回答(只给 JSON)。';

/// 两份文本的提交校验:缺哪份就说哪份(界面直接用这句话,不另写一套措辞)。
String? backTranslateMissingHint(String reference, String mine) {
  final bool hasRef = reference.trim().isNotEmpty;
  final bool hasMine = mine.trim().isNotEmpty;
  if (hasRef && hasMine) return null;
  if (!hasRef && !hasMine) return '两份都要有内容才能对照：先贴「参考原文」，再贴你的译文。';
  if (!hasRef) return '还缺「参考原文」：没有它就没法比较，也就没法说原文为什么好。';
  return '还缺「我的译文」：先写一版，才能和原文逐句对照。';
}

// ═══════════════════════════════════════════════════════════════════════
// 解析 / 组装(纯函数,可单测)
// ═══════════════════════════════════════════════════════════════════════

/// 模型返回 → [BackTranslateResult]。**绝不抛异常**:乱答就降级成纯文本。
BackTranslateResult parseBackTranslateResult(String content) {
  final String text = content.trim();
  if (text.isEmpty) return BackTranslateResult.degraded('');
  final Map<String, dynamic> map = _jsonObjectOf(text) ?? const {};
  if (map.isEmpty) return BackTranslateResult.degraded(text);

  final Object? feedbackNode =
      map['feedback'] ?? map['expression'] ?? map['反馈'];
  final ExpressionFeedback feedback = feedbackNode == null
      ? const ExpressionFeedback()
      : (parseExpressionFeedback(feedbackNode) ??
          ExpressionFeedback.fromJson(feedbackNode));

  final intents = <OriginalIntent>[];
  final rawIntents = map['intents'] ?? map['原文为什么'] ?? map['why_original'];
  if (rawIntents is List) {
    for (final item in rawIntents) {
      final parsed = OriginalIntent.fromJson(item);
      if (parsed != null) intents.add(parsed);
      if (intents.length >= 6) break;
    }
  }

  final pairs = <BackTranslatePair>[];
  final rawPairs = map['pairs'] ?? map['差异'] ?? map['differences'];
  if (rawPairs is List) {
    for (final item in rawPairs) {
      final parsed = BackTranslatePair.fromJson(item);
      // 只收"确实点了差异"的条目(why 为空的不算分析)
      if (parsed == null || parsed.why.trim().isEmpty) continue;
      pairs.add(parsed);
      if (pairs.length >= 10) break;
    }
  }

  final nextSteps = <ExpressionPoint>[];
  final rawNext = map['nextSteps'] ?? map['next'] ?? map['下一版'] ??
      map['next_version'];
  if (rawNext is List) {
    for (final item in rawNext) {
      final parsed = ExpressionPoint.fromJson(item);
      if (parsed != null) nextSteps.add(parsed);
      if (nextSteps.length >= 4) break;
    }
  }

  final result = BackTranslateResult(
    feedback: feedback,
    intents: intents,
    pairs: pairs,
    nextSteps: nextSteps,
  );
  // 一条有用信息都没有 = 等于没答,按降级处理(把原文给用户)
  if (!result.hasComparison) return BackTranslateResult.degraded(text);
  return result;
}

/// 把对照结果和两份文本拼起来:**并排对照由本地按句对齐**(不调模型)。
BackTranslateResult composeBackTranslateResult({
  required String reference,
  required String mine,
  required BackTranslateResult parsed,
  bool keepAlignment = true,
}) {
  if (!keepAlignment) return parsed;
  final List<SentencePair> alignment =
      alignSentencePairs(reference.trim(), mine.trim());
  return BackTranslateResult(
    feedback: parsed.feedback,
    intents: parsed.intents,
    pairs: parsed.pairs,
    nextSteps: parsed.nextSteps,
    alignment: alignment,
    rawText: parsed.rawText,
  );
}

// ═══════════════════════════════════════════════════════════════════════
// Hive 记录(稳定 key,不改 DB schema)
// ═══════════════════════════════════════════════════════════════════════

/// 回译对照服务:一次 AI 调用出「两块反馈 + 三项对照」,零分数。
class BackTranslateService {
  BackTranslateService({DeepseekApiService? api})
      : _api = api ?? DeepseekApiService();

  final DeepseekApiService _api;

  bool get isConfigured => _api.isConfigured;

  /// 两份文本都有内容才提交;返回 null = 未配置/失败/缺文本。
  Future<BackTranslateResult?> analyze({
    required String reference,
    required String mine,
    bool save = true,
  }) async {
    if (backTranslateMissingHint(reference, mine) != null) return null;
    String? content;
    try {
      content = await _api.completeJson(
        system: buildBackTranslateSystemPrompt(),
        user: buildBackTranslateUserPrompt(
          reference: reference,
          mine: mine,
        ),
        // 对照 + 两块反馈比单篇反馈长,给足输出预算
        maxTokens: 3200,
        temperature: 0.3,
        thinkingLevel: 'low',
      );
    } catch (e) {
      debugPrint('ReadFlow 回译对照失败: $e');
      return null;
    }
    if (content == null || content.trim().isEmpty) return null;
    final parsed = composeBackTranslateResult(
      reference: reference,
      mine: mine,
      parsed: parseBackTranslateResult(content),
    );
    if (save) {
      await BackTranslateStore.append(BackTranslateRecord(
        id: DateTime.now().millisecondsSinceEpoch,
        reference: reference.trim(),
        mine: mine.trim(),
        createdAt: DateTime.now(),
        result: parsed.toJson(),
      ));
    }
    return parsed;
  }
}

// ── 小工具 ────────────────────────────────────────────────────────────

/// 从模型输出里抠出 JSON 对象(兼容 ```围栏 / 前置说明 / 尾逗号)。
Map<String, dynamic>? _jsonObjectOf(String content) {
  String text = content.trim();
  final fence = RegExp(r'```(?:json|JSON)?\s*([\s\S]*?)```').firstMatch(text);
  if (fence != null) text = (fence.group(1) ?? '').trim();
  final int start = text.indexOf('{');
  final int end = text.lastIndexOf('}');
  if (start < 0 || end <= start) return null;
  final candidate = _stripTrailingCommas(text.substring(start, end + 1));
  try {
    final decoded = jsonDecode(candidate);
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
  } catch (e) {
    debugPrint('ReadFlow 回译对照 JSON 解析失败(已降级): $e');
  }
  return null;
}

/// 去掉 "逗号后面紧跟 } 或 ]" 这种模型高频小错
String _stripTrailingCommas(String source) =>
    source.replaceAllMapped(RegExp(r',(\s*[}\]])'), (m) => m.group(1) ?? '');

String _text(Object? raw) => '${raw ?? ''}'.trim();

