import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/material_taxonomy.dart';

import 'channel_hide_harness.dart';

/// v2.41 读侧复检（schema=2 快照里混入坏条目）：即使快照被手改/来源不明，
/// 栏目页/站点简介/`DeepSeek 搜索` 来源/首页栏目 URL 一律不显示；好条目照常显示
/// （中文主标题+英文副题）；快照新鲜且有效 → 不自动联网。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await setUpChannelTestEnv();
  });

  tearDownAll(() async {
    await tearDownChannelTestEnv(tmp);
  });

  testWidgets('schema=2 快照：坏条目被过滤、好条目保留、不联网', (tester) async {
    await seedChannel(
      tester,
      items: <Map<String, Object?>>[
        channelCard(
          'Why deep reading still matters',
          'https://example.com/news/why-deep-reading-still-matters',
          sourceLabel: 'NPR',
          titleCn: '深度阅读为何仍然值得',
        ),
        channelCard(
          'Nature News & Comment',
          'https://www.nature.com/news/comment',
          sourceLabel: 'NPR',
          titleCn: '《自然》新闻与评论',
        ),
        channelCard(
          'Latest science news, discoveries and analysis',
          'https://www.nature.com/news/science',
          sourceLabel: 'NPR',
        ),
        channelCard(
          'A real looking title about science',
          'https://www.npr.org/sections/science/',
          sourceLabel: 'NPR',
        ),
        channelCard(
          'Another real-looking headline about learning',
          'https://example.com/news/another-real-headline-about-learning',
          sourceLabel: 'DeepSeek 搜索 · 教育',
        ),
        channelCard(
          'A real report about sleep and memory',
          'https://www.sciencedaily.com/releases/2026/12/261214203434.htm',
          sourceLabel: 'ScienceDaily',
          titleCn: '一份关于睡眠与记忆的真实报道',
        ),
      ],
    );

    final calls = <String>[];
    await pumpChannel(
      tester,
      direction: MaterialDirection.topic,
      pool: fakeDirectionPool(calls: calls),
      translation: fakeTitleTranslation(),
    );
    await settleChannel(tester, rounds: 3, ms: 250);

    expect(find.text('深度阅读为何仍然值得'), findsOneWidget);
    expect(find.text('Why deep reading still matters'), findsOneWidget);
    expect(find.text('一份关于睡眠与记忆的真实报道'), findsOneWidget);
    expect(find.text('A real report about sleep and memory'), findsOneWidget);
    expect(find.textContaining('共 2 篇'), findsOneWidget);
    for (final bad in <String>[
      '《自然》新闻与评论',
      'Nature News & Comment',
      'Latest science news',
      'A real looking title about science',
      'Another real-looking headline about learning',
      'DeepSeek',
    ]) {
      expect(find.textContaining(bad), findsNothing, reason: '坏条目「$bad」不该显示');
    }
    expect(calls, isEmpty, reason: '快照新鲜且有效 → 不联网');

    await finishChannel(tester);
  });
}
