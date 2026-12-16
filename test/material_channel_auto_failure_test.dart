import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/feed_parser.dart';
import 'package:readflow/services/material_direction_catalog.dart';
import 'package:readflow/services/material_direction_pool.dart';
import 'package:readflow/services/material_taxonomy.dart';
import 'package:readflow/widgets/rf/rf.dart';

import 'channel_hide_harness.dart';

/// v2.40 过期快照自动更新**失败**（公开源全没连上）：
/// 保留旧结果、状态行 `更新失败，先看上次结果（…）· 重试`、不弹错误卡挡住内容、
/// 不无限重试（每频道本页只自动尝试 1 次）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await setUpChannelTestEnv();
  });

  tearDownAll(() async {
    await tearDownChannelTestEnv(tmp);
  });

  testWidgets('自动更新失败：旧结果保留 + 更新失败·重试 + 只尝试一次', (tester) async {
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

    final calls = <String>[];
    final pool = MaterialDirectionPool(
      fetcher: (DirectionSource source) async {
        calls.add(source.id);
        throw StateError('offline');
      },
    );
    final feedCount =
        resolveDirectionSelection(direction: MaterialDirection.topic)
            .feedSources
            .length;

    await pumpChannel(
      tester,
      direction: MaterialDirection.topic,
      pool: pool,
      waitForIdle: false,
    );
    await settleChannel(tester, rounds: 3, ms: 250);

    // 旧结果原样保留（不清空、不显示"空态"）
    expect(find.text('Alpha climate report'), findsOneWidget);
    expect(find.text('Beta language study'), findsOneWidget);
    expect(find.text('2 天前'), findsOneWidget);
    // 状态行如实说更新失败 + 可点重试；不再显示"正在更新"
    expect(find.textContaining('更新失败'), findsWidgets);
    expect(find.textContaining('先看上次结果'), findsOneWidget);
    expect(find.textContaining('· 重试'), findsOneWidget, reason: '状态行末尾可点重试');
    expect(find.textContaining('正在更新'), findsNothing);
    // 不因为后台更新失败就弹错误卡挡住内容（全失败只在 snack 里如实提一句）
    expect(find.textContaining('这次检索没成功'), findsNothing);
    expect(find.byType(RfEmptyState), findsNothing);
    expect(find.textContaining('公开源这次都没连上'), findsOneWidget);

    // 不无限重试：多等一会儿，每个源仍只被拉 1 次
    await settleChannel(tester, rounds: 3, ms: 250);
    expect(calls.length, feedCount, reason: '自动更新失败也不循环重试');

    await finishChannel(tester);
  });
}
