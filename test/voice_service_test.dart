/// v2.32 语音门面单测：**不联网、不出声**，只验证"该走哪条路"。
///
/// 守四件事（发布说明里对用户承诺过的）：
/// 1. 没配置 DeepSeek 语音 → 直接用系统发音，**0 次网络请求**；
/// 2. 已配置 → 第一次请求合成，**同一个词第二次播放命中缓存、0 次请求**；
/// 3. 接口失败（5xx/非音频）→ **回退系统发音**，不抛异常、note 是人话；
/// 4. 用户明确选"系统发音" → 不碰网络、不碰缓存。
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:readflow/services/voice/audio_cache.dart';
import 'package:readflow/services/voice/tts_provider.dart';
import 'package:readflow/services/voice/voice_config.dart';
import 'package:readflow/services/voice/voice_service.dart';

/// 假系统发音：只计数，不出声。
class _FakeSystem implements SystemTtsBackend {
  int calls = 0;
  final List<String> spoken = <String>[];

  @override
  Future<bool> speak(String text, {String? language, double rate = 0.5}) async {
    calls++;
    spoken.add(text);
    return true;
  }

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {}
}

/// 假播放器：只记录被播放的文件路径。
class _FakePlayer implements VoiceAudioPlayer {
  final List<String> played = <String>[];
  final List<double> speeds = <double>[];

  @override
  Future<void> setSpeed(double speed) async {
    speeds.add(speed);
  }

  @override
  Future<void> playFile(String path) async {
    played.add(path);
  }

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {}
}

/// 一段"看起来是 mp3"的假字节（ID3 头 + 静音数据），够走完解析。
List<int> _fakeMp3() => <int>[
      0x49, 0x44, 0x33, 0x04, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, //
      ...List<int>.filled(500, 0),
    ];

VoiceConfig _config({
  required VoiceEngine engine,
  bool configured = true,
}) =>
    VoiceConfig(
      engine: engine,
      model: configured ? 'deepseek-tts-test' : '',
      voiceUs: 'voice-us',
      voiceUk: 'voice-uk',
      apiPath: '/audio/speech',
      slow: false,
      apiKey: configured ? 'sk-test-only' : null,
      baseUrl: 'https://example.invalid/v1',
    );

void main() {
  late Directory tmp;
  late _FakeSystem system;
  late _FakePlayer player;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('rf_voice_test');
    system = _FakeSystem();
    player = _FakePlayer();
  });

  tearDown(() {
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  test('未配置 DeepSeek 语音：直接用系统发音，0 次请求', () async {
    int posts = 0;
    final VoiceService voice = VoiceService(
      config: () => _config(engine: VoiceEngine.auto, configured: false),
      cache: AudioCache(directory: tmp),
      system: system,
      player: player,
      httpPost: ({required Uri uri, required String apiKey, required Map<String, dynamic> body}) async {
        posts++;
        return TtsHttpResponse(statusCode: 200, bytes: _fakeMp3(), contentType: 'audio/mpeg');
      },
    );

    final VoiceResult r = await voice.speakWord('resilient', accent: 'us');

    expect(r.ok, isTrue);
    expect(r.usedSystem, isTrue, reason: '没配置时如实标注"用了系统发音"');
    expect(posts, 0, reason: '没配置就不该发请求');
    expect(system.calls, 1);
    expect(r.note, isNotNull, reason: '要告诉用户为什么用了系统发音');
  });

  test('已配置：首次 HTTP 合成，第二次同词命中缓存（0 请求）', () async {
    int posts = 0;
    final VoiceService voice = VoiceService(
      config: () => _config(engine: VoiceEngine.auto),
      cache: AudioCache(directory: tmp),
      system: system,
      player: player,
      httpPost: ({required Uri uri, required String apiKey, required Map<String, dynamic> body}) async {
        posts++;
        return TtsHttpResponse(statusCode: 200, bytes: _fakeMp3(), contentType: 'audio/mpeg');
      },
    );

    final VoiceResult first = await voice.speakWord('resilient', accent: 'us');
    expect(first.ok, isTrue);
    expect(first.usedSystem, isFalse);
    expect(posts, 1);

    final VoiceResult second = await voice.speakWord('resilient', accent: 'us');
    expect(second.ok, isTrue);
    expect(second.fromCache, isTrue, reason: '同词二次播放必须 0 请求');
    expect(posts, 1, reason: '缓存命中后不能再发请求');
    expect(player.played.length, 2, reason: '两次都要真的播放（第二次播缓存文件）');
    expect(system.calls, 0);
  });

  test('接口失败（500）：回退系统发音，不抛异常', () async {
    int posts = 0;
    final VoiceService voice = VoiceService(
      config: () => _config(engine: VoiceEngine.deepseek),
      cache: AudioCache(directory: tmp),
      system: system,
      player: player,
      httpPost: ({required Uri uri, required String apiKey, required Map<String, dynamic> body}) async {
        posts++;
        return TtsHttpResponse(statusCode: 500, bytes: <int>[], contentType: 'application/json');
      },
    );

    final VoiceResult r = await voice.speakWord('reluctant', accent: 'uk');

    expect(r.ok, isTrue, reason: '失败要降级出声，而不是让界面失败');
    expect(r.usedSystem, isTrue);
    expect(posts, 1);
    expect(system.calls, 1);
    expect(player.played, isEmpty);
  });

  test('接口返回 200 但不是音频：同样回退系统发音', () async {
    final VoiceService voice = VoiceService(
      config: () => _config(engine: VoiceEngine.auto),
      cache: AudioCache(directory: tmp),
      system: system,
      player: player,
      httpPost: ({required Uri uri, required String apiKey, required Map<String, dynamic> body}) async =>
          TtsHttpResponse(statusCode: 200, bytes: '<html>not audio</html>'.codeUnits, contentType: 'text/html'),
    );

    final VoiceResult r = await voice.speakWord('ubiquitous', accent: 'us');

    expect(r.ok, isTrue);
    expect(r.usedSystem, isTrue);
    expect(system.calls, 1);
  });

  test('用户选"系统发音"：不联网、不碰缓存', () async {
    int posts = 0;
    final VoiceService voice = VoiceService(
      config: () => _config(engine: VoiceEngine.system),
      cache: AudioCache(directory: tmp),
      system: system,
      player: player,
      httpPost: ({required Uri uri, required String apiKey, required Map<String, dynamic> body}) async {
        posts++;
        return TtsHttpResponse(statusCode: 200, bytes: _fakeMp3(), contentType: 'audio/mpeg');
      },
    );

    final VoiceResult r = await voice.speakWord('serendipity', accent: 'us');

    expect(r.ok, isTrue);
    expect(r.usedSystem, isTrue);
    expect(posts, 0);
    expect(player.played, isEmpty);
    expect(system.spoken.single, 'serendipity');
  });

  test('缓存是磁盘文件：同一个词换进程也能命中（key 与模型/音色/语速绑定）', () async {
    final AudioCache cache = AudioCache(directory: tmp);
    final String a = AudioCache.keyFor(model: 'm1', voice: 'v-us', speed: 1.0, text: 'resilient');
    final String b = AudioCache.keyFor(model: 'm1', voice: 'v-us', speed: 1.0, text: 'resilient');
    final String c = AudioCache.keyFor(model: 'm2', voice: 'v-us', speed: 1.0, text: 'resilient');

    expect(a, b, reason: '同样的参数必须命中同一个缓存 key');
    expect(a, isNot(c), reason: '换模型/音色/语速就是另一条音频');

    await cache.put(a, _fakeMp3());
    expect((await cache.get(a))?.existsSync(), isTrue);
    expect(await cache.get(c), isNull);
    expect(await cache.count(), 1);
  });
}
