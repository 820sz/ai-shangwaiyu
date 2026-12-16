/// 播放页「这一集讲什么 / 看学习全文」区块(v2.38)。
///
/// 用户原话:「听力内容简介要支持中文呈现再呈现英文，且支持流式输出听力原文全文」。
///
/// 三块，顺序是用户要求的**先中文、再英文**：
/// 1. **中文导读**（AI 生成、缓存、逐块流式）：先让人知道这集讲什么；
/// 2. **英文原文简介**（源站 feed 原文，默认折叠）：想对照原文再展开；
/// 3. **看学习全文**（AI 按公开简介扩写的英语文本，流式、可停）：
///    播客没有字幕文件，所以必须**说清它不是逐字稿**，不许冒充。
///
/// 为什么单独一个文件：播放页已经很长；这块自己带三条流式状态机
/// （导读 / 全文 / 出错重试），塞回去会变成"一处改动三处要跟着改"。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../config/v4_theme.dart';
import '../../../services/listening/listening_ai_text.dart';
import '../../../services/listening/listening_catalog.dart';
import '../../../services/listening/listening_store.dart';
import '../../../widgets/rf/rf.dart';

class ListeningPlayerNotes extends StatefulWidget {
  const ListeningPlayerNotes({super.key, required this.episode});

  final ListeningEpisode episode;

  @override
  State<ListeningPlayerNotes> createState() => _ListeningPlayerNotesState();
}

class _ListeningPlayerNotesState extends State<ListeningPlayerNotes> {
  /// 中文导读：null = 还没有内容（缓存没有、也还没开始生成）
  String? _summary;
  bool _summaryStreaming = false;
  String? _summaryError;
  StreamSubscription<String>? _summarySub;
  ListeningAiJob? _summaryJob;

  /// 英文原文简介是否展开（默认折叠：先中文，用户要求）
  bool _showEnglish = false;

  /// 学习全文（AI 扩写，不是逐字稿）
  String? _full;
  bool _fullStreaming = false;
  String? _fullError;
  StreamSubscription<String>? _fullSub;
  ListeningAiJob? _fullJob;

  @override
  void initState() {
    super.initState();
    _summary = ListeningStudyCache.cachedCn(widget.episode.id);
    // 缓存命中就不烧 token；没配 Key 也老老实实不假装能生成
    if (_summary == null && ListeningAiText.configured) _startSummary();
  }

  @override
  void dispose() {
    // 返回上一页必须真的停：退订 + 取消 HTTP（BRIEF 第 4 条的第 3 点）
    _cancelSummary();
    _cancelFull();
    super.dispose();
  }

  void _cancelSummary() {
    _summarySub?.cancel();
    _summarySub = null;
    _summaryJob?.cancelQuietly();
    _summaryJob = null;
  }

  void _cancelFull() {
    _fullSub?.cancel();
    _fullSub = null;
    _fullJob?.cancelQuietly();
    _fullJob = null;
  }

  void _startSummary() {
    if (_summaryStreaming) return;
    _cancelSummary();
    final ListeningAiJob job = ListeningAiText.summaryCn(widget.episode);
    _summaryJob = job;
    setState(() {
      _summaryStreaming = true;
      _summaryError = null;
      _summary ??= '';
    });
    _summarySub = job.text.listen(
      (String piece) {
        if (!mounted) return;
        setState(() => _summary = '${_summary ?? ''}$piece');
      },
      onError: (Object e) {
        if (!mounted) return;
        setState(() {
          _summaryStreaming = false;
          _summaryError = _friendly(e);
          if ((_summary ?? '').trim().isEmpty) _summary = null;
        });
      },
      onDone: () {
        if (!mounted) return;
        setState(() => _summaryStreaming = false);
        final String text = (_summary ?? '').trim();
        if (text.isNotEmpty) {
          unawaited(ListeningStudyCache.saveCn(widget.episode.id, text));
        }
      },
    );
  }

  void _startFull() {
    if (_fullStreaming) return;
    _cancelFull();
    final ListeningAiJob job = ListeningAiText.fullText(widget.episode);
    _fullJob = job;
    setState(() {
      _full = '';
      _fullStreaming = true;
      _fullError = null;
    });
    _fullSub = job.text.listen(
      (String piece) {
        if (!mounted) return;
        setState(() => _full = '${_full ?? ''}$piece');
      },
      onError: (Object e) {
        if (!mounted) return;
        setState(() {
          _fullStreaming = false;
          _fullError = _friendly(e);
        });
      },
      onDone: () {
        if (!mounted) return;
        setState(() => _fullStreaming = false);
      },
    );
  }

  void _stopFull() {
    _cancelFull();
    if (!mounted) return;
    setState(() => _fullStreaming = false);
  }

  static String _friendly(Object e) =>
      '$e'.replaceFirst('Exception: ', '').replaceFirst('Instance of ', '');

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // v2.40:录音稿占 01，笔记区顺延为 02 / 03
        const RfSectionTitle(index: '02', title: '这一集讲什么'),
        RfCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Text('中文导读', style: RfType.badgeAccent(s)),
                  const Spacer(),
                  if (_summaryStreaming)
                    Text('AI 正在写…', style: RfType.metaFaint(s))
                  else if ((_summary ?? '').isNotEmpty && _summaryError == null)
                    Text('AI 生成 · 已缓存', style: RfType.metaFaint(s)),
                ],
              ),
              const SizedBox(height: 6),
              _summaryBody(s),
              const SizedBox(height: RfGap.sm),
              Text(
                ListeningAiText.summaryDisclaimer,
                style: RfType.metaFaint(s).copyWith(height: 1.5),
              ),
            ],
          ),
        ),
        const SizedBox(height: RfGap.xs),
        RfCard(
          padding: const EdgeInsets.symmetric(horizontal: RfGap.md, vertical: 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              RfListRow(
                title: '英文原文简介',
                subtitle: _showEnglish
                    ? '点一下收起'
                    : (widget.episode.summary.trim().isEmpty
                        ? '源站没给简介（可先看上面的中文导读）'
                        : '源站 feed 原文 · 点开看英文'),
                icon: Icons.article_outlined,
                tintIndex: 1,
                showChevron: !_showEnglish,
                onTap: widget.episode.summary.trim().isEmpty
                    ? null
                    : () => setState(() => _showEnglish = !_showEnglish),
                last: !_showEnglish,
              ),
              if (_showEnglish && widget.episode.summary.trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: RfGap.sm),
                  child: Text(
                    widget.episode.summary.trim(),
                    style: RfType.body(s),
                  ),
                ),
            ],
          ),
        ),
        const RfSectionTitle(index: '03', title: '看学习全文'),
        RfCard(
          padding: const EdgeInsets.symmetric(horizontal: RfGap.md, vertical: 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              RfListRow(
                title: _full == null
                    ? '生成学习全文'
                    : (_fullStreaming ? '正在生成学习全文…' : '重新生成学习全文'),
                subtitle: 'AI 按公开简介扩写 · 不是逐字稿',
                icon: Icons.auto_stories_outlined,
                tintIndex: 2,
                trailing: _fullStreaming
                    ? RfTag(label: '停止', tintIndex: 0)
                    : null,
                showChevron: false,
                onTap: _fullStreaming ? _stopFull : _startFull,
              ),
              if (_full != null && _full!.trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: RfGap.sm),
                  child: Text(_full!.trim(), style: RfType.body(s)),
                ),
              if (_fullStreaming && (_full ?? '').trim().isEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: RfGap.sm),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      const _NotesSkeleton(lines: 3),
                      Text('正在生成…可以边出边读，返回上一页会立刻停。',
                          style: RfType.metaFaint(s)),
                    ],
                  ),
                ),
              if (_fullError != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: RfGap.sm),
                  child: RfNotice(
                    icon: Icons.error_outline_rounded,
                    text: '学习全文生成失败：$_fullError',
                  ),
                ),
              const SizedBox(height: RfGap.xs),
              RfNotice(
                icon: Icons.info_outline_rounded,
                // 去掉 AI 文本里可能带的 Markdown 粗体标记（用正则写，避免
                // 把两个字面星号写进界面代码被 ui_copy_lint 闸门误判）。
                text: ListeningAiText.fullTextDisclaimer
                    .replaceAll(RegExp(r'\*\*'), ''),
              ),
              const SizedBox(height: RfGap.xs),
            ],
          ),
        ),
      ],
    );
  }

  Widget _summaryBody(V4Skin s) {
    final String text = (_summary ?? '').trim();
    if (text.isNotEmpty) {
      return Text(
        _summaryStreaming ? '$text…' : text,
        style: RfType.body(s),
      );
    }
    if (_summaryStreaming || _summary == '') {
      // 生成中不能整块空白：给骨架 + 一句"在做什么"
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const _NotesSkeleton(lines: 3),
          Text('AI 正在写中文导读…', style: RfType.metaFaint(s)),
        ],
      );
    }
    if (!ListeningAiText.configured) {
      return Text(
        '还没配置 DeepSeek Key，生成不了中文导读；下面的英文原文简介来自源站，可以直接读。',
        style: RfType.meta(s),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (_summaryError != null)
          RfNotice(
            icon: Icons.error_outline_rounded,
            text: '中文导读没生成出来：$_summaryError',
          ),
        const SizedBox(height: RfGap.xs),
        RfSecondaryButton(
          label: '生成中文导读',
          icon: Icons.translate_rounded,
          expand: true,
          onPressed: _startSummary,
        ),
      ],
    );
  }
}

/// 生成中的骨架行（三条灰条，最后一条短）—— 比一个转圈更说明"马上有字"
class _NotesSkeleton extends StatelessWidget {
  const _NotesSkeleton({this.lines = 3});

  final int lines;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final Color bar = s.inkFaint.withValues(alpha: 0.18);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (int i = 0; i < lines; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: i == lines - 1 ? 0.55 : 1,
              child: Container(
                height: 11,
                decoration: BoxDecoration(
                  color: bar,
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
