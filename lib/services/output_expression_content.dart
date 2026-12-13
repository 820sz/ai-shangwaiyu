/// 输出反馈 · **内容模型与解析**（v2.37 从 output_expression.dart 拆出）。
///
/// 为什么拆：这个文件要同时被界面(渲染)与提示词侧引用，单文件已经接近 20KB 闸门。
/// 拆法：**content = 模型 + 容错解析**，**prompt = 提示词**，diff 在
/// `output_expression_diff.dart`，门面 `output_expression.dart` 只做 export。
///
/// 纪律（原样保留）：
/// - 解析全程容错：字段缺失/大小写/中文键/纯文本都能降级，绝不抛异常；
/// - **不新增 DB**：三段反馈随 ScoredOutput 的 `score_json` 一起存（TEXT，零迁移）。
library;

import 'dart:convert';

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

  /// 这条意见属于「词 / 语法 / 表达」哪一层（界面分组用）
  ExpressionLayer get resolvedLayer => ExpressionFeedback.layerOf(kind);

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

  /// 能不能照着改（有具体替换说法才算可执行）
  bool get isActionable => suggestion.trim().isNotEmpty;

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

/// 语言层面的三个分类（用户口径：**词、语法、表达**）。
///
/// 模型的 `kind` 是自由中文词，这里归一到三层，界面据此分组显示：
/// 「语言」这块必须能看出"是选词问题、语法问题，还是不地道"。
enum ExpressionLayer {
  word,
  grammar,
  expression;

  /// 界面上的两个字分组名
  String get label => switch (this) {
        ExpressionLayer.word => '词',
        ExpressionLayer.grammar => '语法',
        ExpressionLayer.expression => '表达',
      };
}

/// 内容层面的一条具体意见（漏了什么 / 结构怎么调）。
///
/// [span] = 引用的原句片段（空 = 针对整篇）；[why] = 为什么是问题；
/// [fix] = 怎么改（**没有 fix 的意见不可执行**，界面会明确标出来）。
class ExpressionPoint {
  const ExpressionPoint({this.span = '', this.why = '', this.fix = ''});

  final String span;
  final String why;
  final String fix;

  bool get isActionable => fix.trim().isNotEmpty;

  static ExpressionPoint? fromJson(Object? raw) {
    if (raw is String) {
      final s = raw.trim();
      return s.isEmpty ? null : ExpressionPoint(why: s);
    }
    if (raw is! Map) return null;
    final span = '${raw['span'] ?? raw['quote'] ?? raw['原句'] ?? ''}'.trim();
    final why = '${raw['why'] ?? raw['reason'] ?? raw['问题'] ?? ''}'.trim();
    final fix = '${raw['fix'] ?? raw['suggestion'] ?? raw['建议'] ?? ''}'.trim();
    if (span.isEmpty && why.isEmpty && fix.isEmpty) return null;
    return ExpressionPoint(span: span, why: why, fix: fix);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        if (span.isNotEmpty) 'span': span,
        if (why.isNotEmpty) 'why': why,
        if (fix.isNotEmpty) 'fix': fix,
      };
}

/// ① **内容**：说了什么（意思到没到 / 漏了什么 / 结构顺序）。
///
/// 为什么要单独一个块：用户说的是"意见分两个方面——1 内容本身、2 语言层面"，
/// 以前只有语言（哪里不自然），内容层面整块缺失，所以显得"随便给一句"。
class ExpressionContent {
  const ExpressionContent({
    this.passed = true,
    this.verdict = '',
    this.evidence = '',
    this.praise = '',
    this.omissions = const <ExpressionPoint>[],
    this.structure = const <ExpressionPoint>[],
  });

  /// 意思有没有传达到
  final bool passed;

  /// 一句话判断（必须提到作答里的具体内容）
  final String verdict;

  /// 判断依据
  final String evidence;

  /// 这块没问题时给一句**具体**肯定（不写"不错"这种空话）
  final String praise;

  /// 漏掉/跑偏的信息
  final List<ExpressionPoint> omissions;

  /// 结构/顺序问题
  final List<ExpressionPoint> structure;

  bool get provided =>
      verdict.trim().isNotEmpty ||
      evidence.trim().isNotEmpty ||
      praise.trim().isNotEmpty ||
      omissions.isNotEmpty ||
      structure.isNotEmpty;

  bool get hasActionable =>
      omissions.any((ExpressionPoint p) => p.isActionable) ||
      structure.any((ExpressionPoint p) => p.isActionable);

  int get actionableCount => <ExpressionPoint>[...omissions, ...structure]
      .where((ExpressionPoint p) => p.isActionable)
      .length;

  static ExpressionContent fromJson(Object? raw) {
    if (raw is! Map) return const ExpressionContent();
    List<ExpressionPoint> points(Object? list) {
      final out = <ExpressionPoint>[];
      if (list is List) {
        for (final item in list) {
          final p = ExpressionPoint.fromJson(item);
          if (p != null) out.add(p);
        }
      } else if (list != null) {
        final p = ExpressionPoint.fromJson(list);
        if (p != null) out.add(p);
      }
      return out;
    }

    final passedRaw = raw['passed'] ?? raw['ok'];
    return ExpressionContent(
      passed: passedRaw is bool
          ? passedRaw
          : !'${passedRaw ?? ''}'.contains(RegExp('没|未|跑题|偏题|false')),
      verdict: '${raw['verdict'] ?? raw['comment'] ?? raw['判断'] ?? ''}'.trim(),
      evidence:
          '${raw['evidence'] ?? raw['basis'] ?? raw['依据'] ?? ''}'.trim(),
      praise: '${raw['praise'] ?? raw['肯定'] ?? ''}'.trim(),
      omissions:
          points(raw['omissions'] ?? raw['missing'] ?? raw['漏掉的']),
      structure:
          points(raw['structure'] ?? raw['结构'] ?? raw['order']),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'passed': passed,
        if (verdict.isNotEmpty) 'verdict': verdict,
        if (evidence.isNotEmpty) 'evidence': evidence,
        if (praise.isNotEmpty) 'praise': praise,
        if (omissions.isNotEmpty)
          'omissions': <Map<String, dynamic>>[
            for (final p in omissions) p.toJson(),
          ],
        if (structure.isNotEmpty)
          'structure': <Map<String, dynamic>>[
            for (final p in structure) p.toJson(),
          ],
      };
}

/// 一次提交的三段反馈:意思到没到 / 哪里不自然 / 更好的说法。
///
/// [rawText] 非空 = **降级模式**:模型没按 JSON 返回(或旧链路没这个字段),
/// 界面把原文当纯文本展示,而不是白屏或崩掉。
class ExpressionFeedback {
  final ExpressionMeaning meaning;
  final List<ExpressionIssue> natural;
  final List<ExpressionBetter> better;

  /// ① 内容块（v2.37）：说了什么、漏了什么、结构怎么调
  final ExpressionContent content;

  /// 被丢掉的不合格意见条数（只说了"哪里不对"、没给具体改法）
  final int rejected;

  /// 降级:模型返回的原始文本(结构化解析失败时兜底)
  final String rawText;

  const ExpressionFeedback({
    this.meaning = const ExpressionMeaning(),
    this.natural = const <ExpressionIssue>[],
    this.better = const <ExpressionBetter>[],
    this.content = const ExpressionContent(),
    this.rejected = 0,
    this.rawText = '',
    // 旧链路（写译批改/四阶练习）自己知道"内容判断"和"语言问题"分别有没有给到，
    // 允许显式覆盖；新链路不传就按解析出来的算。
    bool? contentProvided,
    bool? languageProvided,
  })  : _contentOverride = contentProvided,
        _languageOverride = languageProvided;

  final bool? _contentOverride;
  final bool? _languageOverride;

  /// 内容块这次到底给没给到（界面要**明说**没给到，不假装完整）
  bool get contentProvided => _contentOverride ?? content.provided;

  /// 语言块给没给到（有具体问题或至少一条更好的说法）
  bool get languageProvided =>
      _languageOverride ?? (natural.isNotEmpty || better.isNotEmpty);

  /// 有没有一条**可执行**的意见（能给出改法的）
  bool get hasActionable =>
      content.hasActionable ||
      natural.any((ExpressionIssue i) => i.fix.trim().isNotEmpty) ||
      better.isNotEmpty;

  /// 语言层面按词 / 语法 / 表达分组（用户口径：词、语法、表达）
  List<ExpressionIssue> _issuesOf(ExpressionLayer layer) =>
      natural.where((ExpressionIssue i) => layerOf(i.kind) == layer).toList();

  List<ExpressionIssue> get wordIssues => _issuesOf(ExpressionLayer.word);
  List<ExpressionIssue> get grammarIssues =>
      _issuesOf(ExpressionLayer.grammar);
  List<ExpressionIssue> get expressionIssues =>
      _issuesOf(ExpressionLayer.expression);

  /// 自由中文 kind → 三层之一（纯函数，可单测）
  static ExpressionLayer layerOf(String kind) {
    final k = kind.trim();
    if (k.isEmpty) return ExpressionLayer.expression;
    const grammar = <String>[
      '语法', '时态', '语态', '冠词', '介词', '主谓', '单复数', '拼写', '标点',
      '句法', '从句', '语序',
    ];
    const word = <String>['用词', '搭配', '词汇', '词', '选词', '拼写错误'];
    if (grammar.any(k.contains)) return ExpressionLayer.grammar;
    if (word.any(k.contains)) return ExpressionLayer.word;
    return ExpressionLayer.expression;
  }

  /// 结构化解析失败时的纯文本兜底(绝不丢用户拿到的反馈)
  factory ExpressionFeedback.degraded(String text) =>
      ExpressionFeedback(rawText: text.trim());

  bool get isDegraded => rawText.trim().isNotEmpty;

  bool get hasStructure =>
      meaning.hasContent ||
      content.provided ||
      natural.isNotEmpty ||
      better.isNotEmpty;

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
        'content': content.toJson(),
        'natural': <Map<String, dynamic>>[
          for (final i in natural) i.toJson(),
        ],
        'better': <Map<String, dynamic>>[
          for (final b in better) b.toJson(),
        ],
        if (rejected > 0) 'rejected': rejected,
        if (rawText.trim().isNotEmpty) 'raw': rawText,
      };

  static ExpressionFeedback fromJson(Object? raw) {
    if (raw is Map) {
      final meaning = ExpressionMeaning.fromJson(raw['meaning']);
      // ① 内容块（v2.37）：说人话不等于少给信息，这块不能缺
      final content = ExpressionContent.fromJson(
        raw['content'] ?? raw['内容'] ?? raw['what'],
      );
      final natural = <ExpressionIssue>[];
      int rejected = 0;
      final rawNatural = raw['natural'] ?? raw['issues'] ?? raw['不自然'];
      if (rawNatural is List) {
        for (final item in rawNatural) {
          final parsed = ExpressionIssue.fromJson(item);
          // 只说了"哪里不对"、没给改法 → 算不合格，界面明说丢了几条
          if (parsed == null || parsed.fix.trim().isEmpty) {
            rejected++;
          }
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
        content: content,
        natural: natural,
        better: better,
        rejected: rejected,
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
