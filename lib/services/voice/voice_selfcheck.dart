/// 语音链路自检(v2.35)。
///
/// ## 为什么要有它
/// 用户反馈过"发音还是机械的机器音、不是 DeepSeek 语音"。这种问题**读代码判不出来**：
/// 代码写得对，但真机上可能是 Key 没读到 / 用户选在「系统发音」档 / 接口 404 /
/// 返回 403 / 压根没发请求。只有**真发一次请求**才知道卡在哪一步。
///
/// 所以自检把每一步的真实结果摊开给用户看（也会出现在反馈截图里），
/// 不是只给一个"成功/失败"。
///
/// 纪律：
/// - 只读、只诊断，不改配置、不写缓存、不出声；
/// - 不打印完整 Key（只留末 4 位）；
/// - 任何一步失败都给"下一步怎么做"，不出现堆栈和 URL 参数。
library;

import 'dart:typed_data';

/// 自检的一步
class VoiceCheckStep {
  const VoiceCheckStep({
    required this.label,
    required this.ok,
    required this.message,
  });

  /// 步骤名（左列，短）
  final String label;

  /// 这一步过没过
  final bool ok;

  /// 人话说明（含"下一步怎么办"）
  final String message;

  Map<String, Object?> toJson() =>
      <String, Object?>{'label': label, 'ok': ok, 'message': message};
}

/// 一条链路的自检结果（TTS 一组、识别一组）
class VoiceCheckReport {
  const VoiceCheckReport({required this.title, required this.steps});

  final String title;
  final List<VoiceCheckStep> steps;

  bool get isEmpty => steps.isEmpty;

  bool get allOk => steps.isNotEmpty && steps.every((VoiceCheckStep s) => s.ok);

  int get failedCount =>
      steps.where((VoiceCheckStep s) => !s.ok).length;

  /// 结论一句话（界面标题下方）
  String get headline {
    if (isEmpty) return '没有检查项';
    if (allOk) return '全部通过';
    return '有 $failedCount 项没过';
  }

  /// 给人看的一行摘要（复制给开发者/贴反馈用）
  String get summary => [
        '$title: $headline',
        for (final VoiceCheckStep s in steps)
          '${s.ok ? 'OK  ' : 'FAIL'} ${s.label} — ${s.message}',
      ].join('\n');
}

/// 音频魔数 → 人话格式名（判断"返回的到底是不是音频"）
///
/// 只认常见的四种：WAV(RIFF) / MP3(ID3 或帧同步) / OGG / M4A(ftyp)。
/// 认不出就返回 `未知`，不要瞎猜成"是音频"。
String describeAudioFormat(List<int> bytes) {
  if (bytes.length >= 12) {
    final String head = String.fromCharCodes(bytes.sublist(0, 4));
    if (head == 'RIFF' &&
        String.fromCharCodes(bytes.sublist(8, 12)) == 'WAVE') {
      return 'WAV';
    }
    if (head == 'OggS') return 'OGG';
    // MP4/M4A：第 4–8 字节是 box 类型 'ftyp'
    if (String.fromCharCodes(bytes.sublist(4, 8)) == 'ftyp') return 'M4A';
  }
  if (bytes.length >= 3 &&
      bytes[0] == 0x49 &&
      bytes[1] == 0x44 &&
      bytes[2] == 0x33) {
    return 'MP3';
  }
  if (bytes.length >= 2 && bytes[0] == 0xFF && (bytes[1] & 0xE0) == 0xE0) {
    return 'MP3';
  }
  return '未知';
}

/// 是不是真的音频（自检用；未知一律算"不是"）
bool looksLikeAudioBytes(List<int> bytes) => describeAudioFormat(bytes) != '未知';

/// 生成一段**静音** WAV(16 位 PCM 单声道)，给识别自检当探针文件。
///
/// 为什么用静音：自检只想知道"接口认不认这个 Key、这个格式、这个端点"，
/// 不需要真说话；静音 300ms 约 9.6KB，远小于接口上限。
Uint8List silentWav({int millis = 300, int sampleRate = 16000}) {
  final int frames = (sampleRate * millis / 1000).round();
  final int dataLen = frames * 2; // 16 位 = 2 字节/采样
  final Uint8List out = Uint8List(44 + dataLen);
  final ByteData bd = ByteData.view(out.buffer);

  void ascii(int offset, String s) {
    for (int i = 0; i < s.length; i++) {
      out[offset + i] = s.codeUnitAt(i);
    }
  }

  ascii(0, 'RIFF');
  bd.setUint32(4, 36 + dataLen, Endian.little); // RIFF 之后的总长
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  bd.setUint32(16, 16, Endian.little); // fmt 块长
  bd.setUint16(20, 1, Endian.little); // PCM
  bd.setUint16(22, 1, Endian.little); // 单声道
  bd.setUint32(24, sampleRate, Endian.little);
  bd.setUint32(28, sampleRate * 2, Endian.little); // byteRate
  bd.setUint16(32, 2, Endian.little); // blockAlign
  bd.setUint16(34, 16, Endian.little); // bitsPerSample
  ascii(36, 'data');
  bd.setUint32(40, dataLen, Endian.little);
  // 41..end 已经是 0 = 静音
  return out;
}

/// 字节数 → 人话（自检里说明"收到了多大一段音频"）
String describeBytes(int bytes) {
  if (bytes <= 0) return '0 字节';
  if (bytes < 1024) return '$bytes 字节';
  final double kb = bytes / 1024;
  if (kb < 1024) return '${kb.toStringAsFixed(1)} KB';
  return '${(kb / 1024).toStringAsFixed(2)} MB';
}

/// Key 打码：只留末 4 位（自检界面/反馈截图里绝不能出现完整 Key）
String maskKey(String key) {
  final String k = key.trim();
  if (k.isEmpty) return '（空）';
  if (k.length <= 4) return '****';
  return '****${k.substring(k.length - 4)}（${k.length} 位）';
}
