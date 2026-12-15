import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/material_daily.dart';
import 'package:readflow/services/material_daily_cache.dart';

import 'v239_material_home_harness.dart';

/// 行为：缓存已过期（7 小时前）且**公开源全部不可达** → 保留旧精读卡 + 如实显示
/// "上次更新 · 03:00"（不假装成功、不清空、不编造新的"更新于"），缓存也不被抹掉。
void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await setUpMaterialHomeEnv();
  });

  tearDown(() async {
    await tearDownMaterialHomeEnv(tmp);
  });

  testWidgets('拉取失败：保留旧缓存卡片 + "上次更新 · 03:00"，不出现"更新于"，缓存不丢', (tester) async {
    final FakeDailyFeed feed = FakeDailyFeed(fail: true);
    await tester.runAsync(() async {
      await resetMaterialHomeLedgers();
      await seedDailyCache(
        fetchedAt: DateTime(2026, 12, 16, 3, 0),
        items: <MaterialHubDaily>[
          cachedDaily('Old cached story',
              url: 'https://example.com/old',
              publishedAt: DateTime(2026, 12, 16, 2, 0)),
        ],
      );
    });

    await pumpMaterialHome(tester, feed: feed);
    final bool settled = await settleUntil(
      tester,
      () =>
          feed.calls >= 5 &&
          find.textContaining('上次更新 · 03:00').evaluate().isNotEmpty &&
          find.textContaining('正在更新').evaluate().isEmpty,
    );
    expect(settled, isTrue, reason: '拉取失败后应停在"上次更新 · 03:00"（不再转圈）');

    // 旧内容还在、时间如实说"上次更新"，没有假装更新成功
    expect(find.text('Old cached story'), findsWidgets);
    expect(find.textContaining('上次更新 · 03:00'), findsOneWidget);
    expect(find.textContaining('正在更新'), findsNothing);
    expect(find.textContaining('更新于'), findsNothing);
    expect(feed.calls, greaterThanOrEqualTo(5), reason: '确实尝试过 5 个公开源');

    // 缓存保留：下次再进来还能先显示这份旧卡（不会被"失败"清空）
    final MaterialDailyCache? cache = await tester.runAsync<MaterialDailyCache?>(
      () async => MaterialDailyStore.read(now: kHomeNow),
    );
    expect(cache, isNotNull);
    expect(cache!.items.map((d) => d.title), <String>['Old cached story']);

    await finishMaterialHome(tester);
  });
}
