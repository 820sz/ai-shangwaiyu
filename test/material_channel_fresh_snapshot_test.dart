import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/material_taxonomy.dart';

import 'channel_hide_harness.dart';

/// v2.40：新鲜快照（< 12h）进方向页**不自动联网**；重进频道仍读快照，
/// 中文主标题（titleCn）+ 英文副题 + 发布时间都跨快照保留。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await setUpChannelTestEnv();
  });

  tearDownAll(() async {
    await tearDownChannelTestEnv(tmp);
  });

  testWidgets('新鲜快照：不自动拉 feed；重进频道中文主标题/日期都在', (tester) async {
    final DateTime published = DateTime.now().subtract(const Duration(days: 3));
    await seedChannel(
      tester,
      items: <Map<String, Object?>>[
        channelCard(
          'The Science of Sleep and Memory',
          'https://example.com/sleep',
          date: published.toIso8601String(),
          titleCn: '睡眠与记忆的科学',
          sourceLabel: 'ScienceDaily',
        ),
        channelCard(
          'Why deep reading still matters',
          'https://example.com/reading',
          date: published.toIso8601String(),
          titleCn: '深度阅读为何仍然值得',
          sourceLabel: 'Smithsonian',
          kind: 'article',
        ),
      ],
    );

    final calls = <String>[];
    final pool = fakeDirectionPool(calls: calls);
    await pumpChannel(
      tester,
      direction: MaterialDirection.topic,
      pool: pool,
    );
    await settleChannel(tester, rounds: 2, ms: 150);

    // 1. 新鲜快照：直接显示旧结果，不出现"已过期/正在更新"
    expect(find.text('睡眠与记忆的科学'), findsOneWidget, reason: '中文主标题');
    expect(find.text('The Science of Sleep and Memory'), findsOneWidget,
        reason: '英文原题副题');
    expect(find.text('ScienceDaily'), findsOneWidget);
    expect(find.text('3 天前'), findsWidgets);
    expect(find.textContaining('正在更新'), findsNothing);
    expect(find.textContaining('已过期'), findsNothing);
    expect(calls, isEmpty, reason: '12h 内快照新鲜 → 不拉公开源');

    // 2. 重进频道（新页面实例，读同一份快照）：中文主标题/英文副题/日期都在，仍不联网
    await pumpChannel(
      tester,
      direction: MaterialDirection.topic,
      pool: pool,
      key: const ValueKey('reenter'),
    );
    await settleChannel(tester, rounds: 2, ms: 150);
    expect(find.text('睡眠与记忆的科学'), findsOneWidget);
    expect(find.text('The Science of Sleep and Memory'), findsOneWidget);
    expect(find.text('3 天前'), findsWidgets);
    expect(calls, isEmpty);

    await finishChannel(tester);
  });
}
