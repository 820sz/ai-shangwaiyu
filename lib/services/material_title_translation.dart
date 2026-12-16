/// 材料标题的**中文译名**批量翻译 + Hive 缓存（v2.40，新建可复用）。
///
/// 为什么单独一个服务（用户原话：「压根不是中文翻译主标题，子标题英文原文标题」）：
/// - 「按方向找」的条目来自 NPR / ScienceDaily / Phys.org 等英文公开源，标题全英文；
///   卡片要 **中文译名主标题 + 英文原题副标题**，需要把一批英文标题批量译成中文；
/// - `DeepseekApiService.translateTitles` 已经存在（批量 ≤20 条/次、返回 {en: cn}），
///   但旧调用只在导入单篇时用；这里补上：**批量、缓存、冷却、并发去重、可注入替身**；
/// - 设计成纯服务（不依赖 BuildContext / 页面），材料中心首页以后也能直接复用。
///
/// 纪律：
/// - 未配置 API / 失败 / 超时 → 返回已拿到的部分，**不抛**、不阻塞页面（没译出就只显示英文）；
/// - 缓存按**归一英文标题**存 Hive（settings box，key 见 [cacheKey]）：
///   成功 30 天；失败短冷却 6 小时（避免每次进页都重试一遍烂标题）；上限 500 条；
/// - 同进程 in-flight 去重：同一批/同一标题并发请求只发一次 API；
/// - 译文不合格（没有汉字 / 与英文原题相同）当失败处理，绝不在卡片上拼「英文(英文)」。
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:hive_flutter/hive_flutter.dart';

import '../config/constants.dart';
import 'deepseek_api.dart';

/// 一条标题 → 中文译名（入参英文标题列表，返回 `{英文标题: 中文译名}`）。测试注入假实现。
typedef TitleBatchTranslator = Future<Map<String, String>> Function(
  List<String> titles,
);

/// 归一英文标题（缓存键）：去首尾空白、压内部空白、转小写。
String normalizeMaterialTitleKey(String title) =>
    title.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

/// 译文是否可用：必须含汉字、不能和英文原题相同（忽略空白/大小写）、至少 2 字。
bool isUsableChineseTitle(String english, String chinese) {
  final cn = chinese.trim();
  if (cn.length < 2) return false;
  if (!RegExp(r'[\u4e00-\u9fff]').hasMatch(cn)) return false;
  if (normalizeMaterialTitleKey(cn) == normalizeMaterialTitleKey(english)) {
    return false;
  }
  return true;
}

/// 标题译名服务（可注入 translator / 时钟 / 关闭缓存；默认走 [DeepseekApiService]）。
class MaterialTitleTranslation {
  MaterialTitleTranslation({
    TitleBatchTranslator? translator,
    DateTime Function()? clock,
  })  : _translator = translator,
        _clock = clock ?? DateTime.now;

  /// 全 App 共用一份（页面默认用它；测试用独立实例 + 假 translator）。
  static final MaterialTitleTranslation shared = MaterialTitleTranslation();

  /// Hive settings box 里的缓存键。
  static const String cacheKey = 'material_title_translation_cache';

  /// 每批最多几条（与 `DeepseekApiService.translateTitles` 的 ≤20 对齐）。
  static const int batchSize = 20;

  /// 成功缓存的有效期 / 上限。
  static const Duration successTtl = Duration(days: 30);
  static const int maxEntries = 500;

  /// 失败后的冷却（同标题 6 小时内不再重试；失败不写成功缓存）。
  static const Duration failureTtl = Duration(hours: 6);
  static const int maxFailedEntries = 200;

  final TitleBatchTranslator? _translator;
  final DateTime Function() _clock;

  /// 同进程 in-flight：归一标题 → 该标题中文译名（失败/没译出为 null）。
  final Map<String, Future<String?>> _inflight = <String, Future<String?>>{};

  static Future<Map<String, String>> _defaultTranslator(
    List<String> titles,
  ) =>
      DeepseekApiService().translateTitles(titles);

  /// 批量翻译 [titles]（自动跳过命中缓存 / 冷却中 / 已在请求中的标题）。
  ///
  /// 返回 `{入参英文标题（trim 后）: 中文译名}`；没译出的标题**不出现在结果里**
  /// （调用方保持英文主标题即可）。永不抛。
  Future<Map<String, String>> translateAll(List<String> titles) async {
    if (titles.isEmpty) return const <String, String>{};
    final DateTime now = _clock();
    final _TitleCacheStore store = _readStore();
    final out = <String, String>{};
    final misses = <String>[];
    final seenKeys = <String>{};
    final waiting = <String, Future<String?>>{};

    for (final String raw in titles) {
      final String title = raw.trim();
      if (title.isEmpty) continue;
      final String key = normalizeMaterialTitleKey(title);
      final _CachedTitle? hit = store.entries[key];
      if (hit != null && hit.cn.isNotEmpty) {
        final Duration age = now.difference(hit.at);
        if (!age.isNegative && age < successTtl) {
          out[title] = hit.cn;
          continue;
        }
      }
      final DateTime? failedAt = store.failed[key];
      if (failedAt != null) {
        final Duration age = now.difference(failedAt);
        if (!age.isNegative && age < failureTtl) continue;
      }
      final Future<String?>? pending = _inflight[key];
      if (pending != null) {
        waiting[title] = pending;
        continue;
      }
      if (seenKeys.add(key)) misses.add(title);
    }

    for (var i = 0; i < misses.length; i += batchSize) {
      final int end = i + batchSize > misses.length ? misses.length : i + batchSize;
      final chunk = misses.sublist(i, end);
      out.addAll(await _runBatch(chunk, now));
    }
    for (final MapEntry<String, Future<String?>> e in waiting.entries) {
      try {
        final String? cn = await e.value;
        if (cn != null && cn.isNotEmpty) out[e.key] = cn;
      } catch (_) {
        // 另一批失败：按没译出处理（调用方回落英文）
      }
    }
    return out;
  }

  /// 跑一批（≤20）：设置 in-flight → 调 translator → 校验 → 写缓存；失败/异常都不抛。
  Future<Map<String, String>> _runBatch(List<String> chunk, DateTime now) async {
    final Completer<Map<String, String>> completer =
        Completer<Map<String, String>>();
    final Future<Map<String, String>> pending = completer.future;
    for (final String title in chunk) {
      _inflight[normalizeMaterialTitleKey(title)] =
          pending.then((Map<String, String> m) => m[title]);
    }
    final resolved = <String, String>{};
    final failedTitles = <String>[];
    try {
      Map<String, String> raw = const <String, String>{};
      try {
        raw = await (_translator ?? _defaultTranslator)(chunk);
      } catch (e) {
        debugPrint('ReadFlow 标题翻译失败(保持英文): $e');
        raw = const <String, String>{};
      }
      for (final String title in chunk) {
        final String? cn = _lookupTranslation(raw, title);
        if (cn != null && isUsableChineseTitle(title, cn)) {
          resolved[title] = cn.trim();
        } else {
          failedTitles.add(title);
        }
      }
      if (!completer.isCompleted) completer.complete(resolved);
      // 写入时间用**落盘这一刻**（批量翻译里每一批耗时不同；裁剪按 at 排序才准）
      await _saveOutcome(resolved, failedTitles, _clock());
    } finally {
      for (final String title in chunk) {
        _inflight.remove(normalizeMaterialTitleKey(title));
      }
      if (!completer.isCompleted) completer.complete(resolved);
    }
    return resolved;
  }

  /// 从模型返回的 `{en: cn}` 里找 title 的译文：先精确，再按归一 key 容错。
  String? _lookupTranslation(Map<String, String> raw, String title) {
    final String? direct = raw[title];
    if (direct != null && direct.trim().isNotEmpty) return direct;
    final String key = normalizeMaterialTitleKey(title);
    for (final MapEntry<String, String> e in raw.entries) {
      if (normalizeMaterialTitleKey(e.key) == key &&
          e.value.trim().isNotEmpty) {
        return e.value;
      }
    }
    return null;
  }

  // ── Hive 缓存读写（任何 Hive 异常都降级为"无缓存"，不影响翻译结果）──

  _TitleCacheStore _readStore() {
    try {
      final Object? raw = Hive.box(AppConstants.hiveBoxSettings).get(cacheKey);
      if (raw == null) return _TitleCacheStore.empty();
      Object? decoded = raw;
      if (decoded is String) {
        if (decoded.trim().isEmpty) return _TitleCacheStore.empty();
        decoded = jsonDecode(decoded);
      }
      if (decoded is! Map) return _TitleCacheStore.empty();
      final map = <String, Object?>{};
      decoded.forEach((Object? k, Object? v) => map['$k'] = v);
      final entries = <String, _CachedTitle>{};
      final rawEntries = map['entries'];
      if (rawEntries is Map) {
        rawEntries.forEach((Object? k, Object? v) {
          if (v is! Map) return;
          final cn = '${v['cn'] ?? ''}'.trim();
          final atMs = v['at'];
          final at = atMs is num
              ? DateTime.fromMillisecondsSinceEpoch(atMs.toInt())
              : null;
          if (cn.isNotEmpty && at != null) {
            entries['$k'] = _CachedTitle(cn: cn, at: at);
          }
        });
      }
      final failed = <String, DateTime>{};
      final rawFailed = map['failed'];
      if (rawFailed is Map) {
        rawFailed.forEach((Object? k, Object? v) {
          if (v is num) {
            failed['$k'] = DateTime.fromMillisecondsSinceEpoch(v.toInt());
          }
        });
      }
      return _TitleCacheStore(entries: entries, failed: failed);
    } catch (e) {
      debugPrint('ReadFlow 标题翻译缓存读取失败(当无缓存): $e');
      return _TitleCacheStore.empty();
    }
  }

  Future<void> _saveOutcome(
    Map<String, String> resolved,
    List<String> failedTitles,
    DateTime now,
  ) async {
    if (resolved.isEmpty && failedTitles.isEmpty) return;
    try {
      final _TitleCacheStore store = _readStore();
      final int nowMs = now.millisecondsSinceEpoch;
      for (final MapEntry<String, String> e in resolved.entries) {
        store.entries[normalizeMaterialTitleKey(e.key)] =
            _CachedTitle(cn: e.value, at: now);
        store.failed.remove(normalizeMaterialTitleKey(e.key));
      }
      for (final String title in failedTitles) {
        final String key = normalizeMaterialTitleKey(title);
        if (store.entries.containsKey(key)) continue;
        store.failed[key] = now;
      }
      _prune(store.entries, maxEntries);
      _prune(store.failed, maxFailedEntries);
      await _writeStore(store, nowMs);
    } catch (e) {
      debugPrint('ReadFlow 标题翻译缓存写入失败(忽略): $e');
    }
  }

  static void _prune<T>(Map<String, T> map, int max) {
    if (map.length <= max) return;
    final keys = map.keys.toList()
      ..sort((a, b) {
        final ta = _atOf(map[a]);
        final tb = _atOf(map[b]);
        return tb.compareTo(ta);
      });
    for (final String key in keys.skip(max)) {
      map.remove(key);
    }
  }

  static int _atOf(Object? value) {
    if (value is _CachedTitle) return value.at.millisecondsSinceEpoch;
    if (value is DateTime) return value.millisecondsSinceEpoch;
    return 0;
  }

  Future<void> _writeStore(_TitleCacheStore store, int nowMs) async {
    final entries = <String, Object?>{};
    store.entries.forEach((String k, _CachedTitle v) {
      entries[k] = <String, Object?>{
        'cn': v.cn,
        'at': v.at.millisecondsSinceEpoch,
      };
    });
    final failed = <String, Object?>{};
    store.failed.forEach((String k, DateTime v) {
      failed[k] = v.millisecondsSinceEpoch;
    });
    await Hive.box(AppConstants.hiveBoxSettings).put(
      cacheKey,
      jsonEncode(<String, Object?>{
        'entries': entries,
        'failed': failed,
        'saved_at': nowMs,
      }),
    );
  }

  /// 清空翻译缓存（测试/设置里"重新翻译"用）；Hive 未打开时不抛。
  static Future<void> clearCache() async {
    try {
      await Hive.box(AppConstants.hiveBoxSettings).delete(cacheKey);
    } catch (e) {
      debugPrint('ReadFlow 清空标题翻译缓存失败(忽略): $e');
    }
  }
}

class _CachedTitle {
  const _CachedTitle({required this.cn, required this.at});
  final String cn;
  final DateTime at;
}

class _TitleCacheStore {
  _TitleCacheStore({required this.entries, required this.failed});
  factory _TitleCacheStore.empty() =>
      _TitleCacheStore(entries: <String, _CachedTitle>{}, failed: <String, DateTime>{});
  final Map<String, _CachedTitle> entries;
  final Map<String, DateTime> failed;
}
