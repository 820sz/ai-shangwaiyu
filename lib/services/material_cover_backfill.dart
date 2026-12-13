import 'dart:async';

import 'package:flutter/foundation.dart';

import 'database.dart';
import 'material_hide_ledger.dart' show materialLedgerBox;
import 'material_source.dart';

/// 老材料"补抓封面"的失败表 Hive key（`Map<String materialId, int 时间戳>`）。
///
/// 为什么要有：补抓是**页面打开时的后台动作**，如果网不通，每次进首页都会重抓
/// 一次 → 白白等待、白白耗流量。记下"这条试过了、没抓到"，同一材料不再重试；
/// 想重试的用户可以清掉缓存/重装（或以后做成设置项）。
const String kMaterialCoverFailedKey = 'material_cover_failed';

/// 失败表上限：和隐藏账本同一个量级，超出丢最旧。
const int kMaterialCoverFailedMax = 300;

/// 单次补抓的超时（页面已经在显示排版封面了，不能为了等图把后台任务挂死）。
const Duration kMaterialCoverFetchTimeout = Duration(seconds: 12);

/// 这个地址能不能当封面用（纯函数）。
///
/// 只认 `http(s)`：`file://`、本地路径、`data:`、空串一律 false ——
/// `MaterialCover` 里只支持网络图，塞别的进去只会走 errorBuilder。
bool usableMaterialCoverUrl(String? raw) {
  final s = (raw ?? '').trim();
  if (s.isEmpty || s.contains(' ')) return false;
  return s.startsWith('http://') || s.startsWith('https://');
}

/// 抓一张封面的实现（生产默认走 [MaterialSourceService.fetchAnyUrl] 顺带解析）。
typedef MaterialCoverFetcher = Future<String?> Function(String url);

/// 把封面写回材料的实现（生产默认 [DatabaseService.setMaterialCover]）。
typedef MaterialCoverWriter = Future<bool> Function(
  int materialId,
  String coverUrl,
);

/// 「继续读」等入口的**老数据补抓封面**。
///
/// 背景（用户 12-13 原话："首页的'继续读'没有了原来的材料爬图功能"）：
/// v2.11 起导入时会抓 `og:image` 存进 `materials.cover_url`，但**老数据没有这一列
/// 的值**（列是后加的），于是同一篇材料的首页卡片只有排版封面。
///
/// 这里的口径：
/// 1. 已有合法封面 → 直接返回，**不联网**；
/// 2. 没有 URL 的材料（粘贴/图片 OCR）→ 抓不到，返回 null；
/// 3. 失败表里已有记录 → 不再试（同一材料只试一次）；
/// 4. 抓取失败/超时/非 http(s) → 记失败表、返回 null，**绝不抛**；
/// 5. 成功 → 写回 DB（[DatabaseService.setMaterialCover]），返回地址给界面原地换上。
class MaterialCoverBackfill {
  MaterialCoverBackfill._();

  /// 本进程内正在补抓的材料 id（防止同一页多次 rebuild 触发重复抓取）。
  static final Set<int> _inFlight = <int>{};

  /// 单条材料的封面：有就返回、没有就试着补抓一次。
  ///
  /// [storedCoverUrl] 是数据库里已有的值；[url] 是材料原文地址（空 = 无法补抓）。
  /// 所有参数都可注入，便于单测不联网、不写库。
  static Future<String?> ensureCover({
    required int materialId,
    String? storedCoverUrl,
    required String url,
    MaterialCoverFetcher? fetch,
    MaterialCoverWriter? write,
    Duration timeout = kMaterialCoverFetchTimeout,
  }) async {
    if (usableMaterialCoverUrl(storedCoverUrl)) {
      return storedCoverUrl!.trim();
    }
    final pageUrl = url.trim();
    if (materialId <= 0 || !usableMaterialCoverUrl(pageUrl)) return null;
    if (coverFetchFailed(materialId)) return null;
    if (!_inFlight.add(materialId)) return null;
    try {
      String? cover;
      try {
        cover = await (fetch ?? defaultMaterialCoverFetcher)(
          pageUrl,
        ).timeout(timeout);
      } catch (e) {
        // 超时/断网/解析失败：都只是"这次没图"，用户看的排版封面本来就能用
        debugPrint('ReadFlow 补抓封面失败($materialId): $e');
        cover = null;
      }
      final usable = usableMaterialCoverUrl(cover) ? cover!.trim() : null;
      if (usable == null) {
        await markCoverFetchFailed(materialId);
        return null;
      }
      final writer = write ?? DatabaseService.setMaterialCover;
      final saved = await writer(materialId, usable);
      if (!saved) {
        // 写库失败也算"这次没成"：记失败表，避免每次进页面都白抓一遍
        await markCoverFetchFailed(materialId);
        return null;
      }
      await clearCoverFetchFailed(materialId);
      return usable;
    } finally {
      _inFlight.remove(materialId);
    }
  }

  /// 一张要补封面的卡（id + 原文地址）；两样缺一个就跳过。
  ///
  /// 给界面用的便利方法：不关心技术细节，只想知道"这条要不要补"。
  static bool shouldBackfill({
    required int materialId,
    String? storedCoverUrl,
    required String url,
  }) {
    if (materialId <= 0) return false;
    if (usableMaterialCoverUrl(storedCoverUrl)) return false;
    if (!usableMaterialCoverUrl(url.trim())) return false;
    return !coverFetchFailed(materialId);
  }

  /// 失败表（materialId → 时间戳）。
  static Map<int, int> failedLedger() {
    final box = materialLedgerBox();
    if (box == null) return <int, int>{};
    try {
      return parseCoverFailureLedger(box.get(kMaterialCoverFailedKey));
    } catch (e) {
      debugPrint('ReadFlow 读取封面失败表失败(按空处理): $e');
      return <int, int>{};
    }
  }

  /// 这条材料是不是已经试过、没抓到。
  static bool coverFetchFailed(int materialId) =>
      failedLedger().containsKey(materialId);

  /// 记一条失败（同一材料只记一次；超出上限丢最旧）。
  static Future<void> markCoverFetchFailed(
    int materialId, {
    DateTime? now,
  }) async {
    if (materialId <= 0) return;
    final box = materialLedgerBox();
    if (box == null) return;
    try {
      final ledger = failedLedger()
        ..[materialId] = (now ?? DateTime.now()).millisecondsSinceEpoch;
      await box.put(kMaterialCoverFailedKey, capCoverFailureLedger(ledger));
    } catch (e) {
      debugPrint('ReadFlow 写封面失败表失败: $e');
    }
  }

  /// 抓到了就把它从失败表里划掉（用户下次换网络也许能抓到）。
  static Future<void> clearCoverFetchFailed(int materialId) async {
    final box = materialLedgerBox();
    if (box == null) return;
    try {
      final ledger = failedLedger();
      if (ledger.remove(materialId) == null) return;
      await box.put(kMaterialCoverFailedKey, ledger);
    } catch (e) {
      debugPrint('ReadFlow 清理封面失败表失败: $e');
    }
  }

  /// 测试专用：清掉失败表，别让它串到下一个用例。
  static Future<void> clearAllForTest() async {
    final box = materialLedgerBox();
    if (box == null) return;
    try {
      await box.delete(kMaterialCoverFailedKey);
    } catch (e) {
      debugPrint('ReadFlow 清理封面失败表测试数据失败: $e');
    }
  }
}

/// 生产环境的封面抓法：直接复用它已有的"抓正文顺带解析 og:image"链路。
///
/// 为什么不在这里另写一份 HTML 解析：`MaterialSourceService._fetchWebArticle`
/// 已经处理了三件难事（`og:image` 的 `property=` 写法、相对路径补全、
/// NPR 那种 CDN 拆包），再写一份迟早会漂。
Future<String?> defaultMaterialCoverFetcher(String url) async {
  final doc = await MaterialSourceService.instance.fetchAnyUrl(url);
  final cover = (doc.coverUrl ?? '').trim();
  return usableMaterialCoverUrl(cover) ? cover : null;
}

/// 容错解析失败表（纯函数）：坏值跳过。
Map<int, int> parseCoverFailureLedger(Object? raw) {
  final out = <int, int>{};
  if (raw is! Map) return out;
  raw.forEach((key, value) {
    final id = key is int ? key : int.tryParse('$key'.trim());
    if (id == null || id <= 0) return;
    final ts = value is int
        ? value
        : (value is num
              ? value.toInt()
              : int.tryParse('${value ?? ''}'.trim()));
    out[id] = ts ?? 0;
  });
  return out;
}

/// 失败表封顶（纯函数）：超过 [max] 条时丢最旧的。
Map<int, int> capCoverFailureLedger(
  Map<int, int> ledger, {
  int max = kMaterialCoverFailedMax,
}) {
  if (max <= 0) return <int, int>{};
  if (ledger.length <= max) return Map<int, int>.of(ledger);
  final entries = ledger.entries.toList()
    ..sort((a, b) {
      final byTime = a.value.compareTo(b.value);
      return byTime != 0 ? byTime : a.key.compareTo(b.key);
    });
  return <int, int>{
    for (final e in entries.sublist(entries.length - max)) e.key: e.value,
  };
}
