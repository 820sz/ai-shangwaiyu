/// v2.41「AI 全网选材」：在公开源基线之外，用现有官方搜索/抓取能力在**全网**
/// 找高质量文章（目录外站点也可以），质量优先、宁缺勿滥。
///
/// 复用（不新造 API/Key）：
/// - `DeepSeekSearchClient`：官方 Search/Fetch（¥5/千次成功请求 = ¥0.005/次）；
/// - `MaterialDiscovery.discover(usePublicSources:false, useSearchApi:true,
///   enableRefine:false, queries: ≤2, maxFetch: ≤4)`：官方搜索 → 过滤 → 抓正文；
/// - `MaterialContentReview.evaluate`（结构体检）+ `ContentQuality.rejectReason`
///   （现有正文质量闸）+ 文章级标题/URL 过滤（`material_direction_quality.dart`）。
///
/// 成本上限：2 次搜索 + 4 次抓取 = 6 次成功请求 ≈ **¥0.03**（仅成功请求计费）。
/// 本文件**不自动发起**任何付费调用：只在用户手动刷新并在确认 sheet 里选择
/// 「AI 全网找好文章」时，由频道页注入执行（见 `MaterialChannelScreen`）。
library;

import 'package:flutter/foundation.dart' show debugPrint;

import '../models/learner_model.dart';
import '../models/vocabulary.dart';
import 'content_quality.dart';
import 'deepseek_search.dart';
import 'input_prefs.dart';
import 'learner_model_store.dart';
import 'material_content_review.dart';
import 'material_direction_pool.dart';
import 'material_direction_quality.dart';
import 'material_discovery.dart';
import 'material_taxonomy.dart';

/// 一次 AI 全网选材最多发几条官方搜索（决定查询计划与费用上限）
const int kDirectionAiMaxQueries = 2;

/// 一次 AI 全网选材最多抓几篇正文（与搜索合计 = 6 次成功请求 ≈ ¥0.03）
const int kDirectionAiMaxFetch = 4;

/// AI 候选至少要有这么多字符的正文（短讯/摘要页不收；宁缺勿滥）
const int kDirectionAiMinContentChars = 800;

/// AI 候选来源 id（不参与目录源的每源配额；选池时单独按质量成组）
const String kDirectionAiSourceId = 'ai_web';

/// 本次 AI 选材**最多**会花多少钱（2 搜索 + 4 抓取，按成功请求 ¥0.005/次）
const double kDirectionAiMaxCostCny =
    (kDirectionAiMaxQueries + kDirectionAiMaxFetch) *
        DeepSeekSearchClient.cnyPerThousandRequests /
        1000.0;

/// 费用短文案：`¥0.03` / `¥0.025` / `¥0.005` / `¥0`（纯函数）。
String directionAiCostLabel(double cny) {
  if (cny <= 0) return '¥0';
  var s = cny.toStringAsFixed(3);
  s = s.replaceFirst(RegExp(r'0+$'), '');
  if (s.endsWith('.')) s = '${s}0';
  return '¥$s';
}

// 质量导向查询（自然语言短语，不堆关键词；官方搜索用）。真题子分类不跑 AI。
const Map<String, List<String>> _aiQueriesBySubtopic = <String, List<String>>{
  'sci_tech': <String>[
    'in-depth science and technology reporting',
    'explainers on how technology is changing society',
  ],
  'business': <String>[
    'in-depth business and economy analysis',
    'reported features on work and markets',
  ],
  'health': <String>[
    'evidence-based health and wellbeing features',
    'reported stories on sleep, mind and healthy living',
  ],
  'culture': <String>[
    'long-form culture and arts features',
    'reported essays on books, film and ideas',
  ],
  'travel': <String>[
    'immersive travel writing and destination features',
    'reported travel essays beyond tourist guides',
  ],
  'language': <String>[
    'reported features on language learning and multilingual life',
    'long-form stories about how adults learn languages',
  ],
  'textbook': <String>['practical guides to learning English grammar and vocabulary'],
  'book': <String>['reading guides and essays about classic and contemporary books'],
  'news': <String>[
    'reported long-form journalism and news features',
    'explanatory reporting on the week in science and culture',
  ],
  'paper': <String>['plain-language summaries of new research and studies'],
  'fragment': <String>['short readable essays in English for learners'],
  'other': <String>['reported features on learning, science and culture'],
  'daily': <String>['reported features on daily habits, health and everyday science'],
  'productivity': <String>['long-form features on focus, habits and learning at work'],
};

const Map<MaterialDirection, List<String>> _aiQueriesByDirection =
    <MaterialDirection, List<String>>{
  MaterialDirection.topic: <String>[
    'in-depth reported features on science, health, culture and everyday life',
    'long-form explainers on how the world works today',
  ],
  MaterialDirection.form: <String>[
    'reported features and essays in clear English for language learners',
    'long-form reading: explainers, profiles and reported stories',
  ],
  MaterialDirection.scene: <String>[
    'reported features on travel, daily life and learning habits',
    'long-form stories about how people live, learn and work',
  ],
};

const Set<String> _examSubtopicIds = <String>{'cet4', 'cet6', 'exam'};

/// 当前方向/子分类对应的 AI 全网查询（纯函数，可单测）：≤2 条质量导向查询。
///
/// - 整个方向（`selectedIds` 为空）→ 方向级查询（2 条）；
/// - 选了子分类 → 每个子分类取第 1 条轮询补齐到 2 条；
/// - **只有真题子分类**（cet4/cet6/exam）→ 空（真题保持官方真题搜索逻辑，不跑 AI）。
List<String> directionAiQueries(
  MaterialDirection direction,
  List<String> selectedIds,
) {
  final known = selectedIds
      .where((id) => MaterialTaxonomy.subtopicOf(direction, id) != null)
      .toList();
  if (known.isNotEmpty && known.every(_examSubtopicIds.contains)) {
    return const <String>[];
  }
  final ids = known.where((id) => !_examSubtopicIds.contains(id)).toList();
  final picked = <String>[];
  void add(String q) {
    if (picked.length >= kDirectionAiMaxQueries) return;
    if (!picked.contains(q)) picked.add(q);
  }

  if (ids.isEmpty) {
    for (final q in _aiQueriesByDirection[direction] ?? const <String>[]) {
      add(q);
    }
    return picked;
  }
  for (var round = 0; round < kDirectionAiMaxQueries; round++) {
    for (final id in ids) {
      final qs = _aiQueriesBySubtopic[id] ?? const <String>[];
      if (round < qs.length) add(qs[round]);
    }
  }
  return picked;
}

/// 给检索流水线的分类提示（弱相关过滤/提示词用；纯函数）。
String directionAiCategoryHint(
  MaterialDirection direction,
  List<String> selectedIds,
) {
  final def = MaterialTaxonomy.of(direction);
  final labels = <String>[];
  for (final id in selectedIds) {
    if (_examSubtopicIds.contains(id)) continue;
    final sub = MaterialTaxonomy.subtopicOf(direction, id);
    if (sub != null && !labels.contains(sub.label)) labels.add(sub.label);
  }
  if (labels.isEmpty) return def.label;
  return '${def.label} · ${labels.join('、')}';
}

/// 是否值得在手动刷新时向用户提供「AI 全网找好文章」选项（纯函数）：
/// 当前选择里至少有一个非真题子分类，或整个方向（selectedIds 为空）。
bool directionAiApplicable(
  MaterialDirection direction,
  List<String> selectedIds,
) =>
    directionAiQueries(direction, selectedIds).isNotEmpty;

/// AI 候选质量分（0~102；纯函数，可单测）：质量优先 = 正文信息量 + 相关性 +
/// 权威度 + 新鲜度 + 有封面 + 可读性（已知词覆盖），不是只看时间。
double directionAiQualityScore({
  required String content,
  double? coverage,
  int authority = -1,
  double rerankScore = 0,
  DateTime? publishedAt,
  DateTime? now,
  bool hasCover = false,
}) {
  final DateTime n = now ?? DateTime.now();
  final int chars = content.trim().length;
  final double contentScore;
  if (chars >= 4000) {
    contentScore = 40;
  } else if (chars >= 2500) {
    contentScore = 34;
  } else if (chars >= 1500) {
    contentScore = 28;
  } else if (chars >= kDirectionAiMinContentChars) {
    contentScore = 22;
  } else {
    contentScore = 8;
  }
  final double rel =
      rerankScore.isFinite ? rerankScore.clamp(0, 100).toDouble() * 0.25 : 0;
  final int authRaw = authority < 0 ? 0 : authority.clamp(0, 4);
  final double auth = authRaw * 3.0;
  double fresh;
  if (publishedAt == null) {
    fresh = 2;
  } else {
    final int hours = n.difference(publishedAt).inHours;
    if (hours <= 48) {
      fresh = 12;
    } else if (hours <= 24 * 7) {
      fresh = 8;
    } else if (hours <= 24 * 30) {
      fresh = 4;
    } else {
      fresh = 2;
    }
  }
  final double cover = hasCover ? 5 : 0;
  final double readability =
      coverage == null ? 0 : coverage.clamp(0, 1).toDouble() * 8.0;
  final double total =
      contentScore + rel + auth + fresh + cover + readability;
  return double.parse(total.toStringAsFixed(1));
}

/// 官方搜索候选 → AI 精选 [DirectionArticle]（不合格返回 null；纯函数）。
///
/// 质量/安全闸（任一不过就丢，宁缺勿滥）：
/// 1. 文章级：英文标题、文章页 URL、非栏目/促销/公告/商品；来源名洗成站点名；
/// 2. 正文 ≥ [kDirectionAiMinContentChars]；`MaterialContentReview.evaluate`
///    判为文章且不 suspicious；`ContentQuality.rejectReason` 通过；
/// 3. 质量分 ≥ [kDirectionAiMinQuality]；带 `content`（打开时不必重抓）。
DirectionArticle? aiArticleFromCandidate(
  DiscoveredCandidate c, {
  DateTime? now,
}) {
  final String title = cleanDirectionTitle(c.title);
  final String url = c.url.trim();
  if (title.isEmpty || url.isEmpty) return null;
  final String label = humanDirectionSourceLabel(c.sourceLabel, url: url);
  final String? reject = rejectDirectionCandidate(
    title: title,
    url: url,
    sourceLabel: label,
    kind: 'article',
  );
  if (reject != null) return null;
  final String content = (c.content ?? '').trim();
  if (content.length < kDirectionAiMinContentChars) return null;
  final MaterialContentFinding review =
      MaterialContentReview.evaluate(content, title: title);
  if (!review.isArticle || review.suspicious) return null;
  if (ContentQuality.rejectReason(content) != null) return null;
  final String? imageUrl = directionCoverUrl(c.imageUrl);
  final double score = directionAiQualityScore(
    content: content,
    coverage: c.analysis?.coverage,
    authority: c.authority,
    rerankScore: c.rerankScore,
    publishedAt: c.date,
    now: now,
    hasCover: imageUrl != null,
  );
  if (score < kDirectionAiMinQuality) return null;
  return DirectionArticle(
    title: title,
    url: url,
    sourceLabel: label,
    sourceId: kDirectionAiSourceId,
    kind: 'article',
    publishedAt: c.date,
    imageUrl: imageUrl,
    isExam: false,
    authority: c.authority,
    fromSearchApi: true,
    aiPicked: true,
    qualityScore: score,
    content: content,
  );
}

/// 一批官方搜索候选 → 合格 AI 候选（质量分高→新；最多留 8 条供选池再挑 4）。
/// 注：`rerankScore`/`authority`/`date` 由官方搜索结果给出；测试用 fake 候选。
List<DirectionArticle> aiArticlesFromResearch(
  Iterable<DiscoveredCandidate> items, {
  DateTime? now,
  int maxCandidates = kDirectionAiMaxPicked * 2,
}) {
  final out = <DirectionArticle>[];
  for (final c in items) {
    final a = aiArticleFromCandidate(c, now: now);
    if (a != null) out.add(a);
  }
  out.sort((a, b) {
    final int byQuality = b.qualityScore.compareTo(a.qualityScore);
    if (byQuality != 0) return byQuality;
    final DateTime? pa = a.publishedAt;
    final DateTime? pb = b.publishedAt;
    if (pa == null && pb == null) return 0;
    if (pa == null) return 1;
    if (pb == null) return -1;
    return pb.compareTo(pa);
  });
  return out.length > maxCandidates ? out.sublist(0, maxCandidates) : out;
}

/// **生产默认** AI 全网选材：2 条质量查询 → 官方搜索 + 抓正文（最多 4 篇）→
/// 质量闸/评分 → 返回候选 + 成功请求数/费用。
///
/// 只在界面确认后调用；无 Key 时直接返回失败说明（不发任何请求）。
/// 测试不调它（注入 fake `DirectionAiRunner`）；本机无 Key 也未真发计费调用。
Future<DirectionAiOutcome> researchDirectionWithAi({
  required MaterialDirection direction,
  required List<String> selectedIds,
  DeepSeekSearchClient? client,
  InputPreferences? prefs,
  LearnerModel? model,
  List<Vocabulary> vocab = const <Vocabulary>[],
  int maxFetch = kDirectionAiMaxFetch,
  DateTime? now,
}) async {
  final List<String> queries = directionAiQueries(direction, selectedIds);
  if (queries.isEmpty) return const DirectionAiOutcome();
  final DeepSeekSearchClient searchClient = client ?? DeepSeekSearchClient();
  if (!searchClient.available) {
    return const DirectionAiOutcome(
      notes: <String>['AI 选材没成功，已用公开源结果'],
    );
  }
  final String hint = directionAiCategoryHint(direction, selectedIds);
  try {
    final MaterialDiscovery discovery =
        MaterialDiscovery(searchClient: searchClient);
    final DiscoveryRun run = await discovery.discover(
      queries: queries,
      prefs: prefs ?? InputPreferences(band: DifficultyBand.any),
      model: model ?? LearnerModelStore.load(),
      vocab: vocab,
      maxFetch: maxFetch.clamp(1, kDirectionAiMaxFetch),
      usePublicSources: false,
      useSearchApi: true,
      enableRefine: false,
      userQuery: hint,
      promptHintOverride: hint,
      categoryHint: hint,
    );
    final List<DirectionArticle> articles =
        aiArticlesFromResearch(run.items, now: now);
    final notes = <String>[];
    if (!run.searchApiAvailable) {
      notes.add('AI 选材没成功，已用公开源结果');
    } else if (articles.isEmpty) {
      notes.add('AI 没找到符合质量要求的新文章');
    }
    return DirectionAiOutcome(
      articles: articles,
      rawCount: run.items.length + run.droppedCount,
      requests: run.searchApiRequests,
      costCny: run.estimatedCostCny,
      notes: List<String>.unmodifiable(notes),
    );
  } catch (e) {
    debugPrint('ReadFlow AI 全网选材异常: $e');
    return const DirectionAiOutcome(
      notes: <String>['AI 选材没成功，已用公开源结果'],
    );
  }
}
