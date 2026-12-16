/// 录音稿的一行句子（播放页区块与「全文」弹层共用，v2.40）。
///
/// 当前句 = 强调色 + w700 + 淡 accent 底 + 左侧竖条（一眼看出读到哪）；
/// 已读句 `inkFaint`、未读句 `inkSoft`；整行可点 = 跳到该句。
library;

import 'package:flutter/material.dart';

import '../../../config/v4_theme.dart';
import '../../../services/listening/listening_transcript.dart';
import '../../../widgets/rf/rf.dart';

class TranscriptSentenceRow extends StatelessWidget {
  const TranscriptSentenceRow({
    super.key,
    required this.index,
    required this.sentence,
    required this.active,
    required this.read,
    required this.activeKey,
    required this.onTap,
    this.rowKey,
    this.highlightFontSize = 14,
  });

  final int index;

  /// 外层 GlobalKey（自动跟随滚动定位用；可空）
  final GlobalKey? rowKey;

  final TranscriptSentence sentence;
  final bool active;
  final bool read;

  /// 当前句的高亮 key（播放页/弹层各用各的，避免同时出现时 finder 撞车）
  final Key activeKey;

  final VoidCallback onTap;

  /// 当前句字号（播放页 14；弹层 15.5 更大字）
  final double highlightFontSize;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final TextStyle base = RfType.body(s).copyWith(
      fontSize: highlightFontSize,
      height: 1.55,
      color: active ? s.accent : (read ? s.inkFaint : s.inkSoft),
      fontWeight: active ? FontWeight.w700 : FontWeight.w400,
    );
    final String? speaker = (sentence.speaker ?? '').trim().isEmpty
        ? null
        : sentence.speaker!.trim();
    final Widget row = RfTapScale(
      onTap: onTap,
      child: AnimatedContainer(
        key: active ? activeKey : ValueKey<String>('transcript-row-$index'),
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.fromLTRB(4, 6, 8, 6),
        margin: const EdgeInsets.only(bottom: 2),
        decoration: BoxDecoration(
          color: active ? s.accent.withValues(alpha: 0.10) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: 3,
              height: 18,
              margin: const EdgeInsets.only(top: 3, right: 8),
              decoration: BoxDecoration(
                color: active ? s.accent : Colors.transparent,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (speaker != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 1),
                      child: Text(
                        speaker,
                        style: RfType.badge(s).copyWith(
                          fontSize: 10.5,
                          letterSpacing: 0.2,
                          color: active ? s.accent : s.inkFaint,
                        ),
                      ),
                    ),
                  Text(sentence.text, style: base),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return rowKey == null ? row : KeyedSubtree(key: rowKey, child: row);
  }
}

/// 生成中骨架（三条灰条，最后一条短）—— 比一个转圈更说明"马上有字"。
class TranscriptSkeleton extends StatelessWidget {
  const TranscriptSkeleton({super.key, this.lines = 3});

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
