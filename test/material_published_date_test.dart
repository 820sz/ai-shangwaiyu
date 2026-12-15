import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/config/theme.dart';
import 'package:readflow/services/feed_parser.dart';
import 'package:readflow/services/material_channel.dart';
import 'package:readflow/services/material_discovery.dart';
import 'package:readflow/services/original_search.dart';
import 'package:readflow/widgets/material_result_list.dart';

/// v2.39「搜索材料没有发布时间」全链路：
/// RSS/Atom 原始字符串 → `OriginalHit.date` → 公开源 `DiscoveredCandidate.date`
/// → `MaterialResultItem.date` → 快照往返保留 → 卡片上找得到统一口径的日期文案；
/// 没有发布时间的条目保持 null，卡片不出现空 tag / 空占位。
void main() {
  setUp(() {
    MaterialCoverProbeCache.debugReset();
    MaterialCoverProbeCache.debugOverride = (_) async => null;
  });
  tearDown(MaterialCoverProbeCache.debugReset);

  group('RSS/Atom → OriginalHit.date', () {
    test('RSS 2.0 的 RFC822 pubDate 解析成 DateTime（不再丢日期）', () {
      const FeedItem item = FeedItem(
        title: 'Climate report',
        link: 'https://example.com/npr/climate',
        summary: 'summary',
        published: 'Mon, 15 Dec 2026 10:00:00 +0800',
        imageUrl: 'https://cdn.example.com/cover.jpg',
      );
      final OriginalHit hit = OriginalSearch.hitFromFeedItem(
        item,
        sourceId: 'npr',
        sourceLabel: 'NPR',
      );
      expect(hit.title, 'Climate report');
      expect(hit.url, 'https://example.com/npr/climate');
      expect(hit.imageUrl, 'https://cdn.example.com/cover.jpg');
      // 2026-12-15 10:00 +08:00 == 02:00 UTC
      expect(hit.date, isNotNull);
      expect(hit.date!.toUtc(), DateTime.utc(2026, 12, 15, 2));
      // 原始 RFC822 串不再塞进摘要里（日期有了独立字段）
      expect(hit.note, isNot(contains('Mon,')));
      expect(hit.note, contains('NPR'));
    });

    test('Atom 的 ISO8601 published 也能解析', () {
      const FeedItem item = FeedItem(
        title: 'T',
        link: 'https://example.com/t',
        published: '2026-12-15T10:00:00Z',
      );
      final OriginalHit hit =
          OriginalSearch.hitFromFeedItem(item, sourceId: 'npr', sourceLabel: 'NPR');
      expect(hit.date!.toUtc(), DateTime.utc(2026, 12, 15, 10));
    });

    test('没有/解析不了发布时间 → date 保持 null（不编造）', () {
      for (final String? raw in <String?>[null, '', '最新', 'Mon, 99 Foo 2026']) {
        final OriginalHit hit = OriginalSearch.hitFromFeedItem(
          FeedItem(title: 'T', link: 'https://example.com/t', published: raw),
          sourceId: 'npr',
          sourceLabel: 'NPR',
        );
        expect(hit.date, isNull, reason: 'published=$raw 不该编一个日期');
      }
    });
  });

  group('公开源解析器也带发布时间（能拿到就带上、拿不到保持 null）', () {
    test('arXiv Atom 的 <published> → OriginalHit.date', () {
      const String feed = '''
<feed xmlns="http://www.w3.org/2005/Atom">
  <entry>
    <id>http://arxiv.org/abs/2612.00001v1</id>
    <title>Language Learning with Models</title>
    <published>2026-12-15T18:30:00Z</published>
    <summary>We study how learners use models.</summary>
  </entry>
</feed>
''';
      final List<OriginalHit> hits = OriginalSearch.parseArxivFeed(feed);
      expect(hits, hasLength(1));
      expect(hits.single.date!.toUtc(), DateTime.utc(2026, 12, 15, 18, 30));
    });

    test('arXiv 条目缺 <published> → date 为 null', () {
      const String feed =
          '<feed><entry><id>http://arxiv.org/abs/1</id><title>T</title></entry></feed>';
      expect(OriginalSearch.parseArxivFeed(feed).single.date, isNull);
    });

    test('Gutenberg 检索页没有发布时间 → 不编造（date 为 null）', () {
      const String html = '''
<li class="booklink"><a href="/ebooks/1342">
  <span class="title">Pride and Prejudice</span>
  <span class="subtitle">Austen, Jane</span>
</a></li>
''';
      final OriginalHit hit = OriginalSearch.parseGutenbergSearchPage(html).single;
      expect(hit.date, isNull);
    });
  });

  group('OriginalHit.date → DiscoveredCandidate.date → MaterialResultItem.date', () {
    final DateTime published = DateTime(2026, 12, 13, 9, 30);

    OriginalHit hit({DateTime? date}) => OriginalHit(
          sourceId: 'npr',
          sourceId2: 'https://example.com/a',
          title: 'The Science of Sleep',
          url: 'https://example.com/a',
          note: 'NPR',
          imageUrl: 'https://cdn.example.com/a.jpg',
          date: date,
        );

    test('公开源候选映射带上发布时间（candidateFromOriginalHit）', () {
      final DiscoveredCandidate c = candidateFromOriginalHit(hit(date: published));
      expect(c.date, published);
      expect(c.title, 'The Science of Sleep');
      expect(c.url, 'https://example.com/a');
      expect(c.sourceLabel, isNotEmpty);
      expect(c.imageUrl, 'https://cdn.example.com/a.jpg');
      // toMap 也带 date（之前漏了它，从 map 造卡片会丢日期）
      expect(c.toMap()['date'], published.toIso8601String());
      // 没有发布时间的条目：date 仍是 null
      expect(candidateFromOriginalHit(hit()).date, isNull);
    });

    test('候选 → MaterialResultItem：date 原样保留；卡片上用统一口径显示', () {
      final DiscoveredCandidate c = candidateFromOriginalHit(hit(date: published));
      final MaterialResultItem item = MaterialResultItem.fromCandidate(c, seq: 0);
      expect(item.date, published);
      final String expected = materialResultFormatDay(published);
      expect(expected, isNotEmpty);
      // 一条"无日期"的候选同样不编日期
      final MaterialResultItem noDate =
          MaterialResultItem.fromCandidate(candidateFromOriginalHit(hit()), seq: 1);
      expect(noDate.date, isNull);
    });

    test('快照往返保留日期（Date→ISO→Hive 快照 JSON→Date）', () {
      final MaterialResultItem item = MaterialResultItem.fromCandidate(
        candidateFromOriginalHit(hit(date: published)),
        seq: 0,
      );
      final Map<String, Object?> map = item.toSnapshotMap();
      expect(map['date'], published.toIso8601String());
      // 走真实快照解析（Hive 里存的是 JSON 字符串）
      final ChannelRunSnapshot? snap = channelSnapshotFromJson(<String, Object?>{
        'items': <Object?>[map],
        'updated_at': DateTime(2026, 12, 16, 1).toIso8601String(),
      });
      expect(snap, isNotNull);
      expect(snap!.items.single['date'], published.toIso8601String());
      final MaterialResultItem? restored =
          MaterialResultItem.fromSnapshot(snap.items.single, seq: 0);
      expect(restored, isNotNull);
      expect(restored!.date, published);
    });

    test('无日期的快照条目往返后仍是 null（不凭空补日期）', () {
      final MaterialResultItem item = MaterialResultItem.fromCandidate(
        candidateFromOriginalHit(hit()),
        seq: 0,
      );
      final Map<String, Object?> map = item.toSnapshotMap();
      expect(map['date'], isNull);
      // 读侧：date 为 null / 缺键 / 脏值都不抛、保持 null
      for (final Object? raw in <Object?>[null, '', '不是时间']) {
        final MaterialResultItem? restored = MaterialResultItem.fromSnapshot(
          <String, Object?>{'title': 'T', 'url': 'https://example.com/t', 'date': raw},
          seq: 0,
        );
        expect(restored, isNotNull);
        expect(restored!.date, isNull);
      }
    });
  });

  group('卡片上找得到日期文案（有日期显示、无日期不留空）', () {
    Future<void> pumpCard(
      WidgetTester tester, {
      required DateTime? date,
      String title = 'The Science of Sleep',
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: SingleChildScrollView(
              child: MaterialResultCard(
                title: title,
                url: 'https://example.com/a',
                sourceLabel: 'NPR News',
                kind: 'news',
                snippet: '睡眠如何巩固记忆:来自神经科学的最新证据。',
                date: date,
                enableLazyCoverFetch: false,
                onRead: () {},
                onSave: () {},
                onOpenOriginal: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('2 天前发布的条目：卡片元信息行显示「2 天前」', (tester) async {
      final DateTime d = DateTime.now().subtract(const Duration(days: 2));
      await pumpCard(tester, date: d);
      expect(find.text(materialResultFormatDay(d)), findsOneWidget);
      expect(find.text('2 天前'), findsOneWidget);
      expect(find.byIcon(Icons.schedule_rounded), findsOneWidget);
      // 来源/类型仍在同一行元信息里
      expect(find.text('NPR News'), findsOneWidget);
      expect(find.text('外刊/新闻'), findsOneWidget);
    });

    testWidgets('今天发布的条目显示「今天」', (tester) async {
      await pumpCard(tester, date: DateTime.now());
      expect(find.text('今天'), findsOneWidget);
    });

    testWidgets('无日期条目：不出现日期文案、不出现时钟图标、不出现空 tag', (tester) async {
      await pumpCard(tester, date: null);
      expect(find.byIcon(Icons.schedule_rounded), findsNothing);
      expect(find.text('今天'), findsNothing);
      expect(find.text('昨天'), findsNothing);
      expect(find.textContaining('天前'), findsNothing);
      // 不能出现空的日期占位（只有来源与类型之间的 1 个分隔点）
      expect(find.text('·'), findsOneWidget);
      // 其它元信息照常
      expect(find.text('NPR News'), findsOneWidget);
      expect(find.text('外刊/新闻'), findsOneWidget);
    });
  });
}
