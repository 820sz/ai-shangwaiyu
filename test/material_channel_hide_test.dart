import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/material_hide_ledger.dart';

import 'channel_hide_harness.dart';

/// B4-1 · 用户点「不感兴趣」→ 卡片消失 → 重进频道仍不出现 → 「恢复已隐藏」后回来。
///
/// 按用户操作顺序写，不数代码字符串。守的是用户 12-13 的原话：
/// 「推荐的每天都是那几个，而且用户也没法删去或者点不感兴趣」。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await setUpChannelTestEnv();
  });

  tearDownAll(() async {
    await tearDownChannelTestEnv(tmp);
  });

  testWidgets('点「不感兴趣」→ 卡片消失 → 重进频道仍不出现 → 恢复后回来', (tester) async {
    // 1. 预置上次的发现结果（快照 = 用户上次看到的这一批）
    await seedChannel(tester);

    // 2. 进频道:两张卡都在
    await pumpChannel(tester);
    expect(find.text('Alpha climate report'), findsOneWidget);
    expect(find.text('Beta language study'), findsOneWidget);

    // 3. 戳第一张卡的「不感兴趣」（记账 + 立即从列表移除）
    final hideButtons = find.text('不感兴趣');
    expect(hideButtons, findsWidgets);
    await tester.ensureVisible(hideButtons.first);
    await tester.pump();
    await tester.tap(hideButtons.first);
    // 记账要写 Hive（真实 I/O）：给 runAsync 一段真实时间，setState 才会发生
    await settleChannel(tester);

    // 4. 卡片立刻从当前列表消失（不用重进页面）
    expect(find.text('Alpha climate report'), findsNothing);
    expect(find.text('Beta language study'), findsOneWidget);
    expect(
      MaterialHideLedger.hiddenKeys(),
      contains(materialHideKey(url: 'https://example.com/alpha')),
      reason: '点一次要真的记进账本，否则重进页面它就回来了',
    );

    // 5. 重进频道（新的页面实例，读同一份快照）→ 隐藏的那张不再出现
    await pumpChannel(tester, key: const ValueKey('reenter'));
    expect(find.text('Alpha climate report'), findsNothing);
    expect(find.text('Beta language study'), findsOneWidget);

    // 6. 点顶部「恢复已隐藏（1 条）」→ 重读快照后那张卡回来
    final restore = find.textContaining('恢复已隐藏');
    expect(restore, findsWidgets, reason: '隐藏过就该出现恢复入口');
    await tester.ensureVisible(restore.first);
    await tester.pump();
    await tester.tap(restore.first);
    // 恢复要"清账本 → 重读快照 → 重算分组",几步真实 I/O(读 Hive + 读库),
    // 给足真实时间再断言(短了会看不到重排结果)
    await settleChannel(tester, ms: 2500);

    expect(MaterialHideLedger.hiddenKeys(), isEmpty, reason: '恢复要真的清账本');
    expect(find.text('Alpha climate report'), findsOneWidget);
    expect(find.text('Beta language study'), findsOneWidget);

    await finishChannel(tester);
  });
}
