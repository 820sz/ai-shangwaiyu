import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/services/feed_parser.dart';
import 'package:readflow/services/material_channel.dart';
import 'package:readflow/services/material_direction_catalog.dart';
import 'package:readflow/services/material_direction_pool.dart';
import 'package:readflow/services/material_taxonomy.dart';
import 'package:readflow/services/material_title_translation.dart';

import 'channel_hide_harness.dart';

/// v2.40「按方向找」行为：先出英文列表 → 异步补中文译名（拿到就 setState 更新
/// 主标题并写回快照）→ 卡片 = 中文主标题 + 英文原题副题 + 来源 + 日期；
/// 全程没有旧 slop：无「DeepSeek 搜索」、无覆盖率/B2/权威度、无栏目页/站点简介。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await setUpChannelTestEnv();
  });

  tearDownAll(() async {
    await tearDownChannelTestEnv(tmp);
  });

  testWidgets('英文先显示 → 译名到了变中文主标题+英文副题；无 slop；快照存 titleCn', (tester) async {
    final now = DateTime.now();
    final gate = Completer<void>();
    final translatedTitles = <List<String>>[];
    final translation = MaterialTitleTranslation(
      translator: (List<String> titles) async {
        translatedTitles.add(List<String>.from(titles));
        await gate.future;
        return <String, String>{
          'Deep sea discovery stuns marine biologists': '深海发现令海洋生物学家震惊',
          'Sleep and memory study finds new link': '睡眠与记忆研究找到新关联',
        };
      },
    );

    final pool = MaterialDirectionPool(
      fetcher: (DirectionSource source) async {
        // 整个方向每源最多 1 条 → 两条真文章分别来自 NPR / ScienceDaily
        if (source.id == 'npr_science') {
          return <FeedItem>[
            FeedItem(
              title: 'Deep sea discovery stuns marine biologists',
              link:
                  'https://www.npr.org/2026/12/15/nx-s1-3333333/deep-sea-discovery-stuns-marine-biologists',
              published:
                  now.subtract(const Duration(days: 1)).toIso8601String(),
            ),
            // 栏目页：必须被映射层丢弃（旧频道"文字一塌糊涂"的根因）
            const FeedItem(
              title: 'Nature News & Comment',
              link: 'https://www.nature.com/news/comment',
            ),
          ];
        }
        if (source.id == 'sd_top') {
          return <FeedItem>[
            FeedItem(
              title: 'Sleep and memory study finds new link',
              link:
                  'https://www.sciencedaily.com/releases/2026/12/261214203434.htm',
              published:
                  now.subtract(const Duration(days: 2)).toIso8601String(),
            ),
          ];
        }
        return const <FeedItem>[];
      },
    );

    await pumpChannel(
      tester,
      direction: MaterialDirection.topic,
      pool: pool,
      translation: translation,
    );
    await settleChannel(tester, rounds: 2, ms: 200);

    // 1. 英文先出来（不阻塞页面）；此时还没有中文主标题
    expect(find.text('Deep sea discovery stuns marine biologists'), findsOneWidget);
    expect(find.text('睡眠与记忆的科学'), findsNothing);
    expect(find.text('深海发现令海洋生物学家震惊'), findsNothing);
    expect(find.text('昨天'), findsOneWidget, reason: '发布时间与语言无关，英文阶段就有');
    expect(find.textContaining('共 2 篇'), findsOneWidget);
    expect(translatedTitles, hasLength(1));
    expect(translatedTitles.single.toSet(), <String>{
      'Deep sea discovery stuns marine biologists',
      'Sleep and memory study finds new link',
    });
    // 栏目页没进池
    expect(find.text('Nature News & Comment'), findsNothing);

    // 2. 译名到达：setState 更新 → 中文主标题 + 英文原题副题
    gate.complete();
    await settleChannel(tester, rounds: 3, ms: 250);
    expect(find.text('深海发现令海洋生物学家震惊'), findsOneWidget, reason: '中文主标题');
    expect(find.text('Deep sea discovery stuns marine biologists'), findsOneWidget,
        reason: '英文原题保留为副题');
    expect(find.text('Sleep and memory study finds new link'), findsOneWidget);
    expect(find.text('睡眠与记忆研究找到新关联'), findsOneWidget);
    expect(find.text('NPR'), findsWidgets);
    expect(find.text('昨天'), findsOneWidget);
    expect(find.text('2 天前'), findsOneWidget);
    expect(find.text('开始读'), findsNWidgets(2));
    expect(find.byTooltip('保存到我的'), findsNWidgets(2));
    expect(find.byTooltip('更多'), findsNWidgets(2));

    // 3. 去 slop：旧卡上的灰字/标签/三颗大按钮都不再出现
    for (final slop in <String>[
      'DeepSeek 搜索',
      '覆盖率',
      '权威度',
      'B2',
      '不感兴趣', // 收进溢出菜单，不平铺
      '保存到我的', // 只剩图标 tooltip（文字不在卡片上）
      '打开原文', // 收进溢出菜单
    ]) {
      expect(find.textContaining(slop), findsNothing, reason: '卡片不该再出现「$slop」');
    }
    expect(find.byType(OutlinedButton), findsNothing);
    expect(find.byType(FilledButton), findsNothing);

    // 4. 译名写回快照（重进频道不重译、不丢中文主标题）
    final ChannelRunSnapshot? snap = await tester.runAsync<ChannelRunSnapshot?>(
      () => MaterialChannelStore.loadSnapshot(kTestChannelId),
    );
    expect(snap, isNotNull);
    expect(snap!.items, hasLength(2));
    expect(snap.items.first['titleCn'], '深海发现令海洋生物学家震惊');
    final raw = Hive.box(AppConstants.hiveBoxSettings)
        .get(MaterialTitleTranslation.cacheKey);
    expect(raw, isA<String>(), reason: '译名进 Hive 缓存（首页以后可复用）');
    expect(jsonDecode(raw as String), isA<Map<String, dynamic>>());

    await finishChannel(tester);
  });
}
