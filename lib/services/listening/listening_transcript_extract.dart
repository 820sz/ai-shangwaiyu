/// 听力录音稿：从单集页找文稿入口 + 从文稿页（HTML / 官方 fetch 的 Markdown）
/// 抽句子（v2.40，纯函数、不联网、不抛）。
///
/// 已核实的来源事实（BRIEF v2.40 §0，别重查）：
/// - NPR 单集页含 `has-transcript` 与 `https://www.npr.org/transcripts/<storyId>`
///   链接；近期约六成 Life Kit 有文稿，旧重播集没有；
/// - NPR 文稿页结构：正文 `div.transcript.storytext`，标题 `h1.transcript`；
///   段落含说话人 `NAME, ROLE:`；**没有时间戳**（时间轴在 parse 层按权重估算）；
/// - 本机直连 `npr.org/transcripts/...` 被 Akamai 403 → 抓取在服务层回退官方
///   `DeepSeekSearchClient.fetch`（服务端抓，返回 Markdown）；
/// - 其它预置源（BBC/VOA/TED）本机不可达：结构尽力支持（有 transcript 区块 /
///   标题 / 明显文稿页时取正文），校验不达标就如实当"无文稿"，不硬凑。
///
/// 合法性：只读公开发布的节目页/公开文稿；保留出处 URL；不绕过付费墙/登录墙；
/// 只用于个人学习，不二次分发。
library;

import '../html_text.dart';
import 'listening_transcript_parse.dart';

/// 从单集页（HTML 或 Markdown）找文稿页 URL（没有 → null）。
///
/// 优先级：`/transcripts/<数字>`（NPR 实测形态）→ 其它 href 含 `transcript` 的
/// http(s) 链接；相对地址按 [pageUrl] 解析；排除导航锚点/非 http/图片/feed。
String? transcriptUrlFromPage(
  String body, {
  required String pageUrl,
  bool markdown = false,
}) {
  if (body.trim().isEmpty) return null;
  final List<String> primary = <String>[];
  final List<String> secondary = <String>[];
  final Set<String> seen = <String>{};
  void add(String raw, {required bool strong}) {
    var u = HtmlText.decodeEntities(raw).trim();
    if (u.isEmpty) return;
    if (!u.startsWith('http://') &&
        !u.startsWith('https://') &&
        !u.startsWith('//') &&
        !u.startsWith('/')) {
      return;
    }
    u = HtmlText.resolveUrl(u, pageUrl);
    if (!u.startsWith('http://') && !u.startsWith('https://')) return;
    final String low = u.toLowerCase();
    if (low.contains('mailto:') ||
        low.contains('javascript:') ||
        RegExp(r'\.(?:jpe?g|png|gif|webp|svg|mp3|xml|rss)(?:[?#]|$)')
            .hasMatch(low)) {
      return;
    }
    // 2026-12-16 实测：NPR 每页页脚都有 `<a href="/transcripts/">Transcripts</a>`
    // （文稿索引页），不是这一集的文稿；不能把它当文稿入口。
    final Uri? uri = Uri.tryParse(u);
    final String path = (uri?.path ?? '').toLowerCase();
    if (path == '/transcripts' || path == '/transcripts/') return;
    if (!seen.add(u)) return;
    (strong ? primary : secondary).add(u);
  }

  // ① /transcripts/<id>：绝对地址或相对路径。2026-12-16 实测 NPR 的 storyId
  //    是 `nx-s1-6075931`（字母数字+连字符），**不全是数字**；老集也可能是纯数字
  //    （如原集 `1211483966`）。所以 id 用 [A-Za-z0-9][A-Za-z0-9_-]*。
  for (final RegExpMatch m in RegExp(
    r'''(?:https?:)?//[^\s"'<>)\]]*?/transcripts/[A-Za-z0-9][A-Za-z0-9_-]*[^\s"'<>)\]]*''',
    caseSensitive: false,
  ).allMatches(body)) {
    add(m.group(0)!, strong: true);
  }
  for (final RegExpMatch m in RegExp(
    r'''(?<![\w/])/transcripts/[A-Za-z0-9][A-Za-z0-9_-]*[^\s"'<>)\]]*''',
    caseSensitive: false,
  ).allMatches(body)) {
    add(m.group(0)!, strong: true);
  }
  // ② HTML 的 href 里含 transcript（BBC/VOA 等非 /transcripts/ 形态）
  if (!markdown) {
    for (final RegExpMatch m in RegExp(
      r'''href\s*=\s*(?:"([^"]*transcript[^"]*)"|'([^']*transcript[^']*)')''',
      caseSensitive: false,
    ).allMatches(body)) {
      add(m.group(1) ?? m.group(2) ?? '', strong: false);
    }
  }
  // ③ Markdown 链接 / 裸 URL 里含 transcript
  for (final RegExpMatch m in RegExp(
    r'\]\((https?://[^)\s]+)\)',
    caseSensitive: false,
  ).allMatches(body)) {
    final String u = m.group(1)!;
    if (u.toLowerCase().contains('transcript')) add(u, strong: false);
  }
  for (final RegExpMatch m in RegExp(
    r'https?://[^\s)\]]*transcript[^\s)\]]*',
    caseSensitive: false,
  ).allMatches(body)) {
    add(m.group(0)!, strong: false);
  }
  if (primary.isNotEmpty) return primary.first;
  if (secondary.isNotEmpty) return secondary.first;
  return null;
}

/// 页面里有没有"文稿区块/文稿标题"（NPR：`div.transcript.storytext`、
/// `h1.transcript`；其它站：class/id 含 transcript 的主块或标题）。
bool pageHasTranscriptBlock(String html) {
  if (html.trim().isEmpty) return false;
  if (RegExp(
    r'''<(?:div|section|article|main|span|p)\b[^>]*(?:class|id)\s*=\s*["'][^"']*transcript[^"']*["']''',
    caseSensitive: false,
  ).hasMatch(html)) {
    return true;
  }
  for (final RegExpMatch m in RegExp(
    r'<h[1-6]\b[^>]*>[\s\S]*?</h[1-6]\s*>',
    caseSensitive: false,
  ).allMatches(html)) {
    if (m.group(0)!.toLowerCase().contains('transcript')) return true;
  }
  return false;
}

/// 页面有没有明确说"这集有文稿"。
///
/// 2026-12-16 实测 NPR 单集页：`has-transcript` 是 **`<body class="… has-transcript
/// has-no-branding …">` 这个 class**（不是 `has-transcript="true"` 属性）；旧重播集
/// 则是 `no-transcript` class。所以既要认 class token，也兼容属性/JSON 写法。
bool pageDeclaresTranscript(String body) {
  if (body.isEmpty) return false;
  final String low = body.toLowerCase();
  if (RegExp(
    r'''class\s*=\s*["'][^"']*\bhas-transcript\b[^"']*["']''',
    caseSensitive: false,
  ).hasMatch(low)) {
    return true;
  }
  if (RegExp(r'''has-transcript\s*=\s*["']?true''').hasMatch(low)) return true;
  if (RegExp(r'''data-has-transcript\s*=\s*["']?true''').hasMatch(low)) {
    return true;
  }
  if (RegExp(r'''"has[-_]?transcript"\s*:\s*true''').hasMatch(low)) {
    return true;
  }
  return RegExp(r'''hasTranscript\s*[:=]\s*true''', caseSensitive: false)
      .hasMatch(low);
}

/// 官方搜索用的 query（纯函数）：标题 + NPR transcript。
String transcriptSearchQuery(String title) {
  final String clean = title.trim().replaceAll(RegExp(r'\s+'), ' ');
  return '"$clean" NPR transcript';
}

/// 从官方搜索结果的 URL 里挑出 NPR 文稿页（纯函数）。
///
/// 只认 `npr.org/transcripts/<id>`（id 可为 `nx-s1-…` 或纯数字）；跳过文稿索引
/// `/transcripts/`、非 http(s)、非 npr 域名。返回去掉 query/fragment 的规范 URL。
String? pickTranscriptUrlFromSearch(List<String> urls) {
  for (final String raw in urls) {
    final String u = raw.trim();
    if (!u.startsWith('http://') && !u.startsWith('https://')) continue;
    final Uri? uri = Uri.tryParse(u);
    if (uri == null) continue;
    final String host = uri.host.toLowerCase();
    if (host != 'npr.org' && !host.endsWith('.npr.org')) continue;
    final String path = uri.path;
    if (!RegExp(r'^/transcripts/[A-Za-z0-9][A-Za-z0-9_-]*$').hasMatch(path)) {
      continue;
    }
    return 'https://www.npr.org$path';
  }
  return null;
}

/// Markdown 里有没有 "Transcript" 标题（官方 fetch 返回的正文形态）。
bool markdownHasTranscriptHeading(String markdown) {
  for (final String line in markdown.split('\n')) {
    if (_isTranscriptHeadingLine(line)) return true;
  }
  return false;
}

bool _isTranscriptHeadingLine(String line) {
  final String t = line.trim();
  if (t.isEmpty) return false;
  if (RegExp(r'^#{1,6}\s*[^#\n]*\btranscript\b', caseSensitive: false)
      .hasMatch(t)) {
    return true;
  }
  final String low = t.toLowerCase().replaceAll(RegExp(r'[:\s]+$'), '');
  return low == 'transcript' || low == 'full transcript';
}

/// 从 HTML 文稿页抽句子；`div.transcript.storytext` 优先，其次文稿标题/整页正文。
///
/// [allowWholePage] = false 时只认文稿区块（避免把普通文章页当文稿）。
List<TranscriptSentence> parseTranscriptHtml(
  String html, {
  String pageUrl = '',
  bool allowWholePage = true,
}) {
  if (html.trim().isEmpty) return const <TranscriptSentence>[];
  final String? block = _transcriptContainer(html);
  String source;
  if (block != null && block.trim().isNotEmpty) {
    source = block;
  } else if (allowWholePage) {
    source = _mainContentHtml(html);
  } else {
    return const <TranscriptSentence>[];
  }
  String readable = HtmlText.readableText(source);
  if (readable.trim().isEmpty && source != html) {
    readable = HtmlText.readableText(html);
  }
  if (readable.trim().isEmpty) return const <TranscriptSentence>[];
  return sentencesFromParagraphs(readable.split(RegExp(r'\n{2,}')));
}

/// 从官方 fetch 的 Markdown 抽句子：优先 `Transcript` 标题之后的内容；
/// 去标题/元信息/链接列表/Sponsor 等噪声，再按段落切句。
List<TranscriptSentence> parseTranscriptMarkdown(String markdown) {
  if (markdown.trim().isEmpty) return const <TranscriptSentence>[];
  return sentencesFromParagraphs(markdownParagraphs(markdown));
}

/// Markdown → 段落（纯函数；测试/诊断用）。
List<String> markdownParagraphs(String markdown) {
  final List<String> lines = markdown
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .split('\n');
  int start = 0;
  for (int i = 0; i < lines.length; i++) {
    if (_isTranscriptHeadingLine(lines[i])) {
      start = i + 1;
      break;
    }
  }
  final List<String> out = <String>[];
  final StringBuffer buf = StringBuffer();
  void flush() {
    final String s = buf.toString().trim();
    if (s.isNotEmpty) out.add(s);
    buf.clear();
  }

  for (int i = start; i < lines.length; i++) {
    String line = lines[i].trim();
    if (line.startsWith('```')) continue;
    if (RegExp(r'^#{1,6}\s').hasMatch(line)) {
      flush();
      continue;
    }
    if (RegExp(r'^(?:[-*_]\s*){3,}$').hasMatch(line)) {
      flush();
      continue;
    }
    if (line.startsWith('>')) line = line.replaceFirst(RegExp(r'^>\s?'), '');
    line = line.replaceFirst(RegExp(r'^(?:[-*+]|\d+[.)])\s+'), '');
    if (line.isEmpty) {
      flush();
      continue;
    }
    line = _cleanMarkdownInline(line);
    if (line.trim().isEmpty) continue;
    if (_speakerOnly(line) != null) {
      flush();
      out.add(line.trim());
      continue;
    }
    if (_speakerWithText(line) != null && buf.isNotEmpty) flush();
    if (buf.isNotEmpty) buf.write(' ');
    buf.write(line.trim());
  }
  flush();
  return out;
}

/// 段落列表 → 句子（带说话人 + 权重时间比例）。空/噪声段跳过，不抛。
List<TranscriptSentence> sentencesFromParagraphs(List<String> paragraphs) {
  final List<TranscriptLine> lines = <TranscriptLine>[];
  String? currentSpeaker;
  for (final String raw in paragraphs) {
    final String p = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (p.isEmpty || isTranscriptNoiseParagraph(p)) continue;
    String text = p;
    String? speaker = currentSpeaker;
    final RegExpMatch? m = _speakerRe.firstMatch(p);
    if (m != null) {
      final String label = m.group(1)!.trim();
      final String rest = (m.group(2) ?? '').trim();
      if (_looksLikeSpeaker(label)) {
        speaker = label;
        currentSpeaker = label;
        text = rest;
        if (text.isEmpty) continue;
      }
    }
    if (text.isEmpty) continue;
    for (final String sentence in splitTranscriptSentences(text)) {
      final String s = sentence.trim();
      if (s.isEmpty || !RegExp(r'[A-Za-z]').hasMatch(s)) continue;
      if (_isNoiseSentence(s)) continue;
      for (final String piece in splitLongTranscriptSentence(s)) {
        lines.add(TranscriptLine(text: piece, speaker: speaker));
      }
    }
  }
  return buildTranscriptTimeline(lines);
}

/// 段落是不是噪声（导航/订阅/版权/广告/Sponsor Message/纯链接）。
bool isTranscriptNoiseParagraph(String raw) {
  final String t = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (t.isEmpty) return true;
  if (!RegExp(r'[A-Za-z]').hasMatch(t)) return true;
  if (RegExp(r'^(?:https?://\S+\s*)+$').hasMatch(t)) return true;
  // 音效/音乐提示（如 `(SOUNDBITE OF MUSIC)`）：真实文稿里有，但不是要跟读的句子
  if (RegExp(r'''^\([A-Z0-9 .,&'\-]{2,80}\)[.!?]?$''').hasMatch(t)) {
    return true;
  }
  final String low = t.toLowerCase();
  // 整段只有一段链接文字(如 "[Read more](...)" 清完剩 "Read more")
  final String bare =
      low.replaceAll(RegExp(r'''[.!?…:;,"“”'()\[\]]+$'''), '');
  if (_shortNoiseExact.contains(bare)) return true;
  for (final RegExp re in _alwaysNoise) {
    if (re.hasMatch(low)) return true;
  }
  if (t.length <= 200) {
    for (final RegExp re in _shortNoise) {
      if (re.hasMatch(low)) return true;
    }
  }
  return false;
}

bool _isNoiseSentence(String s) {
  final String low = s.toLowerCase();
  if (low == 'sponsor message' || low == 'advertisement') return true;
  if (RegExp(r'^(?:subscribe|sign up|follow us|read more|related)\b')
      .hasMatch(low)) {
    return true;
  }
  return false;
}

// ────────────────────────── 内部实现 ──────────────────────────

const Set<String> _shortNoiseExact = <String>{
  'transcript', 'full transcript', 'transcript:', 'full transcript:',
  'sponsor message', 'advertisement', 'subscribe', 'sign up', 'follow us',
  'share', 'share this', 'facebook', 'twitter', 'x', 'email', 'copy link',
  'listen', 'watch', 'read more', 'related', 'related stories', 'more from npr',
  'support npr', 'donate', 'menu', 'search', 'close', 'home', 'news', 'culture',
  'music', 'podcasts', 'npr', 'npr news', 'skip to main content',
  'accessibility links', 'back to top', 'next', 'previous', 'play', 'pause',
  'read', 'listen now', 'listen to this episode', 'sponsored', 'sponsor',
  'npr podcasts', 'apple podcasts', 'spotify', 'google podcasts',
  'amazon music', 'pocket casts', 'overcast', 'share on facebook',
  'tweet', 'print', 'comments', 'more', 'close menu',
};

final List<RegExp> _alwaysNoise = <RegExp>[
  RegExp(r'\bsponsor message\b'),
  RegExp(r'\bsupport(?:ed)? (?:for|by) npr\b'),
  RegExp(r'\bsupport comes from\b'),
  RegExp(r'\bsponsored by\b'),
  RegExp(r"\bnpr(?:'s|’s) transcripts?\b"),
  RegExp(r'\bthis transcript\b'),
  RegExp(
    r'\btranscripts? (?:was|were|is|are) (?:created|generated|produced|edited|provided)\b',
  ),
  RegExp(r'\btranscript (?:provided|edited|generated) by\b'),
  RegExp(r'\ball rights reserved\b'),
  RegExp(r'\bterms of use\b'),
  RegExp(r'\bprivacy policy\b'),
  RegExp(r'^©'),
];

final List<RegExp> _shortNoise = <RegExp>[
  RegExp(r'^support for\b'),
  RegExp(r'^support comes from\b'),
  RegExp(r'^sponsor(?:ed)?\b'),
  RegExp(r'^subscribe\b'),
  RegExp(r'^sign up\b'),
  RegExp(r'^follow (?:us|npr|the show)\b'),
  RegExp(r'^listen (?:to|on|now)\b'),
  RegExp(r'^watch\b'),
  RegExp(r'^read more\b'),
  RegExp(r'^related\b'),
  RegExp(r'^more from\b'),
  RegExp(r'^advertisement\b'),
  RegExp(r'^skip to\b'),
  RegExp(r'^accessibility\b'),
  RegExp(r'^available on\b'),
  RegExp(r'^download (?:the|our)\b'),
  RegExp(r'^get the\b'),
  RegExp(r'^copyright\b'),
  RegExp(r'^published\b'),
  RegExp(r'^updated\b'),
  RegExp(r'^share\b'),
  RegExp(r'^by\s+[a-z]'),
];

final RegExp _speakerRe = RegExp(
  r"^([A-Z][A-Z0-9 .'\-]{1,48}(?:,\s*[A-Z0-9 /&'\-]{1,40})?):\s*(.*)$",
);

const Set<String> _singleWordNotSpeaker = <String>{
  'NPR', 'PBS', 'BBC', 'VOA', 'TED', 'URL', 'NOTE', 'UPDATE', 'TRANSCRIPT',
  'SPONSOR', 'READ', 'WATCH', 'LISTEN', 'MORE', 'RELATED', 'SHARE',
  'SUBSCRIBE', 'COPYRIGHT', 'ADVERTISEMENT', 'SOURCE', 'CORRECTION',
  'EDITOR', 'EDITORS', 'STAFF', 'FILE', 'PHOTO', 'IMAGE', 'GRAPHIC',
  'VIDEO', 'AUDIO', 'MUSIC', 'TAPE', 'CLIP', 'SOUNDBITE', 'TITLE',
  'CHAPTER', 'PART', 'SECTION', 'SEGMENT', 'HIGHLIGHT', 'DISCLAIMER',
};

bool _looksLikeSpeaker(String label) {
  final String s = label.trim();
  if (s.length < 2 || s.length > 60) return false;
  if (s.contains(',') || RegExp(r'\s').hasMatch(s)) return true;
  // 单字全大写说话人（如 `KELLY:`）：多数是说话人名，常见非人名标签排除
  if (RegExp(r'^[A-Z][A-Z0-9.\-]{2,}$').hasMatch(s) &&
      !_singleWordNotSpeaker.contains(s)) {
    return true;
  }
  return const <String>{
    'HOST', 'GUEST', 'NARRATOR', 'REPORTER', 'SPEAKER', 'INTERVIEWER',
    'PRODUCER', 'CORRESPONDENT',
  }.contains(s);
}

String? _speakerOnly(String line) {
  final RegExpMatch? m = _speakerRe.firstMatch(line.trim());
  if (m == null) return null;
  if ((m.group(2) ?? '').trim().isNotEmpty) return null;
  return _looksLikeSpeaker(m.group(1)!) ? m.group(1)!.trim() : null;
}

String? _speakerWithText(String line) {
  final RegExpMatch? m = _speakerRe.firstMatch(line.trim());
  if (m == null) return null;
  if ((m.group(2) ?? '').trim().isEmpty) return null;
  return _looksLikeSpeaker(m.group(1)!) ? m.group(1)!.trim() : null;
}

String _cleanMarkdownInline(String line) {
  var s = line;
  s = s.replaceAll(RegExp(r'!\[[^\]]*\]\([^)]*\)'), ' ');
  s = s.replaceAllMapped(
    RegExp(r'\[([^\]]+)\]\([^)]*\)'),
    (Match m) => m.group(1) ?? '',
  );
  s = s.replaceAllMapped(
    RegExp(r'\[([^\]]+)\]\[[^\]]*\]'),
    (Match m) => m.group(1) ?? '',
  );
  s = s.replaceAll('**', '').replaceAll('__', '').replaceAll('`', '');
  // 去掉行首单个 * / _ 强调标记,保留正文
  s = s.replaceFirst(RegExp(r'^[*_]\s+'), '');
  return s.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// 取第一个 class/id 含 transcript 的容器内部 HTML（平衡标签扫描）。
String? _transcriptContainer(String html) {
  final RegExpMatch? m = RegExp(
    r'''<(div|section|article)\b[^>]*(?:class|id)\s*=\s*["'][^"']*transcript[^"']*["'][^>]*>''',
    caseSensitive: false,
  ).firstMatch(html);
  if (m == null) return null;
  return _innerOfTag(html, m.group(1)!, m.start);
}

String _mainContentHtml(String html) {
  for (final String tag in const <String>['main', 'article']) {
    final RegExpMatch? m = RegExp('<$tag\\b[^>]*>', caseSensitive: false)
        .firstMatch(html);
    if (m == null) continue;
    final String? inner = _innerOfTag(html, tag, m.start);
    if (inner != null && inner.trim().isNotEmpty) return inner;
  }
  return html;
}

String? _innerOfTag(String html, String tag, int openTagStart) {
  final RegExp openRe = RegExp('<$tag\\b[^>]*>', caseSensitive: false);
  final RegExp closeRe = RegExp('</$tag\\s*>', caseSensitive: false);
  final Match? first = openRe.matchAsPrefix(html, openTagStart);
  if (first == null) return null;
  int depth = 1;
  int i = first.end;
  while (i < html.length) {
    final Match? o = openRe.matchAsPrefix(html, i);
    if (o != null) {
      depth++;
      i = o.end;
      continue;
    }
    final Match? c = closeRe.matchAsPrefix(html, i);
    if (c != null) {
      depth--;
      if (depth == 0) return html.substring(first.end, i);
      i = c.end;
      continue;
    }
    i++;
  }
  return null;
}
