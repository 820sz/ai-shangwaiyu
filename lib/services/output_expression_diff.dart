/// ReadFlow 输出反馈 v2 · 「改一版」对照（从 output_expression.dart 按功能拆出，见那边顶部说明）。
///
/// 为什么单独一个文件：单文件超过 20,000 字节会触发提交钩子拒绝（AGENTS.md §坑），
/// 这里只放**纯本地**的 diff/对照算法（不调模型、无 I/O），业务层仍 import 主文件即可
/// （主文件 export 了本文件，老调用点一行不用改）。
library;

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'output_expression.dart' show ExpressionFeedback;

/// 一段 diff 片段:[removed] 只在上一版有、[added] 只在这一版有,其余是共同部分。
class DiffSegment {
  final String text;
  final bool removed;
  final bool added;

  const DiffSegment(this.text, {this.removed = false, this.added = false});

  bool get isEqual => !removed && !added;

  bool get isBlank => text.trim().isEmpty;

  @override
  String toString() =>
      '${removed ? '-' : added ? '+' : '='}$text';
}

/// 上一版/这一版的句子对(按句号/问号/叹号切,按顺序配对)。
class SentencePair {
  /// 上一版这一句(空串 = 这一版新增的句子)
  final String before;

  /// 这一版这一句(空串 = 上一版有、这一版删掉的句子)
  final String after;

  const SentencePair({required this.before, required this.after});

  bool get isChanged => before.trim() != after.trim();

  /// 逐词 diff(供"原句↔新句"高亮)
  List<DiffSegment> get segments => diffTokens(before, after);
}

/// 一次「改一版」的完整对照:原句 ↔ 新句 + 一句话结论。
class RevisionDiff {
  final String before;
  final String after;

  /// 一句话:"这一版比上一版好在哪"(本地生成,不依赖模型)
  final String digest;

  const RevisionDiff({
    required this.before,
    required this.after,
    required this.digest,
  });

  /// 句对(按句切开配对;超过 4 对时只保留前 3 对 + 最后 1 对,避免长文刷屏)
  List<SentencePair> get pairs {
    final pairs = alignSentencePairs(before, after);
    if (pairs.length <= 4) return pairs;
    return <SentencePair>[...pairs.take(3), pairs.last];
  }

  bool get isUnchanged => before.trim() == after.trim();
}

/// 切成 token:Latin 词、CJK 单字、标点各自成 token,空白单独成 token。
///
/// 空白单独成 token 是为了**渲染能原样还原文本**(去掉空白再拼会丢空格/换行)。
List<String> diffTokenize(String text) {
  final out = <String>[];
  final re = RegExp(
    r"\s+|[A-Za-z0-9]+(?:['’][A-Za-z]+)*|[\u4e00-\u9fff]|[^\sA-Za-z0-9\u4e00-\u9fff]",
  );
  for (final match in re.allMatches(text)) {
    final token = match.group(0);
    if (token != null && token.isNotEmpty) out.add(token);
  }
  return out;
}

/// 词级 diff(最长公共子序列);token 数过多时退化成"整段删除 + 整段新增"。
///
/// 复杂度 O(n×m) 只在这里算一次、句长有限;超过 [maxTokens] 不硬算,
/// 避免长作文把 UI 卡住(宁可粗一点,也不让页面掉帧)。
List<DiffSegment> diffTokens(
  String before,
  String after, {
  int maxTokens = 320,
}) {
  final a = diffTokenize(before);
  final b = diffTokenize(after);
  if (a.isEmpty && b.isEmpty) return const <DiffSegment>[];
  if (a.isEmpty) return _coalesce(<DiffSegment>[DiffSegment(after, added: true)]);
  if (b.isEmpty) {
    return _coalesce(<DiffSegment>[DiffSegment(before, removed: true)]);
  }
  if (a.length > maxTokens || b.length > maxTokens || a.length * b.length > 160000) {
    return _coalesce(<DiffSegment>[
      DiffSegment(before, removed: true),
      DiffSegment(after, added: true),
    ]);
  }

  // LCS 长度表
  final dp = List<List<int>>.generate(
    a.length + 1,
    (_) => List<int>.filled(b.length + 1, 0),
  );
  for (var i = a.length - 1; i >= 0; i--) {
    for (var j = b.length - 1; j >= 0; j--) {
      dp[i][j] = _sameToken(a[i], b[j])
          ? dp[i + 1][j + 1] + 1
          : (dp[i + 1][j] >= dp[i][j + 1] ? dp[i + 1][j] : dp[i][j + 1]);
    }
  }

  final raw = <DiffSegment>[];
  var i = 0;
  var j = 0;
  while (i < a.length && j < b.length) {
    if (_sameToken(a[i], b[j])) {
      raw.add(DiffSegment(a[i]));
      i++;
      j++;
    } else if (dp[i + 1][j] >= dp[i][j + 1]) {
      raw.add(DiffSegment(a[i], removed: true));
      i++;
    } else {
      raw.add(DiffSegment(b[j], added: true));
      j++;
    }
  }
  while (i < a.length) {
    raw.add(DiffSegment(a[i], removed: true));
    i++;
  }
  while (j < b.length) {
    raw.add(DiffSegment(b[j], added: true));
    j++;
  }
  return _coalesce(raw);
}

/// 合并相邻同类型片段(逐 token 渲染会碎成几百个 TextSpan)。
List<DiffSegment> _coalesce(List<DiffSegment> segments) {
  final out = <DiffSegment>[];
  for (final seg in segments) {
    if (seg.text.isEmpty) continue;
    if (out.isNotEmpty) {
      final last = out.last;
      if (last.removed == seg.removed && last.added == seg.added) {
        out[out.length - 1] = DiffSegment(
          last.text + seg.text,
          removed: last.removed,
          added: last.added,
        );
        continue;
      }
    }
    out.add(seg);
  }
  return out;
}

/// 两个 token 是否"相同"(大小写不敏感:把 "The"→"the" 视为同一处改写)。
bool _sameToken(String a, String b) =>
    a == b || (a.toLowerCase() == b.toLowerCase() && a.trim().isNotEmpty);

/// 按句子配对(句号/问号/叹号/换行都算句边界);数量不同时多出来的一侧留空。
List<SentencePair> alignSentencePairs(String before, String after) {
  final a = _splitSentences(before);
  final b = _splitSentences(after);
  final count = a.length > b.length ? a.length : b.length;
  final out = <SentencePair>[];
  for (var i = 0; i < count; i++) {
    out.add(SentencePair(
      before: i < a.length ? a[i] : '',
      after: i < b.length ? b[i] : '',
    ));
  }
  if (out.isEmpty) {
    out.add(SentencePair(before: before, after: after));
  }
  return out;
}

List<String> _splitSentences(String text) {
  final out = <String>[];
  final buffer = StringBuffer();
  for (final ch in text.runes) {
    final c = String.fromCharCode(ch);
    buffer.write(c);
    if (c == '.' || c == '!' || c == '?' || c == '。' || c == '！' ||
        c == '？' || c == '\n') {
      final sentence = buffer.toString().trim();
      if (sentence.isNotEmpty) out.add(sentence);
      buffer.clear();
    }
  }
  final tail = buffer.toString().trim();
  if (tail.isNotEmpty) out.add(tail);
  if (out.isEmpty) out.add(text.trim());
  return out;
}

/// 「这一版比上一版好在哪」的一句话(纯本地推断,不增加 AI 调用)。
///
/// 优先级:修掉了几处不自然 → 还剩下什么 → 没有变化时给一个下一步动作。
String revisionDigest({
  required String before,
  required String after,
  int prevIssueCount = 0,
  int nextIssueCount = 0,
  double? prevScore,
  double? nextScore,
  List<String> fixedSpans = const <String>[],
}) {
  if (before.trim() == after.trim()) {
    return '这一版和上一版没有变化;可以先改一处再提交,对照才看得出来。';
  }
  final fixed = prevIssueCount - nextIssueCount;
  final scoreUp = prevScore != null &&
      nextScore != null &&
      nextScore - prevScore > 0.05;
  final scoreDown = prevScore != null &&
      nextScore != null &&
      prevScore - nextScore > 0.05;

  final sentences = <String>[];
  if (fixed > 0) {
    final who = fixedSpans.isEmpty ? '' : '（${fixedSpans.first}）';
    sentences.add('比上一版少了 $fixed 处不自然$who');
  } else if (fixed == 0 && prevIssueCount > 0) {
    sentences.add('不自然的处数和上一版一样($prevIssueCount 处),但换了一种说法');
  }
  if (fixed < 0) {
    sentences.add('比上一版多了 ${-fixed} 处可以再改的地方');
  }
  if (scoreUp) {
    sentences.add('评分从 ${_scoreText(prevScore)} 到 ${_scoreText(nextScore)}');
  } else if (scoreDown) {
    sentences.add('评分从 ${_scoreText(prevScore)} 到 ${_scoreText(nextScore)},这次改动偏险');
  }
  if (sentences.isEmpty) {
    final added = _shorten(after, 40);
    sentences.add('这一版的说法换成了「$added」,读起来更接近你本来想说的意思');
  }
  if (nextIssueCount > 0 && fixed >= 0) {
    sentences.add('还可以继续改 $nextIssueCount 处');
  }
  final text = sentences.join(';');
  return text.endsWith('。') ? text : '$text。';
}

String _scoreText(double value) =>
    value == value.roundToDouble() ? '${value.round()}' : value.toStringAsFixed(1);

String _shorten(String text, int max) {
  final flat = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (flat.length <= max) return flat;
  return '${flat.substring(0, max)}…';
}

/// 调试用:把三段反馈压成一行(日志/测试断言,不进 UI)。
@visibleForTesting
String describeExpression(ExpressionFeedback feedback) {
  if (feedback.isDegraded) return 'degraded(${feedback.rawText.length} chars)';
  return 'meaning(${feedback.meaning.passed ? 'passed' : 'missed'},'
      '${feedback.meaning.omitted.length} omitted) · '
      'natural(${feedback.natural.length}) · better(${feedback.better.length})';
}
