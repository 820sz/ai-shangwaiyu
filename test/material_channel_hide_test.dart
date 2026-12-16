import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/material_hide_ledger.dart';
import 'package:readflow/services/material_taxonomy.dart';

import 'channel_hide_harness.dart';

/// v2.40「不感兴趣 / 恢复已隐藏」（按方向找）：
/// 卡片「更多」→ 不感兴趣 → 卡片消失 → 重进频道仍不出现 → 顶部「恢复已隐藏」后回来。
///
/// 守的是用户 12-13 的原话：「推荐的每天都是那几个，而且用户也没法删去或者点不感兴趣」。
/// v2.40 卡片去 slop：不再把「不感兴趣」平铺在卡下，而是收进「⋯」溢出菜单；
/// 隐藏账本/恢复入口仍沿用（快照存全池，隐藏只过滤展示 → 恢复能找回来）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await setUpChannelTestEnv();
  });

  tearDownAll(() async {
    await tearDownChannelTestEnv(tmp);
  });

  testWidgets('更多→不感兴趣：卡片立刻消失→重进不出现→恢复后回来', (tester) async {
    await seedChannel(tester);

    // 1. 进频道：两张卡都在
    await pumpChannel(tester, direction: MaterialDirection.topic);
    expect(find.text('Alpha climate report'), findsOneWidget);
    expect(find.text('Beta language study'), findsOneWidget);
    // 卡片上不再平铺「不感兴趣」文字（收进溢出菜单）
    expect(find.text('不感兴趣'), findsNothing);

    // 2. 点第一张卡的「更多」→ 底部 sheet → 不感兴趣
    await tester.tap(find.byTooltip('更多').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('不感兴趣'), findsOneWidget, reason: '溢出菜单里要有不感兴趣');
    await tester.tap(find.text('不感兴趣'));
    // 记账要写 Hive（真实 I/O）：给 runAsync 一段真实时间，setState 才会发生
    await settleChannel(tester, rounds: 3, ms: 250);

    // 3. 卡片立刻从当前列表消失（不用重进页面）
    expect(find.text('Alpha climate report'), findsNothing);
    expect(find.text('Beta language study'), findsOneWidget);
    expect(
      MaterialHideLedger.hiddenKeys(),
      contains(materialHideKey(url: 'https://example.com/alpha')),
      reason: '点一次要真的记进账本，否则重进页面它就回来了',
    );

    // 4. 重进频道（新的页面实例，读同一份快照）→ 隐藏的那张不再出现
    await pumpChannel(
      tester,
      direction: MaterialDirection.topic,
      key: const ValueKey('reenter'),
    );
    expect(find.text('Alpha climate report'), findsNothing);
    expect(find.text('Beta language study'), findsOneWidget);

    // 5. 点顶部「恢复已隐藏（1 条）」→ 重读快照后那张卡回来
    final restore = find.textContaining('恢复已隐藏');
    expect(restore, findsWidgets, reason: '隐藏过就该出现恢复入口');
    await tester.ensureVisible(restore.first);
    await tester.pump();
    await tester.tap(restore.first);
    // 恢复要"清账本 → 重读快照 → 重算列表",几步真实 I/O（读 Hive + 读库）
    await settleChannel(tester, rounds: 4, ms: 900);

    expect(MaterialHideLedger.hiddenKeys(), isEmpty, reason: '恢复要真的清账本');
    expect(find.text('Alpha climate report'), findsOneWidget);
    expect(find.text('Beta language study'), findsOneWidget);

    await finishChannel(tester);
  });
}
