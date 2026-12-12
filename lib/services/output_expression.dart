/// 输出反馈 v2「三段式表达反馈」:把"评分器"换成**能照着改的反馈**。
///
/// 用户 2026-12-13 的原话:「输出界面现在是纯为应试而生了……怎么把功能、分类、
/// 交互做好,让软件真正有用」。产品方向(`docs/05-2026-12_整理/PRODUCT-FUNCTION-V2.md`
/// §6)定的是:每次提交先回答三件事,分数退到可选:
///
/// 1. **意思到没到** —— 有没有说清楚、跑题/漏点([ExpressionMeaning]);
/// 2. **哪里不自然** —— 语法/搭配/中式表达的具体片段([ExpressionIssue]);
/// 3. **更好的说法** —— 可以直接抄用的地道表达([ExpressionBetter])。
///
/// 纪律(和评分层同一套):
/// - **一次调用出三段 + 分数**:提示词只加字段不加请求([expressionPromptSection]);
/// - **解析全程容错**:字段缺失/大小写/中文键/纯文本都能降级,绝不抛异常
///   ([parseExpressionFeedback] / [ExpressionFeedback.degraded]);
/// - **不新增 DB**:三段反馈随 [ScoredOutput] 的 `score_json` 一起存(TEXT,零迁移)。
///
/// 「改一版」的对照也在这里:纯函数 [diffTokens] / [alignSentencePairs] /
/// [revisionDigest] —— 不调模型,所以改一版只多一次**反馈调用**,没有额外成本。
library;

export 'output_expression_diff.dart';

import 'dart:convert';

import 'package:flutter/foundation.dart';

/// ① 「意思到没到」:一句判断 + 漏掉/跑偏的点。
class ExpressionMeaning {
  /// 意思是否传达到(默认 true:没给负面证据时不冤枉用户)
  final bool passed;

  /// 一句人话判断("意思到了,但第二句的因果说反了")
  final String comment;

  /// 漏掉/跑偏的点(中文短句,可空)
  final List<String> omitted;

  const ExpressionMeaning({
    this.passed = true,
    this.comment = '',
    this.omitted = const <String>[],
  });

  bool get hasContent => comment.trim().isNotEmpty || omitted.isNotEmpty;

  bool get isEmpty => !hasContent;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'passed': passed,
        'comment': comment,
        'omitted': omitted,
      };

  /// 容错:接受 `{passed, comment, omitted}`、裸 bool、裸字符串(当 comment)。
  static ExpressionMeaning fromJson(Object? raw) {
    if (raw is bool) return ExpressionMeaning(passed: raw);
    if (raw is String) {
      return ExpressionMeaning(passed: true, comment: raw.trim());
    }
    if (raw is Map) {
      final comment = '${raw['comment'] ?? raw['judgement'] ?? raw['判断'] ?? ''}'
          .trim();
      final omitted = <String>[];
      final rawOmitted = raw['omitted'] ?? raw['omitted_points'] ?? raw['漏点'];
      if (rawOmitted is List) {
        for (final item in rawOmitted) {
          final text = '${item ?? ''}'.trim();
          if (text.isNotEmpty && text != 'null' && !omitted.contains(text)) {
            omitted.add(text);
          }
        }
      } else if (rawOmitted is String && rawOmitted.trim().isNotEmpty) {
        omitted.add(rawOmitted.trim());
      }
      return ExpressionMeaning(
        passed: _asPassed(raw['passed'] ?? raw['ok'] ?? raw['到没到']),
        comment: comment,
        omitted: omitted,
      );
    }
    return const ExpressionMeaning();
  }
}

/// ② 「哪里不自然」:一条具体问题(span 必须照抄作答,便于结果页定位)。
class ExpressionIssue {
  /// 原文片段(照抄;空串 = 模型没给 span,UI 只显示原因)
  final String span;

  /// 类型:语法 / 搭配 / 用词 / 时态 / 冠词 / 介词 / 主谓一致 / 中式表达 / 拼写 / 其他
  ///
  /// 这些词面会被 [OutputFeedback.canonicalTagFor] 归一进既有错误标签,
  /// 所以**不新造错误档案标签**,只借用模型能听懂的写法。
  final String kind;

  /// 为什么不自然(中文,一句话)
  final String why;

  /// 建议改法(英文片段;可空)
  final String fix;

  /// 值得进生词本的词/搭配(模型给了才有;见 [ExpressionFeedback.vocabCandidates])
  final String word;

  const ExpressionIssue({
    required this.span,
    required this.kind,
    required this.why,
    this.fix = '',
    this.word = '',
  });

  bool get isEmpty => span.trim().isEmpty && why.trim().isEmpty;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'span': span,
        'kind': kind,
        'why': why,
        'fix': fix,
        'word': word,
      };

  static ExpressionIssue? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final span = '${raw['span'] ?? raw['original'] ?? raw['原文'] ?? ''}'.trim();
    final kind = '${raw['kind'] ?? raw['type'] ?? raw['类型'] ?? '其他'}'.trim();
    final why = '${raw['why'] ?? raw['reason'] ?? raw['原因'] ?? ''}'.trim();
    if (span.isEmpty && why.isEmpty) return null;
    return ExpressionIssue(
      span: span,
      kind: kind.isEmpty ? '其他' : kind,
      why: why,
      fix: '${raw['fix'] ?? raw['suggestion'] ?? raw['建议'] ?? ''}'.trim(),
      word: '${raw['word'] ?? raw['term'] ?? ''}'.trim(),
    );
  }
}

/// ③ 「更好的说法」:原句 → 建议句(保留你的意思,不是标准答案)。
class ExpressionBetter {
  /// 你的原句(照抄;空串 = 整段改写)
  final String original;

  /// 更地道的说法
  final String suggestion;

  /// 一句为什么更好(可空)
  final String why;

  const ExpressionBetter({
    required this.original,
    required this.suggestion,
    this.why = '',
  });

  bool get isEmpty => suggestion.trim().isEmpty;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'original': original,
        'suggestion': suggestion,
        'why': why,
      };

  static ExpressionBetter? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final suggestion = '${raw['suggestion'] ?? raw['to'] ?? raw['better'] ??
        raw['建议'] ?? ''}'
        .trim();
    if (suggestion.isEmpty) return null;
    return ExpressionBetter(
      original:
          '${raw['original'] ?? raw['from'] ?? raw['原句'] ?? ''}'.trim(),
      suggestion: suggestion,
      why: '${raw['why'] ?? raw['reason'] ?? ''}'.trim(),
    );
  }
}

/// 一次提交的三段反馈:意思到没到 / 哪里不自然 / 更好的说法。
///
/// [rawText] 非空 = **降级模式**:模型没按 JSON 返回(或旧链路没这个字段),
/// 界面把原文当纯文本展示,而不是白屏或崩掉。
class ExpressionFeedback {
  final ExpressionMeaning meaning;
  final List<ExpressionIssue> natural;
  final List<ExpressionBetter> better;

  /// 降级:模型返回的原始文本(结构化解析失败时兜底)
  final String rawText;

  const ExpressionFeedback({
    this.meaning = const ExpressionMeaning(),
    this.natural = const <ExpressionIssue>[],
    this.better = const <ExpressionBetter>[],
    this.rawText = '',
  });

  /// 结构化解析失败时的纯文本兜底(绝不丢用户拿到的反馈)
  factory ExpressionFeedback.degraded(String text) =>
      ExpressionFeedback(rawText: text.trim());

  bool get isDegraded => rawText.trim().isNotEmpty;

  bool get hasStructure =>
      meaning.hasContent || natural.isNotEmpty || better.isNotEmpty;

  bool get isEmpty => isDegraded ? false : !hasStructure;

  /// 可加进生词本的词/搭配(去重;过短/纯数字/纯标点的不收)
  List<String> get vocabCandidates {
    final out = <String>[];
    final seen = <String>{};
    for (final issue in natural) {
      final word = issue.word.trim();
      if (word.isEmpty) continue;
      if (word.length < 2) continue;
      if (!RegExp(r'[A-Za-z]').hasMatch(word)) continue;
      if (!seen.add(word.toLowerCase())) continue;
      out.add(word);
    }
    return out;
  }

  /// 结论一句话(给"改一版"之前的入口摘要用;没有结构化内容返回空串)
  String get headline {
    if (isDegraded) return '这一版给到的是原始反馈';
    if (meaning.hasContent) {
      return meaning.passed ? '意思传达到了' : '意思还没有完全到';
    }
    if (natural.isNotEmpty) return '有 ${natural.length} 处可以更自然';
    if (better.isNotEmpty) return '有 ${better.length} 个更好的说法';
    return '';
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'meaning': meaning.toJson(),
        'natural': <Map<String, dynamic>>[
          for (final i in natural) i.toJson(),
        ],
        'better': <Map<String, dynamic>>[
          for (final b in better) b.toJson(),
        ],
        if (rawText.trim().isNotEmpty) 'raw': rawText,
      };

  static ExpressionFeedback fromJson(Object? raw) {
    if (raw is Map) {
      final meaning = ExpressionMeaning.fromJson(raw['meaning']);
      final natural = <ExpressionIssue>[];
      final rawNatural = raw['natural'] ?? raw['issues'] ?? raw['不自然'];
      if (rawNatural is List) {
        for (final item in rawNatural) {
          final parsed = ExpressionIssue.fromJson(item);
          if (parsed != null) natural.add(parsed);
          if (natural.length >= 6) break;
        }
      }
      final better = <ExpressionBetter>[];
      final rawBetter = raw['better'] ?? raw['rewrites'] ?? raw['更好的说法'];
      if (rawBetter is List) {
        for (final item in rawBetter) {
          final parsed = ExpressionBetter.fromJson(item);
          if (parsed != null) better.add(parsed);
          if (better.length >= 4) break;
        }
      }
      final rawText = '${raw['raw'] ?? raw['text'] ?? ''}'.trim();
      return ExpressionFeedback(
        meaning: meaning,
        natural: natural,
        better: better,
        rawText: rawText,
      );
    }
    return const ExpressionFeedback();
  }
}

/// 从模型返回的**整份评分 JSON**里取三段反馈(没有 `expression` 字段返回 null)。
///
/// 接受 Map / JSON 字符串;任何异常都返回 null —— 调用方回退旧 rubric 展示。
ExpressionFeedback? parseExpressionFeedback(Object? raw) {
  Object? source = raw;
  if (raw is String) {
    final text = raw.trim();
    if (text.isEmpty) return null;
    try {
      source = jsonDecode(text);
    } catch (_) {
      return null;
    }
  }
  if (source is! Map) return null;
  final node = source['expression'] ?? source['表达反馈'] ?? source['feedback'];
  if (node is! Map) {
    // 兼容"直接把三段反馈放在顶层"的模型(keys: meaning/natural/better)
    if (source.containsKey('meaning') ||
        source.containsKey('natural') ||
        source.containsKey('better')) {
      final parsed = ExpressionFeedback.fromJson(source);
      return parsed.isEmpty ? null : parsed;
    }
    return null;
  }
  final parsed = ExpressionFeedback.fromJson(node);
  return parsed.isEmpty ? null : parsed;
}

// ═══════════════════════════════════════════════════════════════════════
// 提示词(纯函数)
// ═══════════════════════════════════════════════════════════════════════

/// 追加到 [buildScoringPrompt] 尾部的「三段反馈」段落。
///
/// 为什么追加在评分提示词里:**只加字段、不加请求**。用户每提交一次仍然只有
/// 一次 AI 调用;三段反馈与维度分共用同一份 JSON。
String expressionPromptSection() => '''
【表达反馈(三段,和分数放在同一个 JSON 里)】
除了维度分,你还要用**人话**回答下面三件事。这是默认主反馈,分数只是可选的考试口径:
1. meaning(意思到没到):passed 给 true/false;comment 一句判断(必须提到作答里的具体内容);
   omitted 列出漏掉/跑偏的要点(中文短句,没有就给 []).
2. natural(哪里不自然):0~3 条。span 必须**照抄作答原文片段**;kind 从
   语法|搭配|用词|时态|冠词|介词|主谓一致|中式表达|拼写|其他 里选一个;
   why 用中文一句话说清"为什么不自然";fix 给可以直接替换的英文片段(没有就空串);
   word 填这里**最值得记住的一个英文词/搭配**(没有就空串)。
3. better(更好的说法):1~3 条。original 照抄你的原句(片段或整句);suggestion 是保留原意
   的地道说法(不是标准答案背诵);why 一句为什么更好。

【表达反馈纪律】
- 先讲"能不能用",再讲"分数":meaning/natural/better 比 dimension 分数优先;
- natural 不要凑数:只有 1 处问题就给 1 条,没有问题就给空数组(别硬找);
- 中文解释,英文示例;不要出现"整体不错/继续努力"这类套话;
- 考试 rubric 与日常表达冲突时:natural/better 服从"地道自然",维度分仍按 rubric 给。''';

/// 「改一版」再提交时的补充说明(让模型知道这是第二版,不需要额外调用)。
///
/// 只做**评这一版**:上一版原文已经由用户对照,不要求模型逐句 diff
/// (diff 由本地纯函数算,见 [diffTokens],零成本且不会因模型幻觉跑偏)。
String revisionNote({required String previousAnswer}) {
  final prev = previousAnswer.trim();
  if (prev.isEmpty) return '';
  final short = prev.length > 600 ? '${prev.substring(0, 600)}…' : prev;
  return '【这是修改后的第二版】用户在看过上一版反馈后改了一版。'
      '请只评这一版:先说这一版哪里变好了(写进 meaning.comment 的一句话里),'
      '再指出仍然不自然的点。上一版原文(仅供对照,不要逐句 diff):\n$short';
}

/// 解析"passed"的各种写法(模型有时给 "是"/"到了"/"true"/1)。
///
/// 放在解析这一侧（而不是 diff 那一侧）：它是 fromJson 的容错工具，
/// 和 [parseExpressionFeedback] 同生共死。
bool _asPassed(Object? raw) {
  if (raw is bool) return raw;
  if (raw is num) return raw != 0;
  if (raw is String) {
    final low = raw.trim().toLowerCase();
    if (low.isEmpty) return true;
    if (low == 'false' || low == 'no' || low == '0' || low == '没到' ||
        low == '未到' || low == '否' || low == '跑题') {
      return false;
    }
    if (low.contains('没') || low.contains('未') || low.contains('偏题') ||
        low.contains('跑题')) {
      return false;
    }
  }
  return true;
}
