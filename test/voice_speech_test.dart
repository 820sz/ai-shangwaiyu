/// v2.33 说/听基础件单测：跟读词对齐 + ASR 结果解析 + 录音降级。
/// **不联网、不录音**（HTTP 与通道都可注入/在测试环境缺失）。
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/services/voice/asr_service.dart';
import 'package:readflow/services/voice/audio_recorder.dart';
import 'package:readflow/services/voice/voice_config.dart';
import 'package:readflow/services/voice/word_diff.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await Directory.systemTemp.createTemp('rf_voice_asr');
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
  });

  tearDownAll(() async {
    await Hive.close();
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  setUp(() async {
    await Hive.box(AppConstants.hiveBoxSettings).clear();
  });

  group('跟读词对齐（纯函数）', () {
    test('整句对上 → 没有漏词多词', () {
      final WordDiffResult r =
          WordDiff.compare('Reading makes the mind sharper.', 'reading makes the mind sharper');
      expect(r.missing, 0);
      expect(r.extra, 0);
      expect(r.accuracy, 1.0);
      expect(r.verdict, '整句都对上了');
    });

    test('标点/大小写/多余空格不算错', () {
      final WordDiffResult r =
          WordDiff.compare('“One sentence at a time!”', 'one   sentence at a time');
      expect(r.missing, 0);
      expect(r.extra, 0);
    });

    test('漏词：能报出漏了几个，并标出是哪个词', () {
      final WordDiffResult r = WordDiff.compare(
        'Make the mind sharper one sentence at a time',
        'make the mind one sentence at a time',
      );
      // 原文 9 个词（Make the mind sharper one sentence at a time），对上 8 个，
      // 漏的正是 "sharper"
      expect(r.missing, 1);
      expect(r.extra, 0);
      expect(r.accuracy, closeTo(8 / 9, 1e-9));
      expect(r.debugLine, contains('[-sharper]'));
      expect(r.verdict, contains('漏了 1 个词'));
    });

    test('多词：能报出来，不影响已对上的部分', () {
      final WordDiffResult r = WordDiff.compare(
        'Reading makes the mind sharper',
        'reading really makes the mind much sharper',
      );
      expect(r.missing, 0);
      expect(r.extra, 2);
      expect(r.debugLine, contains('[+really]'));
      expect(r.verdict, contains('多了 2 个词'));
    });

    test('什么都没说 → 全部算漏（不给 0 分羞辱，只报漏词）', () {
      final WordDiffResult r = WordDiff.compare('one two three', '');
      expect(r.missing, 3);
      expect(r.accuracy, 0);
      expect(WordDiff.hints(r).first, contains('没说出来'));
    });

    test('提示词口径：只核对文字，不冒充发音分', () {
      final WordDiffResult r =
          WordDiff.compare('one two', 'one two');
      expect(WordDiff.hints(r).any((String h) => h.contains('不代表发音评分')), isTrue);
    });
  });

  group('ASR 结果解析（纯函数）', () {
    test('标准 {"text": ...}', () {
      expect(AsrService.parseText('{"text":"hello world"}'), 'hello world');
    });

    test('嵌套 data / result 数组 / 纯文本都能取', () {
      expect(AsrService.parseText('{"data":{"text":"nested"}}'), 'nested');
      expect(AsrService.parseText('{"result":[{"text":"from list"}]}'), 'from list');
      expect(AsrService.parseText('plain text answer'), 'plain text answer');
    });

    test('空/无文本 → null', () {
      expect(AsrService.parseText(''), isNull);
      expect(AsrService.parseText('{"foo":1,"bar":2}'), isNull);
      expect(AsrService.parseText('{"text":""}'), '');
    });

    test('HTTP 状态码翻人话（401/404/500）', () {
      expect(
        AsrService.fromResponse(const AsrHttpResponse(statusCode: 401, body: ''))
            .note,
        contains('Key'),
      );
      expect(
        AsrService.fromResponse(const AsrHttpResponse(statusCode: 404, body: ''))
            .note,
        contains('端点不存在'),
      );
      expect(
        AsrService.fromResponse(const AsrHttpResponse(statusCode: 500, body: ''))
            .ok,
        isFalse,
      );
    });

    test('200 但没文字 → "这次没听清"，不是崩', () {
      final AsrResult r = AsrService.fromResponse(
        const AsrHttpResponse(statusCode: 200, body: '{"text":""}'),
      );
      expect(r.ok, isFalse);
      expect(r.note, contains('没听清'));
    });
  });

  group('AsrService 可注入（不联网）', () {
    AsrService build({required String Function() body, int status = 200, void Function()? onCall}) {
      return AsrService(
        config: () => const VoiceConfig(
          engine: VoiceEngine.auto,
          model: '',
          voiceUs: '',
          voiceUk: '',
          apiPath: '/audio/speech',
          slow: false,
          apiKey: 'sk-test-only',
          baseUrl: 'https://example.invalid/v1',
        ),
        http: ({
          required Uri uri,
          required String apiKey,
          required String filePath,
          required String model,
          required String language,
        }) async {
          onCall?.call();
          return AsrHttpResponse(statusCode: status, body: body());
        },
      );
    }

    test('没配 API Key → 直接说未配置，不发请求', () async {
      int calls = 0;
      final File f = File('${tmp.path}/a.m4a')..writeAsBytesSync(<int>[1, 2, 3]);
      final AsrService svc = AsrService(
        config: () => const VoiceConfig(
          engine: VoiceEngine.auto,
          // 语音识别只要 Key（官方接口没有 model 字段）——这里故意把 model/音色留空，
          // 只缺 Key，就应该"不发请求、直接说未配置"。
          model: '',
          voiceUs: '',
          voiceUk: '',
          apiPath: '/v1/tools/asr',
          slow: false,
          apiKey: null,
          baseUrl: 'https://example.invalid',
        ),
        http: ({
          required Uri uri,
          required String apiKey,
          required String filePath,
          required String model,
          required String language,
        }) async {
          calls++;
          return const AsrHttpResponse(statusCode: 200, body: '{"text":"x"}');
        },
      );
      final AsrResult r = await svc.transcribe(f);
      expect(r.ok, isFalse);
      expect(r.note, contains('Key'));
      expect(calls, 0);
    });

    test('配置了 → 发一次请求并拿到文本', () async {
      await AsrService.setConfig(model: 'asr-test', path: '/audio/transcriptions');
      final File f = File('${tmp.path}/b.m4a')..writeAsBytesSync(<int>[1, 2, 3]);
      int calls = 0;
      final AsrService svc = build(
        body: () => '{"text":"one sentence at a time"}',
        onCall: () => calls++,
      );
      final AsrResult r = await svc.transcribe(f);
      expect(r.ok, isTrue);
      expect(r.text, 'one sentence at a time');
      expect(calls, 1);
      expect(svc.configured, isTrue);
    });

    test('文件不存在 → 人话，不发请求', () async {
      await AsrService.setConfig(model: 'asr-test');
      int calls = 0;
      final AsrService svc =
          build(body: () => '{"text":"x"}', onCall: () => calls++);
      final AsrResult r = await svc.transcribe(File('${tmp.path}/nope.m4a'));
      expect(r.ok, isFalse);
      expect(r.note, contains('再录一次'));
      expect(calls, 0);
    });
  });

  group('录音降级（测试环境没有原生通道）', () {
    test('start 不抛异常，返回人话原因', () async {
      final RecordingOutcome r = await AudioRecorder.start();
      expect(r.ok, isFalse);
      expect(r.note, isNotNull);
    });

    test('stop 不抛异常', () async {
      final RecordingOutcome r = await AudioRecorder.stop();
      expect(r.ok, isFalse);
      expect(r.note, isNotNull);
    });

    test('cancel 静默成功（不影响主流程）', () async {
      await AudioRecorder.cancel();
    });
  });
}
