import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/services/material_daily.dart';
import 'package:readflow/services/material_daily_cache.dart';
import 'package:readflow/services/material_hide_ledger.dart';

/// 今日精读缓存（v2.39）：Hive 往返 + 坏数据容错 + 不污染账本。
///
/// 为什么单独测缓存而非只测 TTL 纯函数：用户 2026-12-16 说「每日精读不更新」——
/// 缓存如果读不回来/写不进去，页面就永远走"无缓存→书架兜底"；坏数据如果抛异常，
/// 页面直接打不开。这里钉"写进去的能原样读回来、坏的当没有、清缓存不动账本"。
void main() {
  late Directory hiveDir;

  setUp(() async {
    hiveDir = await Directory.systemTemp.createTemp('rf_daily_cache');
    Hive.init(hiveDir.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
    hiveDir.deleteSync(recursive: true);
  });

  MaterialHubDaily sample({
    String title = 'NPR story',
    DateTime? publishedAt,
    String sourceId = 'npr',
  }) =>
      MaterialHubDaily(
        title: title,
        titleCn: '中文标题',
        sourceLabel: 'NPR News',
        kind: 'news',
        levelLabel: 'Lv7',
        knownPercent: 74,
        wordCount: 1010,
        estMinutes: 6,
        accentLabel: '美音',
        adviceLine: '预计 B1~B2 · 中等',
        estimateNote: '根据来源/类型估算，非精确覆盖率',
        reason: '公开源最新发布的一篇',
        coverUrl: 'https://img.example/a.jpg',
        url: 'https://www.npr.org/story/1',
        publishedAt: publishedAt ?? DateTime(2026, 12, 16, 8, 0),
        sourceId: sourceId,
      );

  test('写进 Hive 再读回来：日期、发布时间、sourceId 全保留', () async {
    final DateTime fetchedAt = DateTime(2026, 12, 16, 8, 30);
    final bool ok = await MaterialDailyStore.write(
      publicItems: <MaterialHubDaily>[
        sample(),
        sample(title: 'NASA story', sourceId: 'nasa'),
      ],
      fetchedAt: fetchedAt,
      now: fetchedAt,
    );
    expect(ok, isTrue);

    final MaterialDailyCache? cache = MaterialDailyStore.read(now: fetchedAt);
    expect(cache, isNotNull);
    expect(cache!.day, materialDayKey(fetchedAt));
    expect(cache.fetchedAt, fetchedAt);
    expect(cache.items.length, 2);
    final MaterialHubDaily a = cache.items.first;
    expect(a.title, 'NPR story');
    expect(a.titleCn, '中文标题');
    expect(a.sourceLabel, 'NPR News');
    expect(a.kind, 'news');
    expect(a.knownPercent, 74);
    expect(a.wordCount, 1010);
    expect(a.estMinutes, 6);
    expect(a.adviceLine, contains('B1~B2'));
    expect(a.coverUrl, 'https://img.example/a.jpg');
    expect(a.publishedAt, DateTime(2026, 12, 16, 8, 0));
    expect(a.sourceId, 'npr');
    expect(a.fromShelf, isFalse);
    expect(a.materialId, isNull);
    expect(cache.items[1].sourceId, 'nasa');
  });

  test('坏缓存一律当没有（不抛）：字符串 / 缺字段 / 坏条目 / 空 items', () async {
    final box = Hive.box(AppConstants.hiveBoxSettings);

    await box.put(kMaterialDailyCacheKey, '不是 map');
    expect(MaterialDailyStore.read(), isNull);

    await box.put(kMaterialDailyCacheKey, <String, Object?>{
      'day': '20261216',
      'fetchedAt': 'oops',
      'items': <Object?>[],
    });
    expect(MaterialDailyStore.read(), isNull, reason: 'fetchedAt 坏 → 当没有');

    await box.put(kMaterialDailyCacheKey, <String, Object?>{
      'day': '20261216',
      'fetchedAt': DateTime(2026, 12, 16, 8).millisecondsSinceEpoch,
      'items': <Object?>[
        '坏条目',
        <String, Object?>{'title': ''},
        <String, Object?>{'title': '只有标题', 'wordCount': 'bad'},
      ],
    });
    final MaterialDailyCache? partial = MaterialDailyStore.read();
    expect(partial, isNotNull);
    expect(partial!.items.length, 1, reason: '坏条目/无标题跳过，能用的留下');
    expect(partial.items.single.title, '只有标题');
    expect(partial.items.single.wordCount, 0);
    expect(partial.items.single.sourceId, 'npr', reason: '缺 sourceId 兼容旧数据');

    await box.put(kMaterialDailyCacheKey, <String, Object?>{
      'day': '20261216',
      'fetchedAt': DateTime(2026, 12, 16, 8).millisecondsSinceEpoch,
      'items': <Object?>[],
    });
    expect(MaterialDailyStore.read(), isNull, reason: '空 items 的缓存等于没有');
  });

  test('缓存 key 与隐藏账本/首屏记录互不干扰；clearForTest 只清缓存', () async {
    await MaterialHideLedger.hide('www.npr.org/story/9');
    await MaterialHideLedger.saveDailyTop(<String>['www.npr.org/story/9']);
    await MaterialDailyStore.write(
      publicItems: <MaterialHubDaily>[sample()],
      fetchedAt: DateTime(2026, 12, 16, 8, 30),
    );
    expect(MaterialDailyStore.read(), isNotNull);

    await MaterialDailyStore.clearForTest();
    expect(MaterialDailyStore.read(), isNull);
    expect(MaterialHideLedger.count(), 1, reason: '清缓存不能把不感兴趣账本一起清掉');
    expect(MaterialHideLedger.lastDailyTopKeys(), contains('www.npr.org/story/9'));
  });

  test('encode/decode 纯函数：DateTime 编码成毫秒、解析回本地时间', () {
    final DateTime t = DateTime(2026, 12, 16, 8, 30);
    final Map<String, Object?> json = encodeMaterialDailyCache(
      MaterialDailyCache(
        day: '20261216',
        fetchedAt: t,
        items: <MaterialHubDaily>[sample(publishedAt: t)],
      ),
    );
    expect(json['fetchedAt'], t.millisecondsSinceEpoch);
    final decoded = decodeMaterialDailyCache(json)!;
    expect(decoded.fetchedAt, t);
    expect(decoded.items.single.publishedAt, t);
    expect(decodeMaterialDailyCache(null), isNull);
    expect(decodeMaterialDailyCache(<String, Object?>{}), isNull);
  });
}
