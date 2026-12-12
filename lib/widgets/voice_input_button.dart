/// 语音输入按钮（v2.33）：点一下录音，再点一下停 → 转文字 → 交给调用方填进输入框。
///
/// 为什么做成小组件而不是每个页面各写一份：录音/转写/降级三件事在三个页面
/// （写句练习、写作工坊、跟读）行为必须**完全一致**，独立实现必然走样。
///
/// 诚实降级（全部走 SnackBar 说人话，不静默失败）：
/// - 没配识别模型 → "还没配置语音识别"
/// - 没给麦克风权限 → 提示去设置里允许
/// - 识别失败 → 原样给原因
///
/// 纪律：转出来的文字**只填进输入框**，由用户确认/编辑后再提交——不做"自动提交"。
library;

import 'dart:io';

import 'package:flutter/material.dart';

import '../config/v4_theme.dart';
import '../services/voice/asr_service.dart';
import '../services/voice/audio_recorder.dart';
import 'rf/rf.dart';

class VoiceInputButton extends StatefulWidget {
  const VoiceInputButton({
    super.key,
    required this.onText,
    this.language = 'en',
    this.tooltip = '说一句，转成文字',
  });

  /// 转写成功后回调（文本已 trim）
  final ValueChanged<String> onText;

  /// BCP-47 语言：写句/跟读用 'en'，写作工坊中文可用 'zh'
  final String language;

  final String tooltip;

  @override
  State<VoiceInputButton> createState() => _VoiceInputButtonState();
}

class _VoiceInputButtonState extends State<VoiceInputButton> {
  bool _recording = false;
  bool _busy = false;

  Future<void> _toggle() async {
    if (_busy) return;
    if (_recording) {
      await _finish();
      return;
    }
    setState(() => _busy = true);
    final RecordingOutcome started = await AudioRecorder.start();
    if (!mounted) return;
    if (!started.ok) {
      setState(() => _busy = false);
      _toast(started.note ?? '录音没启动');
      return;
    }
    setState(() {
      _busy = false;
      _recording = true;
    });
  }

  Future<void> _finish() async {
    setState(() {
      _recording = false;
      _busy = true;
    });
    final RecordingOutcome stopped = await AudioRecorder.stop();
    if (!mounted) return;
    if (!stopped.ok || stopped.path == null) {
      setState(() => _busy = false);
      _toast(stopped.note ?? '这次没录到声音');
      return;
    }
    final AsrResult r = await AsrService.instance.transcribe(
      File(stopped.path!),
      language: widget.language,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (!r.ok) {
      _toast(r.note ?? '没听清，再说一遍');
      return;
    }
    widget.onText(r.text);
    _toast('已转成文字，确认没问题再提交');
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    // 录音中 = 主题的 error 色（深色下自动变亮，不写裸色值触发硬编码闸门）
    final Color recordColor = Theme.of(context).colorScheme.error;
    final Color fg = _recording ? recordColor : s.ink;
    return Tooltip(
      message: _recording ? '停止录音' : widget.tooltip,
      child: RfTapScale(
        onTap: _busy ? null : _toggle,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: _recording
                ? recordColor.withValues(alpha: 0.12)
                : s.surfaceAlt.withValues(alpha: s.dark ? 0.9 : 0.75),
            borderRadius: BorderRadius.circular(RfRadius.control),
            border: Border.all(
              color: _recording ? fg : RfGlass.hairline(s),
              width: _recording ? 1.4 : 1,
            ),
          ),
          child: _busy
              ? Center(
                  child: SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(s.accent),
                    ),
                  ),
                )
              : Icon(
                  _recording ? Icons.stop_rounded : Icons.mic_rounded,
                  size: 20,
                  color: fg,
                ),
        ),
      ),
    );
  }
}
