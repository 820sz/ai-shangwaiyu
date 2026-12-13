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
import '../services/voice/voice_selfcheck.dart';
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
  bool _checking = false;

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

  /// 把当前编辑落盘（不弹提示）。自检前也要先调它：
  /// 自检读的是 Hive 里的真实配置，用户刚改还没保存的话，自检必须测"改后的"。
  Future<void> _persist() async {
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
  }

  Future<void> _save() async {
    await _persist();
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已保存 —— 之后朗读/跟读都用这套设置')),
    );
  }

  /// 链路自检：真发一次 TTS + 真发一次识别，把每一步的真实结果摊开。
  ///
  /// 用户反馈过"还是机器音"，光看代码判不出来 —— 这个面板就是给他（和反馈截图）的证据。
  Future<void> _selfCheck() async {
    if (_checking) return;
    setState(() => _checking = true);
    await _persist();
    final VoiceCheckReport tts = await VoiceService.instance.selfCheck();
    final VoiceCheckReport asr = await AsrService.instance.selfCheck();
    if (!mounted) return;
    setState(() => _checking = false);
    await showRfSheet<void>(
      context: context,
      title: '语音链路自检',
      subtitle: '朗读：${tts.headline} · 识别：${asr.headline}',
      body: (BuildContext ctx) => _SelfCheckBody(reports: <VoiceCheckReport>[tts, asr]),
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
              const SizedBox(height: RfGap.xs),
              Text('DeepSeek 音色', style: RfType.rowTitle(s)),
              const SizedBox(height: 2),
              Text('官方只有两个音色；慢速是「播放降速」，不额外计费',
                  style: RfType.meta(s)),
              const SizedBox(height: 4),
              Wrap(
                spacing: RfGap.xs,
                runSpacing: RfGap.xs,
                children: <Widget>[
                  for (final (String id, String label) in <(String, String)>[
                    (VoiceConfig.voiceStella, '海星 · 女声'),
                    (VoiceConfig.voiceTide, '暗潮 · 男声'),
                  ])
                    RfPillButton(
                      label: label,
                      selected: _voiceUs.text.trim() == id,
                      onTap: () => setState(() {
                        // 两个"口音位"都写同一个音色：DeepSeek 没有美/英音之分，
                        // 这样无论用户选美音还是英音，走的都是他挑的这个音色。
                        _voiceUs.text = id;
                        _voiceUk.text = id;
                      }),
                    ),
                ],
              ),
              const SizedBox(height: RfGap.xs),
              // 音色 pills 和下一段「接口路径」之间必须留一口气：
              // 之前贴太近，字段标签会被 pills 的底盘压住（真实渲染里能看到）
              const SizedBox(height: RfGap.xxs),
              _field('接口路径', _ttsPath, hint: VoiceConfig.defaultPath),
              const SizedBox(height: RfGap.xs),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text('系统发音口音', style: RfType.rowTitle(s)),
                        Text('只影响"回退系统发音"时的读音',
                            style: RfType.meta(s)),
                      ],
                    ),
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
              _field('识别接口路径', _asrPath, hint: AsrService.defaultAsrPath),
              Text('识别不需要模型名：用你已配的 DeepSeek Key，录音直接转文字',
                  style: RfType.meta(s)),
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
        const SizedBox(height: RfGap.sm),
        // 自检入口用列表行（和 App 里其它"点一行进下一步"一致），
        // 不用游离的 TertiaryButton：这里点进去是要看一整张结果表的。
        RfCard(
          child: RfListRow(
            icon: Icons.assignment_turned_in_outlined,
            title: _checking ? '正在自检…' : '链路自检',
            subtitle: '真发一次请求，看每一步的真实结果',
            onTap: _checking ? null : _selfCheck,
            last: true,
          ),
        ),
        const SizedBox(height: RfGap.xs),
        RfNotice(
          icon: Icons.info_outline_rounded,
          text: '语音只用 sk- 开头的 DeepSeek Key（主/副槽位都认）；'
              'ark- 开头的方舟 Key 只能识图，念不了语音。'
              '没配也能用，只是会回退系统发音。',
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

/// 自检结果面板：一组步骤，每条给「过没过 + 人话说明」。
///
/// 单独一个 widget 而不是塞进设置页：它只在弹层里出现，也不碰设置状态。
class _SelfCheckBody extends StatelessWidget {
  const _SelfCheckBody({required this.reports});

  final List<VoiceCheckReport> reports;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final Color bad = rfDanger(context);
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      children: <Widget>[
        for (final VoiceCheckReport r in reports) ...<Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 6),
            child: Row(
              children: <Widget>[
                Icon(
                  r.allOk
                      ? Icons.check_circle_rounded
                      : Icons.error_outline_rounded,
                  size: 18,
                  color: r.allOk ? s.accent : bad,
                ),
                const SizedBox(width: 6),
                Text(r.title, style: RfType.rowTitle(s)),
                const SizedBox(width: 8),
                Text(r.headline, style: RfType.meta(s)),
              ],
            ),
          ),
          for (final VoiceCheckStep st in r.steps)
            Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Icon(
                      st.ok ? Icons.check_rounded : Icons.close_rounded,
                      size: 15,
                      color: st.ok ? s.accent : bad,
                    ),
                  ),
                  const SizedBox(width: 7),
                  SizedBox(
                    width: 72,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Text(st.label, style: RfType.meta(s)),
                    ),
                  ),
                  Expanded(child: Text(st.message, style: RfType.body(s))),
                ],
              ),
            ),
        ],
        const SizedBox(height: 2),
        const RfNotice(
          icon: Icons.lightbulb_outline_rounded,
          text: '「真发一次请求」收到了 WAV/MP3 音频，就证明手机确实在用 DeepSeek 语音；'
              '系统合成的机械音不会走到这一步。',
        ),
      ],
    );
  }
}
