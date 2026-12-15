/// 材料中心「今日精读」的数据层（v2.39）· **模型 / 时间口径 / 打开参数**。
///
/// 用户 2026-12-16 原话：「材料中心"死数据"：每日精读与搜索材料不更新、没有发布
/// 时间 → 接上发布时间、刷新/TTL、能真的更新」。
///
/// 旧实现把候选池拼在 `MaterialCenterScreen._loadDaily` 里，而且
/// - 只看 `npr` / `gutenberg` 两个源 → 池子基本固定，「每日精读不更新」；
/// - `FeedItem.published` 没传 → 卡片上**没有发布时间**；
/// - `_openDaily` 对非书库条目写死 `OriginalHit(sourceId: 'npr', …)` → 别的源走错抓取器。
///
/// 本文件只放**模型与纯函数**（不碰 Hive/网络）：
/// - [MaterialHubDaily]：一张今日精读卡（含 `publishedAt` / `sourceId` / `fromShelf`）；
/// - 日期/时间文案：今天 / 昨天 / N 天前 / MM-DD / YYYY-MM-DD（与
///   `materialResultFormatDay` 同口径），书库显示"读过 / 入库"；"更新于 / 上次更新"；
/// - [materialDailyOpenHit]：`_openDaily` 的打开参数（书库走 `materialId`，
///   公开源用 `sourceId = d.sourceId`，不再写死 npr）；
/// - [materialDailySameBatch]：判断"还是同一批"（用来如实提示"今天还没出新文章"）。
///
/// 候选池构建/拉取在 `material_daily_pool.dart`；缓存与 TTL 在
/// `material_daily_cache.dart`；页面状态在 `material_center_screen.dart`。
library;

import 'package:flutter/foundation.dart' show setEquals;

import 'feed_date.dart';
import 'original_search.dart';
import 'url_key.dart';

/// 公开源默认源（兼容旧缓存/旧数据里没有 `sourceId` 的条目）。
const String kMaterialDailyDefaultSourceId = 'npr';

/// 今日精读的一张候选卡（纯数据；之前放在 `material_hub_home_view.dart`，v2.39 挪到
/// 数据层以便 `material_daily*.dart` 与测试直接构造，旧 import 由 home view 再导出）。
class MaterialHubDaily {
  final int? materialId;
  final String title;
  final String titleCn;
  final String sourceLabel;

  /// 材料类型(book/news/paper/article…)
  final String kind;

  /// 展示用的等级(如 Lv8)
  final String levelLabel;

  /// 认知率(0~100;来自本地分析,没有就 null → 显示预计难度)
  final double? knownPercent;

  final int wordCount;
  final int estMinutes;
  final int summarySentences;

  /// 口音标签(美音/英音),没有就空
  final String accentLabel;

  /// 适配建议行(如 "B2 · 挑战区,读起来略吃力")
  final String adviceLine;
  final bool adviceWarning;

  /// 预计难度的口径说明(没有本地分析时显示)
  final String estimateNote;

  /// 推荐理由(长按预览里显示)
  final String reason;

  final String? coverUrl;
  final String url;

  /// 公开源发布时间（v2.39）：来自 `FeedItem.published` 经 `parseFeedPublished`
  /// 解析成本地时区；解析不了/没有就是 null（**不编造**）。
  final DateTime? publishedAt;

  /// 内容源 id（v2.39）：打开原文时给 `OriginalHit.sourceId` 用（不再是写死的 npr）；
  /// 书库条目走 `materialId`，这里存原材料的 `source` 仅作展示/记录。
  final String sourceId;

  /// 是否书库（书架未读完）兜底候选（v2.39）。
  final bool fromShelf;

  /// 书库条目的最近活动时间：有进度 = 最后一次读的时间，否则 = 入库时间
  /// （来自 `ShelfItem.updatedAt`）。公开源条目为 null（用 [publishedAt]）。
  final DateTime? activityAt;

  /// 书库条目是否已经开始读（决定文案"读过"还是"入库"）。
  final bool started;

  const MaterialHubDaily({
    this.materialId,
    required this.title,
    this.titleCn = '',
    this.sourceLabel = '',
    this.kind = 'article',
    this.levelLabel = '',
    this.knownPercent,
    this.wordCount = 0,
    this.estMinutes = 0,
    this.summarySentences = 0,
    this.accentLabel = '',
    this.adviceLine = '',
    this.adviceWarning = false,
    this.estimateNote = '',
    this.reason = '',
    this.coverUrl,
    this.url = '',
    this.publishedAt,
    this.sourceId = kMaterialDailyDefaultSourceId,
    this.fromShelf = false,
    this.activityAt,
    this.started = false,
  });

  /// 书库/最近活动语义（而不是"发布时间"）。
  bool get isShelfItem => fromShelf || materialId != null;

  String get kindLabel => switch (kind) {
        'book' => '公版书',
        'paper' => '论文',
        'news' => '外刊',
        'podcast' => '播客',
        'wiki' => '百科',
        'exam' => '真题',
        _ => '文章',
      };

  /// 一行元信息（含发布时间 / 最近活动，v2.39）：长按预览/纯文本场景直接用它。
  String get metaLine => metaLineWith();

  /// 同 [metaLine]，但用注入的 [now] 算"今天/昨天/N 天前"（预览/测试确定性）。
  String metaLineWith({DateTime? now}) {
    final String time = materialDailyTimeLabel(this, now: now);
    final List<String> parts = <String>[
      if (time.isNotEmpty) time,
      if (knownPercent != null) '已知 ${knownPercent!.toStringAsFixed(0)}%',
      if (wordCount > 0) '$wordCount 词',
      if (estMinutes > 0) '约 $estMinutes 分钟',
      if (levelLabel.isNotEmpty) levelLabel,
      if (accentLabel.isNotEmpty) accentLabel,
    ];
    return parts.join(' · ');
  }

  /// 卡片身份（列表 key / 比较同一批用）：有 URL 用归一键，书库退回 materialId。
  String get identityKey {
    final String k = normalizedUrlKey(url);
    if (k.isNotEmpty) return k;
    return materialId == null ? '' : 'id:$materialId';
  }
}

// ═══════════════════════════════════════════════════════════════════
// 日期 / 时间文案（与 materialResultFormatDay 同口径：今天 / 昨天 / N 天前 / MM-DD / YYYY-MM-DD）
// ═══════════════════════════════════════════════════════════════════

String _two(int v) => v.toString().padLeft(2, '0');

/// 发布时间/最近活动的"日子"口径（纯函数，可单测）。
///
/// 与 `materialResultFormatDay`（频道页/搜索卡）共用唯一一份实现
/// [materialDateFormatDay]（`services/feed_date.dart`）：今天 / 昨天 / 2~6 天前 /
/// 同年 MM-DD / 跨年 YYYY-MM-DD；未来时间按实际日期给 MM-DD。
String materialDailyFormatDay(DateTime time, {DateTime? now}) =>
    materialDateFormatDay(time, now: now);

/// 卡片上的时间标签（纯函数）：公开源 = 发布时间（"今天发布"）；书库 = 最近活动
/// （"3 天前读过" / "3 天前入库"）。没有时间信息就空串（界面不显示空 pill）。
String materialDailyTimeLabel(MaterialHubDaily d, {DateTime? now}) {
  final DateTime n = now ?? DateTime.now();
  if (d.isShelfItem) {
    final DateTime? t = d.activityAt;
    if (t == null) return '';
    return '${materialDailyFormatDay(t, now: n)}${d.started ? '读过' : '入库'}';
  }
  final DateTime? t = d.publishedAt;
  if (t == null) return '';
  return '${materialDailyFormatDay(t, now: n)}发布';
}

const List<String> _weekdays = <String>[
  '周一',
  '周二',
  '周三',
  '周四',
  '周五',
  '周六',
  '周日',
];

/// 页头日期行："12 月 16 日 · 周三"。
String materialDailyDateLine(DateTime now) =>
    '${now.month} 月 ${now.day} 日 · ${_weekdays[now.weekday - 1]}';

String _hm(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';

/// 今日精读标题区的时间行（纯函数）：
/// - 有新鲜数据："12 月 16 日 · 更新于 08:30"；
/// - 过期/上次拉取失败："上次更新 · 08:30" 或 "上次更新 · 12-15 22:03"（如实，不假装）；
/// - 正在拉取：末尾补 "· 正在更新中…"；还没有任何数据且没在拉："暂时没连上公开源 · 先看书架里的"。
String materialDailyUpdatedLabel({
  DateTime? updatedAt,
  bool loading = false,
  bool stale = false,
  DateTime? now,
}) {
  final DateTime n = now ?? DateTime.now();
  if (updatedAt == null) {
    return loading ? '正在更新今日精读…' : '暂时没连上公开源 · 先看书架里的';
  }
  final bool sameDay = updatedAt.year == n.year &&
      updatedAt.month == n.month &&
      updatedAt.day == n.day;
  final String base;
  if (!stale && sameDay) {
    base = '${n.month} 月 ${n.day} 日 · 更新于 ${_hm(updatedAt)}';
  } else {
    final String stamp = sameDay
        ? _hm(updatedAt)
        : '${_two(updatedAt.month)}-${_two(updatedAt.day)} ${_hm(updatedAt)}';
    base = '上次更新 · $stamp';
  }
  return loading ? '$base · 正在更新中…' : base;
}

// ═══════════════════════════════════════════════════════════════════
// 打开参数 / 同一批判断
// ═══════════════════════════════════════════════════════════════════

/// 今日精读条目「开始阅读」的打开参数：
/// - 书库条目（有 `materialId`）→ null（调用方走阅读器 `MaterialReaderScreen(materialId:)`）；
/// - 公开源条目 → `OriginalHit(sourceId: d.sourceId, …)`，**不再写死 npr**
///   （否则 gutenberg 书会被当网页抓、arXiv 摘要走错抓取器）。
OriginalHit? materialDailyOpenHit(MaterialHubDaily d) {
  if (d.materialId != null) return null;
  final String url = d.url.trim();
  if (url.isEmpty) return null;
  final String sourceId =
      d.sourceId.trim().isEmpty ? kMaterialDailyDefaultSourceId : d.sourceId.trim();
  return OriginalHit(
    sourceId: sourceId,
    sourceId2: url,
    title: d.title,
    url: url,
  );
}

/// 两批候选是不是同一批（按身份键集合比较）：用于「换一批/刷新」后如实提示
/// "今天公开源还没出新文章"（不假装换到了新内容）。
bool materialDailySameBatch(
  Iterable<MaterialHubDaily> a,
  Iterable<MaterialHubDaily> b,
) {
  Set<String> keysOf(Iterable<MaterialHubDaily> items) => <String>{
        for (final MaterialHubDaily d in items)
          if (d.identityKey.isNotEmpty) d.identityKey,
      };
  return setEquals(keysOf(a), keysOf(b));
}
