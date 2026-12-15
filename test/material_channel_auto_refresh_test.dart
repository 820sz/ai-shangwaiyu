import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/material_channel.dart';
import 'package:readflow/services/material_discovery.dart';

import 'channel_hide_harness.dart';

/// v2.39「搜索材料不更新」的行为测试（照用户操作顺序）：
/// 过期快照进频道 → 旧卡片先显示 + 状态行"已过期/正在更新" → 自动真的重找一批
/// → 新卡片替换旧卡片 + 页面出现"已更新" → 新快照落盘 → 不会无限循环重跑。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await setUpChannelTestEnv();
  });

  tearDownAll(() async {
    await tearDownChannelTestEnv(tmp);
  });

  testWidgets('过期快照：旧卡先显示 → 自动更新替换 → 已更新 → 只自动尝试一次',
      (tester) async {
    final DateTime now = DateTime.now();
    final DateTime oldAt = now.subtract(const Duration(hours: 13));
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
      updatedAt: oldAt,
    );

    // 可手动放行的自动更新 runner（不联网）：跑完前旧结果必须还在
    final Completer<List<DiscoveredCandidate>> completer =
        Completer<List<DiscoveredCandidate>>();
    var calls = 0;
    Set<String>? seenExclude;
    Future<List<DiscoveredCandidate>> autoRunner(Set<String> exclude) {
      calls++;
      seenExclude = exclude;
      return completer.future;
    }

    await pumpChannel(tester, swap: autoRunner);

    // 1. 旧结果先显示（不等自动更新回来），状态行如实说"已过期/正在更新"
    expect(find.text('Alpha climate report'), findsOneWidget);
    expect(find.text('Beta language study'), findsOneWidget);
    expect(find.textContaining('正在更新'), findsOneWidget);
    expect(find.textContaining('已过期'), findsOneWidget);
    // 旧卡片上的发布时间按统一口径显示（2 天前）
    expect(find.text('2 天前'), findsOneWidget);
    // 自动更新只触发一次；它是"刷新"不是"换一批"，不排除当前旧结果
    expect(calls, 1, reason: '过期快照进频道要自动真的重找一批');
    expect(seenExclude, isNotNull);
    expect(seenExclude!.contains('https://example.com/alpha'), isFalse);

    // 2. 自动更新跑完：新卡片替换旧卡片，页面出现"已更新"，旧卡片消失
    completer.complete(<DiscoveredCandidate>[
      DiscoveredCandidate(
        title: 'Gamma deep sea essay',
        url: 'https://example.com/gamma',
        sourceLabel: 'DeepSeek 搜索',
        kind: 'news',
        snippet: '自动更新回来的新一批',
        authority: 3,
        date: DateTime.now().subtract(const Duration(days: 1)),
      ),
    ]);
    await settleChannel(tester, ms: 600);

    expect(find.text('Gamma deep sea essay'), findsOneWidget);
    expect(find.text('Alpha climate report'), findsNothing);
    expect(find.text('Beta language study'), findsNothing);
    expect(find.textContaining('已更新'), findsOneWidget);
    // 新卡片带发布时间（昨天）
    expect(find.text('昨天'), findsOneWidget);

    // 3. 新快照已落盘（新卡片 + 新时间），重进频道不会再自动重跑
    final ChannelRunSnapshot? snap = await tester.runAsync<ChannelRunSnapshot?>(
      () => MaterialChannelStore.loadSnapshot(kTestChannelId),
    );
    expect(snap, isNotNull);
    expect(snap!.items.single['title'], 'Gamma deep sea essay');
    expect(snap.items.single['date'], isNotNull);
    expect(snap.updatedAt.isAfter(oldAt), isTrue);
    expect(channelSnapshotIsStale(snap), isFalse);

    // 4. 旧快照不会被无限循环重跑：再等更久，runner 仍只被调用 1 次
    await settleChannel(tester, ms: 800);
    expect(calls, 1, reason: '每次进页面每个频道最多自动尝试一次，不循环重跑');

    await finishChannel(tester);
  });
}
