import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/material_discovery.dart';
import 'package:readflow/services/material_taxonomy.dart';

import 'channel_hide_harness.dart';

/// v2.40 真题子分类（按形式 · 四级真题）：仍走官方搜索（`debugSwapDiscover` 替身），
/// 但只接受**真题文章页**：栏目页/非真题文章被丢；来源名洗成人话（不出现 DeepSeek）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await setUpChannelTestEnv();
  });

  tearDownAll(() async {
    await tearDownChannelTestEnv(tmp);
  });

  testWidgets('四级真题：官方搜索替身只留真题文章页；栏目页/普通文章被丢', (tester) async {
    final calls = <Set<String>>[];
    final swap = (Set<String> exclude) async {
      calls.add(Set<String>.from(exclude));
      return <DiscoveredCandidate>[
        const DiscoveredCandidate(
          title: 'CET-4 真题 2024 年 6 月阅读（附答案解析）',
          url: 'https://example.com/cet4/2024-06-reading',
          sourceLabel: 'DeepSeek 搜索 · 教育考试',
          kind: 'exam',
          snippet: '大学英语四级真题阅读部分，含答案解析与高频词。',
        ),
        const DiscoveredCandidate(
          title: '2023年12月大学英语四级真题听力原文',
          url: 'https://example.com/exam/cet4-2023-listening',
          sourceLabel: 'DeepSeek 搜索 · 教育考试',
          kind: 'exam',
          snippet: '四级真题听力原文与答案。',
        ),
        // 栏目页：必须被拒（旧"按方向找"把它当文章推出来的根因）
        const DiscoveredCandidate(
          title: '四六级真题_考试频道_教育网',
          url: 'https://exam.example.com/cet4/',
          sourceLabel: 'DeepSeek 搜索',
          kind: 'article',
          snippet: '四六级真题栏目。',
        ),
        // 普通文章：没有真题信号 → 拒
        const DiscoveredCandidate(
          title: 'Climate change and coastal cities',
          url: 'https://example.com/news/2026/climate-cities',
          sourceLabel: 'DeepSeek 搜索',
          kind: 'article',
          snippet: '海平面上升正在改变沿海城市。',
        ),
      ];
    };

    await pumpChannel(
      tester,
      direction: MaterialDirection.form,
      initialSubtopic: 'cet4',
      pool: fakeDirectionPool(),
      swap: swap,
    );
    await settleChannel(tester, rounds: 3, ms: 250);

    expect(calls, hasLength(1), reason: '四级真题子分类会发起一次官方真题搜索');
    expect(calls.single, isEmpty, reason: '首次搜索没有要排除的 URL');
    // 只留两条真题文章页
    expect(find.text('CET-4 真题 2024 年 6 月阅读（附答案解析）'), findsOneWidget);
    expect(find.text('2023年12月大学英语四级真题听力原文'), findsOneWidget);
    expect(find.textContaining('共 2 篇'), findsOneWidget);
    expect(find.textContaining('教育考试'), findsWidgets);
    // 栏目页/普通文章不出现
    expect(find.textContaining('四六级真题_考试频道'), findsNothing);
    expect(find.textContaining('Climate change and coastal cities'), findsNothing);
    // 不出现内部搜索标签
    expect(find.textContaining('DeepSeek'), findsNothing);
    // 头部副标题/来源行：说明是真题搜索、只收真题文章页（同一句只出现一次）
    expect(find.textContaining('只收真题文章页'), findsOneWidget);
    expect(find.textContaining('非真题/栏目页直接丢弃'), findsOneWidget);

    await finishChannel(tester);
  });
}
