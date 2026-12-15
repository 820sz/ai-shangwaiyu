import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/material_discovery.dart';

import 'channel_hide_harness.dart';

/// v2.39：后台自动更新进行中，用户**可以**改子分类（不被锁住）；旧频道那批
/// 结果回来时按 `channel.id != _channel.id` / 检索世代号丢弃，不污染新频道。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await setUpChannelTestEnv();
  });

  tearDownAll(() async {
    await tearDownChannelTestEnv(tmp);
  });

  Future<void> waitUntil(WidgetTester tester, Finder finder,
      {int rounds = 24}) async {
    for (var r = 0; r < rounds; r++) {
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      if (finder.evaluate().isNotEmpty) break;
    }
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  testWidgets('自动更新中改子分类：旧频道结果回来被丢弃，新频道不串数据', (tester) async {
    // 旧频道（topic:all）有一份 13 小时前的过期快照；自动更新挂起不返回
    await seedChannel(
      tester,
      items: <Map<String, Object?>>[
        channelCard('Alpha climate report', 'https://example.com/alpha'),
        channelCard('Beta language study', 'https://example.com/beta'),
      ],
      updatedAt: DateTime.now().subtract(const Duration(hours: 13)),
    );
    final Completer<List<DiscoveredCandidate>> pending =
        Completer<List<DiscoveredCandidate>>();
    var calls = 0;
    Future<List<DiscoveredCandidate>> runner(Set<String> exclude) {
      calls++;
      return pending.future;
    }

    await pumpChannel(tester, swap: runner);
    expect(calls, 1);
    expect(find.textContaining('正在更新'), findsOneWidget);
    expect(find.text('Alpha climate report'), findsOneWidget);

    // 自动更新还在跑：子分类胶囊没有被锁住 → 点「科学与技术」切到新频道
    final Finder chip = find.text('科学与技术');
    expect(chip, findsOneWidget);
    await tester.tap(chip);
    // 新频道（topic:sci_tech）没有快照 → 出介绍卡；旧频道的自动更新作废
    await waitUntil(tester, find.text('在这个频道里找真实材料'));
    expect(find.text('在这个频道里找真实材料'), findsOneWidget);
    expect(find.text('Alpha climate report'), findsNothing);

    // 旧频道的自动更新这时才回来：结果必须被丢弃，不能出现在新频道里
    pending.complete(<DiscoveredCandidate>[
      DiscoveredCandidate(
        title: 'Old channel ghost result',
        url: 'https://example.com/ghost',
        sourceLabel: 'NPR',
        kind: 'news',
        snippet: '旧频道的结果,不该串到新频道',
      ),
    ]);
    await waitUntil(tester, find.text('在这个频道里找真实材料'));
    await settleChannel(tester, ms: 500);

    expect(find.text('Old channel ghost result'), findsNothing,
        reason: '检索期间改了子分类:旧频道结果必须丢弃');
    expect(find.text('在这个频道里找真实材料'), findsOneWidget);
    expect(find.textContaining('正在更新'), findsNothing);
    expect(calls, 1, reason: '新频道没有快照，不会自动重跑；旧频道也只尝试过一次');

    await finishChannel(tester);
  });
}
