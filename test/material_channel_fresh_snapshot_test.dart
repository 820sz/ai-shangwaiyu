import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/material_discovery.dart';

import 'channel_hide_harness.dart';

/// v2.39：新鲜快照（< 12h）进频道**不自动联网**；重进频道仍读快照，
/// 且发布时间跨快照保留（卡片上仍显示"3 天前"）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await setUpChannelTestEnv();
  });

  tearDownAll(() async {
    await tearDownChannelTestEnv(tmp);
  });

  testWidgets('新鲜快照：不自动重跑；重进频道日期还在', (tester) async {
    final DateTime now = DateTime.now();
    final DateTime published = now.subtract(const Duration(days: 3));
    await seedChannel(
      tester,
      items: <Map<String, Object?>>[
        channelCard(
          'Alpha climate report',
          'https://example.com/alpha',
          date: published.toIso8601String(),
        ),
        channelCard('Beta language study', 'https://example.com/beta'),
      ],
    );

    var calls = 0;
    Future<List<DiscoveredCandidate>> runner(Set<String> exclude) async {
      calls++;
      return const <DiscoveredCandidate>[];
    }

    await pumpChannel(tester, swap: runner);

    // 1. 新鲜快照：直接显示旧结果，不出现"已过期/正在更新"
    expect(find.text('Alpha climate report'), findsOneWidget);
    expect(find.text('Beta language study'), findsOneWidget);
    expect(find.textContaining('上次结果 ·'), findsOneWidget);
    expect(find.textContaining('正在更新'), findsNothing);
    expect(find.textContaining('已过期'), findsNothing);
    // 发布时间从快照还原后仍按统一口径显示
    expect(find.text('3 天前'), findsOneWidget);
    expect(calls, 0, reason: '12h 内快照新鲜 → 不自动联网');

    // 2. 重进频道（新的页面实例，读同一份快照）：日期还在，仍不自动联网
    await pumpChannel(tester, key: const ValueKey('reenter'), swap: runner);
    expect(find.text('Alpha climate report'), findsOneWidget);
    expect(find.text('3 天前'), findsOneWidget);
    expect(calls, 0);

    await finishChannel(tester);
  });
}
