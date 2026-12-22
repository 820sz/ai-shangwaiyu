/// 听力「读稿」入口（v2.42）：收藏的集 / 播放页录音稿面板共用。
///
/// 行为（按 PLAN §2.2）：
/// 1. 已有影子材料：直接打开（离线可读；播放页有更新稿时才提示是否换新）；
/// 2. 没有：先公开缓存 → AI 缓存 → 公开 `resolve` 一次（带加载态）；
/// 3. 仍没有：明确说「这集还没有录音稿」，给「去播放页」；**绝不**起 AI 转写；
/// 4. 从播放页进来时已加载的稿优先用，不重复请求；有不同 hash 才弹更新确认。
library;

import 'package:flutter/material.dart';

import '../../../services/listening/listening_catalog.dart';
import '../../../services/listening/listening_reader_material.dart';
import '../../../services/listening/listening_transcript.dart';
import '../../../widgets/rf/rf.dart';
import '../material_reader_screen.dart';

/// 收藏弹层每行的「读稿」按钮 key。
ValueKey<String> listeningReadButtonKey(String episodeId) =>
    ValueKey<String>('listening-read-$episodeId');

const ValueKey<String> kListeningReadOldKey =
    ValueKey<String>('listening-read-old-transcript');
const ValueKey<String> kListeningReadNewKey =
    ValueKey<String>('listening-read-new-transcript');
const ValueKey<String> kListeningReadPlayerKey =
    ValueKey<String>('listening-read-go-player');
const ValueKey<String> kListeningReadDismissKey =
    ValueKey<String>('listening-read-dismiss');

/// 读稿按钮：自包含加载态、更新确认、无稿引导与进入阅读器。
class ListeningReadButton extends StatefulWidget {
  const ListeningReadButton({
    super.key,
    required this.episode,
    this.sourceLabel = '',
    this.initialTranscript,
    this.beforeOpen,
    this.onNeedPlayer,
    this.showIcon = false,
    this.resolver,
    this.debugOpenMaterial,
  });

  final ListeningEpisode episode;
  final String sourceLabel;

  /// 播放页当前已展示的稿（有则优先用；不同 hash 会确认更新）。
  final ListeningTranscript? initialTranscript;

  /// 进入阅读器前回调（播放页用它先落进度 + 暂停音频）。
  final Future<void> Function()? beforeOpen;

  /// 无稿时点「去播放页」的动作（收藏弹层里由父级关弹层并打开播放页）。
  final VoidCallback? onNeedPlayer;

  final bool showIcon;

  /// 仅测试可注入：公开文稿解析器（真实走 `ListeningTranscriptService.resolve`）。
  final ListeningTranscriptResolver? resolver;

  /// 仅测试可注入：替代真实 `Navigator.push(MaterialReaderScreen)`。
  final Future<void> Function(BuildContext context, int materialId)?
      debugOpenMaterial;

  @override
  State<ListeningReadButton> createState() => _ListeningReadButtonState();
}

class _ListeningReadButtonState extends State<ListeningReadButton> {
  bool _busy = false;

  Future<void> _run() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final ListeningReaderExisting? existing =
          await ListeningReaderMaterialService.findExisting(widget.episode);
      final ListeningTranscript? initial = widget.initialTranscript;
      bool forceUpdate = false;
      if (existing != null &&
          initial != null &&
          !listeningTranscriptRefMatches(existing.transcriptRef, initial)) {
        if (!mounted) return;
        final bool? useNew = await _askUseNew();
        if (useNew == null || !mounted) return;
        forceUpdate = useNew;
      }
      final ListeningReaderMaterialResult result =
          await ListeningReaderMaterialService.ensureMaterial(
        widget.episode,
        sourceLabel: widget.sourceLabel,
        transcript: initial,
        forceUpdate: forceUpdate,
        resolver: widget.resolver,
      );
      if (!mounted) return;
      final int? materialId = result.materialId;
      if (!result.ok || materialId == null) {
        await _showNotReady(result);
        return;
      }
      await widget.beforeOpen?.call();
      if (!mounted) return;
      final Future<void> Function(BuildContext, int)? debugOpen =
          widget.debugOpenMaterial;
      if (debugOpen != null) {
        await debugOpen(context, materialId);
        return;
      }
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => MaterialReaderScreen(materialId: materialId),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool?> _askUseNew() {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('录音稿有更新'),
        content: const Text(
          '这集有了新的录音稿。使用新稿会重建正文；旧译文和 AI 笔记可能对不上原文，'
          '已收的单词不受影响。',
        ),
        actions: <Widget>[
          TextButton(
            key: kListeningReadOldKey,
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('继续读旧稿'),
          ),
          FilledButton(
            key: kListeningReadNewKey,
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('使用新稿'),
          ),
        ],
      ),
    );
  }

  Future<void> _showNotReady(ListeningReaderMaterialResult result) async {
    final bool failed = result.status == ListeningReaderMaterialStatus.failed;
    final bool canGoPlayer = !failed && widget.onNeedPlayer != null;
    final String title = failed ? '读稿准备失败' : '这集还没有录音稿';
    final String body = failed
        ? (result.message ?? '请稍后重试')
        : '还没拿到可读的录音稿。去播放页重试公开文稿，或在播放页确认 AI 转写'
            '（不会自动扣费）。';
    final bool? goPlayer = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: <Widget>[
          TextButton(
            key: kListeningReadDismissKey,
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('知道了'),
          ),
          if (canGoPlayer)
            FilledButton(
              key: kListeningReadPlayerKey,
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('去播放页'),
            ),
        ],
      ),
    );
    if (goPlayer == true) widget.onNeedPlayer?.call();
  }

  @override
  Widget build(BuildContext context) {
    return RfPillButton(
      label: _busy ? '准备中…' : '读稿',
      icon: widget.showIcon ? Icons.menu_book_rounded : null,
      onTap: _busy ? null : _run,
    );
  }
}
