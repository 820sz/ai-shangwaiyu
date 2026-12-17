/// 录音稿「全文」弹层（v2.40）：更大字、随播放高亮/自动滚/点句跳转。
///
/// 统一走 `showRfSheet`（标题 17 w700 + 右上关闭 + 底部圆角），不自己拼
/// `showModalBottomSheet`；头部 `全文 · 第 k/N 句` 随当前句实时更新。
library;

import 'package:flutter/material.dart';

import '../../../config/v4_theme.dart';
import '../../../services/listening/listening_transcript.dart';
import '../../../widgets/rf/rf.dart';
import 'listening_transcript_row.dart';

/// 全文弹层根 key。
const ValueKey<String> kTranscriptSheetKey =
    ValueKey<String>('transcript-full-sheet');

/// 当前句（全文弹层）的 key（与播放页区分，弹层打开时两者同时在树里）。
const ValueKey<String> kTranscriptSheetActiveKey =
    ValueKey<String>('transcript-sheet-active-sentence');

/// 全文弹层里 `跟随播放` 开关 key（弹层与播放页同时在树里，分开）。
const ValueKey<String> kTranscriptSheetFollowKey =
    ValueKey<String>('transcript-sheet-follow-toggle');

/// 打开「录音稿全文」弹层。
Future<void> showListeningTranscriptSheet({
  required BuildContext context,
  required ListeningTranscript transcript,
  required ValueNotifier<Duration> position,
  required Duration duration,
  required ValueChanged<Duration> onSeek,
  String sourceLabel = '来源公开文稿',
}) {
  return showRfSheet<void>(
    context: context,
    title: '录音稿全文',
    subtitle: '$sourceLabel · 随播放高亮 · 点句子跳转',
    scrollable: false,
    expand: true,
    body: (BuildContext ctx) => _TranscriptFullView(
      transcript: transcript,
      position: position,
      duration: duration,
      onSeek: onSeek,
      sourceLabel: sourceLabel,
    ),
  );
}

class _TranscriptFullView extends StatefulWidget {
  const _TranscriptFullView({
    required this.transcript,
    required this.position,
    required this.duration,
    required this.onSeek,
    this.sourceLabel = '来源公开文稿',
  });

  final ListeningTranscript transcript;
  final ValueNotifier<Duration> position;
  final Duration duration;
  final ValueChanged<Duration> onSeek;
  final String sourceLabel;

  @override
  State<_TranscriptFullView> createState() => _TranscriptFullViewState();
}

class _TranscriptFullViewState extends State<_TranscriptFullView> {
  final ScrollController _scroll = ScrollController();
  final GlobalKey _viewportKey = GlobalKey();
  final Map<int, GlobalKey> _rowKeys = <int, GlobalKey>{};
  bool _follow = true;
  int _lastActive = 0;

  List<TranscriptSentence> get _sentences => widget.transcript.sentences;

  int _activeAt(Duration pos) =>
      activeTranscriptIndex(_sentences, pos, widget.duration);

  @override
  void initState() {
    super.initState();
    for (int i = 0; i < _sentences.length; i++) {
      _rowKeys[i] = GlobalKey();
    }
    _lastActive = _activeAt(widget.position.value);
    widget.position.addListener(_onPosition);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scrollToActive();
    });
  }

  @override
  void dispose() {
    widget.position.removeListener(_onPosition);
    _scroll.dispose();
    super.dispose();
  }

  void _onPosition() {
    final int active = _activeAt(widget.position.value);
    if (active == _lastActive) return;
    _lastActive = active;
    if (mounted) setState(() {});
    if (_follow) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scrollToActive();
      });
    }
  }

  void _scrollToActive() {
    if (!_follow || !_scroll.hasClients) return;
    final BuildContext? rowCtx = _rowKeys[_lastActive]?.currentContext;
    final BuildContext? vpCtx = _viewportKey.currentContext;
    if (rowCtx == null || vpCtx == null) return;
    final RenderObject? rowObj = rowCtx.findRenderObject();
    final RenderObject? vpObj = vpCtx.findRenderObject();
    if (rowObj is! RenderBox ||
        vpObj is! RenderBox ||
        !rowObj.attached ||
        !vpObj.attached) {
      return;
    }
    final double rowTop = rowObj.localToGlobal(Offset.zero, ancestor: vpObj).dy;
    final double target = (_scroll.offset + rowTop - vpObj.size.height * 0.35)
        .clamp(0.0, _scroll.position.maxScrollExtent);
    if ((target - _scroll.offset).abs() < 2) return;
    _scroll.animateTo(
      target,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  }

  void _seekTo(TranscriptSentence sentence) {
    final Duration target = transcriptSentenceStart(sentence, widget.duration);
    widget.position.value = target;
    widget.onSeek(target);
  }

  bool _onScrollNotification(ScrollNotification n) {
    if (n is ScrollStartNotification && n.dragDetails != null && _follow) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _follow) setState(() => _follow = false);
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final List<TranscriptSentence> sentences = _sentences;
    final int active = _activeAt(widget.position.value);
    return Column(
      key: kTranscriptSheetKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                '全文 · 第 ${active + 1} / ${sentences.length} 句',
                style: RfType.sectionTitle(s),
              ),
            ),
            RfPillButton(
              key: kTranscriptSheetFollowKey,
              label: '跟随播放',
              selected: _follow,
              icon: Icons.my_location_rounded,
              onTap: () {
                setState(() => _follow = !_follow);
                if (_follow) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) _scrollToActive();
                  });
                }
              },
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          widget.sourceLabel == 'AI 转写'
              ? 'AI 转写 · 来自本集音频 · 点句子跳转 · 时间按朗读节奏估算'
              : '来源公开文稿 · 非 AI 生成 · 点句子跳转 · 时间按朗读节奏估算',
          style: RfType.metaFaint(s),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: SizedBox(
            key: _viewportKey,
            child: NotificationListener<ScrollNotification>(
              onNotification: _onScrollNotification,
              child: SingleChildScrollView(
                controller: _scroll,
                padding: const EdgeInsets.only(right: 2, bottom: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    for (int i = 0; i < sentences.length; i++)
                      TranscriptSentenceRow(
                        index: i,
                        rowKey: _rowKeys[i],
                        sentence: sentences[i],
                        active: i == active,
                        read: active >= 0 && i < active,
                        activeKey: kTranscriptSheetActiveKey,
                        highlightFontSize: 15.5,
                        onTap: () => _seekTo(sentences[i]),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
