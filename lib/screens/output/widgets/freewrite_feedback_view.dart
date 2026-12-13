/// 自由写 · 反馈视图(v2.37):**改一版对照 + 内容/语言两块**。
///
/// 验收硬标准(改这个文件前先读):
/// - **0 个分数 / 0 个维度分 / 0 个 rubric** —— 这里只画"说了什么 / 怎么说";
/// - 两块反馈的渲染走**共用组件** [ExpressionFeedbackSections]
///   (四阶练习、写译批改、回译对照用的是同一份,不要在这里再写一套);
/// - 「改一版」提交后,顶部先给 [RevisionDiff] 的**前后逐句对照** + 一句结论。
///
/// 为什么单独一个文件:`free_write_screen.dart` 要守 20,000 字节闸门,
/// 而"对照块"是有状态无关的纯展示,拆出来也更好测(测试可只挂这个视图)。
library;

import 'package:flutter/material.dart';

import '../../../config/v4_theme.dart';
import '../../../services/output_expression.dart';
import '../../../services/output_freewrite.dart';
import '../../../widgets/rf/rf.dart';
import 'expression_feedback_sections.dart';

/// 一次自由写的反馈(可带「改一版」对照)。
class FreeWriteFeedbackView extends StatelessWidget {
  const FreeWriteFeedbackView({super.key, required this.feedback});

  final FreeWriteFeedback feedback;

  @override
  Widget build(BuildContext context) {
    final RevisionDiff? revision = feedback.revision;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (revision != null) ...<Widget>[
          _revisionSection(context, revision),
          const SizedBox(height: RfGap.xs),
        ],
        ExpressionFeedbackSections(feedback: feedback.expression),
      ],
    );
  }

  // ── 改一版:前后逐句对照（本地 diff,不调模型）─────────────────────

  Widget _revisionSection(BuildContext context, RevisionDiff revision) {
    final V4Skin s = V4Skin.of(context);
    final List<SentencePair> changed =
        revision.pairs.where((p) => p.isChanged).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const RfSectionTitle(title: '改一版 · 前后对照'),
        RfCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(Icons.compare_arrows_rounded, size: 16, color: s.accent),
                  const SizedBox(width: RfGap.xs),
                  Expanded(
                    child: Text(
                      revision.digest,
                      style: RfType.body(s).copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        height: 1.55,
                      ),
                    ),
                  ),
                ],
              ),
              // 一句没改时 digest 已经说清楚了,不再重复画空对照
              for (final SentencePair pair in changed.take(4)) ...<Widget>[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: RfGap.xs),
                  child: Container(height: 1, color: RfGlass.hairline(s)),
                ),
                Text('上一版', style: RfType.metaFaint(s)),
                const SizedBox(height: 2),
                Text.rich(
                  TextSpan(
                    children: _diffSpans(context, pair.segments, before: true),
                  ),
                  style: RfType.body(s).copyWith(
                    fontSize: 13.5,
                    color: s.inkSoft,
                    height: 1.55,
                  ),
                ),
                const SizedBox(height: RfGap.xs),
                Text('这一版', style: RfType.metaFaint(s)),
                const SizedBox(height: 2),
                Text.rich(
                  TextSpan(
                    children: _diffSpans(context, pair.segments, before: false),
                  ),
                  style: RfType.body(s).copyWith(
                    fontSize: 13.5,
                    color: s.ink,
                    height: 1.55,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// 逐词高亮:上一版删掉的划掉(主题 error 色),这一版新增的用强调色
  List<TextSpan> _diffSpans(
    BuildContext context,
    List<DiffSegment> segments, {
    required bool before,
  }) {
    final V4Skin s = V4Skin.of(context);
    final Color removed = rfDanger(context);
    return <TextSpan>[
      for (final DiffSegment seg in segments)
        if (before ? !seg.added : !seg.removed)
          TextSpan(
            text: seg.text,
            style: before
                ? (seg.removed
                    ? TextStyle(
                        color: removed,
                        decoration: TextDecoration.lineThrough,
                      )
                    : null)
                : (seg.added
                    ? TextStyle(color: s.accent, fontWeight: FontWeight.w700)
                    : null),
          ),
    ];
  }
}
