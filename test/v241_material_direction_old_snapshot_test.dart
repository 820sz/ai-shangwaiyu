import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/services/feed_parser.dart';
import 'package:readflow/services/material_channel.dart';
import 'package:readflow/services/material_direction_catalog.dart';
import 'package:readflow/services/material_hide_ledger.dart';
import 'package:readflow/services/material_taxonomy.dart';

import 'channel_hide_harness.dart';

/// v2.41 图3 根因修复（最直接场景）：旧 v2.39 方向快照（无 schema、Nature 栏目页、
/// `DeepSeek 搜索` 来源）在升级后首次进方向页**不再显示**：
/// - `loadSnapshot(minSchema: 2)` 把无版本旧快照当无快照并删旧 key；
/// - 首次进页自动重新拉公开源（每源一次）→ 新文章（中文主标题+英文副题+封面）；
/// - 新快照写 `schema: 2`；`@@saved/@@hidden` 关系不丢。
/// 另含 `ChannelRunSnapshot.schema` 纯逻辑（roundtrip / 旧 JSON→0 / minSchema 删旧）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await setUpChannelTestEnv();
  });

  tearDownAll(() async {
    await tearDownChannelTestEnv(tmp);
  });

  const String oldNatureUrl = 'https://www.nature.com/news/comment';
  Map<String, Object?> oldNatureItem({
    String title = 'Nature News & Comment',
    String sourceLabel = 'DeepSeek 搜索 · 自然',
    String url = oldNatureUrl,
  }) =>
      <String, Object?>{
        'title': title,
        'url': url,
        'sourceLabel': sourceLabel,
        'kind': 'article',
        'snippet': '旧摘要',
        'imageUrl': null,
        'authority': 2,
        'date': '2026-12-09T08:00:00.000Z',
        'fromSearchApi': true,
      };

  const String newTitle = 'A brand new science story worth reading';
  const String newTitleCn = '一篇值得读的科学新报道';
  const String newUrl =
      'https://www.npr.org/2026/12/16/nx-s1-5555555/a-brand-new-science-story-worth-reading';

  testWidgets('旧 v2.39 方向快照不进新 UI：自动重拉新文章；saved/hidden 未被动', (tester) async {
    await tester.runAsync(() async {
      await MaterialHideLedger.clearAllForTest();
      await MaterialChannelStore.clearAllForTest();
      // 用户图3 同款旧快照：无 schema、Nature 栏目页、DeepSeek 搜索来源、旧日期
      await Hive.box(AppConstants.hiveBoxSettings).put(
        '${MaterialChannelStore.boxKeyPrefix}topic:all',
        jsonEncode(<String, Object?>{
          'items': <Map<String, Object?>>[
            oldNatureItem(),
            oldNatureItem(
              title: 'Latest science news, discoveries and analysis',
              url: 'https://www.nature.com/news/science',
            ),
            oldNatureItem(
              title: 'Why deep reading still matters',
              sourceLabel: 'DeepSeek 搜索 · 教育',
              url: 'https://example.com/old-good-story',
            ),
          ],
          'updated_at': DateTime.now()
              .subtract(const Duration(minutes: 20))
              .toIso8601String(),
          'api_requests': 1,
          'cost_cny': 0.005,
          'queries_used': <String>['science news'],
        }),
      );
      // 用户数据：保存关系与隐藏账本不能被旧快照清理误删
      await MaterialChannelStore.addSavedMaterial('topic:all', 999);
      await MaterialChannelStore.addHiddenMaterial('topic:all', 888);
    });

    final calls = <String>[];
    final pool = fakeDirectionPool(
      feeds: <String, List<FeedItem>>{
        'npr_science': <FeedItem>[
          FeedItem(
            title: newTitle,
            link: newUrl,
            published: DateTime.now()
                .subtract(const Duration(hours: 3))
                .toIso8601String(),
            imageUrl: 'https://example.com/covers/new-story.jpg',
          ),
        ],
      },
      calls: calls,
    );
    final translation = fakeTitleTranslation(
      dict: const <String, String>{newTitle: newTitleCn},
    );

    await pumpChannel(
      tester,
      direction: MaterialDirection.topic,
      pool: pool,
      translation: translation,
    );
    await settleChannel(tester, rounds: 3, ms: 250);

    // 1. 旧垃圾一条都不显示（页头是新版，卡片也必须是新数据）
    for (final bad in <String>[
      'Nature News',
      '《自然》',
      'DeepSeek',
      'Latest science news',
      'Why deep reading still matters',
    ]) {
      expect(find.textContaining(bad), findsNothing, reason: '旧垃圾「$bad」不能出现');
    }

    // 2. 旧快照被当无快照 → 自动拉新（每个公开源各一次）
    final int feedCount = resolveDirectionSelection(
      direction: MaterialDirection.topic,
    ).feedSources.length;
    expect(calls.length, feedCount, reason: '旧快照失效后首次进页自动重拉一轮');
    expect(find.text(newTitleCn), findsOneWidget, reason: '新文章中文主标题');
    expect(find.text(newTitle), findsOneWidget, reason: '英文原题副题');
    expect(find.text('NPR'), findsWidgets);
    expect(find.textContaining('共 1 篇'), findsOneWidget);

    // 3. 新快照已是 schema 2（含 titleCn/封面）；保存/隐藏关系未被动
    final ChannelRunSnapshot? snap = await tester.runAsync<ChannelRunSnapshot?>(
      () => MaterialChannelStore.loadSnapshot('topic:all', minSchema: 2),
    );
    expect(snap, isNotNull);
    expect(snap!.schema, kDirectionSnapshotSchema);
    expect(snap.items.single['title'], newTitle);
    expect(snap.items.single['titleCn'], newTitleCn);
    expect(snap.items.single['imageUrl'], 'https://example.com/covers/new-story.jpg');
    final saved = await tester.runAsync<Set<String>>(
      () => MaterialChannelStore.savedMaterialIds('topic:all'),
    );
    expect(saved, contains('999'));
    final hidden = await tester.runAsync<Set<String>>(
      () => MaterialChannelStore.hiddenMaterialIds('topic:all'),
    );
    expect(hidden, contains('888'));
    final raw = Hive.box(AppConstants.hiveBoxSettings)
        .get('${MaterialChannelStore.boxKeyPrefix}topic:all');
    expect((jsonDecode(raw as String) as Map<String, dynamic>)['schema'], 2);
    expect('$raw'.contains('Nature News & Comment'), isFalse);

    await finishChannel(tester);
  });
}
