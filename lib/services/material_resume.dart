import 'package:flutter/foundation.dart';

import 'material_hide_ledger.dart' show materialLedgerBox;

/// 「继续读」手动指定的材料 id（Hive settings 里一个 int；null/不存在 = 自动）。
const String kReadingResumePinKey = 'reading_resume_pin';

/// 自动顺延的阈值：这篇材料连续这么多天没有新进度，就顺延到下一篇有进度的。
///
/// 为什么是 7 天：一周是一个自然学习周期——超过一周没碰同一篇，用户自己也不会
/// 想再从"上次读到 12%"那种断点续读；而 1~3 天太激进，会让"昨天刚读了一点"的
/// 那篇被换掉，用户会觉得按钮在乱跳。
const int kResumeStaleDays = 7;

/// 「最近读过的材料」里的一个候选（只要自动选材需要的字段）。
///
/// 为什么不直接用 `ShelfItem`：自动顺延需要 **上次进度更新时间**（判断 7 天没动），
/// 而 `ShelfItem` 没有这个字段（它是按更新时间排好序的展示模型）。所以这里用
/// `DatabaseService.getRecentMaterials` 的原始行构造候选，纯函数只吃这个结构。
@immutable
class ResumeCandidate {
  /// materials.id
  final int materialId;

  /// 阅读进度百分比（0~100）
  final double percent;

  /// 是否已读完（读完的不进「继续读」）
  final bool finished;

  /// 上次进度更新时间（读库失败可为 null → 视为"刚读过"，不因缺时间被判过期）
  final DateTime? updatedAt;

  const ResumeCandidate({
    required this.materialId,
    required this.percent,
    this.finished = false,
    this.updatedAt,
  });

  bool get inProgress => !finished && percent > 0;

  @override
  String toString() =>
      'ResumeCandidate($materialId, $percent%, finished=$finished, at=$updatedAt)';
}

/// 挑出「继续读」应该是哪一篇（纯函数，可单测）。
///
/// 规则（用户 12-14：「这个'继续读'的材料好像不会换？也不支持用户自己编辑换」）：
/// 1. **手动指定优先**：`pinnedId` 在这批候选里 → 就是它（用户明确选的，哪怕久了也不自作聪明换掉）；
/// 2. 否则**自动**：候选中「读过一点、还没读完」的按更新时间倒序；
/// 3. **不能永远卡在同一篇**：最近那篇如果超过 [staleDays] 天没有新进度，
///    顺延到下一篇**有进度**的；
/// 4. 全都过期 → 保持最近那一篇（宁可显示它，也不要显示空卡）；
/// 5. 一篇在读的都没有 → null（页面走"今天读什么"引导卡）。
int? pickResumeMaterialId(
  List<ResumeCandidate> candidates, {
  int? pinnedId,
  DateTime? now,
  int staleDays = kResumeStaleDays,
}) {
  final nowT = now ?? DateTime.now();
  final active = <ResumeCandidate>[
    for (final c in candidates)
      if (c.inProgress) c,
  ];
  if (active.isEmpty) return null;

  // 更新时间倒序；没有时间戳的排在有时间的后面（缺信息不该抢首位）
  final sorted = <ResumeCandidate>[...active];
  sorted.sort((a, b) {
    final at = a.updatedAt;
    final bt = b.updatedAt;
    if (at == null && bt == null) return 0;
    if (at == null) return 1;
    if (bt == null) return -1;
    return bt.compareTo(at);
  });

  if (pinnedId != null) {
    for (final c in sorted) {
      if (c.materialId == pinnedId) return pinnedId;
    }
    // 指定的那篇已经读完/被删了 → 落回自动（不显示空卡、也不假装还在读）
  }

  for (final c in sorted) {
    final at = c.updatedAt;
    if (at == null) return c.materialId;
    if (nowT.difference(at).inDays < staleDays) return c.materialId;
  }
  // 全都超过阈值没进度：保持最近那一篇
  return sorted.first.materialId;
}

/// 自动顺延的说明文案（给卡片上一句人话，别让用户猜"为什么换了一篇"）。
String describeResumeChoice({
  required bool manual,
  required int staleDays,
  DateTime? lastProgressAt,
  DateTime? now,
}) {
  if (manual) return '你手动选的';
  final at = lastProgressAt;
  if (at == null) return '自动挑的最近在读';
  final nowT = now ?? DateTime.now();
  final days = nowT.difference(at).inDays;
  if (days <= 0) return '今天刚读过 · 自动挑的';
  if (days < staleDays) return '自动挑的 · $days 天前读过';
  return '自动挑的 · $days 天没动这篇了';
}

/// 「继续读」的手动指定（Hive settings 里一个 int，null = 自动）。
///
/// 为什么存 Hive 而不是 DB：它只是一个"首页展示哪一篇"的用户偏好，不属于材料本身；
/// 改 DB 要动 migration，而这条信息丢了顶多回到自动选材，不值得为它加列。
class ReadingResumePin {
  ReadingResumePin._();

  /// 与 [kReadingResumePinKey] 同义（测试/诊断读 key 用）。
  static const String boxKey = kReadingResumePinKey;

  /// 手动指定的材料 id；null = 自动。
  static int? load() {
    final box = materialLedgerBox();
    if (box == null) return null;
    try {
      final raw = box.get(kReadingResumePinKey);
      if (raw is int) return raw > 0 ? raw : null;
      if (raw is num) return raw.toInt() > 0 ? raw.toInt() : null;
      final parsed = int.tryParse('${raw ?? ''}'.trim());
      return (parsed != null && parsed > 0) ? parsed : null;
    } catch (e) {
      debugPrint('ReadFlow 读取继续读指定失败(按自动处理): $e');
      return null;
    }
  }

  static bool get isManual => load() != null;

  /// 指定某一篇；传 null = 回到自动。返回是否真的写进 Hive。
  static Future<bool> save(int? materialId) async {
    final box = materialLedgerBox();
    if (box == null) return false;
    try {
      if (materialId == null || materialId <= 0) {
        await box.delete(kReadingResumePinKey);
      } else {
        await box.put(kReadingResumePinKey, materialId);
      }
      return true;
    } catch (e) {
      debugPrint('ReadFlow 写入继续读指定失败: $e');
      return false;
    }
  }

  /// 测试专用：清掉这条偏好。
  static Future<void> clearAllForTest() async {
    final box = materialLedgerBox();
    if (box == null) return;
    try {
      await box.delete(kReadingResumePinKey);
    } catch (e) {
      debugPrint('ReadFlow 清理继续读指定失败: $e');
    }
  }
}
