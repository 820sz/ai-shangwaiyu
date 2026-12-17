/// v2.41「按方向找」封面补抓/缓存（feed 没带图时，后台抓文章页 og:image）。
///
/// 为什么单独一份而不是复用 `MaterialCoverBackfill`：那个是按 **materialId**
/// 记失败表、写 `materials.cover_url`（只服务已入库材料）；方向页列表条目在
/// 入库前只有 URL，需要按 **URL 归一**记失败冷却，拿到图后先更新列表/快照，
/// 等用户点「开始读/保存到我的」时再把同一张图写进 `materials.cover_url`。
///
/// 口径：
/// - 只对 `usableMaterialCoverUrl` 的页面地址尝试；已有可用 `imageUrl` 不抓；
/// - 单个地址失败后按原因冷却（拿不到页面/图不可用 24h；页面没配图 30 天），
///   同一地址并发只抓一次；失败表封顶 [kDirectionCoverFailedMax]（丢最旧）；
/// - 抓取实现默认复用 [defaultMaterialCoverFetcher]（`articleCoverUrl` 唯一
///   og:image 解析 + 公版书官方封面兜底）；测试/渲染可注入 fake；
/// - **永不抛**、不阻塞首屏；写 Hive 失败只记日志。
library;

import 'package:flutter/foundation.dart' show debugPrint;

import 'material_cover_backfill.dart';
import 'material_hide_ledger.dart' show materialLedgerBox;
import 'url_key.dart';

/// 方向列表封面补抓失败表（Hive key）。
const String kDirectionCoverFailedKey = 'material_direction_cover_failed_v1';

/// 失败表上限（超出丢最旧）。
const int kDirectionCoverFailedMax = 300;

/// 每次进入/刷新最多补抓几条（其余留给下次；不把首屏拖进一堆页面抓取）。
const int kDirectionCoverBackfillBatch = 8;

/// 一条失败记录（与 `material_cover_backfill.dart` 的 [CoverFailureEntry] 同口径；
/// 这里独立存因为键是 URL 归一键而非 materialId）。
class DirectionCoverFailure {
  final DateTime at;
  final CoverFetchFailure failure;

  const DirectionCoverFailure({required this.at, required this.failure});

  bool inCooldown(DateTime now) => now.difference(at) < failure.retryAfter;

  Map<String, Object?> toJson() => <String, Object?>{
        'at': at.millisecondsSinceEpoch,
        'reason': failure.name,
      };

  static DirectionCoverFailure? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final Object? atRaw = raw['at'];
    final DateTime? at = atRaw is int
        ? DateTime.fromMillisecondsSinceEpoch(atRaw)
        : DateTime.tryParse('${atRaw ?? ''}');
    if (at == null) return null;
    final String reason = '${raw['reason'] ?? ''}';
    CoverFetchFailure failure = CoverFetchFailure.pageUnreachable;
    for (final CoverFetchFailure f in CoverFetchFailure.values) {
      if (f.name == reason) failure = f;
    }
    return DirectionCoverFailure(at: at, failure: failure);
  }
}

/// 解析失败表（纯函数；脏值跳过，永不抛）。
Map<String, DirectionCoverFailure> parseDirectionCoverLedger(Object? raw) {
  final out = <String, DirectionCoverFailure>{};
  try {
    if (raw is Map) {
      raw.forEach((key, value) {
        final parsed = DirectionCoverFailure.fromJson(value);
        if (parsed != null && '$key'.trim().isNotEmpty) {
          out['$key'] = parsed;
        }
      });
    }
  } catch (e) {
    debugPrint('ReadFlow 解析方向封面失败表失败(按空处理): $e');
  }
  return out;
}

/// 封顶（纯函数）：太旧的记录丢掉，保留最新 [kDirectionCoverFailedMax] 条。
Map<String, DirectionCoverFailure> capDirectionCoverLedger(
  Map<String, DirectionCoverFailure> ledger,
) {
  if (ledger.length <= kDirectionCoverFailedMax) return ledger;
  final keys = ledger.keys.toList()
    ..sort((a, b) => ledger[b]!.at.compareTo(ledger[a]!.at));
  final out = <String, DirectionCoverFailure>{};
  for (final k in keys.take(kDirectionCoverFailedMax)) {
    out[k] = ledger[k]!;
  }
  return out;
}

/// 封面补抓实现（测试/渲染可注入；默认 [defaultMaterialCoverFetcher]）。
typedef DirectionCoverFetcher = Future<CoverFetchResult> Function(String url);

/// 方向页封面的「后台补抓 + 失败冷却」。
class MaterialDirectionCoverBackfill {
  MaterialDirectionCoverBackfill._();

  static final Set<String> _inFlight = <String>{};

  static Map<String, DirectionCoverFailure> failedLedger() {
    final box = materialLedgerBox();
    if (box == null) return <String, DirectionCoverFailure>{};
    try {
      return parseDirectionCoverLedger(
        box.get(kDirectionCoverFailedKey),
      );
    } catch (e) {
      debugPrint('ReadFlow 读取方向封面失败表失败(按空处理): $e');
      return <String, DirectionCoverFailure>{};
    }
  }

  /// 现在能不能抓：无失败记录，或已过冷却期。
  static bool shouldAttempt(String url, {DateTime? now}) {
    final key = normalizedUrlKey(url);
    if (key.isEmpty) return false;
    final entry = failedLedger()[key];
    if (entry == null) return true;
    return !entry.inCooldown(now ?? DateTime.now());
  }

  /// 失败记录（测试/诊断）。
  static DirectionCoverFailure? failureOf(String url) =>
      failedLedger()[normalizedUrlKey(url)];

  static Future<void> markFailed(
    String url, {
    CoverFetchFailure reason = CoverFetchFailure.pageUnreachable,
    DateTime? now,
  }) async {
    final key = normalizedUrlKey(url);
    if (key.isEmpty) return;
    final ledger = failedLedger()
      ..[key] = DirectionCoverFailure(
        at: now ?? DateTime.now(),
        failure: reason,
      );
    final box = materialLedgerBox();
    if (box == null) return;
    try {
      final capped = capDirectionCoverLedger(ledger);
      await box.put(kDirectionCoverFailedKey, <String, Object?>{
        for (final e in capped.entries) e.key: e.value.toJson(),
      });
    } catch (e) {
      debugPrint('ReadFlow 写方向封面失败表失败: $e');
    }
  }

  static Future<void> clearFailed(String url) async {
    final key = normalizedUrlKey(url);
    if (key.isEmpty) return;
    final ledger = failedLedger();
    if (ledger.remove(key) == null) return;
    final box = materialLedgerBox();
    if (box == null) return;
    try {
      await box.put(kDirectionCoverFailedKey, <String, Object?>{
        for (final e in capDirectionCoverLedger(ledger).entries)
          e.key: e.value.toJson(),
      });
    } catch (e) {
      debugPrint('ReadFlow 写方向封面失败表失败: $e');
    }
  }

  /// 为一条没有封面的页面 URL 补抓一次：
  /// 成功 → 返回可用封面 URL（并清失败记录）；失败/冷却/并发中 → null。
  /// **永不抛**。
  static Future<String?> fetchCover(
    String pageUrl, {
    DirectionCoverFetcher? fetch,
    DateTime? now,
    Duration timeout = kMaterialCoverFetchTimeout,
  }) async {
    final url = pageUrl.trim();
    if (!usableMaterialCoverUrl(url)) return null;
    final key = normalizedUrlKey(url);
    if (key.isEmpty) return null;
    final DateTime n = now ?? DateTime.now();
    if (!shouldAttempt(url, now: n)) return null;
    if (!_inFlight.add(key)) return null;
    try {
      CoverFetchResult result;
      try {
        result = await (fetch ?? defaultMaterialCoverFetcher)(url)
            .timeout(timeout);
      } catch (e) {
        result = CoverFetchResult.failed(
          CoverFetchFailure.pageUnreachable,
          '$e',
        );
      }
      if (!result.ok) {
        await markFailed(
          url,
          reason: result.failure ?? CoverFetchFailure.pageUnreachable,
          now: n,
        );
        return null;
      }
      final cover = result.coverUrl!.trim();
      await clearFailed(url);
      return cover;
    } catch (e) {
      debugPrint('ReadFlow 方向封面补抓异常($url): $e');
      return null;
    } finally {
      _inFlight.remove(key);
    }
  }

  /// 测试专用：清空失败表。
  static Future<void> clearAllForTest() async {
    final box = materialLedgerBox();
    if (box == null) return;
    try {
      await box.delete(kDirectionCoverFailedKey);
    } catch (e) {
      debugPrint('ReadFlow 清理方向封面失败表失败: $e');
    }
  }
}
