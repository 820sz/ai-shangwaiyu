/// 自由写 · **三段反馈视图**(v2.35 · brief B2)。
///
/// 验收硬标准(写在这里,改这个文件前先读):
/// - **0 个分数 / 0 个维度分 / 0 个 rubric** —— 这一层只画三件事:
///   ① 意思到没到 ② 哪里不自然 ③ 更好的说法;
/// - 反馈各 1~3 条,中文、具体、引用用户原句;
/// - 「改一版」提交后,顶部先给 [RevisionDiff] 的**前后逐句对照** + 一句结论。
///
/// 为什么单独一个文件:`free_write_screen.dart` 要守住 20,000 字节的提交闸门,
/// 反馈渲染是"纯展示、无状态"的一块,拆出来也更好测(测试可以只挂这个视图)。
library;

import 'package:flutter/material.dart';

import '../../../config/v4_theme.dart';
import '../../../services/output_expression.dart';
import '../../../services/output_freewrite.dart';
import '../../../widgets/rf/rf.dart';

/// 一次自由写的三段反馈(可带「改一版」对照)。
class FreeWriteFeedbackView extends StatelessWidget {
  const FreeWriteFeedbackView({super.key, required this.feedback});

  final FreeWriteFeedback feedback;

  @override
  Widget build(BuildContext context) {
    final FreeWriteFeedback f = feedback;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (f.revision != null) ...<Widget>[
          _revisionSection(context, f.revision!),
          const SizedBox(height: RfGap.xs),
        ],
        if (f.isDegraded)
          _degradedBlock(context, f.expression)
        else ...<Widget>[
          _meaningSection(context, f.expression.meaning),
          _naturalSection(context, f.expression.natural),
          _betterSection(context, f.expression.better),
        ],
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

  // ── ① 意思到没到 ────────────────────────────────────────────────

  Widget _meaningSection(BuildContext context, ExpressionMeaning meaning) {
    final V4Skin s = V4Skin.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const RfSectionTitle(index: '01', title: '意思到没到'),
        RfCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(
                    meaning.passed
                        ? Icons.check_circle_rounded
                        : Icons.error_rounded,
                    size: 18,
                    color: meaning.passed ? s.accent : s.ink,
                  ),
                  const SizedBox(width: RfGap.xs),
                  Expanded(
                    child: Text(
                      meaning.comment.trim().isEmpty
                          ? (meaning.passed
                              ? '意思到了，这就是人话反馈能说的全部。'
                              : '意思还没有完全到。')
                          : meaning.comment,
                      style: RfType.body(s).copyWith(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        height: 1.6,
                      ),
                    ),
                  ),
                ],
              ),
              for (final String point in meaning.omitted) ...<Widget>[
                const SizedBox(height: RfGap.xs),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.only(top: 5),
                      child: Icon(
                        Icons.subdirectory_arrow_right_rounded,
                        size: 14,
                        color: s.inkFaint,
                      ),
                    ),
                    const SizedBox(width: RfGap.xxs),
                    Expanded(
                      child: Text(
                        point,
                        style: RfType.meta(s).copyWith(height: 1.5),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  // ── ② 哪里不自然 ────────────────────────────────────────────────

  Widget _naturalSection(BuildContext context, List<ExpressionIssue> issues) {
    final V4Skin s = V4Skin.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const RfSectionTitle(index: '02', title: '哪里不自然'),
        RfCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (issues.isEmpty)
                Text(
                  '没有明显别扭的地方 —— 想改得更地道就看下一块。',
                  style: RfType.body(s).copyWith(fontSize: 13.5, height: 1.6),
                ),
              for (var i = 0; i < issues.length; i++) ...<Widget>[
                if (i > 0)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: RfGap.sm),
                    child: Container(height: 1, color: RfGlass.hairline(s)),
                  ),
                _issueBlock(context, issues[i]),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _issueBlock(BuildContext context, ExpressionIssue issue) {
    final V4Skin s = V4Skin.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (issue.span.trim().isNotEmpty) ...<Widget>[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: s.surfaceAlt.withValues(alpha: s.dark ? 0.9 : 0.7),
              borderRadius: BorderRadius.circular(RfRadius.tile),
            ),
            child: Text(
              '「${issue.span.trim()}」',
              style: RfType.body(s).copyWith(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: RfGap.xs),
        ],
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            RfTag(label: issue.kind, tintIndex: 1),
            const SizedBox(width: RfGap.xs),
            Expanded(
              child: Text(
                issue.why.trim().isEmpty ? '这句读起来不顺。' : issue.why,
                style: RfType.body(s).copyWith(fontSize: 13.5, height: 1.6),
              ),
            ),
          ],
        ),
        if (issue.fix.trim().isNotEmpty) ...<Widget>[
          const SizedBox(height: RfGap.xs),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Icon(
                  Icons.arrow_forward_rounded,
                  size: 14,
                  color: s.accent,
                ),
              ),
              const SizedBox(width: RfGap.xxs),
              Expanded(
                child: Text(
                  '可以写成：${issue.fix.trim()}',
                  style: RfType.body(s).copyWith(
                    fontSize: 13.5,
                    color: s.accent,
                    fontWeight: FontWeight.w600,
                    height: 1.55,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  // ── ③ 更好的说法 ────────────────────────────────────────────────

  Widget _betterSection(BuildContext context, List<ExpressionBetter> better) {
    final V4Skin s = V4Skin.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const RfSectionTitle(index: '03', title: '更好的说法'),
        RfCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (better.isEmpty)
                Text(
                  '这一版没有非要改的地方 —— 想再顺一点可以自己读一遍。',
                  style: RfType.body(s).copyWith(fontSize: 13.5, height: 1.6),
                ),
              for (var i = 0; i < better.length; i++) ...<Widget>[
                if (i > 0)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: RfGap.sm),
                    child: Container(height: 1, color: RfGlass.hairline(s)),
                  ),
                if (better[i].original.trim().isNotEmpty) ...<Widget>[
                  Text(
                    '你的原句',
                    style: RfType.metaFaint(s),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    better[i].original,
                    style: RfType.body(s).copyWith(
                      fontSize: 13,
                      color: s.inkSoft,
                      height: 1.55,
                    ),
                  ),
                  const SizedBox(height: RfGap.xs),
                ],
                Text('更地道的说法', style: RfType.metaFaint(s)),
                const SizedBox(height: 2),
                Text(
                  better[i].suggestion,
                  style: RfType.body(s).copyWith(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    height: 1.55,
                  ),
                ),
                if (better[i].why.trim().isNotEmpty) ...<Widget>[
                  const SizedBox(height: RfGap.xxs),
                  Text(
                    better[i].why,
                    style: RfType.meta(s).copyWith(height: 1.5),
                  ),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }

  // ── 降级:模型没按三段返回 ──────────────────────────────────────

  Widget _degradedBlock(BuildContext context, ExpressionFeedback feedback) {
    final V4Skin s = V4Skin.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const RfSectionTitle(index: '01', title: '这次的反馈'),
        RfCard(
          child: SelectableText(
            feedback.rawText,
            style: RfType.body(s).copyWith(height: 1.65),
          ),
        ),
        const Padding(
          padding: EdgeInsets.only(top: RfGap.xs),
          child: RfNotice(
            text: '这次模型没按三段给，原文放在这里；改一版再提交一次就会正常。',
          ),
        ),
      ],
    );
  }
}
