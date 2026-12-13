import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:just_audio/just_audio.dart';

/// 系统 TTS 后端(v2.32 从旧 `TtsService` 原样搬出来,行为不变)。
///
/// 抽成抽象类是为了**可测**:单测注入假后端,断言"DeepSeek 失败时回退系统",
/// 既不用真设备语音引擎,也不会真的出声。
abstract class SystemTtsBackend {
  /// 朗读;返回是否成功启动。失败不抛异常(调用方降级/提示)。
  Future<bool> speak(String text, {String? language, double rate = 0.5});

  Future<void> stop();

  Future<void> dispose();
}

/// flutter_tts 实现:懒初始化,首次朗读才创建引擎。
/// 引擎缺失/初始化失败 → 静默返回 false,绝不让一个语音引擎拖垮词条页面。
class FlutterTtsBackend implements SystemTtsBackend {
  FlutterTts? _tts;
  bool _initFailed = false;

  /// 引擎默认语言(en-US):"跟随系统"档位改语言失败时靠它兜底
  static const String defaultLanguage = 'en-US';

  Future<FlutterTts?> _ensure() async {
    if (_tts != null) return _tts;
    if (_initFailed) return null;
    try {
      final tts = FlutterTts();
      await tts.setLanguage(defaultLanguage);
      await tts.setSpeechRate(0.5);
      await tts.setPitch(1.0);
      _tts = tts;
      return tts;
    } catch (e) {
      _initFailed = true;
      debugPrint('ReadFlow 系统语音引擎不可用: $e');
      return null;
    }
  }

  @override
  Future<bool> speak(String text, {String? language, double rate = 0.5}) async {
    final t = text.trim();
    if (t.isEmpty) return false;
    final tts = await _ensure();
    if (tts == null) return false;
    try {
      try {
        await tts.setLanguage(language ?? defaultLanguage);
      } catch (_) {
        // 部分引擎不支持目标口音:让它用默认声音念出来,总好过"点了没反应"
      }
      try {
        await tts.setSpeechRate(rate);
      } catch (_) {}
      await tts.stop();
      final result = await tts.speak(t);
      return result == 1;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _tts?.stop();
    } catch (_) {}
  }

  @override
  Future<void> dispose() async {
    await stop();
    _tts = null;
  }
}

/// 本地音频播放后端(DeepSeek 语音:拿到 mp3 落盘后播放)。
///
/// 为什么不用 `AudioService`(听力用的那个):那个门面只接受 http 地址且是
/// 全 App 单例 —— TTS 句子/单词不该抢占听力播放器,也不能被听力播放器打断。
abstract class VoiceAudioPlayer {
  /// 播放本地文件;失败抛异常(由 VoiceService 捕获并降级)
  /// 播放前设置倍速（慢速朗读靠它，DeepSeek TTS 本身不支持调语速）
  Future<void> setSpeed(double speed);

  Future<void> playFile(String path);

  Future<void> stop();

  Future<void> dispose();
}

/// just_audio 实现:独立播放器 + 一次性的"语音内容"音频会话(接电话时让路)。
class JustAudioVoicePlayer implements VoiceAudioPlayer {
  AudioPlayer? _player;
  bool _sessionConfigured = false;

  AudioPlayer get _p => _player ??= AudioPlayer();

  Future<void> _ensureSession() async {
    if (_sessionConfigured) return;
    _sessionConfigured = true;
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.speech());
    } catch (e) {
      debugPrint('ReadFlow 语音会话配置失败(忽略): $e');
    }
  }

  @override
  Future<void> setSpeed(double speed) async {
    await _p.setSpeed(speed);
  }

  @override
  Future<void> playFile(String path) async {
    await _ensureSession();
    final file = await _p.setFilePath(path);
    if (file == null) throw Exception('音频文件打不开');
    // just_audio 的 play() future 到"播完"才完成;这里只要它开始出声
    unawaited(_p.play().catchError((Object _) {}));
  }

  @override
  Future<void> stop() async {
    try {
      await _player?.stop();
    } catch (_) {}
  }

  @override
  Future<void> dispose() async {
    await _player?.dispose();
    _player = null;
  }
}

/// 一次 HTTP 响应(只取语音接口关心的三样)
class TtsHttpResponse {
  const TtsHttpResponse({
    required this.statusCode,
    required this.bytes,
    this.contentType,
  });

  final int statusCode;
  final List<int> bytes;
  final String? contentType;
}

/// 发一次 POST;可注入,单测用假实现统计请求次数(不联网)。
typedef TtsHttpPost = Future<TtsHttpResponse> Function({
  required Uri uri,
  required String apiKey,
  required Map<String, dynamic> body,
});

/// Dio 实现:沿用项目现有依赖(不加包)。
///
/// `response_format: mp3` 所以按字节收;`validateStatus` 全放行 ——
/// 4xx/5xx 由业务层翻成人话("Key 被拒绝 / 接口不存在"),而不是抛 DioException。
class DioTtsHttp {
  DioTtsHttp([Dio? dio])
      : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              sendTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 25),
            ));

  final Dio _dio;

  Future<TtsHttpResponse> post({
    required Uri uri,
    required String apiKey,
    required Map<String, dynamic> body,
  }) async {
    try {
      final res = await _dio.post<dynamic>(
        uri.toString(),
        data: body,
        options: Options(
          responseType: ResponseType.bytes,
          validateStatus: (_) => true,
          headers: <String, String>{
            'Authorization': 'Bearer $apiKey',
            'Content-Type': 'application/json',
          },
        ),
      );
      return TtsHttpResponse(
        statusCode: res.statusCode ?? 0,
        bytes: _asBytes(res.data),
        contentType: res.headers.value('content-type'),
      );
    } on DioException catch (e) {
      // 有些端点会在非 2xx 时直接抛异常;有响应体就当 HTTP 状态返回,
      // 没有就是网络层问题(交给上层降级系统发音)。
      final res = e.response;
      if (res != null) {
        return TtsHttpResponse(
          statusCode: res.statusCode ?? 0,
          bytes: _asBytes(res.data),
          contentType: res.headers.value('content-type'),
        );
      }
      rethrow;
    }
  }

  void close() => _dio.close(force: true);

  static List<int> _asBytes(Object? data) {
    if (data is List<int>) return data;
    if (data is List) return data.whereType<int>().toList();
    return const <int>[];
  }
}
