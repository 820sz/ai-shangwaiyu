import 'package:hive/hive.dart';

import '../../config/constants.dart';
import '../api_endpoint.dart';

/// 语音引擎档位(v2.32 语音竖切)。
///
/// - [auto]:能联网且配置了 DeepSeek 语音 → 用 DeepSeek;其余情况(未配置 /
///   断网 / 接口报错)→ 回退系统发音。日常默认。
/// - [deepseek]:优先 DeepSeek 语音,失败仍回退系统发音(绝不让"点了没声音")。
/// - [system]:只用系统发音(离线最稳,音色一般)。
enum VoiceEngine { auto, deepseek, system }

/// 引擎档位 ↔ Hive 里存的字符串(纯函数,可单测)。
String voiceEngineWire(VoiceEngine engine) => switch (engine) {
      VoiceEngine.auto => 'auto',
      VoiceEngine.deepseek => 'deepseek',
      VoiceEngine.system => 'system',
    };

/// Hive 值 → 引擎档位;未知/损坏一律当"自动",不让配置损坏导致没声音。
VoiceEngine voiceEngineFromWire(Object? raw) {
  switch (raw) {
    case 'deepseek':
      return VoiceEngine.deepseek;
    case 'system':
      return VoiceEngine.system;
    default:
      return VoiceEngine.auto;
  }
}

/// 设置页三选一的文案
String voiceEngineLabel(VoiceEngine engine) => switch (engine) {
      VoiceEngine.auto => '自动(推荐)',
      VoiceEngine.deepseek => 'DeepSeek 语音',
      VoiceEngine.system => '系统发音',
    };

// ── Hive 键(沿用现有 settings box,不新开存储体系) ──
const String voiceKeyEngine = 'voice_engine';
const String voiceKeyModel = 'voice_tts_model';
const String voiceKeyVoiceUs = 'voice_tts_voice_us';
const String voiceKeyVoiceUk = 'voice_tts_voice_uk';
const String voiceKeyPath = 'voice_tts_path';
const String voiceKeySlow = 'voice_slow';
const String voiceKeyCacheEntries = 'voice_cache_max_entries';
const String voiceKeyCacheBytes = 'voice_cache_max_bytes';

/// 语音配置快照(v2.32)。
///
/// 为什么是"每次朗读前现读 Hive":用户在设置页改完音色/引擎就期望**立刻**
/// 生效,不做"保存"按钮;缓存一份等于自己造一致性 bug。Hive 读是本地的,
/// 成本远小于一次发音。
///
/// DeepSeek 的 **model / voice 都不写死**:用户填什么就发什么,留空视为未配置,
/// 直接降级系统发音 —— 官方语音接口的模型名可能变,写死只会让用户"升级后
/// 突然没声音"。
class VoiceConfig {
  const VoiceConfig({
    this.engine = VoiceEngine.auto,
    this.model = '',
    this.voiceUs = voiceStella,
    this.voiceUk = voiceTide,
    this.apiPath = defaultPath,
    this.slow = false,
    this.apiKey,
    this.baseUrl,
    this.cacheMaxEntries = defaultCacheMaxEntries,
    this.cacheMaxBytes = defaultCacheMaxBytes,
  });

  /// DeepSeek 语音合成端点（官方文档：`POST /v1/tools/tts`）。
  ///
  /// 拼在用户已配置的 DeepSeek baseUrl（默认 `https://api.deepseek.com`）后面；
  /// 要换端点改设置页（存 Hive，不写死代码）。
  static const String defaultPath = '/v1/tools/tts';

  /// DeepSeek TTS 的两个音色（官方只有这两个，**没有"美音/英音"之分**）：
  /// `stella` = 海星·女声（默认），`tide` = 暗潮·男声。
  static const String voiceStella = 'stella';
  static const String voiceTide = 'tide';

  /// DeepSeek 请求体里的 `speed`(慢速 0.6× —— 路线图约定的档位)
  static const double slowSpeed = 0.6;
  static const double normalSpeed = 1.0;

  /// 系统 TTS 的 rate(flutter_tts 的刻度,0.5 正常 / 0.35 慢速)
  static const double systemRate = 0.5;
  static const double systemSlowRate = 0.35;

  static const int defaultCacheMaxEntries = 200;
  static const int defaultCacheMaxBytes = 50 * 1024 * 1024;

  final VoiceEngine engine;

  /// DeepSeek TTS 模型名(空 = 未配置)
  final String model;

  /// 美音音色名 / 英音音色名(空 = 未配置;两边都空则整条链路未配置)
  final String voiceUs;
  final String voiceUk;

  /// 语音接口路径(可配:官方若改成别的路径,用户不用等发版)
  final String apiPath;

  /// 慢速开关(词卡/词详情默认是否慢速;听写等场景仍可显式传 slow)
  final bool slow;

  /// 沿用「API 设置」里的 DeepSeek Key / BaseURL(ApiEndpointConfig.secondary)
  final String? apiKey;
  final String? baseUrl;

  /// 缓存上限(条数 / 字节),可配
  final int cacheMaxEntries;
  final int cacheMaxBytes;

  /// 当前档位下该口音用哪个音色:优先本口音,未填就用另一边(用户只填一个
  /// 音色时,美/英两档都能出声,而不是"选英音就没配置")。
  String voiceFor(String accent) {
    final us = voiceUs.trim();
    final uk = voiceUk.trim();
    switch (accent) {
      case 'us':
        return us.isNotEmpty ? us : uk;
      case 'uk':
        return uk.isNotEmpty ? uk : us;
      default:
        return us.isNotEmpty ? us : uk;
    }
  }

  bool get hasApiKey => (apiKey ?? '').trim().isNotEmpty;

  bool get hasModel => model.trim().isNotEmpty;

  bool get hasVoice => voiceFor('us').isNotEmpty;

  /// DeepSeek 语音只要 **Key + 音色**（音色有默认值 stella）⇒ 配了 Key 就能直接出声。
  /// TTS 接口没有 `model` 参数，所以不再要求填模型名（旧字段保留只为兼容老配置）。
  bool get deepseekConfigured => hasApiKey && hasVoice;

  /// 该口音这次能不能真的走 DeepSeek
  bool deepseekReady(String accent) =>
      hasApiKey && voiceFor(accent).isNotEmpty;

  /// 未配置时给界面的"人话"原因(不报错,只说明将用系统发音)
  String missingReason(String accent) {
    if (!hasApiKey) return '未配置 DeepSeek API Key,已用系统发音';
    if (voiceFor(accent).isEmpty) return '未配置 DeepSeek 音色,已用系统发音';
    return 'DeepSeek 语音未配置,已用系统发音';
  }

  /// 慢速开关 → DeepSeek `speed`
  double speedFor(bool slowMode) => slowMode ? slowSpeed : normalSpeed;

  /// 完整语音端点;baseUrl 为空(极端情况)返回 null,由调用方降级。
  Uri? buildEndpoint() {
    final path = apiPath.trim();
    final rawPath = path.isEmpty ? defaultPath : path;
    if (rawPath.toLowerCase().startsWith('http')) return Uri.tryParse(rawPath);
    final base = (baseUrl ?? '').trim();
    if (base.isEmpty) return null;
    return Uri.tryParse(_join(base, rawPath));
  }

  VoiceConfig copyWith({
    VoiceEngine? engine,
    String? model,
    String? voiceUs,
    String? voiceUk,
    String? apiPath,
    bool? slow,
    int? cacheMaxEntries,
    int? cacheMaxBytes,
  }) {
    return VoiceConfig(
      engine: engine ?? this.engine,
      model: model ?? this.model,
      voiceUs: voiceUs ?? this.voiceUs,
      voiceUk: voiceUk ?? this.voiceUk,
      apiPath: apiPath ?? this.apiPath,
      slow: slow ?? this.slow,
      apiKey: apiKey,
      baseUrl: baseUrl,
      cacheMaxEntries: cacheMaxEntries ?? this.cacheMaxEntries,
      cacheMaxBytes: cacheMaxBytes ?? this.cacheMaxBytes,
    );
  }

  /// 从 Hive 读当前配置(同步:朗读回调里不能等异步)。
  /// 任何异常(Hive 未初始化/Key 损坏)→ 回默认"自动 + 全未配置",
  /// 结果是走系统发音 —— 绝不因为配置读不出来而没声音。
  static VoiceConfig load() {
    try {
      final box = Hive.box(AppConstants.hiveBoxSettings);
      final (ApiEndpointConfig endpoint, String? voiceKey) = _voiceSlot();
      return VoiceConfig(
        engine: voiceEngineFromWire(box.get(voiceKeyEngine)),
        model: _str(box.get(voiceKeyModel)),
        // 老版本可能存过空音色(v2.33.2 的设置页允许留空)——
        // 空就用官方默认音色，否则"填过设置但音色空"会一直走系统发音。
        voiceUs: _voiceOr(_str(box.get(voiceKeyVoiceUs))),
        voiceUk: _voiceOr(_str(box.get(voiceKeyVoiceUk))),
        apiPath: _pathOr(box.get(voiceKeyPath)),
        slow: box.get(voiceKeySlow) == true,
        apiKey: voiceKey,
        baseUrl: endpoint.baseUrl,
        cacheMaxEntries: _positiveInt(
            box.get(voiceKeyCacheEntries), defaultCacheMaxEntries),
        cacheMaxBytes: _positiveInt(
            box.get(voiceKeyCacheBytes), defaultCacheMaxBytes),
      );
    } catch (_) {
      return const VoiceConfig(engine: VoiceEngine.auto);
    }
  }

  /// 把"语音设置"这一组键写回 Hive(Key/BaseURL 仍由 API 设置页管,不在这里写)。
  Future<void> save() async {
    try {
      final box = Hive.box(AppConstants.hiveBoxSettings);
      await box.put(voiceKeyEngine, voiceEngineWire(engine));
      await box.put(voiceKeyModel, model.trim());
      await box.put(voiceKeyVoiceUs, voiceUs.trim());
      await box.put(voiceKeyVoiceUk, voiceUk.trim());
      await box.put(
          voiceKeyPath, apiPath.trim().isEmpty ? defaultPath : apiPath.trim());
      await box.put(voiceKeySlow, slow);
      await box.put(voiceKeyCacheEntries, cacheMaxEntries);
      await box.put(voiceKeyCacheBytes, cacheMaxBytes);
    } catch (_) {
      // 写盘失败不抛到界面:下次朗读仍读得到旧值,不会卡住
    }
  }

  /// 挑「哪一槽的 Key 能用来念语音」。
  ///
  /// 语音(TTS)只能走 **DeepSeek 官方接口**，所以只能用 DeepSeek 的 Key。
  /// 但 App 的槽位语义是：主槽位=方舟多模态、副槽位=专项文本(DeepSeek)；
  /// 用户完全可能只填主槽位，而且填的是 `ark-` 开头的方舟 Key。
  ///
  /// v2.34.0 的"哪槽有 Key 用哪槽"在这种情况下会把方舟 Key 发到
  /// `api.deepseek.com/v1/tools/tts` → 401/404 → 静默回退系统发音，
  /// **用户听到的就是"还是那个机械音"**，且界面上写着"已配置"。
  ///
  /// 现在的判定（纯逻辑，可单测）：
  /// 1. `sk-` 开头的 Key 才可能是 DeepSeek（官方或中转站）→ 优先副槽位，其次主槽位；
  /// 2. 两槽都没有 `sk-` Key → 当作**未配置**（Key 抹空），
  ///    界面如实写"未配置 → 用系统发音"，并告诉用户该填哪种 Key。
  static (ApiEndpointConfig, String?) _voiceSlot() {
    final ApiEndpointConfig sec = ApiEndpointConfig.secondary;
    final ApiEndpointConfig pri = ApiEndpointConfig.primary;
    final String secKey = (sec.apiKey ?? '').trim();
    final String priKey = (pri.apiKey ?? '').trim();

    bool usable(String key) {
      if (key.isEmpty) return false;
      // sk- = DeepSeek（官方 / 中转站）。ark- / 其它 = 方舟族，念不了 DeepSeek 的语音
      return key.toLowerCase().startsWith('sk-');
    }

    if (usable(secKey)) return (sec, secKey);
    if (usable(priKey)) return (pri, priKey);
    // 没有可用语音 Key：回副槽位（DeepSeek 默认端点），Key 给 null
    // —— deepseekConfigured 因此为 false，界面如实说"未配置"。
    return (sec, null);
  }

  static String _str(Object? v) => v is String ? v.trim() : '';
  /// 音色空 → 用官方默认（stella）；非空原样保留（含用户自定义写法）
  static String _voiceOr(String v, {String fallback = voiceStella}) =>
      v.isEmpty ? fallback : v;

  static String _pathOr(Object? v) {
    final s = _str(v);
    return s.isEmpty ? defaultPath : s;
  }

  static int _positiveInt(Object? v, int fallback) =>
      (v is int && v > 0) ? v : fallback;

  static String _join(String base, String path) {
    final b = base.endsWith('/') ? base.substring(0, base.length - 1) : base;
    final p = path.startsWith('/') ? path : '/$path';
    return '$b$p';
  }
}
