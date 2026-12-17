import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/feed_parser.dart';
import 'package:readflow/services/material_taxonomy.dart';

import 'channel_hide_harness.dart';

/// v2.41：schema 对但条目全是垃圾（被手改/脏数据）→ 也当没有快照：删 key、
/// 自动重新拉新；不显示旧垃圾，也不显示"共 0 篇/没找到新文章"假空态。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await setUpChannelTestEnv();
  });

  tearDownAll(() async {
    await tearDownChannelTestEnv(tmp);
  });

  testWidgets('schema=2 全坏快照 → 当无快照重新拉新', (tester) async {
    await seedChannel(
      tester,
      items: <Map<String, Object?>>[
        channelCard(
          'Nature News & Comment',
          'https://www.nature.com/news/comment',
          sourceLabel: 'DeepSeek 搜索 · 自然',
          titleCn: '《自然》新闻与评论',
        ),
        channelCard('Home', 'https://www.npr.org/', sourceLabel: 'NPR'),
      ],
    );
    final calls = <String>[];
    final pool = fakeDirectionPool(
      feeds: <String, List<FeedItem>>{
        'sd_top': <FeedItem>[
          FeedItem(
            title: 'Fresh findings on sleep and memory',
            link:
                'https://www.sciencedaily.com/releases/2026/12/261216000001.htm',
            published: DateTime.now()
                .subtract(const Duration(hours: 2))
                .toIso8601String(),
          ),
        ],
      },
      calls: calls,
    );
    final translation = fakeTitleTranslation(
      dict: const <String, String>{
        'Fresh findings on sleep and memory': '关于睡眠与记忆的新发现',
      },
    );
    await pumpChannel(
      tester,
      direction: MaterialDirection.topic,
      pool: pool,
      translation: translation,
    );
    await settleChannel(tester, rounds: 3, ms: 250);

    expect(find.textContaining('Nature News'), findsNothing);
    expect(find.textContaining('《自然》'), findsNothing);
    expect(calls, isNotEmpty, reason: '全坏快照 → 当无快照自动重拉');
    expect(find.text('关于睡眠与记忆的新发现'), findsOneWidget);
    expect(find.textContaining('共 1 篇'), findsOneWidget);
    expect(find.textContaining('这次没有找到新文章'), findsNothing);

    await finishChannel(tester);
  });
}
