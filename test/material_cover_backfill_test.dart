import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/services/material_cover_backfill.dart';

/// B4-2 / v2.38「继续读」封面补抓的验收测试。
///
/// v2.37 的三个坑（用户第二次反馈"依然没有显示封面"）必须在测试里锁住：
/// 1. **失败一次就永久拉黑** → 现在按原因给冷却期（拿不到页面 24h、页面没图 30 天）；
/// 2. 抓取实现走"抓正文"链路，正文闸门一失败连 og:image 都拿不到 →
///    现在只做"取网页里那张图"，与正文能否阅读无关；
/// 3. 抓到要能写回材料并把地址交给界面原地换图。
void main() {
  late Directory hiveDir;

  setUp(() async {
    hiveDir = await Directory.systemTemp.createTemp('hive_cover_backfill');
    Hive.init(hiveDir.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
    await MaterialCoverBackfill.clearAllForTest();
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
    hiveDir.deleteSync(recursive: true);
  });

  group('哪些地址能当封面（纯函数）', () {
    test('只认 http/https，且不能带空格', () {
      expect(usableMaterialCoverUrl('https://x.com/a.jpg'), isTrue);
      expect(usableMaterialCoverUrl('http://x.com/a.jpg'), isTrue);
      expect(usableMaterialCoverUrl('  https://x.com/a.jpg  '), isTrue);
      expect(usableMaterialCoverUrl('file:///tmp/a.jpg'), isFalse);
      expect(usableMaterialCoverUrl('/tmp/a.jpg'), isFalse);
      expect(usableMaterialCoverUrl('data:image/png;base64,AAAA'), isFalse);
      expect(usableMaterialCoverUrl(''), isFalse);
      expect(usableMaterialCoverUrl(null), isFalse);
      expect(usableMaterialCoverUrl('https://x.com/a b.jpg'), isFalse);
    });

    test('结果对象的 ok 只认可用的 http(s) 地址', () {
      expect(const CoverFetchResult.found('https://x.com/a.jpg').ok, isTrue);
      expect(const CoverFetchResult.found('').ok, isFalse);
      expect(
        const CoverFetchResult.failed(CoverFetchFailure.pageNoImage, '无图').ok,
        isFalse,
      );
    });
  });

  group('失败表：原因 + 冷却期（v2.38 核心修正）', () {
    test('「拿不到页面」24 小时后可以重试（不再永久拉黑）', () async {
      final t0 = DateTime(2026, 12, 14, 9);
      await MaterialCoverBackfill.markCoverFetchFailed(
        7,
        reason: CoverFetchFailure.pageUnreachable,
        now: t0,
      );
      // 冷却期内：不试
      expect(
        MaterialCoverBackfill.shouldAttempt(
          7,
          now: t0.add(const Duration(hours: 1)),
        ),
        isFalse,
      );
      expect(MaterialCoverBackfill.shouldBackfill(
        materialId: 7,
        url: 'https://example.com/a',
        now: t0.add(const Duration(hours: 1)),
      ), isFalse);
      // 过了 24h：允许再试（这是 v2.37 最坑的地方）
      expect(
        MaterialCoverBackfill.shouldAttempt(
          7,
          now: t0.add(const Duration(hours: 25)),
        ),
        isTrue,
      );
    });

    test('「图片不可用」也是 24h 后可重试', () async {
      final t0 = DateTime(2026, 12, 14, 9);
      await MaterialCoverBackfill.markCoverFetchFailed(
        8,
        reason: CoverFetchFailure.imageRejected,
        now: t0,
      );
      expect(
        MaterialCoverBackfill.shouldAttempt(8, now: t0.add(const Duration(hours: 2))),
        isFalse,
      );
      expect(
        MaterialCoverBackfill.shouldAttempt(8, now: t0.add(const Duration(days: 2))),
        isTrue,
      );
    });

    test('「页面没有配图」长期记住（30 天内不再白抓）', () async {
      final t0 = DateTime(2026, 12, 14, 9);
      await MaterialCoverBackfill.markCoverFetchFailed(
        9,
        reason: CoverFetchFailure.pageNoImage,
        now: t0,
      );
      expect(
        MaterialCoverBackfill.shouldAttempt(9, now: t0.add(const Duration(days: 10))),
        isFalse,
      );
      expect(
        MaterialCoverBackfill.shouldAttempt(9, now: t0.add(const Duration(days: 31))),
        isTrue,
      );
    });

    test('旧格式（v2.37 写的纯时间戳）当「拿不到页面」，24h 后能重试', () async {
      final t0 = DateTime(2026, 12, 13, 9);
      await Hive.box(AppConstants.hiveBoxSettings).put(
        kMaterialCoverFailedKey,
        <String, Object?>{'11': t0.millisecondsSinceEpoch, 'bad': 'x'},
      );
      final entry = MaterialCoverBackfill.failureOf(11);
      expect(entry, isNotNull);
      expect(entry!.failure, CoverFetchFailure.pageUnreachable);
      expect(
        MaterialCoverBackfill.shouldAttempt(11, now: t0.add(const Duration(days: 2))),
        isTrue,
      );
    });

    test('超过 300 条丢最旧；脏数据当空', () async {
      final t0 = DateTime(2026, 12, 14);
      for (var i = 1; i <= 305; i++) {
        await MaterialCoverBackfill.markCoverFetchFailed(
          i,
          now: t0.add(Duration(minutes: i)),
        );
      }
      final ledger = MaterialCoverBackfill.failedLedger();
      expect(ledger.length, kMaterialCoverFailedMax);
      expect(ledger.containsKey(1), isFalse);
      expect(ledger.containsKey(305), isTrue);

      await Hive.box(AppConstants.hiveBoxSettings)
          .put(kMaterialCoverFailedKey, '不是 map');
      expect(MaterialCoverBackfill.failedLedger(), isEmpty);
    });
  });

  group('ensureCover：补抓一次并回写', () {
    MaterialCoverFetcher found(String url) =>
        (_) async => CoverFetchResult.found(url);

    test('已有合法封面：直接返回，不联网、不写库', () async {
      var fetched = 0;
      var wrote = 0;
      final cover = await MaterialCoverBackfill.ensureCover(
        materialId: 1,
        storedCoverUrl: 'https://cdn.example.com/old.jpg',
        url: 'https://example.com/article',
        fetch: (_) async {
          fetched++;
          return const CoverFetchResult.found('https://cdn.example.com/new.jpg');
        },
        write: (_, __) async {
          wrote++;
          return true;
        },
      );
      expect(cover, 'https://cdn.example.com/old.jpg');
      expect(fetched, 0);
      expect(wrote, 0);
    });

    test('没有原文地址（粘贴/图片导入的材料）：不抓、返回 null', () async {
      var fetched = 0;
      final cover = await MaterialCoverBackfill.ensureCover(
        materialId: 2,
        url: '',
        fetch: (_) async {
          fetched++;
          return const CoverFetchResult.found('https://cdn.example.com/x.jpg');
        },
        write: (_, __) async => true,
      );
      expect(cover, isNull);
      expect(fetched, 0);
    });

    test('抓到 og:image → 写回这条材料 → 返回地址给界面原地换图', () async {
      final writes = <int, String>{};
      final cover = await MaterialCoverBackfill.ensureCover(
        materialId: 3,
        url: 'https://example.com/article',
        fetch: found('https://cdn.example.com/cover.jpg'),
        write: (id, cover) async {
          writes[id] = cover;
          return true;
        },
      );
      expect(cover, 'https://cdn.example.com/cover.jpg');
      expect(writes, <int, String>{3: 'https://cdn.example.com/cover.jpg'});
      expect(MaterialCoverBackfill.failureOf(3), isNull);
    });

    test('拿不到页面 → 不抛、记原因；24h 内不重试，过了就重试', () async {
      final t0 = DateTime(2026, 12, 14, 9);
      var fetched = 0;
      Future<CoverFetchResult> boom(String url) async {
        fetched++;
        throw StateError('断网');
      }

      final first = await MaterialCoverBackfill.ensureCover(
        materialId: 4,
        url: 'https://example.com/article',
        fetch: boom,
        write: (_, __) async => true,
        now: t0,
      );
      expect(first, isNull);
      expect(
        MaterialCoverBackfill.failureOf(4)?.failure,
        CoverFetchFailure.pageUnreachable,
      );

      // 冷却期内：连 fetch 都不会被调
      await MaterialCoverBackfill.ensureCover(
        materialId: 4,
        url: 'https://example.com/article',
        fetch: boom,
        write: (_, __) async => true,
        now: t0.add(const Duration(hours: 2)),
      );
      expect(fetched, 1);

      // 过了 24h：真的会再试一次（v2.37 在这里永远不再试）
      final again = await MaterialCoverBackfill.ensureCover(
        materialId: 4,
        url: 'https://example.com/article',
        fetch: found('https://cdn.example.com/retry.jpg'),
        write: (_, __) async => true,
        now: t0.add(const Duration(hours: 25)),
      );
      expect(again, 'https://cdn.example.com/retry.jpg');
      expect(MaterialCoverBackfill.failureOf(4), isNull, reason: '成功要把失败记录清掉');
    });

    test('页面没有 og:image → 记「页面没有配图」，长期不再白抓', () async {
      final t0 = DateTime(2026, 12, 14, 9);
      var fetched = 0;
      Future<CoverFetchResult> noImage(String url) async {
        fetched++;
        return const CoverFetchResult.failed(
          CoverFetchFailure.pageNoImage,
          '没有 og:image',
        );
      }

      await MaterialCoverBackfill.ensureCover(
        materialId: 5,
        url: 'https://example.com/article',
        fetch: noImage,
        write: (_, __) async => true,
        now: t0,
      );
      expect(
        MaterialCoverBackfill.failureOf(5)?.failure,
        CoverFetchFailure.pageNoImage,
      );
      await MaterialCoverBackfill.ensureCover(
        materialId: 5,
        url: 'https://example.com/article',
        fetch: noImage,
        write: (_, __) async => true,
        now: t0.add(const Duration(days: 7)),
      );
      expect(fetched, 1, reason: '「页面没有配图」不该反复抓');
    });

    test('找到的图不可用（非 http）→ 不写库、记「图片不可用」', () async {
      var wrote = 0;
      final cover = await MaterialCoverBackfill.ensureCover(
        materialId: 6,
        url: 'https://example.com/article',
        fetch: (_) async =>
            const CoverFetchResult.failed(CoverFetchFailure.imageRejected, 'data:'),
        write: (_, __) async {
          wrote++;
          return true;
        },
      );
      expect(cover, isNull);
      expect(wrote, 0);
      expect(
        MaterialCoverBackfill.failureOf(6)?.failure,
        CoverFetchFailure.imageRejected,
      );
    });

    test('写库失败 → 返回 null 并记失败（不假装成功、不当场无限重抓）', () async {
      var fetched = 0;
      Future<CoverFetchResult> ok(String url) async {
        fetched++;
        return const CoverFetchResult.found('https://cdn.example.com/c.jpg');
      }

      final cover = await MaterialCoverBackfill.ensureCover(
        materialId: 8,
        url: 'https://example.com/article',
        fetch: ok,
        write: (_, __) async => false,
      );
      expect(cover, isNull);
      expect(MaterialCoverBackfill.failureOf(8), isNotNull);

      await MaterialCoverBackfill.ensureCover(
        materialId: 8,
        url: 'https://example.com/article',
        fetch: ok,
        write: (_, __) async => true,
      );
      expect(fetched, 1);
    });

    test('抓取超时（hang）也被兜住：不抛、不让首页后台任务挂死', () async {
      final cover = await MaterialCoverBackfill.ensureCover(
        materialId: 10,
        url: 'https://example.com/slow',
        fetch: (_) => Completer<CoverFetchResult>().future,
        write: (_, __) async => true,
        timeout: const Duration(milliseconds: 50),
      );
      expect(cover, isNull);
      expect(
        MaterialCoverBackfill.failureOf(10)?.failure,
        CoverFetchFailure.pageUnreachable,
      );
    });
  });
}
