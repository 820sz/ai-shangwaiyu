/// ReadFlow 统一设计系统「Rf」· 卡片 / 列表行 / 区块标题
///
/// 卡片只允许 2 种（设计系统 §2.3）：
/// - [RfHeroCard]：每屏最多 1 个，可有渐变/封面图，圆角 32；
/// - [RfCard]：琉璃玻璃面，圆角 26，**无渐变、卡中卡不超过 1 层**。
///
/// 列表行 [RfListRow] 与指标行 [RfMetricRow] 是"入口/数据"的唯一写法：
/// 高度一致、图标底座一致、右箭头一致——这是"功能分类清楚"的视觉前提。
library;

import 'package:flutter/material.dart';

import '../../config/v4_theme.dart';
import 'rf_buttons.dart';
import 'rf_tokens.dart';

/// 琉璃玻璃卡（默认卡片）。`onTap` 给了才有按压缩放。
class RfCard extends StatelessWidget {
  const RfCard({
    super.key,
    required this.child,
    this.padding = RfGap.card,
    this.radius = RfRadius.card,
    this.onTap,
    this.color,
    this.border,
    this.shadow,
    this.clip = true,
    this.gradient,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? onTap;
  final Color? color;
  final Border? border;
  final List<BoxShadow>? shadow;
  final bool clip;

  /// 给了渐变就不用玻璃底（只在"彩色重点区"用，每屏 ≤1 处）
  final Gradient? gradient;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    BoxDecoration deco = gradient != null
        ? BoxDecoration(
            gradient: gradient,
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(
              color: Colors.white.withValues(alpha: s.dark ? 0.10 : 0.65),
            ),
            boxShadow: shadow ?? s.shadow,
          )
        : RfGlass.decoration(s, radius: radius, shadow: shadow, color: color);
    if (border != null) {
      deco = deco.copyWith(border: border);
    }
    Widget box = Container(
      padding: padding,
      decoration: deco,
      child: child,
    );
    if (onTap == null) return box;
    return RfTapScale(
      onTap: onTap,
      child: clip ? ClipRRect(borderRadius: BorderRadius.circular(radius), child: box) : box,
    );
  }
}

/// 主角卡（每屏最多 1 个）：渐变底 + 大圆角 + 可带封面图。
///
/// 用户 2026-12-13 明确要求：首页「继续读」hero **必须有文章封面**。
class RfHeroCard extends StatelessWidget {
  const RfHeroCard({
    super.key,
    required this.eyebrow,
    required this.title,
    this.meta,
    this.metaMaxLines = 1,
    this.cover,
    this.coverSize = 76,
    this.trailingValue,
    this.trailingLabel,
    this.actionLabel,
    this.onAction,
    this.actionIcon,
    this.bottom,
    this.onTap,
  });

  /// 卡内小标（11 强调色：'继续读' / '今天'）
  final String eyebrow;

  /// 主标题（16 w800，最多 2 行）
  final String title;

  /// 一句元信息（12：'上次读到 62% · 约 9 分钟'）
  final String? meta;

  /// 元信息最多几行（默认 1；v2.40 助理 Hero 放一句完整建议时用 2~3 行）
  final int metaMaxLines;

  /// 封面（文章插图/材料封面），必须真实存在——没有就不传，不要放占位图
  final Widget? cover;
  final double coverSize;

  /// 右上角大数字（'62%'）与其下小字（'已读'）
  final String? trailingValue;
  final String? trailingLabel;

  /// 卡内主按钮（"继续读"/"开始"）
  final String? actionLabel;
  final VoidCallback? onAction;
  final IconData? actionIcon;

  /// 按钮下方的自定义内容
  final Widget? bottom;

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final Widget body = Container(
      padding: const EdgeInsets.all(14),
      decoration: RfGlass.heroDecoration(s),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (cover != null) ...<Widget>[
                ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: SizedBox(
                    width: coverSize,
                    height: coverSize,
                    child: cover,
                  ),
                ),
                const SizedBox(width: RfGap.sm),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      eyebrow,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: RfType.badgeAccent(s),
                    ),
                    const SizedBox(height: RfGap.xxs),
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: RfType.cardTitle(s),
                    ),
                    if (meta != null) ...<Widget>[
                      const SizedBox(height: 6),
                      Text(
                        meta!,
                        maxLines: metaMaxLines,
                        overflow: TextOverflow.ellipsis,
                        style: RfType.meta(s),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailingValue != null) ...<Widget>[
                const SizedBox(width: RfGap.xs),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(trailingValue!, style: RfType.heroNumber(s)),
                    if (trailingLabel != null)
                      Text(trailingLabel!, style: RfType.metaFaint(s)),
                  ],
                ),
              ],
            ],
          ),
          if (actionLabel != null) ...<Widget>[
            const SizedBox(height: RfGap.sm),
            RfPrimaryButton(
              label: actionLabel!,
              icon: actionIcon,
              onPressed: onAction,
              height: 44,
            ),
          ],
          if (bottom != null) ...<Widget>[
            const SizedBox(height: RfGap.sm),
            bottom!,
          ],
        ],
      ),
    );
    if (onTap == null) return body;
    return RfTapScale(onTap: onTap, child: body);
  }
}

/// 区块标题：`01 ┃ 今天读什么`（序号强调色 + 标题 15 w800 + 右侧动作）。
///
/// 序号不是装饰：它给用户一条"这一屏有几个区块"的阅读顺序，
/// 也是"功能分类清楚"的最廉价手段。
class RfSectionTitle extends StatelessWidget {
  const RfSectionTitle({
    super.key,
    required this.title,
    this.index,
    this.action,
    this.padding = const EdgeInsets.only(top: RfGap.lg, bottom: RfGap.xs),
  });

  final String title;

  /// '01' / '02'；null = 不显示序号（次级分组用）
  final String? index;

  /// 右侧动作（[RfTertiaryButton] 或 [RfHeaderAction]）
  final Widget? action;

  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return Padding(
      padding: padding,
      child: Row(
        children: <Widget>[
          if (index != null) ...<Widget>[
            Text(index!, style: RfType.badgeAccent(s)),
            const SizedBox(width: RfGap.xs),
          ],
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: RfType.sectionTitle(s),
            ),
          ),
          if (action != null) action!,
        ],
      ),
    );
  }
}

/// 列表行：图标底座 + 标题 + 一句副标 + 右箭头（入口的唯一写法）。
///
/// 高度不写死：按内容撑开 + 上下 11，长副标自动省略，不会把标题挤成竖排。
class RfListRow extends StatelessWidget {
  const RfListRow({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.tintIndex = 0,
    this.trailing,
    this.trailingText,
    this.onTap,
    this.showChevron = true,
    this.last = false,
    this.padding = const EdgeInsets.symmetric(vertical: 11),
    this.titleWidget,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;

  /// 图标底座取 V4Skin.pastels 的第几组（0..3 循环）
  final int tintIndex;

  final Widget? trailing;

  /// 右侧一行值（'共 486 词'）
  final String? trailingText;

  final VoidCallback? onTap;
  final bool showChevron;
  final bool last;
  final EdgeInsetsGeometry padding;

  /// 需要富文本标题时用（例如带高亮）
  final Widget? titleWidget;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final Widget row = Container(
      padding: padding,
      decoration: BoxDecoration(
        border: last
            ? null
            : Border(bottom: BorderSide(color: RfGlass.hairline(s))),
      ),
      child: Row(
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                gradient: RfGlass.tileGradient(s, tintIndex),
                borderRadius: BorderRadius.circular(RfRadius.tile),
              ),
              alignment: Alignment.center,
              child: Icon(icon, size: 18, color: s.ink),
            ),
            const SizedBox(width: RfGap.sm),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                titleWidget ??
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: RfType.rowTitle(s),
                    ),
                if (subtitle != null && subtitle!.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: RfType.meta(s),
                  ),
                ],
              ],
            ),
          ),
          if (trailingText != null) ...<Widget>[
            const SizedBox(width: RfGap.xs),
            Text(trailingText!, style: RfType.meta(s)),
          ],
          if (trailing != null) ...<Widget>[
            const SizedBox(width: RfGap.xs),
            trailing!,
          ],
          if (showChevron) ...<Widget>[
            const SizedBox(width: 2),
            Icon(Icons.chevron_right_rounded, size: 18, color: s.inkFaint),
          ],
        ],
      ),
    );
    if (onTap == null) return row;
    return RfTapScale(onTap: onTap, child: row);
  }
}

/// 指标行：左标签、右数值（可折行、右对齐）、可选证据一行。
///
/// v2.31.1 修过「五维数值横向截断」：这里用 Flexible + 2 行，长数值换行不裁。
class RfMetricRow extends StatelessWidget {
  const RfMetricRow({
    super.key,
    required this.label,
    required this.value,
    this.evidence,
    this.accent,
    this.last = false,
  });

  final String label;
  final String value;
  final String? evidence;
  final Color? accent;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: last
            ? null
            : Border(bottom: BorderSide(color: RfGlass.hairline(s))),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 3,
            height: 14,
            margin: const EdgeInsets.only(top: 3, right: 10),
            decoration: BoxDecoration(
              color: accent ?? s.accent,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(label, style: RfType.label(s)),
                if (evidence != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      evidence!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: RfType.meta(s),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: RfGap.xs),
          Flexible(
            flex: 2,
            child: Text(
              value,
              maxLines: 2,
              textAlign: TextAlign.right,
              overflow: TextOverflow.ellipsis,
              style: RfType.rowTitle(s).copyWith(
                color: accent ?? s.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 小角标（级别/来源/难度）：11 w700，不承载句子。
class RfTag extends StatelessWidget {
  const RfTag({
    super.key,
    required this.label,
    this.tintIndex = 3,
    this.icon,
    this.solid = false,
  });

  final String label;
  final int tintIndex;
  final IconData? icon;
  final bool solid;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final Color bg = solid
        ? s.accent
        : Color.alphaBlend(
            s.pastelAt(tintIndex).first.withValues(alpha: 0.9),
            s.surface,
          );
    final Color fg = solid ? s.onAccent : s.ink;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(RfRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 11, color: fg),
            const SizedBox(width: 3),
          ],
          Text(label, style: RfType.badge(s).copyWith(color: fg)),
        ],
      ),
    );
  }
}

/// 四宫格方块（"四阶"这种并列选项的唯一写法）：图标 + 标题 + 一句副标。
class RfGridTile extends StatelessWidget {
  const RfGridTile({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.tintIndex = 1,
    this.onTap,
    this.selected = false,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final int tintIndex;
  final VoidCallback? onTap;
  final bool selected;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return RfTapScale(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: RfGlass.decoration(
          s,
          radius: 20,
          // 宫格是"一屏 4 个"，用卡片的整条柔影会发闷，这里调轻一档
          shadow: <BoxShadow>[
            BoxShadow(
              color: s.accent.withValues(alpha: s.dark ? 0.20 : 0.10),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
          color: selected
              ? Color.alphaBlend(
                  s.pastelAt(tintIndex).first.withValues(alpha: 0.55),
                  s.glass,
                )
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Row(
              children: <Widget>[
                if (icon != null)
                  Icon(icon, size: 20, color: s.ink),
                const Spacer(),
                if (trailing != null) trailing!,
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: RfType.cardTitle(s),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: RfType.meta(s),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
