/// 听力 AI 转写：Android 原生音频转码通道（v2.41，零第三方依赖）。
///
/// 为什么需要：DeepSeek 官方 ASR 只收 **16-bit PCM WAV / Ogg Opus、≤8MiB、
/// ≤120 秒**，而播客源基本都是 MP3/M4A 长音频（几十分钟、十几 MB）。
/// 所以先用 Kotlin `MediaExtractor + MediaCodec` 解码 → 降混 mono → 重采样
/// 16kHz → 每 ~105 秒写一个带标准 WAV 头的分块（约 3.36MB < 8MiB），
/// 再逐块送 `AsrService.transcribe`。
///
/// 原生通道：`MethodChannel("app/listening_transcode")`
/// - `transcode` args `{jobId, path, outDir, chunkSeconds}` →
///   `{ok, jobId, chunks:[{path,startSec,durationSec,bytes}], totalDurationSec,
///    sampleRate, channels, codec}` 或 `{ok:false, jobId, code, message}`（人话）
/// - `cancel` args `{jobId}` → `{ok, cancelled}`
///
/// 本文件只做通道封装/解析；**绝不抛**（失败给人话 code+message），
/// 原生不支持的编码（如 AVD 没解码器）会返回 `unsupported_format`/`decode_failed`。
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'listening_ai_cancel.dart';

/// 原生转码通道名（Kotlin: `ListeningTranscodeChannel.kt`）。
const MethodChannel kListeningTranscodeChannel =
    MethodChannel('app/listening_transcode');

/// 一个 WAV 分块：16k / mono / 16-bit PCM，带 44 字节标准头。
class ListeningAudioChunk {
  const ListeningAudioChunk({
    required this.path,
    required this.startSec,
    required this.durationSec,
    required this.bytes,
  });

  final String path;
  final double startSec;
  final double durationSec;
  final int bytes;

  Map<String, Object?> toMap() => <String, Object?>{
        'path': path,
        'startSec': startSec,
        'durationSec': durationSec,
        'bytes': bytes,
      };
}

/// 一次转码的结果（**不抛**）：成功有 chunks，失败有 code/message。
class ListeningAudioTranscodeResult {
  const ListeningAudioTranscodeResult._({
    required this.ok,
    this.cancelled = false,
    this.chunks = const <ListeningAudioChunk>[],
    this.totalDurationSec = 0,
    this.code,
    this.message,
    this.codec,
  });

  const ListeningAudioTranscodeResult.success({
    required List<ListeningAudioChunk> chunks,
    required double totalDurationSec,
    String? codec,
  }) : this._(
          ok: true,
          chunks: chunks,
          totalDurationSec: totalDurationSec,
          codec: codec,
        );

  const ListeningAudioTranscodeResult.failed({
    required String code,
    required String message,
    bool cancelled = false,
  }) : this._(ok: false, code: code, message: message, cancelled: cancelled);

  final bool ok;
  final bool cancelled;
  final List<ListeningAudioChunk> chunks;
  final double totalDurationSec;
  final String? code;
  final String? message;
  final String? codec;
}

/// 解析原生返回的 Map（纯函数，容错：坏字段跳过、类型不对当空）。
ListeningAudioTranscodeResult parseTranscodeResult(Object? raw, {String? jobId}) {
  if (raw is! Map) {
    return const ListeningAudioTranscodeResult.failed(
      code: 'decode_failed',
      message: '转码没有返回结果，稍后重试',
    );
  }
  final bool ok = raw['ok'] == true;
  final String code = (raw['code'] ?? '').toString();
  final String message = (raw['message'] ?? '').toString();
  if (!ok) {
    return ListeningAudioTranscodeResult.failed(
      code: code.isEmpty ? 'decode_failed' : code,
      message: message.isEmpty ? '这集音频转码失败，稍后重试' : message,
      cancelled: code == 'cancelled',
    );
  }
  final List<ListeningAudioChunk> chunks = <ListeningAudioChunk>[];
  final Object? rawChunks = raw['chunks'];
  if (rawChunks is List) {
    for (final Object? c in rawChunks) {
      if (c is! Map) continue;
      final String path = (c['path'] ?? '').toString().trim();
      if (path.isEmpty) continue;
      final double start = _d(c['startSec']);
      final double dur = _d(c['durationSec']);
      final int bytes = _i(c['bytes']);
      chunks.add(ListeningAudioChunk(
        path: path,
        startSec: start < 0 ? 0 : start,
        durationSec: dur < 0 ? 0 : dur,
        bytes: bytes < 0 ? 0 : bytes,
      ));
    }
  }
  final double total = _d(raw['totalDurationSec']);
  if (chunks.isEmpty) {
    return const ListeningAudioTranscodeResult.failed(
      code: 'empty_audio',
      message: '这集音频没转出声音（可能没有音频轨），换一集试试',
    );
  }
  return ListeningAudioTranscodeResult._(
    ok: true,
    chunks: chunks,
    totalDurationSec: total > 0 ? total : chunks.last.startSec + chunks.last.durationSec,
    codec: (raw['codec'] ?? '').toString(),
  );
}

double _d(Object? v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v) ?? 0;
  return 0;
}

int _i(Object? v) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v) ?? 0;
  return 0;
}

/// 读 WAV 头（纯函数，给探针/测试验头用）：返回 sampleRate/channels/bits/dataBytes/valid。
///
/// [b] 可以是整个文件，也可以只传前 44 字节头——只传头时必须给 [totalBytes]
/// （文件总字节数），否则无法校验 `data` 长度与文件是否一致（探针曾经只传头 →
/// valid 恒 false，已修）。
Map<String, Object?> wavHeaderInfo(List<int> b, {int? totalBytes}) {
  if (b.length < 44) return <String, Object?>{'valid': false};
  String tag(int o) => String.fromCharCodes(b.sublist(o, o + 4));
  int u32(int o) => b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24);
  int u16(int o) => b[o] | (b[o + 1] << 8);
  final bool riff = tag(0) == 'RIFF' && tag(8) == 'WAVE' && tag(12) == 'fmt ';
  final int audioFormat = u16(20);
  final int channels = u16(22);
  final int sampleRate = u32(24);
  final int bits = u16(34);
  final int dataLen = u32(40);
  final int full = totalBytes ?? b.length;
  final bool valid = riff &&
      audioFormat == 1 &&
      channels == 1 &&
      sampleRate == 16000 &&
      bits == 16 &&
      dataLen == full - 44;
  return <String, Object?>{
    'valid': valid,
    'audioFormat': audioFormat,
    'channels': channels,
    'sampleRate': sampleRate,
    'bits': bits,
    'dataBytes': dataLen,
    'durationSec': sampleRate > 0 && bits == 16 && channels == 1
        ? dataLen / (sampleRate * channels * (bits ~/ 8))
        : 0.0,
  };
}

class ListeningAudioTranscodeService {
  ListeningAudioTranscodeService._();

  /// 调原生把 [inputPath] 解成 16k/mono WAV 分块；可取消；**不抛**。
  static Future<ListeningAudioTranscodeResult> transcode(
    String inputPath,
    String outDir, {
    required String jobId,
    int chunkSeconds = 105,
    ListeningAiTranscriptCancelToken? cancel,
  }) async {
    if (!Platform.isAndroid) {
      return const ListeningAudioTranscodeResult.failed(
        code: 'unsupported',
        message: 'AI 转写目前只在 Android 上可用',
      );
    }
    try {
      cancel?.addListener(() => unawaited(cancelJob(jobId)));
      final Object? raw = await kListeningTranscodeChannel.invokeMethod<Object?>(
        'transcode',
        <String, Object?>{
          'jobId': jobId,
          'path': inputPath,
          'outDir': outDir,
          'chunkSeconds': chunkSeconds,
        },
      );
      return parseTranscodeResult(raw, jobId: jobId);
    } on MissingPluginException {
      return const ListeningAudioTranscodeResult.failed(
        code: 'unsupported',
        message: '当前版本没有音频转码通道（需要 Android 正式包）',
      );
    } on PlatformException catch (e) {
      return ListeningAudioTranscodeResult.failed(
        code: e.code,
        message: (e.message ?? '').trim().isEmpty
            ? '这集音频转码失败，稍后重试'
            : e.message!.trim(),
      );
    } catch (e) {
      return ListeningAudioTranscodeResult.failed(
        code: 'decode_failed',
        message: '这集音频转码失败：${'$e'.length > 80 ? '${'$e'.substring(0, 80)}…' : '$e'}',
      );
    }
  }

  /// 取消当前转码 job（尽力而为，不抛）。
  static Future<void> cancelJob(String jobId) async {
    try {
      await kListeningTranscodeChannel.invokeMethod<Object?>(
        'cancel',
        <String, Object?>{'jobId': jobId},
      );
    } catch (_) {}
  }
}
