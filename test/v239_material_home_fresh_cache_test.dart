import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/feed_parser.dart';
import 'package:readflow/services/material_daily.dart';

import 'v239_material_home_harness.dart';

/// 行为：当日缓存**新鲜**（1 小时前，未过 6h TTL）→ 进页面直接显示缓存内容与
/// "更新于 HH:mm"，**不联网**（公开源一次都不调）。
///
/// 为什么这条很重要：每次进材料中心都联网既慢又浪费；缓存新鲜时"不开新请求"是
/// TTL 的意义。用户要的"会更新"由过期/跨天/下拉刷新保证。
void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await setUpMaterialHomeEnv();
  });

  tearDown(() async {
    await tearDownMaterialHomeEnv(tmp);
  });

  testWidgets('新鲜缓存（1 小时前）：直接显示缓存与更新于 09:00，公开源调用次数 = 0', (tester) async {
    final FakeDailyFeed feed = FakeDailyFeed(
      items: <String, List<FeedItem>>{
        'npr': <FeedItem>[
          feedItem('Should not be fetched', 'https://www.npr.org/unused',
              published: 'Wed, 16 Dec 2026 01:30:00 +0000'),
        ],
      },
    );
    await tester.runAsync(() async {
      await resetMaterialHomeLedgers();
      await seedDailyCache(
        fetchedAt: DateTime(2026, 12, 16, 9, 0), // 1 小时前（< 6h TTL）
        items: <MaterialHubDaily>[
          cachedDaily('Cached NPR story',
              url: 'https://example.com/cached',
              publishedAt: DateTime(2026, 12, 16, 8, 0)),
        ],
      );
    });

    await pumpMaterialHome(tester, feed: feed);
    final bool shown = await settleUntil(
      tester,
      () => find.text('Cached NPR story').evaluate().isNotEmpty,
    );
    expect(shown, isTrue, reason: '新鲜缓存应立即显示');
    // 多等几轮：确认没有任何后台拉取
    await settleMaterialHome(tester, rounds: 3);

    expect(find.text('Cached NPR story'), findsWidgets);
    expect(find.text('今天发布'), findsOneWidget, reason: '发布时间来自缓存，没丢');
    expect(find.textContaining('12 月 16 日 · 更新于 09:00'), findsOneWidget);
    expect(find.textContaining('正在更新'), findsNothing);
    expect(find.textContaining('上次更新'), findsNothing);
    expect(feed.calls, 0, reason: '同日 6h 内不联网');

    await finishMaterialHome(tester);
  });
}
