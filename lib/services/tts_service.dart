import 'voice/voice_service.dart';

/// 系统 TTS 朗读服务(v1.5.0 词汇发音)。
///
/// **v2.32 起它只是兼容壳**:真正的发音统一走 [VoiceService]
/// (DeepSeek 语音 → 失败/未配置/离线回退系统发音 → 本地缓存)。
/// 保留这一层是为了**不批量改老调用点**:复习页 / 生词本 / 生词详情 /
/// 听写 / 四阶练习等十几处仍按原签名调用,行为不变、声音升级。
///
/// 新代码请直接用 `VoiceService.instance.speakWord/speakSentence`
/// (能拿到 [VoiceResult],可如实告诉用户"当前使用系统发音")。
class TtsService {
  TtsService._();
  static final TtsService instance = TtsService._();

  VoiceService get _voice => VoiceService.instance;

  /// 朗读文本(英语)。连续点击自动打断上一次。
  /// 返回是否成功启动;失败不抛异常,调用方可静默或提示。
  Future<bool> speak(String text) => _ok(_voice.speakWord(text, accent: 'system'));

  /// 按用户选择的音色朗读(v2.0):读一次 Hive 里的档位,映射成语言码。
  /// 词条/复习卡/详情页都走这个入口,保证"设置里选什么就念什么"。
  Future<bool> speakPreferred(String text) =>
      _ok(_voice.speakPreferredWord(text));

  /// 慢速朗读(v2.2 听写):语速降到 0.35 —— 听写练习里"听不清"的第一反应
  /// 是放慢,而不是反复重放同一速度(后者只是重复听不清)
  Future<bool> speakSlow(String text) =>
      _ok(_voice.speakWord(text, accent: 'system', slow: true));

  /// 慢速 + 用户音色(听写默认用这个)
  Future<bool> speakSlowPreferred(String text) =>
      _ok(_voice.speakPreferredWord(text, slow: true));

  /// [language] 为 null → 用引擎当前语言(即"跟随系统"),
  /// 同时把语言恢复成默认,避免残留上一次的英/美选择。
  ///
  /// 保留原签名:老调用点如果传了别的语言码(非英/美),仍按"跟随系统"念,
  /// 不为了这条冷路径把门面签名改掉。
  Future<bool> speakWithLanguage(String text, String? language) {
    final accent = switch (language) {
      'en-GB' => 'uk',
      'en-US' => 'us',
      _ => 'system',
    };
    return _ok(_voice.speakWord(text, accent: accent));
  }

  Future<void> stop() => _voice.stop();

  static Future<bool> _ok(Future<VoiceResult> pending) async {
    try {
      final result = await pending;
      return result.ok;
    } catch (_) {
      return false;
    }
  }
}
