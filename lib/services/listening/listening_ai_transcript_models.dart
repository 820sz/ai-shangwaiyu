/// 听力 AI 转写：模型 / 阶段进度 / 结果 / 缓存解析 / 句级时间映射（v2.41）。
///
/// 从 `listening_ai_transcript.dart` 拆出（service 只留下载→转码→逐块 ASR 的
/// 编排，保持单文件 <20KB）；调用方仍只 import `listening_ai_transcript.dart`。
library;

import 'listening_ai_cancel.dart';
import 'listening_audio_transcode.dart';
import 'listening_catalog.dart';
import 'listening_transcript_models.dart';
import 'listening_transcript_parse.dart';
const String kListeningAiTranscriptCacheKey = 'listening_ai_transcript_cache';
const int kListeningAiTranscriptCacheMax = 60;
const Duration kListeningAiTranscriptFailureTtl = Duration(hours: 1);
const int kListeningAiMaxAudioBytes = 100 * 1024 * 1024;
const int kListeningAiChunkSeconds = 105;
const Duration kListeningAiAudioDownloadTimeout = Duration(minutes: 8);

/// 下载音频（真实默认 `ListeningAiTranscriptService.defaultDownloadAudio`；
/// 测试可注入）。返回本地临时文件路径；失败返回 null；文件过大抛
/// [ListeningAiAudioTooLargeException]。
typedef ListeningAiAudioDownloader = Future<String?> Function(
  String url,
  String destPath,
  ListeningAiTranscriptCancelToken cancel,
  void Function(int received, int? total) onProgress,
);

/// 调原生转码（真实默认 `ListeningAudioTranscodeService.transcode`；测试可注入）。
typedef ListeningAiTranscoder = Future<ListeningAudioTranscodeResult> Function(
  String inputPath,
  String outDir, {
  required String jobId,
  int chunkSeconds,
  ListeningAiTranscriptCancelToken? cancel,
});

/// 面板可直接注入的「启动一次 AI 转写」函数（widget 测试用假件）。
typedef ListeningAiTranscriptStarter = Future<ListeningAiTranscriptResult>
    Function(
  ListeningEpisode episode, {
  required Duration duration,
  required ListeningAiTranscriptCancelToken cancel,
  void Function(ListeningAiTranscriptProgress progress)? onProgress,
  bool force,
});

/// 费用预估文案（按官方刊例 0.78 元/小时、限时 5 折 0.39 元/小时，按秒计费）：
/// 只给量级区间，最后仍写「按用量计费」，不编准确价。
String aiTranscriptFeeEstimate(Duration duration) {
  if (duration <= Duration.zero) return '按用量计费（0.39–0.78 元/小时）';
  final double hours = duration.inSeconds / 3600.0;
  final double low = hours * 0.39;
  final double high = hours * 0.78;
  String f(double v) => v < 0.01 ? '<0.01' : v.toStringAsFixed(2);
  return '按用量计费，约 ¥${f(low)}–${f(high)}（0.39–0.78 元/小时）';
}

/// 面板可注入的「是否已配置 Key」判断（widget 测试用）。
typedef ListeningAiConfiguredCheck = bool Function();

enum ListeningAiTranscriptStage { downloading, transcoding, transcribing }

/// 一次 AI 转写的阶段进度（UI 显示「正在下载音频… / 正在转码… / 正在转写 2/9 段…」）。
class ListeningAiTranscriptProgress {
  const ListeningAiTranscriptProgress({
    required this.stage,
    this.done = 0,
    this.total = 0,
    this.fraction,
  });

  final ListeningAiTranscriptStage stage;
  final int done;
  final int total;
  final double? fraction;

  String get label {
    switch (stage) {
      case ListeningAiTranscriptStage.downloading:
        if (fraction != null && fraction! > 0) {
          return '正在下载这集音频… ${(fraction! * 100).round()}%';
        }
        return '正在下载这集音频…';
      case ListeningAiTranscriptStage.transcoding:
        return '正在转换音频格式…';
      case ListeningAiTranscriptStage.transcribing:
        if (total > 0) return '正在 AI 转写… $done / $total 段';
        return '正在 AI 转写…';
    }
  }
}

enum ListeningAiTranscriptFailure {
  notConfigured,
  cancelled,
  downloadFailed,
  audioTooLarge,
  transcodeFailed,
  asrFailed,
  emptyText,
  ioError;

  bool get cacheable =>
      this != notConfigured && this != cancelled && this != ioError;
}

/// 一次 AI 转写的结果。
class ListeningAiTranscriptResult {
  const ListeningAiTranscriptResult._({
    this.transcript,
    this.failure,
    this.message,
    this.fromCache = false,
  });

  const ListeningAiTranscriptResult.ok(
    ListeningTranscript transcript, {
    bool fromCache = false,
  }) : this._(transcript: transcript, fromCache: fromCache);

  const ListeningAiTranscriptResult.failed(
    ListeningAiTranscriptFailure failure,
    String message,
  ) : this._(failure: failure, message: message);

  final ListeningTranscript? transcript;
  final ListeningAiTranscriptFailure? failure;
  final String? message;
  final bool fromCache;

  bool get ok => transcript != null;
}

/// 下载到的音频超过上限（>100MB）——单独类型，好给人话。
class ListeningAiAudioTooLargeException implements Exception {
  const ListeningAiAudioTooLargeException([this.message = '这集音频文件太大']);
  final String message;
  @override
  String toString() => message;
}

/// 一块 ASR 返回文本 + 它的时间范围（秒）。
class AiTranscriptChunkText {
  const AiTranscriptChunkText({
    required this.text,
    required this.startSec,
    required this.durationSec,
  });

  final String text;
  final double startSec;
  final double durationSec;
}

/// 把每块文本按「块起点 + 块内权重比例 × 块时长」换算成句级比例（纯函数）。
///
/// 最后一句强制 `endFrac=1`；首句 `startFrac=0`（若块起点有偏差则夹回 0），
/// 保证 `activeTranscriptIndex` 首尾都能高亮到。
List<TranscriptSentence> buildAiTranscriptSentences(
  List<AiTranscriptChunkText> chunks,
  double totalDurationSec,
) {
  if (totalDurationSec <= 0) return const <TranscriptSentence>[];
  final List<TranscriptSentence> out = <TranscriptSentence>[];
  for (final AiTranscriptChunkText c in chunks) {
    final String text = c.text.trim();
    if (text.isEmpty) continue;
    final List<String> pieces = <String>[];
    for (final String s in splitTranscriptSentences(text)) {
      final String t = s.trim();
      if (t.isEmpty) continue;
      pieces.addAll(splitLongTranscriptSentence(t));
    }
    if (pieces.isEmpty) continue;
    final List<double> weights = <double>[
      for (final String p in pieces) transcriptSentenceWeight(p),
    ];
    final double sum = weights.fold<double>(0, (double a, double b) => a + b);
    if (sum <= 0) continue;
    double acc = 0;
    for (int i = 0; i < pieces.length; i++) {
      final double a = acc / sum;
      acc += weights[i];
      final double b = i == pieces.length - 1 ? 1.0 : acc / sum;
      double start =
          (c.startSec + a * c.durationSec) / totalDurationSec;
      double end = (c.startSec + b * c.durationSec) / totalDurationSec;
      start = start.clamp(0.0, 1.0);
      end = end.clamp(0.0, 1.0);
      if (end <= start) end = (start + 1e-4).clamp(0.0, 1.0);
      out.add(TranscriptSentence(text: pieces[i], startFrac: start, endFrac: end));
    }
  }
  if (out.isEmpty) return const <TranscriptSentence>[];
  out.first = TranscriptSentence(
    text: out.first.text,
    speaker: out.first.speaker,
    startFrac: 0,
    endFrac: out.first.endFrac,
  );
  final TranscriptSentence last = out.last;
  out[out.length - 1] = TranscriptSentence(
    text: last.text,
    speaker: last.speaker,
    startFrac: last.startFrac,
    endFrac: 1.0,
  );
  // 保证严格单调（块间时间戳偶尔抖动/取整）
  for (int i = 1; i < out.length; i++) {
    if (out[i].startFrac < out[i - 1].startFrac) {
      final TranscriptSentence s = out[i];
      out[i] = TranscriptSentence(
        text: s.text,
        speaker: s.speaker,
        startFrac: out[i - 1].startFrac,
        endFrac: s.endFrac < out[i - 1].startFrac ? 1.0 : s.endFrac,
      );
    }
  }
  return out;
}

class ListeningAiTranscriptEntry {
  const ListeningAiTranscriptEntry({
    this.transcript,
    this.failure,
    required this.at,
  });

  final ListeningTranscript? transcript;
  final ListeningAiTranscriptFailure? failure;
  final DateTime at;

  bool get isSuccess => transcript != null && transcript!.sentences.isNotEmpty;
  bool inCooldown(DateTime now) =>
      failure != null && now.difference(at) < kListeningAiTranscriptFailureTtl;
}

/// 容错解析 AI 转写缓存（纯函数）。
Map<String, ListeningAiTranscriptEntry> parseListeningAiTranscriptCache(
  Object? raw,
) {
  final Map<String, ListeningAiTranscriptEntry> out =
      <String, ListeningAiTranscriptEntry>{};
  if (raw is! Map) return out;
  raw.forEach((Object? key, Object? value) {
    final String k = (key ?? '').toString().trim();
    if (k.isEmpty || value is! Map) return;
    final Object? atRaw = value['at'];
    final int? ms = atRaw is int
        ? atRaw
        : (atRaw is num
              ? atRaw.toInt()
              : int.tryParse('${atRaw ?? ''}'.trim()));
    if (ms == null || ms <= 0) return;
    final DateTime at = DateTime.fromMillisecondsSinceEpoch(ms);
    final Object? rawSentences = value['sentences'];
    if (rawSentences is List) {
      final List<TranscriptSentence> ss = <TranscriptSentence>[];
      for (final Object? s in rawSentences) {
        final TranscriptSentence? parsed = TranscriptSentence.fromMap(s);
        if (parsed != null) ss.add(parsed);
      }
      if (ss.isNotEmpty) {
        out[k] = ListeningAiTranscriptEntry(
          at: at,
          transcript: ListeningTranscript(
            sentences: ss,
            sourceUrl: (value['audioUrl'] ?? '').toString().trim(),
            fetchedAt: at,
            aiGenerated: true,
          ),
        );
        return;
      }
    }
    final Object? reasonRaw = value['reason'];
    if (reasonRaw == null) return;
    final String reason = reasonRaw.toString().trim();
    if (reason.isEmpty) return;
    ListeningAiTranscriptFailure f = ListeningAiTranscriptFailure.asrFailed;
    for (final ListeningAiTranscriptFailure x
        in ListeningAiTranscriptFailure.values) {
      if (x.name == reason) f = x;
    }
    out[k] = ListeningAiTranscriptEntry(at: at, failure: f);
  });
  return out;
}

/// 封顶（纯函数）：按写入顺序丢最旧。
Map<String, ListeningAiTranscriptEntry> capListeningAiTranscriptCache(
  Map<String, ListeningAiTranscriptEntry> entries, {
  int max = kListeningAiTranscriptCacheMax,
}) {
  if (max <= 0) return <String, ListeningAiTranscriptEntry>{};
  if (entries.length <= max) {
    return Map<String, ListeningAiTranscriptEntry>.of(entries);
  }
  final List<MapEntry<String, ListeningAiTranscriptEntry>> all =
      entries.entries.toList();
  return <String, ListeningAiTranscriptEntry>{
    for (final MapEntry<String, ListeningAiTranscriptEntry> e
        in all.sublist(all.length - max))
      e.key: e.value,
  };
}
