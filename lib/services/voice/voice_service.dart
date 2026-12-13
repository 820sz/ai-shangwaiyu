import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../api_endpoint.dart';
import '../tts_accent.dart';
import 'audio_cache.dart';
import 'tts_provider.dart';
import 'voice_config.dart';
import 'voice_selfcheck.dart';

/// 一次发音实际用了什么、为什么没走 DeepSeek(v2.32)。
///
/// 界面拿它**如实**告诉用户"当前使用系统发音",而不是假装成功;
/// 失败时 note 是给人看的一句话,不抛异常、不卡 UI。
class VoiceResult {
  const VoiceResult({
    required this.ok,
    this.fromCache = false,
    this.usedSystem = false,
    this.engineLabel = '',
    this.note,
  });

  /// 是否真的开始出声
  final bool ok;

  /// 是否命中本地缓存(命中 = 0 网络请求)
  final bool fromCache;

  /// 最终是否用了系统发音
  final bool usedSystem;

  /// 实际使用的引擎文案:"DeepSeek 语音" / "系统发音"
  final String engineLabel;

  /// 降级原因(人话);正常走 DeepSeek 时为 null
  final String? note;
}

/// 「测试连接」结果:成功/未配置/网络不通/接口不支持 —— 全是人话。
class VoiceTestResult {
  const VoiceTestResult({required this.ok, required this.message});

  final bool ok;
  final String message;
}

/// 失败原因(内部用,不暴露给界面)
enum _VoiceFailure {
  notConfigured,
  network,
  unauthorized,
  notFound,
  badResponse,
  notAudio,
  empty,
}

class _Synth {
  const _Synth.ok(this.bytes)
      : failure = null,
        detail = '';

  const _Synth.fail(this.failure, this.detail) : bytes = null;

  final List<int>? bytes;
  final _VoiceFailure? failure;
  final String detail;

  bool get ok => bytes != null;
}

/// TTS 统一门面(v2.32 语音竖切)。
///
/// ```
/// VoiceService.speakWord/speakSentence
///   └─ VoiceConfig:引擎档位 / DeepSeek 模型与音色 / 慢速
///        ├─ 已配置且允许 → AudioCache(命中0请求) → DeepSeek /audio/speech → just_audio 播放
///        └─ 未配置 / 断网 / 4xx / 非音频 / 解码失败 → 系统 TTS(flutter_tts)
/// ```
///
/// 纪律:
/// - 任何失败都**不抛给界面**,一律返回 [VoiceResult](调用方按需提示);
/// - 不写死模型名/音色名,全部来自设置(Hive,沿用 API 设置那套存储);
/// - http、缓存目录、系统发音、播放器都能注入 → 单测不联网、不出声。
class VoiceService {
  VoiceService({
    required VoiceConfig Function() config,
    AudioCache? cache,
    SystemTtsBackend? system,
    VoiceAudioPlayer? player,
    TtsHttpPost? httpPost,
  })  : _loadConfig = config,
        _cache = cache,
        _system = system,
        _player = player,
        _httpPost = httpPost;

  static VoiceService? _instance;

  /// 生产单例(懒创建:模块加载时不碰 Hive/插件)
  static VoiceService get instance =>
      _instance ??= VoiceService(config: VoiceConfig.load);

  final VoiceConfig Function() _loadConfig;
  AudioCache? _cache;
  SystemTtsBackend? _system;
  VoiceAudioPlayer? _player;
  TtsHttpPost? _httpPost;
  DioTtsHttp? _dioHttp;
  bool _systemBroken = false;

  VoiceConfig get config => _loadConfig();

  /// 至少有一路能出声(系统发音挂了但 DeepSeek 已配置 → 仍可用)
  bool get available => !_systemBroken || config.deepseekConfigured;

  bool get deepseekConfigured => config.deepseekConfigured;

  /// 引擎档位的一句话(设置页用)
  String get engineLabel {
    final cfg = config;
    return switch (cfg.engine) {
      VoiceEngine.system => '系统发音',
      VoiceEngine.deepseek =>
        cfg.deepseekConfigured ? 'DeepSeek 语音' : 'DeepSeek 语音(未配置)',
      VoiceEngine.auto =>
        cfg.deepseekConfigured ? '自动 · 优先 DeepSeek 语音' : '自动 · 系统发音',
    };
  }

  /// 状态说明:如实写"当前使用系统发音"以及原因
  String get statusText {
    final cfg = config;
    if (cfg.engine == VoiceEngine.system) return '当前使用系统发音(离线可用)';
    if (!cfg.deepseekConfigured) {
      return '未配置 DeepSeek 语音,当前使用系统发音';
    }
    return cfg.engine == VoiceEngine.deepseek
        ? '当前使用 DeepSeek 语音;失败时自动回退系统发音'
        : '优先 DeepSeek 语音;失败或离线时自动回退系统发音';
  }

  // ═══════════════ 对外发音入口 ═══════════════

  /// 朗读单词/短语。口音由调用方给('us'/'uk'/'system'),慢速按需。
  Future<VoiceResult> speakWord(String word,
      {required String accent, bool slow = false}) {
    return _speak(word, accent: _accentOf(accent), slow: slow);
  }

  /// 朗读整句(例句/阅读器当前句/选中句)。
  Future<VoiceResult> speakSentence(String text,
      {bool slow = false, String? accent}) {
    return _speak(text, accent: _accentOf(accent ?? loadTtsAccent()), slow: slow);
  }

  /// 设置页「试听」:走与真实朗读完全相同的解析(引擎/口音/慢速),不绕过缓存。
  Future<VoiceResult> preview(String text, {String? accent, bool slow = false}) {
    return _speak(text, accent: _accentOf(accent ?? loadTtsAccent()), slow: slow);
  }

  /// 按设置里的音色 + 慢速开关朗读单词(词卡/词详情等高频入口用)。
  Future<VoiceResult> speakPreferredWord(String word, {bool? slow}) {
    final cfg = config;
    return _speak(word,
        accent: _accentOf(loadTtsAccent()), slow: slow ?? cfg.slow);
  }

  /// 按设置朗读整句(慢速开关同样生效)
  Future<VoiceResult> speakPreferredSentence(String text, {bool? slow}) {
    final cfg = config;
    return _speak(text,
        accent: _accentOf(loadTtsAccent()), slow: slow ?? cfg.slow);
  }

  /// 试听用的默认文本(设置页按钮不传参时)
  static const String previewText =
      'Reading makes the mind sharper, one sentence at a time.';

  // ═══════════════ 主流程 ═══════════════

  Future<VoiceResult> _speak(
    String rawText, {
    required String accent,
    required bool slow,
  }) async {
    final text = rawText.trim();
    if (text.isEmpty) {
      return const VoiceResult(ok: false, engineLabel: '未朗读', note: '没有可朗读的文字');
    }
    final cfg = config;

    // ① 用户明确只要系统发音:不联网、不碰缓存
    if (cfg.engine == VoiceEngine.system) {
      return _speakSystem(text, accent: accent, slow: slow);
    }

    // ② 未配置(模型/音色/Key 任一缺)→ 直接系统发音,界面只说事实不报错
    if (!cfg.deepseekReady(accent)) {
      return _speakSystem(text,
          accent: accent, slow: slow, note: cfg.missingReason(accent));
    }

    final voice = cfg.voiceFor(accent);
    // DeepSeek TTS 不支持调语速：**同一段音频只合成一次**（缓存 key 不含语速），
    // 慢速靠播放器降速（0.6×），这样既能慢放又不会重复花钱。
    final key = AudioCache.keyFor(
      // 不含语速：慢速只是播放倍速，音频本身同一份（省一次计费）
      model: 'deepseek-tts',
      voice: voice,
      speed: VoiceConfig.normalSpeed,
      text: text,
    );

    // ③ 缓存优先:命中直接播,0 网络请求
    final cache = await _ensureCache(cfg);
    if (cache != null) {
      final hit = await cache.get(key);
      if (hit != null && await _playFile(hit.path, speed: _playSpeed(slow))) {
        return const VoiceResult(
          ok: true,
          fromCache: true,
          engineLabel: 'DeepSeek 语音',
        );
      }
      if (hit != null) {
        // 缓存文件坏了(解码失败):删掉,下面重新请求一次
        await cache.remove(key);
      }
    }

    // ④ DeepSeek 语音
    final synth = await _synthesize(cfg, text: text, voice: voice);
    if (!synth.ok) {
      return _speakSystem(text,
          accent: accent,
          slow: slow,
          note: _fallbackNote(synth.failure!, synth.detail));
    }

    if (cache == null) {
      return _speakSystem(text,
          accent: accent, slow: slow, note: '本地语音缓存目录不可用,已用系统发音');
    }
    final file = await cache.put(key, synth.bytes!);
    if (file == null) {
      return _speakSystem(text,
          accent: accent, slow: slow, note: '语音缓存写入失败,已用系统发音');
    }
    if (await _playFile(file.path, speed: _playSpeed(slow))) {
      return const VoiceResult(
        ok: true,
        fromCache: false,
        engineLabel: 'DeepSeek 语音',
      );
    }
    // ⑤ 解码/播放失败:删掉坏文件,回退系统发音(下次点会重新请求重试)
    await cache.remove(key);
    return _speakSystem(text,
        accent: accent, slow: slow, note: '语音播放失败,已用系统发音');
  }

  Future<VoiceResult> _speakSystem(
    String text, {
    required String accent,
    required bool slow,
    String? note,
  }) async {
    try {
      final ok = await _ensureSystem().speak(
        text,
        language: ttsLanguageForAccent(accent),
        rate: slow ? VoiceConfig.systemSlowRate : VoiceConfig.systemRate,
      );
      if (ok) {
        return VoiceResult(
          ok: true,
          usedSystem: true,
          engineLabel: '系统发音',
          note: note,
        );
      }
      _systemBroken = true;
      return VoiceResult(
        ok: false,
        usedSystem: true,
        engineLabel: '系统发音',
        note: note == null ? '设备没有可用的语音引擎' : '$note;系统发音也失败',
      );
    } catch (e) {
      _systemBroken = true;
      debugPrint('ReadFlow 系统发音失败: $e');
      return VoiceResult(
        ok: false,
        usedSystem: true,
        engineLabel: '系统发音',
        note: '系统发音失败,请检查设备语音引擎',
      );
    }
  }

  // ═══════════════ DeepSeek 合成 ═══════════════

  Future<_Synth> _synthesize(
    VoiceConfig cfg, {
    required String text,
    required String voice,
  }) async {
    final uri = cfg.buildEndpoint();
    if (uri == null) {
      return const _Synth.fail(_VoiceFailure.notConfigured, '语音接口地址无效');
    }
    // DeepSeek 官方 TTS（POST /v1/tools/tts）：
    //   {"text": "...", "voice_id": "stella"|"tide", "format": "wav"}
    // 注意：没有 model / speed 参数（语速靠播放器降速），format 默认就是 wav。
    final body = <String, dynamic>{
      'text': text,
      'voice_id': voice,
      'format': 'wav',
    };
    try {
      final res = await _ensureHttp().call(
        uri: uri,
        apiKey: (cfg.apiKey ?? '').trim(),
        body: body,
      );
      if (res.statusCode == 401 || res.statusCode == 403) {
        return _Synth.fail(_VoiceFailure.unauthorized, '${res.statusCode}');
      }
      if (res.statusCode == 404) {
        return const _Synth.fail(_VoiceFailure.notFound, '404');
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return _Synth.fail(
            _VoiceFailure.badResponse, 'HTTP ${res.statusCode}');
      }
      if (res.bytes.isEmpty) {
        return const _Synth.fail(_VoiceFailure.empty, '空响应');
      }
      if (!_looksLikeAudio(res)) {
        return const _Synth.fail(_VoiceFailure.notAudio, '响应不是音频');
      }
      return _Synth.ok(res.bytes);
    } catch (e) {
      // 断网 / DNS / 超时 / TLS —— 一律当"网络不通",回退系统发音
      debugPrint('ReadFlow DeepSeek 语音请求失败: $e');
      return _Synth.fail(_VoiceFailure.network, _shortError(e));
    }
  }

  /// 响应是否真的是音频(防止 200 + JSON 错误体被当成 mp3 存进缓存)
  static bool _looksLikeAudio(TtsHttpResponse res) {
    final b = res.bytes;
    if (b.isEmpty) return false;
    final ct = (res.contentType ?? '').toLowerCase();
    if (ct.contains('json') || ct.startsWith('text/')) return false;
    if (ct.startsWith('audio/') ||
        ct.contains('mpeg') ||
        ct.contains('octet-stream')) {
      return true;
    }
    // 没给 content-type:按常见音频魔数判断
    if (b.length >= 3 && b[0] == 0x49 && b[1] == 0x44 && b[2] == 0x33) {
      return true; // ID3
    }
    if (b.length >= 2 && b[0] == 0xFF && (b[1] & 0xE0) == 0xE0) {
      return true; // MPEG 帧同步
    }
    if (b.length >= 4) {
      final head = String.fromCharCodes(b.sublist(0, 4));
      if (head == 'OggS' || head == 'RIFF' || head == 'fLaC') return true;
    }
    return false;
  }

  /// 失败原因 → 界面上的"人话"(不出现堆栈、URL、Key)
  static String _fallbackNote(_VoiceFailure failure, String detail) {
    switch (failure) {
      case _VoiceFailure.notConfigured:
        return 'DeepSeek 语音未配置,已用系统发音';
      case _VoiceFailure.network:
        return '网络不通,已用系统发音';
      case _VoiceFailure.unauthorized:
        return 'DeepSeek 语音接口拒绝了 API Key($detail),已用系统发音';
      case _VoiceFailure.notFound:
        return 'DeepSeek 语音接口不存在(404),已用系统发音';
      case _VoiceFailure.badResponse:
        return 'DeepSeek 语音接口报错($detail),已用系统发音';
      case _VoiceFailure.notAudio:
        return 'DeepSeek 返回的不是音频,已用系统发音';
      case _VoiceFailure.empty:
        return 'DeepSeek 返回空音频,已用系统发音';
    }
  }

  static String _shortError(Object e) {
    final s = '$e';
    if (s.contains('SocketException') ||
        s.contains('Connection') ||
        s.toLowerCase().contains('timeout') ||
        s.contains('Handshake')) {
      return '网络不通';
    }
    return s.length > 80 ? '${s.substring(0, 80)}…' : s;
  }

  // ═══════════════ 测试连接 ═══════════════

  /// 设置页「测试连接」:只请求一小段文本,不播放、不写缓存。
  /// 返回人话结果:成功 / 未配置 Key / 网络不通 / 接口不支持。
  Future<VoiceTestResult> testConnection({String? accent}) async {
    final cfg = config;
    final a = _accentOf(accent ?? loadTtsAccent());
    if (!cfg.deepseekConfigured) {
      return const VoiceTestResult(
        ok: false,
        message: '还没配置 DeepSeek 语音:模型名、音色、API Key 任一为空。'
            '现在会用系统发音,不影响正常使用。',
      );
    }
    final uri = cfg.buildEndpoint();
    if (uri == null) {
      return const VoiceTestResult(
        ok: false,
        message: 'DeepSeek 端点地址无效:去「API 设置」检查 Base URL。',
      );
    }
    final synth = await _synthesize(
      cfg,
      text: 'Hello, this is a voice test.',
      voice: cfg.voiceFor(a),
    );
    if (synth.ok) {
      final kb = (synth.bytes!.length / 1024).toStringAsFixed(1);
      return VoiceTestResult(
        ok: true,
        message: '连接成功:DeepSeek 语音可用(收到 $kb KB 音频)。',
      );
    }
    return VoiceTestResult(ok: false, message: _testMessage(synth));
  }

  static String _testMessage(_Synth synth) {
    switch (synth.failure) {
      case _VoiceFailure.unauthorized:
        return 'Key 被拒绝(${synth.detail}):去「API 设置」核对 DeepSeek API Key。';
      case _VoiceFailure.notFound:
        return '接口不支持(404):这个端点没有语音接口,确认模型名与接口路径。';
      case _VoiceFailure.network:
        return '网络不通:连不上 DeepSeek(${synth.detail}),检查网络或代理。';
      case _VoiceFailure.notAudio:
        return '接口返回的不是音频(可能是错误说明):该模型可能不支持语音输出。';
      case _VoiceFailure.empty:
        return '接口返回空音频:模型可能不支持语音输出。';
      case _VoiceFailure.badResponse:
        return '接口报错(${synth.detail}):确认模型名与接口路径。';
      case _VoiceFailure.notConfigured:
        return '语音接口地址无效:检查 Base URL 与接口路径。';
      case null:
        return '未知原因:暂用系统发音。';
    }
  }

  // ═══════════════ 链路自检（v2.35） ═══════════════

  /// TTS 链路自检：把「Key 读到没 / 音色 / 端点 / 引擎档位 / 真发一次请求」
  /// 五步的真实结果摊开给用户看。
  ///
  /// 只诊断：不写 Hive、不写缓存、不出声。目的是让"到底有没有走 DeepSeek"
  /// 变成**看得见的证据**，而不是靠开发者猜。
  Future<VoiceCheckReport> selfCheck() async {
    final cfg = config;
    final List<VoiceCheckStep> steps = <VoiceCheckStep>[];

    final String key = (cfg.apiKey ?? '').trim();
    steps.add(VoiceCheckStep(
      label: 'API Key',
      ok: key.isNotEmpty,
      message: key.isEmpty ? _missingKeyHint() : '已读到 ${maskKey(key)}',
    ));

    final String accent = _accentOf(loadTtsAccent());
    final String voice = cfg.voiceFor(accent);
    steps.add(VoiceCheckStep(
      label: '音色',
      ok: voice.isNotEmpty,
      message: voice.isEmpty
          ? '没选音色：在「DeepSeek 音色」里点一下（海星·女声 / 暗潮·男声）'
          : '当前音色 $voice（${_voiceLabel(voice)}）',
    ));

    final Uri? uri = cfg.buildEndpoint();
    steps.add(VoiceCheckStep(
      label: '接口地址',
      ok: uri != null,
      message: uri?.toString() ??
          '无效：检查「API 设置」里的 Base URL 与「接口路径」',
    ));

    final (bool engineOk, String engineMsg) = switch (cfg.engine) {
      VoiceEngine.system => (
          false,
          '现在是「系统发音」档：**不会**请求 DeepSeek。改成「自动」或「DeepSeek 语音」'
        ),
      VoiceEngine.deepseek => (true, 'DeepSeek 语音（失败才回退系统发音）'),
      VoiceEngine.auto => (true, '自动 · 优先 DeepSeek 语音'),
    };
    steps.add(
        VoiceCheckStep(label: '引擎档位', ok: engineOk, message: engineMsg));

    if (uri == null || key.isEmpty || voice.isEmpty) {
      return VoiceCheckReport(title: '朗读（TTS）', steps: steps);
    }

    // 真发一次：这是唯一能证明"audio 是从 DeepSeek 下来的"的一步
    final _Synth synth = await _synthesize(
      cfg,
      text: 'ReadFlow voice check, one two three.',
      voice: voice,
    );
    if (synth.ok) {
      final List<int> bytes = synth.bytes!;
      final String fmt = describeAudioFormat(bytes);
      steps.add(VoiceCheckStep(
        label: '真发一次请求',
        ok: fmt != '未知',
        message: fmt == '未知'
            ? '接口回了 ${describeBytes(bytes.length)}，但不是能认出的音频格式'
            : '收到 ${describeBytes(bytes.length)} 的 $fmt 音频 —— '
                '这段是从 DeepSeek 接口下来的，不是系统合成的',
      ));
    } else {
      steps.add(VoiceCheckStep(
        label: '真发一次请求',
        ok: false,
        message: _testMessage(synth),
      ));
    }
    return VoiceCheckReport(title: '朗读（TTS）', steps: steps);
  }

  /// 没读到语音 Key 时，按用户实际填的东西给"下一步怎么做"。
  ///
  /// 高频踩坑：只在**主槽位**填了 `ark-` 开头的方舟 Key（那是识图用的），
  /// 于是语音一直在用系统发音 —— 用户以为"配了"，听到的却是机械音。
  static String _missingKeyHint() {
    String pri = '';
    String sec = '';
    // Hive 没打开 / 读盘失败都可能发生（自检只是诊断，不能因为读配置而崩）
    try {
      pri = (ApiEndpointConfig.primary.apiKey ?? '').trim().toLowerCase();
      sec = (ApiEndpointConfig.secondary.apiKey ?? '').trim().toLowerCase();
    } catch (_) {}
    final bool priArk = pri.startsWith('ark-');
    final String detail;
    if (priArk && sec.isEmpty) {
      detail = '（主槽位里是方舟 ark- Key，只能识图；语音要 DeepSeek 的 sk- Key）';
    } else if (pri.isNotEmpty && sec.isEmpty && !priArk) {
      detail = '（已填的 Key 不是 sk- 开头，DeepSeek 语音用不了）';
    } else {
      detail = '';
    }
    return '没读到 DeepSeek 语音 Key：去「API 设置」填上 sk- 开头的 DeepSeek Key$detail';
  }


  static String _voiceLabel(String id) {
    switch (id) {
      case VoiceConfig.voiceStella:
        return '海星 · 女声';
      case VoiceConfig.voiceTide:
        return '暗潮 · 男声';
      default:
        return '未知音色';
    }
  }

  // ═══════════════ 资源懒初始化 ═══════════════

  Future<AudioCache?> _ensureCache(VoiceConfig cfg) async {
    final injected = _cache;
    if (injected != null) return injected;
    try {
      final support = await getApplicationSupportDirectory();
      final dir = Directory(p.join(support.path, 'voice_cache'));
      return _cache = AudioCache(
        directory: dir,
        maxEntries: cfg.cacheMaxEntries,
        maxBytes: cfg.cacheMaxBytes,
      );
    } catch (e) {
      // 拿不到支持目录(极端情况):不缓存,直接回退系统发音
      debugPrint('ReadFlow 语音缓存目录不可用: $e');
      return null;
    }
  }

  SystemTtsBackend _ensureSystem() => _system ??= FlutterTtsBackend();

  VoiceAudioPlayer _ensurePlayer() => _player ??= JustAudioVoicePlayer();

  TtsHttpPost _ensureHttp() {
    final injected = _httpPost;
    if (injected != null) return injected;
    final dio = _dioHttp ??= DioTtsHttp();
    return dio.post;
  }

  Future<bool> _playFile(String path, {double speed = 1.0}) async {
    try {
      final VoiceAudioPlayer player = _ensurePlayer();
      // 慢速靠**播放器降速**：DeepSeek TTS 不支持调语速（官方文档明确），
      // 所以合成一次、慢放/正常放都复用同一份音频。
      await player.setSpeed(speed);
      await player.playFile(path);
      return true;
    } catch (e) {
      debugPrint('ReadFlow 语音播放失败: $e');
      return false;
    }
  }

  /// 慢速开关 → 播放器倍速（与服务端无关）
  static double _playSpeed(bool slow) =>
      slow ? VoiceConfig.slowSpeed : VoiceConfig.normalSpeed;

  // ═══════════════ 生命周期 ═══════════════

  /// 打断当前发音(连点/切词时用)
  Future<void> stop() async {
    try {
      await _player?.stop();
    } catch (_) {}
    try {
      await _system?.stop();
    } catch (_) {}
  }

  Future<void> dispose() async {
    await stop();
    try {
      await _player?.dispose();
    } catch (_) {}
    try {
      await _system?.dispose();
    } catch (_) {}
    _player = null;
    _system = null;
    _dioHttp?.close();
    _dioHttp = null;
  }

  /// 档位归一:只认 'us'/'uk',其余一律当"跟随系统"
  static String _accentOf(String? raw) {
    switch (raw) {
      case 'us':
        return 'us';
      case 'uk':
        return 'uk';
      default:
        return 'system';
    }
  }
}
