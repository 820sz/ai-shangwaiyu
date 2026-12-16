import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/feed_parser.dart';
import 'package:readflow/services/material_direction_catalog.dart';
import 'package:readflow/services/material_direction_pool.dart';
import 'package:readflow/services/material_taxonomy.dart';

import 'channel_hide_harness.dart';

/// v2.40：后台自动更新进行中**可以**改子分类（不锁胶囊）；旧频道那批 feed
/// 回来时按检索世代号丢弃，不污染新频道（旧结果/旧快照都不该串过来）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await setUpChannelTestEnv();
  });

  tearDownAll(() async {
    await tearDownChannelTestEnv(tmp);
  });

  testWidgets('自动更新中改子分类：旧频道 feed 回来被丢弃，新频道独立加载', (tester) async {
    // 旧频道 topic:all 有 13 小时前的过期快照
    await seedChannel(
      tester,
      items: <Map<String, Object?>>[
        channelCard('Alpha climate report', 'https://example.com/alpha',
            titleCn: '阿尔法气候报道'),
        channelCard('Beta language study', 'https://example.com/beta',
            titleCn: '贝塔语言学习'),
      ],
      updatedAt: DateTime.now().subtract(const Duration(hours: 13)),
    );

    final gate = Completer<void>();
    var phase = 1;
    final calls = <String>[];
    final pool = MaterialDirectionPool(
      fetcher: (DirectionSource source) async {
        calls.add(source.id);
        if (phase == 1) {
          // 旧频道（整个方向）的自动更新：挂起，等用户切完子分类再回来
          await gate.future;
          return <FeedItem>[
            FeedItem(
              title: 'Old channel ghost story about science',
              link:
                  'https://www.npr.org/2026/12/15/nx-s1-1111111/old-channel-ghost-story-about-science',
            ),
          ];
        }
        // 新频道（科学与技术）：只 npr_science 给一条
        if (source.id != 'npr_science') return const <FeedItem>[];
        return <FeedItem>[
          FeedItem(
            title: 'New tech channel story about chips',
            link:
                'https://www.npr.org/2026/12/16/nx-s1-2222222/new-tech-channel-story-about-chips',
            published: DateTime.now().toIso8601String(),
          ),
        ];
      },
    );
    final translation = fakeTitleTranslation(
      dict: const <String, String>{
        'Old channel ghost story about science': '旧频道幽灵结果',
        'New tech channel story about chips': '新科技频道芯片报道',
      },
    );

    await pumpChannel(
      tester,
      direction: MaterialDirection.topic,
      pool: pool,
      translation: translation,
      waitForIdle: false,
    );
    await settleChannel(tester, rounds: 2, ms: 200);
    final oldChannelCalls = calls.length;
    expect(oldChannelCalls, greaterThan(5));
    expect(find.textContaining('正在更新公开源'), findsOneWidget);
    expect(find.text('阿尔法气候报道'), findsOneWidget);

    // 自动更新还在跑：子分类胶囊没被锁 → 点「科学与技术」切到新频道
    await tester.tap(find.text('科学与技术'));
    phase = 2;
    // 新频道（topic:sci_tech）没有快照 → 首帧直接拉 feed（假 fetcher 立即回）
    for (var r = 0; r < 12; r++) {
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      if (find.text('新科技频道芯片报道').evaluate().isNotEmpty) break;
    }
    await settleChannel(tester, rounds: 2, ms: 200);
    expect(find.text('新科技频道芯片报道'), findsOneWidget);
    expect(find.text('阿尔法气候报道'), findsNothing);
    expect(find.text('新科技频道芯片报道'), findsOneWidget);

    // 旧频道的自动更新这时才回来：结果必须被丢弃，不能出现在新频道里
    gate.complete();
    await settleChannel(tester, rounds: 3, ms: 250);
    expect(find.text('旧频道幽灵结果'), findsNothing,
        reason: '检索期间改了子分类：旧频道结果必须丢弃');
    expect(find.text('Old channel ghost story about science'), findsNothing);
    expect(find.text('新科技频道芯片报道'), findsOneWidget);
    expect(find.textContaining('正在更新公开源'), findsNothing);

    await finishChannel(tester);
  });
}
