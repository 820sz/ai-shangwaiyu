/// v2.41 大图下载健壮：总超时 / 重试 / 取消 / 文件缓存上限（不联网）。
///
/// 上批 S3 下载慢：一次超时 24h 冷却 + 没有取消/上限；这里锁住新口径：
/// 单次总超时 45s（测试用 30ms）、失败重试 2 次、切集/退出 cancel 不写失败冷却、
/// 本地文件按 mtime 最多留 40 个；瞬态失败 15min 后可自动重试（不是永久拉黑）。
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/services/listening/listening_artwork.dart';
import 'package:readflow/services/listening/listening_catalog.dart';

const List<int> _jpeg = <int>[0xFF, 0xD8, 0xFF, 0xE0, 0, 16, 74, 70, 73, 70];

ListeningEpisode _ep({String id = 'ep-art-1', String? imageUrl, String link = 'https://example.com/ep'}) =>
    ListeningEpisode(
      id: id,
      sourceId: 'npr_life_kit',
      title: 't',
      audioUrl: 'https://cdn.example.com/$id.mp3',
      link: link,
      imageUrl: imageUrl,
    );

void main() {
  late Directory tmp;
  late Directory artDir;
  final DateTime t0 = DateTime(2026, 12, 16, 9);

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('hive_listening_art_v241');
    artDir = Directory('${tmp.path}${Platform.pathSeparator}artwork');
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
    ListeningArtworkService.debugDisableWrites = false;
    await ListeningArtworkService.clearAllForTest();
  });

  tearDown(() async {
    ListeningArtworkService.debugDisableWrites = false;
    await Hive.deleteFromDisk();
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } catch (_) {}
  });
  group('v2.41 健壮：超时 / 重试 / 取消 / 文件缓存上限', () {
    test('下载失败（null）会短暂重试：第一次 null、第二次成功 → 成功缓存', () async {
      int downloads = 0;
      final ListeningArtwork? art = await ListeningArtworkService.resolve(
        _ep(id: 'ep-art-retry', imageUrl: 'https://cdn.example.com/r.jpg'),
        fetchPage: (_) async => null,
        download: (_) async {
          downloads++;
          return downloads == 1 ? null : _jpeg;
        },
        cacheDir: artDir,
        now: t0,
        attempts: 2,
        retryDelay: Duration.zero,
      );
      expect(art, isNotNull);
      expect(art!.filePath, isNotNull);
      expect(downloads, 2);
      expect(ListeningArtworkService.failureOf('ep-art-retry'), isNull);
    });

    test('下载总超时（挂住）→ 重试后仍超时 → imageRejected（15min 冷却可恢复），不留坏文件', () async {
      int downloads = 0;
      final ListeningArtwork? first = await ListeningArtworkService.resolve(
        _ep(id: 'ep-art-timeout', imageUrl: 'https://cdn.example.com/t.jpg'),
        fetchPage: (_) async => null,
        download: (_) {
          downloads++;
          return Completer<List<int>?>().future; // 永远挂住
        },
        cacheDir: artDir,
        now: t0,
        downloadTimeout: const Duration(milliseconds: 30),
        attempts: 2,
        retryDelay: Duration.zero,
      );
      expect(first, isNull);
      expect(downloads, 2, reason: '一次超时 + 重试一次');
      expect(
        ListeningArtworkService.failureOf('ep-art-timeout')?.failure,
        ListeningArtworkFailure.imageRejected,
      );
      expect(artDir.existsSync() && artDir.listSync().isNotEmpty, isFalse);

      // 15min 冷却内不再下载
      await ListeningArtworkService.resolve(
        _ep(id: 'ep-art-timeout', imageUrl: 'https://cdn.example.com/t.jpg'),
        fetchPage: (_) async => null,
        download: (_) async {
          downloads++;
          return _jpeg;
        },
        cacheDir: artDir,
        now: t0.add(const Duration(minutes: 5)),
      );
      expect(downloads, 2);

      // 16 分钟后自动重试成功
      final ListeningArtwork? ok = await ListeningArtworkService.resolve(
        _ep(id: 'ep-art-timeout', imageUrl: 'https://cdn.example.com/t.jpg'),
        fetchPage: (_) async => null,
        download: (_) async {
          downloads++;
          return _jpeg;
        },
        cacheDir: artDir,
        now: t0.add(const Duration(minutes: 16)),
      );
      expect(ok, isNotNull);
      expect(downloads, 3);
    });

    test('取消：切集/退出时 cancel → 返回 null、不写缓存、不写失败冷却、不留文件', () async {
      final Completer<List<int>?> gate = Completer<List<int>?>();
      final ListeningArtworkCancelToken cancel = ListeningArtworkCancelToken();
      int downloads = 0;
      final Future<ListeningArtwork?> f = ListeningArtworkService.resolve(
        _ep(id: 'ep-art-cancel', imageUrl: 'https://cdn.example.com/c.jpg'),
        fetchPage: (_) async => null,
        download: (_) {
          downloads++;
          return gate.future;
        },
        cacheDir: artDir,
        now: t0,
        downloadTimeout: const Duration(seconds: 5),
        attempts: 2,
        retryDelay: Duration.zero,
        cancel: cancel,
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      cancel.cancel();
      gate.complete(_jpeg);
      final ListeningArtwork? art = await f;
      expect(art, isNull);
      expect(downloads, 1);
      expect(ListeningArtworkService.failureOf('ep-art-cancel'), isNull,
          reason: '取消不是失败：不能把这一集拉进 15min 冷却');
      expect(ListeningArtworkService.cached('ep-art-cancel'), isNull);
      expect(artDir.existsSync() && artDir.listSync().isNotEmpty, isFalse);

      // 已取消的令牌：直接返回 null，不发请求
      int more = 0;
      final ListeningArtwork? after = await ListeningArtworkService.resolve(
        _ep(id: 'ep-art-cancel2', imageUrl: 'https://cdn.example.com/c2.jpg'),
        fetchPage: (_) async {
          more++;
          return null;
        },
        download: (_) async {
          more++;
          return _jpeg;
        },
        cacheDir: artDir,
        now: t0,
        cancel: cancel,
      );
      expect(after, isNull);
      expect(more, 0);
    });

    test('本地文件缓存上限：按 mtime 删最旧（art_*.bin），保留当前写入的图', () async {
      final Directory dir = Directory('${artDir.path}${Platform.pathSeparator}prune')
        ..createSync(recursive: true);
      final DateTime base = DateTime(2026, 12, 17, 1);
      for (int i = 0; i < 45; i++) {
        final File f = File(
          '${dir.path}${Platform.pathSeparator}art_${i.toString().padLeft(3, '0')}.bin',
        )..writeAsBytesSync(_jpeg);
        f.setLastModifiedSync(base.add(Duration(minutes: i)));
      }
      // 非本服务写的文件不动
      final File other = File('${dir.path}${Platform.pathSeparator}keep.txt')
        ..writeAsBytesSync(<int>[1, 2, 3]);
      final File keep =
          File('${dir.path}${Platform.pathSeparator}art_keep.bin')
            ..writeAsBytesSync(_jpeg)
            ..setLastModifiedSync(base.add(const Duration(hours: 2)));

      ListeningArtworkService.pruneArtworkFiles(
        dir,
        keepPath: keep.path,
        maxFiles: kListeningArtworkMaxFiles,
      );
      final List<File> bins = dir
          .listSync()
          .whereType<File>()
          .where((File f) => f.path.endsWith('.bin'))
          .toList();
      expect(bins.length, kListeningArtworkMaxFiles);
      expect(keep.existsSync(), isTrue);
      expect(other.existsSync(), isTrue);
      expect(
        File('${dir.path}${Platform.pathSeparator}art_000.bin').existsSync(),
        isFalse,
        reason: '最旧的被删',
      );
      expect(
        File('${dir.path}${Platform.pathSeparator}art_044.bin').existsSync(),
        isTrue,
      );
    });
  });
}
