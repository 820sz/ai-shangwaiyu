/// 听力稿 → 阅读段落的纯函数（v2.42）：发言轮次/3–5 句聚段、≤600 字符单元、
/// 约 1000–1500 词分块。不碰 DB/Hive/网络，便于脱网单测。
library;

import 'listening_transcript_parse.dart';

const int kListeningReaderWordsPerChunk = 1400;
const int kListeningReaderMaxChars = 600;
const int kListeningReaderNoSpeakerMaxChars = 520;
const int kListeningReaderMaxWordsPerParagraph = 110;
const int kListeningReaderMinWordsPerParagraph = 70;
const int kListeningReaderMinSentences = 3;
const int kListeningReaderMaxSentences = 5;
const double kListeningReaderPauseGap = 0.02;

/// 一集听力稿 → 阅读器的纯文本块（不落库）。
class ListeningReaderChunk {
  const ListeningReaderChunk({
    required this.index,
    required this.title,
    required this.text,
  });

  final int index;
  final String? title;
  final String text;
}

/// 一集听力稿转成的阅读文档（纯函数结果）。
class ListeningReaderDocument {
  const ListeningReaderDocument({
    required this.paragraphs,
    required this.chunks,
    required this.plainText,
  });

  final List<String> paragraphs;
  final List<ListeningReaderChunk> chunks;
  final String plainText;

  bool get isEmpty => paragraphs.isEmpty || plainText.trim().isEmpty;
}

/// 把句子变成阅读器段落（纯函数，不改写/不增删文字）：
/// - 有 speaker：按说话人轮次聚合，段首 `SPEAKER: ...`；同轮用空格接；
/// - 无 speaker：每 3–5 句、约 70–110 词、≤520 字符一段；明显停顿另起段；
/// - 所有段落最终 ≤600 字符（超出按句末/空格再拆；顺序保持）。
List<String> buildListeningReaderParagraphs(
  List<TranscriptSentence> sentences,
) {
  final List<TranscriptSentence> items = <TranscriptSentence>[
    for (final TranscriptSentence s in sentences)
      if (s.text.trim().isNotEmpty) s,
  ];
  if (items.isEmpty) return const <String>[];

  final List<String> out = <String>[];
  int i = 0;
  while (i < items.length) {
    final String speaker = (items[i].speaker ?? '').trim();
    final bool hasSpeaker = speaker.isNotEmpty;
    int j = i + 1;
    while (j < items.length) {
      final String next = (items[j].speaker ?? '').trim();
      if ((next.isNotEmpty) != hasSpeaker) break;
      if (hasSpeaker && next != speaker) break;
      j++;
    }
    final List<TranscriptSentence> run = items.sublist(i, j);
    if (hasSpeaker) {
      out.addAll(_speakerRunParagraphs(run, speaker));
    } else {
      out.addAll(_noSpeakerRunParagraphs(run));
    }
    i = j;
  }
  return out;
}

List<String> _speakerRunParagraphs(
  List<TranscriptSentence> run,
  String speaker,
) {
  final String label = speaker.replaceFirst(RegExp(r'[:：]+\s*$'), '').trim();
  final String prefix = label.isEmpty ? '' : '$label: ';
  final List<String> out = <String>[];
  String cur = '';
  for (final TranscriptSentence s in run) {
    final String text = s.text.trim();
    if (text.isEmpty) continue;
    final String candidate = cur.isEmpty ? '$prefix$text' : '$cur $text';
    if (cur.isNotEmpty && candidate.length > kListeningReaderMaxChars) {
      out.addAll(_capParagraph(cur));
      cur = '$prefix$text';
    } else {
      cur = candidate;
    }
  }
  if (cur.isNotEmpty) out.addAll(_capParagraph(cur));
  return out;
}

List<String> _noSpeakerRunParagraphs(List<TranscriptSentence> run) {
  final List<String> out = <String>[];
  String cur = '';
  int count = 0;
  int words = 0;
  TranscriptSentence? prev;
  void flush() {
    if (cur.isNotEmpty) out.addAll(_capParagraph(cur));
    cur = '';
    count = 0;
    words = 0;
    prev = null;
  }

  for (final TranscriptSentence s in run) {
    final String text = s.text.trim();
    if (text.isEmpty) continue;
    final int w = _wordCount(text);
    final bool pause = prev != null &&
        (s.startFrac - prev!.endFrac) >= kListeningReaderPauseGap;
    final bool tooMuch = cur.isNotEmpty &&
        (count >= kListeningReaderMaxSentences ||
            cur.length + 1 + text.length > kListeningReaderNoSpeakerMaxChars ||
            words + w > kListeningReaderMaxWordsPerParagraph ||
            pause);
    if (tooMuch) flush();
    cur = cur.isEmpty ? text : '$cur $text';
    count++;
    words += w;
    prev = s;
    if (count >= kListeningReaderMinSentences &&
        words >= kListeningReaderMinWordsPerParagraph) {
      flush();
    }
  }
  flush();
  return out;
}

List<String> _capParagraph(String raw) {
  final String text = raw.trim();
  if (text.isEmpty) return const <String>[];
  if (text.length <= kListeningReaderMaxChars) return <String>[text];
  final List<String> out = <String>[];
  String rest = text;
  while (rest.length > kListeningReaderMaxChars) {
    int cut = -1;
    for (int k = kListeningReaderMaxChars;
        k > kListeningReaderMaxChars ~/ 2;
        k--) {
      final String ch = rest[k - 1];
      if ('.!?。！？'.contains(ch) &&
          (k >= rest.length || rest[k].trim().isEmpty)) {
        cut = k;
        break;
      }
    }
    if (cut <= 0) cut = rest.lastIndexOf(' ', kListeningReaderMaxChars);
    if (cut <= 0) cut = kListeningReaderMaxChars;
    final String piece = rest.substring(0, cut).trim();
    if (piece.isNotEmpty) out.add(piece);
    rest = rest.substring(cut).trim();
  }
  if (rest.isNotEmpty) out.add(rest);
  return out;
}

/// 按约 1000–1500 词在段落边界切 `material_content` 块（chunk_index 从 0）。
List<ListeningReaderChunk> chunkListeningReaderParagraphs(
  List<String> paragraphs, {
  int wordsPerChunk = kListeningReaderWordsPerChunk,
}) {
  final List<String> paras = <String>[
    for (final String p in paragraphs)
      if (p.trim().isNotEmpty) p.trim(),
  ];
  if (paras.isEmpty) return const <ListeningReaderChunk>[];
  final int limit =
      wordsPerChunk <= 0 ? kListeningReaderWordsPerChunk : wordsPerChunk;
  final List<ListeningReaderChunk> out = <ListeningReaderChunk>[];
  final List<String> buf = <String>[];
  int count = 0;
  void flush() {
    if (buf.isEmpty) return;
    out.add(ListeningReaderChunk(
      index: out.length,
      title: null,
      text: buf.join('\n\n'),
    ));
    buf.clear();
    count = 0;
  }

  for (final String p in paras) {
    final int w = _wordCount(p);
    if (buf.isNotEmpty && count + w > limit) flush();
    buf.add(p);
    count += w;
  }
  flush();
  return out;
}

/// 句子 → 阅读文档（分段 + 分块 + 给分析/展示的纯文本）。
ListeningReaderDocument buildListeningReaderDocument(
  List<TranscriptSentence> sentences,
) {
  final List<String> paragraphs = buildListeningReaderParagraphs(sentences);
  if (paragraphs.isEmpty) {
    return const ListeningReaderDocument(
      paragraphs: <String>[],
      chunks: <ListeningReaderChunk>[],
      plainText: '',
    );
  }
  final List<ListeningReaderChunk> chunks =
      chunkListeningReaderParagraphs(paragraphs);
  return ListeningReaderDocument(
    paragraphs: paragraphs,
    chunks: chunks,
    plainText: paragraphs.join('\n\n'),
  );
}

int _wordCount(String s) => RegExp(r'\S+').allMatches(s).length;
