import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/feed_parser.dart';
import 'package:readflow/services/material_daily.dart';
import 'package:readflow/services/material_hide_ledger.dart';

import 'v239_material_home_harness.dart';

/// 行为：「换一篇」先在候选池里真的轮换（首屏换成另一篇，不联网）；池里没有没看过的
/// 条目时触发**强制拉取**；拉回来还是同一批 → 首屏仍换一张 + 如实提示
/// "今天公开源还没出新文章"（不能点了没反应，也不能假装换到了新内容）。
///
/// v2.40 起首页是真 PageView 轮播：邻卡也会被 build，所以"当前这张可见"一律用
/// `.hitTestable()` 断言（既不在视口中心、也没被别的卡挡住的才算当前页）。
void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await setUpMaterialHomeEnv();
  });

  tearDown(() async {
    await tearDownMaterialHomeEnv(tmp);
  });

  testWidgets('换一篇：池内轮换 → 轮完触发强制拉取 → 同一批时如实提示且首屏换人', (tester) async {
    final List<MaterialHubDaily> cached = <MaterialHubDaily>[
      cachedDaily('Alpha daily story',
          url: 'https://example.com/a', publishedAt: DateTime(2026, 12, 16, 8, 0)),
      cachedDaily('Beta daily story',
          url: 'https://example.com/b', publishedAt: DateTime(2026, 12, 16, 7, 0)),
    ];
    String keyOf(MaterialHubDaily d) =>
        materialHideKey(url: d.url, materialId: d.materialId);
    // 同一天同一池的顺序是稳定的（按天洗牌）：先把"当天首屏/第二张"算出来
    final List<MaterialHubDaily> ordered = arrangeMaterialDailyCandidates<MaterialHubDaily>(
      cached,
      day: kHomeNow,
      hiddenKeys: const <String>{},
      lastTopKeys: const <String>{},
      keyOf: keyOf,
      take: 0,
    );
    final String first = ordered[0].title;
    final String second = ordered[1].title;

    // 公开源返回"同一批"（url/title/发布时间一致 → 同一批、同一天排序不变）
    final FakeDailyFeed feed = FakeDailyFeed(
      items: <String, List<FeedItem>>{
        'npr': <FeedItem>[
          feedItem('Alpha daily story', 'https://example.com/a',
              published: 'Wed, 16 Dec 2026 00:00:00 +0000'),
          feedItem('Beta daily story', 'https://example.com/b',
              published: 'Tue, 15 Dec 2026 23:00:00 +0000'),
        ],
      },
    );
    await tester.runAsync(() async {
      await resetMaterialHomeLedgers();
      await seedDailyCache(
        fetchedAt: DateTime(2026, 12, 16, 9, 0),
        items: cached,
      );
    });

    await pumpMaterialHome(tester, feed: feed);
    final bool shown = await settleUntil(
      tester,
      () => find.text(first).hitTestable().evaluate().isNotEmpty,
    );
    expect(shown, isTrue, reason: '新鲜缓存应立即显示');
    await settleMaterialHome(tester, rounds: 2);

    // "Beta daily story"(15 字) 在程序化封面上也完整显示 → hitTestable 可能 2 个，用非空/空断言
    expect(find.text(first).hitTestable(), findsWidgets);
    expect(find.text(second).hitTestable(), findsNothing);
    expect(feed.calls, 0, reason: '新鲜缓存进页面不联网');

    // ① 池里还有没当过头条的 → 换一篇（不联网，轮播首项换人）
    await tester.tap(find.text('换一篇').hitTestable());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));
    final bool swapped = await settleUntil(
      tester,
      () =>
          find.text(second).hitTestable().evaluate().isNotEmpty &&
          find.text(first).hitTestable().evaluate().isEmpty,
    );
    expect(swapped, isTrue, reason: '池里还有没看过的条目时，换一篇应在池内轮换');
    expect(find.text(second).hitTestable(), findsWidgets);
    expect(find.text(first).hitTestable(), findsNothing);
    expect(feed.calls, 0, reason: '池内轮换不联网');

    // ② 池里没有没看过的 → 强制拉取；同一批 → 首屏换回另一张 + 如实提示
    await tester.tap(find.text('换一篇').hitTestable());
    await tester.pump();
    final bool cycled = await settleUntil(
      tester,
      () =>
          feed.calls >= 5 &&
          find.text(first).hitTestable().evaluate().isNotEmpty &&
          find.textContaining('今天公开源还没出新文章').evaluate().isNotEmpty,
    );
    expect(cycled, isTrue, reason: '池里轮完后必须真的去拉新内容，并如实提示同一批');
    expect(feed.calls, 5);
    expect(find.text(first).hitTestable(), findsWidgets);
    expect(find.text(second).hitTestable(), findsNothing);

    await finishMaterialHome(tester);
  });
}
