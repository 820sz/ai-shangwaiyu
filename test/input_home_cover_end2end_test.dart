import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/material_cover_backfill.dart';

import 'input_home_harness.dart';

/// v2.38 · 「继续读」封面补抓的**端到端验收**（brief 原文的验收条件）：
///
/// 给一篇 `cover_url` 为空、但页面里含 og:image 的假材料 → 进首页 →
/// 断言最终 `MaterialCover.imageUrl` 非空、且失败表里没有它。
///
/// 真实抓取依赖网络，所以封面抓取实现由 `InputHomeScreen.debugCoverFetcher`
/// 注入；注入后走的仍是生产同一条 `_backfillCovers` → `ensureCover` → 写库路径。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await setUpInputHomeTestEnv();
  });

  tearDownAll(() async {
    await tearDownInputHomeTestEnv(tmp);
  });

  testWidgets('老材料 cover_url 为空、页面有 og:image → 进首页后封面被原地换成那张图', (tester) async {
    late int materialId;
    await tester.runAsync(() async {
      await resetInputHomeData();
      materialId = await seedReadingMaterial(
        title: 'Old material without cover',
        // 老数据的典型样子：有原文地址、cover_url 为空
        url: 'https://example.com/old-article',
      );
    });

    // 注入"这个页面里 og:image 是这张"的假抓取
    var fetched = 0;
    final fetcher = (String url) async {
      fetched++;
      expect(url, 'https://example.com/old-article');
      return const CoverFetchResult.found('https://cdn.example.com/og-image.jpg');
    };

    await pumpInputHome(tester, coverFetcher: fetcher);

    // 1. 真的去抓了（不是"有 cover_url 才显示"那种等用户的空转）
    expect(fetched, greaterThanOrEqualTo(1));
    // 2. 用户看到的封面 = 抓到的那张真图（原地换了，不用重进页面）
    expect(find.text('继续读'), findsWidgets);
    final cover = continueCover(tester);
    expect(cover.imageUrl, 'https://cdn.example.com/og-image.jpg');
    expect(tester.takeException(), isNull);
    // 3. 抓到了就不该留在失败表里（v2.37 的"永久拉黑"是这次的核心 bug）
    expect(
      MaterialCoverBackfill.failureOf(materialId),
      isNull,
      reason: '成功抓到封面不能还被记成失败',
    );

    await finishInputHome(tester);
  });
}
