/// 回译对照渲染(v2.37 · B4-4):并排对照 + 原文为什么 + 差在哪 + 下一版 + 改错两块。
///
/// 用户原话:
/// > 「ai 进行原来的作文改错的基础上增加一个原文对比环节即——原文为什么好,
/// >  原文和我写的表达有什么区别?——这种差异化分析。」
///
/// 顺序(照用户描述的先后):
/// 01 并排对照(按句,左原文 / 右我的) → 02 原文为什么这么写 →
/// 03 我和原文差在哪(差异类型 + 怎么改) → 04 下一版可以这样写 →
/// 05/06 内容 + 语言两块(原来的改错,共用 [ExpressionFeedbackSections])。
///
/// 纪律:零分数;模型没给的块**明说没给到**;整份乱答时降级展示原文,但并排对照
/// 仍然由本地算出来(用户至少能看到自己写了什么、原文哪句对应)。
library;

import 'package:flutter/material.dart';

import '../../../config/v4_theme.dart';
import '../../../services/output_backtranslate.dart';
import '../../../services/output_expression.dart';
import '../../../widgets/rf/rf.dart';
import 'expression_feedback_sections.dart';

/// 一次回译对照的结果视图。
class BackTranslateCompareView extends StatelessWidget {
  const BackTranslateCompareView({super.key, required this.result});

  final BackTranslateResult result;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (result.isDegraded) ...<Widget>[
          _degradedBlock(context),
          const SizedBox(height: RfGap.xs),
        ],
        _alignmentSection(context),
        _intentSection(context),
        _differenceSection(context),
        _nextStepSection(context),
        // 原来的"作文改错":内容 / 语言两块,和自由写、四阶练习同一套渲染
        ExpressionFeedbackSections(
          feedback: result.feedback,
          indexBase: 5,
        ),
      ],
    );
  }

  // ── 01 并排对照(本地按句对齐,不调模型)─────────────────────────

  Widget _alignmentSection(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final List<SentencePair> pairs = result.alignment
        .where((p) => p.before.trim().isNotEmpty || p.after.trim().isNotEmpty)
        .toList();
    final List<SentencePair> shown = pairs.take(8).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        RfSectionTitle(
          index: '01',
          title: '并排对照',
          action: Text('${pairs.length} 句', style: RfType.meta(s)),
        ),
        RfCard(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text('原文', style: RfType.metaFaint(s)),
                  ),
                  const SizedBox(width: RfGap.sm),
                  Expanded(
                    child: Text('我的', style: RfType.metaFaint(s)),
                  ),
                ],
              ),
              for (final SentencePair pair in shown) ...<Widget>[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Container(height: 1, color: RfGlass.hairline(s)),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        pair.before.trim().isEmpty ? '（原文无对应句）' : pair.before,
                        style: RfType.body(s).copyWith(
                          fontSize: 12.5,
                          height: 1.5,
                          color: s.inkSoft,
                        ),
                      ),
                    ),
                    const SizedBox(width: RfGap.sm),
                    Expanded(
                      child: Text(
                        pair.after.trim().isEmpty ? '（我这边没有这句）' : pair.after,
                        style: RfType.body(s).copyWith(
                          fontSize: 12.5,
                          height: 1.5,
                          color: s.ink,
                          fontWeight:
                              pair.isChanged ? FontWeight.w600 : FontWeight.w400,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              if (pairs.length > shown.length) ...<Widget>[
                const SizedBox(height: 6),
                Text(
                  '还有 ${pairs.length - shown.length} 句没展开（先看上面的差异分析）',
                  style: RfType.metaFaint(s),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  // ── 02 原文为什么这么写 ───────────────────────────────────────

  Widget _intentSection(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const RfSectionTitle(index: '02', title: '原文为什么这么写'),
        if (result.intents.isEmpty)
          RfCard(
            child: Text(
              '这次没给「原文为什么这么写」—— 不假装有；可以再对照一次。',
              style: RfType.body(s).copyWith(fontSize: 13.5, height: 1.6),
            ),
          )
        else
          RfCard(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                for (var i = 0; i < result.intents.length; i++) ...<Widget>[
                  if (i > 0) _divider(context),
                  _IntentRow(item: result.intents[i]),
                ],
              ],
            ),
          ),
      ],
    );
  }

  // ── 03 我和原文差在哪 ─────────────────────────────────────────

  Widget _differenceSection(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        RfSectionTitle(
          index: '03',
          title: '我和原文差在哪',
          action: result.differenceCount > 0
              ? Text('${result.differenceCount} 处', style: RfType.meta(s))
              : null,
        ),
        if (result.pairs.isEmpty)
          RfCard(
            child: Text(
              '这次没给逐句差异（只说"不错"不算分析）—— 可以再对照一次。',
              style: RfType.body(s).copyWith(fontSize: 13.5, height: 1.6),
            ),
          )
        else
          RfCard(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                for (var i = 0; i < result.pairs.length; i++) ...<Widget>[
                  if (i > 0) _divider(context),
                  _PairRow(pair: result.pairs[i]),
                ],
              ],
            ),
          ),
      ],
    );
  }

  // ── 04 下一版可以这样写 ───────────────────────────────────────

  Widget _nextStepSection(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const RfSectionTitle(index: '04', title: '下一版可以这样写'),
        if (result.nextSteps.isEmpty)
          RfCard(
            child: Text(
              '这次没给「下一版可以这样写」—— 先按上面 03 的 fix 改也可以。',
              style: RfType.body(s).copyWith(fontSize: 13.5, height: 1.6),
            ),
          )
        else
          RfCard(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                for (var i = 0; i < result.nextSteps.length; i++) ...<Widget>[
                  if (i > 0) _divider(context),
                  _NextStepRow(point: result.nextSteps[i]),
                ],
              ],
            ),
          ),
      ],
    );
  }

  // ── 降级 ─────────────────────────────────────────────────────

  Widget _degradedBlock(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const RfSectionTitle(index: '00', title: '这次的原始反馈'),
        RfCard(
          child: SelectableText(
            result.rawText,
            style: RfType.body(s).copyWith(height: 1.65),
          ),
        ),
        const Padding(
          padding: EdgeInsets.only(top: RfGap.xs),
          child: RfNotice(
            text: '这次模型没按结构返回，原文放在这里；下面的并排对照仍按句对齐，可以再点一次「开始对照」。',
          ),
        ),
      ],
    );
  }

  Widget _divider(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Container(height: 1, color: RfGlass.hairline(s)),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════
// 行
// ═══════════════════════════════════════════════════════════════════════

/// 原文为什么这么写:意图标签 + 原句 + 一句解释
class _IntentRow extends StatelessWidget {
  const _IntentRow({required this.item});

  final OriginalIntent item;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              RfTag(label: item.intent, tintIndex: 2),
              const SizedBox(width: RfGap.xs),
              Expanded(
                child: Text(
                  '「${item.source}」',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: RfType.body(s).copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    height: 1.45,
                  ),
                ),
              ),
            ],
          ),
          if (item.why.trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              item.why,
              style: RfType.body(s).copyWith(fontSize: 13.5, height: 1.55),
            ),
          ],
        ],
      ),
    );
  }
}

/// 差异:类型 + 原文句 / 我的句 + 差在哪 + 怎么改
class _PairRow extends StatelessWidget {
  const _PairRow({required this.pair});

  final BackTranslatePair pair;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              RfTag(label: pair.type, tintIndex: 1),
            ],
          ),
          const SizedBox(height: 6),
          _SideBySide(
            leftLabel: '原文',
            left: pair.source,
            rightLabel: '我的',
            right: pair.mine,
          ),
          if (pair.why.trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              pair.why,
              style: RfType.body(s).copyWith(fontSize: 13.5, height: 1.55),
            ),
          ],
          if (pair.fix.trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: 4),
            _FixLine(text: pair.fix),
          ],
        ],
      ),
    );
  }
}

/// 下一版可以这样写:原句 → 改法 + 理由
class _NextStepRow extends StatelessWidget {
  const _NextStepRow({required this.point});

  final ExpressionPoint point;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (point.span.trim().isNotEmpty)
            Text(
              '「${point.span}」',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: RfType.meta(s).copyWith(decoration: TextDecoration.lineThrough),
            ),
          const SizedBox(height: 3),
          _FixLine(text: point.fix),
          if (point.why.trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: 3),
            Text(point.why, style: RfType.meta(s).copyWith(height: 1.5)),
          ],
        ],
      ),
    );
  }
}

/// 同一意思两种表达并排(原文 / 我的)
class _SideBySide extends StatelessWidget {
  const _SideBySide({
    required this.leftLabel,
    required this.left,
    required this.rightLabel,
    required this.right,
  });

  final String leftLabel;
  final String left;
  final String rightLabel;
  final String right;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    Widget cell(String label, String text, {required bool accent}) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(label, style: RfType.metaFaint(s)),
            const SizedBox(height: 2),
            Text(
              text.trim().isEmpty ? '（空）' : text.trim(),
              style: RfType.body(s).copyWith(
                fontSize: 12.5,
                height: 1.5,
                color: accent ? s.accent : s.inkSoft,
                fontWeight: accent ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ],
        );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(child: cell(leftLabel, left, accent: false)),
        const SizedBox(width: RfGap.sm),
        Expanded(child: cell(rightLabel, right, accent: true)),
      ],
    );
  }
}

/// 怎么改(强调色,可直接抄)
class _FixLine extends StatelessWidget {
  const _FixLine({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Icon(Icons.arrow_forward_rounded, size: 13, color: s.accent),
        ),
        const SizedBox(width: RfGap.xxs),
        Expanded(
          child: Text(
            text,
            style: RfType.body(s).copyWith(
              fontSize: 13,
              color: s.accent,
              fontWeight: FontWeight.w600,
              height: 1.5,
            ),
          ),
        ),
      ],
    );
  }
}
