/// 听力进度与收藏(v2.33)。
///
/// 为什么不进 DB:听力进度是**高频小数据**(一集一行:播放到第几秒),
/// 放 Hive 的 `settings` box 就够,还不用改 `dbVersion`/写迁移(路线图 §6 的纪律)。
/// 真要做"听力统计报表"再考虑进 DB。
library;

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
