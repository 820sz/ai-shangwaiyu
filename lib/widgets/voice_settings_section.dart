/// 「语音与发音」设置区（v2.33 补齐，Rf 组件）。
///
/// 为什么单独一个 widget：外观页(主题/预览/开屏)是**设备外观**，语音是**发音与识别**，
/// 但都归属于"这台机器怎么说话"，放同一页比再开一个二级页少一次点击。
///
/// 这里全是**可配置、不写死**的项：
/// - TTS：引擎档位（自动 / DeepSeek / 系统）、模型名、美/英音色名、接口路径、慢速；
/// - 识别(ASR)：模型名、接口路径；
/// - 口音（美/英/跟随系统）沿用它原来的存储（`tts_accent.dart`）。
///
/// 状态一律**如实**：没配就写"未配置 → 用系统发音"，不假装可用。
library;

import 'package:flutter/material.dart';

import '../config/v4_theme.dart';
import '../services/tts_accent.dart';
import '../services/voice/asr_service.dart';
import '../services/voice/voice_config.dart';
import '../services/voice/voice_service.dart';
import 'rf/rf.dart';

class VoiceSettingsSection extends StatefulWidget {
  const VoiceSettingsSection({super.key});

  @override
  State<VoiceSettingsSection> createState() => _VoiceSettingsSectionState();
}

class _VoiceSettingsSectionState extends State<VoiceSettingsSection> {
  late VoiceConfig _cfg;
  late String _accent;
  bool _asrConfigured = false;

  final TextEditingController _model = TextEditingController();
  final TextEditingController _voiceUs = TextEditingController();
  final TextEditingController _voiceUk = TextEditingController();
  final TextEditingController _ttsPath = TextEditingController();
  final TextEditingController _asrModel = TextEditingController();
  final TextEditingController _asrPath = TextEditingController();

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _cfg = VoiceConfig.load();
    _accent = loadTtsAccent();
    _model.text = _cfg.model;
    _voiceUs.text = _cfg.voiceUs;
    _voiceUk.text = _cfg.voiceUk;
    _ttsPath.text = _cfg.apiPath;
    _asrConfigured = AsrService.instance.configured;
    _asrModel.text =
        _hiveString(AsrService.keyAsrModel) ?? '';
    _asrPath.text = _hiveString(AsrService.keyAsrPath) ?? AsrService.defaultAsrPath;
  }

  String? _hiveString(String key) {
    try {
      return AsrService.configValue(key)?.toString();
    } catch (_) {
      return null;
    }
  }

  @override
  void dispose() {
    _model.dispose();
    _voiceUs.dispose();
    _voiceUk.dispose();
    _ttsPath.dispose();
    _asrModel.dispose();
    _asrPath.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    _cfg = _cfg.copyWith(
      model: _model.text.trim(),
      voiceUs: _voiceUs.text.trim(),
      voiceUk: _voiceUk.text.trim(),
      apiPath: _ttsPath.text.trim().isEmpty
          ? VoiceConfig.defaultPath
          : _ttsPath.text.trim(),
    );
    await _cfg.save();
    await AsrService.setConfig(
      model: _asrModel.text.trim(),
      path: _asrPath.text.trim(),
    );
    await saveTtsAccent(_accent);
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已保存 —— 之后朗读/跟读都用这套设置')),
    );
  }

  Future<void> _preview() async {
    final VoiceResult r = await VoiceService.instance.preview(
      VoiceService.previewText,
      accent: _accent,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          r.ok
              ? '正在用「${r.engineLabel}」朗读${r.fromCache ? '（缓存）' : ''}'
              : '没读出来：${r.note ?? '未知原因'}',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        RfCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('朗读引擎', style: RfType.rowTitle(s)),
              const SizedBox(height: 2),
              Text(
                VoiceService.instance.statusText,
                style: RfType.meta(s),
              ),
              const SizedBox(height: RfGap.xs),
              Wrap(
                spacing: RfGap.xs,
                runSpacing: RfGap.xs,
                children: <Widget>[
                  for (final (VoiceEngine e, String label) in <(VoiceEngine, String)>[
                    (VoiceEngine.auto, '自动'),
                    (VoiceEngine.deepseek, 'DeepSeek 语音'),
                    (VoiceEngine.system, '系统发音'),
                  ])
                    RfPillButton(
                      label: label,
                      selected: _cfg.engine == e,
                      onTap: () => setState(() {
                        _cfg = _cfg.copyWith(engine: e);
                      }),
                    ),
                ],
              ),
              const SizedBox(height: RfGap.sm),
              _field('模型名（留空 = 未配置）', _model, hint: '例如你的 TTS 模型名'),
              _field('美音音色名', _voiceUs, hint: '例如 alloy / female-1'),
              _field('英音音色名', _voiceUk, hint: '例如 en-GB 音色名'),
              _field('接口路径', _ttsPath, hint: VoiceConfig.defaultPath),
              const SizedBox(height: RfGap.xs),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text('口音', style: RfType.rowTitle(s)),
                  ),
                  for (final String a in <String>['us', 'uk', 'system'])
                    Padding(
                      padding: const EdgeInsets.only(left: RfGap.xs),
                      child: RfPillButton(
                        label: switch (a) {
                          'us' => '美音',
                          'uk' => '英音',
                          _ => '跟随系统',
                        },
                        selected: _accent == a,
                        onTap: () => setState(() => _accent = a),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: RfGap.xs),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text('默认慢速', style: RfType.rowTitle(s)),
                        Text(
                          '词卡/词详情默认放慢朗读（听写仍按听写设置）',
                          maxLines: 2,
                          style: RfType.meta(s),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: _cfg.slow,
                    activeThumbColor: s.accent,
                    onChanged: (bool v) =>
                        setState(() => _cfg = _cfg.copyWith(slow: v)),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: RfGap.xs),
        RfCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('语音识别（跟读 / 语音输入）', style: RfType.rowTitle(s)),
              const SizedBox(height: 2),
              Text(
                _asrConfigured
                    ? '已配置：录音会转成文字后核对（只核对文字，不给发音评分）'
                    : '未配置：跟读/语音输入会提示"未配置"，不会假装能用',
                style: RfType.meta(s),
              ),
              const SizedBox(height: RfGap.xs),
              _field('识别模型名（留空 = 未配置）', _asrModel,
                  hint: '以你账号可用的语音识别模型为准'),
              _field('识别接口路径', _asrPath,
                  hint: AsrService.defaultAsrPath),
            ],
          ),
        ),
        const SizedBox(height: RfGap.sm),
        Row(
          children: <Widget>[
            Expanded(
              child: RfSecondaryButton(
                label: '试听',
                icon: Icons.volume_up_rounded,
                expand: true,
                onPressed: _preview,
              ),
            ),
            const SizedBox(width: RfGap.xs),
            Expanded(
              child: RfPrimaryButton(
                label: '保存',
                height: 40,
                onPressed: _save,
              ),
            ),
          ],
        ),
        const SizedBox(height: RfGap.xs),
        RfNotice(
          icon: Icons.info_outline_rounded,
          text: '模型名与音色名以你账号实际可用为准；没配也能用，只是会回退系统发音/不做识别。',
        ),
      ],
    );
  }

  Widget _field(String label, TextEditingController ctrl, {String? hint}) => Padding(
        padding: const EdgeInsets.only(bottom: RfGap.xs),
        child: TextField(
          controller: ctrl,
          style: RfType.body(V4Skin.of(context)).copyWith(fontSize: 13.5),
          decoration: InputDecoration(
            labelText: label,
            hintText: hint,
            isDense: true,
            border: const OutlineInputBorder(),
          ),
        ),
      );
}
