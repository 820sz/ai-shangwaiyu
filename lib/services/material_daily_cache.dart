/// 材料中心「今日精读」的**当日缓存 + TTL**（v2.39）。
///
/// 用户原话（2026-12-16）：「材料中心"死数据"：每日精读与搜索材料不更新、没有发布
/// 时间 → 接上发布时间、刷新/TTL、能真的更新」。
///
/// 为什么要有缓存：进页面先读 Hive 里的当日结果**立即显示**（不空屏、不等网络），
/// 同时判断新鲜度：
/// - 同一自然日 + 未过 [kMaterialDailyCacheTtl]（6 小时）→ 直接用，不联网；
/// - 过了 TTL 或跨天 → 先显示旧缓存，**后台真的重新拉**（`material_center_screen`）；
/// - 拉成功 → 覆盖缓存并更新"更新于 HH:mm"；拉失败 → **保留旧缓存**、如实显示
///   "上次更新 · HH:mm"（不假装成功、不清空）。
///
/// 只缓存**公开源候选**（书库兜底是本地数据，每次按最新进度重算，不缓存）。
/// Hive 存在 settings box 的 [kMaterialDailyCacheKey]（`{day, fetchedAt, items}`），
/// 复用 `material_hide_ledger.dart` 的 [materialLedgerBox]（Hive 未开时按"没有缓存"
/// 处理，绝不抛）。
library;

import 'package:flutter/foundation.dart' show debugPrint;

import 'material_daily.dart';
import 'material_hide_ledger.dart' show materialDayKey, materialLedgerBox;

/// 缓存 TTL：6 小时。太短 = 频繁联网且内容没变；太长 = 用户看到旧数据。
const Duration kMaterialDailyCacheTtl = Duration(hours: 6);

/// Hive settings box 里的缓存 key。
const String kMaterialDailyCacheKey = 'material_daily_cache';

/// 当日精读缓存（只存公开源候选）。
class MaterialDailyCache {
  /// 抓取当天（`yyyyMMdd`，来自 [materialDayKey]）：跨天即失效。
  final String day;

  /// 上次成功拉取时间（本地时区）。
  final DateTime fetchedAt;

  /// 公开源候选（已排序/去重/封顶，未剔隐藏——隐藏过滤在展示编排时做）。
  final List<MaterialHubDaily> items;

  const MaterialDailyCache({
    required this.day,
    required this.fetchedAt,
    required this.items,
  });
}

/// 缓存是否过期（纯函数，可单测）：
/// - 没有缓存 → true；
/// - 跨自然日 → true（哪怕只过了 10 分钟：昨天的"今日精读"不该当今天用）；
/// - 距上次成功拉取超过 [kMaterialDailyCacheTtl] → true；
/// - `fetchedAt` 在未来（时钟回拨/脏数据）→ 当作不过期，但跨天仍过期。
bool materialDailyCacheIsStale(MaterialDailyCache? cache, {DateTime? now}) {
  if (cache == null) return true;
  final DateTime n = now ?? DateTime.now();
  if (cache.day != materialDayKey(n)) return true;
  final Duration age = n.difference(cache.fetchedAt);
  return age > kMaterialDailyCacheTtl;
}

/// 缓存信封编码（Hive 里存纯 Map/List，方便容错解析）。
Map<String, Object?> encodeMaterialDailyCache(MaterialDailyCache cache) {
  return <String, Object?>{
    'day': cache.day,
    'fetchedAt': cache.fetchedAt.millisecondsSinceEpoch,
    'items': <Map<String, Object?>>[
      for (final MaterialHubDaily d in cache.items) materialDailyToJson(d),
    ],
  };
}

/// 容错解析缓存信封（纯函数）：任何坏数据一律当"没有缓存"，绝不抛。
///
/// 为什么"有 day/fetchedAt 但 items 为空"也当没有：那等于"上次更新于某时但一条
/// 内容都没有"，会让界面显示一个空壳的"更新于"；不如按没有缓存重新拉。
MaterialDailyCache? decodeMaterialDailyCache(Object? raw) {
  if (raw is! Map) return null;
  final String day = '${raw['day'] ?? ''}'.trim();
  if (day.isEmpty) return null;
  final DateTime? fetchedAt = _dateOrNull(raw['fetchedAt']);
  if (fetchedAt == null) return null;
  final Object? rawItems = raw['items'];
  if (rawItems is! List) return null;
  final List<MaterialHubDaily> items = <MaterialHubDaily>[];
  for (final Object? e in rawItems) {
    final MaterialHubDaily? d = materialDailyFromJson(e);
    if (d != null) items.add(d);
  }
  if (items.isEmpty) return null;
  return MaterialDailyCache(day: day, fetchedAt: fetchedAt, items: items);
}

/// 一条候选 → 可入缓存的 Map。
Map<String, Object?> materialDailyToJson(MaterialHubDaily d) {
  return <String, Object?>{
    'materialId': d.materialId,
    'title': d.title,
    'titleCn': d.titleCn,
    'sourceLabel': d.sourceLabel,
    'kind': d.kind,
    'levelLabel': d.levelLabel,
    'knownPercent': d.knownPercent,
    'wordCount': d.wordCount,
    'estMinutes': d.estMinutes,
    'summarySentences': d.summarySentences,
    'accentLabel': d.accentLabel,
    'adviceLine': d.adviceLine,
    'adviceWarning': d.adviceWarning,
    'estimateNote': d.estimateNote,
    'reason': d.reason,
    'coverUrl': d.coverUrl,
    'url': d.url,
    'publishedAt': d.publishedAt?.millisecondsSinceEpoch,
    'sourceId': d.sourceId,
    'fromShelf': d.fromShelf,
    'activityAt': d.activityAt?.millisecondsSinceEpoch,
    'started': d.started,
  };
}

/// 容错解析一条候选（纯函数）：标题为空就丢弃；字段类型不对按默认值/缺失处理。
MaterialHubDaily? materialDailyFromJson(Object? raw) {
  if (raw is! Map) return null;
  final String title = '${raw['title'] ?? ''}'.trim();
  if (title.isEmpty) return null;
  return MaterialHubDaily(
    materialId: _intOrNull(raw['materialId']),
    title: title,
    titleCn: _string(raw['titleCn']),
    sourceLabel: _string(raw['sourceLabel']),
    kind: _string(raw['kind'], fallback: 'article'),
    levelLabel: _string(raw['levelLabel']),
    knownPercent: _doubleOrNull(raw['knownPercent']),
    wordCount: _intOrNull(raw['wordCount']) ?? 0,
    estMinutes: _intOrNull(raw['estMinutes']) ?? 0,
    summarySentences: _intOrNull(raw['summarySentences']) ?? 0,
    accentLabel: _string(raw['accentLabel']),
    adviceLine: _string(raw['adviceLine']),
    adviceWarning: raw['adviceWarning'] == true,
    estimateNote: _string(raw['estimateNote']),
    reason: _string(raw['reason']),
    coverUrl: _stringOrNull(raw['coverUrl']),
    url: _string(raw['url']),
    publishedAt: _dateOrNull(raw['publishedAt']),
    sourceId: _string(raw['sourceId'], fallback: kMaterialDailyDefaultSourceId),
    fromShelf: raw['fromShelf'] == true,
    activityAt: _dateOrNull(raw['activityAt']),
    started: raw['started'] == true,
  );
}

// ── 容错小工具 ───────────────────────────────────────────────────────

String _string(Object? raw, {String fallback = ''}) {
  if (raw == null) return fallback;
  final String s = '$raw'.trim();
  return s.isEmpty ? fallback : s;
}

String? _stringOrNull(Object? raw) {
  if (raw == null) return null;
  final String s = '$raw'.trim();
  return s.isEmpty ? null : s;
}

int? _intOrNull(Object? raw) {
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  return int.tryParse('${raw ?? ''}'.trim());
}

double? _doubleOrNull(Object? raw) {
  if (raw is double) return raw;
  if (raw is num) return raw.toDouble();
  return double.tryParse('${raw ?? ''}'.trim());
}

/// `DateTime` / 毫秒时间戳 / ISO 字符串都认；认不出返回 null。
DateTime? _dateOrNull(Object? raw) {
  if (raw == null) return null;
  if (raw is DateTime) return raw.isUtc ? raw.toLocal() : raw;
  if (raw is int) {
    if (raw <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(raw);
  }
  if (raw is num) {
    final int ms = raw.toInt();
    if (ms <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }
  final String s = '$raw'.trim();
  if (s.isEmpty) return null;
  final int? ms = int.tryParse(s);
  if (ms != null && ms > 0) return DateTime.fromMillisecondsSinceEpoch(ms);
  final DateTime? d = DateTime.tryParse(s);
  if (d == null) return null;
  return d.isUtc ? d.toLocal() : d;
}

// ── Hive 读写 ────────────────────────────────────────────────────────

/// 当日缓存的读写口（Hive settings box；Hive 没开时静默降级为"没有缓存"）。
class MaterialDailyStore {
  MaterialDailyStore._();

  /// 读缓存；坏数据/没有都返回 null（不抛）。
  static MaterialDailyCache? read({DateTime? now}) {
    final box = materialLedgerBox();
    if (box == null) return null;
    try {
      return decodeMaterialDailyCache(box.get(kMaterialDailyCacheKey));
    } catch (e) {
      debugPrint('ReadFlow 读取今日精读缓存失败(按没有处理): $e');
      return null;
    }
  }

  /// 写缓存（成功返回 true；Hive 不可用/写失败返回 false，不抛）。
  static Future<bool> write({
    required List<MaterialHubDaily> publicItems,
    required DateTime fetchedAt,
    DateTime? now,
  }) async {
    final box = materialLedgerBox();
    if (box == null) return false;
    try {
      await box.put(
        kMaterialDailyCacheKey,
        encodeMaterialDailyCache(MaterialDailyCache(
          day: materialDayKey(now ?? fetchedAt),
          fetchedAt: fetchedAt,
          items: publicItems,
        )),
      );
      return true;
    } catch (e) {
      debugPrint('ReadFlow 写入今日精读缓存失败: $e');
      return false;
    }
  }

  /// 测试专用：只清今日精读缓存，不动隐藏账本/首屏记录。
  static Future<void> clearForTest() async {
    final box = materialLedgerBox();
    if (box == null) return;
    try {
      await box.delete(kMaterialDailyCacheKey);
    } catch (e) {
      debugPrint('ReadFlow 清理今日精读缓存失败: $e');
    }
  }
}
