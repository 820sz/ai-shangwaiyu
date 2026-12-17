/// 材料正文质检（v2.41）。
///
/// 用户真机遇到「NASA+ Highlights / Multimedia / 5 min read / article / 7 days ago」
/// 这类的栏目页、目录页被当成文章读：满屏短标题、没有真正正文段。旧
/// `ContentQuality.looksLikeNavListing` 只看「≤12 字符的行 + 15 行」，抓不住这些
/// 更长的标题/导航残渣。
///
/// 这里做阅读器加载时的统一体检：
/// 1. 结构统计（独立、确定、可测）：正文段/标题式短段/连续标题跑/导航行/重复行；
///    明显是栏目/目录/空页 → 拦截（不进入正文）。
/// 2. 边界内容且用户配了文本 Key → 可选一次 AI 判定（短提示、超时降级），
///    不让模型参与正常文章的首屏。
///
/// 原则：**宁可对一个模棱两可的文本放行，也不误杀正常文章**；只有信号明显
/// 才拦截。拦截原因必须给用户看，且由 UI 提供「重新抓正文 / 打开原文」出口。
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

/// 质检结论。
@immutable
class MaterialContentFinding {
  const MaterialContentFinding({
    required this.isArticle,
    this.kind = 'article',
    this.reason = '',
    this.suspicious = false,
    this.byAi = false,
    this.metrics,
  });

  /// true = 可以当正文读（[suspicious] 仅表示确定性分数偏低、AI 还没判）。
  final bool isArticle;

  /// article / listing / navigation / empty / ai。
  final String kind;

  /// 给用户看的一句原因（isArticle=false 时非空）。
  final String reason;

  /// 结构上可疑（若配置了 Key，UI 可再问一次 AI）。
  final bool suspicious;

  /// 是否为 AI 判定结果（诊断/测试）。
  final bool byAi;

  final MaterialContentMetrics? metrics;

  static const MaterialContentFinding ok =
      MaterialContentFinding(isArticle: true, kind: 'article');

  MaterialContentFinding copyWith({bool? suspicious, bool? byAi}) =>
      MaterialContentFinding(
        isArticle: isArticle,
        kind: kind,
        reason: reason,
        suspicious: suspicious ?? this.suspicious,
        byAi: byAi ?? this.byAi,
        metrics: metrics,
      );
}

/// 可复现的结构指标（测试/诊断用，不显示给用户）。
@immutable
class MaterialContentMetrics {
  const MaterialContentMetrics({
    required this.totalChars,
    required this.totalWords,
    required this.paragraphs,
    required this.proseParagraphs,
    required this.proseWords,
    required this.shortParagraphs,
    required this.headingRun,
    required this.navHits,
    required this.maxRepeated,
  });

  final int totalChars;
  final int totalWords;
  final int paragraphs;
  final int proseParagraphs;
  final int proseWords;
  final int shortParagraphs;

  /// 最长连续「标题式/导航式」段的长度。
  final int headingRun;

  /// 命中导航/栏目行正则的段数。
  final int navHits;

  /// 同一段重复出现的最大次数。
  final int maxRepeated;

  double get proseRatio => paragraphs == 0 ? 0 : proseParagraphs / paragraphs;
  double get shortRatio => paragraphs == 0 ? 0 : shortParagraphs / paragraphs;
}

/// 让调用方（或测试）注入 AI 补全；返回模型原始文本（可带 ```json 围栏）。
typedef MaterialContentAiComplete = Future<String?> Function({
  required String system,
  required String user,
});

/// 结构/导航质检纯函数。永不抛异常。
class MaterialContentReview {
  MaterialContentReview._();

  /// 模型输入最多带这么多字符（够判断页型，又不把 token 烧在整本书上）。
  static const int aiExcerptChars = 6000;

  /// 对一组正文分块做同步体检。
  static MaterialContentFinding evaluateChunks(
    List<Map<String, Object?>> chunks, {
    String title = '',
  }) {
    final String text = chunks
        .map((Map<String, Object?> c) => '${c['text'] ?? ''}')
        .where((String s) => s.trim().isNotEmpty)
        .join('\n\n');
    return evaluate(text, title: title);
  }

  /// 对拼接后的正文做同步体检。
  static MaterialContentFinding evaluate(String text, {String title = ''}) {
    try {
      final String raw = _normalize(text);
      if (raw.trim().isEmpty) {
        return const MaterialContentFinding(
          isArticle: false,
          kind: 'empty',
          reason: '这篇没有抓到正文',
        );
      }
      // 主要按空行分段；网页抽取偶尔只有单换行 → 段落不足时退化为按行。
      final List<String> blankParas = raw
          .split(RegExp(r'\n[ \t]*\n'))
          .map((String p) => p.trim())
          .where((String p) => p.isNotEmpty)
          .toList();
      final List<String> lines = raw
          .split('\n')
          .map((String l) => l.trim())
          .where((String l) => l.isNotEmpty)
          .toList();
      final List<String> paras;
      if (blankParas.length >= 2) {
        paras = blankParas;
      } else if (lines.length >= 3) {
        paras = lines;
      } else {
        paras = blankParas.isEmpty ? lines : blankParas;
      }
      final int totalChars = raw.replaceAll(RegExp(r'\s'), '').length;
      int totalWords = 0;
      int proseParagraphs = 0;
      int proseWords = 0;
      int shortParagraphs = 0;
      int navHits = 0;
      int headingRun = 0;
      int run = 0;
      final Map<String, int> repeats = <String, int>{};
      for (final String p in paras) {
        final int w = countWords(p);
        totalWords += w;
        final bool nav = isNavLikeLine(p);
        final bool prose = isProseParagraph(p, w);
        if (nav) navHits++;
        if (prose) {
          proseParagraphs++;
          proseWords += w;
        } else if (w <= 14) {
          shortParagraphs++;
        }
        if (prose) {
          run = 0;
        } else if (nav || w <= 14) {
          run++;
          if (run > headingRun) headingRun = run;
        } else {
          run = 0;
        }
        final String key = _repeatKey(p);
        if (key.isNotEmpty) repeats[key] = (repeats[key] ?? 0) + 1;
      }
      int maxRepeated = 0;
      for (final int c in repeats.values) {
        if (c > maxRepeated) maxRepeated = c;
      }
      final MaterialContentMetrics m = MaterialContentMetrics(
        totalChars: totalChars,
        totalWords: totalWords,
        paragraphs: paras.length,
        proseParagraphs: proseParagraphs,
        proseWords: proseWords,
        shortParagraphs: shortParagraphs,
        headingRun: headingRun,
        navHits: navHits,
        maxRepeated: maxRepeated,
      );
      return _verdict(m);
    } catch (e) {
      // 质检本身绝不能挡住阅读：解析异常按「正常」放行（旧链路照旧读）。
      debugPrint('ReadFlow 材料质检失败，按放行处理: $e');
      return MaterialContentFinding.ok;
    }
  }

  static MaterialContentFinding _verdict(MaterialContentMetrics m) {
    const String listingReason = '抓到的内容像是栏目或目录页，不是文章正文';
    final double navRatio = m.paragraphs == 0 ? 0 : m.navHits / m.paragraphs;

    bool blocked = false;
    String kind = 'article';
    String reason = '';

    if (m.totalWords == 0 && m.totalChars > 0) {
      blocked = true;
      kind = 'empty';
      reason = '这篇没有可读的正文';
    } else if (m.paragraphs >= 5 &&
        m.proseParagraphs == 0 &&
        m.totalWords >= 25) {
      blocked = true;
      kind = 'listing';
      reason = listingReason;
    } else if (m.headingRun >= 6 && m.proseParagraphs <= 1) {
      blocked = true;
      kind = 'listing';
      reason = listingReason;
    } else if (m.navHits >= 3 &&
        navRatio >= 0.2 &&
        m.proseParagraphs <= 2) {
      blocked = true;
      kind = 'navigation';
      reason = listingReason;
    } else if (m.maxRepeated >= 3 && m.proseParagraphs <= 1) {
      blocked = true;
      kind = 'listing';
      reason = listingReason;
    } else if (m.paragraphs >= 8 &&
        m.shortRatio >= 0.8 &&
        m.proseParagraphs <= 1) {
      blocked = true;
      kind = 'listing';
      reason = listingReason;
    } else if (m.paragraphs >= 6 &&
        m.totalWords >= 60 &&
        m.proseParagraphs <= 1 &&
        m.headingRun >= 4) {
      blocked = true;
      kind = 'listing';
      reason = listingReason;
    }

    if (blocked) {
      return MaterialContentFinding(
        isArticle: false,
        kind: kind,
        reason: reason,
        metrics: m,
      );
    }

    final bool suspicious = m.paragraphs >= 5 &&
        (m.proseRatio < 0.35 ||
            m.navHits >= 2 ||
            m.headingRun >= 4 ||
            m.shortRatio >= 0.6);
    return MaterialContentFinding(
      isArticle: true,
      kind: 'article',
      suspicious: suspicious,
      metrics: m,
    );
  }

  /// 可选 AI 复核：只应在 [evaluate] 说 `suspicious == true` 且用户配了 Key 时调。
  /// 返回 null 表示没判出来/失败/超时 → 调用方保留确定性结论。
  static Future<MaterialContentFinding?> askAi({
    required String title,
    required String text,
    required MaterialContentAiComplete complete,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    final String excerpt = excerptForAi(text);
    if (excerpt.trim().isEmpty) return null;
    const String system = '你是网页正文质检员。判断抓取到的文字是不是一篇可以直接阅读的'
        '文章正文（有连续的论述/叙事/说明），还是栏目页、目录页、导航、商品页、'
        '付费墙或空壳。标题党式标题、几张卡片标题、时间/阅读时长列表都不算文章。'
        '只输出 JSON：{"is_article": true 或 false, "kind": "article|listing|'
        'navigation|paywall|other", "reason": "不超过20字的中文原因"}。不要输出其它。';
    final String user = '标题：${title.trim().isEmpty ? '(无)' : title.trim()}\n\n'
        '抓取文字（可能被截断）：\n$excerpt';
    try {
      final String? raw = await complete(system: system, user: user).timeout(timeout);
      final bool? isArticle = parseAiIsArticle(raw);
      if (isArticle == null) return null;
      if (isArticle) {
        return const MaterialContentFinding(
          isArticle: true,
          kind: 'article',
          byAi: true,
        );
      }
      return const MaterialContentFinding(
        isArticle: false,
        kind: 'ai',
        reason: '这篇看起来不是文章正文',
        byAi: true,
      );
    } catch (e) {
      debugPrint('ReadFlow 材料质检 AI 复核失败（保留结构结论）: $e');
      return null;
    }
  }

  /// 解析 AI 返回里的 `is_article`；解析不出返回 null（不抛）。
  static bool? parseAiIsArticle(String? raw) {
    final String s = (raw ?? '').trim();
    if (s.isEmpty) return null;
    try {
      final Map<String, Object?> map = _jsonMapFrom(s);
      final Object? v = map['is_article'] ?? map['isArticle'];
      if (v is bool) return v;
      if (v is num) return v != 0;
      if (v is String) {
        final String t = v.trim().toLowerCase();
        if (t == 'true' || t == 'yes' || t == '1') return true;
        if (t == 'false' || t == 'no' || t == '0') return false;
      }
    } catch (_) {}
    return null;
  }

  /// 给 AI 的摘录：头 2/3 + 尾 1/3（目录/导航常常在开头，重复卡片也可能在后段）。
  static String excerptForAi(String text) {
    final String t = _normalize(text).trim();
    if (t.length <= aiExcerptChars) return t;
    final int head = (aiExcerptChars * 2 / 3).round();
    final int tail = aiExcerptChars - head - 12;
    return '${t.substring(0, head)}\n\n…（中间省略）…\n\n'
        '${t.substring(t.length - tail)}';
  }

  static String _normalize(String text) => text
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll('\u00a0', ' ')
      .replaceAll('\u200b', '')
      .replaceAll(RegExp(r'[ \t]+'), ' ');

  static Map<String, Object?> _jsonMapFrom(String raw) {
    String s = raw.trim();
    final RegExp fence = RegExp(r'```(?:json)?\s*([\s\S]*?)```', caseSensitive: false);
    final RegExpMatch? m = fence.firstMatch(s);
    if (m != null) s = (m.group(1) ?? '').trim();
    final int start = s.indexOf('{');
    final int end = s.lastIndexOf('}');
    if (start < 0 || end <= start) return const <String, Object?>{};
    final Object? decoded = jsonDecode(s.substring(start, end + 1));
    if (decoded is Map) {
      return decoded.map((Object? k, Object? v) => MapEntry('$k', v));
    }
    return const <String, Object?>{};
  }

  static String _repeatKey(String p) {
    final String k = p
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\u4e00-\u9fff]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return k.length <= 80 ? k : k.substring(0, 80);
  }

  /// 英文单词数；中文按字符块近似（1 个 CJK 字符约 1 词的信息量）。
  static int countWords(String text) {
    final int latin =
        RegExp(r"[A-Za-z]+(?:['’][A-Za-z]+)?").allMatches(text).length;
    final int cjk = RegExp(r'[\u4e00-\u9fff]').allMatches(text).length;
    return latin + cjk;
  }

  static final RegExp _navRe = RegExp(
    r'^\s*[\-–—•·|]?\s*(?:multimedia|nasa\+|highlights?|articles?|videos?|images?|'
    r'podcasts?|audio|news|menu|search|share|home|topics?|series|follow|subscribe|'
    r'newsletter|skip to content|read more|show more|more|next|previous|back|close|'
    r'login|sign in|sign up|download|listen|watch|explore|about us|contact us|'
    r'privacy policy|terms of use|cookie settings|advertisement|'
    r'\d+\s*min(?:ute)?s?\s*read|\d+\s*(?:hour|day|week|month|year)s?\s+ago|'
    r'(?:\d+\s*)?(?:minutes?|mins?)\s*(?:read|ago)?|read(?:ing)?\s+time.{0,12})'
    r'\s*[.!|·]?\s*$',
    caseSensitive: false,
  );

  static bool isNavLikeLine(String paragraph) {
    final String p = paragraph.trim();
    if (p.isEmpty || p.length > 64) return false;
    if (_navRe.hasMatch(p)) return true;
    // "NASA+ Highlights" 这类短栏目串也按导航看（不超过 3 个词、无句末标点）。
    if (p.length <= 28 &&
        !RegExp(r'[.!?。！？]').hasMatch(p) &&
        RegExp(r'^(NASA\+|Multimedia|Highlights|Most Read|Top Stories|Latest News)',
                caseSensitive: false)
            .hasMatch(p)) {
      return true;
    }
    return false;
  }

  static bool isProseParagraph(String p, int words) {
    final String t = p.trim();
    if (t.isEmpty) return false;
    final bool hasTerminal = RegExp(r'[.!?。！？]["\u201d\u2019)\]]?\s*$').hasMatch(t);
    // 足够长且像正常句子（有句末标点，或很长的一段叙述）。
    if (words >= 28 && hasTerminal) return true;
    if (words >= 40) return true;
    if (words >= 16 && hasTerminal) {
      // 排除全大写标题/表格行；正常句子通常有至少 2 个句读或小写词。
      final int lower = RegExp(r'[a-z]').allMatches(t).length;
      return lower >= 12;
    }
    return false;
  }
}
