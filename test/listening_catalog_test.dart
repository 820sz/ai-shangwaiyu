/// v2.33 听力目录/源注册表/本地进度的单测：**不联网、不出声**。
///
/// 守这些事：
/// 1. 只有带音频的条目能进听力频道（文字稿条目不冒充单集）；
/// 2. 同一个 guid/音频重复出现只留一条，且 id 稳定（进度靠它）；
/// 3. limit 按"最新在前"截断；
/// 4. 用户自加订阅源：地址校验给人话、重复添加被拦、加了能删、排在预置源前面；
/// 5. 进度/收藏读写走 Hive settings box 的容错路径（脏数据不崩）。
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/services/feed_parser.dart';
import 'package:readflow/services/listening/listening_catalog.dart';
import 'package:readflow/services/listening/listening_source.dart';
import 'package:readflow/services/listening/listening_store.dart';

/// 一段真实形态的 RSS：两条带音频（一条 enclosure、一条 media:content）、
/// 一条纯文字、一条重复 guid。
const String _rss = '''
<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:media="http://search.yahoo.com/mrss/">
<channel>
  <title>Test Feed</title>
  <item>
    <title>How to sleep better</title>
    <link>https://example.com/ep1</link>
    <guid>ep-1</guid>
    <description>Better sleep in five minutes.</description>
    <pubDate>Wed, 10 Dec 2026 07:00:00 -0400</pubDate>
    <enclosure url="https://cdn.example.com/ep1.mp3" type="audio/mpeg" length="1234"/>
  </item>
  <item>
    <title>Money in the morning</title>
    <link>https://example.com/ep2</link>
    <guid>ep-2</guid>
    <media:content url="https://cdn.example.com/ep2.mp3" type="audio/mpeg"/>
    <itunes:author>NPR</itunes:author>
  </item>
  <item>
    <title>Just a transcript</title>
    <link>https://example.com/ep3</link>
    <guid>ep-3</guid>
    <description>no audio here</description>
  </item>
  <item>
    <title>How to sleep better (repost)</title>
    <link>https://example.com/ep1?dup</link>
    <guid>ep-1</guid>
    <enclosure url="https://cdn.example.com/ep1.mp3" type="audio/mpeg"/>
  </item>
</channel>
</rss>
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await Directory.systemTemp.createTemp('rf_listening_test');
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
  });

  tearDownAll(() async {
    await Hive.close();
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  setUp(() async {
    final Box<dynamic> box = Hive.box(AppConstants.hiveBoxSettings);
    await box.clear();
  });

  group('目录解析（纯函数）', () {
    test('只留带音频的条目，重复 guid 只留第一条', () {
      final List<ListeningEpisode> eps =
          ListeningCatalog.episodesFrom(_rss, sourceId: 'npr_life_kit');

      expect(eps.length, 2, reason: '两条带音频；纯文字那条不该进听力频道');
      expect(eps.first.id, 'ep-1');
      expect(eps.first.title, 'How to sleep better');
      expect(eps.first.audioUrl, 'https://cdn.example.com/ep1.mp3');
      expect(eps[1].id, 'ep-2');
      expect(eps[1].audioUrl, 'https://cdn.example.com/ep2.mp3',
          reason: 'media:content 也是合法音频地址');
    });

    test('limit 按文档顺序（通常最新在前）截断', () {
      expect(
        ListeningCatalog.episodesFrom(_rss, sourceId: 'x', limit: 1).length,
        1,
      );
    });

    test('没有音频地址 → 不算一集', () {
      expect(
        ListeningCatalog.fromFeedItem(
          const FeedItem(title: '只有文字', link: 'https://example.com/none'),
          sourceId: 'x',
        ),
        isNull,
      );
    });

    test('没有 guid 时用音频地址生成稳定 id（同一集两次解析 id 相同）', () {
      const String xml = '''
<?xml version="1.0"?>
<rss version="2.0">
<channel>
<item>
  <title>No guid here</title>
  <link>https://example.com/noguid</link>
  <enclosure url="https://cdn.example.com/noguid.mp3" type="audio/mpeg"/>
</item>
</channel>
</rss>''';
      final String a = ListeningCatalog.episodesFrom(xml, sourceId: 'x').single.id;
      final String b = ListeningCatalog.episodesFrom(xml, sourceId: 'x').single.id;
      expect(a, b);
      expect(a.startsWith('audio_'), isTrue);
    });

    test('难度档的人话', () {
      expect(ListeningCatalog.levelLabel(1), contains('入门'));
      expect(ListeningCatalog.levelLabel(3), contains('适中'));
      expect(ListeningCatalog.levelLabel(5), contains('挑战'));
    });
  });

  group('用户自加订阅源', () {
    test('地址校验给人话：空 / 非 http / 重复', () {
      expect(ListeningSources.validateUrl(''), isNotNull);
      expect(ListeningSources.validateUrl('ftp://a.com/feed'), isNotNull);
      expect(ListeningSources.validateUrl('not a url'), isNotNull);
      expect(
        ListeningSources.validateUrl(ListeningSources.presets.first.feedUrl),
        isNotNull,
        reason: '预置源不该被重复添加',
      );
      expect(ListeningSources.validateUrl('https://example.com/rss.xml'), isNull);
    });

    test('加了能读到、排在预置源前面、能删', () async {
      const String url = 'https://example.com/my-feed.xml';
      expect(await ListeningSources.addUser(url, label: '我的源'), isNull);

      final List<ListeningSource> all = ListeningSources.all();
      expect(all.first.label, '我的源', reason: '用户自己加的要排最前');
      expect(all.length, ListeningSources.presets.length + 1);

      expect(await ListeningSources.addUser(url), isNotNull, reason: '不能重复加');

      await ListeningSources.removeUser(ListeningSources.userIdFor(url));
      expect(ListeningSources.userSources(), isEmpty);
      expect(ListeningSources.all().length, ListeningSources.presets.length);
    });

    test('坏数据不崩：存了不是 Map 的垃圾就当没加', () async {
      await Hive.box(AppConstants.hiveBoxSettings)
          .put(ListeningSources.hiveKeyUser, <Object?>['垃圾', 42, null]);
      expect(ListeningSources.userSources(), isEmpty);
    });
  });

  group('进度与收藏（Hive，不碰 DB）', () {
    ListeningEpisode ep() => const ListeningEpisode(
          id: 'ep-1',
          sourceId: 'npr_life_kit',
          title: 'How to sleep better',
          audioUrl: 'https://cdn.example.com/ep1.mp3',
        );

    test('存进度 → 读回来 → 「继续听」拿得到 → 清掉', () async {
      await ListeningStore.saveProgress(
        episode: ep(),
        position: const Duration(minutes: 3, seconds: 20),
      );
      final ListeningProgress? p = ListeningStore.progressOf('ep-1');
      expect(p, isNotNull);
      expect(p!.position, const Duration(minutes: 3, seconds: 20));
      expect(ListeningStore.latestUnfinished()?.episodeId, 'ep-1');

      await ListeningStore.clearProgress('ep-1');
      expect(ListeningStore.progressOf('ep-1'), isNull);
      expect(ListeningStore.latestUnfinished(), isNull);
    });

    test('听完的集不再出现在「继续听」，但会计入听完数', () async {
      await ListeningStore.saveProgress(
        episode: ep(),
        position: const Duration(minutes: 12),
        finished: true,
      );
      expect(ListeningStore.latestUnfinished(), isNull);
      expect(ListeningStore.finishedCount(), 1);
    });

    test('收藏 ⇄ 取消收藏，且 isSaved 跟着变', () async {
      expect(ListeningStore.isSaved('ep-1'), isFalse);
      expect(await ListeningStore.toggleSaved(ep()), isTrue);
      expect(ListeningStore.isSaved('ep-1'), isTrue);
      expect(ListeningStore.saved().single.title, 'How to sleep better');
      expect(await ListeningStore.toggleSaved(ep()), isFalse);
      expect(ListeningStore.saved(), isEmpty);
    });
  });
}
