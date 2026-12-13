/// 听写练习页(v2.34)：听一句 → 写下来 → 词级核对。
///
/// 口径（页面顶部常驻）：
/// - 文字来自**节目页正文**，不是逐字稿；抓不到就直说；
/// - 核对只看词对不对（漏词/多词/准确率），**不做音素级发音评分**。
library;

import 'package:flutter/material.dart';

import '../../../config/v4_theme.dart';
import '../../../services/listening/listening_catalog.dart';
import '../../../services/listening/listening_dictation.dart';
import '../../../services/voice/voice_service.dart';
import '../../../services/voice/word_diff.dart';
import '../../../widgets/rf/rf.dart';

class ListeningDictationScreen extends StatefulWidget {
  const ListeningDictationScreen({
    super.key,
    required this.episode,
    required this.sourceLabel,
    this.referenceLines,
  });

  final ListeningEpisode episode;
  final String sourceLabel;

  /// 测试注入：给了就不再联网抓页面（生产传 null）
  final List<String>? referenceLines;

  @override
  State<ListeningDictationScreen> createState() =>
      _ListeningDictationScreenState();
}

class _ListeningDictationScreenState extends State<ListeningDictationScreen> {
  List<String>? _lines;
  bool _loading = true;
  bool _failed = false;

  final Map<int, TextEditingController> _ctrls = <int, TextEditingController>{};
  final Map<int, WordDiffResult> _results = <int, WordDiffResult>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (widget.referenceLines != null) {
      _lines = widget.referenceLines!.take(ListeningDictation.maxSentences).toList();
      _loading = false;
      _ensureControllers();
      if (mounted) setState(() {});
      return;
    }
    final List<String>? lines =
        await ListeningDictation.sentencesFor(widget.episode);
    if (!mounted) return;
    setState(() {
      _lines = lines;
      _loading = false;
      _failed = lines == null || lines.isEmpty;
    });
    _ensureControllers();
  }

  void _ensureControllers() {
    for (int i = 0; i < (_lines?.length ?? 0); i++) {
      _ctrls.putIfAbsent(i, () => TextEditingController());
    }
  }

  @override
  void dispose() {
    for (final TextEditingController c in _ctrls.values) {
      c.dispose();
    }
    VoiceService.instance.stop();
    super.dispose();
  }

  Future<void> _play(int i) async {
    await VoiceService.instance.speakSentence(
      _lines![i],
      accent: 'us',
      slow: true,
    );
  }

  void _check(int i) {
    final String said = _ctrls[i]?.text.trim() ?? '';
    if (said.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('先写下你听到的那句')));
      return;
    }
    setState(() {
      _results[i] = WordDiff.compare(_lines![i], said);
    });
  }

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return RfPage(
      title: '听写',
      eyebrow: widget.sourceLabel,
      scroll: false,
      body: _body(s),
    );
  }

  Widget _body(V4Skin s) {
    if (_loading) return const RfLoading(label: '正在读这一集的节目页文字…');
    if (_failed) {
      return Center(
        child: RfEmptyState(
          icon: Icons.article_outlined,
          title: '这一集抓不到可用文字',
          hint: '节目页没有正文或链接打不开；换一集再试（有 show notes 的更容易成功）',
          action: RfSecondaryButton(
            label: '重试',
            onPressed: () {
              setState(() {
                _loading = true;
                _failed = false;
              });
              _load();
            },
          ),
        ),
      );
    }
    return ListView(
      padding: RfGap.page,
      children: <Widget>[
        const RfNotice(
          icon: Icons.info_outline_rounded,
          text: '文字来自节目页正文，不是逐字稿；核对只报漏词/多词，不做音素级发音评分。',
        ),
        const SizedBox(height: RfGap.sm),
        for (int i = 0; i < _lines!.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: RfGap.sm),
            child: _card(s, i),
          ),
      ],
    );
  }

  Widget _card(V4Skin s, int i) {
    final WordDiffResult? r = _results[i];
    return RfCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('第 ${i + 1} 句', style: RfType.meta(s)),
          const SizedBox(height: 2),
          TextField(
            controller: _ctrls[i],
            minLines: 2,
            maxLines: 4,
            style: RfType.body(s),
            decoration: const InputDecoration(
              hintText: '听一遍，把你听到的写下来…',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: RfGap.xs),
          Row(
            children: <Widget>[
              Expanded(
                child: RfSecondaryButton(
                  label: '再听一遍',
                  icon: Icons.volume_up_rounded,
                  expand: true,
                  onPressed: () => _play(i),
                ),
              ),
              const SizedBox(width: RfGap.xs),
              Expanded(
                child: RfPrimaryButton(
                  label: '对一下',
                  height: 40,
                  onPressed: () => _check(i),
                ),
              ),
            ],
          ),
          if (r != null) ...<Widget>[
            const SizedBox(height: RfGap.xs),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: <Widget>[
                for (final WordDiffToken t in r.tokens) _token(s, t),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '${r.verdict} · 词准确率 ${(r.accuracy * 100).round()}%',
              style: RfType.meta(s),
            ),
            const SizedBox(height: 2),
            Text('原文：${_lines![i]}', style: RfType.metaFaint(s)),
          ],
        ],
      ),
    );
  }

  Widget _token(V4Skin s, WordDiffToken t) {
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
        t.kind == WordDiffKind.extra ? '+${t.text}' : t.text,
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
