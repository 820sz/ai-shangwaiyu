/// 「按方向找」的候选质量与正文清理（v2.40，纯函数，可单测）。
///
/// 背景：旧「按方向找」把泛英文词交给官方搜索，命中官网**栏目/频道页**
/// （`Nature News & Comment` + 站点简介 `# Latest science news…`），卡片又叠
/// snippet/搜索来源/覆盖率/权威度 —— 用户原话「文字全一塌糊涂」。
///
/// 新口径 = 只从**精选公开源 feed** 收**文章级**条目：
/// - 标题不是栏目名/站点名/导航/促销/订阅/招聘；不是站点简介（`Latest …`）；
/// - 链接是文章页（有 slug/id），不是首页/栏目根/标签/搜索/作者页；
/// - 标题清洗：去标签/实体/多余空白/站点后缀/`(arXiv:…)` 后缀；
/// - 正文清理 [stripLeadingBoilerplate]：删开头导航/元信息/重复标题/Published
///   残留/图片说明（截图里 `中文 / Home / CAE in Media / Detail` 那类）；
/// - 真题 [rejectExamCandidate]：只收**真题文章页**（标题/摘要/URL 含真题信号），
///   绝不拿栏目页/商品页/公告页凑数。
library;

import 'content_quality.dart';
import 'html_text.dart';

/// 是否含汉字（中文原题 / 译文判定用；也决定要不要送去翻译）。
bool hasCjk(String text) => RegExp(r'[\u4e00-\u9fff]').hasMatch(text);

/// 标题去重/归一 key：小写、去标点空白（只留字母数字与汉字）。
String titleDedupeKey(String title) => title
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9\u4e00-\u9fff]+'), '')
    .trim();

/// 栏目/导航单词（整标题等于其中之一 → 拒）。
const Set<String> _columnTitles = <String>{
  'home', 'news', 'science', 'business', 'culture', 'travel', 'health',
  'technology', 'tech', 'world', 'politics', 'economy', 'education', 'arts',
  'innovation', 'ideas', 'history', 'life kit', 'latest news',
  'news & comment', 'nature news & comment', 'nature news', 'top news',
  'featured', 'subscribe', 'newsletter', 'about us', 'contact', 'video',
  'videos', 'podcast', 'podcasts', 'listen', 'radio', 'more', 'archive',
  'menu', 'sections', 'topics', 'programs', 'shop', 'donate', 'support',
  'member', 'membership', 'sign in', 'log in', 'login', 'register', 'search',
  'next', 'previous', 'page', 'tag', 'tags', 'category', 'categories',
  'author', 'authors', 'all', 'latest', 'trending', 'popular', 'explore',
  'discover', 'watch', 'read', 'opinion', 'analysis', 'commentary',
  'features', 'multimedia', 'photos', 'interactive', 'special reports',
  'sponsored', 'advertisement', 'live', 'weather', 'traffic', 'sports',
  'entertainment', 'lifestyle', 'finance', 'markets', 'real estate', 'autos',
  'shopping', 'deals', 'coupons', 'promo codes', 'books', 'book',
  'magazine', 'subscribe now', 'sign up', 'learn more', 'read more',
  'view all', 'show more', 'load more', 'back to top', 'see all',
};

/// 站点/来源名的通用词（清标题后缀用：` - Site` / ` | Site`）。
const Set<String> _siteTokens = <String>{
  'npr', 'sciencedaily', 'science', 'daily', 'phys', 'org', 'physorg',
  'smithsonian', 'magazine', 'ars', 'technica', 'the', 'verge', 'wired',
  'fast', 'company', 'arxiv', 'project', 'gutenberg', 'nature', 'news',
  'comment', 'commentary', 'today', 'mag', 'online', 'com', 'www', 'http',
  'https', 'net', 'times', 'post', 'channel', 'sections',
};

/// 只认**品牌名**（判「标题只剩来源名/栏目名」用；不拿泛词 science/news 误杀
/// 正常短标题，如 "Science of Sleep"）。
const Set<String> _brandTokens = <String>{
  'npr', 'sciencedaily', 'smithsonian', 'arstechnica', 'theverge', 'wired',
  'fastcompany', 'arxiv', 'projectgutenberg', 'gutenberg', 'nature',
  'physorg', 'techxplore', 'fastco', 'phys', 'org',
};

/// 栏目/索引标题里的标志词。
const Set<String> _sectionWords = <String>{
  'news', 'comment', 'latest', 'home', 'page', 'index', 'archive', 'search',
  'results', 'category', 'categories', 'section', 'sections', 'topic',
  'topics', 'tag', 'tags', 'author', 'authors', 'channel', 'channels',
  'subscribe', 'newsletter', 'sign in', 'log in', 'register', 'menu',
  'about', 'contact', 'privacy', 'terms', 'sitemap', 'rss', 'feed',
  'video', 'videos', 'podcast', 'podcasts', 'programs', 'live', 'shop',
  'comments', 'magazine',
};

/// 促销/订阅/商品/招聘标题（feed 里的"优惠码/导购/订阅"不算阅读文章）。
final RegExp _promoTitle = RegExp(
  r"(?:\bpromo codes?\b|\bcoupons?\b|\b\d{1,2}% off\b|\bup to \d{1,2}% off\b|"
  r'\bdiscount codes?\b|\bdeal of the day\b|\bbest deals\b|\bgift guide\b|'
  r"\bgift ideas?\b|\bgifts? for\b|\bgifts?\b|\bi'?d buy\b|\bto buy\b|"
  r'\bbuy now\b|\bshop now\b|\badd to cart\b|\bnewsletter\b|\bsubscribe now\b|'
  r'\bclick here\b|\blimited time offer\b|\bpromo code\b|\bfor sale\b|'
  r'\bsave up to\b|\bblack friday\b|\bcyber monday\b|\bprime day\b)',
  caseSensitive: false,
);

/// 通用促销/导航垃圾标题（不含上面那些完整短语时兜底）。
final RegExp _promoSuffix = RegExp(
  r'(?:\s+[-–—|]\s+(?:deals?|coupons?|promo codes?|shopping)\s*$|'
  r'^\s*(?:deals?|coupons?|promo codes?)\s*[:：])',
  caseSensitive: false,
);

/// 站点简介/频道描述腔（截图 `# Latest science news, discoveries and analysis`）。
final RegExp _taglineLike = RegExp(
  r"^(?:latest|breaking|top|today'?s|daily|weekly)\s+.{0,40}\b(?:news|discoveries|analysis|stories|headlines|updates)\b",
  caseSensitive: false,
);

/// 站点后缀（标题尾部 ` - Site` / ` | Site` / ` — Site` 等）。
final RegExp _suffixSplit = RegExp(r'\s+[-–—|·]\s+|\s*\|\s*');

String _normWords(String text) => text
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9& ]+'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

String _alphaOnly(String text) =>
    text.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

/// 清洗 feed 标题（纯函数）：去标签/实体、压空白、去开头 `#`、去 `(arXiv:…)`
/// 后缀、去站点后缀（` - Site` / ` | Site`，只当尾部确实是站点名/来源名时）。
///
/// [sourceLabel] 如 `NPR` / `ScienceDaily` / `Phys.org`；[siteTokens] 额外站点词。
String cleanDirectionTitle(
  String raw, {
  String sourceLabel = '',
  List<String> siteTokens = const <String>[],
}) {
  var s = raw.trim();
  if (s.isEmpty) return '';
  // 去 HTML 标签 + 解实体（feed 偶尔把标题写成转义/带标签）
  s = s.replaceAll(RegExp(r'<[^>]*>'), ' ');
  try {
    s = HtmlText.decodeEntities(s);
  } catch (_) {
    // 解码失败就保留原串
  }
  s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  // 开头的 markdown 井号 / 引号
  s = s.replaceAll(RegExp(r'^[#>\s]+'), '').trim();
  // arXiv 标题尾部 ` (arXiv:2612.00001v1)` / ` [cs.CL]`
  s = s.replaceAll(
    RegExp(r'\s*\(arXiv:\s*[\d.]+(?:v\d+)?(?:\s*\[[^\]]+\])?\)\s*$',
        caseSensitive: false),
    '',
  );
  s = s.replaceAll(RegExp(r'^\[[a-z\-]+\.[A-Za-z]{2}\]\s*'), '');
  // 站点后缀：只剥掉"确实像站点名/来源名"的尾段，保留正文里的 ` - `（如
  // "AI - what it means" 这类真标题拆了就没了）。
  final parts = s.split(_suffixSplit);
  if (parts.length >= 2) {
    final tail = parts.last.trim();
    final tailKey = _alphaOnly(tail);
    final tokens = <String>{
      for (final t in _siteTokens) t,
      for (final t in sourceLabel.toLowerCase().split(RegExp(r'[^a-z0-9]+')))
        if (t.length >= 2) t,
      for (final t in siteTokens)
        for (final w in t.toLowerCase().split(RegExp(r'[^a-z0-9]+')))
          if (w.length >= 2) w,
    };
    final bool tailIsSite = tailKey.isNotEmpty &&
        tailKey.length <= 22 &&
        (tailKey == _alphaOnly(sourceLabel) ||
            tokens.contains(_alphaOnly(tail)) ||
            tail
                .split(RegExp(r'\s+'))
                .every((w) => w.isNotEmpty && tokens.contains(_alphaOnly(w))));
    if (tailIsSite) {
      final head = parts.sublist(0, parts.length - 1).join(' - ').trim();
      if (head.isNotEmpty) s = head;
    }
  }
  return s.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// 标题是否「只剩来源名 / 栏目词」（如 `NPR News`、`Nature News & Comment`）。
bool _isSourceOrColumnOnly(String title, String sourceLabel) {
  final norm = _normWords(title);
  if (norm.isEmpty) return true;
  if (_columnTitles.contains(norm)) return true;
  // 多词品牌名（The Verge / Ars Technica / Fast Company / Project Gutenberg）
  if (_brandTokens.contains(norm.replaceAll(' ', ''))) return true;
  // 去来源标签词 + 栏目词 + 站点词后，如果几乎不剩内容 → 拒
  final words = norm.split(' ').where((w) => w.isNotEmpty).toList();
  final sourceWords = <String>{
    for (final w in sourceLabel.toLowerCase().split(RegExp(r'[^a-z0-9]+')))
      if (w.length >= 2) w,
  };
  var remaining = 0;
  for (final w in words) {
    if (sourceWords.contains(w)) continue;
    if (_columnTitles.contains(w)) continue;
    if (_sectionWords.contains(w)) continue;
    if (_brandTokens.contains(w) || _brandTokens.contains(w.replaceAll(' ', ''))) {
      continue;
    }
    remaining += w.length;
  }
  return remaining < 8;
}

/// 标题级拒收：通过返回 null，否则返回**给用户/日志看的原因**（纯函数）。
String? rejectDirectionTitle(
  String title, {
  String sourceLabel = '',
  String kind = 'article',
  bool allowCjk = false,
}) {
  final t = title.trim();
  if (t.length < 8) return '标题太短，不像文章标题';
  if (t.contains('<') && t.contains('>')) return '标题像 HTML 残片';
  if (t.startsWith('#')) return '标题是站点简介/栏目描述片段';
  if (!allowCjk && !RegExp(r'[A-Za-z]{2,}').hasMatch(t)) {
    return '标题没有英文词（不是英文文章）';
  }
  if (allowCjk && !hasCjk(t) && !RegExp(r'[A-Za-z]{2,}').hasMatch(t)) {
    return '标题不可读';
  }
  final lower = t.toLowerCase();
  final norm = _normWords(t);
  if (_columnTitles.contains(norm)) return '标题是栏目/导航名';
  if (_taglineLike.hasMatch(lower)) return '标题像站点简介/栏目描述';
  if (_promoTitle.hasMatch(lower) || _promoSuffix.hasMatch(lower)) {
    return '标题像促销/订阅/导购内容';
  }
  // 中文标题（真题原题）不做英文「只剩来源名」判定：CJK 归一后会只剩数字。
  if (!hasCjk(t) && _isSourceOrColumnOnly(t, sourceLabel)) {
    return '标题只是来源名/栏目名';
  }
  // 标题里塞了网址/邮箱 → 导航/垃圾
  if (RegExp(r'https?://|\bwww\.|@[a-z0-9.-]+\.[a-z]{2,}', caseSensitive: false)
      .hasMatch(t)) {
    return '标题里是网址/邮箱';
  }
  return null;
}

/// URL 级拒收（纯函数）：只收**文章页**，拒首页/栏目根/标签/搜索/作者/订阅。
String? rejectDirectionUrl(
  String url, {
  String kind = 'article',
  bool isExam = false,
  /// 快照读侧复检传 false：仍拒首页/栏目根/标签/搜索/订阅等**确定不是文章**的
  /// 路径，但放宽 slug 长度（旧条目/短链接不只因 slug 短被误杀）。
  bool requireArticleSlug = true,
}) {
  final raw = url.trim();
  if (raw.isEmpty) return '没有链接';
  final uri = Uri.tryParse(raw);
  if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
    return '链接不是 http(s)';
  }
  if (uri.host.trim().isEmpty) return '链接没有域名';
  var path = uri.path;
  while (path.length > 1 && path.endsWith('/')) {
    path = path.substring(0, path.length - 1);
  }
  if (path.isEmpty || path == '/') return '链接是首页';
  final lowerPath = path.toLowerCase();
  if (lowerPath.endsWith('.xml') ||
      lowerPath.endsWith('.rss') ||
      lowerPath.endsWith('/feed') ||
      lowerPath.endsWith('/rss')) {
    return '链接是订阅源';
  }
  // 注意：`archive` 不作为「任意位置禁用词」——很多真实媒体文章 URL 形如
  // `theatlantic.com/ideas/archive/2026/12/slug/123456/`（archive 是栏目段而非
  // 归档列表页）。只有它**是最后一段**（/archive 或 /ideas/archive）才拒。
  const bannedSegments = <String>{
    'search', 'tag', 'tags', 'category', 'categories', 'author',
    'authors', 'subscribe', 'newsletter', 'sitemap', 'about', 'contact',
    'privacy', 'terms', 'login', 'signin', 'register', 'account', 'shop',
    'cart', 'checkout',
  };
  final segs = lowerPath
      .split('/')
      .where((s) => s.isNotEmpty)
      .toList();
  if (segs.isEmpty) return '链接是首页';
  final last = segs.last;
  for (final seg in segs) {
    if (bannedSegments.contains(seg)) return '链接是$seg页（不是文章）';
  }
  if (last == 'archive' || last == 'archives') return '链接是归档列表页';
  if (last == 'index.html' ||
      last == 'index.htm' ||
      last == 'default.aspx' ||
      last == 'index.php') {
    return '链接是栏目首页';
  }
  final lastStem = last.contains('.')
      ? last.substring(0, last.lastIndexOf('.'))
      : last;
  if (_columnTitles.contains(lastStem)) return '链接是栏目根';
  if (!requireArticleSlug) return null;
  // 书籍：Gutenberg /ebooks/<id>；论文：arxiv /abs/<id>；真题放宽到"有 slug/数字"
  if (kind == 'book') {
    if (RegExp(r'\d{2,}').hasMatch(last)) return null;
    return '书籍链接没有书号';
  }
  if (kind == 'paper' || isExam) {
    if (lastStem.length >= 6 || RegExp(r'\d{4,}').hasMatch(last)) return null;
    return '论文/真题链接没有文章标识';
  }
  if (lastStem.length >= 10 || RegExp(r'\d{4,}').hasMatch(last)) return null;
  return '链接太短/像栏目页（没有文章 slug）';
}

/// 候选级综合拒收：通过返回 null，否则返回原因（纯函数，可单测）。
String? rejectDirectionCandidate({
  required String title,
  required String url,
  String sourceLabel = '',
  String kind = 'article',
  bool allowCjk = false,
  bool isExam = false,
  String snippet = '',
}) {
  final titleReason = rejectDirectionTitle(
    title,
    sourceLabel: sourceLabel,
    kind: kind,
    allowCjk: allowCjk,
  );
  if (titleReason != null) return titleReason;
  final urlReason = rejectDirectionUrl(url, kind: kind, isExam: isExam);
  if (urlReason != null) return urlReason;
  if (!allowCjk && ContentQuality.looksLatinNonEnglish(title)) {
    return '标题不是英文';
  }
  if (ContentQuality.looksLikeAnnouncementPage(title: title, url: url)) {
    return '公告/报名/考试信息页';
  }
  if (kind != 'book' && ContentQuality.looksLikeBookOrProductPage(title)) {
    return '商品/课程介绍页';
  }
  if (isExam && !hasExamSignal(title: title, url: url, snippet: snippet)) {
    return '没有真题信号';
  }
  return null;
}

/// **快照读侧复检**（v2.41）：从 Hive 快照取出的条目，即使快照本身被手改/来自
/// 旧版本，也不能把「栏目页/站点简介/DeepSeek 搜索标签」当文章显示。
/// 通过返回 null；否则返回原因（纯函数，可单测）。
///
/// 只拦**确定的垃圾特征**：空标题/标题=链接、`DeepSeek 搜索` 内部来源标签、
/// 栏目名/站点名/tagline/促销/非英文标题（`exam` 真题中文除外）、首页/栏目根/
/// 标签/搜索/订阅 URL。不重新要求 slug 长度（见 [rejectDirectionUrl]）。
String? rejectDirectionSnapshotItem({
  required String title,
  required String url,
  String kind = 'article',
  String sourceLabel = '',
}) {
  final t = title.trim();
  final u = url.trim();
  if (t.isEmpty) return '快照条目没有标题';
  if (t == u) return '标题只是链接';
  if (sourceLabel.trim().startsWith('DeepSeek 搜索')) return '来源是旧搜索标签';
  final k = kind.trim().isEmpty ? 'article' : kind.trim();
  final bool allowCjk = k == 'exam';
  final titleReason = rejectDirectionTitle(
    t,
    sourceLabel: sourceLabel,
    kind: k,
    allowCjk: allowCjk,
  );
  if (titleReason != null) return titleReason;
  return rejectDirectionUrl(
    u,
    kind: k,
    isExam: allowCjk,
    requireArticleSlug: false,
  );
}

/// 是否像「文章级条目」（纯函数）。
bool isArticleLike({
  required String title,
  required String url,
  String sourceLabel = '',
  String kind = 'article',
  bool allowCjk = false,
}) =>
    rejectDirectionCandidate(
      title: title,
      url: url,
      sourceLabel: sourceLabel,
      kind: kind,
      allowCjk: allowCjk,
    ) ==
    null;

final RegExp _examSignal = RegExp(
  r'(?:真题|cet[-\s]?4|cet[-\s]?6|cet4|cet6|四级|六级|四六级|历年|试题|模拟题|'
  r'exam paper|past paper|exam papers|past papers|考研英语|雅思|托福|'
  r'ielts|toefl|专四|专八|tem-?4|tem-?8|阅读理解|reading comprehension)',
  caseSensitive: false,
);

/// 是否含「真题」信号（标题/摘要/URL 任一命中）。
bool hasExamSignal({
  required String title,
  String url = '',
  String snippet = '',
}) =>
    _examSignal.hasMatch(
      '$title ${snippet.length > 240 ? snippet.substring(0, 240) : snippet} $url',
    );

/// 真题候选专用拒收（纯函数）：必须像真题文章页，拒绝栏目/商品/公告。
String? rejectExamCandidate({
  required String title,
  required String url,
  String snippet = '',
  String sourceLabel = '',
  String kind = 'exam',
}) {
  final cleaned = cleanDirectionTitle(title, sourceLabel: sourceLabel);
  final reason = rejectDirectionCandidate(
    title: cleaned,
    url: url,
    sourceLabel: sourceLabel,
    kind: kind,
    allowCjk: true,
    isExam: true,
    snippet: snippet,
  );
  if (reason != null) return reason;
  // 像资料下载/网盘聚合页（SEO 列表页常带"免费下载/百度云/打包下载"）
  final lower = cleaned.toLowerCase();
  if (RegExp(r'download|免费下载|网盘|百度云|打包下载|pdf\s*下载',
          caseSensitive: false)
      .hasMatch(lower)) {
    return '像资料下载页/聚合页';
  }
  return null;
}
