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
import 'voice_selfcheck.dart';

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
  ///
  /// 官方接口没有 model 字段，模型名可以为空 —— 空的时候不要拼出
  /// "语音识别 · " 这种尾巴悬着的文案。
  String get engineLabel {
    if (!configured) return '未配置语音识别';
    final String m = _model();
    return m.isEmpty ? '语音识别 · DeepSeek 官方接口' : '语音识别 · $m';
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

  /// 识别链路自检（v2.35）：**真发一次**静音 WAV，看这个 Key / 这个端点认不认。
  ///
  /// 为什么值得做：录音格式（OGG/OPUS）与接口要求（16 位 PCM WAV 或 Ogg Opus）
  /// 对不对，读代码判不出来，只有真发一次才知道是 400 还是 200。
  /// 只诊断：不写 Hive、不改配置。
  Future<VoiceCheckReport> selfCheck() async {
    final List<VoiceCheckStep> steps = <VoiceCheckStep>[];
    final String key = _apiKey();
    steps.add(VoiceCheckStep(
      label: 'API Key',
      ok: key.isNotEmpty,
      message: key.isEmpty
          ? '没读到 DeepSeek Key：去「API 设置」填上（主/副 Key 都认）'
          : '已读到 ${maskKey(key)}',
    ));
    final Uri uri = Uri.parse('${_baseUrl()}${_path()}');
    steps.add(VoiceCheckStep(label: '接口地址', ok: true, message: '$uri'));
    if (key.isEmpty) {
      return VoiceCheckReport(title: '语音识别', steps: steps);
    }

    // 探针文件：300ms 静音 WAV（只测"接口认不认 Key 与格式"，不需要真说话）
    Directory? tmpDir;
    try {
      tmpDir = Directory.systemTemp.createTempSync('rf_asr_check');
      final File probe = File('${tmpDir.path}/probe.wav')
        ..writeAsBytesSync(silentWav());
      steps.add(const VoiceCheckStep(
        label: '探针音频',
        ok: true,
        message: '300ms 静音 WAV（${'16 位 PCM / 16kHz'}）',
      ));
      final AsrHttpResponse resp = await (_httpPost ?? _dioPost)(
        uri: uri,
        apiKey: key,
        filePath: probe.path,
        model: _model(),
        language: 'en',
      );
      final VoiceCheckStep step = checkStepFromResponse(
        statusCode: resp.statusCode,
        body: resp.body,
      );
      steps.add(step);
    } catch (e) {
      steps.add(VoiceCheckStep(
        label: '提交识别',
        ok: false,
        message: '请求没发出去：${_shortError(e)}（检查网络/代理）',
      ));
    } finally {
      try {
        tmpDir?.deleteSync(recursive: true);
      } catch (_) {}
    }
    return VoiceCheckReport(title: '语音识别', steps: steps);
  }

  /// 把探针响应翻成自检结论（纯函数，可单测）
  ///
  /// 注意与 [fromResponse] 的区别：这里 2xx + 空文字**算通过** ——
  /// 静音本来就转不出字，接口收下了就说明链路是通的。
  static VoiceCheckStep checkStepFromResponse({
    required int statusCode,
    required String body,
  }) {
    if (statusCode >= 200 && statusCode < 300) {
      final String text = parseText(body)?.trim() ?? '';
      return VoiceCheckStep(
        label: '提交识别',
        ok: true,
        message: text.isEmpty
            ? '接口通了（静音转不出文字是正常的），录音可以直接用'
            : '接口通了，转出：「$text」',
      );
    }
    if (statusCode == 401 || statusCode == 403) {
      return VoiceCheckStep(
        label: '提交识别',
        ok: false,
        message: 'Key 被拒绝（$statusCode）：去「API 设置」核对 DeepSeek Key',
      );
    }
    if (statusCode == 404) {
      return const VoiceCheckStep(
        label: '提交识别',
        ok: false,
        message: '端点不存在（404）：检查设置里的「识别接口路径」',
      );
    }
    if (statusCode == 400) {
      return const VoiceCheckStep(
        label: '提交识别',
        ok: false,
        message: '接口不认这个音频（400）：官方只收 16 位 PCM WAV 或 Ogg Opus，'
            '把这一行截图给开发者',
      );
    }
    if (statusCode == 429) {
      return const VoiceCheckStep(
        label: '提交识别',
        ok: false,
        message: '请求太频繁（429）：等一会儿再试',
      );
    }
    return VoiceCheckStep(
      label: '提交识别',
      ok: false,
      message: '接口返回 HTTP $statusCode，稍后再试',
    );
  }

  static String _shortError(Object e) {
    final String s = '$e';
    if (s.contains('SocketException') ||
        s.contains('Connection') ||
        s.toLowerCase().contains('timeout')) {
      return '网络不通';
    }
    return s.length > 80 ? '${s.substring(0, 80)}…' : s;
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
    // 文件名要跟真实编码一致：录音是 OGG/Opus 却叫 audio.wav，服务端按扩展名
    // 判格式时会误判成 400（服务端也可能按魔数嗅探，但我们不赌这个）。
    final FormData form = FormData.fromMap(<String, Object?>{
      'file': await MultipartFile.fromFile(filePath, filename: uploadNameFor(filePath)),
    });
    final Response<dynamic> resp = await dio.postUri<dynamic>(uri, data: form);
    final Object? data = resp.data;
    return AsrHttpResponse(
      statusCode: resp.statusCode ?? 0,
      body: data is String ? data : (data == null ? '' : jsonEncode(data)),
    );
  }

  /// 上传文件名：跟真实编码一致（`.ogg` / `.wav`），认不出就退回 `.wav`。
  ///
  /// 纯函数，可单测 —— 这是"录音是 OGG 却被命名成 wav"的防回归点。
  static String uploadNameFor(String filePath) {
    final int dot = filePath.lastIndexOf('.');
    if (dot < 0 || dot == filePath.length - 1) return 'audio.wav';
    final String ext = filePath.substring(dot + 1).toLowerCase();
    const Set<String> ok = <String>{'wav', 'ogg', 'opus', 'mp3', 'm4a', 'aac'};
    return ok.contains(ext) ? 'audio.$ext' : 'audio.wav';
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
