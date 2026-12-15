/// 听力封面抓取 + 缓存(v2.39)。
///
/// 用户原话:「听力材料有封面时也要让 AI 爬取(复用 material_cover_backfill 的
/// og:image 抓取思路)」。现状是只有 RSS 的 `imageUrl`,没有就回落耳机图标;
/// 现在按单集页面(`episode.link`)抓 `og:image`。
///
/// 口径(与 `MaterialCoverBackfill` 对齐,但按 episode.id 缓存地址):
/// 1. RSS 已经带了可用 `imageUrl` → 直接用,**不联网**;
/// 2. 抓到的封面按 episode.id 落 Hive 成功缓存(30 天过期,封面 URL 可能换);
/// 3. 失败按原因记 `{at, reason}` 冷却:临时失败 24h、页面无图 30 天;
///    冷却期内不再重试(否则每次进播放页都要等一次 12s 的抓取);
/// 4. 需要抓时只抓 `ep.link`(不是音频地址);`link` 空/非 http → 直接 null;
/// 5. 抓取复用仓库唯一一份 og:image 抓取件 [defaultMaterialCoverFetcher]
///    (浏览器 UA + 跟随重定向 + 12s 超时 + HEAD 校验 content-type/体积);
/// 6. **绝不抛**,返回 `String?`;页面拿到结果再 setState 换图,不阻塞播放链路;
/// 7. 同一集并发 resolve 只发一次请求(`_inFlight` 合并,后到的等同一份结果)。
///
/// 为什么不进 DB:封面 URL 是"一次抓取、长期复用"的小缓存,和听力进度/导读缓存
/// 一样放 settings box 就够,不用改 `dbVersion`/写迁移(路线图 §6 的纪律)。
library;

import 'dart:async';

import 'package:flutter/foundation.dart'
    show debugPrint, immutable, visibleForTesting;
import 'package:hive_flutter/hive_flutter.dart';

import '../../config/constants.dart';
import '../material_cover_backfill.dart';
import 'listening_catalog.dart';

/// 页面侧可注入的封面解析器(真实环境走 [ListeningCoverService.resolve])。
typedef ListeningCoverResolver = Future<String?> Function(
  ListeningEpisode episode,
);

/// 抓一集封面的实现(生产默认 [defaultMaterialCoverFetcher],测试注入假件)。
typedef ListeningCoverFetcher = Future<CoverFetchResult> Function(
  String pageUrl,
);

/// 封面缓存的 Hive key(settings box)。
const String kListeningCoverCacheKey = 'listening_cover_cache';

/// 缓存上限:settings box 是同步读的,不能无限长;超出丢最旧。
const int kListeningCoverCacheMax = 300;

/// 成功缓存的有效期:封面 URL 可能换(站点改版/CDN 签名),30 天后重抓一次。
const Duration kListeningCoverTtl = Duration(days: 30);

/// 单次抓取兜底超时(与 `defaultMaterialCoverFetcher` 自己的 12s 对齐)。
const Duration kListeningCoverFetchTimeout = Duration(seconds: 12);

/// 缓存里的一条记录:成功带 `url`,失败带 `reason`,都带 `at`。
@immutable
class ListeningCoverEntry {
  const ListeningCoverEntry._({this.url, required this.at, this.failure});

  const ListeningCoverEntry.success(String url, DateTime at)
      : this._(url: url, at: at);

  const ListeningCoverEntry.failed(CoverFetchFailure failure, DateTime at)
      : this._(failure: failure, at: at);

  final String? url;
  final DateTime at;
  final CoverFetchFailure? failure;

  /// 是不是一条可用的成功记录(有 http(s) 地址)
  bool get isSuccess => failure == null && usableMaterialCoverUrl(url);

  /// 成功记录在 [now] 是否还没过期(30 天)
  bool isFresh(DateTime now) => now.difference(at) < kListeningCoverTtl;

  /// 成功记录在 [now] 是否可用(成功且未过期)
  bool usableAt(DateTime now) => isSuccess && isFresh(now);

  /// 失败记录在 [now] 是否还在冷却期(现在不该再试)
  bool inCooldown(DateTime now) {
    final CoverFetchFailure? f = failure;
    if (f == null) return false;
    return now.difference(at) < f.retryAfter;
  }
}

/// 失败原因名 → 枚举;认不出按「拿不到页面」处理(24h 后可重试,宁可再试)。
CoverFetchFailure listeningCoverFailureByName(String name) {
  for (final CoverFetchFailure f in CoverFetchFailure.values) {
    if (f.name == name) return f;
  }
  return CoverFetchFailure.pageUnreachable;
}

/// 容错解析缓存原始值(纯函数):坏条目跳过、不抛;旧/脏数据当没有。
///
/// 结构:`{cacheKey: {url, at} | {at, reason}}`(at 为毫秒时间戳)。
Map<String, ListeningCoverEntry> parseListeningCoverCache(Object? raw) {
  final Map<String, ListeningCoverEntry> out = <String, ListeningCoverEntry>{};
  if (raw is! Map) return out;
  raw.forEach((Object? key, Object? value) {
    final String k = (key ?? '').toString().trim();
    if (k.isEmpty || value is! Map) return;
    final Object? atRaw = value['at'];
    final int? ms = atRaw is int
        ? atRaw
        : (atRaw is num
              ? atRaw.toInt()
              : int.tryParse('${atRaw ?? ''}'.trim()));
    if (ms == null || ms <= 0) return;
    final DateTime at = DateTime.fromMillisecondsSinceEpoch(ms);
    final String url = (value['url'] ?? '').toString().trim();
    if (usableMaterialCoverUrl(url)) {
      out[k] = ListeningCoverEntry.success(url, at);
      return;
    }
    final Object? reasonRaw = value['reason'];
    if (reasonRaw == null) return;
    final String reason = reasonRaw.toString().trim();
    if (reason.isEmpty) return;
    out[k] = ListeningCoverEntry.failed(
      listeningCoverFailureByName(reason),
      at,
    );
  });
  return out;
}

/// 缓存封顶(纯函数):保持 Map 迭代顺序(= 写入顺序),超出丢最旧的前几条。
Map<String, ListeningCoverEntry> capListeningCoverCache(
  Map<String, ListeningCoverEntry> entries, {
  int max = kListeningCoverCacheMax,
}) {
  if (max <= 0) return <String, ListeningCoverEntry>{};
  if (entries.length <= max) {
    return Map<String, ListeningCoverEntry>.of(entries);
  }
  final List<MapEntry<String, ListeningCoverEntry>> all = entries.entries
      .toList();
  return <String, ListeningCoverEntry>{
    for (final MapEntry<String, ListeningCoverEntry> e
        in all.sublist(all.length - max))
      e.key: e.value,
  };
}

class ListeningCoverService {
  ListeningCoverService._();

  /// 本进程内正在抓的封面:同一集并发 resolve 只发一次请求。
  static final Map<String, Future<String?>> _inFlight =
      <String, Future<String?>>{};

  /// 仅测试用:置 true 后不写盘。
  ///
  /// 为什么需要:widget 测试跑在假时钟里,`await` 真实写盘会挂住;缓存命中路径
  /// 不写盘,但注入假 fetcher 走"抓到封面"路径时要用它关掉落盘。
  @visibleForTesting
  static bool debugDisableWrites = false;

  static Box<dynamic>? get _box {
    try {
      return Hive.box(AppConstants.hiveBoxSettings);
    } catch (_) {
      // Hive 还没打开(冷启动早期/测试没初始化):当"没有缓存",不崩
      return null;
    }
  }

  /// episode.id → 缓存 key(纯函数、跨进程稳定)。
  ///
  /// guid 可能很长(整条 URL/长串):直接当 key 会把 settings box 撑大;
  /// 短 id 原样用(方便排查),长 id 取前 24 字符 + 稳定 FNV-1a 32 位哈希。
  static String cacheKeyOf(String episodeId) {
    final String s = episodeId.trim();
    if (s.isEmpty) return '';
    if (s.length <= 48) return 'c:$s';
    return 'c:${s.substring(0, 24)}~${_fnv1a32(s)}';
  }

  static String _fnv1a32(String s) {
    int h = 0x811c9dc5;
    for (final int u in s.codeUnits) {
      h ^= u;
      h = (h * 0x01000193) & 0xffffffff;
    }
    return h.toRadixString(16).padLeft(8, '0');
  }

  static Map<String, ListeningCoverEntry> _readCache() {
    final Box<dynamic>? box = _box;
    if (box == null) return <String, ListeningCoverEntry>{};
    try {
      return parseListeningCoverCache(box.get(kListeningCoverCacheKey));
    } catch (e) {
      debugPrint('ReadFlow 读取听力封面缓存失败(按空处理): $e');
      return <String, ListeningCoverEntry>{};
    }
  }

  /// 这一集已缓存的可用封面(成功且未过期);没有/脏数据 → null。
  static String? cachedUrl(String episodeId, {DateTime? now}) {
    final String key = cacheKeyOf(episodeId);
    if (key.isEmpty) return null;
    final ListeningCoverEntry? e = _readCache()[key];
    if (e == null) return null;
    final DateTime at = now ?? DateTime.now();
    return e.usableAt(at) ? e.url!.trim() : null;
  }

  /// 这一集的失败记录(成功或没记录 → null;测试/诊断用)。
  static CoverFailureEntry? failureOf(String episodeId) {
    final String key = cacheKeyOf(episodeId);
    if (key.isEmpty) return null;
    final ListeningCoverEntry? e = _readCache()[key];
    final CoverFetchFailure? f = e?.failure;
    if (e == null || f == null) return null;
    return CoverFailureEntry(at: e.at, failure: f);
  }

  /// 解析一集可用的封面地址(缓存 → 抓取);没有就返回 null。**永不抛**。
  ///
  /// 不会阻塞播放:页面在 `initState`/切集时 fire-and-forget 调用,结果回来
  /// 再 setState 换图;回调里的 `fetch`/`now`/`timeout` 都只为测试注入。
  static Future<String?> resolve(
    ListeningEpisode ep, {
    ListeningCoverFetcher? fetch,
    DateTime? now,
    Duration timeout = kListeningCoverFetchTimeout,
  }) async {
    try {
      // 1) RSS 已经带了可用封面:直接用,不联网
      final String direct = (ep.imageUrl ?? '').trim();
      if (usableMaterialCoverUrl(direct)) return direct;

      final String key = cacheKeyOf(ep.id);
      if (key.isEmpty) return null;
      final DateTime at = now ?? DateTime.now();
      final ListeningCoverEntry? entry = _readCache()[key];
      // 2) 命中成功缓存(未过期):直接返回,不联网
      if (entry != null && entry.usableAt(at)) return entry.url!.trim();
      // 3) 命中失败缓存且在冷却期:不重试(避免每次进播放页都白等 12s)
      if (entry != null && entry.inCooldown(at)) return null;

      // 4) 抓单集页面(不是音频地址);link 空/非 http 直接放弃,不抓
      final String pageUrl = ep.link.trim();
      if (!usableMaterialCoverUrl(pageUrl)) return null;

      // 8) 同一集并发:后到的等先到的那一次请求,不发两次
      final Future<String?>? running = _inFlight[key];
      if (running != null) return running;

      final Future<String?> job = _fetchAndStore(
        key: key,
        pageUrl: pageUrl,
        fetch: fetch,
        at: at,
        timeout: timeout,
      );
      _inFlight[key] = job;
      try {
        return await job;
      } finally {
        if (identical(_inFlight[key], job)) _inFlight.remove(key);
      }
    } catch (e) {
      // 兜底:对页面来说只有"有封面/没封面",绝不把异常抛给播放链路
      debugPrint('ReadFlow 解析听力封面失败(按无封面处理): $e');
      return null;
    }
  }

  static Future<String?> _fetchAndStore({
    required String key,
    required String pageUrl,
    required ListeningCoverFetcher? fetch,
    required DateTime at,
    required Duration timeout,
  }) async {
    CoverFetchResult result;
    try {
      final ListeningCoverFetcher fetcher = fetch ?? defaultMaterialCoverFetcher;
      result = await fetcher(pageUrl).timeout(timeout);
    } catch (e) {
      // 超时/断网/解析崩了:都只是"这次没图"
      debugPrint('ReadFlow 抓听力封面失败($pageUrl): $e');
      result = CoverFetchResult.failed(CoverFetchFailure.pageUnreachable, '$e');
    }
    final String cover = (result.coverUrl ?? '').trim();
    if (result.ok && usableMaterialCoverUrl(cover)) {
      await _write(key, ListeningCoverEntry.success(cover, at));
      return cover;
    }
    final CoverFetchFailure reason =
        result.failure ?? CoverFetchFailure.imageRejected;
    await _write(key, ListeningCoverEntry.failed(reason, at));
    return null;
  }

  /// 写一条缓存(成功覆盖旧失败;失败覆盖旧成功);写失败不抛。
  static Future<void> _write(String key, ListeningCoverEntry entry) async {
    if (debugDisableWrites) return;
    final Box<dynamic>? box = _box;
    if (box == null) return;
    try {
      // remove 再写:覆盖时把这条挪到 Map 尾部(= 最新),封顶时不会误丢
      final Map<String, ListeningCoverEntry> next = _readCache()
        ..remove(key)
        ..[key] = entry;
      final Map<String, ListeningCoverEntry> capped =
          capListeningCoverCache(next);
      await box.put(kListeningCoverCacheKey, <String, Object?>{
        for (final MapEntry<String, ListeningCoverEntry> e in capped.entries)
          e.key: e.value.isSuccess
              ? <String, Object?>{
                  'url': e.value.url!.trim(),
                  'at': e.value.at.millisecondsSinceEpoch,
                }
              : <String, Object?>{
                  'at': e.value.at.millisecondsSinceEpoch,
                  'reason': e.value.failure!.name,
                },
      });
    } catch (e) {
      debugPrint('ReadFlow 写听力封面缓存失败(当没缓存): $e');
    }
  }

  /// 测试专用:清掉封面缓存,别让它串到下一个用例。
  @visibleForTesting
  static Future<void> clearAllForTest() async {
    _inFlight.clear();
    final Box<dynamic>? box = _box;
    if (box == null) return;
    try {
      await box.delete(kListeningCoverCacheKey);
    } catch (e) {
      debugPrint('ReadFlow 清理听力封面缓存测试数据失败: $e');
    }
  }
}
