/// 跟读素材(v2.33)：把**节目简介**切成可以跟读的句子。
///
/// 诚实边界（和听力理解题同一套）：
/// - 这里切的是**节目简介的文字**，不是主播的逐字稿，也没有音频时间戳；
/// - 所以跟读的"示范音"由 TTS 朗读这句文字，**不是主播原声**——界面上必须写明，
///   不能让人以为在跟主播的语调；
/// - 只做"词对不对得上"（[WordDiff]），不做音素级发音评分。
///
/// 纯函数，无 IO，可单测。
library;

class ReferenceSentences {
  ReferenceSentences._();

  /// 一句里至少要有这么多词才值得跟读（太短的"Hi there."练不到东西）
  static const int minWords = 4;

  /// 一次最多给这么多句（多了用户不会有耐心，也拉长一次练习）
  static const int maxSentences = 3;

  /// 把简介切成跟读句：按 `.`/`!`/`?`/换行切 → 去空 → 去太短的 → 最多 [maxSentences]。
  static List<String> from(String summary) {
    final String text = summary.trim();
    if (text.isEmpty) return const <String>[];
    // 先按换行当硬分隔（简介里常见"一句一行"的写法），
    // 再在每行内按句末标点切。
    final List<String> parts = <String>[];
    for (final String line in text.split(RegExp(r'[\r\n]+'))) {
      final String t = line.trim();
      if (t.isEmpty) continue;
      parts.addAll(
        t.split(RegExp(r'(?<=[.!?])\s+'))
            .map((String s) => s.trim())
            .where((String s) => s.isNotEmpty),
      );
    }
    final List<String> out = <String>[];
    for (final String s in parts) {
      if (_wordCount(s) < minWords) continue;
      out.add(_clean(s));
      if (out.length >= maxSentences) break;
    }
    return out;
  }

  static int _wordCount(String s) =>
      s.split(RegExp(r'\s+')).where((String w) => w.isNotEmpty).length;

  /// 去掉首尾多余的引号/空白，句末补一个句号（展示用）
  static String _clean(String s) {
    String t = s.trim();
    t = t.replaceAll(RegExp(r'^["“”\s]+'), '').replaceAll(RegExp(r'["“”\s]+$'), '');
    if (!RegExp(r'[.!?]$').hasMatch(t)) t = '$t.';
    return t;
  }
}
