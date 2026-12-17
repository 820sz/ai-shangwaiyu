import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/services/feed_parser.dart';
import 'package:readflow/services/material_channel.dart';
import 'package:readflow/services/material_cover_backfill.dart'
    show CoverFetchFailure, CoverFetchResult, usableMaterialCoverUrl;
import 'package:readflow/services/material_direction_catalog.dart';
import 'package:readflow/services/material_direction_covers.dart';
import 'package:readflow/services/material_direction_pool.dart';

/// v2.41 封面全链（纯逻辑 + 补抓服务）：
/// 1. feed `imageUrl` → `DirectionArticle.imageUrl`（仅可用 http(s)，拒 data:/javascript:/空格）；
/// 2. `DirectionArticle` → 快照 map（`candidateJsonFromMap` 保留 `imageUrl`）→ JSON →
///    `channelSnapshotFromJson` 仍保留（imageUrl 不丢）；
/// 3. 补抓失败表冷却（24h 页面失败 / 30d 无图）、脏数据容错、上限 300；
/// 4. `MaterialDirectionCoverBackfill.fetchCover`：成功清失败、失败记冷却、冷却内不重复抓。
void main() {
  late Directory hiveDir;

  setUp(() async {
    hiveDir = await Directory.systemTemp.createTemp('hive_cover_241');
    Hive.init(hiveDir.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
  });

  tearDown(() async {
    await MaterialDirectionCoverBackfill.clearAllForTest();
    try {
      await Hive.deleteFromDisk();
    } catch (_) {}
    try {
      if (hiveDir.existsSync()) hiveDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  const String goodUrl =
      'https://www.npr.org/2026/12/16/nx-s1-7777777/space-telescope-catches-a-wandering-black-hole';
  const String goodCover = 'https://media.npr.org/assets/img/2026/12/cover.jpg';

  test('封面地址可用性：只认可用 http(s)；data:/file:/带空格/空串一律不要', () {
    expect(usableMaterialCoverUrl(goodCover), isTrue);
    expect(usableMaterialCoverUrl('http://example.com/a.jpg'), isTrue);
    for (final bad in <String>[
      '',
      '  ',
      'data:image/png;base64,AAAA',
      'file:///C:/cover.jpg',
      'javascript:alert(1)',
      'https://media.npr.org/a b.jpg',
      'ftp://example.com/a.jpg',
    ]) {
      expect(usableMaterialCoverUrl(bad), isFalse, reason: '「$bad」不能当封面');
    }
  });

  test('feed→DirectionArticle：imageUrl 全链保留；坏地址清洗成 null；来源名/发布时间不受影响', () {
    final src = directionSourceOf('npr_science')!;
    DirectionArticle? from(String? imageUrl) => articleFromFeedItem(
          source: src,
          item: FeedItem(
            title: 'Space telescope catches a wandering black hole',
            link: goodUrl,
            published: '2026-12-16T08:00:00Z',
            imageUrl: imageUrl,
          ),
        );
    final ok = from(goodCover);
    expect(ok, isNotNull);
    expect(ok!.imageUrl, goodCover);
    expect(ok.sourceLabel, 'NPR');
    expect(ok.publishedAt, isNotNull);

    expect(from('data:image/png;base64,AAAA')?.imageUrl, isNull);
    expect(from('javascript:alert(1)')?.imageUrl, isNull);
    expect(from(null)?.imageUrl, isNull);
    // `absoluteHttpUrl` 会把空格归一成 %20 → 成为合法 http(s) 地址（可加载）
    expect(from('https://media.npr.org/a b.jpg')?.imageUrl,
        'https://media.npr.org/a%20b.jpg');
    // 协议相对地址补 https 后保留
    expect(from('//media.npr.org/assets/cover.jpg')?.imageUrl,
        'https://media.npr.org/assets/cover.jpg');
  });

  test('快照往返保留 imageUrl（snake_case image_url / 旧无图键容错）', () {
    final map = candidateJsonFromMap(<String, Object?>{
      'title': 'Space telescope catches a wandering black hole',
      'url': goodUrl,
      'sourceLabel': 'NPR',
      'kind': 'news',
      'image_url': goodCover,
      'date': '2026-12-16T08:00:00Z',
      'fromSearchApi': false,
    });
    expect(map, isNotNull);
    expect(map!['imageUrl'], goodCover);
    expect(map['titleCn'], '');
    final snap = ChannelRunSnapshot(
      items: <Map<String, Object?>>[map],
      updatedAt: DateTime(2026, 12, 17, 2),
      schema: kDirectionSnapshotSchema,
    );
    final back = channelSnapshotFromJson(jsonEncode(snap.toJson()))!;
    expect(back.items.single['imageUrl'], goodCover, reason: '快照 JSON 往返不丢封面');
    expect(back.schema, kDirectionSnapshotSchema);

    final legacy = candidateJsonFromMap(<String, Object?>{
      'title': 'An older item without a cover',
      'url': 'https://example.com/news/an-older-item-without-a-cover',
    });
    expect(legacy!['imageUrl'], isNull);
    expect(back.items.single['title'], 'Space telescope catches a wandering black hole');
  });

  test('失败表：冷却口径（页面失败 24h / 页面无图 30d）、脏数据容错、上限 300 留最新', () {
    final now = DateTime(2026, 12, 17, 2);
    final unreachable = DirectionCoverFailure(
      at: now,
      failure: CoverFetchFailure.pageUnreachable,
    );
    expect(unreachable.inCooldown(now.add(const Duration(hours: 23))), isTrue);
    expect(unreachable.inCooldown(now.add(const Duration(hours: 25))), isFalse);
    final noImage = DirectionCoverFailure(
      at: now,
      failure: CoverFetchFailure.pageNoImage,
    );
    expect(noImage.inCooldown(now.add(const Duration(days: 29))), isTrue);
    expect(noImage.inCooldown(now.add(const Duration(days: 31))), isFalse);

    expect(parseDirectionCoverLedger('garbage'), isEmpty);
    expect(parseDirectionCoverLedger(<String, Object?>{
      'a': <String, Object?>{'at': now.millisecondsSinceEpoch, 'reason': 'pageNoImage'},
      'b': <String, Object?>{'at': 'bad'},
      'c': 123,
    }).keys.toList(), <String>['a']);

    final big = <String, DirectionCoverFailure>{
      for (var i = 0; i < 305; i++)
        'k$i': DirectionCoverFailure(
          at: now.add(Duration(minutes: i)),
          failure: CoverFetchFailure.pageUnreachable,
        ),
    };
    final capped = capDirectionCoverLedger(big);
    expect(capped, hasLength(kDirectionCoverFailedMax));
    expect(capped.containsKey('k0'), isFalse, reason: '最旧 5 条被丢');
    expect(capped.containsKey('k4'), isFalse);
    expect(capped.containsKey('k5'), isTrue);
    expect(capped.containsKey('k304'), isTrue);
  });

  group('封面补抓（MaterialDirectionCoverBackfill.fetchCover）', () {
    test('成功：返回可用封面并清失败表；不发第二次', () async {
      var called = 0;
      final out = await MaterialDirectionCoverBackfill.fetchCover(
        goodUrl,
        fetch: (String url) async {
          called++;
          return const CoverFetchResult.found(goodCover);
        },
      );
      expect(out, goodCover);
      expect(called, 1);
      expect(MaterialDirectionCoverBackfill.failureOf(goodUrl), isNull);
    });

    test('失败：记 24h 冷却，冷却内不再抓；过冷却再试成功则清掉失败记录', () async {
      final t0 = DateTime(2026, 12, 17, 2);
      var called = 0;
      var ok = false;
      Future<CoverFetchResult> fetch(String url) async {
        called++;
        return ok
            ? const CoverFetchResult.found(goodCover)
            : const CoverFetchResult.failed(
                CoverFetchFailure.pageUnreachable, 'timeout');
      }

      expect(
        await MaterialDirectionCoverBackfill.fetchCover(goodUrl, fetch: fetch, now: t0),
        isNull,
      );
      expect(called, 1);
      expect(MaterialDirectionCoverBackfill.failureOf(goodUrl)!.failure,
          CoverFetchFailure.pageUnreachable);
      // 1 小时后：冷却中，不再抓
      expect(
        await MaterialDirectionCoverBackfill.fetchCover(
          goodUrl,
          fetch: fetch,
          now: t0.add(const Duration(hours: 1)),
        ),
        isNull,
      );
      expect(called, 1, reason: '24h 冷却内不重复抓');
      // 25 小时后：可重试，这次成功
      ok = true;
      expect(
        await MaterialDirectionCoverBackfill.fetchCover(
          goodUrl,
          fetch: fetch,
          now: t0.add(const Duration(hours: 25)),
        ),
        goodCover,
      );
      expect(called, 2);
      expect(MaterialDirectionCoverBackfill.failureOf(goodUrl), isNull);
    });

    test('页面没有配图：30 天冷却；脏/非 http 地址不调用 fetcher', () async {
      final t0 = DateTime(2026, 12, 17, 2);
      var called = 0;
      Future<CoverFetchResult> fetch(String url) async {
        called++;
        return const CoverFetchResult.failed(
            CoverFetchFailure.pageNoImage, 'no og:image');
      }

      expect(
        await MaterialDirectionCoverBackfill.fetchCover(goodUrl, fetch: fetch, now: t0),
        isNull,
      );
      expect(called, 1);
      // 2 天后仍冷却（30 天）
      expect(
        await MaterialDirectionCoverBackfill.fetchCover(
          goodUrl,
          fetch: fetch,
          now: t0.add(const Duration(days: 2)),
        ),
        isNull,
      );
      expect(called, 1);
      // 31 天后重试
      await MaterialDirectionCoverBackfill.fetchCover(
        goodUrl,
        fetch: fetch,
        now: t0.add(const Duration(days: 31)),
      );
      expect(called, 2);

      expect(
        await MaterialDirectionCoverBackfill.fetchCover(
          'javascript:alert(1)',
          fetch: fetch,
        ),
        isNull,
      );
      expect(called, 2, reason: '非法地址不调用 fetcher');
    });

    test('fetcher 抛异常：不抛、记失败、返回 null', () async {
      final out = await MaterialDirectionCoverBackfill.fetchCover(
        goodUrl,
        fetch: (String url) async => throw StateError('offline'),
      );
      expect(out, isNull);
      expect(MaterialDirectionCoverBackfill.failureOf(goodUrl), isNotNull);
    });
  });
}
