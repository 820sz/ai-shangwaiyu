import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'rf_mockup_kit.dart';
import 'rf_mockup_controls.dart';

class _WordChip extends StatelessWidget {
  final String text;
  final bool dark;
  const _WordChip({required this.text, required this.dark});

  @override
  Widget build(BuildContext context) {
    final RfColors c = RfColors(dark: dark, paper: false);
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: RfGap.sm, vertical: RfGap.xxs + 2),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: c.hair),
      ),
      child: Text(text,
          style: RfFont.meta.copyWith(
              color: c.ink, fontWeight: FontWeight.w600)),
    );
  }
}

class _WordEntry extends StatelessWidget {
  final bool dark;
  final String word;
  final String meaning;
  const _WordEntry({
    required this.dark,
    required this.word,
    required this.meaning,
  });

  @override
  Widget build(BuildContext context) {
    final RfColors c = RfColors(dark: dark, paper: false);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: RfGap.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: Text(word,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: RfFont.label.copyWith(color: c.ink)),
          ),
          const SizedBox(width: RfGap.sm),
          Flexible(
            child: Text(meaning,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: RfFont.body.copyWith(color: c.inkSoft)),
          ),
        ],
      ),
    );
  }
}

class RfMockWordsScreen extends StatelessWidget {
  final bool dark;
  const RfMockWordsScreen({required this.dark});

  @override
  Widget build(BuildContext context) {
    final RfColors c = RfColors(dark: dark, paper: false);
    return RfPageShell(
      dark: dark,
      eyebrow: '词汇本 · 按书籍',
      title: '词汇本',
      showBack: true,
      actions: <Widget>[
        RfCircleAction(icon: Icons.search, dark: dark, color: c.ink),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text('共 486 词 · 12 个待复习',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: RfFont.meta.copyWith(color: c.inkSoft)),
              ),
            ],
          ),
          RfSectionTitle(dark: dark, index: '01', title: '按书籍'),
          RfCard(
            dark: dark,
            padding: const EdgeInsets.fromLTRB(
                RfGap.md, RfGap.sm, RfGap.md, RfGap.xs),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                // 书组标题(不竖排:动作不再塞 trailing)
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text('The Four Million',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: RfFont.title.copyWith(color: c.ink)),
                    ),
                    const SizedBox(width: RfGap.xs),
                    Text('2400 词 · C1',
                        style: RfFont.meta.copyWith(color: c.inkSoft)),
                  ],
                ),
                const SizedBox(height: RfGap.xs),
                Divider(height: 0.8, thickness: 0.8, color: c.hair),
                // 页码组 1:折叠
                SizedBox(
                  height: 44,
                  child: Row(
                    children: <Widget>[
                      Text('p0–p1',
                          style: RfFont.label.copyWith(color: c.ink)),
                      const SizedBox(width: RfGap.xs),
                      Text('32 词 · 已掌握 20',
                          style: RfFont.meta.copyWith(color: c.inkSoft)),
                      const Spacer(),
                      Icon(Icons.expand_more, size: 20, color: c.inkSoft),
                    ],
                  ),
                ),
                Divider(height: 0.8, thickness: 0.8, color: c.hair),
                // 页码组 2:展开 → 标题/副标题/动作条都在展开区
                SizedBox(
                  height: 44,
                  child: Row(
                    children: <Widget>[
                      Text('p2–p3',
                          style: RfFont.label.copyWith(color: c.ink)),
                      const SizedBox(width: RfGap.xs),
                      Text('48 词 · 今天 12 个',
                          style: RfFont.meta.copyWith(color: c.accent)),
                      const Spacer(),
                      Icon(Icons.expand_less, size: 20, color: c.inkSoft),
                    ],
                  ),
                ),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(RfGap.sm),
                  decoration: BoxDecoration(
                    color: dark
                        ? Colors.white.withValues(alpha: 0.03)
                        : const Color(0xFFFAF8F4),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text('第二节 · 来自 12 月 11 日阅读',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: RfFont.meta.copyWith(color: c.inkSoft)),
                      const SizedBox(height: RfGap.xs),
                      // 动作条:放在展开区,不挤标题
                      Wrap(
                        spacing: RfGap.xs,
                        runSpacing: RfGap.xs,
                        children: <Widget>[
                          _WordChip(text: '复习这 48 词', dark: dark),
                          _WordChip(text: '导出', dark: dark),
                          _WordChip(text: '标记已掌握', dark: dark),
                        ],
                      ),
                      const SizedBox(height: RfGap.xs),
                      Divider(height: 0.8, thickness: 0.8, color: c.hair),
                      _WordEntry(
                          dark: dark, word: 'generalist', meaning: '多面手'),
                      _WordEntry(
                          dark: dark, word: 'recalibrate', meaning: '重新校准'),
                      _WordEntry(
                          dark: dark, word: 'sustained', meaning: '持续的'),
                    ],
                  ),
                ),
              ],
            ),
          ),
          RfSectionTitle(dark: dark, index: '02', title: '其它书籍'),
          RfCard(
            dark: dark,
            padding: const EdgeInsets.symmetric(horizontal: RfGap.md),
            child: Column(
              children: <Widget>[
                RfListRow(
                  dark: dark,
                  icon: Icons.menu_book_outlined,
                  title: 'The Quiet Hour',
                  sub: '126 词 · 3 个页码组',
                ),
                Divider(height: 0.8, thickness: 0.8, color: c.hair),
                RfListRow(
                  dark: dark,
                  icon: Icons.menu_book_outlined,
                  title: '未归类',
                  sub: '28 词 · 导入时未填写来源',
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
// 屏幕 4 · 任务详情(统一页头 + 主按钮 1 + 次按钮并排 + 编辑文字链 + 时间线)
// ═══════════════════════════════════════════════════════════════════

class _TimelineRow extends StatelessWidget {
  final bool dark;
  final String time;
  final String title;
  final String desc;
  final bool last;
  final bool active;
  const _TimelineRow({
    required this.dark,
    required this.time,
    required this.title,
    required this.desc,
    this.last = false,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    final RfColors c = RfColors(dark: dark, paper: false);
    return SizedBox(
      height: 64,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 24,
            child: Column(
              children: <Widget>[
                Container(
                  width: 10,
                  height: 10,
                  margin: const EdgeInsets.only(top: 3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: active ? c.accent : c.card,
                    border: Border.all(
                        color: active ? c.accent : c.hair, width: 2),
                  ),
                ),
                if (!last)
                  Expanded(
                    child: Container(width: 1.5, color: c.hair),
                  ),
              ],
            ),
          ),
          const SizedBox(width: RfGap.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: RfFont.label.copyWith(color: c.ink)),
                const SizedBox(height: 2),
                Text(desc,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: RfFont.meta.copyWith(color: c.inkSoft)),
              ],
            ),
          ),
          const SizedBox(width: RfGap.xs),
          Text(time, style: RfFont.meta.copyWith(color: c.inkSoft)),
        ],
      ),
    );
  }
}

class RfMockTaskScreen extends StatelessWidget {
  final bool dark;
  const RfMockTaskScreen({required this.dark});

  @override
  Widget build(BuildContext context) {
    final RfColors c = RfColors(dark: dark, paper: false);
    return RfPageShell(
      dark: dark,
      eyebrow: '助理 · 今日任务',
      title: '复习 42 个到期词',
      showBack: true,
      actions: <Widget>[
        RfCircleAction(icon: Icons.more_horiz, dark: dark, color: c.ink),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          RfCard(
            dark: dark,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                RfMetricRow(
                  dark: dark,
                  label: '目标时长',
                  value: '12 分钟',
                  evidence: '12 个词 × 约 1 分钟',
                ),
                const SizedBox(height: RfGap.md),
                RfMetricRow(
                  dark: dark,
                  label: '为什么安排这条',
                  value: '3 天内到期 · 复习准确率 82%',
                  evidence: '近 7 天有 3 次复习未完成',
                ),
              ],
            ),
          ),
          const SizedBox(height: RfGap.md),
          RfPrimaryButton(
              dark: dark, label: '开始复习', icon: Icons.play_arrow_rounded),
          const SizedBox(height: RfGap.xs),
          Row(
            children: <Widget>[
              Expanded(
                child: RfSecondaryButton(
                    dark: dark, label: '标记完成', icon: Icons.check),
              ),
              const SizedBox(width: RfGap.xs),
              Expanded(
                child: RfSecondaryButton(dark: dark, label: '今天跳过'),
              ),
            ],
          ),
          const SizedBox(height: RfGap.xxs),
          RfTertiaryLink(dark: dark, label: '编辑标题 / 时长'),
          RfSectionTitle(dark: dark, index: '01', title: '时间线'),
          RfCard(
            dark: dark,
            padding: const EdgeInsets.fromLTRB(
                RfGap.md, RfGap.sm, RfGap.md, RfGap.xs),
            child: Column(
              children: <Widget>[
                _TimelineRow(
                    dark: dark,
                    time: '09:12',
                    title: '自动排入',
                    desc: '助理按到期词与近 7 天完成率生成',
                    active: true),
                _TimelineRow(
                    dark: dark,
                    time: '09:30',
                    title: '开始复习',
                    desc: '点「开始复习」后记录开始时间'),
                _TimelineRow(
                    dark: dark,
                    time: '待完成',
                    title: '完成后结算',
                    desc: '完成或跳过都会写进复盘统计',
                    last: true),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════
// 出图
// ═══════════════════════════════════════════════════════════════════
