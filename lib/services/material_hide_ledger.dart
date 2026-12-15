import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../config/constants.dart';
import 'url_key.dart';

/// 材料推荐「不感兴趣」账本的 Hive key（`Map<String,int>`，value = 写入时间戳）。
const String kMaterialHiddenIdsKey = 'material_hidden_ids';

/// 首屏推荐「上次给过哪几条」的 Hive key（`{day: yyyyMMdd, keys: [...]}`）。
const String kMaterialDailyTopKey = 'material_daily_last_top';

/// 账本容量上限：超出时丢**最旧**（时间戳最小）的那些，别让 settings box 无限长大。
const int kMaterialHiddenMax = 300;

/// 今日精读首屏条数（用户看得见的那几张大卡）。
const int kMaterialDailyTopCount = 3;

/// settings box 的取用口（两个材料账本共用一份）。
///
/// 返回 null 的两种真实情况：① 单元测试没开 Hive；② App 启动早期箱还没打开。
/// 两种都必须**不抛**——账本是"辅助记忆"，不能因为它让推荐页打不开。
Box<dynamic>? materialLedgerBox() {
  try {
    if (!Hive.isBoxOpen(AppConstants.hiveBoxSettings)) return null;
    return Hive.box(AppConstants.hiveBoxSettings);
  } catch (e) {
    debugPrint('ReadFlow 读取设置箱失败(账本按空处理): $e');
    return null;
  }
}

/// 一条推荐条目的隐藏键（纯函数）。
///
/// - 推荐条目（还没入库的网页/论文/书）的身份是 **URL**：用
///   [normalizedUrlKey] 归一，`http/https`、`utm_*`、尾斜杠、锚点差异都算同一条；
/// - 已经从材料库来的「今日精读」卡可能没有 URL（粘贴/图片导入的材料），
///   这时退回 `id:<materialId>`；两样都没有就返回空串（这种条目没法隐藏）。
String materialHideKey({String? url, int? materialId}) {
  final key = normalizedUrlKey((url ?? '').trim());
  if (key.isNotEmpty) return key;
  return materialId == null ? '' : 'id:$materialId';
}

/// 日期种子（纯函数）：同一天同一串，跨天必变。
String materialDayKey(DateTime day) {
  final y = day.year.toString().padLeft(4, '0');
  final m = day.month.toString().padLeft(2, '0');
  final d = day.day.toString().padLeft(2, '0');
  return '$y$m$d';
}

/// 稳定散列（纯函数，FNV-1a 低位混合）。
///
/// 刻意不用 `String.hashCode`：它在不同 run 之间不保证一致，
/// 用它做"按天洗牌"会出现"同一天进两次顺序不同"的抖动。
int materialStableHash(String text) {
  var h = 2166136261;
  for (final r in text.runes) {
    h ^= r;
    h = (h * 16777619) & 0x7FFFFFFF;
  }
  h ^= h >> 13;
  return h & 0x7FFFFFFF;
}

/// 账本封顶（纯函数）：超过 [max] 时按时间戳**从旧到新**淘汰，保留最近的 max 条。
Map<String, int> capMaterialHiddenLedger(
  Map<String, int> ledger, {
  int max = kMaterialHiddenMax,
}) {
  if (max <= 0) return <String, int>{};
  if (ledger.length <= max) return Map<String, int>.of(ledger);
  final entries = ledger.entries.toList()
    ..sort((a, b) {
      final byTime = a.value.compareTo(b.value);
      // 时间戳相同（同一次批量写入）时按键名兜底排序，保证结果稳定可测
      return byTime != 0 ? byTime : a.key.compareTo(b.key);
    });
  return <String, int>{
    for (final e in entries.sublist(entries.length - max)) e.key: e.value,
  };
}

/// 从候选里剔掉已隐藏的（纯函数）。[keyOf] 返回空串的条目**保留**（无从判断就不藏）。
List<T> filterHiddenMaterialItems<T>(
  Iterable<T> items,
  Set<String> hiddenKeys,
  String Function(T) keyOf,
) {
  if (hiddenKeys.isEmpty) return items.toList();
  final out = <T>[];
  for (final item in items) {
    final key = keyOf(item);
    if (key.isNotEmpty && hiddenKeys.contains(key)) continue;
    out.add(item);
  }
  return out;
}

/// 按天稳定洗牌（纯函数）：同一 [day] 内顺序固定，跨天变化。
///
/// 做法是"符号位散列排序"：每条用自己的 key 拼上当天的日期种子算散列，
/// 再按散列排——同一天永远同一个顺序（不是随机数，用户不会觉得"页面乱跳"），
/// 过一天种子变了，整批顺序也跟着换。
List<T> rotateMaterialByDay<T>(
  List<T> items, {
  required DateTime day,
  required String Function(T) keyOf,
}) {
  if (items.length < 2) return items.toList();
  final dayKey = materialDayKey(day);
  final scored = <({int score, int index, T item})>[];
  for (var i = 0; i < items.length; i++) {
    final seed = keyOf(items[i]);
    scored.add((
      score: materialStableHash('$dayKey|$seed'),
      index: i,
      item: items[i],
    ));
  }
  scored.sort((a, b) {
    final byScore = a.score.compareTo(b.score);
    return byScore != 0 ? byScore : a.index.compareTo(b.index);
  });
  return <T>[for (final s in scored) s.item];
}

/// 把"上次首屏出现过的"挪到后面（纯函数）：其余保持传入顺序（= 当天的稳定顺序）。
///
/// [top] 是首屏条数预算；只有排在前 [top] 之内、且上次也出现过的条目会被后移，
/// 后面的长尾不受影响（否则"上次那 3 条"会被压到几十条之后，用户永远见不到）。
List<T> preferFreshMaterialTop<T>(
  List<T> items, {
  required Set<String> lastTopKeys,
  required int top,
  required String Function(T) keyOf,
}) {
  if (items.length < 2 || lastTopKeys.isEmpty || top <= 0) return items.toList();
  final fresh = <T>[];
  final repeat = <T>[];
  for (final item in items) {
    final key = keyOf(item);
    if (key.isNotEmpty && lastTopKeys.contains(key)) {
      repeat.add(item);
    } else {
      fresh.add(item);
    }
  }
  // 上次没给过的先上；不够 top 时由 repeat 补齐（不制造空位）。
  // repeat 内部保持当天的稳定顺序，所以"实在没新的"也不是乱的。
  return <T>[...fresh, ...repeat];
}

/// 「今日精读」首屏编排（纯函数，可单测）：一次做四件事。
///
/// 1. 剔掉用户点过「不感兴趣」的（[hiddenKeys]）；
/// 2. 按 [day] 做稳定洗牌（同一天内顺序不变、跨天换一批）；
/// 3. 上次首屏给过的条目排到后面（[lastTopKeys]），首屏优先给不同的；
/// 4. 只取前 [take] 条（0 或负数 = 全部保留，供"看全部"用）。
List<T> arrangeMaterialDailyCandidates<T>(
  Iterable<T> items, {
  required DateTime day,
  required Set<String> hiddenKeys,
  required Set<String> lastTopKeys,
  required String Function(T) keyOf,
  int take = kMaterialDailyTopCount,
}) {
  final visible = filterHiddenMaterialItems<T>(items, hiddenKeys, keyOf);
  final rotated = rotateMaterialByDay<T>(visible, day: day, keyOf: keyOf);
  // v2.39 修：`take: 0`（保留全部候选供轮播左右滑）时，preferFresh 的"首屏预算"
  // 不能跟着变成 0 —— 否则"上次首屏给过的排后面"在轮播模式下静默失效（旧首页
  // 每天回来还是同一张）。take <= 0 时按 [kMaterialDailyTopCount] 算首屏预算。
  final int topBudget = take <= 0 ? kMaterialDailyTopCount : take;
  final preferred = preferFreshMaterialTop<T>(
    rotated,
    lastTopKeys: lastTopKeys,
    top: topBudget,
    keyOf: keyOf,
  );
  if (take <= 0 || preferred.length <= take) return preferred;
  return preferred.sublist(0, take);
}

/// 用户说「不感兴趣」的账本（跨会话、跨页面共用一份）。
///
/// 为什么放在 Hive settings 而不是 SQLite：推荐条目**还没入库**（只是搜索结果），
/// 没有材料 id 可挂；账本记的是"这条链接我不感兴趣"，属于用户偏好的本地记忆，
/// 与「我的材料」不是一回事，也不该因为推荐换了来源就丢。
class MaterialHideLedger {
  MaterialHideLedger._();

  /// 与 [kMaterialHiddenIdsKey] 同义（给测试/诊断读 key 用）。
  static const String boxKey = kMaterialHiddenIdsKey;

  /// 读出整本账（脏数据一律当空，不抛）。key = 隐藏键，value = 写入时间戳(ms)。
  static Map<String, int> load() {
    final box = materialLedgerBox();
    if (box == null) return <String, int>{};
    try {
      final raw = box.get(kMaterialHiddenIdsKey);
      return parseMaterialHiddenLedger(raw);
    } catch (e) {
      debugPrint('ReadFlow 读取不感兴趣账本失败(按空处理): $e');
      return <String, int>{};
    }
  }

  /// 只读一遍键集合（页面过滤用）。
  static Set<String> hiddenKeys() => load().keys.toSet();

  /// 隐藏条数（「恢复已隐藏（N 条）」的 N）。
  static int count() => load().length;

  static bool contains(String key) => key.isNotEmpty && load().containsKey(key);

  /// 记一条「不感兴趣」；返回是否真的写进 Hive。
  ///
  /// [now] 只为测试固定时间戳；生产用当前时间。
  static Future<bool> hide(String key, {DateTime? now}) async {
    final k = key.trim();
    if (k.isEmpty) return false;
    final box = materialLedgerBox();
    if (box == null) return false;
    try {
      final ledger = load()
        ..[k] = (now ?? DateTime.now()).millisecondsSinceEpoch;
      final capped = capMaterialHiddenLedger(ledger);
      await box.put(kMaterialHiddenIdsKey, capped);
      return true;
    } catch (e) {
      debugPrint('ReadFlow 写入不感兴趣账本失败: $e');
      return false;
    }
  }

  /// 撤销一条隐藏（单条恢复；批量恢复用 [clearAll]）。
  static Future<bool> unhide(String key) async {
    final k = key.trim();
    if (k.isEmpty) return false;
    final box = materialLedgerBox();
    if (box == null) return false;
    try {
      final ledger = load();
      if (ledger.remove(k) == null) return true;
      await box.put(kMaterialHiddenIdsKey, ledger);
      return true;
    } catch (e) {
      debugPrint('ReadFlow 取消隐藏失败: $e');
      return false;
    }
  }

  /// 一键清空账本（「恢复已隐藏的材料」）；返回清掉的条数。
  static Future<int> clearAll() async {
    final box = materialLedgerBox();
    final count = load().length;
    if (box == null) return 0;
    try {
      await box.delete(kMaterialHiddenIdsKey);
      return count;
    } catch (e) {
      debugPrint('ReadFlow 清空不感兴趣账本失败: $e');
      return 0;
    }
  }

  /// 上次首屏给过哪几条（Hive 里存 `{'day': '...', 'keys': [...]}`）。
  static Set<String> lastDailyTopKeys() {
    final box = materialLedgerBox();
    if (box == null) return <String>{};
    try {
      final raw = box.get(kMaterialDailyTopKey);
      final parsed = parseMaterialDailyTop(raw);
      final keys = parsed['keys'];
      if (keys is! Iterable) return <String>{};
      return <String>{
        for (final k in keys)
          if ('${k ?? ''}'.trim().isNotEmpty) '${k!}'.trim(),
      };
    } catch (e) {
      debugPrint('ReadFlow 读取首屏记录失败(按空处理): $e');
      return <String>{};
    }
  }

  /// 记下本次首屏给了哪几条（下次进来优先换掉）。
  static Future<bool> saveDailyTop(Iterable<String> keys, {DateTime? now}) async {
    final box = materialLedgerBox();
    if (box == null) return false;
    final clean = <String>[
      for (final k in keys)
        if (k.trim().isNotEmpty) k.trim(),
    ];
    try {
      await box.put(kMaterialDailyTopKey, <String, Object?>{
        'day': materialDayKey(now ?? DateTime.now()),
        'keys': clean,
      });
      return true;
    } catch (e) {
      debugPrint('ReadFlow 写入首屏记录失败: $e');
      return false;
    }
  }

  /// 测试专用：清掉本账本的两个 key（不动 settings box 里的其他设置）。
  static Future<void> clearAllForTest() async {
    final box = materialLedgerBox();
    if (box == null) return;
    try {
      await box.delete(kMaterialHiddenIdsKey);
      await box.delete(kMaterialDailyTopKey);
    } catch (e) {
      debugPrint('ReadFlow 清理账本测试数据失败: $e');
    }
  }
}

/// 容错解析隐藏账本（纯函数）：坏值跳过，`num`/数字字符串都收。
Map<String, int> parseMaterialHiddenLedger(Object? raw) {
  final out = <String, int>{};
  if (raw is! Map) return out;
  raw.forEach((key, value) {
    final k = '$key'.trim();
    if (k.isEmpty) return;
    final ts = value is int
        ? value
        : (value is num
              ? value.toInt()
              : int.tryParse('${value ?? ''}'.trim()));
    if (ts == null) return;
    out[k] = ts;
  });
  return out;
}

/// 容错解析首屏记录（纯函数）：`{day, keys}`；脏数据返回空记录（keys 一定是 List）。
Map<String, Object?> parseMaterialDailyTop(Object? raw) {
  if (raw is! Map) {
    return <String, Object?>{'day': '', 'keys': <String>[]};
  }
  final keys = <String>[];
  final rawKeys = raw['keys'];
  if (rawKeys is Iterable) {
    for (final entry in rawKeys) {
      final k = '${entry ?? ''}'.trim();
      if (k.isNotEmpty) keys.add(k);
    }
  }
  return <String, Object?>{
    'day': '${raw['day'] ?? ''}',
    'keys': keys,
  };
}
