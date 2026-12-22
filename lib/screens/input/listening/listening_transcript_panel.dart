/// 播放页「录音稿」区（v2.40）：固定高度全文 + 当前句高亮 + 自动跟随 + 点句 seek。
///
/// 用户原话：「听力要支持原文全文的录音稿，并且随录音进度展示录音稿里的文字——
/// 比如读到了『i love you』时，录音稿里的字体也做一些颜色呀或者其他方式的变动」。
///
/// 这里只消费 `ListeningTranscriptService` 的结果（可注入，widget 测试不联网）：
/// - 固定高度可滚动全文；**当前句**强调色 + 加粗 + 淡 accent 底 + 左侧竖条，
///   已读句弱化、未读句正常；`_position` 流驱动当前句（暂停时保持）；
/// - 自动滚到当前句（[跟随播放] 默认开；用户手动拖动列表会暂停跟随，可再点开）；
/// - 点任意句 → `onSeek(该句估算起点)`；`全文` 打开 `listening_transcript_sheet.dart`
///   （更大字、同样高亮/自动滚/点句跳转、头部 `全文 · 第 k/N 句`）；
/// - 加载骨架 / 无文稿如实说 / 失败人话 + 重试（绕过冷却）；
/// - 切集由父级 `ValueKey('transcript_<episode.id>')` 重建，旧状态不串。
///
/// 来源声明：公开文稿优先；确实没有公开文稿时，v2.41 才允许用 **DeepSeek 官方
/// 语音识别对本集音频做 AI 转写**（必须用户点确认、不静默扣费、明确标「AI 转写」，
/// 不冒充公开文稿、不拿 AI 扩写充数）；无 Key 保持如实无文稿。
library;

import 'package:flutter/material.dart';

import '../../../config/v4_theme.dart';
import '../../../services/listening/listening_ai_transcript.dart';
import '../../../services/listening/listening_catalog.dart';
import '../../../services/listening/listening_transcript.dart';
import '../../../widgets/rf/rf.dart';
import 'listening_ai_transcript_block.dart';
import 'listening_ai_transcript_controller.dart';
import 'listening_read_button.dart';
import 'listening_transcript_row.dart';
import 'listening_transcript_sheet.dart';

export 'listening_ai_transcript_block.dart'
    show
        kTranscriptAiCancelKey,
        kTranscriptAiProgressKey,
        kTranscriptAiRetryKey,
        kTranscriptAiStartKey;

export 'listening_transcript_row.dart' show TranscriptSkeleton;
export 'listening_transcript_sheet.dart'
    show
        kTranscriptSheetActiveKey,
        kTranscriptSheetFollowKey,
        kTranscriptSheetKey;

/// 当前句（播放页内）的 key：测试用它断言"读到哪一句"。
const ValueKey<String> kTranscriptActiveKey =
    ValueKey<String>('transcript-active-sentence');

/// 播放页录音稿滚动区 key（测试读取/拖动内部滚动位置）。
const ValueKey<String> kTranscriptScrollKey =
    ValueKey<String>('transcript-scroll');

/// `跟随播放` 开关 key。
const ValueKey<String> kTranscriptFollowKey =
    ValueKey<String>('transcript-follow-toggle');

/// `全文` 按钮 key。
const ValueKey<String> kTranscriptFullKey =
    ValueKey<String>('transcript-full-button');

/// `读稿` 按钮 key（v2.42：有文稿时进入与材料中心同一套阅读器）。
const ValueKey<String> kTranscriptReadKey =
    ValueKey<String>('transcript-read-button');

/// 失败态 `重试` 按钮 key。
const ValueKey<String> kTranscriptRetryKey =
    ValueKey<String>('transcript-retry');

/// 无文稿如实提示 key。
const ValueKey<String> kTranscriptEmptyKey =
    ValueKey<String>('transcript-empty');

/// 失败态提示 key。
const ValueKey<String> kTranscriptFailedKey =
    ValueKey<String>('transcript-failed');

class ListeningTranscriptPanel extends StatefulWidget {
  const ListeningTranscriptPanel({
    super.key,
    required this.episode,
    required this.position,
    required this.duration,
    required this.onSeek,
    this.sourceLabel = '听力',
    this.onBeforeRead,
    this.debugResolveTranscript,
    this.debugAiConfigured,
    this.debugStartAiTranscript,
    this.debugAiCached,
  });

  final ListeningEpisode episode;

  /// 当前播放位置（来自播放页位置流，约每 80ms 更新）
  final Duration position;

  /// 音频总时长（未知为 Duration.zero；到齐后重新算当前句）
  final Duration duration;

  /// 点句跳转：播放页负责 `_position = target` + `audio.seek(target)`
  final ValueChanged<Duration> onSeek;

  /// 听力源标签（读稿时写入影子材料的来源/作者）。
  final String sourceLabel;

  /// 点「读稿」进入阅读器前：播放页先落进度并暂停音频。
  final Future<void> Function()? onBeforeRead;

  /// **仅 widget 测试用**：注入文稿解析器（真实走 [ListeningTranscriptService.resolve]）
  final ListeningTranscriptResolver? debugResolveTranscript;

  /// **仅 widget 测试用**：覆盖「已配 DeepSeek Key」（AI 转写入口是否出现）
  final bool? debugAiConfigured;

  /// **仅 widget 测试用**：注入 AI 转写启动器（真实走 [ListeningAiTranscriptService.start]）
  final ListeningAiTranscriptStarter? debugStartAiTranscript;

  /// **仅 widget 测试用**：预置 AI 转写缓存（否则读 Hive）
  final ListeningTranscript? debugAiCached;

  @override
  State<ListeningTranscriptPanel> createState() =>
      _ListeningTranscriptPanelState();
}

class _ListeningTranscriptPanelState extends State<ListeningTranscriptPanel> {
  ListeningTranscript? _transcript;
  ListeningTranscriptFailure? _failure;
  bool _loading = true;
  bool _follow = true;
  int _epoch = 0;
  int _lastActive = -1;

  /// v2.41 AI 转写状态机（仅公开文稿 noTranscript 时出现；状态在 controller 里）。
  late final ListeningAiTranscriptController _ai;

  final ScrollController _scroll = ScrollController();
  final GlobalKey _viewportKey = GlobalKey();
  final Map<int, GlobalKey> _rowKeys = <int, GlobalKey>{};

  /// 给全文弹层用的实时位置（弹层是独立路由，不随播放页 setState 重建）
  final ValueNotifier<Duration> _pos =
      ValueNotifier<Duration>(Duration.zero);

  @override
  void initState() {
    super.initState();
    _pos.value = widget.position;
    _ai = ListeningAiTranscriptController(
      episode: widget.episode,
      onResolved: _onAiResolved,
      debugConfigured: widget.debugAiConfigured,
      debugStarter: widget.debugStartAiTranscript,
      debugCached: widget.debugAiCached,
    )..addListener(_onAiChanged);
    _load();
  }

  @override
  void didUpdateWidget(covariant ListeningTranscriptPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    _pos.value = widget.position;
    if (oldWidget.episode.id != widget.episode.id) {
      _resetForNewEpisode();
      _load();
      return;
    }
    final int active = _activeIndex;
    if (active != _lastActive) {
      _lastActive = active;
      _followActiveSoon();
    }
  }

  @override
  void dispose() {
    _epoch++;
    _ai.removeListener(_onAiChanged);
    _ai.dispose();
    _scroll.dispose();
    _pos.dispose();
    super.dispose();
  }

  void _resetForNewEpisode() {
    _transcript = null;
    _failure = null;
    _loading = true;
    _lastActive = -1;
    _rowKeys.clear();
    _ai.update(widget.episode);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  int get _activeIndex => activeTranscriptIndex(
        _transcript?.sentences ?? const <TranscriptSentence>[],
        widget.position,
        widget.duration,
      );

  Future<void> _load({bool force = false}) async {
    final int epoch = ++_epoch;
    if (mounted) {
      setState(() {
        _loading = true;
        _failure = null;
        if (force) _transcript = null;
      });
    }
    ListeningTranscriptResult r;
    try {
      final ListeningTranscriptResolver resolver =
          widget.debugResolveTranscript ?? _defaultResolve;
      r = await resolver(widget.episode, force: force);
    } catch (_) {
      r = const ListeningTranscriptResult.unreachable();
    }
    if (!mounted || epoch != _epoch) return;
    ListeningTranscript? got = r.ok ? r.transcript : null;
    ListeningTranscriptFailure? fail = got == null
        ? (r.failure ?? ListeningTranscriptFailure.unreachable)
        : null;
    // v2.41：公开文稿确实没有 → 看有没有已转写好的 AI 缓存（不再扣费）；
    // 没有缓存才按有没有配 DeepSeek Key 决定要不要出轻确认入口。
    if (got == null && fail == ListeningTranscriptFailure.noTranscript) {
      final ListeningTranscript? aiCached = _ai.prepare();
      if (aiCached != null) {
        got = aiCached;
        fail = null;
      }
    } else {
      _ai.clear();
    }
    setState(() {
      _loading = false;
      _transcript = got;
      _failure = fail;
      if (got != null) {
        _rowKeys
          ..clear()
          ..addEntries(<MapEntry<int, GlobalKey>>[
            for (int i = 0; i < got.sentences.length; i++)
              MapEntry<int, GlobalKey>(i, GlobalKey()),
          ]);
      }
    });
    _lastActive = _activeIndex;
    _followActiveSoon();
  }

  static Future<ListeningTranscriptResult> _defaultResolve(
    ListeningEpisode episode, {
    bool force = false,
  }) =>
      ListeningTranscriptService.resolve(episode, force: force);

  void _onAiChanged() {
    if (mounted) setState(() {});
  }

  /// AI 转写成功（controller 回调）：换成「AI 转写」来源并重建高亮键。
  void _onAiResolved(ListeningTranscript t) {
    if (!mounted) return;
    setState(() {
      _transcript = t;
      _failure = null;
      _rowKeys
        ..clear()
        ..addEntries(<MapEntry<int, GlobalKey>>[
          for (int i = 0; i < t.sentences.length; i++)
            MapEntry<int, GlobalKey>(i, GlobalKey()),
        ]);
    });
    _lastActive = _activeIndex;
    _followActiveSoon();
  }


  void _followActiveSoon() {
    if (!_follow || _transcript == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scrollToActive();
    });
  }

  void _scrollToActive() {
    if (!_follow || _transcript == null) return;
    final int active = _activeIndex;
    final BuildContext? rowCtx = _rowKeys[active]?.currentContext;
    final BuildContext? vpCtx = _viewportKey.currentContext;
    if (rowCtx == null || vpCtx == null || !_scroll.hasClients) return;
    final RenderObject? rowObj = rowCtx.findRenderObject();
    final RenderObject? vpObj = vpCtx.findRenderObject();
    if (rowObj is! RenderBox ||
        vpObj is! RenderBox ||
        !rowObj.attached ||
        !vpObj.attached) {
      return;
    }
    final double rowTop = rowObj.localToGlobal(Offset.zero, ancestor: vpObj).dy;
    final double target = (_scroll.offset + rowTop - vpObj.size.height * 0.32)
        .clamp(0.0, _scroll.position.maxScrollExtent);
    if ((target - _scroll.offset).abs() < 2) return;
    _scroll.animateTo(
      target,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  }

  void _toggleFollow() {
    setState(() => _follow = !_follow);
    if (_follow) _followActiveSoon();
  }

  void _seekTo(TranscriptSentence sentence) {
    final Duration target = transcriptSentenceStart(sentence, widget.duration);
    _pos.value = target;
    widget.onSeek(target);
  }

  bool _onScrollNotification(ScrollNotification n) {
    // 用户手动拖动 → 暂停自动跟随（不跟用户抢滚轮），点「跟随播放」再打开
    if (n is ScrollStartNotification && n.dragDetails != null && _follow) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _follow) setState(() => _follow = false);
      });
    }
    return false;
  }

  Future<void> _openFull() async {
    final ListeningTranscript? t = _transcript;
    if (t == null || t.sentences.isEmpty) return;
    await showListeningTranscriptSheet(
      context: context,
      transcript: t,
      sourceLabel: t.aiGenerated ? 'AI 转写' : '来源公开文稿',
      position: _pos,
      duration: widget.duration,
      onSeek: (Duration d) {
        _pos.value = d;
        widget.onSeek(d);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final ListeningTranscript? t = _transcript;
    final List<TranscriptSentence> sentences =
        t?.sentences ?? const <TranscriptSentence>[];
    final int active = activeTranscriptIndex(
      sentences,
      widget.position,
      widget.duration,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const RfSectionTitle(index: '01', title: '录音稿'),
        RfCard(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          child: _body(s, t, sentences, active),
        ),
      ],
    );
  }

  Widget _body(
    V4Skin s,
    ListeningTranscript? t,
    List<TranscriptSentence> sentences,
    int active,
  ) {
    if (t == null) {
      if (_loading) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const TranscriptSkeleton(lines: 3),
            const SizedBox(height: 4),
            Text('正在获取这一集的录音稿…', style: RfType.metaFaint(s)),
          ],
        );
      }
      if (_failure == ListeningTranscriptFailure.noTranscript) {
        return Column(
          key: kTranscriptEmptyKey,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(Icons.notes_rounded, size: 18, color: s.inkFaint),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '这一集的来源没有公开文稿',
                    style:
                        RfType.label(s).copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '只有节目简介，没有可同步的原文录音稿；不会用 AI 文字冒充逐字稿。',
              style: RfType.meta(s),
            ),
            ListeningAiTranscriptBlock(
              configured: _ai.configured,
              running: _ai.running,
              progress: _ai.progress,
              error: _ai.error,
              duration: widget.duration,
              onStart: () => _ai.start(duration: widget.duration),
              onCancel: _ai.cancel,
              onRetry: () => _ai.start(force: true, duration: widget.duration),
            ),
          ],
        );
      }
      return Column(
        key: kTranscriptFailedKey,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.error_outline_rounded, size: 18, color: s.inkFaint),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '没能拿到这一集的录音稿',
                  style:
                      RfType.label(s).copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '来源页/文稿页打不开（或被防盗链拦截）；配了 DeepSeek 官方 Key 时'
            '会自动走服务端抓取，也可以稍后重试。',
            style: RfType.meta(s),
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              RfPillButton(
                key: kTranscriptRetryKey,
                label: '重试',
                icon: Icons.refresh_rounded,
                onTap: () => _load(force: true),
              ),
            ],
          ),
        ],
      );
    }

    final bool isAi = t.aiGenerated;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(isAi ? 'AI 转写' : '来源公开文稿',
                style: RfType.badgeAccent(s)),
            const Spacer(),
            ListeningReadButton(
              key: kTranscriptReadKey,
              episode: widget.episode,
              sourceLabel: widget.sourceLabel,
              initialTranscript: t,
              beforeOpen: widget.onBeforeRead,
            ),
            const SizedBox(width: 6),
            RfPillButton(
              key: kTranscriptFullKey,
              label: '全文',
              icon: Icons.open_in_full_rounded,
              onTap: _openFull,
            ),
            const SizedBox(width: 6),
            RfPillButton(
              key: kTranscriptFollowKey,
              label: '跟随播放',
              selected: _follow,
              icon: Icons.my_location_rounded,
              onTap: _toggleFollow,
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          isAi
              ? '来自本集音频 · 随播放高亮 · 点句跳转 · 时间按朗读节奏估算'
              : '随播放高亮 · 点句跳转 · 非 AI 生成 · 时间按朗读节奏估算',
          style: RfType.metaFaint(s),
        ),
        const SizedBox(height: 8),
        SizedBox(
          key: _viewportKey,
          height: 300,
          child: NotificationListener<ScrollNotification>(
            onNotification: _onScrollNotification,
            child: SingleChildScrollView(
              key: kTranscriptScrollKey,
              controller: _scroll,
              padding: const EdgeInsets.only(right: 2),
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
                      activeKey: kTranscriptActiveKey,
                      highlightFontSize: 14,
                      onTap: () => _seekTo(sentences[i]),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
