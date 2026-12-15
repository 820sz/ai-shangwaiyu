import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/feed_parser.dart';
import 'package:readflow/services/material_daily.dart';

import 'v239_material_home_harness.dart';

/// 行为：缓存新鲜时进页面不联网；用户**下拉刷新** → 触发真正的重新拉取（不是只重读
/// 本地快照）→ 新内容替换旧卡、"更新于"变成当前时间、给"已更新"可见反馈。
void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await setUpMaterialHomeEnv();
  });

  tearDown(() async {
    await tearDownMaterialHomeEnv(tmp);
  });

  testWidgets('下拉刷新：新鲜缓存先不动 → 下拉后强制拉公开源 → 换成新卡 + 更新于 10:00 + 已更新提示', (tester) async {
    final FakeDailyFeed feed = FakeDailyFeed(
      items: <String, List<FeedItem>>{
        'npr': <FeedItem>[
          feedItem('Pulled NPR story', 'https://www.npr.org/pulled',
              published: 'Wed, 16 Dec 2026 01:45:00 +0000'),
        ],
      },
    );
    await tester.runAsync(() async {
      await resetMaterialHomeLedgers();
      await seedDailyCache(
        fetchedAt: DateTime(2026, 12, 16, 9, 0), // 1 小时前：新鲜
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
    expect(shown, isTrue);
    await settleMaterialHome(tester, rounds: 3);

    // 进页面不联网，先看缓存
    expect(find.text('Cached NPR story'), findsWidgets);
    expect(feed.calls, 0);

    // 下拉刷新（RefreshIndicator）
    await tester.fling(find.byType(ListView), const Offset(0, 360), 1000);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    final bool refreshed = await settleUntil(
      tester,
      () =>
          feed.calls >= 5 &&
          find.text('Pulled NPR story').evaluate().isNotEmpty &&
          find.textContaining('已更新').evaluate().isNotEmpty,
    );
    expect(refreshed, isTrue, reason: '下拉后应强制重新拉取、换成新卡并给"已更新"反馈');

    expect(feed.calls, 5, reason: '下拉刷新要真的重新拉 5 个公开源');
    expect(find.text('Pulled NPR story'), findsWidgets);
    expect(find.text('Cached NPR story'), findsNothing);
    expect(find.textContaining('12 月 16 日 · 更新于 10:00'), findsOneWidget);

    await finishMaterialHome(tester);
  });
}
