import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/feed_parser.dart';
import 'package:readflow/services/material_channel.dart';
import 'package:readflow/services/material_direction_catalog.dart';
import 'package:readflow/services/material_direction_pool.dart';
import 'package:readflow/services/material_taxonomy.dart';

import 'channel_hide_harness.dart';

/// v2.40 过期快照自动更新（按方向找 = 重新拉公开源 feed）：
/// 过期快照进频道 → 旧卡片先显示 + `已过期…正在更新公开源…` → 拉到新文章后替换
/// 旧池 + `已更新 · 刚刚` + 新卡中文主标题/日期 → 新快照落盘 → 不循环重跑。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await setUpChannelTestEnv();
  });

  tearDownAll(() async {
    await tearDownChannelTestEnv(tmp);
  });

  testWidgets('过期快照：旧卡先显示 → 自动拉公开源替换 → 已更新 → 只自动尝试一次', (tester) async {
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

    // npr_science 挂起（放行前旧结果必须还在）；其余源立即返回空
    final Completer<void> gate = Completer<void>();
    final calls = <String>[];
    final pool = MaterialDirectionPool(
      fetcher: (DirectionSource source) async {
        calls.add(source.id);
        if (source.id == 'npr_science') {
          await gate.future;
          return <FeedItem>[
            FeedItem(
              title: 'Gamma deep sea discovery',
              link:
                  'https://www.npr.org/2026/12/15/nx-s1-8888888/gamma-deep-sea-discovery',
              published: now
                  .subtract(const Duration(days: 1))
                  .toIso8601String(),
            ),
          ];
        }
        return const <FeedItem>[];
      },
    );
    const freshTitle = 'Gamma deep sea discovery';
    final translation = fakeTitleTranslation(
      dict: const <String, String>{freshTitle: '伽马深海新发现'},
    );
    final feedCount =
        resolveDirectionSelection(direction: MaterialDirection.topic)
            .feedSources
            .length;

    await pumpChannel(
      tester,
      direction: MaterialDirection.topic,
      pool: pool,
      translation: translation,
      waitForIdle: false,
    );
    await settleChannel(tester, rounds: 2, ms: 200);

    // 1. 旧结果先显示（不等自动更新回来），状态行如实说"已过期/正在更新公开源"
    expect(find.text('Alpha climate report'), findsOneWidget);
    expect(find.text('Beta language study'), findsOneWidget);
    expect(find.textContaining('正在更新公开源'), findsOneWidget);
    expect(find.textContaining('已过期'), findsOneWidget);
    expect(find.text('2 天前'), findsOneWidget);
    expect(calls.length, feedCount, reason: '整个方向每个公开源各拉一次');

    // 2. 放行自动更新：新文章替换旧池 + 中文主标题/英文副题 + 已更新
    gate.complete();
    await settleChannel(tester, rounds: 4, ms: 300);

    expect(find.text('伽马深海新发现'), findsOneWidget, reason: '新卡中文主标题');
    expect(find.text(freshTitle), findsOneWidget, reason: '英文原题副题');
    expect(find.text('Alpha climate report'), findsNothing);
    expect(find.text('Beta language study'), findsNothing);
    expect(find.textContaining('已更新'), findsOneWidget);
    expect(find.text('昨天'), findsOneWidget);
    expect(calls.length, feedCount, reason: '自动更新只跑一轮，不循环重拉');

    // 3. 新快照落盘：新文章 + titleCn + 新时间；再等更久也不会重跑
    final ChannelRunSnapshot? snap = await tester.runAsync<ChannelRunSnapshot?>(
      () => MaterialChannelStore.loadSnapshot(kTestChannelId),
    );
    expect(snap, isNotNull);
    expect(snap!.items.single['title'], freshTitle);
    expect(snap.items.single['titleCn'], '伽马深海新发现');
    expect(snap.updatedAt.isAfter(oldAt), isTrue);
    expect(channelSnapshotIsStale(snap), isFalse);
    await settleChannel(tester, rounds: 3, ms: 250);
    expect(calls.length, feedCount, reason: '每次进页面每个频道最多自动尝试一次');

    await finishChannel(tester);
  });
}
