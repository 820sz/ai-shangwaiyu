import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/feed_parser.dart';
import 'package:readflow/services/material_daily.dart';
import 'package:readflow/services/material_hide_ledger.dart';

import 'v239_material_home_harness.dart';

/// 行为：点「不感兴趣」→ 当前这篇立刻从首屏消失、账本写入（重进不再推）；出现
/// 「恢复已隐藏的材料（1 条）」→ 点它 → 账本清空、页面提示已恢复、被隐藏的那篇
/// 回到轮播里（不丢既有"可逆"能力）。
void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await setUpMaterialHomeEnv();
  });

  tearDown(() async {
    await tearDownMaterialHomeEnv(tmp);
  });

  testWidgets('不感兴趣 → 首屏换人 + 账本写入 + 恢复入口；恢复后回到轮播、账本清空', (tester) async {
    final List<MaterialHubDaily> cached = <MaterialHubDaily>[
      cachedDaily('Alpha daily story',
          url: 'https://example.com/a', publishedAt: DateTime(2026, 12, 16, 8, 0)),
      cachedDaily('Beta daily story',
          url: 'https://example.com/b', publishedAt: DateTime(2026, 12, 16, 7, 0)),
      cachedDaily('Gamma daily story',
          url: 'https://example.com/c', publishedAt: DateTime(2026, 12, 16, 6, 0)),
    ];
    String keyOf(MaterialHubDaily d) =>
        materialHideKey(url: d.url, materialId: d.materialId);
    final List<MaterialHubDaily> ordered = arrangeMaterialDailyCandidates<MaterialHubDaily>(
      cached,
      day: kHomeNow,
      hiddenKeys: const <String>{},
      lastTopKeys: const <String>{},
      keyOf: keyOf,
      take: 0,
    );
    final MaterialHubDaily top = ordered[0];
    final MaterialHubDaily second = ordered[1];

    // 新鲜缓存 → 进页面不联网；隐藏/恢复都不需要拉源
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
        fetchedAt: DateTime(2026, 12, 16, 9, 0),
        items: cached,
      );
    });

    await pumpMaterialHome(tester, feed: feed);
    final bool shown = await settleUntil(
      tester,
      () => find.text(top.title).hitTestable().evaluate().isNotEmpty,
    );
    expect(shown, isTrue, reason: '新鲜缓存应立即显示');
    await settleMaterialHome(tester, rounds: 2);

    // v2.40 轮播：邻卡也被 build；"可见"用 hitTestable（第二张只在右侧露边）
    expect(find.text(top.title).hitTestable(), findsWidgets);
    expect(find.text(second.title).hitTestable(), findsNothing);

    // ① 不感兴趣：首屏立刻换成第二篇 + 账本记下 + 恢复入口出现
    await tester.tap(find.byTooltip('不感兴趣').hitTestable());
    await tester.pump();
    final bool hidden = await settleUntil(
      tester,
      () =>
          find.text(second.title).hitTestable().evaluate().isNotEmpty &&
          find.text(top.title).evaluate().isEmpty &&
          find.textContaining('已记下').evaluate().isNotEmpty,
    );
    expect(hidden, isTrue, reason: '点不感兴趣后当前卡立刻消失、换成下一篇');

    expect(find.text(second.title).hitTestable(), findsWidgets);
    expect(find.textContaining('已记下'), findsOneWidget);
    final Set<String> hiddenAfterHide = await tester.runAsync<Set<String>>(
          () async => MaterialHideLedger.hiddenKeys(),
        ) ??
        <String>{};
    expect(hiddenAfterHide, contains(keyOf(top)));

    // 等"已记下"的 floating SnackBar 自己退场（默认 4 秒）：它浮在底部，
    // 不等它走开，接下来滚到底部点「恢复已隐藏」会点到 SnackBar 上。
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 300));

    // 恢复入口：滚到页面底部，能看到"恢复已隐藏的材料（1 条）"
    final Finder restore = find.textContaining('恢复已隐藏');
    await tester.scrollUntilVisible(
      restore,
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
    expect(restore, findsOneWidget);
    expect(tester.widget<Text>(restore).data, contains('1 条'));

    // ② 恢复已隐藏：账本清空 + 提示 + 入口消失
    await tester.tap(restore);
    await tester.pump();
    final bool restored = await settleUntil(
      tester,
      () =>
          find.textContaining('恢复已隐藏').evaluate().isEmpty &&
          find.textContaining('已恢复 1 篇材料的推荐').evaluate().isNotEmpty,
    );
    expect(restored, isTrue, reason: '恢复后入口消失并给"已恢复"提示');
    final Set<String> hiddenAfterRestore = await tester.runAsync<Set<String>>(
          () async => MaterialHideLedger.hiddenKeys(),
        ) ??
        <String>{};
    expect(hiddenAfterRestore, isEmpty);

    // 被隐藏的那篇回到轮播里：先把列表滚回顶部（箭头在今日精读标题行，必须可见才点得到），
    // 当前首屏仍是第二篇；当天按天轮换后的位置不固定，最多点两次「下一篇」应能翻到被恢复的那篇。
    await tester.drag(find.byType(ListView), const Offset(0, 1400));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(second.title).hitTestable(), findsWidgets);
    for (int i = 0; i < 3 && find.text(top.title).hitTestable().evaluate().isEmpty; i++) {
      await tester.tap(find.byTooltip('下一篇'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 320));
    }
    expect(find.text(top.title).hitTestable(), findsWidgets,
        reason: '恢复后隐藏条目应回到今日精读轮播');
    expect(feed.calls, 0, reason: '隐藏/恢复只用本地池，不联网');

    await finishMaterialHome(tester);
  });
}
