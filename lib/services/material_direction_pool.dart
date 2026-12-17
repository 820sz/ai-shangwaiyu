/// 「按方向找」的**公开源聚合池**（v2.40：拉 feed → 文章级过滤 → 去重 →
/// 来源均衡/子分类保底 → 按发布时间新→旧）。
///
/// 与旧 `MaterialDiscovery`（官方搜索+抓正文+打分）彻底分开：
/// - 不发官方搜索/不计费（真题子分类除外，由调用方注入 [DirectionExamSearcher]）；
/// - 不抓正文（打开「开始读」时才抓，见频道页 `_fetchDirectionContentFor`）；
/// - 输出 [DirectionArticle]（英文原题 + 来源 + 发布时间 + 类型 + 可选封面），
///   中文译名由 `MaterialTitleTranslation` 异步补（卡片中文主标题 + 英文副题）。
///
/// 纯函数（可单测）：[dedupeDirectionArticles] / [sortDirectionArticlesByTime] /
/// [selectDirectionArticles] / [articleFromFeedItem] / [examArticleFromCandidate]。
/// 网络只在 [fetchDirectionFeed]；测试注入 `DirectionFeedFetcher` 假实现，不连真网。
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;

import 'content_quality.dart';
import 'feed_date.dart';
import 'feed_parser.dart';
import 'material_cover_backfill.dart' show usableMaterialCoverUrl;
import 'material_direction_catalog.dart';
import 'material_direction_fetcher.dart';
import 'material_direction_quality.dart';
import 'material_discovery.dart' show DiscoveredCandidate;
import 'material_taxonomy.dart';
import 'url_key.dart';

/// 测试注入：按源抓原始条目（假 feed，不联网）。
typedef DirectionFeedFetcher = Future<List<FeedItem>> Function(
  DirectionSource source,
);

/// 测试注入：真题搜索（返回官方搜索的候选；生产走 `MaterialDiscovery.discover`）。
typedef DirectionExamSearcher = Future<List<DiscoveredCandidate>> Function(
  List<String> queries,
);

/// 一条「按方向找」的候选（文章级）。
class DirectionArticle {
  /// 英文原题（Gutenberg 书名 / arXiv 论文题 / 新闻标题）；真题可能是中文原题。
  final String title;

  /// 中文译名（异步补；'' = 还没译/不需要）。卡片：中文主标题 + 英文副题。
  String titleCn;

  final String url;

  /// 人话来源名：`NPR` / `ScienceDaily` / `Phys.org` / `Smithsonian` / `arXiv` …
  final String sourceLabel;

  /// 目录源 id（feed 源 id 或 [kDirectionExamSourceId]）；只用于配额/去重。
  final String sourceId;

  /// 类型：`news` / `article` / `paper` / `book` / `exam`（卡片类型图标/入库 kind）。
  final String kind;

  final DateTime? publishedAt;
  final String? imageUrl;

  /// 是否来自真题搜索（限额单独算）；不展示"搜索"字样。
  final bool isExam;
  final int authority;
  final bool fromSearchApi;

  /// v2.41：AI 全网选材发现的文章（官方搜索发现 + 质量闸通过）——选池时按
  /// 质量优先单独成组（最多 [kDirectionAiMaxPicked] 条，来源名≤2，宁缺勿滥）。
  final bool aiPicked;

  /// AI 候选质量分（0~100；仅 [aiPicked] 有意义；低于 [kDirectionAiMinQuality] 不选）。
  final double qualityScore;

  /// AI 候选已抓到的正文（打开/保存时直接复用，不再重复抓；目录源为 null）。
  final String? content;

  DirectionArticle({
    required this.title,
    this.titleCn = '',
    required this.url,
    required this.sourceLabel,
    required this.sourceId,
    required this.kind,
    this.publishedAt,
    this.imageUrl,
    this.isExam = false,
    this.authority = -1,
    this.fromSearchApi = false,
    this.aiPicked = false,
    this.qualityScore = 0,
    this.content,
  });

  DirectionArticle copyWith({String? titleCn}) => DirectionArticle(
        title: title,
        titleCn: titleCn ?? this.titleCn,
        url: url,
        sourceLabel: sourceLabel,
        sourceId: sourceId,
        kind: kind,
        publishedAt: publishedAt,
        imageUrl: imageUrl,
        isExam: isExam,
        authority: authority,
        fromSearchApi: fromSearchApi,
        aiPicked: aiPicked,
        qualityScore: qualityScore,
        content: content,
      );
}

/// v2.41：每批最多选几条 AI 全网选材（其余仍是公开源基线，合计 ≤24）。
const int kDirectionAiMaxPicked = 4;

/// AI 候选质量分下限（低于它不选：宁缺勿滥，不为凑数塞弱文章）。
const double kDirectionAiMinQuality = 45;

/// AI 全网选材的一次结果（`material_direction_ai.dart` 生产构造；测试注入 fake）。
class DirectionAiOutcome {
  /// 已过文章级/正文质量闸的 AI 候选（`aiPicked: true`，带 qualityScore/content）。
  final List<DirectionArticle> articles;

  /// 官方搜索返回的原始候选数（含被拒的）
  final int rawCount;

  /// 本次官方搜索/抓取成功请求数（计费口径）
  final int requests;

  /// 估算花费（元）
  final double costCny;

  /// 给用户的一句说明（AI 没找到/没成功；不刷屏）
  final List<String> notes;

  const DirectionAiOutcome({
    this.articles = const <DirectionArticle>[],
    this.rawCount = 0,
    this.requests = 0,
    this.costCny = 0,
    this.notes = const <String>[],
  });
}

/// 测试/界面可注入的 AI 选材执行者；入参 = 当前方向 + 已选子分类。
typedef DirectionAiRunner = Future<DirectionAiOutcome> Function(
  MaterialDirection direction,
  List<String> selectedIds,
);

/// 一次聚合的结果（页面直接用于渲染 + 如实说"N 个源未连上"）。
class DirectionFeedResult {
  final List<DirectionArticle> items;

  /// 本次尝试的源数（feed 源 + 真题搜索 1）
  final int sourcesTotal;

  /// 实际失败的源数（按 feed 计，不按来源名去重）
  final int sourcesFailedCount;

  /// 失败源的**展示名**（去重：`NPR`、`ScienceDaily`…；真题失败记 `真题`）
  final List<String> sourcesFailed;

  /// 给用户看的一句说明（源未连上 / 全失败 / 真题源有限 / 没找到新文章）
  final List<String> notes;

  /// 通过文章级过滤的原始条数（展示"从 N 条里选出…"用，测试可断言）
  final int rawCount;

  final DirectionSelection selection;

  /// v2.41：本次是否跑了 AI 全网选材；选进池的 AI 条数；成功请求数/估算花费。
  final bool aiRan;
  final int aiPickedCount;
  final int aiRequests;
  final double aiCostCny;

  const DirectionFeedResult({
    required this.items,
    required this.sourcesTotal,
    this.sourcesFailedCount = 0,
    this.sourcesFailed = const <String>[],
    this.notes = const <String>[],
    this.rawCount = 0,
    required this.selection,
    this.aiRan = false,
    this.aiPickedCount = 0,
    this.aiRequests = 0,
    this.aiCostCny = 0,
  });
}

// ═══════════════════════════════════════════════════════════════════════
// 纯函数：条目 → DirectionArticle / 去重 / 排序 / 选池
// ═══════════════════════════════════════════════════════════════════════

/// 封面地址清洗（v2.41 全链统一口径）：必须是可用 http(s)（`usableMaterialCoverUrl`：
/// 拒 data:/file:/带空格/空串；`ContentQuality.absoluteHttpUrl` 先补协议/转义）。
String? directionCoverUrl(String? raw) {
  var s = (raw ?? '').trim();
  // 协议相对地址（`//cdn.example.com/a.jpg`）补 https 再走统一校验
  if (s.startsWith('//')) s = 'https:$s';
  final abs = ContentQuality.absoluteHttpUrl(s);
  if (!usableMaterialCoverUrl(abs)) return null;
  return abs!.trim();
}

/// feed 原始条目 → 文章级 [DirectionArticle]（不合格返回 null）。
DirectionArticle? articleFromFeedItem({
  required DirectionSource source,
  required FeedItem item,
}) {
  final String url = item.link.trim();
  final String title = cleanDirectionTitle(item.title, sourceLabel: source.label);
  if (title.isEmpty) return null;
  final String? reject = rejectDirectionCandidate(
    title: title,
    url: url,
    sourceLabel: source.label,
    kind: source.kind,
  );
  if (reject != null) return null;
  final String? image = directionCoverUrl(item.imageUrl);
  return DirectionArticle(
    title: title,
    url: url,
    sourceId: source.id,
    sourceLabel: source.label,
    kind: source.kind,
    publishedAt: parseFeedPublished(item.published),
    imageUrl: image,
    isExam: false,
    authority: -1,
    fromSearchApi: false,
  );
}

/// 把 `DeepSeek 搜索 · 教育考试` 这类内部标签洗成人话来源名（绝不出现"DeepSeek 搜索"）。
String humanDirectionSourceLabel(String raw, {String url = ''}) {
  var s = raw.trim();
  s = s.replaceFirst(RegExp(r'^DeepSeek\s*搜索\s*[·:：\-]\s*'), '').trim();
  if (s == 'DeepSeek 搜索' || s == 'DeepSeek' || s == '搜索') s = '';
  if (s.isEmpty) {
    final String host = Uri.tryParse(url)?.host ?? '';
    s = host.startsWith('www.') ? host.substring(4) : host;
    if (s.isEmpty) s = '公开源';
  }
  return s;
}

/// 官方搜索候选 → 真题 [DirectionArticle]（只收真题文章页；不合格返回 null）。
DirectionArticle? examArticleFromCandidate(DiscoveredCandidate c) {
  final String title = cleanDirectionTitle(c.title);
  final String url = c.url.trim();
  if (title.isEmpty) return null;
  final String label = humanDirectionSourceLabel(c.sourceLabel, url: url);
  final String? reject = rejectExamCandidate(
    title: title,
    url: url,
    snippet: c.snippet,
    sourceLabel: label,
  );
  if (reject != null) return null;
  final String? image = directionCoverUrl(c.imageUrl);
  return DirectionArticle(
    title: title,
    url: url,
    sourceId: kDirectionExamSourceId,
    sourceLabel: label,
    kind: 'exam',
    publishedAt: c.date,
    imageUrl: image,
    isExam: true,
    authority: c.authority,
    fromSearchApi: true,
  );
}

/// 去重（纯函数）：URL 归一键 + 标题归一键（跨源同题只留先出现的）。
List<DirectionArticle> dedupeDirectionArticles(
  Iterable<DirectionArticle> items,
) {
  final out = <DirectionArticle>[];
  final urls = <String>{};
  final titles = <String>{};
  for (final DirectionArticle a in items) {
    final String uk = normalizedUrlKey(a.url);
    if (uk.isNotEmpty && !urls.add(uk)) continue;
    final String tk = titleDedupeKey(a.title);
    if (tk.length >= 8 && !titles.add(tk)) continue;
    out.add(a);
  }
  return out;
}

/// 排序（纯函数）：发布时间**新 → 旧**；无日期排最后；同时间保持输入顺序（稳定）。
List<DirectionArticle> sortDirectionArticlesByTime(
  List<DirectionArticle> items,
) {
  final indexed = <(int, DirectionArticle)>[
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
  return <DirectionArticle>[for (final e in indexed) e.$2];
}

/// 选池（纯函数）：来源均衡 + 多子分类保底 + 按时间排序，最多 [maxItems]。
///
/// - 每源上限 `ceil(maxItems / 源数)`（1~4）；每个**来源名**上限
///   `ceil(maxItems / 来源名数)`（2~8）→ 防单一源/单一媒体刷屏（NPR 有多个
///   feed，但整体也受来源名上限约束）；
/// - 选多个子分类（含「整个方向」）时，**每个子分类先保底 [reservePerSubtopic]
///   条**（在时间排序里靠前但该子分类可能偏旧，也保证进池），再按时间填满；
/// - 真题候选单独限额（最多 8 条），不占 feed 源配额；
/// - 最终仍按发布时间新→旧排列（无日期排最后）。
List<DirectionArticle> selectDirectionArticles({
  required List<DirectionArticle> all,
  required DirectionSelection selection,
  int maxItems = kDirectionMaxItems,
  int reservePerSubtopic = kDirectionSubtopicReserve,
}) {
  if (all.isEmpty || maxItems <= 0) return const <DirectionArticle>[];
  final Set<String> feedSourceIds = <String>{
    for (final DirectionSource s in selection.feedSources) s.id,
  };
  final Set<String> labels = <String>{
    for (final DirectionSource s in selection.feedSources) s.label,
  };
  final bool examAsked = selection.hasExam;
  final eligible = <DirectionArticle>[
    for (final DirectionArticle a in all)
      if (a.aiPicked ||
          feedSourceIds.contains(a.sourceId) ||
          (a.isExam && examAsked))
        a,
  ];
  if (eligible.isEmpty) return const <DirectionArticle>[];
  // 去重（URL/标题归一）+ 时间排序；AI 与目录重复时保留目录（`all` 里目录在前）。
  final uniqueSorted = sortDirectionArticlesByTime(dedupeDirectionArticles(eligible));

  // ── v2.41 AI 全网选材：质量优先（分高→新），最多 4 条、同来源名≤2、宁缺勿滥 ──
  final aiPool = <DirectionArticle>[
    for (final a in uniqueSorted)
      if (a.aiPicked && a.qualityScore >= kDirectionAiMinQuality) a,
  ];
  aiPool.sort((a, b) {
    final int byQuality = b.qualityScore.compareTo(a.qualityScore);
    if (byQuality != 0) return byQuality;
    final DateTime? pa = a.publishedAt;
    final DateTime? pb = b.publishedAt;
    if (pa == null && pb == null) return 0;
    if (pa == null) return 1;
    if (pb == null) return -1;
    return pb.compareTo(pa);
  });
  final pickedAi = <DirectionArticle>[];
  final aiLabelCounts = <String, int>{};
  final int aiCap = maxItems >= 8 ? kDirectionAiMaxPicked : (maxItems ~/ 2);
  for (final a in aiPool) {
    if (pickedAi.length >= aiCap) break;
    if ((aiLabelCounts[a.sourceLabel] ?? 0) >= 2) continue;
    pickedAi.add(a);
    aiLabelCounts[a.sourceLabel] = (aiLabelCounts[a.sourceLabel] ?? 0) + 1;
  }

  // ── 目录源基线：来源均衡 + 子分类保底 + 时间；预算 = maxItems - AI 精选 ──
  final int budget = maxItems - pickedAi.length;
  final sorted = <DirectionArticle>[
    for (final a in uniqueSorted)
      if (!a.aiPicked) a,
  ];
  final dirOut = <DirectionArticle>[];
  if (budget > 0 && sorted.isNotEmpty) {
    final int sourceCount = feedSourceIds.length + (examAsked ? 1 : 0);
    final int labelCount = labels.length + (examAsked ? 1 : 0);
    final int perSourceCap = sourceCount <= 0
        ? 1
        : ((budget + sourceCount - 1) ~/ sourceCount).clamp(1, 4);
    final int perLabelCap = labelCount <= 0
        ? 1
        : ((budget + labelCount - 1) ~/ labelCount).clamp(2, 8);
    const int examCap = 8;

    final sourceCounts = <String, int>{};
    final labelCounts = <String, int>{};
    var examCount = 0;
    final chosenIdx = <int>{};

    bool canTake(DirectionArticle a) {
      if (a.isExam) return examCount < examCap;
      if ((sourceCounts[a.sourceId] ?? 0) >= perSourceCap) return false;
      if ((labelCounts[a.sourceLabel] ?? 0) >= perLabelCap) return false;
      return true;
    }

    void take(int i) {
      final DirectionArticle a = sorted[i];
      chosenIdx.add(i);
      if (a.isExam) {
        examCount++;
      } else {
        sourceCounts[a.sourceId] = (sourceCounts[a.sourceId] ?? 0) + 1;
        labelCounts[a.sourceLabel] = (labelCounts[a.sourceLabel] ?? 0) + 1;
      }
    }

    bool inSubtopic(DirectionArticle a, String sub) {
      final List<String>? ids = selection.subtopicSources[sub];
      if (ids == null) return false;
      if (a.isExam) return ids.contains(kDirectionExamSourceId);
      return ids.contains(a.sourceId);
    }

    final List<String> subs = selection.subtopics;
    if (subs.length > 1 && reservePerSubtopic > 0) {
      for (final String sub in subs) {
        var took = 0;
        for (int i = 0; i < sorted.length && took < reservePerSubtopic; i++) {
          if (chosenIdx.contains(i)) continue;
          final DirectionArticle a = sorted[i];
          if (!inSubtopic(a, sub)) continue;
          if (!canTake(a)) continue;
          take(i);
          took++;
        }
      }
    }
    for (int i = 0; i < sorted.length && chosenIdx.length < budget; i++) {
      if (chosenIdx.contains(i)) continue;
      if (!canTake(sorted[i])) continue;
      take(i);
    }
    final ordered = chosenIdx.toList()..sort();
    for (final int i in ordered) {
      dirOut.add(sorted[i]);
    }
  }
  // 顺序：AI 精选（质量优先）在前 → 目录源（时间新→旧）。
  final out = <DirectionArticle>[...pickedAi, ...dirOut];
  return out.length > maxItems ? out.sublist(0, maxItems) : out;
}

// ═══════════════════════════════════════════════════════════════════════
// 聚合器（可注入假 fetcher / 假真题搜索；测试不连真网）
// ═══════════════════════════════════════════════════════════════════════

class _SourceOutcome {
  const _SourceOutcome({
    required this.source,
    required this.items,
    required this.failed,
  });
  final DirectionSource source;
  final List<FeedItem> items;
  final bool failed;
}

class MaterialDirectionPool {
  MaterialDirectionPool({DirectionFeedFetcher? fetcher}) : _fetcher = fetcher;

  final DirectionFeedFetcher? _fetcher;

  /// 拉一次「按方向找」：并行拉所有源（各源自带超时；单源失败静默）+ 可选真题
  /// 搜索 → 文章级过滤 → 去重 → 保底/均衡选池 → 按时间新→旧。
  ///
  /// [selectedIds] 为空 = 整个方向（真题子分类不自动发起搜索，防整方向自动花钱）。
  /// [examSearcher] 只在选中真题子分类时调用；为 null 且需要真题时如实记失败。
  /// [aiRunner] **仅在用户手动刷新并选择 AI 全网选材时**传入（v2.41；付费，
  /// 由界面先确认）；为 null = 只用公开源基线（免费）。与 feed 拉取并行。
  Future<DirectionFeedResult> load({
    required MaterialDirection direction,
    List<String> selectedIds = const <String>[],
    DirectionExamSearcher? examSearcher,
    DirectionAiRunner? aiRunner,
    int maxItems = kDirectionMaxItems,
  }) async {
    final DirectionSelection selection = resolveDirectionSelection(
      direction: direction,
      selectedIds: selectedIds,
    );
    final Future<DirectionAiOutcome?>? aiFuture = aiRunner == null
        ? null
        : () async {
            try {
              return await aiRunner(direction, selectedIds);
            } catch (e) {
              debugPrint('ReadFlow AI 全网选材失败: $e');
              return const DirectionAiOutcome(
                notes: <String>['AI 选材没成功，已用公开源结果'],
              );
            }
          }();
    final List<_SourceOutcome> outcomes = await Future.wait(
      selection.feedSources.map((DirectionSource s) async {
        try {
          final DirectionFeedFetcher fetcher = _fetcher ?? fetchDirectionFeed;
          final List<FeedItem> items = await fetcher(s).timeout(
            Duration(seconds: s.timeoutSeconds),
          );
          return _SourceOutcome(
            source: s,
            items: items.take(kDirectionRawPerSource).toList(),
            failed: false,
          );
        } catch (e) {
          debugPrint('ReadFlow 按方向找源失败(${s.id}): $e');
          return _SourceOutcome(
            source: s,
            items: const <FeedItem>[],
            failed: true,
          );
        }
      }),
    );

    var examAsked = selection.hasExam;
    var examFailed = false;
    var rawExam = <DiscoveredCandidate>[];
    if (examAsked) {
      if (examSearcher == null) {
        examFailed = true;
      } else {
        try {
          rawExam = await examSearcher(selection.examQueries);
        } catch (e) {
          debugPrint('ReadFlow 按方向找真题搜索失败: $e');
          examFailed = true;
        }
      }
    }

    final all = <DirectionArticle>[];
    for (final _SourceOutcome o in outcomes) {
      for (final FeedItem item in o.items) {
        final DirectionArticle? a = articleFromFeedItem(
          source: o.source,
          item: item,
        );
        if (a != null) all.add(a);
      }
    }
    final examArticles = <DirectionArticle>[
      for (final DiscoveredCandidate c in rawExam)
        if (examArticleFromCandidate(c) != null) examArticleFromCandidate(c)!,
    ];
    all.addAll(examArticles);
    // AI 候选：与目录源一起进选池（AI 按质量单独成组；与目录重复的由去重保留目录）。
    final DirectionAiOutcome? ai = aiFuture == null ? null : await aiFuture;
    if (ai != null) all.addAll(ai.articles);

    final List<DirectionArticle> items = selectDirectionArticles(
      all: all,
      selection: selection,
      maxItems: maxItems,
    );
    final int aiPicked = items.where((a) => a.aiPicked).length;

    final failedLabels = <String>[];
    var failedCount = 0;
    for (final _SourceOutcome o in outcomes) {
      if (!o.failed) continue;
      failedCount++;
      if (!failedLabels.contains(o.source.label)) {
        failedLabels.add(o.source.label);
      }
    }
    if (examFailed) {
      failedCount++;
      if (!failedLabels.contains('真题')) failedLabels.add('真题');
    }
    final sourcesTotal =
        selection.feedSources.length + (examAsked ? 1 : 0);
    final notes = <String>[];
    if (sourcesTotal > 0 && failedCount >= sourcesTotal && items.isEmpty) {
      notes.add('公开源这次都没连上（可能网络不通），稍后重试或下拉刷新');
    } else if (failedCount > 0) {
      // 数量在状态行（`已更新：N 篇（M 个源未连上）`）；这里只说**哪些**没连上
      final shown = failedLabels.take(4).join('、');
      notes.add('未连上的源：$shown${failedLabels.length > 4 ? ' 等' : ''}');
    }
    if (examAsked && examArticles.isEmpty) {
      notes.add('真题源有限，建议在「找材料」按考试搜索');
    }
    if (items.isEmpty && notes.isEmpty) {
      notes.add('这次公开源里没有找到新的文章，点刷新再看');
    }
    if (ai != null) {
      if (ai.notes.isNotEmpty) notes.addAll(ai.notes);
      if (aiPicked == 0 && ai.notes.isEmpty) {
        notes.add('AI 没找到符合质量要求的新文章');
      }
    }
    return DirectionFeedResult(
      items: items,
      sourcesTotal: sourcesTotal,
      sourcesFailedCount: failedCount,
      sourcesFailed: List<String>.unmodifiable(failedLabels),
      notes: List<String>.unmodifiable(notes),
      rawCount: all.length,
      selection: selection,
      aiRan: aiRunner != null,
      aiPickedCount: aiPicked,
      aiRequests: ai?.requests ?? 0,
      aiCostCny: ai?.costCny ?? 0,
    );
  }
}
