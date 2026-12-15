import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/feed_parser.dart';
import 'package:readflow/services/material_daily.dart';
import 'package:readflow/services/material_daily_cache.dart';
import 'package:readflow/services/material_daily_pool.dart';

import 'v239_material_home_harness.dart';

/// 行为：当日缓存已过 TTL（7 小时前）→ 进页面**先显示旧精读卡**（"上次更新 · 03:00" +
/// 正在更新），后台真拉公开源成功 → 换成新卡 + "更新于 10:00"，缓存同步更新。
///
/// 对应用户原话：「每日精读不更新、没有发布时间 → 接上发布时间、刷新/TTL、能真的更新」。
void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await setUpMaterialHomeEnv();
  });

  tearDown(() async {
    await tearDownMaterialHomeEnv(tmp);
  });

  testWidgets('过 TTL 的当日缓存：先显示旧卡 + 上次更新，拉到新内容后换成新卡 + 更新于', (tester) async {
    final FakeDailyFeed feed = FakeDailyFeed(
      items: <String, List<FeedItem>>{
        'npr': <FeedItem>[
          feedItem('Fresh NPR story', 'https://www.npr.org/fresh',
              published: 'Wed, 16 Dec 2026 01:30:00 +0000'),
        ],
      },
    )..gate = Completer<void>();
    await tester.runAsync(() async {
      await resetMaterialHomeLedgers();
      await seedDailyCache(
        fetchedAt: DateTime(2026, 12, 16, 3, 0), // 7 小时前（> 6h TTL）
        items: <MaterialHubDaily>[
          cachedDaily('Old cached story',
              url: 'https://example.com/old',
              publishedAt: DateTime(2026, 12, 16, 2, 0)),
        ],
      );
    });

    await pumpMaterialHome(tester, feed: feed);
    // 等缓存先上屏 + 后台拉取发出（闸门未放行 → 停在"正在更新"）
    final bool shown = await settleUntil(
      tester,
      () =>
          find.text('Old cached story').evaluate().isNotEmpty &&
          find.textContaining('上次更新 · 03:00').evaluate().isNotEmpty &&
          feed.calls >= 5,
    );
    expect(shown, isTrue, reason: '旧缓存应先显示，同时后台拉取已发出');
    expect(find.text('Old cached story'), findsWidgets);
    expect(find.textContaining('上次更新 · 03:00'), findsOneWidget);
    expect(find.textContaining('正在更新中'), findsOneWidget);
    // 5 个公开源并发拉取（每源 limit 4）
    expect(feed.calls, 5);
    expect(feed.requested.toSet(), kMaterialDailySourceIds.toSet());
    expect(feed.limits.every((l) => l == kMaterialDailyPerSourceLimit), isTrue);

    // 放行：真拉成功 → 新内容替换旧内容，时间变成"更新于 10:00"
    feed.gate!.complete();
    final bool updated = await settleUntil(
      tester,
      () =>
          find.text('Fresh NPR story').evaluate().isNotEmpty &&
          find.textContaining('更新于 10:00').evaluate().isNotEmpty,
    );
    expect(updated, isTrue, reason: '拉取成功后应换成新卡并显示更新于 10:00');

    expect(find.text('Fresh NPR story'), findsWidgets);
    expect(find.text('Old cached story'), findsNothing);
    expect(find.textContaining('12 月 16 日 · 更新于 10:00'), findsOneWidget);
    expect(find.textContaining('上次更新'), findsNothing);
    // 发布时间从 RSS 的 RFC 822 解析出来：01:30Z → 本地 09:30 → 今天发布
    expect(find.text('今天发布'), findsOneWidget);

    // 缓存已写回：下次同日 6h 内进来直接显示新内容（day=抓取当天）
    final MaterialDailyCache? cache = await tester.runAsync<MaterialDailyCache?>(
      () async => MaterialDailyStore.read(now: kHomeNow),
    );
    expect(cache, isNotNull);
    expect(cache!.day, '20261216');
    expect(cache.fetchedAt, DateTime(2026, 12, 16, 10, 0));
    expect(cache.items.map((d) => d.title), <String>['Fresh NPR story']);
    expect(cache.items.single.sourceId, 'npr');
    expect(cache.items.single.publishedAt, isNotNull);

    await finishMaterialHome(tester);
  });
}
