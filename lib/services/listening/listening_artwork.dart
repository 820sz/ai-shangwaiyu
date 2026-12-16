/// 听力大图/封面升级（v2.40）：原文图候选 → 解 CDN 包装 → 下载字节到本地缓存。
///
/// 用户原话：「听力的图片工作继续做，尤其是点进去后的大图最好能爬取原文图片」。
///
/// 口径（BRIEF v2.40 §2.2）：
/// 1. 候选顺序：单集页 `og:image` / `twitter:image` / JSON-LD / 正文大图 →
///    RSS `episode.imageUrl` → v2.39 封面地址缓存（兼容老缓存）；
/// 2. 每张候选先过 `unwrapCoverUrl`（brightspot CDN → S3 直链）；
/// 3. 下载字节：Dio 浏览器 UA / 12s 超时 / ≤6MB / content-type 校验 + magic bytes
///    嗅探；成功写 `getApplicationSupportDirectory()/listening_artwork/<hash>.bin`；
/// 4. Hive `listening_artwork_cache`：成功 `{at, url, file, source}` 30 天过期；
///    失败 `{at, reason}`：临时失败 24h、页面无图 30 天；上限 200 集；
/// 5. **即使 RSS 有图也后台解析**：页面原文图优先（升级），失败保留 RSS 网络图；
/// 6. 同集并发 `_inFlight` 合并；**绝不抛**；页面先显示已有图/RSS，结果回来原地换。
///
/// 模型/缓存条目/纯解析分别在 `listening_artwork_cache.dart` 与
/// `listening_artwork_parse.dart`（本文件只做抓取/下载/落盘编排，保持单文件
/// <20KB 的提交闸门）；调用方仍只 import 本文件（全部 re-export）。
library;

import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path_provider/path_provider.dart';

import '../../config/constants.dart';
import '../material_cover_backfill.dart'
    show kCoverFetchUserAgent, usableMaterialCoverUrl;
import 'listening_artwork_cache.dart';
import 'listening_artwork_parse.dart';
import 'listening_catalog.dart';
import 'listening_cover.dart' show ListeningCoverService;

export 'listening_artwork_cache.dart';
export 'listening_artwork_parse.dart'
    show
        artworkCandidatesFromPage,
        kListeningArtworkMaxBytes,
        looksLikeImageBytes,
        unwrapCoverUrl;

/// 抓单集页 HTML（真实默认 [ListeningArtworkService.defaultArtworkPageFetch]）。
typedef ListeningArtworkPageFetcher = Future<String?> Function(String pageUrl);

/// 下载一张图并返回字节（真实默认 [ListeningArtworkService.defaultArtworkDownload]）。
typedef ListeningArtworkDownloader = Future<List<int>?> Function(String imageUrl);

/// 页面侧可注入的大图解析器（真实环境走 [ListeningArtworkService.resolve]）。
typedef ListeningArtworkResolver = Future<ListeningArtwork?> Function(
  ListeningEpisode episode,
);

class ListeningArtworkService {
  ListeningArtworkService._();

  static final Map<String, Future<ListeningArtwork?>> _inFlight =
      <String, Future<ListeningArtwork?>>{};

  /// 仅测试用：置 true 后不写 Hive/不落盘（widget 测试假时钟里不碰真实 I/O）。
  @visibleForTesting
  static bool debugDisableWrites = false;

  static Dio? _dio;

  /// 测试注入直连 Dio 替身（默认下载/抓页不联网）。
  @visibleForTesting
  static void debugInjectDio(Dio? dio) => _dio = dio;

  static Box<dynamic>? get _box {
    try {
      return Hive.box(AppConstants.hiveBoxSettings);
    } catch (_) {
      return null;
    }
  }

  /// 与封面/文稿共用长 guid 哈希口径（不同 Hive key，互不串）。
  static String cacheKeyOf(String episodeId) =>
      ListeningCoverService.cacheKeyOf(episodeId);

  static Map<String, ListeningArtworkEntry> _readCache() {
    final Box<dynamic>? box = _box;
    if (box == null) return <String, ListeningArtworkEntry>{};
    try {
      return parseListeningArtworkCache(box.get(kListeningArtworkCacheKey));
    } catch (e) {
      debugPrint('ReadFlow 读取听力大图缓存失败(按空处理): $e');
      return <String, ListeningArtworkEntry>{};
    }
  }

  /// 已缓存且**文件还在**的大图；没有/过期/文件被清 → null。
  static ListeningArtwork? cached(String episodeId, {DateTime? now}) {
    final String key = cacheKeyOf(episodeId);
    if (key.isEmpty) return null;
    final ListeningArtworkEntry? e = _readCache()[key];
    if (e == null || !e.isSuccess) return null;
    final DateTime at = now ?? DateTime.now();
    if (!e.isFresh(at)) return null;
    final String file = e.file!.trim();
    if (!File(file).existsSync()) return null;
    return ListeningArtwork(
      filePath: file,
      url: e.url!.trim(),
      source: e.source,
    );
  }

  /// 已缓存记录的可用网络地址（成功且未过期；文件不在时回退网络图用）。
  static String? cachedUrl(String episodeId, {DateTime? now}) {
    final String key = cacheKeyOf(episodeId);
    if (key.isEmpty) return null;
    final ListeningArtworkEntry? e = _readCache()[key];
    if (e == null || !e.isSuccess) return null;
    final DateTime at = now ?? DateTime.now();
    return e.isFresh(at) ? e.url!.trim() : null;
  }

  /// 失败记录（测试/诊断用）。
  static ListeningArtworkFailureEntry? failureOf(String episodeId) {
    final String key = cacheKeyOf(episodeId);
    if (key.isEmpty) return null;
    final ListeningArtworkEntry? e = _readCache()[key];
    final ListeningArtworkFailure? f = e?.failure;
    if (e == null || f == null) return null;
    return ListeningArtworkFailureEntry(at: e.at, failure: f);
  }

  /// 解析一集的大图（本地缓存 → 页面原文图 → RSS 图）并下载缓存。
  ///
  /// 同步读缓存、不阻塞播放：页面在 `_open` 里 fire-and-forget 调用；缓存命中
  /// 时几乎立即返回；抓不到返回 null（页面保留 RSS 网络图/耳机占位）。**永不抛**。
  static Future<ListeningArtwork?> resolve(
    ListeningEpisode ep, {
    ListeningArtworkPageFetcher? fetchPage,
    ListeningArtworkDownloader? download,
    Directory? cacheDir,
    DateTime? now,
    Duration timeout = kListeningArtworkFetchTimeout,
    bool force = false,
  }) async {
    try {
      final String key = cacheKeyOf(ep.id);
      final DateTime at = now ?? DateTime.now();
      if (key.isNotEmpty && !force) {
        final ListeningArtworkEntry? entry = _readCache()[key];
        if (entry != null) {
          if (entry.isSuccess && entry.isFresh(at)) {
            final String file = entry.file!.trim();
            if (File(file).existsSync()) {
              return ListeningArtwork(
                filePath: file,
                url: entry.url!.trim(),
                source: entry.source,
              );
            }
            // 文件被清掉了：当作过期重抓（不走冷却）
          } else if (entry.failure != null && entry.inCooldown(at)) {
            return null;
          }
        }
      }
      if (key.isNotEmpty) {
        final Future<ListeningArtwork?>? running = _inFlight[key];
        if (running != null) return running;
      }
      final Future<ListeningArtwork?> job = _resolveNetwork(
        key: key,
        ep: ep,
        fetchPage: fetchPage,
        download: download,
        cacheDir: cacheDir,
        at: at,
        timeout: timeout,
      );
      if (key.isEmpty) return await job;
      _inFlight[key] = job;
      try {
        return await job;
      } finally {
        if (identical(_inFlight[key], job)) _inFlight.remove(key);
      }
    } catch (e) {
      debugPrint('ReadFlow 解析听力大图失败(按无图处理): $e');
      return null;
    }
  }

  static Future<ListeningArtwork?> _resolveNetwork({
    required String key,
    required ListeningEpisode ep,
    required ListeningArtworkPageFetcher? fetchPage,
    required ListeningArtworkDownloader? download,
    required Directory? cacheDir,
    required DateTime at,
    required Duration timeout,
  }) async {
    final String pageUrl = ep.link.trim();
    final bool canTryPage = usableMaterialCoverUrl(pageUrl);
    final List<({String url, String source})> candidates =
        <({String url, String source})>[];
    final Set<String> seen = <String>{};
    void add(String? raw, String source) {
      final String? u = unwrapCoverUrl(raw);
      if (u == null || !usableMaterialCoverUrl(u) || !seen.add(u)) return;
      candidates.add((url: u, source: source));
    }

    bool pageReachable = false;
    if (canTryPage) {
      final String? html = await _fetchPageText(
        fetchPage ?? defaultArtworkPageFetch,
        pageUrl,
        timeout,
      );
      if (html != null && html.trim().isNotEmpty) {
        pageReachable = true;
        for (final String c
            in artworkCandidatesFromPage(html, pageUrl: pageUrl)) {
          add(c, 'page');
        }
      }
    }
    // RSS 图（即使页面有图也作为后续候选：原文图失败还能用 RSS）
    add(ep.imageUrl, 'rss');
    // v2.39 封面 URL 缓存（兼容老缓存：没有本地文件时至少能回退/下载）
    add(ListeningCoverService.cachedUrl(ep.id), 'cache');

    if (candidates.isEmpty) {
      if (!canTryPage) return null; // 没 link 也没图：没东西可试，不写失败缓存
      final ListeningArtworkFailure f = pageReachable
          ? ListeningArtworkFailure.noImage
          : ListeningArtworkFailure.pageUnreachable;
      await _writeFailure(key, f, at);
      return null;
    }

    final Directory? dir = cacheDir ?? await _defaultArtworkDir();
    bool attempted = false;
    for (final ({String url, String source}) c in candidates.take(6)) {
      attempted = true;
      final List<int>? bytes = await _downloadBytes(download, c.url, timeout);
      if (bytes == null || bytes.isEmpty) continue;
      if (bytes.length > kListeningArtworkMaxBytes) continue;
      if (!looksLikeImageBytes(bytes)) continue;
      if (dir == null || debugDisableWrites) {
        // 不能落盘（目录拿不到/测试关写盘）：仍把可用 URL 交给界面做网络回退
        return ListeningArtwork(url: c.url, source: c.source);
      }
      String? filePath;
      try {
        await dir.create(recursive: true);
        final File f = File(
          '${dir.path}${Platform.pathSeparator}${_fileNameFor(c.url)}',
        );
        await f.writeAsBytes(bytes, flush: true);
        filePath = f.path;
      } catch (e) {
        debugPrint('ReadFlow 写听力大图文件失败(回退网络图): $e');
        filePath = null;
      }
      if (filePath == null) {
        return ListeningArtwork(url: c.url, source: c.source);
      }
      await _writeSuccess(
        key,
        url: c.url,
        file: filePath,
        source: c.source,
        at: at,
      );
      return ListeningArtwork(
        filePath: filePath,
        url: c.url,
        source: c.source,
      );
    }
    if (attempted) {
      await _writeFailure(key, ListeningArtworkFailure.imageRejected, at);
    }
    return null;
  }

  static String _fileNameFor(String url) {
    int h = 0x811c9dc5;
    for (final int u in url.codeUnits) {
      h ^= u;
      h = (h * 0x01000193) & 0xffffffff;
    }
    return 'art_${h.toRadixString(16).padLeft(8, '0')}.bin';
  }

  static Future<String?> _fetchPageText(
    ListeningArtworkPageFetcher fetcher,
    String url,
    Duration timeout,
  ) async {
    try {
      final String? r = await fetcher(url).timeout(timeout);
      if (r == null || r.trim().isEmpty) return null;
      return r;
    } catch (e) {
      debugPrint('ReadFlow 抓单集页大图失败($url): ${_short(e)}');
      return null;
    }
  }

  static Future<List<int>?> _downloadBytes(
    ListeningArtworkDownloader? download,
    String url,
    Duration timeout,
  ) async {
    try {
      if (download != null) {
        return await download(url).timeout(timeout);
      }
      return await defaultArtworkDownload(url, timeout: timeout);
    } catch (e) {
      debugPrint('ReadFlow 下载听力大图失败($url): ${_short(e)}');
      return null;
    }
  }

  static Future<Directory?> _defaultArtworkDir() async {
    try {
      final Directory base = await getApplicationSupportDirectory();
      return Directory(
        '${base.path}${Platform.pathSeparator}listening_artwork',
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> _writeSuccess(
    String key, {
    required String url,
    required String file,
    required String source,
    required DateTime at,
  }) =>
      _write(
        key,
        ListeningArtworkEntry(url: url, file: file, source: source, at: at),
      );

  static Future<void> _writeFailure(
    String key,
    ListeningArtworkFailure failure,
    DateTime at,
  ) =>
      _write(key, ListeningArtworkEntry(at: at, failure: failure));

  static Future<void> _write(String key, ListeningArtworkEntry entry) async {
    if (key.isEmpty || debugDisableWrites) return;
    final Box<dynamic>? box = _box;
    if (box == null) return;
    try {
      final Map<String, ListeningArtworkEntry> next = _readCache()
        ..remove(key)
        ..[key] = entry;
      final Map<String, ListeningArtworkEntry> capped =
          capListeningArtworkCache(next);
      await box.put(kListeningArtworkCacheKey, <String, Object?>{
        for (final MapEntry<String, ListeningArtworkEntry> e in capped.entries)
          e.key: e.value.isSuccess
              ? <String, Object?>{
                  'at': e.value.at.millisecondsSinceEpoch,
                  'url': e.value.url!.trim(),
                  'file': e.value.file!.trim(),
                  'source': e.value.source ?? '',
                }
              : <String, Object?>{
                  'at': e.value.at.millisecondsSinceEpoch,
                  'reason': e.value.failure!.name,
                },
      });
    } catch (e) {
      debugPrint('ReadFlow 写听力大图缓存失败(当没缓存): $e');
    }
  }

  /// 默认抓单集页 HTML（浏览器 UA、跟随重定向、12s、只认 2xx 非空）。
  static Future<String?> defaultArtworkPageFetch(String url) async {
    try {
      final Response<String> resp = await _client().get<String>(
        url,
        options: Options(
          responseType: ResponseType.plain,
          followRedirects: true,
          maxRedirects: 5,
          headers: <String, String>{
            'User-Agent': kCoverFetchUserAgent,
            'Accept':
                'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
            'Accept-Language': 'en,zh-CN;q=0.8',
          },
          sendTimeout: kListeningArtworkFetchTimeout,
          receiveTimeout: kListeningArtworkFetchTimeout,
          validateStatus: (int? s) => s != null && s >= 200 && s < 300,
        ),
      );
      final String? data = resp.data;
      return (data == null || data.trim().isEmpty) ? null : data;
    } catch (e) {
      debugPrint('ReadFlow 抓单集页大图失败($url): ${_short(e)}');
      return null;
    }
  }

  /// 默认下载图片字节：浏览器 UA、跟随重定向、content-type 必须 image/*
  /// （octet-stream 放行，靠 magic bytes 兜底）、体积 ≤6MB；失败返回 null。
  static Future<List<int>?> defaultArtworkDownload(
    String url, {
    Duration timeout = kListeningArtworkFetchTimeout,
  }) async {
    try {
      final Response<List<int>> resp = await _client().get<List<int>>(
        url,
        options: Options(
          responseType: ResponseType.bytes,
          followRedirects: true,
          maxRedirects: 5,
          headers: <String, String>{
            'User-Agent': kCoverFetchUserAgent,
            'Accept': 'image/*,*/*;q=0.8',
          },
          sendTimeout: timeout,
          receiveTimeout: timeout,
          validateStatus: (int? s) => s != null && s >= 200 && s < 300,
        ),
      );
      final String type = (resp.headers.value(Headers.contentTypeHeader) ?? '')
          .toLowerCase()
          .trim();
      if (type.isNotEmpty &&
          !type.startsWith('image/') &&
          !type.contains('octet-stream')) {
        return null;
      }
      final int? len = int.tryParse(
        (resp.headers.value(Headers.contentLengthHeader) ?? '').trim(),
      );
      if (len != null && len > kListeningArtworkMaxBytes) return null;
      final List<int>? data = resp.data;
      if (data == null || data.isEmpty) return null;
      if (data.length > kListeningArtworkMaxBytes) return null;
      return data;
    } catch (e) {
      debugPrint('ReadFlow 下载听力大图失败($url): ${_short(e)}');
      return null;
    }
  }

  static Dio _client() {
    final Dio? injected = _dio;
    if (injected != null) return injected;
    _dio = Dio(
      BaseOptions(
        connectTimeout: kListeningArtworkFetchTimeout,
        receiveTimeout: kListeningArtworkFetchTimeout,
        followRedirects: true,
        maxRedirects: 5,
      ),
    );
    return _dio!;
  }

  /// 测试专用：清缓存/在途表/注入的 Dio。
  @visibleForTesting
  static Future<void> clearAllForTest() async {
    _inFlight.clear();
    _dio = null;
    final Box<dynamic>? box = _box;
    if (box == null) return;
    try {
      await box.delete(kListeningArtworkCacheKey);
    } catch (e) {
      debugPrint('ReadFlow 清理听力大图缓存测试数据失败: $e');
    }
  }

  static String _short(Object? error) {
    final String flat = '$error'.replaceAll(RegExp(r'\s+'), ' ').trim();
    return flat.length > 120 ? '${flat.substring(0, 120)}…' : flat;
  }
}
