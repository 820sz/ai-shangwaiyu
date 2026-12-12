import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'rf_mockup_kit.dart';
import 'rf_mockup_controls.dart';

class RfMockInputScreen extends StatelessWidget {
  final bool dark;
  const RfMockInputScreen({required this.dark});

  @override
  Widget build(BuildContext context) {
    final RfColors c = RfColors(dark: dark, paper: false);
    return RfPageShell(
      dark: dark,
      eyebrow: '2026 年 12 月 13 日 · 周六',
      title: '输入',
      actions: <Widget>[
        RfCircleAction(icon: Icons.history, dark: dark, color: c.ink),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          RfHeroCard(
            dark: dark,
            eyebrow: '继续读',
            title: 'The Four Million · 第二节',
            meta: '上次读到 62% · 约 9 分钟读完',
            cornerMetric: '62%',
            cornerMetricLabel: '已读',
            primaryLabel: '继续读',
            primaryIcon: Icons.auto_stories_outlined,
          ),
          RfSectionTitle(
              dark: dark, index: '01', title: '今天读什么'),
          RfCard(
            dark: dark,
            padding: const EdgeInsets.symmetric(horizontal: RfGap.md),
            child: Column(
              children: <Widget>[
                RfListRow(
                  dark: dark,
                  icon: Icons.explore_outlined,
                  title: '找材料',
                  sub: '频道 / 自由搜 / 按我的情况',
                ),
                Divider(height: 0.8, thickness: 0.8, color: c.hair),
                RfListRow(
                  dark: dark,
                  icon: Icons.add_photo_alternate_outlined,
                  title: '上传材料',
                  sub: '拍照 / 相册 / 链接 / 文件',
                ),
              ],
            ),
          ),
          RfSectionTitle(dark: dark, index: '02', title: '我的内容'),
          RfCard(
            dark: dark,
            padding: const EdgeInsets.symmetric(horizontal: RfGap.md),
            child: Column(
              children: <Widget>[
                RfListRow(
                  dark: dark,
                  icon: Icons.auto_awesome_outlined,
                  title: 'AI 生词定制文章',
                  sub: '用生词写一篇 · 已有 3 篇',
                ),
                Divider(height: 0.8, thickness: 0.8, color: c.hair),
                RfListRow(
                  dark: dark,
                  icon: Icons.menu_book_outlined,
                  title: '我的词汇本',
                  sub: '共 486 词 · 今天 12 个待复习',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════
// 屏幕 2 · 输出(§3.2,纸面皮肤 + 同款页头)
// ═══════════════════════════════════════════════════════════════════

class _TierCard extends StatelessWidget {
  final bool dark;
  final String index;
  final String title;
  final String meta;
  final bool active;
  const _TierCard({
    required this.dark,
    required this.index,
    required this.title,
    required this.meta,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    final RfColors c = RfColors(dark: dark, paper: false);
    return Container(
      padding: const EdgeInsets.all(RfGap.sm),
      decoration: BoxDecoration(
        color: active ? c.accentSoft : c.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: active ? c.accent.withValues(alpha: .45) : c.hair),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(index,
              style: RfFont.badge.copyWith(
                  color: active ? c.accent : c.inkSoft)),
          const SizedBox(height: RfGap.xs),
          Text(title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: RfFont.label.copyWith(color: c.ink)),
          const SizedBox(height: 2),
          Text(meta,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: RfFont.meta.copyWith(color: c.inkSoft)),
        ],
      ),
    );
  }
}

class RfMockOutputScreen extends StatelessWidget {
  final bool dark;
  const RfMockOutputScreen({required this.dark});

  @override
  Widget build(BuildContext context) {
    final RfColors c = RfColors(dark: dark, paper: true);
    return RfPageShell(
      dark: dark,
      paper: true,
      eyebrow: '输出 · 12 月 13 日',
      title: '输出',
      actions: <Widget>[
        RfCircleAction(icon: Icons.insights_outlined, dark: dark, color: c.ink),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          RfHeroCard(
            dark: dark,
            eyebrow: '继续练习',
            title: '写译 · 段落练习',
            meta: '上次 78 分 · 冠词错 3 处',
            cornerMetric: '78',
            cornerMetricLabel: '上次得分',
            primaryLabel: '继续练习',
            primaryIcon: Icons.edit_outlined,
          ),
          RfSectionTitle(dark: dark, index: '01', title: '四阶练习'),
          Row(
            children: <Widget>[
              Expanded(
                  child: _TierCard(
                      dark: dark,
                      index: '01',
                      title: '写词',
                      meta: '已完成 12/20',
                      active: true)),
              const SizedBox(width: RfGap.sm),
              Expanded(
                  child: _TierCard(
                      dark: dark, index: '02', title: '写句', meta: '已完成 8/20')),
            ],
          ),
          const SizedBox(height: RfGap.sm),
          Row(
            children: <Widget>[
              Expanded(
                  child: _TierCard(
                      dark: dark, index: '03', title: '写段', meta: '已完成 5/12')),
              const SizedBox(width: RfGap.sm),
              Expanded(
                  child: _TierCard(
                      dark: dark, index: '04', title: '写篇', meta: '已完成 2/6')),
            ],
          ),
          RfSectionTitle(dark: dark, index: '02', title: '待办'),
          RfCard(
            dark: dark,
            padding: const EdgeInsets.symmetric(horizontal: RfGap.md),
            child: Column(
              children: <Widget>[
                RfListRow(
                  dark: dark,
                  icon: Icons.refresh,
                  title: '复习到期词',
                  sub: '今天到期 42 个 · 约 12 分钟',
                  value: '42',
                ),
              ],
            ),
          ),
          RfSectionTitle(dark: dark, index: '03', title: '写译与复盘'),
          RfCard(
            dark: dark,
            padding: const EdgeInsets.symmetric(horizontal: RfGap.md),
            child: Column(
              children: <Widget>[
                RfListRow(
                    dark: dark,
                    icon: Icons.rate_review_outlined,
                    title: '写译批改',
                    value: '本周 3 篇'),
                Divider(height: 0.8, thickness: 0.8, color: c.hair),
                RfListRow(
                    dark: dark,
                    icon: Icons.history_edu_outlined,
                    title: '写译记录',
                    value: '共 18 篇'),
                Divider(height: 0.8, thickness: 0.8, color: c.hair),
                RfListRow(
                    dark: dark,
                    icon: Icons.library_books_outlined,
                    title: '题库',
                    value: '真题 120'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════
// 屏幕 3 · 词汇本(书籍分类 → 书组 → p0-3 页码组;动作条在展开区)
// ═══════════════════════════════════════════════════════════════════
