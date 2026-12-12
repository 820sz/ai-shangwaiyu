/// 跟读练习页(v2.33)：听示范 → 录一句 → 转文字 → 报漏词/多词。
///
/// 为什么示范音是 TTS 而不是主播原声：我们**没有音频时间戳**（只有节目简介文字），
/// 没法把某一句定位到音频里的某一秒。所以这一页老实做成"跟读这句文字"：
/// - 示范音 = 系统/DeepSeek 发音（页面顶部写明，不冒充主播语调）；
/// - 对比 = 词级 diff（漏词红、多词下划线），**不给音素级发音分**；
/// - 没配识别模型/没授权，明确说原因，不留假按钮。
library;

import 'dart:io';

import 'package:flutter/material.dart';

import '../../../config/v4_theme.dart';
import '../../../services/listening/listening_shadowing.dart';
import '../../../services/voice/asr_service.dart';
import '../../../services/voice/audio_recorder.dart';
import '../../../services/voice/voice_service.dart';
import '../../../services/voice/word_diff.dart';
import '../../../widgets/rf/rf.dart';

class ListeningShadowingScreen extends StatefulWidget {
  const ListeningShadowingScreen({
    super.key,
    required this.summary,
    required this.sourceLabel,
    this.episodeTitle = '',
  });

  /// 节目简介（从里面切跟读句）
  final String summary;

  final String sourceLabel;
  final String episodeTitle;

  @override
  State<ListeningShadowingScreen> createState() =>
      _ListeningShadowingScreenState();
}

class _ListeningShadowingScreenState extends State<ListeningShadowingScreen> {
  late final List<String> _sentences = ReferenceSentences.from(widget.summary);

  /// 每句的录音状态与结果
  int? _recordingIndex;
  int? _busyIndex;
  final Map<int, AsrResult> _results = <int, AsrResult>{};
  final Map<int, WordDiffResult> _diffs = <int, WordDiffResult>{};

  @override
  void dispose() {
    AudioRecorder.cancel();
    VoiceService.instance.stop();
    super.dispose();
  }

  Future<void> _demo(int i) async {
    await VoiceService.instance.speakSentence(
      _sentences[i],
      accent: 'us',
    );
  }

  Future<void> _toggleRecord(int i) async {
    if (_busyIndex != null) return;
    if (_recordingIndex == i) {
      await _finish(i);
      return;
    }
    if (_recordingIndex != null) {
      await AudioRecorder.cancel();
      if (mounted) setState(() => _recordingIndex = null);
    }
    // 录音前先停示范音，免得录进去
    await VoiceService.instance.stop();
    final RecordingOutcome started = await AudioRecorder.start();
    if (!mounted) return;
    if (!started.ok) {
      _toast(started.note ?? '录音没启动');
      return;
    }
    setState(() => _recordingIndex = i);
  }

  Future<void> _finish(int i) async {
    setState(() {
      _recordingIndex = null;
      _busyIndex = i;
    });
    final RecordingOutcome stopped = await AudioRecorder.stop();
    if (!mounted) return;
    if (!stopped.ok || stopped.path == null) {
      setState(() => _busyIndex = null);
      _toast(stopped.note ?? '这次没录到声音');
      return;
    }
    final AsrResult r =
        await AsrService.instance.transcribe(File(stopped.path!));
    if (!mounted) return;
    setState(() {
      _busyIndex = null;
      _results[i] = r;
      if (r.ok) {
        _diffs[i] = WordDiff.compare(_sentences[i], r.text);
      }
    });
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return RfPage(
      title: '跟读',
      eyebrow: widget.sourceLabel,
      scroll: false,
      body: _sentences.isEmpty
          ? const RfEmptyState(
              icon: Icons.record_voice_over_outlined,
              title: '这一集简介切不出适合跟读的句子',
              hint: '换一集（Life Kit / Planet Money 的简介一般够长）',
            )
          : ListView(
              padding: RfGap.page,
              children: <Widget>[
                const RfNotice(
                  icon: Icons.info_outline_rounded,
                  text: '示范音是系统/DeepSeek 发音，不是主播原声（没有逐字稿与时间戳）；'
                      '对比只报漏词/多词，不做音素级发音评分。',
                ),
                const SizedBox(height: RfGap.sm),
                for (int i = 0; i < _sentences.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: RfGap.sm),
                    child: _sentenceCard(s, i),
                  ),
              ],
            ),
    );
  }

  Widget _sentenceCard(V4Skin s, int i) {
    final bool recording = _recordingIndex == i;
    final bool busy = _busyIndex == i;
    final AsrResult? result = _results[i];
    final WordDiffResult? diff = _diffs[i];
    return RfCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('第 ${i + 1} 句', style: RfType.meta(s)),
          const SizedBox(height: 2),
          Text(_sentences[i], style: RfType.rowTitle(s)),
          const SizedBox(height: RfGap.sm),
          Row(
            children: <Widget>[
              Expanded(
                child: RfSecondaryButton(
                  label: '听示范',
                  icon: Icons.volume_up_rounded,
                  expand: true,
                  onPressed: recording ? null : () => _demo(i),
                ),
              ),
              const SizedBox(width: RfGap.xs),
              Expanded(
                child: RfPrimaryButton(
                  label: recording ? '停止' : (busy ? '识别中…' : '跟读'),
                  icon: recording
                      ? Icons.stop_rounded
                      : Icons.mic_rounded,
                  height: 40,
                  loading: busy,
                  onPressed: busy ? null : () => _toggleRecord(i),
                ),
              ),
            ],
          ),
          if (result != null && !result.ok) ...<Widget>[
            const SizedBox(height: RfGap.xs),
            RfNotice(
              icon: Icons.error_outline_rounded,
              text: result.note ?? '没听清，再录一次',
            ),
          ],
          if (result != null && result.ok) ...<Widget>[
            const SizedBox(height: RfGap.xs),
            Text(
              '你说的是：${result.text}',
              style: RfType.meta(s),
            ),
            const SizedBox(height: 6),
            if (diff != null) ...<Widget>[
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: <Widget>[
                  for (final WordDiffToken t in diff.tokens)
                    _token(s, t),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '${diff.verdict} · 词准确率 ${(diff.accuracy * 100).round()}%',
                style: RfType.meta(s),
              ),
              const SizedBox(height: 2),
              for (final String h in WordDiff.hints(diff))
                Text('· $h', style: RfType.metaFaint(s)),
            ],
          ],
        ],
      ),
    );
  }

  Widget _token(V4Skin s, WordDiffToken t) {
    // 漏词用主题 error 色（深色下自动变亮），不写裸色值
    final Color errColor = Theme.of(context).colorScheme.error;
    final Color fg = switch (t.kind) {
      WordDiffKind.match => s.ink,
      WordDiffKind.missing => errColor,
      WordDiffKind.extra => s.inkSoft,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: switch (t.kind) {
          WordDiffKind.match => s.surfaceAlt.withValues(alpha: 0.6),
          WordDiffKind.missing => errColor.withValues(alpha: 0.10),
          WordDiffKind.extra => Colors.transparent,
        },
        borderRadius: BorderRadius.circular(6),
        border: t.kind == WordDiffKind.extra
            ? Border.all(color: RfGlass.hairline(s))
            : null,
      ),
      child: Text(
        switch (t.kind) {
          WordDiffKind.match => t.text,
          WordDiffKind.missing => t.text,
          WordDiffKind.extra => '+${t.text}',
        },
        style: RfType.meta(s).copyWith(
          fontSize: 13,
          color: fg,
          decoration: t.kind == WordDiffKind.missing
              ? TextDecoration.lineThrough
              : null,
        ),
      ),
    );
  }
}
