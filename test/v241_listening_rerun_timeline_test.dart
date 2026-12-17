/// v2.41 rerun 时轴：原集公开文稿只有**相对比例**（无句级时间戳），rerun 本集
/// 时长与首播不同时按本集 `duration` 缩放，而不是沿用原集绝对秒。
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/listening/listening_transcript.dart';

import 'listening_transcript_fixture.dart';

void main() {
  final ListeningTranscript tr = sampleTranscript(count: 12);
  final List<TranscriptSentence> ss = tr.sentences;

  test('同一份文稿：start/end 随本集 duration 线性缩放（不是原集绝对时间）', () {
    const Duration original = Duration(minutes: 20, seconds: 0); // 首播 20:00
    const Duration rerun = Duration(minutes: 17, seconds: 49); // 本集 17:49
    expect(ss.first.startFrac, 0);
    expect(ss.last.endFrac, 1);
    for (final TranscriptSentence s in ss) {
      final Duration a = transcriptSentenceStart(s, original);
      final Duration b = transcriptSentenceStart(s, rerun);
      final double ratio = rerun.inMicroseconds / original.inMicroseconds;
      expect(
        b.inMicroseconds,
        closeTo(a.inMicroseconds * ratio, 2),
        reason: '同一句在 17:49 的起点 = 20:00 起点 × 17:49/20:00（比例缩放）',
      );
      if (a > Duration.zero) {
        expect(b, lessThan(a), reason: '本集更短 → 同一句起点更早');
      } else {
        expect(b, Duration.zero, reason: '首句永远从 0 起');
      }
    }
    // 末句起点同样缩放；最后一句覆盖到本集结尾
    final Duration lastOrig = transcriptSentenceStart(ss.last, original);
    final Duration lastRerun = transcriptSentenceStart(ss.last, rerun);
    expect(lastRerun, lessThan(lastOrig));
    expect(lastRerun, lessThan(rerun));
    // 没有"原集绝对秒"混进来：本集时长内每句 end 不超过本集时长
    for (final TranscriptSentence s in ss) {
      expect(s.endFrac * rerun.inMilliseconds, lessThanOrEqualTo(rerun.inMilliseconds + 1));
    }
  });

  test('高亮按同一比例：原集 75% 处与本集 75% 处是同一句；到 100% 是最后一句', () {
    const Duration original = Duration(minutes: 20, seconds: 0);
    const Duration rerun = Duration(minutes: 17, seconds: 49);
    for (final double frac in <double>[0.0, 0.25, 0.5, 0.75, 0.9, 1.0]) {
      final int a = activeTranscriptIndex(
        ss,
        Duration(milliseconds: (original.inMilliseconds * frac).round()),
        original,
      );
      final int b = activeTranscriptIndex(
        ss,
        Duration(milliseconds: (rerun.inMilliseconds * frac).round()),
        rerun,
      );
      expect(b, a, reason: '同一进度比例（$frac）应高亮同一句');
    }
    expect(activeTranscriptIndex(ss, rerun, rerun), ss.length - 1);
    // 点句 seek：本集用本集时长算（17:49 中点 ≈ 8:54，而不是原集 10:00）
    final TranscriptSentence mid = ss[ss.length ~/ 2];
    final Duration seekRerun = transcriptSentenceStart(mid, rerun);
    final Duration seekOrig = transcriptSentenceStart(mid, original);
    expect(seekRerun, isNot(seekOrig));
    expect(seekRerun.inSeconds, lessThan(rerun.inSeconds));
  });

  test('时长未知（0）时不炸：当前句落第 0 句、点句起点 0', () {
    expect(activeTranscriptIndex(ss, const Duration(seconds: 3), Duration.zero), 0);
    expect(transcriptSentenceStart(ss[3], Duration.zero), Duration.zero);
  });
}
