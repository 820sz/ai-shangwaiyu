/// 听力大图：结果/失败/缓存条目（v2.40）。
///
/// 从 `listening_artwork.dart` 按功能拆出（模型与缓存纯逻辑，不碰 Dio/文件），
/// 保持单文件 <20KB 的提交闸门；调用方仍只 import `listening_artwork.dart`。
library;

import 'package:flutter/foundation.dart' show immutable;

import '../material_cover_backfill.dart' show usableMaterialCoverUrl;

/// 大图缓存 Hive key（settings box）。
const String kListeningArtworkCacheKey = 'listening_artwork_cache';

/// 缓存条数上限（超出丢最旧）。
const int kListeningArtworkCacheMax = 200;

/// 成功缓存有效期（封面 URL 可能换；30 天后重抓）。
const Duration kListeningArtworkTtl = Duration(days: 30);

/// 临时失败冷却（页面打不开 / 图片被拒 / 超时）。
///
/// v2.41：24h 太长（慢网一次超时一整天看不到大图，只能等）→ 缩到 15 分钟，
/// 过期后重进播放页自动重试；仍不是"每次进页都白等"（15 分钟内不重试）。
const Duration kListeningArtworkTransientRetry = Duration(minutes: 15);

/// 页面可达但没有可用图 → 长期记住（30 天后再试）。
const Duration kListeningArtworkNoImageRetry = Duration(days: 30);

/// 单次抓页/下载兜底超时。
const Duration kListeningArtworkFetchTimeout = Duration(seconds: 12);

/// 一次大图解析的结果：本地文件优先，没有文件时用 [url] 回退网络图。
@immutable
class ListeningArtwork {
  const ListeningArtwork({this.filePath, this.url, this.source});

  /// 已下载到本地的文件绝对路径（`Image.file` 优先用它）
  final String? filePath;

  /// 可显示的网络地址（已解 CDN 包装；文件失败/无文件时的回退）
  final String? url;

  /// 来源：`page` / `rss` / `cache`（诊断/测试用）
  final String? source;

  bool get hasFile => (filePath ?? '').trim().isNotEmpty;
}

/// 大图失败原因（决定冷却时长）。
enum ListeningArtworkFailure {
  /// 单集页/所有候选都拿不到 → 24h 后可重试
  pageUnreachable,

  /// 页面可达但没找到可用图（且没有 RSS 图）→ 30 天后才再试
  noImage,

  /// 找到候选图但下载/校验失败 → 24h 后可重试
  imageRejected;

  Duration get retryAfter => this == noImage
      ? kListeningArtworkNoImageRetry
      : kListeningArtworkTransientRetry;
}

/// 失败记录（测试/诊断用）。
@immutable
class ListeningArtworkFailureEntry {
  const ListeningArtworkFailureEntry({required this.at, required this.failure});

  final DateTime at;
  final ListeningArtworkFailure failure;

  bool inCooldown(DateTime now) => now.difference(at) < failure.retryAfter;
}

/// 缓存里的一条记录。
@immutable
class ListeningArtworkEntry {
  const ListeningArtworkEntry({
    this.url,
    this.file,
    this.source,
    this.failure,
    required this.at,
  });

  final String? url;
  final String? file;
  final String? source;
  final ListeningArtworkFailure? failure;
  final DateTime at;

  bool get isSuccess =>
      failure == null &&
      usableMaterialCoverUrl(url) &&
      (file ?? '').trim().isNotEmpty;

  bool isFresh(DateTime now) => now.difference(at) < kListeningArtworkTtl;

  bool inCooldown(DateTime now) {
    final ListeningArtworkFailure? f = failure;
    if (f == null) return false;
    return now.difference(at) < f.retryAfter;
  }
}

ListeningArtworkFailure listeningArtworkFailureByName(String name) {
  for (final ListeningArtworkFailure f in ListeningArtworkFailure.values) {
    if (f.name == name) return f;
  }
  return ListeningArtworkFailure.pageUnreachable;
}

/// 容错解析缓存（纯函数）：坏条目跳过、不抛、脏数据当没有。
Map<String, ListeningArtworkEntry> parseListeningArtworkCache(Object? raw) {
  final Map<String, ListeningArtworkEntry> out =
      <String, ListeningArtworkEntry>{};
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
    final String file = (value['file'] ?? '').toString().trim();
    if (usableMaterialCoverUrl(url) && file.isNotEmpty) {
      out[k] = ListeningArtworkEntry(
        url: url,
        file: file,
        source: (value['source'] ?? '').toString().trim(),
        at: at,
      );
      return;
    }
    final Object? reasonRaw = value['reason'];
    if (reasonRaw == null) return;
    final String reason = reasonRaw.toString().trim();
    if (reason.isEmpty) return;
    out[k] = ListeningArtworkEntry(
      at: at,
      failure: listeningArtworkFailureByName(reason),
    );
  });
  return out;
}

/// 封顶（纯函数）：按写入顺序丢最旧。
Map<String, ListeningArtworkEntry> capListeningArtworkCache(
  Map<String, ListeningArtworkEntry> entries, {
  int max = kListeningArtworkCacheMax,
}) {
  if (max <= 0) return <String, ListeningArtworkEntry>{};
  if (entries.length <= max) {
    return Map<String, ListeningArtworkEntry>.of(entries);
  }
  final List<MapEntry<String, ListeningArtworkEntry>> all =
      entries.entries.toList();
  return <String, ListeningArtworkEntry>{
    for (final MapEntry<String, ListeningArtworkEntry> e
        in all.sublist(all.length - max))
      e.key: e.value,
  };
}
