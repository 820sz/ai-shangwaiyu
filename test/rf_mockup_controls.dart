import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'rf_mockup_kit.dart';

class RfHeroCard extends StatelessWidget {
  final bool dark;
  final String? eyebrow;
  final String title;
  final String meta;
  final String primaryLabel;
  final IconData primaryIcon;
  final String? cornerMetric;
  final String? cornerMetricLabel;

  const RfHeroCard({
    super.key,
    required this.dark,
    required this.title,
    required this.meta,
    required this.primaryLabel,
    required this.primaryIcon,
    this.eyebrow,
    this.cornerMetric,
    this.cornerMetricLabel,
  });

  @override
  Widget build(BuildContext context) {
    final RfColors c = RfColors(dark: dark, paper: false);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(RfGap.md),
      decoration: BoxDecoration(
        gradient: c.heroFill,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: c.hair),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if (eyebrow != null)
                      Text(eyebrow!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: RfFont.badge.copyWith(
                              color: c.accent, letterSpacing: 1.2)),
                    if (eyebrow != null) const SizedBox(height: RfGap.xxs),
                    Text(title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: RfFont.hero.copyWith(color: c.ink)),
                    const SizedBox(height: RfGap.xxs),
                    Text(meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: RfFont.meta.copyWith(color: c.inkSoft)),
                  ],
                ),
              ),
              if (cornerMetric != null) ...<Widget>[
                const SizedBox(width: RfGap.sm),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    Text(cornerMetric!,
                        maxLines: 1,
                        style: RfFont.hero.copyWith(color: c.accent)),
                    if (cornerMetricLabel != null)
                      Text(cornerMetricLabel!,
                          maxLines: 1,
                          style: RfFont.meta.copyWith(color: c.inkSoft)),
                  ],
                ),
              ],
            ],
          ),
          const SizedBox(height: RfGap.md),
          RfPrimaryButton(
            dark: dark,
            label: primaryLabel,
            icon: primaryIcon,
          ),
        ],
      ),
    );
  }
}

/// 列表行:左图标 24 + 标题 + 副标 1 行 + 右侧值/箭头;高 52,分隔线 0.8

class RfListRow extends StatelessWidget {
  final bool dark;
  final IconData? icon;
  final String title;
  final String? sub;
  final String? value;
  final bool showArrow;
  final bool showDivider;
  const RfListRow({
    super.key,
    required this.dark,
    required this.title,
    this.icon,
    this.sub,
    this.value,
    this.showArrow = true,
    this.showDivider = false,
  });

  @override
  Widget build(BuildContext context) {
    final RfColors c = RfColors(dark: dark, paper: false);
    return SizedBox(
      height: 52,
      child: Row(
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 24, color: c.inkSoft),
            const SizedBox(width: RfGap.sm),
          ],
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: RfFont.label.copyWith(color: c.ink)),
                if (sub != null)
                  Text(sub!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: RfFont.meta.copyWith(color: c.inkSoft)),
              ],
            ),
          ),
          if (value != null) ...<Widget>[
            const SizedBox(width: RfGap.xs),
            Text(value!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: RfFont.meta.copyWith(color: c.inkSoft)),
          ],
          if (showArrow) ...<Widget>[
            const SizedBox(width: RfGap.xxs),
            Icon(Icons.chevron_right, size: 18, color: c.inkSoft),
          ],
        ],
      ),
    );
  }
}

/// 指标行:label 左、value 右(最多 2 行、右对齐)、3px 细条、evidence 1 行

class RfMetricRow extends StatelessWidget {
  final bool dark;
  final String label;
  final String value;
  final String? evidence;
  const RfMetricRow({
    super.key,
    required this.dark,
    required this.label,
    required this.value,
    this.evidence,
  });

  @override
  Widget build(BuildContext context) {
    final RfColors c = RfColors(dark: dark, paper: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Text(label,
                    style: RfFont.meta.copyWith(color: c.inkSoft)),
              ),
            ),
            const SizedBox(width: RfGap.sm),
            Flexible(
              child: Text(
                value,
                maxLines: 2,
                textAlign: TextAlign.right,
                overflow: TextOverflow.ellipsis,
                style: RfFont.label.copyWith(color: c.ink),
              ),
            ),
          ],
        ),
        if (evidence != null) ...<Widget>[
          const SizedBox(height: RfGap.xxs),
          Text(evidence!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: RfFont.meta.copyWith(color: c.inkSoft)),
        ],
        const SizedBox(height: RfGap.xs),
        // 3px 细条(证据强度/进度)
        Container(
          height: 3,
          decoration: BoxDecoration(
            color: c.hair,
            borderRadius: BorderRadius.circular(2),
          ),
          child: FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: 0.62,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: c.accent,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 主按钮:Filled 高 48,圆角 14,整宽;每屏 ≤1

class RfPrimaryButton extends StatelessWidget {
  final bool dark;
  final String label;
  final IconData icon;
  const RfPrimaryButton({
    super.key,
    required this.dark,
    required this.label,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final RfColors c = RfColors(dark: dark, paper: false);
    return Container(
      height: 48,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: c.accent,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Icon(icon, size: 18, color: Colors.white),
          const SizedBox(width: RfGap.xs),
          Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: RfFont.label.copyWith(
                  color: Colors.white, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

/// 次按钮:高 40,可并排 2 个

class RfSecondaryButton extends StatelessWidget {
  final bool dark;
  final String label;
  final IconData? icon;
  const RfSecondaryButton({
    super.key,
    required this.dark,
    required this.label,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final RfColors c = RfColors(dark: dark, paper: false);
    return Container(
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.hair),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 16, color: c.ink),
            const SizedBox(width: RfGap.xxs),
          ],
          Flexible(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: RfFont.label.copyWith(color: c.ink)),
          ),
        ],
      ),
    );
  }
}

/// 三级文字链:高 32

class RfTertiaryLink extends StatelessWidget {
  final bool dark;
  final String label;
  const RfTertiaryLink({super.key, required this.dark, required this.label});

  @override
  Widget build(BuildContext context) {
    final RfColors c = RfColors(dark: dark, paper: false);
    return SizedBox(
      height: 32,
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(label,
            style: RfFont.meta.copyWith(
                color: c.accent, fontWeight: FontWeight.w600)),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════
// 屏幕 1 · 输入(§3.1)
//   Hero 继续读 / 唯一「找材料」/ 唯一「上传材料」/ AI 文章行 / 词汇本行
// ═══════════════════════════════════════════════════════════════════
