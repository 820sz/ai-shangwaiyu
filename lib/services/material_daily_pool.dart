/// 材料中心「今日精读」的**候选池构建与拉取**（v2.39）。
///
/// 旧实现（`MaterialCenterScreen._loadDaily`）只看 `npr`/`gutenberg` 两个源、
/// 书架前 5 篇永远在 → 用户原话「每日精读不更新」。现在：
/// - 5 个实测可达公开源（[kMaterialDailySourceIds]）**并发**拉取，每源 4 条、
///   各自 7s 超时，单源失败**静默跳过**不拖垮整体；
/// - 全部 `published` 经 `parseFeedPublished`（RSS 2.0 的 RFC 822 + Atom ISO 8601）
///   解析成**本地时区**；候选按发布时间**新 → 旧**排，没时间的排后面；
/// - 书架未读完条目保留作兜底（离线也能读）：公开源有结果时排后，全失败才上前；
/// - 候选池上限 24（公开 20 + 书库 4）。
///
/// 都是纯逻辑 + 可注入的 [MaterialDailyListItems] 回调（测试不连真网）；模型与时间
/// 口径在 `material_daily.dart`，缓存/TTL 在 `material_daily_cache.dart`。
library;

import '../widgets/material_cover.dart' show MaterialLevel;
import 'feed_date.dart';
import 'feed_parser.dart';
import 'material_daily.dart';
import 'material_hide_ledger.dart' show arrangeMaterialDailyCandidates;
import 'material_library.dart';
import 'material_need.dart';
import 'material_prefs.dart';
import 'material_source.dart';

/// 拉某个源的列表条目（与 [MaterialSourceService.listItems] 同签名，可注入替身）。
typedef MaterialDailyListItems = Future<List<FeedItem>> Function(
  String sourceId, {
  int limit,
});

/// 候选池用到的公开源（全部在 `MaterialSourceService.measuredReachable` 里，实测可达）。
const List<String> kMaterialDailySourceIds = <String>[
  'npr',
  'nasa',
  'sciencedaily',
  'gutenberg',
  'arxiv',
];

/// 每源取几条（5 源 × 4 = 20 条公开候选）。
const int kMaterialDailyPerSourceLimit = 4;

/// 书库兜底候选上限（未读完、按需求排前几篇）。
const int kMaterialDailyShelfLimit = 4;

/// 候选池上限（~24，别无限大）。
const int kMaterialDailyPoolCap = 24;

/// 单源超时：一个源慢/挂不能拖垮整屏（失败静默跳过）。
const Duration kMaterialDailySourceTimeout = Duration(seconds: 7);

/// 公开源候选上限（池子容量 - 书库兜底名额）。
const int kMaterialDailyPublicCap = kMaterialDailyPoolCap - kMaterialDailyShelfLimit;

// ═══════════════════════════════════════════════════════════════════
// 推荐理由 / 候选映射
// ═══════════════════════════════════════════════════════════════════

/// 推荐理由（长按预览里显示）：**只用真实依据，不编**。
///
/// - 书库条目有真实认知率时说明落在/不在用户选的难度档；
/// - 有目标/形式偏好就说"符合/偏好"；
/// - 都没有才给默认话术（公开源 = 最新发布；书库 = 未读完兜底）。
String materialDailyReasonFor({
  MaterialNeed need = const MaterialNeed(),
  double? coverage,
  bool fromShelf = false,
}) {
  final List<String> parts = <String>[];
  if (coverage != null && !need.band.isAny) {
    final bool inBand = need.band.contains(coverage);
    parts.add(
      '认知率 ${(coverage * 100).toStringAsFixed(0)}%,${inBand ? '正好落在你选的 ${need.band.label} 档' : '不在你选的 ${need.band.label} 档,今天候选有限先给你看'}',
    );
  }
  if (need.goals.isNotEmpty) {
    parts.add('符合你的目标:${need.goals.join("、")}');
  }
  if (need.kinds.isNotEmpty) {
    parts.add(
      '你偏好的形式:${need.kinds.map((k) => MaterialPrefs.kindLabels[k] ?? k).join("、")}',
    );
  }
  if (parts.isEmpty) {
    parts.add(
      fromShelf
          ? '从你的材料库里挑的未读完一篇,先保持每天的输入节奏'
          : '按公开源最新发布挑的一篇,先保持每天的输入节奏',
    );
  }
  return parts.join(';');
}

/// 书库条目展示的来源名（`s.source` 是源 id，不能直接给用户看）。
String materialDailyShelfSourceLabel(ShelfItem s) {
  if (s.origin == 'import') return '导入';
  final MaterialSource? src = MaterialSourceService.sourceOf(s.source);
  if (src != null) return src.label;
  if (s.source.trim().isEmpty || s.source == 'manual') return '材料库';
  return s.source;
}

/// 公开源的一条 [FeedItem] → 今日精读候选（纯函数，可单测）。
MaterialHubDaily materialDailyFromFeedItem({
  required String sourceId,
  required FeedItem item,
  MaterialNeed need = const MaterialNeed(),
}) {
  final MaterialSource? src = MaterialSourceService.sourceOf(sourceId);
  final String kind = src?.kind ?? 'article';
  final estimate = MaterialLibrary.estimateDifficulty(sourceId: sourceId, kind: kind);
  final int level = MaterialLevel.fallbackForKind(kind);
  final String title = item.title.trim();
  final String link = item.link.trim();
  return MaterialHubDaily(
    title: title.isEmpty ? '未命名文章' : title,
    sourceLabel: src?.label ?? sourceId,
    kind: kind,
    levelLabel: 'Lv$level',
    coverUrl: item.imageUrl,
    url: link,
    publishedAt: parseFeedPublished(item.published),
    sourceId: sourceId,
    accentLabel: MaterialLevel.accentOf(sourceId),
    adviceLine: estimate.label,
    estimateNote: '${estimate.basis} · 开始阅读后按你的词频算真实认知率',
    reason: materialDailyReasonFor(need: need),
  );
}

/// 书库未读完条目 → 兜底候选（按需求排序后的 `shelf` 传入；纯函数，可单测）。
List<MaterialHubDaily> buildMaterialDailyShelfCandidates({
  required List<ShelfItem> shelf,
  MaterialNeed need = const MaterialNeed(),
  int limit = kMaterialDailyShelfLimit,
}) {
  final List<MaterialHubDaily> out = <MaterialHubDaily>[];
  for (final ShelfItem s in shelf) {
    if (s.finished) continue;
    if (out.length >= limit) break;
    final int level = MaterialLevel.of(s.cefr, kind: s.kind);
    final double? coverage = s.coverage;
    out.add(MaterialHubDaily(
      materialId: s.id,
      title: s.titleCn.isNotEmpty ? s.titleCn : s.title,
      titleCn: s.titleCn.isNotEmpty ? s.title : '',
      sourceLabel: materialDailyShelfSourceLabel(s),
      kind: s.kind,
      levelLabel: 'Lv$level',
      knownPercent: coverage != null ? coverage * 100 : null,
      wordCount: s.wordCount,
      estMinutes: s.estMinutes,
      accentLabel: MaterialLevel.accentOf(s.source),
      adviceLine: coverage == null
          ? ''
          : '${s.cefr.isNotEmpty ? s.cefr : "CEFR"} · ${MaterialLevel.matchHint(coverage)}',
      // 「过载」= 落在 i+100 档(阈值见 MaterialBand,与难度提示同一口径)
      adviceWarning:
          coverage != null && MaterialBand.of(coverage) == MaterialBand.i100,
      reason: materialDailyReasonFor(
        need: need,
        coverage: coverage,
        fromShelf: true,
      ),
      coverUrl: MaterialSourceService.coverFor(
        storedCoverUrl: s.coverUrl,
        sourceUrl: s.url,
      ),
      url: s.url,
      fromShelf: true,
      activityAt: s.updatedAt,
      started: s.percent > 0 || s.minutesRead > 0,
      sourceId: s.source,
    ));
  }
  return out;
}

// ═══════════════════════════════════════════════════════════════════
// 排序 / 拼池 / 编排
// ═══════════════════════════════════════════════════════════════════

/// 公开源候选排序：发布时间**新 → 旧**；没有发布时间的排后面；同时间保持原顺序（稳定）。
List<MaterialHubDaily> sortMaterialDailyByPublished(
  List<MaterialHubDaily> items,
) {
  final indexed = <(int, MaterialHubDaily)>[
    for (int i = 0; i < items.length; i++) (i, items[i]),
  ];
  indexed.sort((a, b) {
    final DateTime? pa = a.$2.publishedAt;
    final DateTime? pb = b.$2.publishedAt;
    if (pa == null && pb == null) return a.$1.compareTo(b.$1);
    if (pa == null) return 1;
    if (pb == null) return -1;
    final int byTime = pb.compareTo(pa);
    return byTime != 0 ? byTime : a.$1.compareTo(b.$1);
  });
  return <MaterialHubDaily>[for (final e in indexed) e.$2];
}

/// 拼候选池（纯函数）：公开源在前（已按发布时间排好），书库兜底在后；公开源最多
/// [kMaterialDailyPublicCap] 条（给书库兜底留出名额），按 URL/标题去重，总数不超过 [cap]。
List<MaterialHubDaily> buildMaterialDailyPool({
  required List<MaterialHubDaily> publicItems,
  required List<MaterialHubDaily> shelfItems,
  int cap = kMaterialDailyPoolCap,
  int publicCap = kMaterialDailyPublicCap,
}) {
  final List<MaterialHubDaily> pub = publicItems.length > publicCap
      ? publicItems.sublist(0, publicCap)
      : publicItems;
  final merged = MaterialLibrary.dedupeBy<MaterialHubDaily>(
    <MaterialHubDaily>[...pub, ...shelfItems],
    urlOf: (d) => d.url,
    titleOf: (d) => d.title,
  );
  if (merged.length <= cap) return merged;
  return merged.sublist(0, cap);
}

/// 首屏编排（纯函数）：**公开源有结果时在前、书库兜底在后**；公开源全失败时书库
/// 自然上前。两边各自做「剔隐藏 + 按天稳定 + 上次首屏后移」，再拼起来。
List<MaterialHubDaily> arrangeMaterialDailyPool({
  required List<MaterialHubDaily> publicItems,
  required List<MaterialHubDaily> shelfItems,
  required DateTime day,
  required Set<String> hiddenKeys,
  required Set<String> lastTopKeys,
  required String Function(MaterialHubDaily) keyOf,
  int cap = kMaterialDailyPoolCap,
}) {
  final List<MaterialHubDaily> pub = arrangeMaterialDailyCandidates<MaterialHubDaily>(
    publicItems,
    day: day,
    hiddenKeys: hiddenKeys,
    lastTopKeys: lastTopKeys,
    keyOf: keyOf,
    take: 0,
  );
  final List<MaterialHubDaily> shelf =
      arrangeMaterialDailyCandidates<MaterialHubDaily>(
    shelfItems,
    day: day,
    hiddenKeys: hiddenKeys,
    lastTopKeys: lastTopKeys,
    keyOf: keyOf,
    take: 0,
  );
  final List<MaterialHubDaily> out = <MaterialHubDaily>[...pub, ...shelf];
  if (out.length <= cap) return out;
  return out.sublist(0, cap);
}

// ═══════════════════════════════════════════════════════════════════
// 拉取（并发 + 单源超时 + 失败静默）
// ═══════════════════════════════════════════════════════════════════

/// 一次今日精读公开源拉取的结果。
class MaterialDailyFetchResult {
  /// 公开源候选（已按发布时间新 → 旧排序、去重、封顶 [kMaterialDailyPublicCap]）。
  final List<MaterialHubDaily> publicItems;

  /// 本次成功拿到结果（哪怕条目为空）的源 id。
  final List<String> okSources;

  /// 本次超时/报错/被静默跳过的源 id。
  final List<String> failedSources;

  const MaterialDailyFetchResult({
    required this.publicItems,
    this.okSources = const <String>[],
    this.failedSources = const <String>[],
  });

  const MaterialDailyFetchResult.empty()
      : publicItems = const <MaterialHubDaily>[],
        okSources = const <String>[],
        failedSources = const <String>[];

  bool get hasPublic => publicItems.isNotEmpty;
}

/// 并发拉取所有公开源并把 `published` 解析成 `publishedAt`。
///
/// - 每源独立 try/catch + `.timeout(sourceTimeout)`：单源失败/超时**静默跳过**，
///   绝不拖垮整屏；
/// - 返回的候选只来自成功源，按发布时间新 → 旧排序；没有发布时间的排后面；
/// - 没有任何公开源成功时返回空 `publicItems`（`failedSources` 列出失败源），
///   调用方据此保留旧缓存/回退书架。
Future<MaterialDailyFetchResult> fetchMaterialDailyPool({
  required MaterialDailyListItems listItems,
  MaterialNeed need = const MaterialNeed(),
  List<String> sourceIds = kMaterialDailySourceIds,
  int perSourceLimit = kMaterialDailyPerSourceLimit,
  Duration sourceTimeout = kMaterialDailySourceTimeout,
}) async {
  Future<List<FeedItem>?> one(String id) async {
    try {
      return await listItems(id, limit: perSourceLimit).timeout(sourceTimeout);
    } catch (_) {
      return null; // 单源不可用/超时：跳过（国内网络下个别源常不可达）
    }
  }

  final List<List<FeedItem>?> results =
      await Future.wait<List<FeedItem>?>(<Future<List<FeedItem>?>>[
    for (final String id in sourceIds) one(id),
  ]);

  final List<String> ok = <String>[];
  final List<String> failed = <String>[];
  final List<MaterialHubDaily> raw = <MaterialHubDaily>[];
  for (int i = 0; i < sourceIds.length; i++) {
    final String id = sourceIds[i];
    final List<FeedItem>? items = results[i];
    if (items == null) {
      failed.add(id);
      continue;
    }
    ok.add(id);
    for (final FeedItem it in items) {
      if (it.link.trim().isEmpty) continue;
      raw.add(materialDailyFromFeedItem(sourceId: id, item: it, need: need));
    }
  }
  final List<MaterialHubDaily> sorted = sortMaterialDailyByPublished(raw);
  final List<MaterialHubDaily> unique = MaterialLibrary.dedupeBy<MaterialHubDaily>(
    sorted,
    urlOf: (d) => d.url,
    titleOf: (d) => d.title,
  );
  final List<MaterialHubDaily> capped = unique.length > kMaterialDailyPublicCap
      ? unique.sublist(0, kMaterialDailyPublicCap)
      : unique;
  return MaterialDailyFetchResult(
    publicItems: capped,
    okSources: ok,
    failedSources: failed,
  );
}

/// 默认的网络实现（生产用；测试一律注入假 `listItems`，不连真网）。
Future<List<FeedItem>> defaultMaterialDailyListItems(
  String sourceId, {
  int limit = kMaterialDailyPerSourceLimit,
}) =>
    MaterialSourceService.instance.listItems(sourceId, limit: limit);
