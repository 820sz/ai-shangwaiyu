/// 播放页「录音稿」区里的 AI 转写块（v2.41）：公开文稿确实没有、且已配
/// DeepSeek Key 时，在如实无文稿提示下给一行轻确认（不静默扣费）：
///
/// - 未开始：说明「用 DeepSeek 语音识别转写这一集的音频；按用量计费，约 ¥…」
///   + 按钮「用 AI 转写这集」；
/// - 转写中：阶段进度（下载/转码/转写 k/N 段）+ 线性进度条 + `取消`；
/// - 失败：人话原因 + `重试 AI 转写`（绕过 1h 冷却）；
/// - 未配 Key：什么都不画（保持如实无文稿，不诱导去配 Key）。
///
/// 从 `listening_transcript_panel.dart` 拆出的纯展示块（保持单文件 <20KB）；
/// 状态与调用都在面板里。
library;

import 'package:flutter/material.dart';

import '../../../config/v4_theme.dart';
import '../../../services/listening/listening_ai_transcript.dart';
import '../../../widgets/rf/rf.dart';

/// AI 转写：确认按钮 / 进度区 / 取消按钮 / 失败重试按钮 key。
const ValueKey<String> kTranscriptAiStartKey =
    ValueKey<String>('transcript-ai-start');
const ValueKey<String> kTranscriptAiProgressKey =
    ValueKey<String>('transcript-ai-progress');
const ValueKey<String> kTranscriptAiCancelKey =
    ValueKey<String>('transcript-ai-cancel');
const ValueKey<String> kTranscriptAiRetryKey =
    ValueKey<String>('transcript-ai-retry');

class ListeningAiTranscriptBlock extends StatelessWidget {
  const ListeningAiTranscriptBlock({
    super.key,
    required this.configured,
    required this.running,
    required this.progress,
    required this.error,
    required this.duration,
    required this.onStart,
    required this.onCancel,
    required this.onRetry,
  });

  final bool configured;
  final bool running;
  final ListeningAiTranscriptProgress? progress;
  final String? error;
  final Duration duration;
  final VoidCallback onStart;
  final VoidCallback onCancel;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final String? err = error;
    if (running) {
      final ListeningAiTranscriptProgress? p = progress;
      final bool chunked = p?.stage == ListeningAiTranscriptStage.transcribing &&
          (p?.total ?? 0) > 0;
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(
          key: kTranscriptAiProgressKey,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    p?.label ?? '正在 AI 转写…',
                    style: RfType.label(s).copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                RfPillButton(
                  key: kTranscriptAiCancelKey,
                  label: '取消',
                  onTap: onCancel,
                ),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                minHeight: 4,
                backgroundColor: s.surfaceAlt,
                color: s.accent,
                value: chunked ? (p!.done / p.total).clamp(0.0, 1.0) : null,
              ),
            ),
          ],
        ),
      );
    }
    if (err != null) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(err, style: RfType.meta(s).copyWith(color: s.ink)),
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                RfPillButton(
                  key: kTranscriptAiRetryKey,
                  label: '重试 AI 转写',
                  icon: Icons.refresh_rounded,
                  onTap: onRetry,
                ),
              ],
            ),
          ],
        ),
      );
    }
    if (!configured) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            '用 DeepSeek 语音识别转写这一集的音频；'
            '${aiTranscriptFeeEstimate(duration)}',
            style: RfType.meta(s),
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              RfPillButton(
                key: kTranscriptAiStartKey,
                label: '用 AI 转写这集',
                icon: Icons.graphic_eq_rounded,
                onTap: onStart,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
