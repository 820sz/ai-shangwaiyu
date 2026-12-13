/// 语音链路自检（v2.35）单测。
///
/// 为什么值得测：自检是**用户唯一能自己验证"到底有没有用 DeepSeek 语音"**的入口。
/// 它要是自己判错了（把系统发音判成通过、把 400 判成通过），
/// 用户就会继续被"机械音"糊弄。所以这里的判据必须是硬的：
/// - 收到 RIFF/WAV 魔数 = 音频是从接口下来的；
/// - 静音 WAV 的头部字段必须合法，否则接口会返 400，自检就变成假阴性。
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:readflow/config/constants.dart';
import 'package:readflow/services/voice/asr_service.dart';
import 'package:readflow/services/voice/tts_provider.dart';
import 'package:readflow/services/voice/voice_config.dart';
import 'package:readflow/services/voice/voice_selfcheck.dart';
import 'package:readflow/services/voice/voice_service.dart';

/// 一段最小合法 WAV（44 字节头 + 若干静音帧）
Uint8List wavBytes([int frames = 160]) =>
    silentWav(millis: (frames / 16).round(), sampleRate: 16000);

int u32(List<int> b, int at) =>
    b[at] | (b[at + 1] << 8) | (b[at + 2] << 16) | (b[at + 3] << 24);

int u16(List<int> b, int at) => b[at] | (b[at + 1] << 8);

String ascii(List<int> b, int at, int len) =>
    String.fromCharCodes(b.sublist(at, at + len));

void main() {
  late Directory hiveTmp;

  setUpAll(() async {
    hiveTmp = await Directory.systemTemp.createTemp('rf_voice_selfcheck');
    Hive.init(hiveTmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
  });

  tearDownAll(() async {
    try {
      await Hive.close();
    } catch (_) {}
    if (hiveTmp.existsSync()) hiveTmp.deleteSync(recursive: true);
  });

  tearDown(() async {
    try {
      await Hive.box(AppConstants.hiveBoxSettings).clear();
    } catch (_) {}
  });

  group('VoiceConfig.load 只认能念 DeepSeek 的 Key（v2.35 根因修复）', () {
    Box<dynamic> box() => Hive.box(AppConstants.hiveBoxSettings);

    test('主槽位只有 ark- Key → 视为未配置，绝不拿方舟 Key 打 DeepSeek 语音', () async {
      await box().put(AppConstants.keyDoubaoApiKey, 'ark-abc123');
      final VoiceConfig cfg = VoiceConfig.load();
      expect(cfg.apiKey, isNull, reason: '方舟 Key 念不了 DeepSeek 语音');
      expect(cfg.deepseekConfigured, isFalse);
      // 界面会如实写"未配置 → 用系统发音"，而不是假装配好了
      expect(cfg.missingReason('us'), contains('未配置'));
    });

    test('主槽位填 sk- → 用它，端点自动配对 api.deepseek.com', () async {
      await box().put(AppConstants.keyDoubaoApiKey, 'sk-primary123');
      final VoiceConfig cfg = VoiceConfig.load();
      expect(cfg.apiKey, 'sk-primary123');
      expect(cfg.buildEndpoint().toString(), contains('api.deepseek.com'));
      expect(cfg.deepseekConfigured, isTrue);
    });

    test('副槽位有 sk- 时优先用副槽位（专项文本槽）', () async {
      await box().put(AppConstants.keyDoubaoApiKey, 'ark-abc123');
      await box().put(AppConstants.keyDeepseekApiKey, 'sk-secondary456');
      final VoiceConfig cfg = VoiceConfig.load();
      expect(cfg.apiKey, 'sk-secondary456');
      expect(cfg.buildEndpoint().toString(), contains('api.deepseek.com'));
    });

    test('主槽位 ark- + 副槽位空 → Key 为 null（而不是拿去请求 401）', () async {
      await box().put(AppConstants.keyDoubaoApiKey, 'ark-abc123');
      final VoiceConfig cfg = VoiceConfig.load();
      expect(cfg.hasApiKey, isFalse);
    });
  });

  group('silentWav', () {
    test('头部字段合法（接口认不认全靠它）', () {
      final Uint8List w = silentWav(millis: 300, sampleRate: 16000);
      expect(ascii(w, 0, 4), 'RIFF');
      expect(ascii(w, 8, 4), 'WAVE');
      expect(ascii(w, 12, 4), 'fmt ');
      expect(ascii(w, 36, 4), 'data');

      expect(u32(w, 16), 16, reason: 'fmt 块长必须是 16');
      expect(u16(w, 20), 1, reason: 'PCM');
      expect(u16(w, 22), 1, reason: '单声道');
      expect(u32(w, 24), 16000, reason: '采样率');
      expect(u32(w, 28), 32000, reason: 'byteRate = rate × 2');
      expect(u16(w, 32), 2, reason: 'blockAlign = 2');
      expect(u16(w, 34), 16, reason: '16 位');

      // 300ms × 32000B/s = 9600 字节
      expect(u32(w, 40), 9600);
      expect(w.length, 44 + 9600);
      expect(u32(w, 4), 36 + 9600, reason: 'RIFF chunk 大小');
    });

    test('数据区是静音（全 0），不是垃圾内存', () {
      final Uint8List w = silentWav(millis: 50);
      expect(w.sublist(44).every((int b) => b == 0), isTrue);
    });
  });

  group('describeAudioFormat', () {
    test('四种常见音频都能认出来', () {
      expect(describeAudioFormat(silentWav()), 'WAV');
      expect(
          describeAudioFormat(<int>[0x4F, 0x67, 0x67, 0x53, 0, 0, 0, 0, 1, 2, 3, 4]),
          'OGG');
      expect(describeAudioFormat(<int>[0x49, 0x44, 0x33, 3, 0]),
          'MP3'); // ID3
      expect(describeAudioFormat(<int>[0xFF, 0xFB, 0x90, 0x64]), 'MP3');
      expect(
          describeAudioFormat(
              <int>[0, 0, 0, 0x20, 0x66, 0x74, 0x79, 0x70, 0x4D, 0x34, 0x41, 0]),
          'M4A');
    });

    test('JSON 错误体 / 空数据不会冒充音频', () {
      expect(describeAudioFormat('{"error":"bad key"}'.codeUnits), '未知');
      expect(describeAudioFormat(<int>[]), '未知');
      expect(looksLikeAudioBytes('{"error":"bad key"}'.codeUnits), isFalse);
    });
  });

  group('maskKey', () {
    test('只露末 4 位，绝不回显完整 Key', () {
      expect(maskKey(''), '（空）');
      expect(maskKey('ab'), '****');
      const String key = 'sk-1234567890abcdef';
      final String masked = maskKey(key);
      expect(masked.contains('cdef'), isTrue);
      expect(masked.contains('1234567890'), isFalse);
      expect(masked, contains('${key.length} 位'));
    });
  });

  group('AsrService.checkStepFromResponse', () {
    test('2xx + 空文字 = 通过（静音本来就转不出字）', () {
      final VoiceCheckStep s = AsrService.checkStepFromResponse(
          statusCode: 200, body: '{"request_id":"r","text":"","duration_ms":300}');
      expect(s.ok, isTrue);
      expect(s.message, contains('接口通了'));
    });

    test('2xx + 有文字 = 通过并显示转写结果', () {
      final VoiceCheckStep s = AsrService.checkStepFromResponse(
          statusCode: 200, body: '{"text":"hello there"}');
      expect(s.ok, isTrue);
      expect(s.message, contains('hello there'));
    });

    test('401/403 = Key 被拒', () {
      expect(
          AsrService.checkStepFromResponse(statusCode: 401, body: '').ok, isFalse);
      expect(AsrService.checkStepFromResponse(statusCode: 403, body: '').message,
          contains('Key 被拒绝'));
    });

    test('400 = 音频格式不认（录音 OGG 那条路的防回归）', () {
      final VoiceCheckStep s =
          AsrService.checkStepFromResponse(statusCode: 400, body: '');
      expect(s.ok, isFalse);
      expect(s.message, contains('16 位 PCM WAV'));
      expect(s.message, contains('Ogg Opus'));
    });

    test('404 / 429 / 其它都有独立人话', () {
      expect(AsrService.checkStepFromResponse(statusCode: 404, body: '').message,
          contains('404'));
      expect(AsrService.checkStepFromResponse(statusCode: 429, body: '').message,
          contains('频繁'));
      expect(AsrService.checkStepFromResponse(statusCode: 500, body: '').message,
          contains('HTTP 500'));
    });
  });

  group('AsrService.uploadNameFor', () {
    test('文件名跟真实编码一致', () {
      expect(AsrService.uploadNameFor('/tmp/rec_1.ogg'), 'audio.ogg');
      expect(AsrService.uploadNameFor('/tmp/rec_1.OGG'), 'audio.ogg');
      expect(AsrService.uploadNameFor('/tmp/probe.wav'), 'audio.wav');
      expect(AsrService.uploadNameFor('/tmp/x.m4a'), 'audio.m4a');
      expect(AsrService.uploadNameFor('/tmp/noext'), 'audio.wav');
      expect(AsrService.uploadNameFor('/tmp/x.exe'), 'audio.wav');
    });
  });

  group('AsrService.selfCheck', () {
    test('真发一次静音 WAV：2xx 即通，且探针文件确实是 WAV', () async {
      late String uploadedName;
      late int uploadedSize;
      final AsrService svc = AsrService(
        config: () => const VoiceConfig(
          apiKey: 'sk-test-abcdef',
          baseUrl: 'https://api.deepseek.com',
        ),
        http: ({
          required Uri uri,
          required String apiKey,
          required String filePath,
          required String model,
          required String language,
        }) async {
          expect(uri.toString(), contains(AsrService.defaultAsrPath));
          final List<int> bytes = File(filePath).readAsBytesSync();
          uploadedName = AsrService.uploadNameFor(filePath);
          uploadedSize = bytes.length;
          expect(describeAudioFormat(bytes), 'WAV');
          return const AsrHttpResponse(
            statusCode: 200,
            body: '{"request_id":"r","text":"","duration_ms":300}',
          );
        },
      );
      final VoiceCheckReport r = await svc.selfCheck();
      expect(uploadedName, 'audio.wav');
      expect(uploadedSize, greaterThan(44));
      expect(r.allOk, isTrue, reason: r.summary);
      expect(r.steps.map((VoiceCheckStep s) => s.label),
          <String>['API Key', '接口地址', '探针音频', '提交识别']);
    });

    test('没 Key：不发请求，只报到 Key 那一步', () async {
      final AsrService svc = AsrService(
        config: () => const VoiceConfig(),
        http: ({
          required Uri uri,
          required String apiKey,
          required String filePath,
          required String model,
          required String language,
        }) async {
          fail('没 Key 不应该发请求');
        },
      );
      final VoiceCheckReport r = await svc.selfCheck();
      expect(r.steps.length, 2);
      expect(r.allOk, isFalse);
      expect(r.steps.first.message, contains('API 设置'));
    });
  });

  group('VoiceService.selfCheck', () {    VoiceConfig cfg({
      VoiceEngine engine = VoiceEngine.auto,
      String apiKey = 'sk-test-abcdef',
      String voiceUs = VoiceConfig.voiceStella,
      String voiceUk = VoiceConfig.voiceTide,
    }) =>
        VoiceConfig(
          engine: engine,
          model: '',
          voiceUs: voiceUs,
          voiceUk: voiceUk,
          apiKey: apiKey,
          baseUrl: 'https://api.deepseek.com',
        );

    test('系统发音档：引擎步骤必须判失败并说明原因', () async {
      final VoiceService svc = VoiceService(
        config: () => cfg(engine: VoiceEngine.system),
        httpPost: ({
          required Uri uri,
          required String apiKey,
          required Map<String, dynamic> body,
        }) async {
          fail('系统发音档不应该发请求');
        },
      );
      final VoiceCheckReport r = await svc.selfCheck();
      final VoiceCheckStep engine =
          r.steps.firstWhere((VoiceCheckStep s) => s.label == '引擎档位');
      expect(engine.ok, isFalse);
      expect(engine.message, contains('系统发音'));
      expect(r.allOk, isFalse);
    });

    test('DeepSeek 通：收到 WAV = 全部通过，且消息里点明不是系统合成', () async {
      int calls = 0;
      String? sentVoice;
      final VoiceService svc = VoiceService(
        config: () => cfg(),
        httpPost: ({
          required Uri uri,
          required String apiKey,
          required Map<String, dynamic> body,
        }) async {
          calls++;
          sentVoice = body['voice_id'] as String?;
          expect(apiKey, 'sk-test-abcdef');
          expect(uri.path, VoiceConfig.defaultPath);
          expect(body['format'], 'wav');
          return TtsHttpResponse(
            statusCode: 200,
            bytes: silentWav(millis: 200),
            contentType: 'audio/wav',
          );
        },
      );
      final VoiceCheckReport r = await svc.selfCheck();
      expect(calls, 1);
      expect(sentVoice, isNotNull);
      expect(r.allOk, isTrue, reason: '全部步骤应通过：${r.summary}');
      final VoiceCheckStep net =
          r.steps.firstWhere((VoiceCheckStep s) => s.label == '真发一次请求');
      expect(net.message, contains('WAV'));
      expect(net.message, contains('DeepSeek'));
      expect(r.summary, contains('全部通过'));
    });

    test('401：判失败并指向 API 设置', () async {
      final VoiceService svc = VoiceService(
        config: () => cfg(),
        httpPost: ({
          required Uri uri,
          required String apiKey,
          required Map<String, dynamic> body,
        }) async =>
            const TtsHttpResponse(statusCode: 401, bytes: <int>[]),
      );
      final VoiceCheckReport r = await svc.selfCheck();
      final VoiceCheckStep net =
          r.steps.firstWhere((VoiceCheckStep s) => s.label == '真发一次请求');
      expect(net.ok, isFalse);
      expect(net.message, contains('Key'));
      expect(r.allOk, isFalse);
    });

    test('200 但回的是 JSON：不能当成"通了"', () async {
      final VoiceService svc = VoiceService(
        config: () => cfg(),
        httpPost: ({
          required Uri uri,
          required String apiKey,
          required Map<String, dynamic> body,
        }) async =>
            TtsHttpResponse(
          statusCode: 200,
          bytes: '{"error":"model not support"}'.codeUnits,
          contentType: 'application/json',
        ),
      );
      final VoiceCheckReport r = await svc.selfCheck();
      final VoiceCheckStep net =
          r.steps.firstWhere((VoiceCheckStep s) => s.label == '真发一次请求');
      expect(net.ok, isFalse, reason: '不是音频就不能算通');
    });

    test('没 Key：不联网，直接给"去填 Key"', () async {
      final VoiceService svc = VoiceService(
        config: () => cfg(apiKey: ''),
        httpPost: ({
          required Uri uri,
          required String apiKey,
          required Map<String, dynamic> body,
        }) async {
          fail('没 Key 不应该发请求');
        },
      );
      final VoiceCheckReport r = await svc.selfCheck();
      final VoiceCheckStep key =
          r.steps.firstWhere((VoiceCheckStep s) => s.label == 'API Key');
      expect(key.ok, isFalse);
      expect(key.message, contains('API 设置'));
      expect(r.steps.length, 4, reason: '缺 Key 时只到引擎档位，不发请求');
    });
  });
}
