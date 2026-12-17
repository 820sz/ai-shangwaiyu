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
import '../material_cover_backfill.dart' show usableMaterialCoverUrl;
import 'listening_artwork_cache.dart';
import 'listening_artwork_fetch.dart';
import 'listening_artwork_parse.dart';
import 'listening_catalog.dart';
import 'listening_cover.dart' show ListeningCoverService;

export 'listening_artwork_cache.dart';
export 'listening_artwork_fetch.dart';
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

/// 单次下载总超时（整张图字节，不只是块间空闲）；v2.41。
const Duration kListeningArtworkDownloadTimeout = Duration(seconds: 45);

/// 每个候选图「下载失败（null/超时/网络错）」时的尝试次数（含首次）；v2.41。
const int kListeningArtworkAttempts = 2;

/// 重试前短暂等待（避免立刻打同一个失败请求）。
const Duration kListeningArtworkRetryDelay = Duration(milliseconds: 400);

/// 本地文件缓存上限：超出按 mtime 删最旧（约 40 × 1.7MB ≈ 68MB 封顶）；v2.41。
const int kListeningArtworkMaxFiles = 40;

/// 取消令牌：切集/退出时 cancel。默认下载把内部 `CancelToken` 传给 Dio，尽量
/// 停掉在途请求；**取消不写失败缓存/不算冷却**（同一集马上再进还能正常抓）。
class ListeningArtworkCancelToken {
  final CancelToken _dio = CancelToken();
  bool _local = false;

  bool get isCancelled => _local || _dio.isCancelled;

  /// 供同库的默认下载使用（Dio CancelToken）。
  CancelToken get dioToken => _dio;

  void cancel() {
    if (_local) return;
    _local = true;
    if (!_dio.isCancelled) _dio.cancel('cancelled');
  }
}

class ListeningArtworkService {
  ListeningArtworkService._();

  static final Map<String, Future<ListeningArtwork?>> _inFlight =
      <String, Future<ListeningArtwork?>>{};

  /// 仅测试用：置 true 后不写 Hive/不落盘（widget 测试假时钟里不碰真实 I/O）。
  @visibleForTesting
  static bool debugDisableWrites = false;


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
    Duration downloadTimeout = kListeningArtworkDownloadTimeout,
    int attempts = kListeningArtworkAttempts,
    Duration retryDelay = kListeningArtworkRetryDelay,
    ListeningArtworkCancelToken? cancel,
    bool force = false,
  }) async {
    try {
      if (cancel?.isCancelled ?? false) return null;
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
        downloadTimeout: downloadTimeout,
        attempts: attempts < 1 ? 1 : attempts,
        retryDelay: retryDelay,
        cancel: cancel,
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
    required Duration downloadTimeout,
    required int attempts,
    required Duration retryDelay,
    required ListeningArtworkCancelToken? cancel,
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

    if (cancel?.isCancelled ?? false) return null;
    if (candidates.isEmpty) {
      if (!canTryPage) return null; // 没 link 也没图：没东西可试，不写失败缓存
      final ListeningArtworkFailure f = pageReachable
          ? ListeningArtworkFailure.noImage
          : ListeningArtworkFailure.pageUnreachable;
      await _writeFailure(key, f, at);
      return null;
    }

    final Directory? dir = cacheDir ?? await _defaultArtworkDir();
    if (cancel?.isCancelled ?? false) return null;
    bool attempted = false;
    for (final ({String url, String source}) c in candidates.take(6)) {
      attempted = true;
      List<int>? bytes;
      // v2.41：下载失败（null/超时/网络错）短暂重试；超时/坏字节不重试
      for (int attempt = 0; attempt < attempts; attempt++) {
        if (cancel?.isCancelled ?? false) return null;
        bytes = await _downloadBytes(
          download,
          c.url,
          timeout,
          downloadTimeout: downloadTimeout,
          cancel: cancel,
        );
        if (cancel?.isCancelled ?? false) return null;
        if (bytes != null && bytes.isNotEmpty) break;
        if (attempt + 1 < attempts) {
          if (retryDelay > Duration.zero) {
            await Future<void>.delayed(retryDelay);
          }
          if (cancel?.isCancelled ?? false) return null;
        }
      }
      if (bytes == null || bytes.isEmpty) continue;
      if (bytes.length > kListeningArtworkMaxBytes) continue;
      if (!looksLikeImageBytes(bytes)) continue;
      if (cancel?.isCancelled ?? false) return null;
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
        pruneArtworkFiles(dir, keepPath: filePath);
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
    if (cancel?.isCancelled ?? false) return null;
    if (attempted) {
      await _writeFailure(key, ListeningArtworkFailure.imageRejected, at);
    }
    return null;
  }

  /// 本地文件缓存上限（v2.41）：把 [dir] 里 `.bin` 按 mtime 从旧到新删到
  /// `maxFiles` 个以内（[keepPath] 永远保留）。只删本服务写的 `art_*.bin`；
  /// 删除失败/目录不可读不抛（下次重进按"文件不在"重抓）。
  static void pruneArtworkFiles(
    Directory dir, {
    required String keepPath,
    int maxFiles = kListeningArtworkMaxFiles,
  }) {
    try {
      if (maxFiles < 1 || !dir.existsSync()) return;
      final List<File> files = dir
          .listSync()
          .whereType<File>()
          .where((File f) =>
              f.path.endsWith('.bin') &&
              f.path.split(Platform.pathSeparator).last.startsWith('art_'))
          .toList();
      if (files.length <= maxFiles) return;
      files.sort((File a, File b) {
        final int t = a.lastModifiedSync().compareTo(b.lastModifiedSync());
        return t != 0 ? t : a.path.compareTo(b.path);
      });
      int excess = files.length - maxFiles;
      for (final File f in files) {
        if (excess <= 0) break;
        if (f.path == keepPath) continue;
        try {
          f.deleteSync();
          excess--;
        } catch (_) {}
      }
    } catch (_) {
      // 清理是尽力而为，绝不拖垮本次大图返回
    }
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
    Duration ioTimeout, {
    Duration? downloadTimeout,
    ListeningArtworkCancelToken? cancel,
  }) async {
    final Duration cap = downloadTimeout ?? ioTimeout;
    try {
      if (cancel?.isCancelled ?? false) return null;
      if (download != null) {
        return await download(url).timeout(cap);
      }
      return await defaultArtworkDownload(
        url,
        timeout: ioTimeout,
        totalTimeout: cap,
        cancelToken: cancel?.dioToken,
      );
    } on TimeoutException {
      debugPrint('ReadFlow 下载听力大图超时($url)');
      return null;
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

  /// 测试专用：清缓存/在途表/注入的 Dio。
  @visibleForTesting
  static Future<void> clearAllForTest() async {
    _inFlight.clear();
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
