import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/database.dart';

import 'v239_material_home_harness.dart';

/// 行为：没有任何缓存 + 公开源全部不可达 → **书架未读完的材料兜底**（离线也能读）：
/// 今日精读卡换成书库条目，时间显示"最近活动/入库"（"3 天前入库"），并如实说明
/// "暂时没连上公开源 · 先看书架里的"（不空屏、不假装有公开源内容）。
void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await setUpMaterialHomeEnv();
  });

  tearDown(() async {
    await tearDownMaterialHomeEnv(tmp);
  });

  testWidgets('无缓存 + 公开源全挂：书架未读完条目上前兜底，显示"3 天前入库"与离线说明', (tester) async {
    final FakeDailyFeed feed = FakeDailyFeed(fail: true);
    await tester.runAsync(() async {
      await resetMaterialHomeLedgers();
      await DatabaseService.resetForTest();
      // 3 天前入库、还没开始读的一篇材料（没有阅读进度 → 时间取 created_at）
      final int id = await DatabaseService.upsertMaterial(<String, Object?>{
        'kind': 'news',
        'source': 'npr',
        'source_id': 'shelf-fallback-1',
        'title': 'Shelf fallback story',
        'url': 'https://example.com/shelf-story',
        'cefr': 'B2',
        'word_count': 800,
        'est_minutes': 4,
        'coverage': 0.95,
        'origin': 'feed',
        'created_at': DateTime(2026, 12, 13, 9, 0).toIso8601String(),
      });
      expect(id, greaterThan(0), reason: '测试数据要真的进书架');
    });

    await pumpMaterialHome(tester, feed: feed);
    await settleMaterialHome(tester, rounds: 8);

    expect(find.text('Shelf fallback story'), findsOneWidget);
    expect(find.text('3 天前入库'), findsOneWidget, reason: '书库条目显示最近活动/入库时间');
    expect(find.textContaining('暂时没连上公开源'), findsOneWidget);
    expect(find.textContaining('更新于'), findsNothing);
    expect(find.text('开始阅读'), findsOneWidget);
    expect(feed.calls, greaterThanOrEqualTo(5), reason: '公开源确实尝试过');

    await finishMaterialHome(tester);
  });
}
