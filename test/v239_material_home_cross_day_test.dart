import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/feed_parser.dart';
import 'package:readflow/services/material_daily.dart';

import 'v239_material_home_harness.dart';

/// 行为：**跨天缓存**（昨天的今日精读）→ 哪怕只过了一夜，进页面也先显示昨天的旧卡
/// （如实标"上次更新 · 12-15 22:00" + 正在更新），后台真拉 → 换成今天的新卡 +
/// "更新于 10:00"，缓存 day 变成今天。`materialDailyCacheIsStale` 的跨天分支在这里落地。
void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await setUpMaterialHomeEnv();
  });

  tearDown(() async {
    await tearDownMaterialHomeEnv(tmp);
  });

  testWidgets('跨天缓存：先显示昨天的卡，后台拉完后换成今天的卡 + 更新于 10:00', (tester) async {
    final FakeDailyFeed feed = FakeDailyFeed(
      items: <String, List<FeedItem>>{
        'npr': <FeedItem>[
          feedItem('Today NPR story', 'https://www.npr.org/today',
              published: 'Wed, 16 Dec 2026 01:00:00 +0000'),
        ],
      },
    )..gate = Completer<void>();
    await tester.runAsync(() async {
      await resetMaterialHomeLedgers();
      await seedDailyCache(
        fetchedAt: DateTime(2026, 12, 15, 22, 0), // 昨天 22:00 → 跨天
        items: <MaterialHubDaily>[
          cachedDaily('Yesterday NPR story',
              url: 'https://example.com/yesterday',
              publishedAt: DateTime(2026, 12, 15, 20, 0)),
        ],
      );
    });

    await pumpMaterialHome(tester, feed: feed);
    final bool shown = await settleUntil(
      tester,
      () =>
          find.text('Yesterday NPR story').evaluate().isNotEmpty &&
          feed.calls >= 5,
    );
    expect(shown, isTrue, reason: '跨天旧卡应先显示，同时后台拉取已发出');
    expect(find.text('Yesterday NPR story'), findsWidgets);
    expect(find.textContaining('上次更新 · 12-15 22:00'), findsOneWidget);
    expect(find.textContaining('正在更新中'), findsOneWidget);
    expect(feed.calls, 5, reason: '跨天必须后台真的重新拉');

    feed.gate!.complete();
    final bool updated = await settleUntil(
      tester,
      () =>
          find.text('Today NPR story').evaluate().isNotEmpty &&
          find.textContaining('更新于 10:00').evaluate().isNotEmpty,
    );
    expect(updated, isTrue, reason: '拉取成功后应换成今天的卡 + 更新于 10:00');

    expect(find.text('Today NPR story'), findsWidgets);
    expect(find.text('Yesterday NPR story'), findsNothing);
    expect(find.textContaining('12 月 16 日 · 更新于 10:00'), findsOneWidget);
    expect(find.textContaining('上次更新'), findsNothing);
    expect(find.text('今天发布'), findsOneWidget);

    await finishMaterialHome(tester);
  });
}
