/// 语音转文字(ASR) —— v2.33 跟读 / 语音输入。
///
/// ## 接口假设（可配置，不写死）
/// 按 OpenAI 兼容的 `POST {baseUrl}{asrPath}`,multipart 表单：
/// `file`(音频文件) + `model` + `language` + `response_format=json`,
/// 返回 `{"text": "..."}`。
///
/// - `baseUrl` / `apiKey` 沿用用户在「API 设置」里给 DeepSeek 配的那一份；
/// - `asrPath` 与 `asrModel` **不写死**（DeepSeek 的实际端点/模型名以你账号为准）：
///   默认 path 取 `/audio/transcriptions`，模型名默认为空 = 未配置；
///   两个值都能在 Hive(`voice_asr_model` / `voice_asr_path`)里改，
///   也可以像 TTS 一样以后加进设置页。
/// - 未配置 / 网络失败 / 返回不是 JSON → 一律返回 [AsrResult.ok=false] + 人话，
///   **绝不抛异常**：跟读是附加练习，不能把主流程拖崩。
library;

import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../config/constants.dart';
import 'voice_config.dart';

/// 一次转写结果
class AsrResult {
  const AsrResult({
    required this.ok,
    this.text = '',
    this.note,
  });

  final bool ok;

  /// 转写文本(ok 时非空;失败为空串)
  final String text;

  /// 失败原因/降级说明(人话)
  final String? note;

  static const AsrResult notConfigured = AsrResult(
    ok: false,
    note: '还没配置 DeepSeek API Key:去「API 设置」填上 Key,语音识别就能用',
  );
}

/// 一次 HTTP 响应（只取转写关心的两样；可注入，单测不联网）
class AsrHttpResponse {
  const AsrHttpResponse({required this.statusCode, required this.body});

  final int statusCode;
  final String body;
}

/// 发一次 multipart 转写；可注入假实现统计请求次数
typedef AsrHttpPost = Future<AsrHttpResponse> Function({
  required Uri uri,
  required String apiKey,
  required String filePath,
  required String model,
  required String language,
});

class AsrService {
  AsrService({VoiceConfig Function()? config, AsrHttpPost? http})
      : _loadConfig = config ?? VoiceConfig.load,
        _httpPost = http;

  static AsrService? _instance;

  /// 生产单例(懒创建:模块加载时不碰 Hive)
  static AsrService get instance => _instance ??= AsrService();

  static const String keyAsrModel = 'voice_asr_model';
  static const String keyAsrPath = 'voice_asr_path';
  /// DeepSeek 语音识别端点（官方文档：POST /v1/tools/asr，multipart 的 file 字段）
  static const String defaultAsrPath = '/v1/tools/asr';

  final VoiceConfig Function() _loadConfig;
  final AsrHttpPost? _httpPost;

  /// 当前配置能不能转写（设置页/界面据此显示"可用/未配置"）
  /// 识别只要 Key（官方接口没有 model 字段）—— 配了 DeepSeek Key 就能用
  bool get configured => _apiKey().isNotEmpty;

  String _model() => _hiveGet(keyAsrModel)?.toString().trim() ?? '';

  String _path() {
    final String p = _hiveGet(keyAsrPath)?.toString().trim() ?? '';
    if (p.isEmpty) return defaultAsrPath;
    return p.startsWith('/') ? p : '/$p';
  }

  String _apiKey() {
    try {
      return (_loadConfig().apiKey ?? '').trim();
    } catch (_) {
      return '';
    }
  }

  String _baseUrl() {
    try {
      final String b = (_loadConfig().baseUrl ?? '').trim();
      if (b.isNotEmpty) return b.endsWith('/') ? b.substring(0, b.length - 1) : b;
    } catch (_) {}
    return 'https://api.deepseek.com';
  }

  /// 当前档位的一句话（界面/日志用）
  String get engineLabel {
    if (!configured) return '未配置语音识别';
    return '语音识别 · ${_model()}';
  }

  /// 转写一个音频文件。[language] 用 BCP-47（'en' / 'zh'）。
  Future<AsrResult> transcribe(File file, {String language = 'en'}) async {
    final String key = _apiKey();
    final String model = _model();
    if (key.isEmpty) return AsrResult.notConfigured;
    if (!file.existsSync()) {
      return const AsrResult(ok: false, note: '录音文件不见了,再录一次');
    }
    final int size = file.lengthSync();
    if (size <= 0) {
      return const AsrResult(ok: false, note: '录音是空的,再录一次');
    }
    // 单个文件上限 8MB（一分钟 32kbps ≈ 240KB，8MB 足够 30 分钟）
    if (size > 8 * 1024 * 1024) {
      return const AsrResult(ok: false, note: '录音太长(>8MB),说短一点再试');
    }
    final Uri uri = Uri.parse('${_baseUrl()}${_path()}');
    try {
      final AsrHttpResponse resp = await (_httpPost ?? _dioPost)(
        uri: uri,
        apiKey: key,
        filePath: file.path,
        model: model,
        language: language,
      );
      return fromResponse(resp);
    } catch (e) {
      debugPrint('ReadFlow 语音识别失败(已降级): $e');
      return const AsrResult(ok: false, note: '语音识别请求失败,检查网络再试');
    }
  }

  /// 把 HTTP 响应翻成结果（纯函数，可单测）
  static AsrResult fromResponse(AsrHttpResponse resp) {
    final int code = resp.statusCode;
    if (code == 401 || code == 403) {
      return const AsrResult(
          ok: false, note: '语音识别 Key 被拒绝:检查 API 设置里的 Key');
    }
    if (code == 404) {
      return const AsrResult(
          ok: false, note: '语音识别端点不存在:检查设置里的识别路径/模型名');
    }
    if (code < 200 || code >= 300) {
      return AsrResult(ok: false, note: '语音识别返回 HTTP $code,稍后再试');
    }
    final String? text = parseText(resp.body);
    if (text == null || text.trim().isEmpty) {
      return const AsrResult(
          ok: false, note: '这次没听清(返回里没有文字),再说一遍');
    }
    return AsrResult(ok: true, text: text.trim());
  }

  /// 从响应体里抠出转写文本：标准 `{"text": ...}`；也兼容
  /// `{"data":{"text":...}}`、`{"result":[...]}`、纯文本。
  static String? parseText(String body) {
    final String raw = body.trim();
    if (raw.isEmpty) return null;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is String) return decoded;
      if (decoded is Map) {
        final Object? t = decoded['text'] ?? decoded['transcript'];
        if (t is String) return t;
        final Object? data = decoded['data'];
        if (data is Map) {
          final Object? dt = data['text'] ?? data['transcript'];
          if (dt is String) return dt;
        }
        final Object? result = decoded['result'];
        if (result is String) return result;
        if (result is List && result.isNotEmpty && result.first is Map) {
          final Object? rt = (result.first as Map)['text'];
          if (rt is String) return rt;
        }
        // 没有已知字段:如果整个对象只有一句长值,宁可当文本用
        if (decoded.length == 1) {
          final Object? only = decoded.values.first;
          if (only is String && only.trim().isNotEmpty) return only;
        }
        return null;
      }
      return null;
    } catch (_) {
      // 不是 JSON：有些兼容端点直接回纯文本
      return raw.length > 2000 ? raw.substring(0, 2000) : raw;
    }
  }

  Future<AsrHttpResponse> _dioPost({
    required Uri uri,
    required String apiKey,
    required String filePath,
    required String model,
    required String language,
  }) async {
    final Dio dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(seconds: 60),
      validateStatus: (_) => true,
      headers: <String, String>{
        'Authorization': 'Bearer $apiKey',
        'User-Agent': 'ReadFlow/2.33 (personal study)',
      },
    ));
    // 官方接口只认 multipart 的 file 字段（16 位 PCM WAV 或 Ogg Opus，≤8MiB/≤120s），
    // 多塞 model/language 反而是未定义行为，这里只发 file。
    final FormData form = FormData.fromMap(<String, Object?>{
      'file': await MultipartFile.fromFile(filePath, filename: 'audio.wav'),
    });
    final Response<dynamic> resp = await dio.postUri<dynamic>(uri, data: form);
    final Object? data = resp.data;
    return AsrHttpResponse(
      statusCode: resp.statusCode ?? 0,
      body: data is String ? data : (data == null ? '' : jsonEncode(data)),
    );
  }

  static Object? _hiveGet(String key) {
    try {
      return Hive.box(AppConstants.hiveBoxSettings).get(key);
    } catch (_) {
      return null;
    }
  }

  /// 读一条识别相关配置（设置页显示当前值用；Hive 未初始化时返回 null）
  static Object? configValue(String key) => _hiveGet(key);

  /// 写配置（设置页/测试用）。[model] 为空 = 取消配置。
  static Future<void> setConfig({String? model, String? path}) async {
    try {
      final Box<dynamic> box = Hive.box(AppConstants.hiveBoxSettings);
      if (model != null) await box.put(keyAsrModel, model.trim());
      if (path != null) await box.put(keyAsrPath, path.trim());
    } catch (e) {
      debugPrint('ReadFlow 写语音识别配置失败: $e');
    }
  }
}
