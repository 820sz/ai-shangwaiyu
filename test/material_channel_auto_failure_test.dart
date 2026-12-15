import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/material_discovery.dart';

import 'channel_hide_harness.dart';

/// v2.39：过期快照自动更新**失败**时的诚实口径 ——
/// 保留旧结果、状态行写"更新失败，先看上次结果"、不弹错误卡挡住内容、
/// 不无限重试（每次进页面最多自动尝试 1 次）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await setUpChannelTestEnv();
  });

  tearDownAll(() async {
    await tearDownChannelTestEnv(tmp);
  });

  testWidgets('自动更新失败：旧结果保留 + 更新失败提示 + 只尝试一次', (tester) async {
    final DateTime now = DateTime.now();
    await seedChannel(
      tester,
      items: <Map<String, Object?>>[
        channelCard(
          'Alpha climate report',
          'https://example.com/alpha',
          date: now.subtract(const Duration(days: 2)).toIso8601String(),
        ),
        channelCard('Beta language study', 'https://example.com/beta'),
      ],
      updatedAt: now.subtract(const Duration(hours: 15)),
    );

    var calls = 0;
    Future<List<DiscoveredCandidate>> failingRunner(Set<String> exclude) async {
      calls++;
      throw StateError('网络断了');
    }

    await pumpChannel(tester, swap: failingRunner);
    await settleChannel(tester, ms: 500);

    // 旧结果原样保留（不清空、不显示"空态"）
    expect(find.text('Alpha climate report'), findsOneWidget);
    expect(find.text('Beta language study'), findsOneWidget);
    expect(find.text('2 天前'), findsOneWidget);
    // 状态行如实说更新失败 + 先看上次结果；不再显示"正在更新"
    expect(find.textContaining('更新失败'), findsOneWidget);
    expect(find.textContaining('先看上次结果'), findsOneWidget);
    expect(find.textContaining('正在更新'), findsNothing);
    // 不因为后台更新失败就弹错误卡挡住内容
    expect(find.textContaining('这次检索没成功'), findsNothing);

    // 不无限重试：多等一会儿，runner 仍只调用 1 次
    await settleChannel(tester, ms: 900);
    expect(calls, 1, reason: '自动更新失败也不循环重试');

    await finishChannel(tester);
  });
}
