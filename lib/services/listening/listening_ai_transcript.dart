/// 听力 AI 语音转写（v2.41）：公开文稿确实没有时，把**本集音频**转成文字。
///
/// 原则：
/// - 公开文稿永远第一优先（面板只在公开结果 `noTranscript` 时才走这里）；
/// - 只走用户已配的 DeepSeek 官方 ASR（`AsrService.transcribe`，只发官方
///   `POST /v1/tools/asr`）；**无 Key 不请求**，不编造；
/// - **不静默扣费**：面板先给一行确认按钮（按用量计费），点了才下载/转码/转写；
/// - 官方 ASR 只收 16-bit PCM WAV / Ogg Opus、≤8MiB、≤120s → 这里先下载本集
///   音频（临时文件，可取消），调 Android 原生转码（`listening_audio_transcode.dart`）
///   切成 ~105s 的 16k mono WAV 分块，再逐块 `transcribe`；每块文本按「块起始 +
///   块内朗读权重 × 块时长」换算成句级 `startFrac/endFrac`，合并进现有
///   `ListeningTranscript` 面板，来源标 `aiGenerated=true`（UI 显示「AI 转写」）；
/// - 成功缓存按集（长效，避免重复计费）；失败冷却 1h；成功/取消/切集 epoch 保护；
/// - **绝不抛**；任何失败都有中文人话；取消不算失败、不写冷却。
///
/// 模型/进度/缓存解析/句级映射在 `listening_ai_transcript_models.dart`（已 re-export）。
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path_provider/path_provider.dart';

import '../../config/constants.dart';
import '../voice/asr_service.dart';
import 'listening_ai_audio_download.dart';
import 'listening_ai_cancel.dart';
import 'listening_ai_transcript_models.dart';
import 'listening_audio_transcode.dart';
import 'listening_catalog.dart';
import 'listening_cover.dart' show ListeningCoverService;
import 'listening_transcript_models.dart';
import 'listening_transcript_parse.dart';

export 'listening_ai_audio_download.dart'
    show debugInjectAiDownloadDio, defaultDownloadAudio;
export 'listening_ai_cancel.dart';
export 'listening_ai_transcript_models.dart';
export 'listening_audio_transcode.dart';
class ListeningAiTranscriptService {
  ListeningAiTranscriptService._();

  static final Map<String, Future<ListeningAiTranscriptResult>> _inFlight =
      <String, Future<ListeningAiTranscriptResult>>{};

  @visibleForTesting
  static bool debugDisableWrites = false;

  static Box<dynamic>? get _box {
    try {
      return Hive.box(AppConstants.hiveBoxSettings);
    } catch (_) {
      return null;
    }
  }

  static String cacheKeyOf(String episodeId) =>
      ListeningCoverService.cacheKeyOf(episodeId);

  /// 当前有没有配 DeepSeek 官方 Key（= 能不能调 ASR）；不抛。
  static bool get configured {
    try {
      return AsrService.instance.configured;
    } catch (_) {
      return false;
    }
  }

  static Map<String, ListeningAiTranscriptEntry> _readCache() {
    final Box<dynamic>? box = _box;
    if (box == null) return <String, ListeningAiTranscriptEntry>{};
    try {
      return parseListeningAiTranscriptCache(
        box.get(kListeningAiTranscriptCacheKey),
      );
    } catch (_) {
      return <String, ListeningAiTranscriptEntry>{};
    }
  }

  /// 已缓存的 AI 转写（成功即长期有效）；没有 → null。
  static ListeningTranscript? cached(String episodeId) {
    final String key = cacheKeyOf(episodeId);
    if (key.isEmpty) return null;
    final ListeningAiTranscriptEntry? e = _readCache()[key];
    if (e == null || !e.isSuccess) return null;
    return e.transcript;
  }

  /// 失败是否还在冷却（1h）内。
  static bool inFailureCooldown(String episodeId, {DateTime? now}) {
    final String key = cacheKeyOf(episodeId);
    if (key.isEmpty) return false;
    final ListeningAiTranscriptEntry? e = _readCache()[key];
    if (e == null || e.isSuccess) return false;
    return e.inCooldown(now ?? DateTime.now());
  }

  /// 开始一次 AI 转写（面板在用户点确认后调用）。**绝不抛**。
  static Future<ListeningAiTranscriptResult> start(
    ListeningEpisode episode, {
    required Duration duration,
    required ListeningAiTranscriptCancelToken cancel,
    void Function(ListeningAiTranscriptProgress progress)? onProgress,
    ListeningAiAudioDownloader? downloadAudio,
    ListeningAiTranscoder? transcode,
    AsrService? asr,
    Directory? tempDir,
    DateTime? now,
    bool force = false,
  }) async {
    try {
      final String key = cacheKeyOf(episode.id);
      final DateTime at = now ?? DateTime.now();
      if (key.isNotEmpty && !force) {
        final ListeningAiTranscriptEntry? e = _readCache()[key];
        if (e != null) {
          if (e.isSuccess) {
            return ListeningAiTranscriptResult.ok(
              e.transcript!,
              fromCache: true,
            );
          }
          if (e.inCooldown(at)) {
            return const ListeningAiTranscriptResult.failed(
              ListeningAiTranscriptFailure.asrFailed,
              '上一次 AI 转写失败了，稍后再试（1 小时内不重复请求）',
            );
          }
        }
      }
      final AsrService asrService = asr ?? AsrService.instance;
      bool isConfigured;
      try {
        isConfigured = asrService.configured;
      } catch (_) {
        isConfigured = false;
      }
      if (!isConfigured) {
        return const ListeningAiTranscriptResult.failed(
          ListeningAiTranscriptFailure.notConfigured,
          '还没配置 DeepSeek API Key，AI 转写用不了',
        );
      }
      if (key.isNotEmpty) {
        final Future<ListeningAiTranscriptResult>? running = _inFlight[key];
        if (running != null) return running;
      }
      final Future<ListeningAiTranscriptResult> job = _run(
        episode: episode,
        key: key,
        duration: duration,
        at: at,
        cancel: cancel,
        onProgress: onProgress,
        downloadAudio: downloadAudio,
        transcode: transcode,
        asr: asrService,
        tempDir: tempDir,
      );
      if (key.isEmpty) return await job;
      _inFlight[key] = job;
      try {
        return await job;
      } finally {
        if (identical(_inFlight[key], job)) _inFlight.remove(key);
      }
    } catch (e) {
      debugPrint('ReadFlow AI 转写异常(按失败处理): $e');
      return const ListeningAiTranscriptResult.failed(
        ListeningAiTranscriptFailure.asrFailed,
        'AI 转写失败，稍后重试',
      );
    }
  }

  static Future<ListeningAiTranscriptResult> _run({
    required ListeningEpisode episode,
    required String key,
    required Duration duration,
    required DateTime at,
    required ListeningAiTranscriptCancelToken cancel,
    required void Function(ListeningAiTranscriptProgress progress)? onProgress,
    required ListeningAiAudioDownloader? downloadAudio,
    required ListeningAiTranscoder? transcode,
    required AsrService asr,
    required Directory? tempDir,
  }) async {
    final String url = episode.audioUrl.trim();
    if (url.isEmpty) {
      return const ListeningAiTranscriptResult.failed(
        ListeningAiTranscriptFailure.downloadFailed,
        '这一集没有音频地址，没法转写',
      );
    }
    Directory? workDir;
    final Set<String> tempFiles = <String>{};
    try {
      final String safe = key.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      if (tempDir != null) {
        workDir = Directory('${tempDir.path}${Platform.pathSeparator}ai_$safe');
      } else {
        final Directory base = await getTemporaryDirectory();
        workDir = Directory('${base.path}${Platform.pathSeparator}listening_ai${
            Platform.pathSeparator}$safe');
      }
      await workDir.create(recursive: true);
      // 清掉上次异常残留（同集）
      try {
        for (final FileSystemEntity x in workDir.listSync()) {
          try {
            x.deleteSync(recursive: true);
          } catch (_) {}
        }
      } catch (_) {}

      String ext = 'mp3';
      final Uri? u = Uri.tryParse(url);
      final String pathLow = (u?.path ?? '').toLowerCase();
      for (final String e in const <String>['mp3', 'm4a', 'aac', 'ogg', 'opus', 'wav']) {
        if (pathLow.endsWith('.$e')) {
          ext = e;
          break;
        }
      }
      final String audioPath =
          '${workDir.path}${Platform.pathSeparator}audio.$ext';
      tempFiles.add(audioPath);

      onProgress?.call(const ListeningAiTranscriptProgress(
        stage: ListeningAiTranscriptStage.downloading,
      ));
      String? got;
      try {
        got = await (downloadAudio ?? defaultDownloadAudio)(
          url,
          audioPath,
          cancel,
          (int received, int? total) {
            onProgress?.call(ListeningAiTranscriptProgress(
              stage: ListeningAiTranscriptStage.downloading,
              fraction: (total != null && total > 0)
                  ? (received / total).clamp(0.0, 1.0)
                  : null,
            ));
          },
        );
      } on ListeningAiAudioTooLargeException catch (e) {
        return _fail(key, ListeningAiTranscriptFailure.audioTooLarge,
            '${e.message}（>${kListeningAiMaxAudioBytes ~/ (1024 * 1024)}MB），暂时转不了', at);
      }
      if (cancel.isCancelled) {
        return const ListeningAiTranscriptResult.failed(
          ListeningAiTranscriptFailure.cancelled,
          '已取消',
        );
      }
      if (got == null) {
        return _fail(key, ListeningAiTranscriptFailure.downloadFailed,
            '这集音频下载失败（网络或地址不可用），稍后重试', at);
      }
      tempFiles.add(got);
      final File audioFile = File(got);
      if (!audioFile.existsSync() || audioFile.lengthSync() <= 0) {
        return _fail(key, ListeningAiTranscriptFailure.downloadFailed,
            '下载到的音频是空的，稍后重试', at);
      }
      if (audioFile.lengthSync() > kListeningAiMaxAudioBytes) {
        return _fail(key, ListeningAiTranscriptFailure.audioTooLarge,
            '这集音频文件太大（>${kListeningAiMaxAudioBytes ~/ (1024 * 1024)}MB），暂时转不了', at);
      }

      onProgress?.call(const ListeningAiTranscriptProgress(
        stage: ListeningAiTranscriptStage.transcoding,
      ));
      final String outDir = '${workDir.path}${Platform.pathSeparator}wav';
      final String jobId = 'ai_${safe}_${at.millisecondsSinceEpoch}';
      final ListeningAiTranscoder transcodeFn = transcode ?? _defaultTranscode;
      final ListeningAudioTranscodeResult tr = await transcodeFn(
        got,
        outDir,
        jobId: jobId,
        chunkSeconds: kListeningAiChunkSeconds,
        cancel: cancel,
      );
      if (cancel.isCancelled || tr.cancelled) {
        return const ListeningAiTranscriptResult.failed(
          ListeningAiTranscriptFailure.cancelled,
          '已取消',
        );
      }
      if (!tr.ok || tr.chunks.isEmpty) {
        return _fail(
          key,
          ListeningAiTranscriptFailure.transcodeFailed,
          (tr.message ?? '').trim().isEmpty
              ? '这集音频转码失败，稍后重试'
              : tr.message!.trim(),
          at,
        );
      }
      for (final ListeningAudioChunk c in tr.chunks) {
        tempFiles.add(c.path);
      }

      final double totalSec = duration.inMilliseconds > 0
          ? duration.inMilliseconds / 1000.0
          : (tr.totalDurationSec > 0
              ? tr.totalDurationSec
              : tr.chunks.last.startSec + tr.chunks.last.durationSec);
      final List<AiTranscriptChunkText> pieces = <AiTranscriptChunkText>[];
      final int n = tr.chunks.length;
      for (int i = 0; i < n; i++) {
        if (cancel.isCancelled) {
          return const ListeningAiTranscriptResult.failed(
            ListeningAiTranscriptFailure.cancelled,
            '已取消',
          );
        }
        onProgress?.call(ListeningAiTranscriptProgress(
          stage: ListeningAiTranscriptStage.transcribing,
          done: i,
          total: n,
        ));
        final ListeningAudioChunk c = tr.chunks[i];
        AsrResult r;
        try {
          r = await asr.transcribe(File(c.path), language: 'en');
        } catch (e) {
          r = AsrResult(ok: false, note: '语音识别请求失败：$e');
        }
        if (cancel.isCancelled) {
          return const ListeningAiTranscriptResult.failed(
            ListeningAiTranscriptFailure.cancelled,
            '已取消',
          );
        }
        if (!r.ok) {
          return _fail(
            key,
            ListeningAiTranscriptFailure.asrFailed,
            (r.note ?? '').trim().isEmpty
                ? 'AI 转写失败，稍后重试'
                : r.note!.trim(),
            at,
          );
        }
        final String text = r.text.trim();
        if (text.isNotEmpty) {
          pieces.add(AiTranscriptChunkText(
            text: text,
            startSec: c.startSec,
            durationSec: c.durationSec,
          ));
        }
      }
      onProgress?.call(ListeningAiTranscriptProgress(
        stage: ListeningAiTranscriptStage.transcribing,
        done: n,
        total: n,
      ));
      if (cancel.isCancelled) {
        return const ListeningAiTranscriptResult.failed(
          ListeningAiTranscriptFailure.cancelled,
          '已取消',
        );
      }
      final List<TranscriptSentence> sentences =
          buildAiTranscriptSentences(pieces, totalSec);
      if (sentences.isEmpty) {
        return _fail(key, ListeningAiTranscriptFailure.emptyText,
            'AI 没有转出文字，稍后重试', at);
      }
      final ListeningTranscript transcript = ListeningTranscript(
        sentences: sentences,
        sourceUrl: url,
        fetchedAt: at,
        estimated: true,
        aiGenerated: true,
      );
      await _writeSuccess(key, transcript);
      return ListeningAiTranscriptResult.ok(transcript);
    } catch (e) {
      debugPrint('ReadFlow AI 转写失败: $e');
      return _fail(key, ListeningAiTranscriptFailure.asrFailed,
          'AI 转写失败：${_short(e)}', at);
    } finally {
      // 临时音频/分块用完即删（缓存只在 Hive 里留句子；不占用户存储）
      for (final String p in tempFiles) {
        try {
          final File f = File(p);
          if (f.existsSync()) f.deleteSync();
        } catch (_) {}
      }
      try {
        if (workDir != null && workDir.existsSync()) {
          workDir.deleteSync(recursive: true);
        }
      } catch (_) {}
    }
  }

  static Future<ListeningAudioTranscodeResult> _defaultTranscode(
    String inputPath,
    String outDir, {
    required String jobId,
    int chunkSeconds = kListeningAiChunkSeconds,
    ListeningAiTranscriptCancelToken? cancel,
  }) =>
      ListeningAudioTranscodeService.transcode(
        inputPath,
        outDir,
        jobId: jobId,
        chunkSeconds: chunkSeconds,
        cancel: cancel,
      );

  static Future<ListeningAiTranscriptResult> _fail(
    String key,
    ListeningAiTranscriptFailure failure,
    String message,
    DateTime at,
  ) async {
    if (failure.cacheable) await _writeFailure(key, failure, at);
    return ListeningAiTranscriptResult.failed(failure, message);
  }

  static Future<void> _writeSuccess(
    String key,
    ListeningTranscript transcript,
  ) async {
    if (key.isEmpty || debugDisableWrites) return;
    final Box<dynamic>? box = _box;
    if (box == null) return;
    try {
      final Map<String, ListeningAiTranscriptEntry> next = _readCache()
        ..remove(key)
        ..[key] = ListeningAiTranscriptEntry(
          at: transcript.fetchedAt,
          transcript: transcript,
        );
      final Map<String, ListeningAiTranscriptEntry> capped =
          capListeningAiTranscriptCache(next);
      await box.put(kListeningAiTranscriptCacheKey, <String, Object?>{
        for (final MapEntry<String, ListeningAiTranscriptEntry> e
            in capped.entries)
          e.key: <String, Object?>{
            'at': e.value.at.millisecondsSinceEpoch,
            'audioUrl': e.value.transcript?.sourceUrl ?? '',
            'sentences': <Map<String, Object?>>[
              for (final TranscriptSentence s
                  in e.value.transcript?.sentences ?? const <TranscriptSentence>[])
                s.toMap(),
            ],
          },
      });
    } catch (e) {
      debugPrint('ReadFlow 写 AI 转写缓存失败(当没缓存): $e');
    }
  }

  static Future<void> _writeFailure(
    String key,
    ListeningAiTranscriptFailure failure,
    DateTime at,
  ) async {
    if (key.isEmpty || debugDisableWrites) return;
    final Box<dynamic>? box = _box;
    if (box == null) return;
    try {
      final Map<String, ListeningAiTranscriptEntry> next = _readCache()
        ..remove(key)
        ..[key] = ListeningAiTranscriptEntry(at: at, failure: failure);
      final Map<String, ListeningAiTranscriptEntry> capped =
          capListeningAiTranscriptCache(next);
      await box.put(kListeningAiTranscriptCacheKey, <String, Object?>{
        for (final MapEntry<String, ListeningAiTranscriptEntry> e
            in capped.entries)
          e.key: e.value.isSuccess
              ? <String, Object?>{
                  'at': e.value.at.millisecondsSinceEpoch,
                  'audioUrl': e.value.transcript?.sourceUrl ?? '',
                  'sentences': <Map<String, Object?>>[
                    for (final TranscriptSentence s
                        in e.value.transcript!.sentences)
                      s.toMap(),
                  ],
                }
              : <String, Object?>{
                  'at': e.value.at.millisecondsSinceEpoch,
                  'reason': e.value.failure?.name ?? 'asrFailed',
                },
      });
    } catch (e) {
      debugPrint('ReadFlow 写 AI 转写失败缓存失败: $e');
    }
  }

  static String _short(Object? e) {
    final String s = '$e'.replaceAll(RegExp(r'\s+'), ' ').trim();
    return s.length > 100 ? '${s.substring(0, 100)}…' : s;
  }

  @visibleForTesting
  static Future<void> clearAllForTest() async {
    _inFlight.clear();
    final Box<dynamic>? box = _box;
    if (box == null) return;
    try {
      await box.delete(kListeningAiTranscriptCacheKey);
    } catch (_) {}
  }
}
