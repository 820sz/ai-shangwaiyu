import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/material_taxonomy.dart';

import 'channel_hide_harness.dart';

/// v2.40「换一批」在池只有 1 批时：如实说「已看完 N 篇，点刷新看新文章」，
/// 保留当前结果、不假装换过、也不联网（旧 v2.39 是"没有更多新推荐，已看完全部 N 条"）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await setUpChannelTestEnv();
  });

  tearDownAll(() async {
    await tearDownChannelTestEnv(tmp);
  });

  testWidgets('池只有 1 批：换一批 → 提示已看完 + 保留当前结果 + 不联网', (tester) async {
    await seedChannel(
      tester,
      items: <Map<String, Object?>>[
        channelCard('Alpha climate report', 'https://example.com/alpha'),
        channelCard('Beta language study', 'https://example.com/beta'),
        channelCard('Gamma deep sea essay', 'https://example.com/gamma'),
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
    expect(find.text('Alpha climate report'), findsOneWidget);
    expect(find.textContaining('共 3 篇'), findsOneWidget);

    await tester.tap(find.text('换一批'));
    await settleChannel(tester, rounds: 1, ms: 150);

    // 1. 结果保留（没换到就别毁掉手头这批）
    expect(find.text('Alpha climate report'), findsOneWidget);
    expect(find.text('Beta language study'), findsOneWidget);
    // 2. 如实说已看完，并告诉用户怎么拿新文章
    expect(find.textContaining('已看完 3 篇'), findsOneWidget);
    expect(find.textContaining('刷新'), findsOneWidget);
    // 3. 不联网：没有拉公开源
    expect(calls, isEmpty);

    await finishChannel(tester);
  });
}
