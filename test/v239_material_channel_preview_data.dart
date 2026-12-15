/// 材料中心 · 频道页 v2.39 方案稿的假数据（形状与生产一致，不联网）。
library;

import 'package:flutter/material.dart';

import 'package:readflow/config/v4_theme.dart';
import 'package:readflow/services/material_library.dart';
import 'package:readflow/widgets/material_result_list.dart';
import 'package:readflow/widgets/rf/rf.dart';

/// 方案稿固定"当前时间"（只用于日期文案；不参与任何生产逻辑）。
final DateTime mcpNow = DateTime.now();

/// 12 条发现结果：论文 6 + 外刊/新闻 4 + 文章 2（分组顺序与生产一致）。
List<Widget> mcpDiscoverResults() {
  Widget paper(
    String title,
    String snippet, {
    String source = 'DeepSeek 搜索 · 教育技术',
    required int daysAgo,
    double? coverage,
    String cefr = '',
    int authority = 3,
  }) =>
      MaterialResultCard(
        title: title,
        url: 'https://example.com/paper/${title.hashCode}',
        sourceLabel: source,
        kind: 'paper',
        snippet: snippet,
        coverage: coverage,
        cefr: cefr,
        date: mcpNow.subtract(Duration(days: daysAgo)),
        fromSearchApi: true,
        authority: authority,
        enableLazyCoverFetch: false,
        onRead: () {},
        onSave: () {},
        onOpenOriginal: () {},
      );
  Widget news(
    String title,
    String snippet, {
    required String source,
    required int daysAgo,
    String? estimate,
  }) =>
      MaterialResultCard(
        title: title,
        url: 'https://example.com/news/${title.hashCode}',
        sourceLabel: source,
        kind: 'news',
        snippet: snippet,
        estimateLabel: estimate,
        date: mcpNow.subtract(Duration(days: daysAgo)),
        enableLazyCoverFetch: false,
        onRead: () {},
        onSave: () {},
        onOpenOriginal: () {},
      );
  Widget article(
    String title,
    String snippet, {
    required String source,
    int? daysAgo,
  }) =>
      MaterialResultCard(
        title: title,
        url: 'https://example.com/article/${title.hashCode}',
        sourceLabel: source,
        kind: 'article',
        snippet: snippet,
        date: daysAgo == null ? null : mcpNow.subtract(Duration(days: daysAgo)),
        enableLazyCoverFetch: false,
        onRead: () {},
        onSave: () {},
        onOpenOriginal: () {},
      );

  return <Widget>[
    paper(
      'AI and the Future of Language Learning',
      '研究综述：大模型作为语言学习伙伴的效果、边界与课堂落地方式。',
      daysAgo: 2,
      coverage: 0.94,
      cefr: 'B2',
    ),
    paper(
      'Rethinking Vocabulary Acquisition Through Spaced Repetition',
      '间隔重复与语境输入如何配合：一项 1,200 名学习者的对照实验。',
      source: 'arXiv',
      daysAgo: 4,
      coverage: 0.86,
      cefr: 'B2',
      authority: 4,
    ),
    paper(
      'The Quiet Hour: Why Deep Reading Still Matters',
      '深度阅读的注意力机制与认知收益，附可操作的自测清单。',
      source: 'Nature',
      daysAgo: 6,
      coverage: 0.91,
      cefr: 'C1',
      authority: 4,
    ),
    paper(
      'Measuring Input Comprehensibility in Informal Contexts',
      '非正式语境下的可理解输入怎么测：方法、工具与局限。',
      source: 'IEEE',
      daysAgo: 10,
      coverage: 0.89,
      cefr: 'C1',
    ),
    paper(
      'Reading Habits and Long-Term Retention',
      '长期阅读习惯与词汇保持率的追踪研究。',
      source: 'ACM',
      daysAgo: 10,
      coverage: 0.93,
      cefr: 'B2',
    ),
    paper(
      'Bilingual Minds and the Self-Study Routine',
      '双语学习者的自学节奏：输入量、复现与输出之间的平衡。',
      source: 'DeepSeek 搜索 · 语言学',
      daysAgo: 12,
      coverage: 0.88,
      cefr: 'B2',
    ),
    news(
      'How AI Is Rewiring the Way We Learn Languages',
      '外刊报道：AI 如何改变语言学习方式，以及哪些能力仍然靠人。',
      source: 'The Atlantic',
      daysAgo: 1,
      estimate: '预计 B1~B2 · 中等',
    ),
    news(
      'The Science of Sleep and Memory',
      '睡眠如何巩固记忆：来自神经科学的最新证据。',
      source: 'NPR',
      daysAgo: 3,
      estimate: '预计 B1~B2 · 中等',
    ),
    news(
      'Why We Read: The Case for Deep Reading',
      '在碎片化时代重新为阅读辩护：慢读、长文与专注。',
      source: 'The Atlantic',
      daysAgo: 6,
      estimate: '预计 B2 · 中等',
    ),
    news(
      'A field guide to better notes',
      '怎样记笔记才真正帮助理解：从摘抄到结构化复述。',
      source: 'Farnam Street',
      daysAgo: 5,
      estimate: '预计 B1~B2 · 中等',
    ),
    article(
      'How to Take Smart Notes',
      '卡片盒笔记法入门：把读到的东西变成自己的问题。',
      source: 'Farnam Street',
      daysAgo: 10,
    ),
    article(
      'The Four Million',
      'O. Henry 的短篇小说集,公版原文全文可读。',
      source: 'Project Gutenberg',
    ),
  ];
}

/// 发现 Tab 第 1 页的分组内容（10 条 = 论文 6 + 外刊/新闻 4）。
List<Widget> mcpDiscoverPage1() {
  final List<Widget> cards = mcpDiscoverResults();
  final List<Widget> out = <Widget>[];
  void addCards(List<Widget> list) {
    for (final Widget c in list) {
      out.add(c);
      out.add(
        Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(0, 0, 6, 2),
            child: _McpHideRow(),
          ),
        ),
      );
      out.add(const SizedBox(height: RfGap.sm));
    }
  }

  out.add(_McpGroupHeader(label: '论文', count: '本页 6 条 · 共 6 条'));
  addCards(cards.sublist(0, 6));
  out.add(_McpGroupHeader(label: '外刊/新闻', count: '本页 4 条 · 共 4 条'));
  addCards(cards.sublist(6, 10));
  return out;
}

class _McpGroupHeader extends StatelessWidget {
  const _McpGroupHeader({required this.label, required this.count});
  final String label;
  final String count;
  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return RfSectionTitle(
      title: label,
      padding: const EdgeInsets.only(top: RfGap.lg, bottom: RfGap.xs),
      action: Text(count, style: RfType.metaFaint(s)),
    );
  }
}

class _McpHideRow extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(Icons.thumb_down_alt_outlined, size: 13, color: s.inkFaint),
        const SizedBox(width: 4),
        Text('不感兴趣', style: RfType.metaFaint(s)),
      ],
    );
  }
}

List<ShelfItem> mcpMineItems() => <ShelfItem>[
      ShelfItem(
        id: 1,
        title: 'How AI Is Rewiring the Way We Learn Languages',
        titleCn: 'AI 如何改写语言学习',
        kind: 'news',
        source: 'npr',
        origin: 'browse',
        cefr: 'B1',
        wordCount: 2140,
        coverage: 0.93,
        estMinutes: 12,
        percent: 42,
        minutesRead: 5,
        pickedWords: 18,
        url: 'https://example.com/news/ai-language',
        updatedAt: mcpNow,
      ),
      ShelfItem(
        id: 2,
        title: 'The Science of Sleep and Memory',
        titleCn: '睡眠与记忆的科学',
        kind: 'paper',
        source: 'arxiv',
        origin: 'browse',
        cefr: 'B2',
        wordCount: 1860,
        coverage: 0.96,
        estMinutes: 9,
        percent: 0,
        minutesRead: 0,
        pickedWords: 0,
        url: 'https://example.com/paper/sleep',
        updatedAt: mcpNow.subtract(const Duration(days: 1)),
      ),
      ShelfItem(
        id: 3,
        title: 'CET-4 真题 2024 年 6 月阅读（附答案解析）',
        titleCn: '四级真题 2024 · 阅读',
        kind: 'exam',
        source: 'import',
        origin: 'import',
        cefr: 'B1',
        wordCount: 3200,
        coverage: 0.9,
        estMinutes: 16,
        percent: 100,
        minutesRead: 16,
        pickedWords: 31,
        url: 'https://example.com/exam/cet4',
        finished: true,
        updatedAt: mcpNow.subtract(const Duration(days: 4)),
      ),
    ];
