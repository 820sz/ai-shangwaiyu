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
      );
}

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

  const DirectionFeedResult({
    required this.items,
    required this.sourcesTotal,
    this.sourcesFailedCount = 0,
    this.sourcesFailed = const <String>[],
    this.notes = const <String>[],
    this.rawCount = 0,
    required this.selection,
  });
}

// ═══════════════════════════════════════════════════════════════════════
// 纯函数：条目 → DirectionArticle / 去重 / 排序 / 选池
// ═══════════════════════════════════════════════════════════════════════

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
  final String? image = ContentQuality.absoluteHttpUrl(item.imageUrl ?? '');
  return DirectionArticle(
    title: title,
    url: url,
    sourceId: source.id,
    sourceLabel: source.label,
    kind: source.kind,
    publishedAt: parseFeedPublished(item.published),
    imageUrl: (image ?? '').trim().isEmpty ? null : image,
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
  final String? image = ContentQuality.absoluteHttpUrl(c.imageUrl ?? '');
  return DirectionArticle(
    title: title,
    url: url,
    sourceId: kDirectionExamSourceId,
    sourceLabel: label,
    kind: 'exam',
    publishedAt: c.date,
    imageUrl: (image ?? '').trim().isEmpty ? null : image,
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
      if (feedSourceIds.contains(a.sourceId) || (a.isExam && examAsked)) a,
  ];
  if (eligible.isEmpty) return const <DirectionArticle>[];
  final sorted = sortDirectionArticlesByTime(dedupeDirectionArticles(eligible));
  final int sourceCount = feedSourceIds.length + (examAsked ? 1 : 0);
  final int labelCount = labels.length + (examAsked ? 1 : 0);
  final int perSourceCap = sourceCount <= 0
      ? 1
      : ((maxItems + sourceCount - 1) ~/ sourceCount).clamp(1, 4);
  final int perLabelCap = labelCount <= 0
      ? 1
      : ((maxItems + labelCount - 1) ~/ labelCount).clamp(2, 8);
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
  for (int i = 0; i < sorted.length && chosenIdx.length < maxItems; i++) {
    if (chosenIdx.contains(i)) continue;
    if (!canTake(sorted[i])) continue;
    take(i);
  }
  final ordered = chosenIdx.toList()..sort();
  final out = <DirectionArticle>[for (final int i in ordered) sorted[i]];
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
  Future<DirectionFeedResult> load({
    required MaterialDirection direction,
    List<String> selectedIds = const <String>[],
    DirectionExamSearcher? examSearcher,
    int maxItems = kDirectionMaxItems,
  }) async {
    final DirectionSelection selection = resolveDirectionSelection(
      direction: direction,
      selectedIds: selectedIds,
    );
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

    final List<DirectionArticle> items = selectDirectionArticles(
      all: all,
      selection: selection,
      maxItems: maxItems,
    );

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
    return DirectionFeedResult(
      items: items,
      sourcesTotal: sourcesTotal,
      sourcesFailedCount: failedCount,
      sourcesFailed: List<String>.unmodifiable(failedLabels),
      notes: List<String>.unmodifiable(notes),
      rawCount: all.length,
      selection: selection,
    );
  }
}
