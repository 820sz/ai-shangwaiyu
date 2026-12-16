import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/feed_parser.dart';
import 'package:readflow/services/material_direction_catalog.dart';
import 'package:readflow/services/material_direction_pool.dart';
import 'package:readflow/services/material_taxonomy.dart';

import 'channel_hide_harness.dart';

/// v2.40 下拉刷新（按方向找）= **真的重新拉公开源 feed**（免费、不弹付费确认）：
/// 1. 空快照（0 篇）下拉 → 直接拉 feed → 新文章出现（中文主标题 + 日期）；
/// 2. 已有结果下拉 → 再拉一次；失败 → 保留旧结果 + 如实提示（不清空、不假装刷新）。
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

  testWidgets('空结果下拉直接拉；已有结果下拉再拉；失败保留旧结果', (tester) async {
    // 0 篇的快照（新鲜）：进频道是空态；不自动联网
    await seedChannel(tester, items: const <Map<String, Object?>>[]);

    var phase = 1;
    final calls = <String>[];
    final pool = MaterialDirectionPool(
      fetcher: (DirectionSource source) async {
        calls.add(source.id);
        if (phase == 2) throw StateError('offline');
        if (source.id != 'npr_science') return const <FeedItem>[];
        return <FeedItem>[
          FeedItem(
            title: 'Pull refresh brings a fresh science story',
            link:
                'https://www.npr.org/2026/12/16/nx-s1-7777777/pull-refresh-brings-a-fresh-science-story',
            published: DateTime.now().toIso8601String(),
          ),
        ];
      },
    );
    final translation = fakeTitleTranslation(
      dict: const <String, String>{
        'Pull refresh brings a fresh science story': '下拉刷新带来一篇新的科学报道',
      },
    );

    await pumpChannel(
      tester,
      direction: MaterialDirection.topic,
      pool: pool,
      translation: translation,
    );
    await settleChannel(tester, rounds: 2, ms: 150);
    expect(calls, isEmpty, reason: '新鲜空快照进页不自动联网');
    expect(find.textContaining('这次没有找到新文章'), findsOneWidget);

    // 1. 空结果下拉：直接真刷新（免费、无需确认）→ 新文章出现
    await pull(tester);
    await settleChannel(tester, rounds: 4, ms: 250);
    expect(calls, isNotEmpty, reason: '下拉刷新要真的重新拉公开源');
    expect(calls.length,
        resolveDirectionSelection(direction: MaterialDirection.topic).feedSources.length);
    expect(find.text('下拉刷新带来一篇新的科学报道'), findsOneWidget);
    expect(find.text('今天'), findsOneWidget);
    expect(find.textContaining('重试'), findsNothing);
    // 没有付费确认弹层
    expect(find.text('重新检索'), findsNothing);

    // 2. 已有结果再下拉：直接再拉；失败 → 保留旧结果 + 如实提示
    phase = 2;
    final before = calls.length;
    await pull(tester);
    await settleChannel(tester, rounds: 4, ms: 250);
    expect(calls.length, before * 2, reason: '第二次下拉又拉了一轮');
    expect(find.text('下拉刷新带来一篇新的科学报道'), findsOneWidget,
        reason: '失败要保留旧结果');
    expect(find.textContaining('更新失败'), findsWidgets);
    expect(find.textContaining('· 重试'), findsOneWidget, reason: '状态行末尾可点重试');
    // 全源失败：snack 如实说「公开源这次都没连上…」（旧结果仍在上面）
    expect(find.textContaining('都没连上'), findsOneWidget);
    expect(find.text('重新检索'), findsNothing);

    await finishChannel(tester);
  });
}
