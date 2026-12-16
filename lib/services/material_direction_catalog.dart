/// 「按方向找」的**公开源目录与方向→源映射**（v2.40，纯常量 + 纯函数）。
///
/// 定位（用户 2026-12-16 原话「按题材和按材料出来的文字全一塌糊涂」）：
/// **按方向找 = 沿着方向读公开源的新文章**，不是关键词网页搜索。所以：
/// - 按题材（topic）/ 按形式（form）/ 按场景（scene）不再把泛英文词交给官方搜索
///   （那会命中 Nature News & Comment 这类栏目页），而是一律改为**精选公开源聚合**；
/// - 「按需求」方向（MaterialDirection.need）仍走原搜索链路（保留成本/快照语义）。
///
/// 源清单**以本机实测可达为准**（2026-12-16 14:30 复测，`curl --compressed`）：
/// - 可达：NPR 主题 feed（1001/1004/1006/1007/1008/1013/1014/1017/1018/1019）、
///   ScienceDaily（top/health/mind/earth/computers）、Phys.org（tech/earth/space/bio，
///   其中 tech 条目落在 techxplore.com）、Smithsonian（5 个频道）、Ars Technica、
///   The Verge（Atom）、WIRED、Fast Company、arXiv API（cat:cs.CL/cs.AI）、
///   Project Gutenberg 站内检索（`/ebooks/search`）；
/// - **不可达/不稳，已剔除**：NASA `www.nasa.gov/feed/` 连续 429；NPR Life Kit
///   `510338/podcast.xml` 0.5MB+ 且 12s 内收不完、`510338/rss.xml` 只有频道头没有
///   条目；The Verge 首次探测超时（复测可用，保留并容错）；Fast Company 首次超时
///   （复测 3.6s 可用，保留并容错）。TODO（等实测可达再收）：Guardian / BBC /
///   VOA / TED / Google News / HBR / CBC / Atlantic / New Yorker 均不可直连。
library;

import 'material_taxonomy.dart';

/// 一条「按方向找」的公开源（feed / arXiv API / Gutenberg 检索）。
class DirectionSource {
  /// 稳定 id（素材/测试/日志用；别随意改）
  final String id;

  /// 展示给用户的**来源名**（人话：`NPR` / `ScienceDaily` / `Phys.org` /
  /// `Smithsonian` / `Ars Technica` / `The Verge` / `WIRED` / `Fast Company` /
  /// `arXiv` / `Project Gutenberg`）——卡片元信息只显示这个。
  final String label;

  /// 抓取方式：`feed`（RSS/Atom GET）、`arxiv`（arXiv API）、`gutenberg`（站内检索）
  final String fetcher;

  /// feed 的完整 URL（fetcher=feed/arxiv 时用；arxiv 用 API 基址）
  final String feedUrl;

  /// arxiv 的 `search_query`（如 `cat:cs.CL`）/ gutenberg 的检索词
  final String query;

  /// gutenberg 是否走"最受欢迎书单"（`allowPopular`）
  final bool popular;

  /// 条目类型（卡片左侧类型图标用；也是入库 kind）
  final String kind;

  /// 单源超时秒数：普通 feed 7s；arXiv API 较慢（实测 2~8s）给 12s。
  final int timeoutSeconds;

  const DirectionSource({
    required this.id,
    required this.label,
    required this.kind,
    this.fetcher = 'feed',
    this.feedUrl = '',
    this.query = '',
    this.popular = false,
    this.timeoutSeconds = 7,
  });
}

/// 真题搜索在候选里的"伪来源 id"（选中真题/应试子分类时才发起）。
const String kDirectionExamSourceId = 'exam_search';

/// 全部方向用公开源（顺序 = 展示/保底优先级；以实测可达为准，见文件头）。
const List<DirectionSource> kDirectionSources = <DirectionSource>[
  // ── NPR 主题 feed（feeds.npr.org/<id>/rss.xml；实测 200、13~16KB）──
  DirectionSource(
    id: 'npr_news',
    label: 'NPR',
    kind: 'news',
    feedUrl: 'https://feeds.npr.org/1001/rss.xml',
  ),
  DirectionSource(
    id: 'npr_world',
    label: 'NPR',
    kind: 'news',
    feedUrl: 'https://feeds.npr.org/1004/rss.xml',
  ),
  DirectionSource(
    id: 'npr_business',
    label: 'NPR',
    kind: 'news',
    feedUrl: 'https://feeds.npr.org/1006/rss.xml',
  ),
  DirectionSource(
    id: 'npr_science',
    label: 'NPR',
    kind: 'news',
    feedUrl: 'https://feeds.npr.org/1007/rss.xml',
  ),
  DirectionSource(
    id: 'npr_culture',
    label: 'NPR',
    kind: 'news',
    feedUrl: 'https://feeds.npr.org/1008/rss.xml',
  ),
  DirectionSource(
    id: 'npr_education',
    label: 'NPR',
    kind: 'news',
    feedUrl: 'https://feeds.npr.org/1013/rss.xml',
  ),
  DirectionSource(
    id: 'npr_politics',
    label: 'NPR',
    kind: 'news',
    feedUrl: 'https://feeds.npr.org/1014/rss.xml',
  ),
  DirectionSource(
    id: 'npr_economy',
    label: 'NPR',
    kind: 'news',
    feedUrl: 'https://feeds.npr.org/1017/rss.xml',
  ),
  DirectionSource(
    id: 'npr_finance',
    label: 'NPR',
    kind: 'news',
    feedUrl: 'https://feeds.npr.org/1018/rss.xml',
  ),
  DirectionSource(
    id: 'npr_tech',
    label: 'NPR',
    kind: 'news',
    feedUrl: 'https://feeds.npr.org/1019/rss.xml',
  ),
  // ── ScienceDaily（实测 200、~44KB）──
  DirectionSource(
    id: 'sd_top',
    label: 'ScienceDaily',
    kind: 'news',
    feedUrl: 'https://www.sciencedaily.com/rss/top/science.xml',
  ),
  DirectionSource(
    id: 'sd_health',
    label: 'ScienceDaily',
    kind: 'news',
    feedUrl: 'https://www.sciencedaily.com/rss/health_medicine.xml',
  ),
  DirectionSource(
    id: 'sd_mind',
    label: 'ScienceDaily',
    kind: 'news',
    feedUrl: 'https://www.sciencedaily.com/rss/mind_brain.xml',
  ),
  DirectionSource(
    id: 'sd_earth',
    label: 'ScienceDaily',
    kind: 'news',
    feedUrl: 'https://www.sciencedaily.com/rss/earth_climate.xml',
  ),
  DirectionSource(
    id: 'sd_computers',
    label: 'ScienceDaily',
    kind: 'news',
    feedUrl: 'https://www.sciencedaily.com/rss/computers_math.xml',
  ),
  // ── Phys.org（tech 条目落在 techxplore.com；实测 200、~32KB）──
  DirectionSource(
    id: 'phys_tech',
    label: 'TechXplore',
    kind: 'news',
    feedUrl: 'https://phys.org/rss-feed/technology-news/',
  ),
  DirectionSource(
    id: 'phys_earth',
    label: 'Phys.org',
    kind: 'news',
    feedUrl: 'https://phys.org/rss-feed/earth-news/',
  ),
  DirectionSource(
    id: 'phys_space',
    label: 'Phys.org',
    kind: 'news',
    feedUrl: 'https://phys.org/rss-feed/space-news/',
  ),
  DirectionSource(
    id: 'phys_bio',
    label: 'Phys.org',
    kind: 'news',
    feedUrl: 'https://phys.org/rss-feed/biology-news/',
  ),
  // ── Smithsonian（实测 200、5~22KB）──
  DirectionSource(
    id: 'smith_science',
    label: 'Smithsonian',
    kind: 'article',
    feedUrl: 'https://www.smithsonianmag.com/rss/science-nature/',
  ),
  DirectionSource(
    id: 'smith_arts',
    label: 'Smithsonian',
    kind: 'article',
    feedUrl: 'https://www.smithsonianmag.com/rss/arts-culture/',
  ),
  DirectionSource(
    id: 'smith_travel',
    label: 'Smithsonian',
    kind: 'article',
    feedUrl: 'https://www.smithsonianmag.com/rss/travel/',
  ),
  DirectionSource(
    id: 'smith_history',
    label: 'Smithsonian',
    kind: 'article',
    feedUrl: 'https://www.smithsonianmag.com/rss/history/',
  ),
  DirectionSource(
    id: 'smith_innovation',
    label: 'Smithsonian',
    kind: 'article',
    feedUrl: 'https://www.smithsonianmag.com/rss/innovation/',
  ),
  // ── 其它实测可达英文媒体（Ars 74KB / Verge Atom 38KB / WIRED 42KB / FastCo 180KB）──
  DirectionSource(
    id: 'ars',
    label: 'Ars Technica',
    kind: 'news',
    feedUrl: 'https://feeds.arstechnica.com/arstechnica/index',
  ),
  DirectionSource(
    id: 'verge',
    label: 'The Verge',
    kind: 'news',
    feedUrl: 'https://www.theverge.com/rss/index.xml',
  ),
  DirectionSource(
    id: 'wired',
    label: 'WIRED',
    kind: 'news',
    feedUrl: 'https://www.wired.com/feed/rss',
  ),
  DirectionSource(
    id: 'fastco',
    label: 'Fast Company',
    kind: 'news',
    feedUrl: 'https://www.fastcompany.com/rss',
  ),
  // ── arXiv（API；实测可达但偏慢 → 单独 12s 超时）──
  DirectionSource(
    id: 'arxiv_cl',
    label: 'arXiv',
    kind: 'paper',
    fetcher: 'arxiv',
    feedUrl: 'https://export.arxiv.org/api/query',
    query: 'cat:cs.CL',
    timeoutSeconds: 12,
  ),
  DirectionSource(
    id: 'arxiv_ai',
    label: 'arXiv',
    kind: 'paper',
    fetcher: 'arxiv',
    feedUrl: 'https://export.arxiv.org/api/query',
    query: 'cat:cs.AI',
    timeoutSeconds: 12,
  ),
  // ── Project Gutenberg（站内检索；实测 200、~20KB；无发布时间 → 排最后）──
  DirectionSource(
    id: 'gutenberg_popular',
    label: 'Project Gutenberg',
    kind: 'book',
    fetcher: 'gutenberg',
    popular: true,
  ),
  DirectionSource(
    id: 'gutenberg_textbook',
    label: 'Project Gutenberg',
    kind: 'book',
    fetcher: 'gutenberg',
    query: 'english grammar',
  ),
  DirectionSource(
    id: 'gutenberg_language',
    label: 'Project Gutenberg',
    kind: 'book',
    fetcher: 'gutenberg',
    query: 'english language',
  ),
  DirectionSource(
    id: 'gutenberg_travel',
    label: 'Project Gutenberg',
    kind: 'book',
    fetcher: 'gutenberg',
    query: 'travel',
  ),
];

/// 按 id 找源（找不到返回 null，不抛）。
DirectionSource? directionSourceOf(String id) {
  for (final DirectionSource s in kDirectionSources) {
    if (s.id == id) return s;
  }
  return null;
}

/// 一个子分类的抓取计划：feed 源清单 或 真题搜索。
class DirectionSubtopicPlan {
  final List<String> sourceIds;
  final bool examSearch;
  const DirectionSubtopicPlan({
    this.sourceIds = const <String>[],
    this.examSearch = false,
  });
}

/// 外刊/碎片/其他 可用的文章 feed（已按"来源多样"排好合并顺序）。
const List<String> _articleFeeds = <String>[
  'npr_news',
  'npr_world',
  'npr_business',
  'npr_science',
  'npr_culture',
  'npr_education',
  'npr_tech',
  'sd_top',
  'sd_health',
  'sd_mind',
  'sd_earth',
  'sd_computers',
  'phys_tech',
  'phys_earth',
  'phys_space',
  'smith_science',
  'smith_arts',
  'smith_travel',
  'smith_history',
  'smith_innovation',
  'ars',
  'verge',
  'wired',
  'fastco',
];

/// 方向:子分类 → 抓取计划（v2.40 映射；可微调，但每类 ≥2 源/≥6 篇）。
const Map<String, DirectionSubtopicPlan> kDirectionPlans =
    <String, DirectionSubtopicPlan>{
  // ── 按题材 ──
  'topic:sci_tech': DirectionSubtopicPlan(sourceIds: <String>[
    'npr_science', 'npr_tech', 'sd_top', 'sd_computers', 'sd_earth',
    'phys_tech', 'phys_space', 'phys_earth', 'ars', 'verge', 'wired',
  ]),
  'topic:business': DirectionSubtopicPlan(sourceIds: <String>[
    'npr_business', 'npr_politics', 'npr_economy', 'npr_news', 'fastco',
  ]),
  'topic:health': DirectionSubtopicPlan(sourceIds: <String>[
    'sd_health', 'sd_mind', 'npr_finance', 'npr_news', 'smith_science',
  ]),
  'topic:culture': DirectionSubtopicPlan(sourceIds: <String>[
    'npr_culture', 'smith_arts', 'smith_history',
  ]),
  'topic:travel': DirectionSubtopicPlan(sourceIds: <String>[
    'smith_travel', 'gutenberg_travel',
  ]),
  'topic:language': DirectionSubtopicPlan(sourceIds: <String>[
    'npr_education', 'gutenberg_language',
  ]),
  // ── 按形式（用户口中的「按材料」）──
  'form:textbook': DirectionSubtopicPlan(sourceIds: <String>[
    'gutenberg_textbook', 'gutenberg_language',
  ]),
  'form:book': DirectionSubtopicPlan(sourceIds: <String>[
    'gutenberg_popular', 'gutenberg_language', 'gutenberg_travel',
  ]),
  'form:news': DirectionSubtopicPlan(sourceIds: _articleFeeds),
  'form:paper': DirectionSubtopicPlan(sourceIds: <String>[
    'arxiv_cl', 'arxiv_ai',
  ]),
  'form:cet4': DirectionSubtopicPlan(examSearch: true),
  'form:cet6': DirectionSubtopicPlan(examSearch: true),
  'form:exam': DirectionSubtopicPlan(examSearch: true),
  'form:fragment': DirectionSubtopicPlan(sourceIds: <String>[
    'npr_news', 'npr_culture', 'npr_science', 'npr_education', 'smith_arts',
    'smith_innovation', 'smith_travel', 'ars', 'verge', 'wired', 'fastco',
  ]),
  'form:other': DirectionSubtopicPlan(sourceIds: <String>[
    'npr_news', 'npr_culture', 'npr_finance', 'smith_innovation',
    'smith_travel', 'fastco', 'wired', 'gutenberg_language',
  ]),
  // ── 按场景 ──
  'scene:exam': DirectionSubtopicPlan(examSearch: true),
  'scene:travel': DirectionSubtopicPlan(sourceIds: <String>[
    'smith_travel', 'gutenberg_travel',
  ]),
  'scene:daily': DirectionSubtopicPlan(sourceIds: <String>[
    'npr_finance', 'npr_education', 'sd_mind', 'sd_health',
  ]),
  'scene:productivity': DirectionSubtopicPlan(sourceIds: <String>[
    'npr_business', 'npr_economy', 'npr_tech', 'fastco', 'wired',
  ]),
};

/// 真题搜索词（只有选中 四级/六级/全部真题/应试 子分类才发起，避免整方向自动花钱）。
const Map<String, List<String>> _examQueries = <String, List<String>>{
  'form:cet4': <String>['CET-4 真题阅读', 'CET-4 past paper reading', '大学英语四级真题'],
  'form:cet6': <String>['CET-6 真题阅读', 'CET-6 past paper reading', '大学英语六级真题'],
  'form:exam': <String>['CET-4 真题', 'CET-6 真题', '四六级真题阅读'],
  'scene:exam': <String>['CET-4 真题', 'CET-6 真题', '四六级真题阅读'],
};

/// 解析出一次「按方向找」的抓取选择（纯函数，可单测）。
class DirectionSelection {
  /// 参与保底配额的子分类 id（feed 子分类；选中真题子分类时也含它）
  final List<String> subtopics;

  /// 要并行拉的 feed/arxiv/gutenberg 源（去重、按映射顺序）
  final List<DirectionSource> feedSources;

  /// 子分类 id → 它对应的源 id 清单（feed 源 + 真题的 [kDirectionExamSourceId]）
  final Map<String, List<String>> subtopicSources;

  /// 需要走官方搜索的真题子分类（只有显式选中才发起；「整个方向」不自动花钱）
  final List<String> examSubtopics;

  /// 真题检索词（去重）
  final List<String> examQueries;

  const DirectionSelection({
    required this.subtopics,
    required this.feedSources,
    required this.subtopicSources,
    required this.examSubtopics,
    required this.examQueries,
  });

  bool get hasExam => examSubtopics.isNotEmpty;

  /// 是否只靠真题搜索（没有 feed 源）。
  bool get examOnly => feedSources.isEmpty && hasExam;
}

/// 方向 + 已选子分类（空 = 整个方向）→ 抓取选择。
///
/// 口径：
/// - 「整个方向」= 该方向全部**feed 子分类**的源并集；真题子分类**不自动**发起
///   官方搜索（要真题请显式点「四级/六级/全部真题」或「应试」——避免进整方向就花钱）；
/// - 选了一个/多个子分类：按所选子分类合并；含真题子分类才发起真题搜索；
/// - 真题搜索词去重合并（form cet4/cet6/exam 用各自词；scene exam 用真题词）。
DirectionSelection resolveDirectionSelection({
  required MaterialDirection direction,
  List<String> selectedIds = const <String>[],
}) {
  final MaterialDirectionDef def = MaterialTaxonomy.of(direction);
  final bool whole = selectedIds.isEmpty;
  final List<String> wanted = whole
      ? def.subtopics.map((MaterialSubtopic s) => s.id).toList()
      : selectedIds
          .where((String id) => MaterialTaxonomy.subtopicOf(direction, id) != null)
          .toList();

  final subtopics = <String>[];
  final feedSourceIds = <String>[];
  final subtopicSources = <String, List<String>>{};
  final examSubtopics = <String>[];
  final examQueries = <String>[];

  for (final String sub in wanted) {
    final DirectionSubtopicPlan plan =
        kDirectionPlans['${direction.name}:$sub'] ??
            const DirectionSubtopicPlan();
    if (plan.examSearch) {
      // 整个方向不自动发起付费搜索；只有显式选中真题子分类才查
      if (whole) continue;
      examSubtopics.add(sub);
      subtopicSources[sub] = <String>[kDirectionExamSourceId];
      subtopics.add(sub);
      for (final String q in _examQueries['${direction.name}:$sub'] ??
          const <String>[]) {
        if (!examQueries.contains(q)) examQueries.add(q);
      }
      continue;
    }
    if (plan.sourceIds.isEmpty) continue;
    subtopics.add(sub);
    subtopicSources[sub] = List<String>.unmodifiable(plan.sourceIds);
    for (final String sid in plan.sourceIds) {
      if (!feedSourceIds.contains(sid)) feedSourceIds.add(sid);
    }
  }

  final feedSources = <DirectionSource>[
    for (final String sid in feedSourceIds)
      if (directionSourceOf(sid) != null) directionSourceOf(sid)!,
  ];
  return DirectionSelection(
    subtopics: List<String>.unmodifiable(subtopics),
    feedSources: List<DirectionSource>.unmodifiable(feedSources),
    subtopicSources: Map<String, List<String>>.unmodifiable(subtopicSources),
    examSubtopics: List<String>.unmodifiable(examSubtopics),
    examQueries: List<String>.unmodifiable(examQueries),
  );
}

/// 该选择涉及的**来源名**（人话，去重，按映射顺序）：用于页头说明
/// 「来自 NPR、ScienceDaily、Phys.org 等公开源的最新文章 · 按发布时间排序」。
List<String> directionSourceLabels(DirectionSelection selection) {
  final out = <String>[];
  for (final DirectionSource s in selection.feedSources) {
    if (!out.contains(s.label)) out.add(s.label);
  }
  if (selection.hasExam && !out.contains('真题')) out.add('真题');
  return List<String>.unmodifiable(out);
}

/// 页头一句说明（纯函数，可单测）：**页头副标题只有一行 12 号**，所以只写
/// 「来自 N 个公开源的新文章 · 按发布时间排序」（具体来源名见
/// [directionSourceLine]，放在范围胶囊下方一行；不在页头硬塞截断的名单）。
String directionSourceIntro(DirectionSelection selection) {
  final labels = directionSourceLabels(selection);
  if (labels.isEmpty) return '按发布时间排序 · 来自公开源的最新文章';
  if (selection.examOnly) return '只收真题文章页 · 按发布时间排序';
  // 短版：页头副标题只有一行（12 号），名单放到范围胶囊下方的
  // [directionSourceLine] 里，避免出现 `…Te…` 这种半截截断。
  // 数字只出现一次（这里）；下面来源行只列 3 个名字 + 等，不重复「N 个」。
  return '来自 ${labels.length} 个公开源 · 按发布时间排序';
}

/// 范围胶囊下方的一行「来源与标准」（纯函数，可单测）：
/// `公开源：NPR、ScienceDaily、TechXplore 等`（排序口径与数量在页头副标题，
/// 这里只补来源名；一行 12 号放得下，不重复数字也不折行）。
String directionSourceLine(DirectionSelection selection) {
  final labels = directionSourceLabels(selection);
  if (labels.isEmpty) return '按发布时间排序 · 来自公开源的最新文章';
  if (selection.examOnly) {
    // 页头已说「只收真题文章页」；这里只补标准（不重复同一句）
    return '真题候选来自官方搜索，非真题/栏目页直接丢弃';
  }
  final shown = labels.take(3).toList();
  final tail = labels.length > shown.length ? ' 等' : '';
  return '公开源：${shown.join('、')}$tail';
}

/// 整个方向 / 多选时每子分类保底几条（防止单一子分类/单一源刷屏）。
const int kDirectionSubtopicReserve = 2;

/// 一次「按方向找」最多展示多少篇（池上限；`换一批`/分页在池内翻）。
const int kDirectionMaxItems = 24;

/// 每源最多从 feed 取多少条原始条目（先多取再质量过滤/去重；WIRED 前 15 条是优惠码）。
const int kDirectionRawPerSource = 30;
