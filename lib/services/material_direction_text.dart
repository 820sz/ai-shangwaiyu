/// 「按方向找」的**正文清理**（v2.40，纯函数，可单测）。
///
/// 为什么单独一个文件：material_direction_quality.dart 负责候选标题/URL 过滤，
/// 这里只负责**打开文章时清正文开头残渣**（from feed 原文页常见：中文 / Home /
/// CAE in Media / Detail、重复标题、# Latest …、Published: …、图片说明）。
/// 拆开也守住「新文件 ≤20KB」纪律。
library;

import 'material_direction_quality.dart' show titleDedupeKey;

/// 开头的整行栏目/导航词（与候选过滤同一套口径的精简版）。
const Set<String> _navColumns = <String>{
  'home', 'news', 'science', 'business', 'culture', 'travel', 'health',
  'technology', 'tech', 'world', 'politics', 'economy', 'education', 'arts',
  'innovation', 'ideas', 'history', 'latest news', 'featured', 'subscribe',
  'newsletter', 'about us', 'contact', 'video', 'videos', 'podcast',
  'podcasts', 'listen', 'radio', 'more', 'archive', 'menu', 'sections',
  'topics', 'programs', 'shop', 'donate', 'support', 'member', 'membership',
  'sign in', 'log in', 'login', 'register', 'search', 'next', 'previous',
  'page', 'tag', 'tags', 'category', 'categories', 'author', 'authors', 'all',
  'latest', 'trending', 'popular', 'explore', 'discover', 'watch', 'read',
  'opinion', 'analysis', 'commentary', 'features', 'multimedia', 'photos',
  'interactive', 'special reports', 'sponsored', 'advertisement', 'live',
  'weather', 'traffic', 'sports', 'entertainment', 'lifestyle', 'finance',
  'markets', 'autos', 'shopping', 'deals', 'coupons', 'books', 'book',
  'magazine', 'subscribe now', 'sign up', 'learn more', 'read more',
  'view all', 'show more', 'load more', 'back to top', 'see all', 'detail',
  'details',
};

const Set<String> _navSections = <String>{
  'news', 'comment', 'latest', 'home', 'page', 'index', 'archive', 'search',
  'results', 'category', 'categories', 'section', 'sections', 'topic',
  'topics', 'tag', 'tags', 'author', 'authors', 'channel', 'channels',
  'subscribe', 'newsletter', 'sign in', 'log in', 'register', 'menu',
  'about', 'contact', 'privacy', 'terms', 'sitemap', 'rss', 'feed', 'video',
  'videos', 'podcast', 'podcasts', 'programs', 'live', 'shop', 'comments',
  'media', 'detail', 'details',
};

const Set<String> _navSite = <String>{
  'npr', 'sciencedaily', 'smithsonian', 'arstechnica', 'theverge', 'wired',
  'fastcompany', 'arxiv', 'gutenberg', 'nature', 'physorg', 'techxplore',
  'magazine', 'the', 'of', 'and', 'in', 'on', 'for', 'to',
};

String _normWords(String text) => text
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9& ]+'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();
// ═══════════════════════════════════════════════════════════════════════
// 正文清理：删开头导航/元信息/重复标题/Published 残留/图片说明
// ═══════════════════════════════════════════════════════════════════════

/// 开头导航/元信息短行最多连续删几行（超过就保留，别把短正文全删光）。
const int kMaxLeadingBoilerplateLines = 6;

final RegExp _dateOnlyLine = RegExp(
  r'^(?:\d{1,2}[\s/-]+(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?[\s,-]+\d{4}|'
  r'(?:mon|tue|wed|thu|fri|sat|sun)[a-z]*\.?,?\s+\d{1,2}\s+[a-z]{3,9}\s+\d{4}|'
  r'\d{4}[-/.]\d{1,2}[-/.]\d{1,2}(?:\s+\d{1,2}:\d{2}(?::\d{2})?)?)\s*$',
  caseSensitive: false,
);

final RegExp _metaLine = RegExp(
  r'^(?:published|updated|last updated|posted|date|filed|reading time|'
  r'min(?:ute)?s? read|by|author|written by|share|share this|share on|'
  r'share via|follow|follow us|advertisement|image|photo|picture|video|'
  r'credit|photo credit|image credit|image source|photo source|source|'
  r'caption|tags?|topics?|filed under|listen|watch|read more|related|'
  r'see also|recommended|sign up|subscribe)\b\s*[:：·\-–—]?',
  caseSensitive: false,
);

final RegExp _dropAnywhereLine = RegExp(
  r'^(?:published|updated|last updated|posted on|posted)\s*[:：]|'
  r'^(?:image|photo|picture|video)\s+(?:source|caption|credit|by)\b|'
  r'^(?:credit|photo credit|image credit|image source|photo source|'
  r'photo|image|picture)\s*[:：]|'
  r'^share\s+(?:this|on|via)\b|^follow\s+us\b|^advertisement$|'
  r'^skip to (?:main )?content\b|^accessibility links?\b',
  caseSensitive: false,
);

/// 正文清理（纯函数，可单测）：删开头连续导航/元信息/重复标题/日期/图片说明，
/// 删明显的 Published / 图片说明 / 分享行；**不误删正文首段**。
///
/// 规则（照 brief §2.3）：
/// - 只删开头连续 ≤ [kMaxLeadingBoilerplateLines] 行，且需满足：短行（<70 字符）
///   且无句末标点，或导航词，或重复标题，或日期/元信息/图片说明；
/// - 遇到第一行 ≥70 字符或带句末标点（`. ! ? 。 ！ ？`）即停 → 之后的短行都保留；
/// - 全文范围只删极明确的元信息行（`Published: …` / `Photo: …` / `Share on …`）。
String stripLeadingBoilerplate(String raw, {String title = ''}) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';
  final lines = trimmed
      .split(RegExp(r'\r?\n'))
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .toList();
  if (lines.isEmpty) return '';
  final titleKey = titleDedupeKey(title);
  final out = <String>[];
  var leading = true;
  var droppedLeading = 0;

  bool isRepeatedTitle(String line) {
    if (titleKey.length < 8) return false;
    final key = titleDedupeKey(line.replaceAll(RegExp(r'^#+\s*'), ''));
    if (key.isEmpty) return false;
    return key == titleKey ||
        (key.length >= 8 &&
            (key.contains(titleKey) || titleKey.contains(key)) &&
            (key.length - titleKey.length).abs() <= 12);
  }

  for (final line in lines) {
    final lower = line.toLowerCase();
    if (leading) {
      final word = _normWords(line.replaceAll(RegExp(r'[:：]+$'), ''));
      final bool hasSentencePunct = RegExp(r'[.!?。！？]$').hasMatch(line);
      final bool longLine = line.length >= 70;
      final bool meta = _metaLine.hasMatch(lower) ||
          _dateOnlyLine.hasMatch(line) ||
          isRepeatedTitle(line);
      final bool nav = _navColumns.contains(word) ||
          _navSections.contains(word) ||
          _isShortNavPhrase(line);
      final bool genericShort =
          line.length < 70 && !hasSentencePunct && !longLine;
      if (droppedLeading < kMaxLeadingBoilerplateLines &&
          (meta || nav || genericShort)) {
        droppedLeading++;
        continue;
      }
      if (!hasSentencePunct && !longLine && _isSoftBoilerplate(line)) {
        // 短行又是明显的导航/署名/栏目混合（如 "CAE in Media"、"中文"）
        if (droppedLeading < kMaxLeadingBoilerplateLines) {
          droppedLeading++;
          continue;
        }
      }
      leading = false;
    }
    if (_dropAnywhereLine.hasMatch(lower)) continue;
    out.add(line);
  }
  return out.join('\n\n').trim();
}

bool _isShortNavPhrase(String line) {
  final norm = _normWords(line);
  if (norm.isEmpty) return true;
  final words = norm.split(' ').where((w) => w.isNotEmpty).toList();
  if (words.every((w) => _navColumns.contains(w) || _navSections.contains(w) ||
      _navSite.contains(w))) {
    return true;
  }
  return false;
}

bool _isSoftBoilerplate(String line) {
  // 只含汉字/极短（如 "中文"、切词碎行）、或 "CAE in Media" 这类短栏目词
  if (RegExp(r'^[\u4e00-\u9fff]{1,6}$').hasMatch(line)) return true;
  final norm = _normWords(line);
  final words = norm.split(' ').where((w) => w.isNotEmpty).toList();
  if (words.length <= 4 &&
      words.every((w) =>
          _navColumns.contains(w) ||
          _navSections.contains(w) ||
          _navSite.contains(w) ||
          w.length <= 2)) {
    return true;
  }
  return false;
}
