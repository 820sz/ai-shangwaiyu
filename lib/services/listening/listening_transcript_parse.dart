/// 听力录音稿：句子切分 + 朗读权重时间对齐 + 质量校验（v2.40，纯函数）。
///
/// 为什么单独一层：文稿解析/抓取（`listening_transcript_extract.dart` 与
/// `listening_transcript.dart`）都要先过"句子"这一关；而**时间对齐**与
/// "当前读到哪一句"是纯数学，必须能脱网单测，不依赖 Hive/网络/Widget。
///
/// 口径（BRIEF v2.40）：
/// - 官方文稿**没有时间戳** → 按朗读权重估算：`每句 weight = 词数 + 0.6 × 标点数`
///   （标点=停顿），累计权重 / 总权重 × 音频总时长 = 句起止；
/// - 存的是**相对比例** `startFrac/endFrac`（0..1），UI 用比例 × 当前音频时长，
///   音频时长未知时也能先出文稿、时长到了再对齐；
/// - 单句过长（> [kTranscriptMaxSentenceChars]）按分号/逗号/空格再切，避免
///   一屏只有一两行大字；切分只影响展示/高亮粒度，不丢字。
library;

/// 句子最长字符数：超过就按分号/逗号/空格再切（~220 字符）。
const int kTranscriptMaxSentenceChars = 220;

/// 一条录音稿句子。
class TranscriptSentence {
  const TranscriptSentence({
    required this.text,
    this.speaker,
    required this.startFrac,
    required this.endFrac,
  });

  /// 句子正文（已去说话人前缀、已收敛空白；切分不会丢字）
  final String text;

  /// 说话人标签（如 `MARY LOUISE KELLY, HOST`）；原文没有就是 null
  final String? speaker;

  /// 句首/句尾在整段音频里的比例（0..1），按朗读权重估算
  final double startFrac;
  final double endFrac;

  Map<String, Object?> toMap() => <String, Object?>{
        't': text,
        if (speaker != null && speaker!.isNotEmpty) 's': speaker,
        'a': startFrac,
        'b': endFrac,
      };

  static TranscriptSentence? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final String text = (raw['t'] ?? '').toString().trim();
    if (text.isEmpty) return null;
    final double a = _num(raw['a'])?.clamp(0.0, 1.0) ?? 0;
    double b = _num(raw['b'])?.clamp(0.0, 1.0) ?? 1;
    if (b <= a) b = (a + 0.001).clamp(0.0, 1.0);
    final String sp = (raw['s'] ?? '').toString().trim();
    return TranscriptSentence(
      text: text,
      speaker: sp.isEmpty ? null : sp,
      startFrac: a,
      endFrac: b,
    );
  }
}

double? _num(Object? raw) {
  if (raw is num) return raw.toDouble();
  if (raw is String) return double.tryParse(raw.trim());
  return null;
}

/// 解析前的"原始一句"（还没算时间比例）。
class TranscriptLine {
  const TranscriptLine({required this.text, this.speaker});

  final String text;
  final String? speaker;
}

/// 这句朗读权重：词数 + 0.6 × 标点数（标点当停顿；最小 1，避免除零）。
double transcriptSentenceWeight(String text) {
  final int words = RegExp(r"[A-Za-z0-9]+(?:['’\-][A-Za-z0-9]+)*")
      .allMatches(text)
      .length;
  final int punct = RegExp(r'[,.!?;:—…]').allMatches(text).length;
  final double w = words + 0.6 * punct;
  return w < 1 ? 1 : w;
}

/// 把句子按朗读权重映射成 0..1 的起止比例（单调、首句从 0 起、末句到 1）。
List<TranscriptSentence> buildTranscriptTimeline(List<TranscriptLine> lines) {
  if (lines.isEmpty) return const <TranscriptSentence>[];
  final List<double> weights = <double>[
    for (final TranscriptLine l in lines) transcriptSentenceWeight(l.text),
  ];
  final double total = weights.fold<double>(0, (double a, double b) => a + b);
  if (total <= 0) return const <TranscriptSentence>[];
  final List<TranscriptSentence> out = <TranscriptSentence>[];
  double acc = 0;
  for (int i = 0; i < lines.length; i++) {
    final double start = acc / total;
    acc += weights[i];
    final double end = i == lines.length - 1 ? 1.0 : acc / total;
    out.add(TranscriptSentence(
      text: lines[i].text,
      speaker: lines[i].speaker,
      startFrac: start,
      endFrac: end,
    ));
  }
  return out;
}

/// 某个播放位置落在第几句（0 起；空列表 → -1）。
///
/// [total] 未知（<=0）时返回 0（先显示第一句，等时长到了再对齐）；
/// 位置早于 0 当 0、超过总时长按最后一句；单调递增，不跳句。
int activeTranscriptIndex(
  List<TranscriptSentence> sentences,
  Duration position,
  Duration total,
) {
  if (sentences.isEmpty) return -1;
  if (total <= Duration.zero) return 0;
  final double frac =
      (position.inMicroseconds / total.inMicroseconds).clamp(0.0, 1.0);
  for (int i = 0; i < sentences.length; i++) {
    if (frac < sentences[i].endFrac - 1e-9) return i;
  }
  return sentences.length - 1;
}

/// 这一句在 [total] 时长里的起始位置（点句跳转用）。
Duration transcriptSentenceStart(
  TranscriptSentence sentence,
  Duration total,
) {
  if (total <= Duration.zero) return Duration.zero;
  final int us = (sentence.startFrac * total.inMicroseconds).round();
  return Duration(microseconds: us.clamp(0, total.inMicroseconds));
}

/// 一句拉长的文本按标点/空格再切（每段 ≤ [maxChars]；不丢字）。
List<String> splitLongTranscriptSentence(
  String sentence, {
  int maxChars = kTranscriptMaxSentenceChars,
}) {
  final String s = sentence.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (s.length <= maxChars) return s.isEmpty ? const <String>[] : <String>[s];
  final List<String> out = <String>[];
  String rest = s;
  while (rest.length > maxChars) {
    final String head = rest.substring(0, maxChars);
    int cut = -1;
    for (final String sep in const <String>['; ', ' — ', ' - ', ', ', ': ', ' ']) {
      final int i = head.lastIndexOf(sep);
      if (i >= (maxChars * 0.45).round() && i > cut) cut = i;
    }
    if (cut <= 0) cut = head.lastIndexOf(' ');
    if (cut <= 0) break;
    final String piece = rest.substring(0, cut).trim();
    if (piece.isNotEmpty) out.add(piece);
    rest = rest.substring(cut).trim();
  }
  if (rest.isNotEmpty) out.add(rest);
  return out;
}

const Set<String> _closingQuotes = <String>{'"', '”', '’', "'", ')', ']'};

const Set<String> _abbreviations = <String>{
  'mr', 'mrs', 'ms', 'dr', 'prof', 'sr', 'jr', 'st', 'vs', 'etc', 'inc',
  'ltd', 'co', 'no', 'fig', 'gen', 'gov', 'sen', 'rep', 'lt', 'col', 'sgt',
  'capt', 'rev', 'hon', 'pres', 'dept', 'est', 'approx', 'min', 'max',
  'jan', 'feb', 'mar', 'apr', 'jun', 'jul', 'aug', 'sep', 'sept', 'oct',
  'nov', 'dec', 'a.m', 'p.m', 'u.s', 'u.k', 'e.g', 'i.e',
};

bool _isAbbreviationBefore(String buf) {
  String s = buf.trimRight();
  while (s.isNotEmpty && _closingQuotes.contains(s[s.length - 1])) {
    s = s.substring(0, s.length - 1);
  }
  if (!s.endsWith('.')) return false; // ! / ? 在扫描处按后文决定
  // 省略号当句内停顿，不拆（"Wait... What happened next?" 仍是一句）
  if (s.endsWith('...') || s.endsWith('..')) return true;
  final String body = s.substring(0, s.length - 1).trimRight();
  final RegExpMatch? m = RegExp(r"([A-Za-z][A-Za-z.'’\-]*)$").firstMatch(body);
  if (m == null) return false;
  final String w = m.group(1)!;
  // U.S / a.m / e.g 这种点分缩写不拆（"the U.S. President" 不能拆成两句）
  if (RegExp(r'^[A-Za-z](?:\.[A-Za-z])+$').hasMatch(w)) return true;
  if (w.length == 1) return true; // J. Smith 里的单字母缩写
  final String low = w.toLowerCase().replaceAll('.', '');
  return _abbreviations.contains(low);
}

/// 一段话 → 句子列表（按 `.?!` 断句；保护 Mr./Dr./U.S./e.g. 等缩写）。
///
/// 规则：句号后必须跟空白 + 大写字母/引号/括号（或到结尾）才断；
/// `!`/`?` 后跟空白即断；省略号在最后一个点断；连续空白收敛为单个空格。
List<String> splitTranscriptSentences(String paragraph) {
  final String text = paragraph.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (text.isEmpty) return const <String>[];
  final List<String> out = <String>[];
  final StringBuffer buf = StringBuffer();
  int i = 0;
  while (i < text.length) {
    final String ch = text[i];
    buf.write(ch);
    if (ch == '.' || ch == '!' || ch == '?') {
      int j = i + 1;
      while (j < text.length && _closingQuotes.contains(text[j])) {
        buf.write(text[j]);
        j++;
      }
      bool boundary = false;
      if (j >= text.length) {
        boundary = true;
      } else if (text[j] == '.') {
        boundary = false; // 省略号还没完
      } else if (text[j] == ' ') {
        int k = j;
        while (k < text.length && text[k] == ' ') {
          k++;
        }
        if (k >= text.length) {
          boundary = true;
        } else {
          final String n = text[k];
          final bool upperOrQuote =
              RegExp(r'''[A-Z"“”‘'(\[]''').hasMatch(n);
          if (ch == '!' || ch == '?') {
            // `"Is it working?" she asked.`：问号后是小写归属语，不拆句
            boundary = upperOrQuote;
          } else if (upperOrQuote) {
            boundary = !_isAbbreviationBefore(buf.toString());
          }
        }
      }
      if (boundary) {
        final String s = buf.toString().trim();
        if (s.isNotEmpty) out.add(s);
        buf.clear();
      }
      i = j;
      continue;
    }
    i++;
  }
  final String tail = buf.toString().trim();
  if (tail.isNotEmpty) out.add(tail);
  return out;
}

/// 是不是"像样的公开文稿"（拿来跟 AI 编造/导航页区分开；不达标就如实说无文稿）。
///
/// 判据（与 BRIEF 一致）：≥8 句、≥120 词、字母占可见字符 ≥55%、
/// ≥50% 的句子以句末/停顿标点收尾（过长被再切的片段允许逗号/分号收尾）。
bool isValidTranscriptSentences(
  List<TranscriptSentence> sentences, {
  int minWords = 120,
  int minSentences = 8,
}) {
  if (sentences.length < minSentences) return false;
  final String text = sentences.map((TranscriptSentence s) => s.text).join(' ');
  final int words =
      RegExp(r"[A-Za-z]+(?:['’\-][A-Za-z]+)*").allMatches(text).length;
  if (words < minWords) return false;
  final int letters = RegExp(r'[A-Za-z]').allMatches(text).length;
  final int visible = text.replaceAll(RegExp(r'\s+'), '').length;
  if (visible == 0 || letters / visible < 0.55) return false;
  final int punctuated = sentences
      .where((TranscriptSentence s) =>
          RegExp(r'''[.!?…,;:—]["”’')\]]*$''').hasMatch(s.text.trim()))
      .length;
  return punctuated / sentences.length >= 0.5;
}
