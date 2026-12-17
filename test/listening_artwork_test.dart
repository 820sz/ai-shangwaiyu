/// v2.40 听力大图服务行为测试（不联网：注入假抓页 / 假下载 / 假时间 / 临时目录）。
///
/// 用户原话：「听力的图片工作继续做，尤其是点进去后的大图最好能爬取原文图片」。
/// 这里锁住：
/// 1. 截图那集：RSS `itunes:image`（brightspot 包装）→ 解 S3 直链 → 下载 →
///    落本地文件 + Hive `{file,url,at}`；下次命中缓存不再联网；
/// 2. 无 RSS 图：抓单集页 og:image/JSON-LD/正文图 → 解包装 → 下载；
/// 3. **RSS 有图也后台升级原文大图**（页面候选优先，失败再回退 RSS）；
/// 4. 失败：页面打不开 15min / 页面无图 30d / 图片被拒 15min；下载失败不写坏文件；
///    v2.41 加：下载总超时/重试/取消/文件缓存上限/短冷却与过期重试；
/// 5. 文件被清 → 重抓；30 天过期；并发合并；脏数据/封顶；不写盘开关。
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/services/listening/listening_artwork.dart';
import 'package:readflow/services/listening/listening_catalog.dart';

const List<int> _jpeg = <int>[0xFF, 0xD8, 0xFF, 0xE0, 0, 16, 74, 70, 73, 70];
const List<int> _png = <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13, 73, 72, 68, 82,
];
final List<int> _htmlBytes = '<html>403 forbidden</html>'.codeUnits;

const String _s3 =
    'https://npr-production-npr.s3.us-east-1.amazonaws.com/17/9c/cover.jpg';
const String _epUrl =
    'https://www.npr.org/2026/11/27/nx-s1-5800000/how-to-avoid-counterfeit';

String _brightspot(String inner) =>
    'https://npr.brightspotcdn.com/dims3/default/strip/false/crop/'
    '3000x3000+0+0/resize/3000/quality/66/format/jpg/'
    '?url=${Uri.encodeComponent(inner)}';

ListeningEpisode _ep({
  String id = 'ep-art-1',
  String? imageUrl,
  String link = _epUrl,
}) =>
    ListeningEpisode(
      id: id,
      sourceId: 'npr_life_kit',
      title: 'How to avoid counterfeit and unsafe products online',
      audioUrl: 'https://cdn.example.com/$id.mp3',
      link: link,
      imageUrl: imageUrl,
    );

void main() {
  late Directory tmp;
  late Directory artDir;
  final DateTime t0 = DateTime(2026, 12, 16, 9);

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('hive_listening_art');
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

  group('resolve：RSS / 原文图 / 升级 / 本地缓存', () {
    test('截图那集：RSS itunes:image（brightspot 包装）→ 解 S3 → 下载落盘 + Hive', () async {
      final List<String> downloaded = <String>[];
      final ListeningArtwork? art = await ListeningArtworkService.resolve(
        _ep(id: 'ep-art-rss', imageUrl: _brightspot(_s3)),
        fetchPage: (_) async => null, // 单集页打不开也不影响 RSS 图
        download: (String url) async {
          downloaded.add(url);
          return _jpeg;
        },
        cacheDir: artDir,
        now: t0,
      );
      expect(art, isNotNull);
      final String file = art!.filePath!;
      expect(File(file).existsSync(), isTrue);
      expect(File(file).readAsBytesSync(), _jpeg);
      expect(art.url, _s3, reason: '下的是解包装后的 S3 直链，不是 403 的 brightspot');
      expect(art.source, 'rss');
      expect(downloaded, <String>[_s3]);

      // Hive 记录 {file, url, at}
      final Map<Object?, Object?> raw =
          (Hive.box(AppConstants.hiveBoxSettings)
                  .get(kListeningArtworkCacheKey)! as Map)
              .cast<Object?, Object?>();
      final Map<Object?, Object?> entry =
          (raw[ListeningArtworkService.cacheKeyOf('ep-art-rss')]! as Map)
              .cast<Object?, Object?>();
      expect(entry['file'], file);
      expect(entry['url'], _s3);
      expect(entry['at'], t0.millisecondsSinceEpoch);

      // 缓存命中：二次进入不再联网
      expect(
        ListeningArtworkService.cached('ep-art-rss',
                now: t0.add(const Duration(days: 1)))
            ?.filePath,
        file,
      );
      int calls = 0;
      final ListeningArtwork? again = await ListeningArtworkService.resolve(
        _ep(id: 'ep-art-rss', imageUrl: _brightspot(_s3)),
        fetchPage: (_) async {
          calls++;
          return null;
        },
        download: (_) async {
          calls++;
          return null;
        },
        cacheDir: artDir,
        now: t0.add(const Duration(days: 1)),
      );
      expect(again?.filePath, file);
      expect(calls, 0, reason: '缓存命中不该再抓页/下载');
    });

    test('无 RSS 图：抓单集页 og:image（brightspot）→ 解 S3 → 下载缓存', () async {
      final List<String> fetchedPages = <String>[];
      final List<String> downloaded = <String>[];
      final ListeningArtwork? art = await ListeningArtworkService.resolve(
        _ep(id: 'ep-art-page'),
        fetchPage: (String url) async {
          fetchedPages.add(url);
          return '<html><head><meta property="og:image" '
              'content="${_brightspot(_s3)}"/></head><body>hi</body></html>';
        },
        download: (String url) async {
          downloaded.add(url);
          return _png;
        },
        cacheDir: artDir,
        now: t0,
      );
      expect(art, isNotNull);
      expect(art!.url, _s3);
      expect(art.source, 'page');
      expect(File(art.filePath!).readAsBytesSync(), _png);
      expect(fetchedPages, <String>[_epUrl]);
      expect(downloaded, <String>[_s3]);
    });

    test('RSS 有图也后台升级原文大图：页面候选优先（先下 og:image，不是 RSS）', () async {
      const String rss = 'https://cdn.example.com/rss-small.jpg';
      const String big = 'https://img.example.com/original-big.jpg';
      final List<String> downloaded = <String>[];
      final ListeningArtwork? art = await ListeningArtworkService.resolve(
        _ep(id: 'ep-art-up', imageUrl: rss),
        fetchPage: (_) async =>
            '<meta property="og:image" content="$big"/>',
        download: (String url) async {
          downloaded.add(url);
          return url == big ? _jpeg : _png;
        },
        cacheDir: artDir,
        now: t0,
      );
      expect(art?.url, big);
      expect(art?.source, 'page');
      expect(downloaded, <String>[big], reason: '先试原文大图，成功了就不用 RSS');
    });

    test('原文图下载失败 → 回退 RSS 图（不空白、不脏缓存）', () async {
      const String rss = 'https://cdn.example.com/rss.jpg';
      const String big = 'https://img.example.com/original-big.jpg';
      final List<String> downloaded = <String>[];
      final ListeningArtwork? art = await ListeningArtworkService.resolve(
        _ep(id: 'ep-art-fallback', imageUrl: rss),
        fetchPage: (_) async =>
            '<meta property="og:image" content="$big"/>',
        download: (String url) async {
          downloaded.add(url);
          return url == big ? _htmlBytes : _jpeg; // 原文图返回了 HTML 错误页
        },
        cacheDir: artDir,
        now: t0,
      );
      expect(art, isNotNull);
      expect(art!.url, rss);
      expect(art.source, 'rss');
      expect(downloaded, <String>[big, rss]);
      expect(File(art.filePath!).readAsBytesSync(), _jpeg);
    });

    test('下载内容不是图片（HTML 错误页）→ 不当图缓存；全失败记 imageRejected', () async {
      const String rss = 'https://cdn.example.com/rss.jpg';
      int pageCalls = 0;
      int downloads = 0;
      Future<String?> page(String url) async {
        pageCalls++;
        return '<meta property="og:image" content="https://img.example.com/big.jpg"/>';
      }

      Future<List<int>?> badDownload(String url) async {
        downloads++;
        return _htmlBytes;
      }

      final ListeningArtwork? first = await ListeningArtworkService.resolve(
        _ep(id: 'ep-art-bad', imageUrl: rss),
        fetchPage: page,
        download: badDownload,
        cacheDir: artDir,
        now: t0,
      );
      expect(first, isNull);
      expect(downloads, 2, reason: '页面候选 + RSS 都试过');
      expect(
        ListeningArtworkService.failureOf('ep-art-bad')?.failure,
        ListeningArtworkFailure.imageRejected,
      );
      expect(artDir.existsSync() && artDir.listSync().isNotEmpty, isFalse,
          reason: 'HTML 不能当图落盘');

      // 15 分钟冷却内不再抓
      await ListeningArtworkService.resolve(
        _ep(id: 'ep-art-bad', imageUrl: rss),
        fetchPage: page,
        download: badDownload,
        cacheDir: artDir,
        now: t0.add(const Duration(minutes: 5)),
      );
      expect(pageCalls, 1);
      expect(downloads, 2);

      // 16 分钟后可重试（这次下载到真图）
      final ListeningArtwork? retry = await ListeningArtworkService.resolve(
        _ep(id: 'ep-art-bad', imageUrl: rss),
        fetchPage: page,
        download: (_) async => _jpeg,
        cacheDir: artDir,
        now: t0.add(const Duration(minutes: 16)),
      );
      expect(retry, isNotNull);
      expect(ListeningArtworkService.failureOf('ep-art-bad'), isNull);
    });
  });

  group('失败分类 / 冷却 / 重抓', () {
    test('页面打不开且无 RSS：pageUnreachable 15min 冷却；16min 后重试成功', () async {
      int pageCalls = 0;
      bool fail = true;
      Future<String?> page(String url) async {
        pageCalls++;
        if (fail) return null;
        return '<meta property="og:image" content="https://img.example.com/ok.jpg"/>';
      }

      expect(
        await ListeningArtworkService.resolve(
          _ep(id: 'ep-art-boom'),
          fetchPage: page,
          download: (_) async => _jpeg,
          cacheDir: artDir,
          now: t0,
        ),
        isNull,
      );
      expect(pageCalls, 1);
      expect(
        ListeningArtworkService.failureOf('ep-art-boom')?.failure,
        ListeningArtworkFailure.pageUnreachable,
      );

      await ListeningArtworkService.resolve(
        _ep(id: 'ep-art-boom'),
        fetchPage: page,
        download: (_) async => _jpeg,
        cacheDir: artDir,
        now: t0.add(const Duration(minutes: 5)),
      );
      expect(pageCalls, 1, reason: '15min 冷却内不重试');

      fail = false;
      final ListeningArtwork? ok = await ListeningArtworkService.resolve(
        _ep(id: 'ep-art-boom'),
        fetchPage: page,
        download: (_) async => _jpeg,
        cacheDir: artDir,
        now: t0.add(const Duration(minutes: 16)),
      );
      expect(ok, isNotNull);
      expect(pageCalls, 2);
      expect(ListeningArtworkService.failureOf('ep-art-boom'), isNull);
    });

    test('页面可达但没图且无 RSS：noImage 30 天冷却；31 天后才再试', () async {
      int pageCalls = 0;
      Future<String?> page(String url) async {
        pageCalls++;
        return '<html><body><p>no images here</p></body></html>';
      }

      expect(
        await ListeningArtworkService.resolve(
          _ep(id: 'ep-art-noimg'),
          fetchPage: page,
          download: (_) async => _jpeg,
          cacheDir: artDir,
          now: t0,
        ),
        isNull,
      );
      expect(
        ListeningArtworkService.failureOf('ep-art-noimg')?.failure,
        ListeningArtworkFailure.noImage,
      );
      await ListeningArtworkService.resolve(
        _ep(id: 'ep-art-noimg'),
        fetchPage: page,
        download: (_) async => _jpeg,
        cacheDir: artDir,
        now: t0.add(const Duration(days: 10)),
      );
      expect(pageCalls, 1);
      await ListeningArtworkService.resolve(
        _ep(id: 'ep-art-noimg'),
        fetchPage: page,
        download: (_) async => _jpeg,
        cacheDir: artDir,
        now: t0.add(const Duration(days: 31)),
      );
      expect(pageCalls, 2);
    });

    test('没有 link 也没有 RSS：直接 null、不联网、不写失败缓存', () async {
      int calls = 0;
      expect(
        await ListeningArtworkService.resolve(
          _ep(id: 'ep-art-none', link: '', imageUrl: null),
          fetchPage: (_) async {
            calls++;
            return null;
          },
          download: (_) async {
            calls++;
            return _jpeg;
          },
          cacheDir: artDir,
          now: t0,
        ),
        isNull,
      );
      expect(calls, 0);
      expect(ListeningArtworkService.failureOf('ep-art-none'), isNull);
      expect(ListeningArtworkService.cached('ep-art-none'), isNull);
    });

    test('本地文件被清掉：缓存算失效并重抓（不会永远指着不存在的文件）', () async {
      int downloads = 0;
      Future<List<int>?> dl(String url) async {
        downloads++;
        return _jpeg;
      }

      final ListeningArtwork? first = await ListeningArtworkService.resolve(
        _ep(id: 'ep-art-gone', imageUrl: 'https://cdn.example.com/a.jpg'),
        fetchPage: (_) async => null,
        download: dl,
        cacheDir: artDir,
        now: t0,
      );
      expect(first?.filePath, isNotNull);
      File(first!.filePath!).deleteSync();
      expect(ListeningArtworkService.cached('ep-art-gone'), isNull);

      final ListeningArtwork? again = await ListeningArtworkService.resolve(
        _ep(id: 'ep-art-gone', imageUrl: 'https://cdn.example.com/a.jpg'),
        fetchPage: (_) async => null,
        download: dl,
        cacheDir: artDir,
        now: t0.add(const Duration(hours: 1)),
      );
      expect(again?.filePath, isNotNull);
      expect(File(again!.filePath!).existsSync(), isTrue);
      expect(downloads, 2);
    });

    test('成功缓存 30 天过期：29 天命中，31 天重抓；脏数据当没有；封顶 200', () async {
      int downloads = 0;
      Future<List<int>?> dl(String url) async {
        downloads++;
        return _jpeg;
      }

      await ListeningArtworkService.resolve(
        _ep(id: 'ep-art-ttl', imageUrl: 'https://cdn.example.com/a.jpg'),
        fetchPage: (_) async => null,
        download: dl,
        cacheDir: artDir,
        now: t0,
      );
      expect(
        ListeningArtworkService.cached('ep-art-ttl',
            now: t0.add(const Duration(days: 29))),
        isNotNull,
      );
      expect(
        ListeningArtworkService.cached('ep-art-ttl',
            now: t0.add(const Duration(days: 31))),
        isNull,
      );
      await ListeningArtworkService.resolve(
        _ep(id: 'ep-art-ttl', imageUrl: 'https://cdn.example.com/a.jpg'),
        fetchPage: (_) async => null,
        download: dl,
        cacheDir: artDir,
        now: t0.add(const Duration(days: 31)),
      );
      expect(downloads, 2);
      expect(
        ListeningArtworkService.cached('ep-art-ttl',
            now: t0.add(const Duration(days: 31))),
        isNotNull,
      );

      // 脏数据
      expect(parseListeningArtworkCache('不是 map'), isEmpty);
      expect(
        parseListeningArtworkCache(<String, Object?>{
          'a': 'bad',
          'b': <String, Object?>{'at': 'oops', 'url': 'https://x/y.jpg'},
          'c': <String, Object?>{
            'at': t0.millisecondsSinceEpoch,
            'url': 'https://x/y.jpg',
            'file': '/tmp/y.bin',
            'source': 'rss',
          },
          'd': <String, Object?>{
            'at': t0.millisecondsSinceEpoch,
            'reason': 'noImage',
          },
        })['c']!.file,
        '/tmp/y.bin',
      );
      expect(
        parseListeningArtworkCache(<String, Object?>{
          'd': <String, Object?>{
            'at': t0.millisecondsSinceEpoch,
            'reason': 'noImage',
          },
        })['d']!.failure,
        ListeningArtworkFailure.noImage,
      );

      // 封顶 200 条
      final Map<String, ListeningArtworkEntry> all =
          <String, ListeningArtworkEntry>{
        for (int i = 1; i <= 205; i++)
          'k$i': ListeningArtworkEntry(
            url: 'https://img.example.com/$i.jpg',
            file: '/tmp/$i.bin',
            source: 'page',
            at: t0.add(Duration(minutes: i)),
          ),
      };
      final Map<String, ListeningArtworkEntry> capped =
          capListeningArtworkCache(all);
      expect(capped.length, kListeningArtworkCacheMax);
      expect(capped.containsKey('k1'), isFalse);
      expect(capped.containsKey('k205'), isTrue);
    });
  });

  group('并发 / 测试关写盘', () {
    test('同一集并发两次 resolve：只抓页一次、只下载一次，两边拿同一结果', () async {
      int pageCalls = 0;
      int downloads = 0;
      final Completer<List<int>?> gate = Completer<List<int>?>();
      Future<String?> page(String url) async {
        pageCalls++;
        return '<meta property="og:image" content="https://img.example.com/same.jpg"/>';
      }

      Future<List<int>?> dl(String url) async {
        downloads++;
        return gate.future;
      }

      final Future<ListeningArtwork?> a = ListeningArtworkService.resolve(
        _ep(id: 'ep-art-same'),
        fetchPage: page,
        download: dl,
        cacheDir: artDir,
        now: t0,
      );
      final Future<ListeningArtwork?> b = ListeningArtworkService.resolve(
        _ep(id: 'ep-art-same'),
        fetchPage: page,
        download: dl,
        cacheDir: artDir,
        now: t0,
      );
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(pageCalls, 1, reason: '并发第二次复用第一次的页抓取');
      expect(downloads, 1, reason: '并发第二次复用第一次的下载');
      gate.complete(_jpeg);
      final ListeningArtwork? r1 = await a;
      final ListeningArtwork? r2 = await b;
      expect(r1, isNotNull);
      expect(r2, isNotNull);
      expect(r1!.filePath, r2!.filePath);
      expect(pageCalls, 1);
      expect(downloads, 1);
    });

    test('debugDisableWrites：不落文件/不写 Hive，只返回可回退的网络地址', () async {
      ListeningArtworkService.debugDisableWrites = true;
      final ListeningArtwork? art = await ListeningArtworkService.resolve(
        _ep(id: 'ep-art-nowrite', imageUrl: 'https://cdn.example.com/x.jpg'),
        fetchPage: (_) async => null,
        download: (_) async => _jpeg,
        cacheDir: artDir,
        now: t0,
      );
      expect(art?.filePath, isNull);
      expect(art?.url, 'https://cdn.example.com/x.jpg');
      expect(artDir.existsSync() && artDir.listSync().isNotEmpty, isFalse);
      expect(ListeningArtworkService.cached('ep-art-nowrite'), isNull);
    });
  });
}
