/// v2.40 录音稿 widget / 渲染测试共用夹具（纯数据，不联网、不碰 Hive）。
library;

import 'package:readflow/services/listening/listening_transcript.dart';

/// 一份可切换说话人、带权重时间比例的示例录音稿（默认 24 句）。
///
/// 每句长度接近，因此 `startFrac ≈ i / count`，方便按位置断言"读到哪一句"。
ListeningTranscript sampleTranscript({
  int count = 24,
  String prefix = 'Line',
}) {
  final List<TranscriptLine> lines = <TranscriptLine>[
    for (int i = 0; i < count; i++)
      TranscriptLine(
        text:
            '$prefix ${i + 1}: this is a spoken sentence about how to sleep better and feel rested in the morning.',
        speaker: i.isEven
            ? 'MARY LOUISE KELLY, HOST'
            : 'STEVEN LOCKLEY, SLEEP SCIENTIST',
      ),
  ];
  return ListeningTranscript(
    sentences: buildTranscriptTimeline(lines),
    sourceUrl: 'https://www.npr.org/transcripts/123456789',
    fetchedAt: DateTime(2026, 12, 16, 9),
  );
}

/// 第 [index] 句的中段播放位置（确保 active index 落在这一句）。
Duration transcriptPositionIn(
  ListeningTranscript transcript,
  int index,
  Duration total,
) {
  final TranscriptSentence s = transcript.sentences[index];
  final double mid = (s.startFrac + s.endFrac) / 2;
  return Duration(microseconds: (mid * total.inMicroseconds).round());
}
