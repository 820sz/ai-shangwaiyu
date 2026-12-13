import 'package:flutter/material.dart';

import '../../../config/v4_theme.dart';
import '../../../services/output_expression.dart';
import '../../../services/output_feedback.dart';
import '../../../services/output_rubric.dart';
import '../../../widgets/rf/rf.dart';
import 'expression_feedback_sections.dart';

/// 批改结果视图 v2.37:**内容 / 语言两块人话反馈默认,分数退到可选**。
///
/// 用户 2026-12-13:「输出界面现在是纯为应试而生了」——旧版这一页第一眼是
/// 分数环 + 折算档位(见 `docs/05-2026-12_整理/OUTPUT-FUNCTION-V2.md` §2 D3),
/// 用户看完只知道"多少分",不知道"下次怎么改"。
///
/// 用户 2026-12-13 晚又纠正一次(v2.37):
/// > 「不是现在这种随便给一句啥都不全面，给出的意见是两个方面——
/// >  1,内容本身、2,语言层面(词、语法、表达)。」
///
/// 所以这一页现在按下面的顺序排:
///
/// 1. **改一版的对照**(有第二版时):原句↔新句 + 一句话"好在哪里";
/// 2. **① 内容:说了什么** + **② 语言:怎么说**(两块渲染与自由写、回译共用
///    [ExpressionFeedbackSections],每条都有原句 + 为什么 + 怎么改);
/// 3. **回执**:已记入错误档案 N 处 · 生词 M 个(数据来自
///    [OutputFeedback.recordScored],界面不再是"写完就没了");
/// 4. **评分详情(可选)**:维度分/档位/折算全部折叠;用户没设置考试目标时
///    调用方传 `showScoreDetails: false`,这一块**完全不出现**;
/// 5. 参考答案(折叠)。
///
/// 旧链路(只给了 rubric 维度 + issues 的写译/句子练习)也不会空着:
/// [synthesizeExpressionFeedback] 会把维度/issues/总评凑成两块。
class PracticeResultView extends StatelessWidget {
  final ScoredOutput result;

  /// 顶部小字(如「第 2 题 · 表达反馈」)
  final String? title;

  /// 再看一次参考答案
  final String? reference;

  /// 本轮的评分标准:折叠区里把总分**折算成考场档位**(用户 2026-11-01 要的口径,
  /// 现在只作为可选项出现)。
  final OutputRubric? rubric;

  /// 是否显示「评分详情(可选)」折叠入口。
  ///
  /// 默认 false:没设置考试目标时**完全不出现分数**,避免日常表达被应试口径绑架。
  final bool showScoreDetails;

  /// 「改一版」提交后的对照(原句↔新句 + 一句话结论)
  final RevisionDiff? revision;

  /// 错误回流回执
  final FeedbackReceipt? receipt;

  /// 把回执里候选生词加进词汇本;返回加入成功的词数(0 = 失败)
  final Future<int> Function()? onAddVocab;

  /// 给了就在末尾画整宽主按钮「改一版」(没有底部行动条的页面用)
  final VoidCallback? onRevise;

  /// 旧「再写一遍」(清空重写)。与「改一版」不同:它不留上一版对照。
  final VoidCallback? onDiscard;

  const PracticeResultView({
    super.key,
    required this.result,
    this.title,
    this.reference,
    this.rubric,
    this.showScoreDetails = false,
    this.revision,
    this.receipt,
    this.onAddVocab,
    this.onRevise,
    this.onDiscard,
  });

  /// 三段反馈:模型没给结构化字段时用旧数据兜底
  ExpressionFeedback get _feedback =>
      result.expression ?? synthesizeExpressionFeedback(result);

  /// 把 100 分制总分折算到 rubric 的档位(没有 rubric 或档位为空时 null)。
  RubricBand? get _convertedBand {
    final rub = rubric;
    if (rub == null || rub.bands.isEmpty || !result.hasScore) return null;
    return bandOf(result.totalScore, rub.bands);
  }

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final ExpressionFeedback feedback = _feedback;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (title != null && title!.trim().isNotEmpty) ...<Widget>[
          Text(
            title!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: RfType.meta(s),
          ),
          const SizedBox(height: RfGap.xs),
        ],
        if (revision != null) ...<Widget>[
          _revisionBlock(context, revision!),
          const SizedBox(height: RfGap.lg),
        ],
        // v2.37:**内容 / 语言两块**的渲染与自由写、回译共用同一套组件
        // （用户原话:意见要分"内容本身"和"语言层面"两方面,不许一份新一份旧）
        ExpressionFeedbackSections(feedback: feedback),
        if (receipt != null && !receipt!.isEmpty) ...<Widget>[
          const SizedBox(height: RfGap.md),
          _ReceiptCard(
            receipt: receipt!,
            onAddVocab: onAddVocab,
          ),
        ],
        if (showScoreDetails && (result.hasScore || result.dimensions.isNotEmpty))
          _scoreDetails(context),
        if (reference != null && reference!.trim().isNotEmpty) ...<Widget>[
          const SizedBox(height: RfGap.sm),
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: RfGap.xs),
              title: Text(
                '看参考答案',
                style: RfType.label(s).copyWith(color: s.accent),
              ),
              children: <Widget>[
                RfCard(
                  child: SelectableText(
                    reference!,
                    style: RfType.body(s),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (onRevise != null) ...<Widget>[
          const SizedBox(height: RfGap.lg),
          RfPrimaryButton(
            label: '改一版',
            icon: Icons.edit_rounded,
            onPressed: onRevise,
          ),
        ],
        if (onDiscard != null) ...<Widget>[
          const SizedBox(height: RfGap.xs),
          Center(
            child: RfTertiaryButton(
              label: '清空重写（不留这一版对照）',
              icon: Icons.refresh_rounded,
              onPressed: onDiscard,
            ),
          ),
        ],
        const SizedBox(height: RfGap.xs),
      ],
    );
  }

  // ── ⑤ 评分详情(可选,默认折叠) ─────────────────────────────

  Widget _scoreDetails(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final converted = _convertedBand;
    final totalMax = result.dimensions.fold<double>(
      0,
      (sum, d) => sum + d.maxScore,
    );
    final double denom = totalMax <= 0 ? 100 : totalMax;
    return Padding(
      padding: const EdgeInsets.only(top: RfGap.md),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: RfGap.xs),
          title: Text(
            '评分详情（可选）',
            style: RfType.label(s).copyWith(color: s.inkSoft),
          ),
          subtitle: Text(
            result.hasScore
                ? '考试口径的维度分${converted == null ? '' : ' / 折算档位'}'
                : '这次没有可展示的分数',
            style: RfType.metaFaint(s),
          ),
          children: <Widget>[
            RfCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (result.hasScore)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: <Widget>[
                        Text(
                          '${result.totalScore.toStringAsFixed(0)}',
                          style: RfType.heroNumber(s),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 3, left: 2),
                          child: Text(
                            '/ ${denom.toStringAsFixed(0)}'
                            '${result.bandLabel.isEmpty ? '' : ' · ${result.bandLabel}'}',
                            style: RfType.meta(s),
                          ),
                        ),
                      ],
                    ),
                  for (var i = 0; i < result.dimensions.length; i++)
                    RfMetricRow(
                      label: result.dimensions[i].label.isEmpty
                          ? result.dimensions[i].key
                          : result.dimensions[i].label,
                      value: result.dimensions[i].isScored
                          ? '${result.dimensions[i].score!.toStringAsFixed(1)}'
                              ' / ${result.dimensions[i].maxScore.toStringAsFixed(0)}'
                          : '未评',
                      evidence: result.dimensions[i].evidence.trim().isEmpty
                          ? null
                          : '依据：${result.dimensions[i].evidence}',
                      last: i == result.dimensions.length - 1,
                    ),
                  if (converted != null) ...<Widget>[
                    const SizedBox(height: RfGap.xs),
                    Text(
                      '折算档位：${converted.label}'
                      '${converted.description.isEmpty ? '' : ' · ${converted.description}'}',
                      style: RfType.meta(s).copyWith(color: s.accent),
                    ),
                  ],
                  if (result.summary.trim().isNotEmpty) ...<Widget>[
                    const SizedBox(height: RfGap.xs),
                    Text(result.summary, style: RfType.meta(s)),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── ⑥ 改一版对照 ────────────────────────────────────────────

  Widget _revisionBlock(BuildContext context, RevisionDiff diff) {
    final V4Skin s = V4Skin.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        RfSectionTitle(
          title: '改一版 · 对照',
          action: Text(
            diff.isUnchanged ? '和上一版一样' : '原句 ↔ 新句',
            style: RfType.meta(s),
          ),
        ),
        RfCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(Icons.trending_up_rounded, size: 17, color: s.accent),
                  const SizedBox(width: RfGap.xs),
                  Expanded(
                    child: Text(
                      diff.digest,
                      style: RfType.body(s).copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: RfGap.sm),
              for (var i = 0; i < diff.pairs.length; i++)
                _revisionPair(context, diff.pairs[i],
                    index: i, last: i == diff.pairs.length - 1),
            ],
          ),
        ),
      ],
    );
  }

  Widget _revisionPair(
    BuildContext context,
    SentencePair pair, {
    required int index,
    required bool last,
  }) {
    final V4Skin s = V4Skin.of(context);
    final segments = pair.segments;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: last
            ? null
            : Border(bottom: BorderSide(color: RfGlass.hairline(s))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (!pair.isChanged)
            Text(
              '第 ${index + 1} 处没有改动',
              style: RfType.meta(s),
            )
          else ...<Widget>[
            _diffLine(
              context,
              label: '上一版',
              spans: _diffSpans(s, segments, showRemoved: true),
            ),
            const SizedBox(height: 3),
            _diffLine(
              context,
              label: '这一版',
              spans: _diffSpans(s, segments, showRemoved: false),
            ),
          ],
        ],
      ),
    );
  }

  Widget _diffLine(
    BuildContext context, {
    required String label,
    required List<InlineSpan> spans,
  }) {
    final V4Skin s = V4Skin.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SizedBox(
          width: 42,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: RfType.meta(s),
          ),
        ),
        Expanded(child: Text.rich(TextSpan(children: spans))),
      ],
    );
  }

  /// 一句的增删高亮:上一版删掉的划掉,这一版新增的用强调色。
  List<InlineSpan> _diffSpans(
    V4Skin s,
    List<DiffSegment> segments, {
    required bool showRemoved,
  }) {
    final spans = <InlineSpan>[];
    for (final seg in segments) {
      if (seg.text.isEmpty) continue;
      if (showRemoved && seg.added) continue;
      if (!showRemoved && seg.removed) continue;
      TextStyle style = RfType.body(s);
      if (seg.removed) {
        style = style.copyWith(
          color: s.inkFaint,
          decoration: TextDecoration.lineThrough,
        );
      } else if (seg.added) {
        style = style.copyWith(
          color: s.accent,
          fontWeight: FontWeight.w700,
          backgroundColor: s.accent.withValues(alpha: 0.12),
        );
      }
      spans.add(TextSpan(text: seg.text, style: style));
    }
    if (spans.isEmpty) {
      spans.add(TextSpan(text: '（空）', style: RfType.meta(s)));
    }
    return spans;
  }
}

/// 旧链路兜底:只有 rubric 维度/`issues`/总评时,也凑出**内容 + 语言两块**。
///
/// 为什么不能空着:句子练习、写译批改(别人的链路)没有 `expression` 字段,
/// 结果页如果只认新字段,这些页面的反馈就消失了 —— 而用户面对的界面
/// 必须一致(「不许首页是新设计、点进去还是旧设计」)。
///
/// v2.37 起兜底也必须是两块(用户原话:意见分"内容本身"和"语言层面"两方面):
/// - 内容块 ← 内容维度的判断 + 总评(summary)+ 内容维度 evidence;
/// - 语言块 ← `issues`(旧链路的逐条错误,正好是词/语法/表达层的东西);
/// - 更好的说法 ← issues 的 suggestion / correction。
ExpressionFeedback synthesizeExpressionFeedback(ScoredOutput result) {
  final ScoredDimension? contentDim = _contentDimension(result);
  var passed = true;
  final omissions = <ExpressionPoint>[];
  final String evidence = contentDim?.evidence.trim() ?? '';
  if (contentDim != null && contentDim.isScored && contentDim.maxScore > 0) {
    final ratio = contentDim.score! / contentDim.maxScore;
    passed = ratio >= 0.6;
    if (!passed) {
      omissions.add(ExpressionPoint(
        span: evidence.isEmpty ? '整篇' : evidence,
        why: '「${contentDim.label}」还没到位',
        fix: '补上这部分内容后再提交一次，看内容块还会怎么说',
      ));
    }
  }
  final defaultComment = passed
      ? '意思基本传达到了；具体哪里可以更自然，看下面语言块。'
      : '有一部分意思没写出来，先看下面内容块指出的位置。';
  final comment =
      result.summary.trim().isNotEmpty ? result.summary.trim() : defaultComment;

  final natural = <ExpressionIssue>[
    for (final issue in result.issues)
      ExpressionIssue(
        span: issue.span,
        kind: issue.type.trim().isEmpty ? '表达' : issue.type.trim(),
        why: issue.reason,
        fix: issue.suggestion,
      ),
  ];

  final better = <ExpressionBetter>[
    for (final issue in result.issues)
      if (issue.suggestion.trim().isNotEmpty && issue.reason.trim().isNotEmpty)
        ExpressionBetter(
          original: issue.span,
          suggestion: issue.suggestion,
          why: issue.reason,
        ),
  ];
  final correction = (result.correction ?? '').trim();
  if (better.isEmpty && correction.isNotEmpty) {
    better.add(ExpressionBetter(
      original: '整段',
      suggestion: correction,
      why: '整段说法更顺',
    ));
  }

  return ExpressionFeedback(
    content: ExpressionContent(
      passed: passed,
      verdict: comment,
      evidence: evidence,
      omissions: omissions,
    ),
    // 旧链路确实给了"内容判断"(来自维度/总评)和"语言问题"(来自 issues),
    // 所以两块都标成 provided —— 但界面上"没问题的块"会明确写"没发现明显问题"。
    contentProvided: true,
    languageProvided: true,
    natural: natural.take(6).toList(growable: false),
    better: better.take(3).toList(growable: false),
  );
}

ScoredDimension? _contentDimension(ScoredOutput result) {
  for (final d in result.dimensions) {
    final text = '${d.key} ${d.label}'.toLowerCase();
    if (text.contains('content') ||
        text.contains('relevance') ||
        text.contains('fidelity') ||
        text.contains('内容') ||
        text.contains('切题') ||
        text.contains('忠实')) {
      return d;
    }
  }
  return null;
}

/// 回执卡:「已记入错误档案 N 处 · 生词 M 个」+ 一键加入词汇本。
///
/// 独立成 StatefulWidget 是为了「加入生词」点完之后当场变成已加入,
/// 不需要让整页结果重刷(重刷会丢折叠状态)。
class _ReceiptCard extends StatefulWidget {
  const _ReceiptCard({required this.receipt, this.onAddVocab});

  final FeedbackReceipt receipt;
  final Future<int> Function()? onAddVocab;

  @override
  State<_ReceiptCard> createState() => _ReceiptCardState();
}

class _ReceiptCardState extends State<_ReceiptCard> {
  late FeedbackReceipt _receipt = widget.receipt;
  bool _saving = false;

  Future<void> _add() async {
    final callback = widget.onAddVocab;
    if (callback == null || _saving) return;
    setState(() => _saving = true);
    int added = 0;
    try {
      added = await callback();
    } catch (_) {
      added = 0;
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (added > 0) _receipt = _receipt.withVocabAdded(added);
    });
  }

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return RfCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
      child: Row(
        children: <Widget>[
          Icon(Icons.bookmark_added_rounded, size: 17, color: s.accent),
          const SizedBox(width: RfGap.xs),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(_receipt.line, style: RfType.label(s)),
                if (_receipt.errorTags.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    '薄弱点：${_receipt.errorTags.join(' / ')}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: RfType.meta(s),
                  ),
                ],
              ],
            ),
          ),
          if (_receipt.canAddVocab && widget.onAddVocab != null)
            Padding(
              padding: const EdgeInsets.only(left: RfGap.xs),
              child: RfTertiaryButton(
                label: _saving ? '正在加入…' : '加入生词本',
                onPressed: _saving ? null : _add,
              ),
            ),
        ],
      ),
    );
  }
}
