/// 听力进度与收藏(v2.33)。
///
/// 为什么不进 DB:听力进度是**高频小数据**(一集一行:播放到第几秒),
/// 放 Hive 的 `settings` box 就够,还不用改 `dbVersion`/写迁移(路线图 §6 的纪律)。
/// 真要做"听力统计报表"再考虑进 DB。
library;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:hive_flutter/hive_flutter.dart';

import '../../config/constants.dart';
import 'listening_catalog.dart';

/// 一集的本地进度
class ListeningProgress {
  const ListeningProgress({
    required this.episodeId,
    required this.title,
    required this.sourceId,
    required this.position,
    required this.updatedAt,
    this.audioUrl = '',
    this.finished = false,
  });

  final String episodeId;
  final String title;
  final String sourceId;
  final Duration position;
  final DateTime updatedAt;

  /// 音频地址也存一份：「继续听」要能**不重新拉一遍 feed** 就接着播
  final String audioUrl;

  final bool finished;

  Map<String, Object?> toMap() => <String, Object?>{
        'title': title,
        'sourceId': sourceId,
        'audioUrl': audioUrl,
        'positionSec': position.inSeconds,
        'finished': finished,
        'updatedAt': updatedAt.toIso8601String(),
      };

  /// 还原成"单集"（播放页只要这几个字段）
  ListeningEpisode? toEpisode() {
    if (audioUrl.isEmpty) return null;
    return ListeningEpisode(
      id: episodeId,
      sourceId: sourceId,
      title: title,
      audioUrl: audioUrl,
    );
  }

  static ListeningProgress? fromMap(String id, Map<Object?, Object?> raw) {
    if (id.isEmpty) return null;
    final Object? sec = raw['positionSec'];
    final int positionSec = sec is int ? sec : (sec is num ? sec.round() : 0);
    return ListeningProgress(
      episodeId: id,
      title: (raw['title'] ?? '').toString(),
      sourceId: (raw['sourceId'] ?? '').toString(),
      audioUrl: (raw['audioUrl'] ?? '').toString(),
      position: Duration(seconds: positionSec),
      finished: raw['finished'] == true,
      updatedAt:
          DateTime.tryParse((raw['updatedAt'] ?? '').toString()) ?? DateTime(2026),
    );
  }
}

class ListeningStore {
  ListeningStore._();

  static const String keyProgress = 'listening_progress';
  static const String keySaved = 'listening_saved';

  /// 收藏上限:50 集。**必须封顶**——settings box 是同步读的,塞太多会拖慢启动。
  static const int maxSaved = 50;

  static Box<dynamic>? get _box {
    try {
      return Hive.box(AppConstants.hiveBoxSettings);
    } catch (_) {
      return null;
    }
  }

  // ── 进度 ────────────────────────────────────────────────────────────

  static Map<String, Object?> _allProgress() {
    final Object? raw = _box?.get(keyProgress);
    if (raw is! Map) return <String, Object?>{};
    final Map<String, Object?> out = <String, Object?>{};
    for (final MapEntry<Object?, Object?> e in raw.entries) {
      if (e.key is! String || e.value is! Map) continue;
      final Map<String, Object?> entry = <String, Object?>{};
      for (final MapEntry<Object?, Object?> kv in (e.value as Map).entries) {
        if (kv.key is String) entry[kv.key.toString()] = kv.value;
      }
      out[e.key.toString()] = entry;
    }
    return out;
  }

  static ListeningProgress? progressOf(String episodeId) {
    final Map<String, Object?> all = _allProgress();
    final Object? raw = all[episodeId];
    if (raw is! Map) return null;
    return ListeningProgress.fromMap(
      episodeId,
      raw.cast<Object?, Object?>(),
    );
  }

  /// 记住"听到哪了"。播放中节流调用(界面每 5s 一次就够)。
  static Future<void> saveProgress({
    required ListeningEpisode episode,
    required Duration position,
    bool finished = false,
  }) async {
    final Box<dynamic>? box = _box;
    if (box == null) return;
    final Map<String, Object?> all = _allProgress();
    all[episode.id] = <String, Object?>{
      'title': episode.title,
      'sourceId': episode.sourceId,
      'audioUrl': episode.audioUrl,
      'positionSec': position.inSeconds,
      'finished': finished,
      'updatedAt': DateTime.now().toIso8601String(),
    };
    await box.put(keyProgress, all);
  }

  static Future<void> clearProgress(String episodeId) async {
    final Box<dynamic>? box = _box;
    if (box == null) return;
    final Map<String, Object?> all = _allProgress()
      ..remove(episodeId);
    await box.put(keyProgress, all);
  }

  /// "继续听":最近一条未完成的进度(时间倒序)
  static ListeningProgress? latestUnfinished() {
    ListeningProgress? best;
    for (final MapEntry<String, Object?> e in _allProgress().entries) {
      final Object? raw = e.value;
      if (raw is! Map) continue;
      final ListeningProgress? p =
          ListeningProgress.fromMap(e.key, raw.cast<Object?, Object?>());
      if (p == null || p.finished) continue;
      if (best == null || p.updatedAt.isAfter(best.updatedAt)) best = p;
    }
    return best;
  }

  /// 听过的集数(本周/累计都从这一份算)
  static int finishedCount() {
    int n = 0;
    for (final MapEntry<String, Object?> e in _allProgress().entries) {
      final Object? raw = e.value;
      if (raw is Map && raw['finished'] == true) n++;
    }
    return n;
  }

  // ── 收藏 ────────────────────────────────────────────────────────────

  static List<ListeningEpisode> saved() {
    final Object? raw = _box?.get(keySaved);
    if (raw is! List) return const <ListeningEpisode>[];
    final List<ListeningEpisode> out = <ListeningEpisode>[];
    for (final Object? e in raw) {
      if (e is Map) {
        final ListeningEpisode? ep =
            ListeningEpisode.fromMap(<Object?, Object?>{...e});
        if (ep != null) out.add(ep);
      }
    }
    return out;
  }

  static bool isSaved(String episodeId) =>
      saved().any((ListeningEpisode e) => e.id == episodeId);

  /// 收藏 ⇄ 取消收藏。返回操作后是否在收藏里。
  static Future<bool> toggleSaved(ListeningEpisode episode) async {
    final Box<dynamic>? box = _box;
    if (box == null) return false;
    final List<Map<String, Object?>> next = <Map<String, Object?>>[
      for (final ListeningEpisode e in saved())
        if (e.id != episode.id) e.toMap(),
    ];
    final bool nowSaved = next.length == saved().length;
    if (nowSaved) {
      next.insert(0, episode.toMap());
      // 超出上限先丢最旧的(列表尾)
      while (next.length > maxSaved) {
        next.removeLast();
      }
    }
    await box.put(keySaved, next);
    return nowSaved;
  }
}

/// AI 中文导读缓存(v2.38)。
///
/// 为什么缓存：一段导读要一次模型请求，用户来回进出播放页不该每次都重新生成；
/// 存 `episode id → 中文文字`，命中就**0 请求**。
/// 为什么不放 DB：和进度/收藏一样是高频小数据，改表结构要写迁移（路线图 §6 的纪律），
/// 放 settings box 就够。
class ListeningStudyCache {
  ListeningStudyCache._();

  static const String keySummaryCn = 'listening_summary_cn';

  /// 缓存上限：settings box 是**同步读**的，塞太多会拖慢启动
  static const int maxEntries = 120;

  /// 仅测试用：置 true 后不写盘。
  ///
  /// 为什么需要：widget 测试跑在假时钟里，`unawaited` 的真实写盘会在用例结束后
  /// 还在跑，偶发污染后续用例（AGENTS.md 的假时钟坑）。
  @visibleForTesting
  static bool debugDisableWrites = false;

  static Box<dynamic>? get _box {
    try {
      return Hive.box(AppConstants.hiveBoxSettings);
    } catch (_) {
      return null;
    }
  }

  static Map<String, String> _allCn() {
    final Object? raw = _box?.get(keySummaryCn);
    if (raw is! Map) return <String, String>{};
    final Map<String, String> out = <String, String>{};
    for (final MapEntry<Object?, Object?> e in raw.entries) {
      if (e.key is String && e.value is String) {
        final String text = (e.value as String).trim();
        if (text.isNotEmpty) out[e.key.toString()] = text;
      }
    }
    return out;
  }

  /// 这一集缓存过的中文导读(null = 没生成过)
  static String? cachedCn(String episodeId) {
    if (episodeId.isEmpty) return null;
    return _allCn()[episodeId];
  }

  /// 生成完写回(this 只在流式结束后调用一次，不逐块写盘)
  static Future<void> saveCn(String episodeId, String text) async {
    if (debugDisableWrites) return;
    final String body = text.trim();
    if (episodeId.isEmpty || body.isEmpty) return;
    final Box<dynamic>? box = _box;
    if (box == null) return;
    final Map<String, String> next = _allCn()..[episodeId] = body;
    // 超上限丢最旧的(按写入顺序)
    while (next.length > maxEntries) {
      next.remove(next.keys.first);
    }
    await box.put(keySummaryCn, next);
  }

  static Future<void> clear() async {
    final Box<dynamic>? box = _box;
    if (box == null) return;
    await box.delete(keySummaryCn);
  }
}
