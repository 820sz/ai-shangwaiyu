/// 跟读对比(v2.33)：把"你说的"和"原文"按词对齐，报**漏词/多词**。
///
/// 口径（必须诚实）：
/// - ASR 只给**文字**，所以这里只能比"词对不对得上"，**不报音素级发音分**，
///   也不说"你发音几分"——那需要声学模型，本项目没有，也不假装有；
/// - 大小写/标点/多余空格**不算错**（"Apple, pie." 与 "apple pie" 视为一致）；
/// - 允许词序偏差按 LCS 对齐（漏词/多词分别统计），不做"整体替换"的粗暴判断。
///
/// 纯函数，无 IO，可单测。
library;

enum WordDiffKind { match, missing, extra }

class WordDiffToken {
  const WordDiffToken(this.kind, this.text);

  final WordDiffKind kind;

  /// 展示用原文（保留大小写；缺词时是原文里的词，多词时是你说出来的词）
  final String text;
}

class WordDiffResult {
  const WordDiffResult({
    required this.tokens,
    required this.matched,
    required this.missing,
    required this.extra,
    required this.referenceCount,
  });

  final List<WordDiffToken> tokens;

  /// 对上的词数
  final int matched;

  /// 漏掉的词数（原文有、你没说）
  final int missing;

  /// 多出来的词数（你说了、原文没有）
  final int extra;

  /// 原文总词数（准确率的分母）
  final int referenceCount;

  /// 词级准确率 0~1（对上词数 / 原文词数）
  double get accuracy =>
      referenceCount == 0 ? 0 : (matched / referenceCount).clamp(0.0, 1.0);

  /// 给用户看的一句话结论
  String get verdict {
    if (referenceCount == 0) return '原文是空的，没法比';
    if (missing == 0 && extra == 0) return '整句都对上了';
    if (missing > 0 && extra == 0) return '漏了 $missing 个词';
    if (missing == 0 && extra > 0) return '多了 $extra 个词';
    return '漏 $missing 个词 · 多 $extra 个词';
  }

  /// 可选：把差异压成一行（日志/调试）
  String get debugLine => tokens
      .map((WordDiffToken t) => switch (t.kind) {
            WordDiffKind.match => t.text,
            WordDiffKind.missing => '[-${t.text}]',
            WordDiffKind.extra => '[+${t.text}]',
          })
      .join(' ');
}

class WordDiff {
  WordDiff._();

  /// 切词：按空白切，去掉首尾标点；**不做词形还原**（"read/reads" 算不同词，
  /// 这在这里是对的：跟读要的是"你有没有说出这个音"）。
  static List<String> words(String text) {
    final List<String> out = <String>[];
    for (final String raw in text.split(RegExp(r'\s+'))) {
      final String w = raw.replaceAll(RegExp(r"^[^A-Za-z0-9']+"), '')
          .replaceAll(RegExp(r"[^A-Za-z0-9']+$"), '');
      if (w.isNotEmpty) out.add(w);
    }
    return out;
  }

  static String _norm(String w) => w.toLowerCase();

  /// 比较：[said] 是 ASR 转写结果，[reference] 是原文。
  static WordDiffResult compare(String reference, String said) {
    final List<String> ref = words(reference);
    final List<String> got = words(said);
    final int n = ref.length;
    final int m = got.length;

    // LCS 表（n,m ≤ 几句长度，O(nm) 足够）
    final List<List<int>> dp =
        List<List<int>>.generate(n + 1, (_) => List<int>.filled(m + 1, 0));
    for (int i = n - 1; i >= 0; i--) {
      for (int j = m - 1; j >= 0; j--) {
        dp[i][j] = _norm(ref[i]) == _norm(got[j])
            ? dp[i + 1][j + 1] + 1
            : (dp[i + 1][j] >= dp[i][j + 1] ? dp[i + 1][j] : dp[i][j + 1]);
      }
    }

    final List<WordDiffToken> tokens = <WordDiffToken>[];
    int matched = 0;
    int i = 0;
    int j = 0;
    while (i < n && j < m) {
      if (_norm(ref[i]) == _norm(got[j])) {
        tokens.add(WordDiffToken(WordDiffKind.match, ref[i]));
        matched++;
        i++;
        j++;
      } else if (dp[i + 1][j] >= dp[i][j + 1]) {
        tokens.add(WordDiffToken(WordDiffKind.missing, ref[i]));
        i++;
      } else {
        tokens.add(WordDiffToken(WordDiffKind.extra, got[j]));
        j++;
      }
    }
    while (i < n) {
      tokens.add(WordDiffToken(WordDiffKind.missing, ref[i]));
      i++;
    }
    while (j < m) {
      tokens.add(WordDiffToken(WordDiffKind.extra, got[j]));
      j++;
    }

    return WordDiffResult(
      tokens: tokens,
      matched: matched,
      missing: n - matched,
      extra: m - matched,
      referenceCount: n,
    );
  }

  /// 给跟读界面用的"提示"，只针对最常见的两件事（不做纠音）
  static List<String> hints(WordDiffResult r) {
    final List<String> out = <String>[];
    if (r.missing > 0) out.add('有 ${r.missing} 个词没说出来，再听一遍原句照着说');
    if (r.extra > 0) out.add('多说了 ${r.extra} 个词，注意别加词');
    if (r.missing == 0 && r.extra == 0) out.add('词都对上了——这一步只核对文字，不代表发音评分');
    return out;
  }
}
