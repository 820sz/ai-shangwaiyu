import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/material_discovery.dart';

import 'channel_hide_harness.dart';

/// v2.39「下拉刷新 = 真的更新」行为测试（照用户操作顺序）：
/// 1. 空结果（0 条快照）下拉 → 不需要付费确认，直接真刷新 → 新卡片出现；
/// 2. 已有结果下拉 → 先确认（重新检索会花钱，诚实口径）→ 确认前不联网；
/// 3. 刷新失败 → 保留旧结果 + 如实提示（不清空、不假装刷新）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await setUpChannelTestEnv();
  });

  tearDownAll(() async {
    await tearDownChannelTestEnv(tmp);
  });

  Future<void> pull(WidgetTester tester) async {
    await tester.fling(
      find.byType(CustomScrollView).first,
      const Offset(0, 520),
      1200,
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  testWidgets('空结果下拉直接找；已有结果先确认；失败保留旧结果', (tester) async {
    // 0 条快照（新鲜）：进频道是空态
    await seedChannel(tester, items: const <Map<String, Object?>>[]);

    var calls = 0;
    Future<List<DiscoveredCandidate>> runner(Set<String> exclude) async {
      calls++;
      if (calls == 1) {
        return <DiscoveredCandidate>[
          DiscoveredCandidate(
            title: 'Gamma deep sea essay',
            url: 'https://example.com/gamma',
            sourceLabel: 'NPR',
            kind: 'news',
            snippet: '下拉刷新找回来的',
            date: DateTime.now(),
          ),
        ];
      }
      // 第二次（已有结果时下拉）模拟断网
      throw StateError('网络断了');
    }

    await pumpChannel(tester, swap: runner);
    expect(calls, 0);
    expect(find.text('Gamma deep sea essay'), findsNothing);

    // 1. 空结果下拉：不需要确认，直接真刷新（替换空结果）
    await pull(tester);
    await settleChannel(tester, ms: 600);
    expect(calls, 1, reason: '下拉刷新要真的重新检索（不再只重读本地快照）');
    expect(find.text('Gamma deep sea essay'), findsOneWidget);
    expect(find.text('今天'), findsOneWidget); // 新结果带发布时间

    // 2. 已有结果下拉：先弹付费确认；确认前不联网
    await pull(tester);
    expect(find.text('重新检索'), findsOneWidget, reason: '已有结果时下拉要先确认会重新检索/计费');
    expect(calls, 1, reason: '确认前不能已经联网');

    // 3. 确认后检索失败：保留旧结果 + 如实提示，不清空、不假装刷新
    await tester.tap(find.text('重新检索'));
    await tester.pump(const Duration(milliseconds: 120));
    await settleChannel(tester, ms: 600);
    expect(calls, 2);
    expect(find.text('Gamma deep sea essay'), findsOneWidget, reason: '失败要保留旧结果');
    expect(find.textContaining('已保留当前结果'), findsOneWidget);

    await finishChannel(tester);
  });
}
