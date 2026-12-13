/// 输出反馈 v2.37 · **内容 + 语言两块**的统一渲染(全 App 只此一份)。
///
/// 用户原话:
/// > 「给出的意见是两个方面——1,内容本身、2,语言层面(词、语法、表达)。」
///
/// 界面口径(测试守着的):
/// 1. 两段标题固定:「① 内容:说了什么」「② 语言:怎么说」;
/// 2. 每条一行:**左 = 引用的原句片段**,右 = 为什么 + 怎么改;
/// 3. 某块没给 → 明说「这块这次没给到」,**不假装完整**;
/// 4. 一份全是空话("不错/再努力")的返回 → **不显示这些空话**,改成
///    「这次没给出可执行建议」,并说明丢掉了多少条不合格意见;
/// 5. 零分数:这里不出现任何分数/维度分/档位/rubric。
///
/// 谁在用:自由写(`freewrite_feedback_view.dart`)、四阶练习与写译批改
/// (`practice_result_view.dart`)、回译对照(`backtranslate_compare_view.dart`)。
/// **新页面不要再写第二套反馈渲染** —— 两份必然漂移(这就是这一轮返工的原因)。
library;

import 'package:flutter/material.dart';

import '../../../config/v4_theme.dart';
import '../../../services/output_expression.dart';
import '../../../widgets/rf/rf.dart';

part 'expression_feedback_rows.dart';

/// 一次反馈的「内容 / 语言」两块(带各种"没给到/不合格"的诚实降级)。
class ExpressionFeedbackSections extends StatelessWidget {
  const ExpressionFeedbackSections({
    super.key,
    required this.feedback,
    this.indexBase = 1,
  });

  final ExpressionFeedback feedback;

  /// 区块序号起点:回译对照页里这两块排在对照区后面,传 5 就是「05 / 06」
  final int indexBase;

  String _index(int offset) => '${indexBase + offset}'.padLeft(2, '0');

  @override
  Widget build(BuildContext context) {
    if (feedback.isDegraded) return _degradedBlock(context);
    if (!feedback.hasActionable) return _noActionableBlock(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _contentSection(context),
        _languageSection(context),
        if (feedback.rejected > 0) ...<Widget>[
          const SizedBox(height: RfGap.xs),
          RfNotice(
            icon: Icons.filter_alt_off_outlined,
            text: '另有 ${feedback.rejected} 条只说了"哪里不对"、没给具体改法的意见，'
                '已按规则丢掉 —— 不拿空话充数。',
          ),
        ],
      ],
    );
  }

  // ── ① 内容:说了什么 ───────────────────────────────────────────

  Widget _contentSection(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final ExpressionContent content = feedback.content;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        RfSectionTitle(
          index: _index(0),
          title: '内容：说了什么',
          action: content.hasActionable
              ? Text('${content.actionableCount} 处', style: RfType.meta(s))
              : null,
        ),
        if (!feedback.contentProvided)
          RfCard(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(Icons.priority_high_rounded,
                    size: 17, color: s.inkSoft),
                const SizedBox(width: RfGap.xs),
                Expanded(
                  child: Text(
                    '内容这块这次没给到（只有语言层反馈）—— 不假装完整，'
                    '想要内容层面的判断可以再提交一次。',
                    style: RfType.body(s).copyWith(fontSize: 13.5, height: 1.6),
                  ),
                ),
              ],
            ),
          )
        else
          RfCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                // 判断 + 依据
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Icon(
                      content.passed
                          ? Icons.check_circle_rounded
                          : Icons.error_rounded,
                      size: 18,
                      color: content.passed ? s.accent : s.ink,
                    ),
                    const SizedBox(width: RfGap.xs),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            content.verdict.trim().isEmpty
                                ? (content.passed ? '意思传达到了' : '意思还没有完全到')
                                : content.verdict,
                            style: RfType.body(s).copyWith(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              height: 1.6,
                            ),
                          ),
                          if (content.evidence.trim().isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: Text(
                                '依据：${content.evidence}',
                                style: RfType.meta(s).copyWith(height: 1.5),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                // 具体肯定(这块没问题时)
                if (content.praise.trim().isNotEmpty) ...<Widget>[
                  const SizedBox(height: RfGap.xs),
                  _PraiseLine(text: content.praise),
                ],
                // 漏了什么
                for (final ExpressionPoint p in content.omissions) ...<Widget>[
                  _divider(context),
                  _PointRow(point: p, tag: '漏了什么'),
                ],
                // 结构 / 顺序
                for (final ExpressionPoint p in content.structure) ...<Widget>[
                  _divider(context),
                  _PointRow(point: p, tag: '结构'),
                ],
                if (!content.hasActionable &&
                    content.praise.trim().isEmpty) ...<Widget>[
                  const SizedBox(height: RfGap.xs),
                  Text(
                    '内容这块这次没给到具体意见（只说结论、没说位置）—— 可以再提交一次。',
                    style: RfType.meta(s).copyWith(height: 1.5),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  // ── ② 语言:怎么说 ───────────────────────────────────────────

  Widget _languageSection(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final int issueCount = feedback.natural.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        RfSectionTitle(
          index: _index(1),
          title: '语言：怎么说',
          action: issueCount > 0
              ? Text('$issueCount 处', style: RfType.meta(s))
              : null,
        ),
        if (!feedback.languageProvided)
          RfCard(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(Icons.priority_high_rounded, size: 17, color: s.inkSoft),
                const SizedBox(width: RfGap.xs),
                Expanded(
                  child: Text(
                    '语言这块这次没给到（只有内容层反馈）—— 不假装完整，'
                    '想要词/语法层面的意见可以再提交一次。',
                    style: RfType.body(s).copyWith(fontSize: 13.5, height: 1.6),
                  ),
                ),
              ],
            ),
          )
        else
          RfCard(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (issueCount == 0 && !feedback.better.any((b) => b.isActionable))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: <Widget>[
                        Icon(Icons.check_rounded, size: 17, color: s.accent),
                        const SizedBox(width: RfGap.xs),
                        Expanded(
                          child: Text(
                            '这块没发现明显问题：词、语法、表达都没有需要改的地方。',
                            style: RfType.body(s).copyWith(
                              fontSize: 13.5,
                              height: 1.6,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                // 词 / 语法 / 表达 三层,空层不画标题
                _layerGroup(context, ExpressionLayer.word),
                _layerGroup(context, ExpressionLayer.grammar),
                _layerGroup(context, ExpressionLayer.expression),
                // 更地道的说法(语言层"能更好"的部分)
                if (feedback.better.isNotEmpty) ...<Widget>[
                  _divider(context),
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text('更地道的说法', style: RfType.meta(s)),
                  ),
                  for (final ExpressionBetter b in feedback.better)
                    _BetterRow(item: b),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _layerGroup(BuildContext context, ExpressionLayer layer) {
    final V4Skin s = V4Skin.of(context);
    final List<ExpressionIssue> issues = switch (layer) {
      ExpressionLayer.word => feedback.wordIssues,
      ExpressionLayer.grammar => feedback.grammarIssues,
      ExpressionLayer.expression => feedback.expressionIssues,
    };
    if (issues.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _divider(context),
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Row(
            children: <Widget>[
              RfTag(label: layer.label, tintIndex: layer.index),
              const SizedBox(width: RfGap.xs),
              Text('${issues.length} 处', style: RfType.meta(s)),
            ],
          ),
        ),
        for (final ExpressionIssue issue in issues) _IssueRow(issue: issue),
      ],
    );
  }

  // ── 降级 / 空泛 ───────────────────────────────────────────────

  Widget _degradedBlock(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        RfSectionTitle(index: _index(0), title: '这次的反馈'),
        RfCard(
          child: SelectableText(
            feedback.rawText,
            style: RfType.body(s).copyWith(height: 1.65),
          ),
        ),
        const Padding(
          padding: EdgeInsets.only(top: RfGap.xs),
          child: RfNotice(
            text: '这次模型没按「内容 + 语言」返回，原文放在这里；再提交一次会要求它给具体位置和改法。',
          ),
        ),
      ],
    );
  }

  /// 一份**全是空话**的返回:不显示那些空话,明说"没给出可执行建议"。
  Widget _noActionableBlock(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final String extra = feedback.rejected > 0
        ? '这次有 ${feedback.rejected} 条意见只说了"不错/再努力"这类评价、'
            '没指出具体位置和改法，已按规则丢掉。'
        : '这次模型只给了总体评价，没有指出任何具体位置。';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        RfSectionTitle(index: _index(0), title: '这次没给出可执行建议'),
        RfCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(Icons.report_rounded, size: 18, color: s.inkSoft),
                  const SizedBox(width: RfGap.xs),
                  Expanded(
                    child: Text(
                      '没有可执行的建议，不拿空话充数。',
                      style: RfType.body(s).copyWith(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        height: 1.6,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: RfGap.xs),
              Text(extra, style: RfType.meta(s).copyWith(height: 1.55)),
              const SizedBox(height: RfGap.xxs),
              Text(
                '点底部「改一版」（或直接再提交一次），会让模型重新给'
                '「内容 / 语言」两块、每条都带原句 + 为什么 + 怎么改。',
                style: RfType.meta(s).copyWith(height: 1.55),
              ),
            ],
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
// 行:左 = 原句片段;右 = 为什么 + 怎么改
// ═══════════════════════════════════════════════════════════════════════

/// 内容块的一条(漏了什么 / 结构)。
