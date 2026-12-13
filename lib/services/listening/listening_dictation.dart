/// 听写素材(v2.34)：从**节目页文字**里挑句子，用户听完写下来再核对。
///
/// ## 诚实边界（和前两个练习同一套）
/// - 播客 RSS 只给简介，**没有逐字稿**；这里的文字来自**节目页自身发布的正文**
///   （`MaterialSourceService.fetchAnyUrl` 抓该集链接后的 `plainText`），
///   所以界面上必须写「文字来自节目页，不是逐字稿」；
/// - 听写核对用 [WordDiff] 的词级对比，**不做音素级发音评分**；
/// - 抓不到文字就如实说「这一集没有可用文字」，不留假按钮。
///
/// 缓存：抓过的文字按 episodeId 存 Hive（settings box，上限 20 集），
/// 同一集再进不重复抓页面（省流量，也不给对方站点添麻烦）。
library;

import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../config/constants.dart';
import '../material_source.dart';
import 'listening_catalog.dart';

class ListeningDictation {
  ListeningDictation._();

  static const String keyCache = 'listening_dictation_text';

  /// 一次最多听写几句（再多用户没耐心，也拉长一次练习）
  static const int maxSentences = 4;

  /// 一句太短没练头、太长记不住
  static const int minWords = 6;
  static const int maxWords = 24;

  /// 缓存集数上限
  static const int maxCached = 20;

  /// 从一大段正文里挑听写句（纯函数）。
  ///
  /// 规则：按句末标点/换行切 → 去掉含网址/纯数字/过短过长的 → 去重 → 取前 [maxSentences]。
  static List<String> pickSentences(String text) {
    if (text.trim().isEmpty) return const <String>[];
    final List<String> out = <String>[];
    final Set<String> seen = <String>{};
    for (final String raw in text.split(RegExp(r'[\r\n]+|[.!?]+(?=\s|$)'))) {
      final String s = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (s.isEmpty) continue;
      final int words = s.split(' ').length;
      if (words < minWords || words > maxWords) continue;
      if (s.contains('http') || s.contains('www.')) continue;
      // 纯数字/年份列表、版权行之类不是听写素材
      if (RegExp(r'^[\d\s\W]+$').hasMatch(s)) continue;
      final String key = s.toLowerCase();
      if (!seen.add(key)) continue;
      out.add(s.endsWith('.') ? s : '$s.');
      if (out.length >= maxSentences) break;
    }
    return out;
  }

  /// 抓这一集的节目页文字并挑句；失败/无文字返回 null（界面据此说原因）。
  ///
  /// 先看缓存；没缓存才联网。
  static Future<List<String>?> sentencesFor(
    ListeningEpisode episode, {
    MaterialSourceService? service,
  }) async {
    final List<String>? hit = cached(episode.id);
    if (hit != null && hit.isNotEmpty) return hit;
    final String link = episode.link.trim();
    if (link.isEmpty) return null;
    try {
      final MaterialDoc doc = await (service ?? MaterialSourceService.instance)
          .fetchAnyUrl(link, titleHint: episode.title);
      final List<String> picked = pickSentences(doc.plainText);
      if (picked.isEmpty) return null;
      await saveCache(episode.id, picked);
      return picked;
    } catch (e) {
      debugPrint('ReadFlow 听写文字抓取失败(已降级): $e');
      return null;
    }
  }

  // ── 缓存（Hive settings box） ─────────────────────────────────────────

  static Map<String, Object?> _all() {
    final Object? raw = _box?.get(keyCache);
    if (raw is! Map) return <String, Object?>{};
    final Map<String, Object?> out = <String, Object?>{};
    for (final MapEntry<Object?, Object?> e in raw.entries) {
      if (e.key is String && e.value is List) out[e.key.toString()] = e.value;
    }
    return out;
  }

  static List<String>? cached(String episodeId) {
    final Object? raw = _all()[episodeId];
    if (raw is! List) return null;
    return <String>[
      for (final Object? s in raw)
        if (s is String && s.trim().isNotEmpty) s,
    ];
  }

  static Future<void> saveCache(String episodeId, List<String> sentences) async {
    final Box<dynamic>? box = _box;
    if (box == null) return;
    final Map<String, Object?> all = _all();
    all[episodeId] = sentences;
    // 封顶：settings box 是同步读的，不能无限长
    if (all.length > maxCached) {
      final List<String> keys = all.keys.toList();
      for (final String k in keys.take(all.length - maxCached)) {
        all.remove(k);
      }
    }
    await box.put(keyCache, all);
  }

  static Box<dynamic>? get _box {
    try {
      return Hive.box(AppConstants.hiveBoxSettings);
    } catch (_) {
      return null;
    }
  }
}
