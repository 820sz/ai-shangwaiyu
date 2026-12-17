/// 听力 AI 转写：默认音频下载器（流式到临时文件、带上限/取消/进度；v2.41）。
///
/// 从 `listening_ai_transcript.dart` 拆出（service 保持 <20KB）；调用方仍只
/// import `listening_ai_transcript.dart`（已 re-export）。
library;

import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;

import '../material_cover_backfill.dart' show kCoverFetchUserAgent;
import 'listening_ai_cancel.dart';
import 'listening_ai_transcript_models.dart';

Dio? _dio;

/// 测试注入下载 Dio 替身（默认下载不联网）。
@visibleForTesting
void debugInjectAiDownloadDio(Dio? dio) => _dio = dio;

Dio _client() {
  final Dio? injected = _dio;
  if (injected != null) return injected;
  _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(seconds: 60),
      followRedirects: true,
      maxRedirects: 5,
    ),
  );
  return _dio!;
}

/// 默认下载这集音频到临时文件（流式、带上限/取消/进度；**不抛**，过大抛
/// [ListeningAiAudioTooLargeException]）。
Future<String?> defaultDownloadAudio(
  String url,
  String destPath,
  ListeningAiTranscriptCancelToken cancel,
  void Function(int received, int? total) onProgress,
) async {
  final CancelToken dioCancel = CancelToken();
  cancel.addListener(() {
    if (!dioCancel.isCancelled) dioCancel.cancel('cancelled');
  });
  IOSink? sink;
  File? file;
  try {
    file = File(destPath);
    await file.parent.create(recursive: true);
    final Response<ResponseBody> resp = await _client().get<ResponseBody>(
      url,
      cancelToken: dioCancel,
      options: Options(
        responseType: ResponseType.stream,
        followRedirects: true,
        maxRedirects: 5,
        receiveTimeout: const Duration(seconds: 60),
        headers: <String, String>{
          'User-Agent': kCoverFetchUserAgent,
          'Accept': 'audio/*,*/*;q=0.8',
        },
        validateStatus: (int? s) => s != null && s >= 200 && s < 300,
      ),
    ).timeout(kListeningAiAudioDownloadTimeout);
    final ResponseBody? body = resp.data;
    if (body == null) return null;
    final int? total = int.tryParse(
      (resp.headers.value(Headers.contentLengthHeader) ?? '').trim(),
    );
    if (total != null && total > kListeningAiMaxAudioBytes) {
      throw const ListeningAiAudioTooLargeException();
    }
    sink = file.openWrite();
    int received = 0;
    await for (final List<int> chunk in body.stream) {
      if (cancel.isCancelled) break;
      received += chunk.length;
      if (received > kListeningAiMaxAudioBytes) {
        throw const ListeningAiAudioTooLargeException();
      }
      sink.add(chunk);
      onProgress(received, total);
    }
    await sink.flush();
    await sink.close();
    sink = null;
    if (cancel.isCancelled) {
      try {
        if (file.existsSync()) file.deleteSync();
      } catch (_) {}
      return null;
    }
    return file.path;
  } on ListeningAiAudioTooLargeException {
    try {
      await sink?.close();
    } catch (_) {}
    try {
      if (file != null && file.existsSync()) file.deleteSync();
    } catch (_) {}
    rethrow;
  } catch (e) {
    if (!(e is DioException && e.type == DioExceptionType.cancel)) {
      debugPrint('ReadFlow 下载听力音频失败: ${_short(e)}');
    }
    try {
      await sink?.close();
    } catch (_) {}
    try {
      if (file != null && file.existsSync()) file.deleteSync();
    } catch (_) {}
    return null;
  }
}

String _short(Object? e) {
  final String s = '$e'.replaceAll(RegExp(r'\s+'), ' ').trim();
  return s.length > 100 ? '${s.substring(0, 100)}…' : s;
}
