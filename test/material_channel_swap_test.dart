import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/feed_parser.dart';
import 'package:readflow/services/material_direction_catalog.dart';
import 'package:readflow/services/material_taxonomy.dart';

import 'channel_hide_harness.dart';

/// v2.40「换一批 = 池内下一批（不联网）」与「刷新 = 重新拉公开源（免费）」。
///
/// 旧 v2.39 的「换一批」会再调官方搜索重新花钱；按方向找改为读公开源后：
/// - 换一批：池内翻到下一批 10 条（替换当前批，不发任何请求）；池完提示刷新；
/// - 刷新（右上图标/下拉）：重新拉 feed，替换整个池（新文章进、旧池作废）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await setUpChannelTestEnv();
  });

  tearDownAll(() async {
    await tearDownChannelTestEnv(tmp);
  });

  testWidgets('换一批=池内下一批不联网；刷新=真拉公开源换一批新文章', (tester) async {
    // 12 条池（第 1 批 10 + 第 2 批 2）
    await seedChannel(
      tester,
      items: <Map<String, Object?>>[
        for (var i = 1; i <= 12; i++)
          channelCard(
            'Test material ${i.toString().padLeft(2, '0')}',
            'https://example.com/item/$i',
            sourceLabel: 'NPR',
            kind: 'news',
          ),
      ],
    );

    final calls = <String>[];
    final pool = fakeDirectionPool(
      feeds: <String, List<FeedItem>>{
        'npr_science': <FeedItem>[
          FeedItem(
            title: 'Fresh black hole discovery stuns astronomers',
            link:
                'https://www.npr.org/2026/12/16/nx-s1-9999999/fresh-black-hole-discovery-stuns-astronomers',
            published: DateTime.now()
                .subtract(const Duration(hours: 2))
                .toIso8601String(),
          ),
        ],
      },
      calls: calls,
    );
    const freshTitle = 'Fresh black hole discovery stuns astronomers';
    final translation = fakeTitleTranslation(
      dict: const <String, String>{freshTitle: '新鲜黑洞发现令天文学家震惊'},
    );

    await pumpChannel(
      tester,
      direction: MaterialDirection.topic,
      pool: pool,
      translation: translation,
    );
    await settleChannel(tester, rounds: 2, ms: 150);

    // 1. 换一批：池内下一批（替换当前批），**不联网**
    expect(find.text('Test material 01'), findsOneWidget);
    expect(find.textContaining('第 1/2 批'), findsOneWidget);
    await tester.tap(find.text('换一批'));
    await tester.pumpAndSettle();
    expect(find.text('Test material 11'), findsOneWidget);
    expect(find.text('Test material 01'), findsNothing);
    expect(find.textContaining('第 2/2 批'), findsOneWidget);
    expect(calls, isEmpty, reason: '换一批只翻池内下一页，不发任何请求');

    // 2. 刷新（右上）：重新拉公开源 feed → 新文章替换旧池
    await tester.tap(find.byTooltip('刷新公开源（重新拉 feed）').first);
    await settleChannel(tester, rounds: 3, ms: 250);
    expect(
      calls.toSet(),
      resolveDirectionSelection(direction: MaterialDirection.topic)
          .feedSources
          .map((s) => s.id)
          .toSet(),
      reason: '刷新 = 每个公开源各拉一次',
    );
    expect(find.text('Test material 11'), findsNothing);
    expect(find.text('Test material 01'), findsNothing);
    expect(find.text('新鲜黑洞发现令天文学家震惊'), findsOneWidget);
    expect(find.text(freshTitle), findsOneWidget, reason: '中文主标题 + 英文副题');
    expect(find.text('NPR'), findsWidgets);
    expect(find.textContaining('第 1/1 批'), findsNothing, reason: '只有 1 批不显示批次后缀');
    expect(find.textContaining('共 1 篇'), findsOneWidget);

    await finishChannel(tester);
  });
}
