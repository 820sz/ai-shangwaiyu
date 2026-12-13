import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/services/material_cover_backfill.dart';

/// B4-2「继续读」老数据补抓封面的验收测试。
///
/// 守三件真事（brief 要求原样）：
/// 1. 抓到的图**写回材料**（不然下次进首页又是排版封面）；
/// 2. 抓不到**不抛**、不显示破图，且**同一材料只试一次**（用户不会每次进首页
///    都等一遍超时）；
/// 3. 只认 http(s)——`file://`/`data:`/本地路径一律不写库。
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
  });

  group('失败表（Hive 往返）', () {
    test('记一条失败 → 这条不再补抓;清掉后可以再试', () async {
      expect(MaterialCoverBackfill.coverFetchFailed(7), isFalse);
      await MaterialCoverBackfill.markCoverFetchFailed(7);
      expect(MaterialCoverBackfill.coverFetchFailed(7), isTrue);

      await MaterialCoverBackfill.clearCoverFetchFailed(7);
      expect(MaterialCoverBackfill.coverFetchFailed(7), isFalse);
    });

    test('超过 300 条丢最旧；脏数据当空', () async {
      for (var i = 1; i <= 305; i++) {
        await MaterialCoverBackfill.markCoverFetchFailed(
          i,
          now: DateTime(2026, 12, 13).add(Duration(minutes: i)),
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
    test('已有合法封面：直接返回，不联网、不写库', () async {
      var fetched = 0;
      var wrote = 0;
      final cover = await MaterialCoverBackfill.ensureCover(
        materialId: 1,
        storedCoverUrl: 'https://cdn.example.com/old.jpg',
        url: 'https://example.com/article',
        fetch: (_) async {
          fetched++;
          return 'https://cdn.example.com/new.jpg';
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
          return 'https://cdn.example.com/x.jpg';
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
        fetch: (url) async {
          expect(url, 'https://example.com/article');
          return 'https://cdn.example.com/cover.jpg';
        },
        write: (id, cover) async {
          writes[id] = cover;
          return true;
        },
      );
      expect(cover, 'https://cdn.example.com/cover.jpg');
      expect(writes, <int, String>{3: 'https://cdn.example.com/cover.jpg'});
      expect(MaterialCoverBackfill.coverFetchFailed(3), isFalse);
    });

    test('抓取抛异常 → 返回 null（不抛给界面）→ 记失败 → 第二次不再抓', () async {
      var fetched = 0;
      var wrote = 0;
      Future<String?> boom(String url) async {
        fetched++;
        throw StateError('断网');
      }

      final first = await MaterialCoverBackfill.ensureCover(
        materialId: 4,
        url: 'https://example.com/article',
        fetch: boom,
        write: (_, __) async {
          wrote++;
          return true;
        },
      );
      expect(first, isNull);
      expect(MaterialCoverBackfill.coverFetchFailed(4), isTrue);
      expect(wrote, 0);

      // 第二次进首页:失败表里有它 → 直接跳过,不再重复抓
      final second = await MaterialCoverBackfill.ensureCover(
        materialId: 4,
        url: 'https://example.com/article',
        fetch: boom,
        write: (_, __) async => true,
      );
      expect(second, isNull);
      expect(fetched, 1, reason: '同一材料只该试一次（否则每次进首页都等超时）');
    });

    test('抓到的是非 http(s) 地址 → 不写库、记失败、界面保持排版封面', () async {
      var wrote = 0;
      final cover = await MaterialCoverBackfill.ensureCover(
        materialId: 5,
        url: 'https://example.com/article',
        fetch: (_) async => '/relative/path.jpg',
        write: (_, __) async {
          wrote++;
          return true;
        },
      );
      expect(cover, isNull);
      expect(wrote, 0);
      expect(MaterialCoverBackfill.coverFetchFailed(5), isTrue);
    });

    test('写库失败 → 返回 null 并记失败（不假装成功、下次不反复抓）', () async {
      var fetched = 0;
      final cover = await MaterialCoverBackfill.ensureCover(
        materialId: 6,
        url: 'https://example.com/article',
        fetch: (_) async {
          fetched++;
          return 'https://cdn.example.com/cover.jpg';
        },
        write: (_, __) async => false,
      );
      expect(cover, isNull);
      expect(MaterialCoverBackfill.coverFetchFailed(6), isTrue);

      await MaterialCoverBackfill.ensureCover(
        materialId: 6,
        url: 'https://example.com/article',
        fetch: (_) async {
          fetched++;
          return 'https://cdn.example.com/cover.jpg';
        },
        write: (_, __) async => true,
      );
      expect(fetched, 1);
    });

    test('抓取超时（hang）也会被兜住，不让首页后台任务挂死', () async {
      final cover = await MaterialCoverBackfill.ensureCover(
        materialId: 8,
        url: 'https://example.com/slow',
        // 永不完成的实现:验证 .timeout 真的生效（生产是 12 秒）
        fetch: (_) => Completer<String?>().future,
        write: (_, __) async => true,
        timeout: const Duration(milliseconds: 50),
      );
      expect(cover, isNull);
      expect(MaterialCoverBackfill.coverFetchFailed(8), isTrue);
    });

    test('shouldBackfill：已有封面/没地址/试过失败都不该再试', () async {
      expect(
        MaterialCoverBackfill.shouldBackfill(
          materialId: 1,
          storedCoverUrl: 'https://cdn.example.com/a.jpg',
          url: 'https://example.com/a',
        ),
        isFalse,
      );
      expect(
        MaterialCoverBackfill.shouldBackfill(
          materialId: 1,
          url: '',
        ),
        isFalse,
      );
      expect(
        MaterialCoverBackfill.shouldBackfill(
          materialId: 1,
          url: 'https://example.com/a',
        ),
        isTrue,
      );
      await MaterialCoverBackfill.markCoverFetchFailed(1);
      expect(
        MaterialCoverBackfill.shouldBackfill(
          materialId: 1,
          url: 'https://example.com/a',
        ),
        isFalse,
      );
    });
  });
}
