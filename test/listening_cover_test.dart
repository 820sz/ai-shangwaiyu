/// v2.39 听力封面抓取 + 缓存的行为测试（不联网:注入假 fetcher / 假时间）。
///
/// 用户要求「听力材料有封面时也要让 AI 爬取」。照真实使用顺序锁住:
/// 1. RSS 已有可用封面 → 直接用,不联网;
/// 2. 抓到 og:image → 写成功缓存;再进同一集不再抓;30 天后过期重抓;
/// 3. 失败按原因冷却:临时失败(拿不到页面/图不可用)24h、页面无图 30 天,
///    冷却期内不重试(T8:不能一次失败永久拉黑);
/// 4. 超时/抛异常/link 空或非 http → 不抛、返回 null;
/// 5. 同一集并发只发一次请求;
/// 6. 缓存脏数据容错 + 300 条封顶丢最旧 + 长 guid 用哈希 key。
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/services/listening/listening_catalog.dart';
import 'package:readflow/services/listening/listening_cover.dart';
import 'package:readflow/services/material_cover_backfill.dart';

ListeningEpisode _ep({
  String id = 'ep-1',
  String link = 'https://example.com/ep-1',
  String? imageUrl,
}) =>
    ListeningEpisode(
      id: id,
      sourceId: 'npr_life_kit',
      title: '第 $id 集',
      audioUrl: 'https://cdn.example.com/$id.mp3',
      link: link,
      imageUrl: imageUrl,
    );

CoverFetchResult _found(String url) => CoverFetchResult.found(url);

void main() {
  late Directory hiveDir;
  final DateTime t0 = DateTime(2026, 12, 16, 9);

  setUp(() async {
    hiveDir = await Directory.systemTemp.createTemp('hive_listening_cover');
    Hive.init(hiveDir.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
    ListeningCoverService.debugDisableWrites = false;
    await ListeningCoverService.clearAllForTest();
  });

  tearDown(() async {
    ListeningCoverService.debugDisableWrites = false;
    await Hive.deleteFromDisk();
    hiveDir.deleteSync(recursive: true);
  });

  group('缓存 key / 解析 / 封顶（纯函数）', () {
    test('长 guid 用「截断 + 稳定哈希」做 key,不把整条当 key', () {
      final String longId =
          'https://podcast.example.com/guids/${'x' * 220}?ref=abc';
      final String key = ListeningCoverService.cacheKeyOf(longId);
      expect(key.length, lessThan(48));
      expect(key.contains('ref=abc'), isFalse);
      expect(key.contains(longId), isFalse);
      // 跨进程稳定:同一 id 永远同一 key(否则重启后缓存全失效)
      expect(ListeningCoverService.cacheKeyOf(longId), key);
      expect(ListeningCoverService.cacheKeyOf('${longId}x'), isNot(key));
      expect(ListeningCoverService.cacheKeyOf('  '), isEmpty);
      expect(ListeningCoverService.cacheKeyOf('ep-1'),
          isNot(ListeningCoverService.cacheKeyOf('ep-2')));
    });

    test('脏数据当没有:非 map / 坏条目一律跳过、不抛', () {
      expect(parseListeningCoverCache(null), isEmpty);
      expect(parseListeningCoverCache('不是 map'), isEmpty);
      expect(
        parseListeningCoverCache(<String, Object?>{
          'a': 'bad',
          'b': <String, Object?>{'url': 'https://img.example.com/a.jpg'},
          'c': <String, Object?>{'at': 'oops', 'url': 'https://x/y.jpg'},
        }),
        isEmpty,
      );
      final Map<String, ListeningCoverEntry> parsed =
          parseListeningCoverCache(<String, Object?>{
        'ok': <String, Object?>{
          'url': 'https://img.example.com/a.jpg',
          'at': t0.millisecondsSinceEpoch,
        },
        'bad': <String, Object?>{
          'at': t0.millisecondsSinceEpoch,
          'reason': 'pageNoImage',
        },
        'nonhttp': <String, Object?>{
          'url': 'ftp://x/y.jpg',
          'at': t0.millisecondsSinceEpoch,
        },
        'unknown': <String, Object?>{
          'at': t0.millisecondsSinceEpoch,
          'reason': '???',
        },
      });
      expect(parsed['ok']!.url, 'https://img.example.com/a.jpg');
      expect(parsed['bad']!.failure, CoverFetchFailure.pageNoImage);
      expect(parsed.containsKey('nonhttp'), isFalse);
      expect(parsed['unknown']!.failure, CoverFetchFailure.pageUnreachable,
          reason: '认不出的原因按 24h 可重试,不能永久拉黑');
    });

    test('封顶:305 条只留最新 300 条(丢最旧)', () {
      final Map<String, ListeningCoverEntry> all =
          <String, ListeningCoverEntry>{
        for (int i = 1; i <= 305; i++)
          'k$i': ListeningCoverEntry.success(
            'https://img.example.com/$i.jpg',
            t0.add(Duration(minutes: i)),
          ),
      };
      final Map<String, ListeningCoverEntry> capped =
          capListeningCoverCache(all);
      expect(capped.length, kListeningCoverCacheMax);
      expect(capped.containsKey('k1'), isFalse);
      expect(capped.containsKey('k5'), isFalse);
      expect(capped.containsKey('k6'), isTrue);
      expect(capped.containsKey('k305'), isTrue);
    });
  });

  group('resolve:RSS → 缓存 → 抓取', () {
    test('RSS 已有可用封面:直接用,不调用 fetcher', () async {
      int fetched = 0;
      final String? url = await ListeningCoverService.resolve(
        _ep(imageUrl: '  https://cdn.example.com/rss.jpg  '),
        fetch: (String pageUrl) async {
          fetched++;
          return _found('https://img.example.com/should-not-use.jpg');
        },
        now: t0,
      );
      expect(url, 'https://cdn.example.com/rss.jpg');
      expect(fetched, 0);
    });

    test('无 RSS 图 + fetcher 找到:返回并写成功缓存;第二次不再联网', () async {
      int fetched = 0;
      Future<CoverFetchResult> fetcher(String pageUrl) async {
        fetched++;
        expect(pageUrl, 'https://example.com/ep-1',
            reason: '抓的是单集页面,不是音频地址');
        return _found('https://img.example.com/x.jpg');
      }

      final String? first = await ListeningCoverService.resolve(
        _ep(),
        fetch: fetcher,
        now: t0,
      );
      expect(first, 'https://img.example.com/x.jpg');
      expect(fetched, 1);
      expect(
        ListeningCoverService.cachedUrl(
          'ep-1',
          now: t0.add(const Duration(days: 1)),
        ),
        'https://img.example.com/x.jpg',
      );

      // 再进同一集:命中缓存,不调用 fetcher
      final String? second = await ListeningCoverService.resolve(
        _ep(),
        fetch: fetcher,
        now: t0.add(const Duration(days: 1)),
      );
      expect(second, 'https://img.example.com/x.jpg');
      expect(fetched, 1);
      expect(ListeningCoverService.failureOf('ep-1'), isNull);
    });

    test('成功缓存 30 天过期:31 天后重抓,29 天内不抓', () async {
      int fetched = 0;
      Future<CoverFetchResult> fetcher(String pageUrl) async {
        fetched++;
        return fetched == 1
            ? _found('https://img.example.com/old.jpg')
            : _found('https://img.example.com/new.jpg');
      }

      expect(
        await ListeningCoverService.resolve(_ep(), fetch: fetcher, now: t0),
        'https://img.example.com/old.jpg',
      );
      expect(
        await ListeningCoverService.resolve(
          _ep(),
          fetch: fetcher,
          now: t0.add(const Duration(days: 29)),
        ),
        'https://img.example.com/old.jpg',
      );
      expect(fetched, 1, reason: '29 天还在有效期内,不该重抓');
      expect(
        await ListeningCoverService.resolve(
          _ep(),
          fetch: fetcher,
          now: t0.add(const Duration(days: 31)),
        ),
        'https://img.example.com/new.jpg',
      );
      expect(fetched, 2, reason: '30 天过期后要重新抓一次');
    });
  });

  group('失败冷却（T8:不能一次失败永久拉黑）', () {
    test('页面没有 og:image:冷却 30 天,期内不抓;31 天后才再试', () async {
      int fetched = 0;
      Future<CoverFetchResult> noImage(String pageUrl) async {
        fetched++;
        return const CoverFetchResult.failed(
          CoverFetchFailure.pageNoImage,
          '页面里没有 og:image',
        );
      }

      expect(
        await ListeningCoverService.resolve(
          _ep(id: 'ep-noimg'),
          fetch: noImage,
          now: t0,
        ),
        isNull,
      );
      expect(fetched, 1);
      expect(ListeningCoverService.failureOf('ep-noimg')?.failure,
          CoverFetchFailure.pageNoImage);
      // 缓存里存的是 {at, reason},不是"永久拉黑"的布尔值
      final Map<Object?, Object?> raw =
          (Hive.box(AppConstants.hiveBoxSettings)
                  .get(kListeningCoverCacheKey)! as Map)
              .cast<Object?, Object?>();
      final Map<Object?, Object?> entry =
          (raw[ListeningCoverService.cacheKeyOf('ep-noimg')]! as Map)
              .cast<Object?, Object?>();
      expect(entry['reason'], 'pageNoImage');
      expect(entry['at'], t0.millisecondsSinceEpoch);

      // 10 天后仍在冷却期:连 fetcher 都不调
      expect(
        await ListeningCoverService.resolve(
          _ep(id: 'ep-noimg'),
          fetch: noImage,
          now: t0.add(const Duration(days: 10)),
        ),
        isNull,
      );
      expect(fetched, 1);
      // 31 天后:允许再试
      expect(
        await ListeningCoverService.resolve(
          _ep(id: 'ep-noimg'),
          fetch: noImage,
          now: t0.add(const Duration(days: 31)),
        ),
        isNull,
      );
      expect(fetched, 2);
    });

    test('拿不到页面(抛异常):不抛、记 pageUnreachable;25h 后重试成功并清失败', () async {
      int fetched = 0;
      bool fail = true;
      Future<CoverFetchResult> fetcher(String pageUrl) async {
        fetched++;
        if (fail) throw StateError('断网');
        return _found('https://img.example.com/retry.jpg');
      }

      expect(
        await ListeningCoverService.resolve(
          _ep(id: 'ep-boom'),
          fetch: fetcher,
          now: t0,
        ),
        isNull,
      );
      expect(fetched, 1);
      expect(ListeningCoverService.failureOf('ep-boom')?.failure,
          CoverFetchFailure.pageUnreachable);

      // 2 小时后:冷却中,不抓
      expect(
        await ListeningCoverService.resolve(
          _ep(id: 'ep-boom'),
          fetch: fetcher,
          now: t0.add(const Duration(hours: 2)),
        ),
        isNull,
      );
      expect(fetched, 1);

      // 25 小时后:允许重试,这次成功 → 返回地址并清掉失败记录
      fail = false;
      expect(
        await ListeningCoverService.resolve(
          _ep(id: 'ep-boom'),
          fetch: fetcher,
          now: t0.add(const Duration(hours: 25)),
        ),
        'https://img.example.com/retry.jpg',
      );
      expect(fetched, 2);
      expect(ListeningCoverService.failureOf('ep-boom'), isNull);
    });

    test('图片不可用(imageRejected):也是 24h 后可重试', () async {
      int fetched = 0;
      Future<CoverFetchResult> fetcher(String pageUrl) async {
        fetched++;
        return const CoverFetchResult.failed(
          CoverFetchFailure.imageRejected,
          'content-type=text/html',
        );
      }

      expect(
        await ListeningCoverService.resolve(
          _ep(id: 'ep-badimg'),
          fetch: fetcher,
          now: t0,
        ),
        isNull,
      );
      expect(ListeningCoverService.failureOf('ep-badimg')?.failure,
          CoverFetchFailure.imageRejected);
      expect(
        await ListeningCoverService.resolve(
          _ep(id: 'ep-badimg'),
          fetch: fetcher,
          now: t0.add(const Duration(hours: 2)),
        ),
        isNull,
      );
      expect(fetched, 1);
      expect(
        await ListeningCoverService.resolve(
          _ep(id: 'ep-badimg'),
          fetch: fetcher,
          now: t0.add(const Duration(hours: 25)),
        ),
        isNull,
      );
      expect(fetched, 2);
    });

    test('fetcher 挂起/超时:不抛、返回 null、记 pageUnreachable', () async {
      final String? url = await ListeningCoverService.resolve(
        _ep(id: 'ep-hang'),
        fetch: (String pageUrl) => Completer<CoverFetchResult>().future,
        now: t0,
        timeout: const Duration(milliseconds: 40),
      );
      expect(url, isNull);
      expect(ListeningCoverService.failureOf('ep-hang')?.failure,
          CoverFetchFailure.pageUnreachable);
    });
  });

  group('link / 并发 / 缓存容错', () {
    test('link 为空或非 http:直接 null、不调用 fetcher、不写失败缓存', () async {
      int fetched = 0;
      Future<CoverFetchResult> fetcher(String pageUrl) async {
        fetched++;
        return _found('https://img.example.com/x.jpg');
      }

      expect(
        await ListeningCoverService.resolve(
          _ep(id: 'ep-nolink', link: ''),
          fetch: fetcher,
          now: t0,
        ),
        isNull,
      );
      expect(
        await ListeningCoverService.resolve(
          _ep(id: 'ep-ftplink', link: 'ftp://example.com/ep'),
          fetch: fetcher,
          now: t0,
        ),
        isNull,
      );
      expect(
        await ListeningCoverService.resolve(
          _ep(id: 'ep-space', link: '   '),
          fetch: fetcher,
          now: t0,
        ),
        isNull,
      );
      expect(fetched, 0);
      expect(ListeningCoverService.failureOf('ep-nolink'), isNull,
          reason: '没试过就不该记失败:补上 link 后还能抓');

      // 之后补上 link 仍能抓
      expect(
        await ListeningCoverService.resolve(
          _ep(id: 'ep-nolink'),
          fetch: fetcher,
          now: t0,
        ),
        'https://img.example.com/x.jpg',
      );
      expect(fetched, 1);
    });

    test('RSS 的 imageUrl 不可用(非 http):当作没有,继续走抓取', () async {
      int fetched = 0;
      final String? url = await ListeningCoverService.resolve(
        _ep(imageUrl: 'ftp://bad/rss.jpg'),
        fetch: (String pageUrl) async {
          fetched++;
          return _found('https://img.example.com/fetched.jpg');
        },
        now: t0,
      );
      expect(url, 'https://img.example.com/fetched.jpg');
      expect(fetched, 1);
    });

    test('同一集并发两次 resolve:只发一次请求,两边拿到同一个结果', () async {
      int fetched = 0;
      final Completer<CoverFetchResult> gate =
          Completer<CoverFetchResult>();
      Future<CoverFetchResult> slow(String pageUrl) {
        fetched++;
        return gate.future;
      }

      final Future<String?> a = ListeningCoverService.resolve(
        _ep(id: 'ep-same'),
        fetch: slow,
        now: t0,
      );
      final Future<String?> b = ListeningCoverService.resolve(
        _ep(id: 'ep-same'),
        fetch: slow,
        now: t0,
      );
      expect(fetched, 1, reason: '第二次 resolve 必须复用第一次的请求,不能发两次');
      gate.complete(_found('https://img.example.com/same.jpg'));
      expect(await a, 'https://img.example.com/same.jpg');
      expect(await b, 'https://img.example.com/same.jpg');
      expect(fetched, 1);
    });

    test('缓存脏数据(非 map / 坏条目):当没有、不抛,抓到后覆盖', () async {
      final Box<dynamic> box = Hive.box(AppConstants.hiveBoxSettings);
      await box.put(kListeningCoverCacheKey, '不是 map');
      expect(ListeningCoverService.cachedUrl('ep-dirty', now: t0), isNull);
      expect(
        await ListeningCoverService.resolve(
          _ep(id: 'ep-dirty'),
          fetch: (_) async => _found('https://img.example.com/clean.jpg'),
          now: t0,
        ),
        'https://img.example.com/clean.jpg',
      );
      expect(
        ListeningCoverService.cachedUrl('ep-dirty', now: t0),
        'https://img.example.com/clean.jpg',
      );

      await box.put(kListeningCoverCacheKey, <String, Object?>{
        ListeningCoverService.cacheKeyOf('ep-dirty2'): 'bad',
        ListeningCoverService.cacheKeyOf('ep-dirty3'): <String, Object?>{
          'at': 'oops',
          'url': 'https://img.example.com/a.jpg',
        },
        ListeningCoverService.cacheKeyOf('ep-dirty4'): <String, Object?>{
          'at': t0.millisecondsSinceEpoch,
          'url': 'javascript:alert(1)',
        },
      });
      expect(ListeningCoverService.cachedUrl('ep-dirty2', now: t0), isNull);
      expect(ListeningCoverService.cachedUrl('ep-dirty3', now: t0), isNull);
      expect(ListeningCoverService.cachedUrl('ep-dirty4', now: t0), isNull);
      // 脏缓存不挡抓取
      expect(
        await ListeningCoverService.resolve(
          _ep(id: 'ep-dirty2'),
          fetch: (_) async => _found('https://img.example.com/clean2.jpg'),
          now: t0,
        ),
        'https://img.example.com/clean2.jpg',
      );
    });

    test('缓存封顶 300 条:写 301 条丢最旧,最新那条还在', () async {
      for (int i = 1; i <= 301; i++) {
        final String id = 'ep-cap-$i';
        expect(
          await ListeningCoverService.resolve(
            _ep(id: id, link: 'https://example.com/cap/$i'),
            fetch: (_) async => _found('https://img.example.com/$i.jpg'),
            now: t0.add(Duration(seconds: i)),
          ),
          'https://img.example.com/$i.jpg',
        );
      }
      final Map<String, ListeningCoverEntry> cache =
          parseListeningCoverCache(
        Hive.box(AppConstants.hiveBoxSettings).get(kListeningCoverCacheKey),
      );
      expect(cache.length, kListeningCoverCacheMax);
      expect(
        cache.containsKey(ListeningCoverService.cacheKeyOf('ep-cap-1')),
        isFalse,
        reason: '最旧的被丢掉',
      );
      expect(
        cache.containsKey(ListeningCoverService.cacheKeyOf('ep-cap-301')),
        isTrue,
      );
      expect(
        ListeningCoverService.cachedUrl(
          'ep-cap-1',
          now: t0.add(const Duration(seconds: 400)),
        ),
        isNull,
      );
      expect(
        ListeningCoverService.cachedUrl(
          'ep-cap-301',
          now: t0.add(const Duration(seconds: 400)),
        ),
        'https://img.example.com/301.jpg',
      );
    });

    test('超长 guid:key 用截断+哈希,缓存仍能命中', () async {
      final String longId =
          'https://podcast.example.com/guids/${'x' * 220}?ref=abc';
      final String key = ListeningCoverService.cacheKeyOf(longId);
      expect(key.length, lessThan(48));
      int fetched = 0;
      Future<CoverFetchResult> fetcher(String pageUrl) async {
        fetched++;
        return _found('https://img.example.com/long.jpg');
      }

      expect(
        await ListeningCoverService.resolve(
          _ep(id: longId),
          fetch: fetcher,
          now: t0,
        ),
        'https://img.example.com/long.jpg',
      );
      expect(
        await ListeningCoverService.resolve(
          _ep(id: longId),
          fetch: fetcher,
          now: t0,
        ),
        'https://img.example.com/long.jpg',
      );
      expect(fetched, 1);
      final Map<Object?, Object?> raw =
          (Hive.box(AppConstants.hiveBoxSettings)
                  .get(kListeningCoverCacheKey)! as Map)
              .cast<Object?, Object?>();
      expect(raw.keys, contains(key));
      expect(raw.keys.any((Object? k) => '$k'.length > 48), isFalse,
          reason: 'Hive 里不该出现整条 guid 当 key');
    });
  });
}
