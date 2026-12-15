import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/feed_date.dart';
import 'package:readflow/services/feed_parser.dart';
import 'package:readflow/services/material_daily.dart';
import 'package:readflow/services/material_daily_cache.dart';
import 'package:readflow/services/material_daily_pool.dart';
import 'package:readflow/services/material_hide_ledger.dart';
import 'package:readflow/services/material_library.dart';

/// 今日精读数据层（v2.39）**模型与时间口径**契约：
/// ① 发布时间从 RSS 字符串解析成本地时间、进 `publishedAt`；
/// ② 卡片时间文案：公开源"发布"、书库"读过/入库"；
/// ③ 日期口径（今天 / 昨天 / N 天前 / MM-DD / YYYY-MM-DD）与"更新于 / 上次更新"；
/// ④ 打开参数不再写死 npr；⑤ 同一批判断；⑥ 缓存 TTL 纯函数。
///
/// 候选池/书库兜底/编排的纯函数在 `material_daily_pool_test.dart`；
/// Hive 缓存往返在 `material_daily_cache_test.dart`。

FeedItem _feed(String title, String link, {String? published}) =>
    FeedItem(title: title, link: link, published: published);

String _keyOf(MaterialHubDaily d) =>
    materialHideKey(url: d.url, materialId: d.materialId);

void main() {
  group('发布时间（parseFeedPublished → MaterialHubDaily.publishedAt）', () {
    test('RSS 2.0 的 RFC 822 时间解析成本地时区，且带上 sourceId / 来源名', () {
      const String raw = 'Mon, 15 Dec 2026 10:00:00 +0000';
      final MaterialHubDaily d = materialDailyFromFeedItem(
        sourceId: 'nasa',
        item: _feed('Artemis rehearsal', 'https://www.nasa.gov/a', published: raw),
      );
      expect(d.publishedAt, isNotNull);
      expect(d.publishedAt, parseFeedPublished(raw));
      expect(d.publishedAt!.isUtc, isFalse, reason: '统一按本地时区展示"今天/昨天"');
      expect(d.sourceId, 'nasa');
      expect(d.sourceLabel, 'NASA 新闻');
      expect(d.kind, 'news');
      expect(d.url, 'https://www.nasa.gov/a');
      expect(d.fromShelf, isFalse);
      expect(d.materialId, isNull);
    });

    test('Atom 的 ISO 8601 也认；解析不了保持 null（不编造时间）', () {
      final a = materialDailyFromFeedItem(
        sourceId: 'npr',
        item: _feed('Atom item', 'https://www.npr.org/b', published: '2026-12-15T10:00:00Z'),
      );
      expect(a.publishedAt, isNotNull);
      final b = materialDailyFromFeedItem(
        sourceId: 'npr',
        item: _feed('No date', 'https://www.npr.org/c', published: 'not a date'),
      );
      expect(b.publishedAt, isNull);
      final c = materialDailyFromFeedItem(
        sourceId: 'npr',
        item: _feed('Missing date', 'https://www.npr.org/d'),
      );
      expect(c.publishedAt, isNull);
    });

    test('卡片时间文案：公开源说"发布"，书库说"读过/入库"', () {
      final DateTime now = DateTime(2026, 12, 16, 9, 0);
      final pub = materialDailyFromFeedItem(
        sourceId: 'npr',
        item: _feed('A', 'https://x/a', published: '2026-12-16T00:10:00+00:00'),
      );
      expect(materialDailyTimeLabel(pub, now: now), '今天发布');

      final shelfRead = MaterialHubDaily(
        materialId: 1,
        title: 'B',
        fromShelf: true,
        started: true,
        activityAt: DateTime(2026, 12, 13, 20, 0),
      );
      expect(materialDailyTimeLabel(shelfRead, now: now), '3 天前读过');

      final shelfNew = MaterialHubDaily(
        materialId: 2,
        title: 'C',
        fromShelf: true,
        activityAt: DateTime(2026, 12, 15, 8, 0),
      );
      expect(materialDailyTimeLabel(shelfNew, now: now), '昨天入库');

      final noTime = materialDailyFromFeedItem(
        sourceId: 'npr',
        item: _feed('D', 'https://x/d'),
      );
      expect(materialDailyTimeLabel(noTime, now: now), '');
    });

    test('metaLine 也带发布时间 / 最近活动（长按预览直接用）', () {
      final now = DateTime(2026, 12, 16, 9, 0);
      final pub = MaterialHubDaily(
        title: 'A',
        url: 'https://x/a',
        wordCount: 1010,
        estMinutes: 6,
        levelLabel: 'Lv8',
        publishedAt: DateTime(2026, 12, 16, 8, 0),
      );
      expect(pub.metaLineWith(now: now), startsWith('今天发布 · '));
      expect(pub.metaLineWith(now: now), contains('1010 词'));
      final shelf = MaterialHubDaily(
        materialId: 1,
        title: 'B',
        fromShelf: true,
        started: true,
        activityAt: DateTime(2026, 12, 13, 20, 0),
      );
      expect(shelf.metaLineWith(now: now), startsWith('3 天前读过'));
    });
  });

  group('日期口径（今天 / 昨天 / N 天前 / MM-DD / YYYY-MM-DD）', () {
    final DateTime now = DateTime(2026, 12, 16, 9, 0);

    test('今天 / 昨天 / N 天前', () {
      expect(materialDailyFormatDay(DateTime(2026, 12, 16, 0, 1), now: now), '今天');
      expect(materialDailyFormatDay(DateTime(2026, 12, 15, 23, 59), now: now), '昨天');
      expect(materialDailyFormatDay(DateTime(2026, 12, 14, 8), now: now), '2 天前');
      expect(materialDailyFormatDay(DateTime(2026, 12, 10, 8), now: now), '6 天前');
    });

    test('7 天及以上：同年 MM-DD、跨年 YYYY-MM-DD；未来时间与频道页同口径给 MM-DD', () {
      expect(materialDailyFormatDay(DateTime(2026, 12, 9, 8), now: now), '12-09');
      expect(materialDailyFormatDay(DateTime(2025, 12, 31, 8), now: now), '2025-12-31');
      // 与 materialResultFormatDay 逐分支一致（源站时钟偏差的未来时间 → 同年 MM-DD）
      expect(materialDailyFormatDay(DateTime(2026, 12, 17, 8), now: now), '12-17');
    });

    test('页头日期行带星期', () {
      expect(materialDailyDateLine(DateTime(2026, 12, 16)), '12 月 16 日 · 周三');
    });
  });

  group('「更新于 / 上次更新」如实口径', () {
    final DateTime now = DateTime(2026, 12, 16, 9, 0);

    test('新鲜同日 → 当日日期 + 更新于 HH:mm', () {
      expect(
        materialDailyUpdatedLabel(
          updatedAt: DateTime(2026, 12, 16, 8, 30),
          now: now,
        ),
        '12 月 16 日 · 更新于 08:30',
      );
    });

    test('过期/失败 → 上次更新（同日只给 HH:mm，跨日带 MM-DD）', () {
      expect(
        materialDailyUpdatedLabel(
          updatedAt: DateTime(2026, 12, 16, 8, 30),
          stale: true,
          now: now,
        ),
        '上次更新 · 08:30',
      );
      expect(
        materialDailyUpdatedLabel(
          updatedAt: DateTime(2026, 12, 15, 22, 3),
          stale: true,
          now: now,
        ),
        '上次更新 · 12-15 22:03',
      );
    });

    test('正在更新 / 从没拉到过', () {
      expect(
        materialDailyUpdatedLabel(
          updatedAt: DateTime(2026, 12, 16, 8, 30),
          stale: true,
          loading: true,
          now: now,
        ),
        '上次更新 · 08:30 · 正在更新中…',
      );
      expect(
        materialDailyUpdatedLabel(loading: true, now: now),
        '正在更新今日精读…',
      );
      expect(
        materialDailyUpdatedLabel(now: now),
        '暂时没连上公开源 · 先看书架里的',
      );
    });
  });

  group('打开参数（_openDaily）：不再写死 npr', () {
    test('公开源条目用 d.sourceId；gutenberg/arxiv 不落到 npr 抓取器', () {
      final g = materialDailyFromFeedItem(
        sourceId: 'gutenberg',
        item: _feed('Pride and Prejudice', 'https://www.gutenberg.org/ebooks/1342',
            published: 'Wed, 16 Dec 2026 03:00:00 +0000'),
      );
      final hit = materialDailyOpenHit(g)!;
      expect(hit.sourceId, 'gutenberg');
      expect(hit.sourceId2, 'https://www.gutenberg.org/ebooks/1342');
      expect(hit.url, 'https://www.gutenberg.org/ebooks/1342');
      expect(hit.title, 'Pride and Prejudice');

      final a = materialDailyFromFeedItem(
        sourceId: 'arxiv',
        item: _feed('A paper', 'https://arxiv.org/abs/2612.00001'),
      );
      expect(materialDailyOpenHit(a)!.sourceId, 'arxiv');
      expect(materialDailyOpenHit(a)!.sourceId, isNot('npr'));
    });

    test('书库条目返回 null（调用方走 materialId 进阅读器）', () {
      final shelf = buildMaterialDailyShelfCandidates(
        shelf: <ShelfItem>[
          ShelfItem(
            id: 7,
            title: 'Book in shelf',
            kind: 'news',
            source: 'npr',
            cefr: 'B2',
            wordCount: 900,
            coverage: 0.95,
            estMinutes: 5,
            percent: 0,
            minutesRead: 0,
            pickedWords: 0,
            url: 'https://x/shelf',
          ),
        ],
      ).single;
      expect(materialDailyOpenHit(shelf), isNull);
    });

    test('没有 URL 的公开源条目打不开；sourceId 缺失时兜底 npr（兼容旧缓存）', () {
      expect(materialDailyOpenHit(const MaterialHubDaily(title: 'No url')), isNull);
      final legacy = materialDailyOpenHit(const MaterialHubDaily(
        title: 'Legacy',
        url: 'https://example.com/legacy',
        sourceId: '',
      ));
      expect(legacy, isNotNull);
      expect(legacy!.sourceId, 'npr');
    });
  });

  group('同一批判断（「换一批」如实提示用）', () {
    test('utm / 尾斜杠差异算同一批；新标题算新一批', () {
      final a = <MaterialHubDaily>[
        MaterialHubDaily(title: 'A', url: 'https://www.npr.org/story/1'),
      ];
      final same = <MaterialHubDaily>[
        MaterialHubDaily(
          title: 'A',
          url: 'https://www.npr.org/story/1/?utm_source=x',
        ),
      ];
      final diff = <MaterialHubDaily>[
        MaterialHubDaily(title: 'B', url: 'https://www.npr.org/story/2'),
      ];
      expect(materialDailySameBatch(a, same), isTrue);
      expect(materialDailySameBatch(a, diff), isFalse);
    });
  });

  test('缓存 TTL 纯函数（null / 1h / 7h / 跨天 / 边界 6h）', () {
    final DateTime now = DateTime(2026, 12, 16, 10, 0);
    MaterialDailyCache cache({required DateTime fetchedAt, String? day}) => MaterialDailyCache(
          day: day ?? materialDayKey(fetchedAt),
          fetchedAt: fetchedAt,
          items: <MaterialHubDaily>[const MaterialHubDaily(title: 'A', url: 'https://x/a')],
        );
    expect(materialDailyCacheIsStale(null, now: now), isTrue);
    expect(materialDailyCacheIsStale(cache(fetchedAt: now.subtract(const Duration(hours: 1))), now: now), isFalse);
    expect(materialDailyCacheIsStale(cache(fetchedAt: now.subtract(const Duration(hours: 7))), now: now), isTrue);
    expect(materialDailyCacheIsStale(cache(fetchedAt: now.subtract(const Duration(hours: 6))), now: now), isFalse);
    // 跨天：只过了 10 分钟也算过期
    final yesterday = DateTime(2026, 12, 15, 23, 50);
    expect(materialDailyCacheIsStale(cache(fetchedAt: yesterday), now: now), isTrue);
    expect(kMaterialDailyCacheTtl, const Duration(hours: 6));
    // 身份键：归一 url（不含 utm），空 url 退 materialId
    expect(_keyOf(const MaterialHubDaily(title: 'A', url: 'https://www.npr.org/story/1/?utm_source=x')),
        'www.npr.org/story/1');
    expect(_keyOf(const MaterialHubDaily(title: 'B', materialId: 9)), 'id:9');
  });
}
