part of 'expression_feedback_sections.dart';

class _PointRow extends StatelessWidget {
  const _PointRow({required this.point, required this.tag});

  final ExpressionPoint point;
  final String tag;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return _SplitRow(
      left: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(tag, style: RfType.metaFaint(s)),
          const SizedBox(height: 2),
          _Quote(text: point.span),
        ],
      ),
      right: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            point.why,
            style: RfType.body(s).copyWith(fontSize: 13.5, height: 1.55),
          ),
          if (point.fix.trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: 4),
            _FixLine(text: point.fix),
          ],
        ],
      ),
    );
  }
}

/// 语言块的一条(词 / 语法 / 表达)。
class _IssueRow extends StatelessWidget {
  const _IssueRow({required this.issue});

  final ExpressionIssue issue;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return _SplitRow(
      left: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            issue.kind.isEmpty ? issue.resolvedLayer.label : issue.kind,
            style: RfType.metaFaint(s),
          ),
          const SizedBox(height: 2),
          _Quote(text: issue.span),
        ],
      ),
      right: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            issue.why,
            style: RfType.body(s).copyWith(fontSize: 13.5, height: 1.55),
          ),
          if (issue.fix.trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: 4),
            _FixLine(text: issue.fix),
          ] else ...<Widget>[
            const SizedBox(height: 4),
            Text(
              '（这条没给改法，已按不合格处理）',
              style: RfType.metaFaint(s),
            ),
          ],
        ],
      ),
    );
  }
}

/// 更好的说法:原句(划掉) → 建议 + 为什么。
class _BetterRow extends StatelessWidget {
  const _BetterRow({required this.item});

  final ExpressionBetter item;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (item.original.trim().isNotEmpty)
            Text(
              item.original,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: RfType.meta(s).copyWith(
                decoration: TextDecoration.lineThrough,
              ),
            ),
          const SizedBox(height: 2),
          Text(
            item.suggestion,
            style: RfType.body(s).copyWith(
              color: s.accent,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (item.why.trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: 2),
            Text(item.why, style: RfType.meta(s)),
          ],
        ],
      ),
    );
  }
}

/// 「左原句 / 右理由+改法」的统一两栏(每条一行)。
class _SplitRow extends StatelessWidget {
  const _SplitRow({required this.left, required this.right});

  final Widget left;
  final Widget right;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(flex: 5, child: left),
          const SizedBox(width: RfGap.sm),
          Expanded(flex: 7, child: right),
        ],
      ),
    );
  }
}

/// 原句引用块（引号 + 浅底，读起来像"他写的那句"）
class _Quote extends StatelessWidget {
  const _Quote({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final String flat = text.trim();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: s.surfaceAlt.withValues(alpha: s.dark ? 0.9 : 0.7),
        borderRadius: BorderRadius.circular(RfRadius.tile),
      ),
      child: Text(
        flat.isEmpty ? '（整句）' : '「$flat」',
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
        style: RfType.body(s).copyWith(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          height: 1.45,
        ),
      ),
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

/// 内容块"这块没问题"时的具体肯定
class _PraiseLine extends StatelessWidget {
  const _PraiseLine({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(Icons.thumb_up_outlined, size: 14, color: s.inkSoft),
        ),
        const SizedBox(width: RfGap.xs),
        Expanded(
          child: Text(
            text,
            style: RfType.meta(s).copyWith(height: 1.5),
          ),
        ),
      ],
    );
  }
}
