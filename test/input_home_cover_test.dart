import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/material_cover_backfill.dart';

import 'input_home_harness.dart';

/// B4-2 · 输入首页「继续读」封面：有真实封面 / 没有封面两条基本行为。
///
/// 用户 12-13 / 12-14 两次反馈「继续读没有显示爬取的图片封面」，所以这里
/// 锁两件事：有 `cover_url` 就把图交给封面组件；没有就先显示排版封面、不许破图。
/// "抓不到要记下来"的那一半在 [MaterialCoverBackfill] 的单测里（带冷却期）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await setUpInputHomeTestEnv();
  });

  tearDownAll(() async {
    await tearDownInputHomeTestEnv(tmp);
  });

  testWidgets('材料有真实封面 → 继续读卡片把这张图交给封面组件', (tester) async {
    await tester.runAsync(() async {
      await resetInputHomeData();
      await seedReadingMaterial(
        title: 'Seeded NPR feature',
        coverUrl: 'https://cdn.example.com/seeded-cover.jpg',
      );
    });

    await pumpInputHome(tester);

    expect(find.text('继续读'), findsWidgets);
    final cover = continueCover(tester);
    expect(cover.imageUrl, 'https://cdn.example.com/seeded-cover.jpg');
    expect(tester.takeException(), isNull);

    await finishInputHome(tester);
  });

  testWidgets('材料没有封面 → 照常显示排版封面（不空白、不抛异常）', (tester) async {
    late int materialId;
    await tester.runAsync(() async {
      await resetInputHomeData();
      materialId = await seedReadingMaterial(
        title: 'Seed without cover',
        // 有原文地址、没有封面 = 老数据的典型样子
        url: 'https://example.com/seed-without-cover',
      );
    });

    await pumpInputHome(tester);

    expect(find.text('继续读'), findsWidgets);
    // 首帧：还没抓到图 → 封面组件的 imageUrl 为空 → 画的是程序化排版封面
    final cover = continueCover(tester);
    expect(cover.imageUrl, isNull);
    expect(tester.takeException(), isNull);

    // 后台补抓在测试环境里必然失败（flutter_test 把所有 HTTP 变成 400）——
    // 要求：不抛异常，并把这条记进失败表（冷却期内不再反复抓）
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 1500)),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(
      MaterialCoverBackfill.coverFetchFailed(materialId),
      isTrue,
      reason: '抓不到要记下来，否则每次进首页都会重新等一遍超时',
    );

    await finishInputHome(tester);
  });
}
