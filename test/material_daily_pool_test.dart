import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/feed_parser.dart';
import 'package:readflow/services/material_daily.dart';
import 'package:readflow/services/material_daily_pool.dart';
import 'package:readflow/services/material_hide_ledger.dart';
import 'package:readflow/services/material_library.dart';
import 'package:readflow/services/material_need.dart';
import 'package:readflow/services/material_prefs.dart';
import 'package:readflow/services/material_source.dart';

/// 今日精读**候选池**纯函数契约（v2.39）：
/// ① 多源并发拉取 + 单源失败静默 + 最新在前 + 无时间排后 + 封顶 20；
/// ② 书库兜底语义（未读完才收、读过/入库、来源名、真实认知率）；
/// ③ 编排：公开源有结果时在前、全失败才让书库上前；隐藏两边都剔；上次首屏后移；
/// ④ 拼池去重/上限；⑤ 推荐理由只用真实依据；⑥ 源清单都是实测可达源。

ShelfItem _shelf(
  int id,
  String title, {
  String kind = 'news',
  String source = 'npr',
  String origin = 'feed',
  String titleCn = '',
  String cefr = 'B2',
  double? coverage = 0.95,
  int wordCount = 900,
  int estMinutes = 5,
  double percent = 0,
  int minutesRead = 0,
  bool finished = false,
  String url = '',
  DateTime? updatedAt,
}) =>
    ShelfItem(
      id: id,
      title: title,
      titleCn: titleCn,
      kind: kind,
      source: source,
      origin: origin,
      cefr: cefr,
      wordCount: wordCount,
      coverage: coverage,
      estMinutes: estMinutes,
      percent: percent,
      minutesRead: minutesRead,
      pickedWords: 0,
      url: url,
      finished: finished,
      updatedAt: updatedAt,
    );

FeedItem _feed(String title, String link, {String? published, String? image}) =>
    FeedItem(
      title: title,
      link: link,
      published: published,
      imageUrl: image,
    );

String _keyOf(MaterialHubDaily d) =>
    materialHideKey(url: d.url, materialId: d.materialId);

MaterialHubDaily _pub(String t, String u, {DateTime? at}) => MaterialHubDaily(
      title: t,
      url: u,
      sourceId: 'npr',
      publishedAt: at ?? DateTime(2026, 12, 16, 8),
    );

MaterialHubDaily _shelfCand(int id, String t) =>
    MaterialHubDaily(materialId: id, title: t, fromShelf: true);

void main() {
  group('多源候选池（并发 + 失败静默 + 排序 + 封顶）', () {
    test('两个源各返回带 published 的条目 → 最新在前、sourceId 正确', () async {
      final Future<List<FeedItem>> Function(String, {int limit}) fake =
          (String id, {int limit = 4}) async {
        if (id == 'npr') {
          return <FeedItem>[
            _feed('NPR older', 'https://npr.org/old',
                published: 'Mon, 14 Dec 2026 08:00:00 +0000'),
            _feed('NPR newest', 'https://npr.org/new',
                published: 'Wed, 16 Dec 2026 00:30:00 +0000'),
          ];
        }
        if (id == 'nasa') {
          return <FeedItem>[
            _feed('NASA middle', 'https://nasa.gov/mid',
                published: 'Tue, 15 Dec 2026 12:00:00 +0000'),
            _feed('NASA no date', 'https://nasa.gov/nodate'),
          ];
        }
        return const <FeedItem>[];
      };
      final MaterialDailyFetchResult r = await fetchMaterialDailyPool(
        listItems: fake,
        sourceIds: const <String>['npr', 'nasa'],
      );
      expect(r.hasPublic, isTrue);
      expect(r.okSources, <String>['npr', 'nasa']);
      expect(r.failedSources, isEmpty);
      final titles = r.publicItems.map((d) => d.title).toList();
      // 本地时区（Asia/Shanghai）下：16 日 00:30Z → 08:30；15 日 12:00Z → 20:00；
      // 14 日 08:00Z → 16:00 —— 所以 NASA middle 比 NPR older 新。
      expect(titles, <String>['NPR newest', 'NASA middle', 'NPR older', 'NASA no date']);
      expect(r.publicItems.first.sourceId, 'npr');
      expect(r.publicItems[1].sourceId, 'nasa');
      expect(r.publicItems[1].publishedAt, isNotNull);
      expect(r.publicItems[3].publishedAt, isNull, reason: '没有发布时间的排最后');
    });

    test('单源报错 / 超时被静默跳过，不拖垮其它源；失败源如实记下', () async {
      Future<List<FeedItem>> Function(String, {int limit}) fake =
          (String id, {int limit = 4}) async {
        if (id == 'npr') {
          return <FeedItem>[
            _feed('Good', 'https://npr.org/good',
                published: 'Wed, 16 Dec 2026 01:00:00 +0000'),
          ];
        }
        if (id == 'nasa') throw Exception('network down');
        if (id == 'arxiv') return Completer<List<FeedItem>>().future; // 永不返回
        return <FeedItem>[];
      };
      final MaterialDailyFetchResult r = await fetchMaterialDailyPool(
        listItems: fake,
        sourceIds: const <String>['npr', 'nasa', 'arxiv', 'gutenberg'],
        sourceTimeout: const Duration(milliseconds: 80),
      );
      expect(r.publicItems.map((d) => d.title), <String>['Good']);
      expect(r.okSources, containsAll(<String>['npr', 'gutenberg']));
      expect(r.failedSources, containsAll(<String>['nasa', 'arxiv']));
    });

    test('全部源失败 → 空结果（调用方保留旧缓存/回退书架）', () async {
      Future<List<FeedItem>> Function(String, {int limit}) fake =
          (String id, {int limit = 4}) async => throw Exception('offline');
      final MaterialDailyFetchResult r = await fetchMaterialDailyPool(
        listItems: fake,
        sourceIds: const <String>['npr', 'nasa'],
      );
      expect(r.hasPublic, isFalse);
      expect(r.failedSources, <String>['npr', 'nasa']);
    });

    test('每源 limit 透传、同链接/同标题去重、总量封顶 20', () async {
      final Map<String, int> limits = <String, int>{};
      Future<List<FeedItem>> Function(String, {int limit}) fake =
          (String id, {int limit = 4}) async {
        limits[id] = limit;
        return <FeedItem>[
          for (int i = 0; i < 6; i++)
            _feed('$id story $i', 'https://example.com/$id/$i',
                published: 'Wed, 16 Dec 2026 0${i % 9}:00:00 +0000'),
          // 同一篇被两个源都收到（标题相同）→ 去重
          _feed('Shared story', 'https://example.com/$id/shared',
              published: 'Wed, 16 Dec 2026 07:00:00 +0000'),
        ];
      };
      final MaterialDailyFetchResult r = await fetchMaterialDailyPool(
        listItems: fake,
        sourceIds: const <String>['npr', 'nasa', 'sciencedaily', 'gutenberg', 'arxiv'],
      );
      expect(limits.values.every((v) => v == kMaterialDailyPerSourceLimit), isTrue);
      expect(r.publicItems.length, kMaterialDailyPublicCap);
      final shared = r.publicItems.where((d) => d.title == 'Shared story').length;
      expect(shared, 1, reason: '同标题只留一条');
      final keys = r.publicItems.map((d) => d.identityKey).toSet();
      expect(keys.length, r.publicItems.length, reason: '候选身份不重复');
    });
  });

  group('书库兜底候选（未读完才收；读过/入库语义）', () {
    test('按需求排好序的 shelf 里取未读完前 4 篇；已读完/超上限跳过', () {
      final DateTime readAt = DateTime(2026, 12, 13, 21, 0);
      final List<MaterialHubDaily> out = buildMaterialDailyShelfCandidates(
        need: const MaterialNeed(
          band: MaterialBand.i10,
          goals: <String>['四六级'],
          kinds: <String>{'news'},
        ),
        shelf: <ShelfItem>[
          _shelf(1, 'Finished one', finished: true),
          _shelf(2, 'In progress', titleCn: '读了一半', percent: 40, minutesRead: 8, updatedAt: readAt),
          _shelf(3, 'Fresh import', origin: 'import', titleCn: '', updatedAt: DateTime(2026, 12, 15, 9)),
          _shelf(4, 'Book', kind: 'book', source: 'gutenberg', cefr: 'C1', coverage: null, updatedAt: null),
          _shelf(5, 'Fifth', url: 'https://x/5', updatedAt: DateTime(2026, 12, 10)),
          _shelf(6, 'Sixth', url: 'https://x/6', updatedAt: DateTime(2026, 12, 9)),
        ],
        limit: 4,
      );
      expect(out.length, 4);
      // 1) 读了一半：显示中文标题 + 真实认知率 + "读过" + 书库 id
      final a = out.first;
      expect(a.materialId, 2);
      expect(a.title, '读了一半');
      expect(a.titleCn, 'In progress');
      expect(a.fromShelf, isTrue);
      expect(a.publishedAt, isNull);
      expect(a.activityAt, readAt);
      expect(a.started, isTrue);
      expect(a.knownPercent, 95);
      expect(a.levelLabel, 'Lv7');
      expect(a.sourceLabel, 'NPR News', reason: '源 id 要翻成用户看得懂的名字');
      expect(a.adviceLine, contains('B2'));
      expect(a.reason, contains('四六级'));
      // 2) 导入的新材料：来源 = 导入；没读过 = 入库
      expect(out[1].sourceLabel, '导入');
      expect(out[1].started, isFalse);
      expect(out[1].activityAt, DateTime(2026, 12, 15, 9));
      // 3) 公版书：覆盖率为空 → 不给假的已知百分比
      expect(out[2].kind, 'book');
      expect(out[2].knownPercent, isNull);
      expect(out[2].adviceLine, '');
      // 4) 已读完那条没进来
      expect(out.map((d) => d.title), isNot(contains('Finished one')));
    });

    test('自定义来源/无来源：manual → 材料库；未知源 id 原样给', () {
      final out = buildMaterialDailyShelfCandidates(
        shelf: <ShelfItem>[
          _shelf(1, 'Pasted', source: 'manual', origin: 'import'),
          _shelf(2, 'Unknown', source: 'weird_source'),
        ],
      );
      expect(out[0].sourceLabel, '导入');
      expect(out[1].sourceLabel, 'weird_source');
    });
  });

  group('候选池编排（公开源在前；全失败书库才上前）', () {
    final DateTime day = DateTime(2026, 12, 16);

    test('公开源有结果 → 公开源全部排在书库前；隐藏条目两边都剔', () {
      final out = arrangeMaterialDailyPool(
        publicItems: <MaterialHubDaily>[_pub('P1', 'https://x/p1'), _pub('P2', 'https://x/p2')],
        shelfItems: <MaterialHubDaily>[_shelfCand(1, 'S1'), _shelfCand(2, 'S2')],
        day: day,
        hiddenKeys: <String>{materialHideKey(url: 'https://x/p1'), materialHideKey(url: '', materialId: 1)},
        lastTopKeys: const <String>{},
        keyOf: _keyOf,
      );
      expect(out.map((d) => d.title).toList(), <String>['P2', 'S2']);
    });

    test('公开源全失败（空）→ 书库上前当兜底', () {
      final out = arrangeMaterialDailyPool(
        publicItems: const <MaterialHubDaily>[],
        shelfItems: <MaterialHubDaily>[_shelfCand(1, 'S1'), _shelfCand(2, 'S2')],
        day: day,
        hiddenKeys: const <String>{},
        lastTopKeys: const <String>{},
        keyOf: _keyOf,
      );
      expect(out.length, 2);
      expect(out.every((d) => d.fromShelf), isTrue);
    });

    test('上次首屏给过的排后面（同一天内顺序稳定）', () {
      final List<MaterialHubDaily> pubs = <MaterialHubDaily>[
        for (int i = 0; i < 5; i++) _pub('P$i', 'https://x/p$i'),
      ];
      final first = arrangeMaterialDailyPool(
        publicItems: pubs,
        shelfItems: const <MaterialHubDaily>[],
        day: day,
        hiddenKeys: const <String>{},
        lastTopKeys: const <String>{},
        keyOf: _keyOf,
      );
      final again = arrangeMaterialDailyPool(
        publicItems: pubs,
        shelfItems: const <MaterialHubDaily>[],
        day: day,
        hiddenKeys: const <String>{},
        lastTopKeys: const <String>{},
        keyOf: _keyOf,
      );
      expect(again.map((d) => d.title), first.map((d) => d.title));
      final top3 = first.take(3).map(_keyOf).toSet();
      final next = arrangeMaterialDailyPool(
        publicItems: pubs,
        shelfItems: const <MaterialHubDaily>[],
        day: day,
        hiddenKeys: const <String>{},
        lastTopKeys: top3,
        keyOf: _keyOf,
      );
      expect(top3.contains(_keyOf(next.first)), isFalse, reason: '首屏优先给上次没给过的');
    });
  });

  group('buildMaterialDailyPool 去重 / 上限', () {
    test('公开源在前、书库在后，按 url/标题去重，总数不超 24', () {
      final pub = <MaterialHubDaily>[
        for (int i = 0; i < 22; i++)
          MaterialHubDaily(title: 'P$i', url: 'https://x/p$i', sourceId: 'npr'),
      ];
      final shelf = <MaterialHubDaily>[
        for (int i = 0; i < 4; i++)
          MaterialHubDaily(materialId: i, title: 'S$i', fromShelf: true),
        MaterialHubDaily(materialId: 99, title: 'P0', url: 'https://x/p0'),
      ];
      final pool = buildMaterialDailyPool(publicItems: pub, shelfItems: shelf);
      expect(pool.length, kMaterialDailyPoolCap);
      expect(pool.take(20).every((d) => !d.fromShelf), isTrue);
      expect(pool.where((d) => d.fromShelf).length, 4);
      expect(pool.where((d) => d.title == 'P0').length, 1, reason: '重复标题只留一条');
    });
  });

  group('推荐理由只给真实依据', () {
    test('有目标/形式偏好就写出来；什么都没有才给默认话术', () {
      final need = const MaterialNeed(
        band: MaterialBand.i10,
        goals: <String>['四六级'],
        kinds: <String>{'news'},
      );
      final r = materialDailyReasonFor(need: need);
      expect(r, contains('四六级'));
      expect(r, contains('外刊'));
      final fallback = materialDailyReasonFor();
      expect(fallback, contains('公开源'));
      final shelfFallback = materialDailyReasonFor(fromShelf: true);
      expect(shelfFallback, contains('材料库'));
    });

    test('书库有真实认知率：落在档位就说落在档位，不在就如实说候选有限', () {
      final inBand = materialDailyReasonFor(
        need: const MaterialNeed(band: MaterialBand.i10),
        coverage: 0.95,
        fromShelf: true,
      );
      expect(inBand, contains('正好落在你选的'));
      final outBand = materialDailyReasonFor(
        need: const MaterialNeed(band: MaterialBand.i10),
        coverage: 0.70,
        fromShelf: true,
      );
      expect(outBand, contains('不在你选的'));
    });
  });

  test('公开源实测可达清单与默认源一致（防止配错源）', () {
    expect(kMaterialDailySourceIds, containsAll(<String>['npr', 'nasa', 'sciencedaily', 'gutenberg', 'arxiv']));
    for (final String id in kMaterialDailySourceIds) {
      expect(MaterialSourceService.measuredReachable.contains(id), isTrue, reason: id);
      expect(MaterialSourceService.sourceOf(id), isNotNull, reason: id);
    }
    expect(MaterialSourceService.defaultSourceId, kMaterialDailyDefaultSourceId);
  });
}
