import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/v4_theme.dart';
import '../../providers/vocab_provider.dart';
import '../../services/content_quality.dart';
import '../../services/database.dart';
import '../../services/deepseek_search.dart';
import '../../services/external_link.dart';
import '../../services/input_prefs.dart';
import '../../services/learner_model_store.dart';
import '../../services/material_channel.dart';
import '../../services/material_cover_backfill.dart'
    show usableMaterialCoverUrl;
import '../../services/material_direction_ai.dart';
import '../../services/material_direction_covers.dart';
import '../../services/material_direction_pool.dart';
import '../../services/material_direction_quality.dart'
    show hasCjk, rejectDirectionSnapshotItem;
import '../../services/material_direction_text.dart'
    show stripLeadingBoilerplate;
import '../../services/material_discovery.dart';
import '../../services/material_hide_ledger.dart';
import '../../services/material_library.dart';
import '../../services/material_need.dart';
import '../../services/material_source.dart';
import '../../services/material_taxonomy.dart';
import '../../services/material_title_translation.dart';
import '../../services/original_search.dart';
import '../../widgets/app_ui.dart';
import '../../widgets/confirm_destructive.dart';
import '../../widgets/material_result_list.dart';
import '../../widgets/rf/rf.dart';
import '../../widgets/search_timeline.dart';
import 'material_browse_screen.dart';
import 'material_reader_screen.dart';
import 'widgets/material_channel_cards.dart';
import 'widgets/material_channel_chrome.dart';
import 'widgets/material_direction_card.dart';

/// ═══════════════════════════════════════════════════════════════════════
/// **材料中心 · 频道页**（v2.40：按方向找 = 公开源聚合；按需求 = 原搜索链路）
/// ═══════════════════════════════════════════════════════════════════════
///
/// 两类模式共用本页（`MaterialDirection.need` vs `topic/form/scene`）：
/// - **按方向找**（topic / form / scene）：**沿着方向读公开源的新文章**，
///   不是关键词网页搜索。`MaterialDirectionPool` 并行拉实测可达的 RSS/Atom/
///   arXiv/Gutenberg（目录见 `material_direction_catalog.dart`），只收**文章级**
///   条目（`material_direction_quality.dart`），按发布时间新→旧 + 来源均衡 +
///   每子分类保底；卡片 = 中文译名主标题 + 英文原题副题 + 来源名 + 发布时间
///   （`MaterialDirectionArticleCard`）；异步补译名（`MaterialTitleTranslation`，
///   Hive 缓存 30 天）；打开时清理正文开头导航/元信息/重复标题残留
///   （`material_direction_text.dart`）。快照/TTL 12h/下拉刷新/换一批/分页/隐藏/
///   恢复/我的全部保留；「换一批」= 池内下一批（不联网、不花钱），「刷新」=
///   重新拉 feed（免费、无付费确认）。真题子分类（四级/六级/全部真题/应试）仍
///   走官方搜索，但只接受真题文章页；「整个方向」不自动发起付费搜索。
/// - **按需求**（need）：保持 v2.39 的原搜索链路（`MaterialDiscovery` 官方
///   搜索 + 公开源检索、成本/付费确认、`MaterialResultCard`、自动更新等），
///   不回归。
///
/// 共用：`RfBackdrop` 琉璃底 + 滚动页头/迷你玻璃条（L1）+ 玻璃分段 Tab +
/// 子分类胶囊（`material_channel_chrome.dart`）+「我的」Tab（`MaterialChannelMineCard`）。
///
/// 依赖边界（契约由 Lead 固定，本页只调用）：
/// - `MaterialChannel` / `ChannelRunSnapshot` / `MaterialChannelStore` /
///   `materialChannelSnapshotTtl` / `channelSnapshotIsStale` 来自
///   `services/material_channel.dart`；
/// - `MaterialDiscovery.discover(excludeUrls:/extraQueries:)`、
///   `planNextQueries()`、`looksLikePdfUrl()` 来自 `services/material_discovery.dart`。
class MaterialChannelScreen extends StatefulWidget {
  /// 频道属于哪个大方向（按需求 / 按题材 / 按形式 / 按场景）
  final MaterialDirection direction;

  /// 从材料中心点进来时预选的子分类 id（为空 = 整个方向）
  final String? initialSubtopic;

  /// **仅渲染 / 质检测试用**：注入"实跑一轮后"的发现结果（快照 map）。
  ///
  /// 生产永不传。用于让质量过滤汇总（`_notes`）等"只有真实运行才有"的状态
  /// 在渲染图里可见，不靠联网碰运气。
  final List<Map<String, Object?>> debugItems;

  /// **仅渲染 / 质检测试用**：配合 [debugItems] 显示的说明行（同上，生产不传）。
  final List<String> debugNotes;

  /// **仅测试用**：按需求方向的"替换一批"检索实现 + 真题搜索的替身：
  /// 入参是本次要排除的 URL 集合（含隐藏账本的归一键），返回这一批候选。
  /// 生产不传 → 走真实 [MaterialDiscovery.discover]。
  ///
  /// 为什么要这个口子：TTL 自动更新 / 下拉真刷新 / 换一批 / 真题搜索都必须
  /// 在**不联网**的条件下可复现；真实检索依赖公开源/官方搜索，测试只能碰运气。
  final Future<List<DiscoveredCandidate>> Function(Set<String> excludeUrls)?
      debugSwapDiscover;

  /// **仅测试用**：按方向找的公开源聚合池（注入假 feed / 假真题搜索，不联网）。
  final MaterialDirectionPool? debugDirectionPool;

  /// **仅测试用**：标题译名服务（注入假 translator，不调模型）。
  final MaterialTitleTranslation? debugTitleTranslation;

  /// **仅测试用**：打开「开始读/保存到我的」时的正文抓取（不联网）；
  /// 生产不传 → `fetchAnyUrl` / 官方 Fetch / Gutenberg/arXiv 抓取 + 正文清理。
  final Future<String?> Function(String url, String title)? debugFetchContent;

  /// **仅测试用**：打开阅读器时的页面替身（避免测试里起真实阅读器重异步页）。
  final Widget Function(int materialId)? debugReaderBuilder;

  /// **仅测试/真实渲染用**：方向条目无 feed 图时的封面补抓替身（不联网）；
  /// 生产不传 → `defaultMaterialCoverFetcher`（og:image/正文首图）。
  final DirectionCoverFetcher? debugCoverFetcher;

  /// **仅测试/真实渲染用**：给方向卡注入本地封面图片源（生产永远 null；
  /// 卡片有可用 `imageUrl` 时走 `Image.network`，测试/渲染走 `MemoryImage`）。
  final ImageProvider? Function(String url)? debugCoverImageProvider;

  /// **仅测试用**：跳过后台封面补抓（只测列表/翻译/隐藏/收藏等与封面无关的
  /// 行为时用，避免测试里产生无意义的补抓写盘；封面测试会显式传
  /// [debugCoverFetcher] 并保持此值为 false）。
  final bool debugSkipCoverBackfill;

  /// **仅测试用**：AI 全网选材替身（不调官方搜索/不产生费用）。非 null 即视为
  /// "已配 DeepSeek 官方 Key"，手动刷新会弹「AI 全网找好文章 / 只用公开源」选择；
  /// 生产不传 → `researchDirectionWithAi`，且只有 `DeepSeekSearchClient().available`
  /// 为真才提供该选项（无 Key 不弹、直接免费刷新）。
  final DirectionAiRunner? debugAiResearcher;

  const MaterialChannelScreen({
    super.key,
    required this.direction,
    this.initialSubtopic,
    this.debugItems = const <Map<String, Object?>>[],
    this.debugNotes = const <String>[],
    this.debugSwapDiscover,
    this.debugDirectionPool,
    this.debugTitleTranslation,
    this.debugFetchContent,
    this.debugReaderBuilder,
    this.debugCoverFetcher,
    this.debugCoverImageProvider,
    this.debugSkipCoverBackfill = false,
    this.debugAiResearcher,
  });

  @override
  State<MaterialChannelScreen> createState() => _MaterialChannelScreenState();
}

/// 结果类型推断：官方搜索返回的 kind 恒为 article，但「教材 / 应试真题」必须靠
/// 标题/URL 才能真的分出来（质检 P1-3：否则两个分组永远空、教材与书籍内容一样）。
/// 只做保守推断：已有明确 kind（book/paper/news…）不覆盖。
String inferChannelKind(
  String title,
  String url, {
  String fallback = 'article',
}) =>
    inferMaterialKind(title, url, fallback: fallback);

/// 真题的展示标签：把「四级真题 / 六级真题」并进来源胶囊（判不出就不加假标签）。
String _examTaggedSourceLabel(String sourceLabel, String title, String url) {
  final tag = MaterialTaxonomy.examLevelTag(title, url: url);
  if (tag.isEmpty) return sourceLabel;
  return sourceLabel.trim().isEmpty ? tag : '$tag · ${sourceLabel.trim()}';
}

/// 每页条数（10 条 ≈ 手机一屏半）。
const int materialChannelPageSize = materialResultPageSize;

/// 总页数（纯函数，可单测）。0 条也算 1 页 —— 页码控件永远显示"第 1 / 1 页"。
int materialChannelPageCount(int total, {int pageSize = materialChannelPageSize}) =>
    materialResultPageCount(total, pageSize: pageSize);

/// 把页码夹进合法范围（纯函数，可单测）。
int materialChannelPageClamp(
  int page,
  int total, {
  int pageSize = materialChannelPageSize,
}) =>
    materialResultPageClamp(page, total, pageSize: pageSize);

/// 某页对应的条目区间 `[start, end)`（纯函数，可单测）。
({int start, int end}) materialChannelPageRange(
  int page,
  int total, {
  int pageSize = materialChannelPageSize,
}) =>
    materialResultPageRange(page, total, pageSize: pageSize);

/// 「我的」一次从材料库读多少条（排序 = 最近更新）。
///
/// `MaterialLibrary.shelf()` 没有分页接口（本轮不改 DB 层），所以 300 是上限；
/// 达到上限时界面必须**明说"只显示最近更新的 300 篇"**，不能让第 301 篇
/// 之后保存的材料静默消失（QA N2）。
const int materialChannelMineShelfLimit = 300;

/// 一次"替换一批"的语义来源（用于区分状态文案与禁用态）。
enum _RunKind {
  /// 换一批：排除当前 + 本次会话已见，给"新的一批"
  swap,

  /// 刷新（下拉 / 顶部按钮）：重找同一频道，替换且不排除当前（可刷新到同几条）
  refresh,

  /// 快照过期的后台自动更新：无弹窗、不滚动、不抢注意力
  auto,

  /// 继续找更多：追加（append），不替换
  more,
}

/// 快照过期后的自动更新阶段（只驱动状态行文案，不参与数据判断）。
enum _AutoPhase { none, updating, updated, failed }

class _ChannelItem {
  final String title;

  /// 中文译名（v2.40「按方向找」：异步补，卡片 = 中文主标题 + 英文副题；
  /// 按需求/搜索链路保持 ''）。快照会带上，重进频道不丢主标题。
  String titleCn;

  final String url;
  final String sourceLabel;
  final String kind;
  final String snippet;

  /// 真实封面图（发现流水线给的 og:image / markdown 首图）。
  String? imageUrl;

  /// 方向条目按 Gutenberg/arXiv 专属抓取器抓到的 `MaterialDoc`（入库走
  /// `MaterialLibrary.ingestDoc`，保留分块与官方书封；不持久化）。
  MaterialDoc? sourceDoc;

  final int authority;
  final DateTime? date;
  final bool fromSearchApi;

  /// 原始顺序（组内排序的同分兜底，保证稳定）
  final int seq;

  /// 正文（快照还原时为 null；用户点开始读/保存时补抓）
  String? content;

  /// 本地难度分析（只有本次**新抓**的候选才有 —— 快照不存 analysis）
  MaterialAnalysis? analysis;

  /// 已经确认抓不到正文（本轮流水线里被抓取失败，或补抓失败）
  bool contentUnavailable;

  /// 抓不到正文的**具体原因**（[ContentQuality.rejectReason] 给用户看的文案）。
  String? contentUnavailableReason;

  /// 已入库的材料 id（本次会话内点过开始读/保存）
  int? materialId;

  /// 已保存到本频道「我的」
  bool saved = false;

  _ChannelItem({
    required this.title,
    this.titleCn = '',
    required this.url,
    required this.sourceLabel,
    required this.kind,
    required this.snippet,
    required this.seq,
    this.imageUrl,
    this.authority = -1,
    this.date,
    this.fromSearchApi = false,
    this.content,
    this.analysis,
    this.contentUnavailable = false,
  });

  /// 从「按方向找」的公开源条目转换（v2.40）。
  factory _ChannelItem.fromDirectionArticle(
    DirectionArticle a, {
    required int seq,
  }) =>
      _ChannelItem(
        title: a.title,
        titleCn: a.titleCn,
        url: a.url.trim(),
        sourceLabel: a.sourceLabel,
        kind: a.kind,
        snippet: '',
        imageUrl: a.imageUrl,
        authority: a.authority,
        date: a.publishedAt,
        fromSearchApi: a.fromSearchApi,
        seq: seq,
      );

  /// 从发现流水线的候选转换（内容/难度只在本次运行里有效）。
  factory _ChannelItem.fromCandidate(
    DiscoveredCandidate c, {
    required int seq,
  }) {
    final title = c.title.trim();
    final displayTitle = title.isEmpty ? c.url : title;
    final content = c.content;
    return _ChannelItem(
      title: displayTitle,
      url: c.url.trim(),
      sourceLabel: _examTaggedSourceLabel(
        c.sourceLabel.trim(),
        displayTitle,
        c.url,
      ),
      kind: inferChannelKind(displayTitle, c.url,
          fallback: c.kind.trim().isEmpty ? 'article' : c.kind.trim()),
      snippet: c.snippet.trim(),
      imageUrl: (c.imageUrl ?? '').trim().isEmpty ? null : c.imageUrl!.trim(),
      authority: c.authority,
      date: c.date,
      fromSearchApi: c.fromSearchApi,
      seq: seq,
      content: content,
      analysis: c.analysis,
      contentUnavailable: content == null || content.trim().isEmpty,
    );
  }

  /// 从频道快照还原（9 个契约字段;脏条目返回 null 由调用方跳过）。
  static _ChannelItem? fromSnapshot(
    Map<String, Object?> map, {
    required int seq,
  }) {
    final url = '${map['url'] ?? ''}'.trim();
    if (url.isEmpty) return null;
    final title = '${map['title'] ?? ''}'.trim();
    final kind = '${map['kind'] ?? ''}'.trim();
    final imageUrl = '${map['imageUrl'] ?? ''}'.trim();
    final rawDate = map['date'];
    DateTime? date;
    if (rawDate is DateTime) {
      date = rawDate;
    } else if (rawDate != null) {
      date = DateTime.tryParse('$rawDate');
    }
    final rawAuthority = map['authority'];
    final authority = rawAuthority is int
        ? rawAuthority
        : (rawAuthority is num
              ? rawAuthority.toInt()
              : int.tryParse('${rawAuthority ?? ''}') ?? -1);
    return _ChannelItem(
      title: title.isEmpty ? url : title,
      titleCn: '${map['titleCn'] ?? ''}'.trim(),
      url: url,
      sourceLabel: _examTaggedSourceLabel(
        '${map['sourceLabel'] ?? ''}'.trim(),
        title.isEmpty ? url : title,
        url,
      ),
      kind: inferChannelKind(title, url, fallback: kind.isEmpty ? 'article' : kind),
      snippet: '${map['snippet'] ?? ''}'.trim(),
      imageUrl: imageUrl.isEmpty ? null : imageUrl,
      authority: authority,
      date: date,
      fromSearchApi: map['fromSearchApi'] == true,
      seq: seq,
    );
  }
}

class _MaterialChannelScreenState extends State<MaterialChannelScreen>
    with SingleTickerProviderStateMixin {
  late final MaterialDirectionDef _def;
  late final TabController _tab;

  /// 需求/偏好缓存（频道查询词与 needText 都从这两份推导;改完设置回来会重读）
  InputPreferences _prefs = InputPreferences(band: DifficultyBand.any);
  MaterialNeed _need = const MaterialNeed();

  /// 已选子分类（空 = 整个方向;「按需求」方向没有子分类）
  final Set<String> _selected = <String>{};

  /// 发现 Tab 结果（快照 + 本次运行的并集）
  List<_ChannelItem> _items = <_ChannelItem>[];

  /// 我的 Tab:该频道保存过 / 符合子分类的历史材料
  List<ShelfItem> _mine = <ShelfItem>[];
  Set<String> _savedIds = <String>{};

  /// 本次会话里已从频道移除的材料 id（仅隐藏,不删材料）
  final Set<int> _removed = <int>{};

  /// 频道级持久移除表（跨会话;从「我的」移过的不会再出现）
  Set<String> _hiddenIds = <String>{};

  /// 用户点过「不感兴趣」的**推荐条目**账本（跨频道、跨会话;键 = URL 归一）。
  Set<String> _hiddenKeys = <String>{};

  /// 本次会话里**已经展示过**的条目 URL（「换一批」要排除它们）。
  final Set<String> _sessionSeen = <String>{};

  DateTime? _updatedAt;
  int _apiRequests = 0;
  double _costCny = 0;

  /// 最近一次运行的说明（源失败/过滤条数 —— 原样展示,不隐瞒）
  List<String> _notes = <String>[];

  final List<SearchEvent> _events = <SearchEvent>[];
  bool _showProcess = false;
  bool _running = false;

  /// 正在进行的运行类型（null = 没在跑）；用于区分「正在换…」「正在找更多…」
  /// 与自动更新（自动更新时「换一批」按钮保持文案、只禁用）。
  _RunKind? _runKind;

  bool _loading = true;
  bool _mineLoading = false;

  /// 「我的」读失败的信息（P2-2）:读失败要显示错误态与重试,不能伪装成"没有材料"。
  String? _mineError;

  /// 本次会话跑过发现（用于区分"还没找过"的介绍卡与"找过但空的"空态卡）
  bool _ranThisSession = false;
  String? _error;

  /// 当前错误是不是「继续找更多」抛的（决定重试是重跑更多还是替换刷新）
  bool _errorFromMore = false;

  /// 快照过期的自动更新阶段（状态行文案）
  _AutoPhase _autoPhase = _AutoPhase.none;

  /// 本页会话里**已经自动尝试过**的频道 id：每次进页面每个频道最多自动尝试 1 次。
  /// 存在感：即便自动更新失败/跑了还是旧数据，也绝不无限循环重跑。
  final Set<String> _autoRefreshTried = <String>{};

  /// 检索世代号：每次发起检索 / 切换频道重载都自增。
  ///
  /// 自动更新在后台跑时，用户**可以**改子分类（brief：自动更新中切频道要丢弃旧
  /// 频道结果）；旧检索回来时 epoch 已变 → 静默作废（不 setState、不落旧事件、
  /// 不写旧快照、不误清新频道的 running 状态）。
  int _searchEpoch = 0;

  // ── v2.40「按方向找」（topic / form / scene）专用状态 ──
  // `need` 方向（按需求）继续走 v2.39 搜索链路，不看这些。

  /// 当前是否「按方向找」模式（按题材/按形式/按场景）；按需求 = false。
  bool get _isDirection => widget.direction != MaterialDirection.need;

  MaterialDirectionPool get _directionPool =>
      widget.debugDirectionPool ?? MaterialDirectionPool();

  MaterialTitleTranslation get _titleTranslation =>
      widget.debugTitleTranslation ?? MaterialTitleTranslation.shared;

  /// 方向池全量（**含**当前被「不感兴趣」隐藏的条目；快照存它，恢复已隐藏才能
  /// 找回；`_items` 是过滤隐藏后的可见列表，二者共享同一批 _ChannelItem 对象）。
  List<_ChannelItem> _directionPoolItems = <_ChannelItem>[];
  int _sourcesFailedCount = 0;

  /// 未连上的来源名（去重；状态行 `1 个源未连上（NPR）· 重试` 用）。
  List<String> _sourcesFailedLabels = const <String>[];

  // ── v2.41：AI 全网选材（仅手动刷新且用户确认后跑；结果一行成本说明）──
  bool _aiRan = false;
  int _aiPickedCount = 0;
  String? _aiFailureNote;
  int _aiRequests = 0;
  double _aiCostCny = 0;

  /// 本次进页已尝试补抓封面的页面 URL（不重复抓；失败另有 24h/30d 冷却）。
  final Set<String> _coverBackfillTried = <String>{};
  bool _coverBackfillRunning = false;

  /// AI 选材执行者：测试注入替身；生产走 `researchDirectionWithAi`（复用官方搜索）。
  DirectionAiRunner get _aiRunner {
    final DirectionAiRunner? debug = widget.debugAiResearcher;
    if (debug != null) return debug;
    return (MaterialDirection direction, List<String> selectedIds) {
      final vocab = mounted ? context.read<VocabProvider>().vocabularies : null;
      return researchDirectionWithAi(
        direction: direction,
        selectedIds: selectedIds,
        prefs: _prefs,
        model: LearnerModelStore.load(),
        vocab: vocab ?? const [],
      );
    };
  }

  /// 手动刷新时是否提供 AI 选项：有注入替身（测试）或已配 DeepSeek 官方 Key，
  /// 且当前选择有非真题子分类（只选真题 → 走现有官方真题搜索，不跑 AI）。
  bool get _aiRefreshAvailable =>
      (widget.debugAiResearcher != null ||
          DeepSeekSearchClient().available) &&
      directionAiApplicable(widget.direction, _selected.toList());

  /// 正在补抓/入库的条目 url（单条互斥,避免连点重复入库）
  String? _busyUrl;

  /// 发现 Tab 当前页（0 基;渲染时统一用 [materialChannelPageClamp] 夹紧）
  int _page = 0;

  /// 「我的」Tab 当前页（与发现同一套页码口径,历史材料再多也不变成无限竖列）
  int _minePage = 0;

  /// 顶部大块（chips / 需求摘要）的收起进度:0 = 完整显示,1 = 已滚走。
  double _collapseT = 0;

  /// 两个 Tab 各自一条滚动控制器:切页要滚回列表顶、点迷你条要滚回顶部,
  /// 都得直接命令对应的列表,不能靠"重建后自然回到顶部"。
  final ScrollController _discoverScroll = ScrollController();
  final ScrollController _mineScroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _def = MaterialTaxonomy.of(widget.direction);
    _tab = TabController(length: 2, vsync: this);
    _tab.addListener(_onTabChanged);
    final initial = widget.initialSubtopic;
    if (initial != null &&
        MaterialTaxonomy.subtopicOf(widget.direction, initial) != null) {
      _selected.add(initial);
    }
    _refreshPrefsAndNeed();
    unawaited(_reloadAll());
  }

  @override
  void dispose() {
    _tab.removeListener(_onTabChanged);
    _tab.dispose();
    _discoverScroll.dispose();
    _mineScroll.dispose();
    super.dispose();
  }

  void _onTabChanged() {
    if (_tab.indexIsChanging) return;
    _syncCollapseWithTab();
    if (_tab.index == 1) unawaited(_loadMine(showLoading: false));
    if (mounted) setState(() {});
  }

  // ═══════════════════════════════════════════════════════════════════
  // 滚动：页头随内容滚走 + 滚过阈值迷你玻璃条接住标题 + 切页滚回顶
  // ═══════════════════════════════════════════════════════════════════

  ScrollController get _currentScroll =>
      _tab.index == 0 ? _discoverScroll : _mineScroll;

  /// 滚过 120px 后迷你玻璃条出现（与材料中心首页同一口径）。
  bool _onScrollNotification(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    _onScrollOffset(notification.metrics.pixels);
    return false;
  }

  void _onScrollOffset(double px) {
    final t = (px / 120).clamp(0.0, 1.0);
    if ((t - _collapseT).abs() > 0.02 && mounted) {
      setState(() => _collapseT = t);
    }
  }

  /// 切 Tab 后按该 Tab 当前偏移同步收起进度（避免两个 Tab 状态互相串）
  void _syncCollapseWithTab() {
    final ctrl = _currentScroll;
    final px = ctrl.hasClients ? ctrl.offset : 0.0;
    final t = (px / 120).clamp(0.0, 1.0);
    if ((t - _collapseT).abs() > 0.02 && mounted) {
      setState(() => _collapseT = t);
    }
  }

  /// 滚回列表顶:切页 / 点迷你条「改范围」都用它。
  void _scrollToTop({bool animate = true}) {
    final ctrl = _currentScroll;
    if (!ctrl.hasClients) return;
    if (animate) {
      unawaited(
        ctrl.animateTo(
          0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        ),
      );
    } else {
      ctrl.jumpTo(0);
    }
  }

  void _goPage(int page) {
    final next = materialChannelPageClamp(page, _items.length);
    if (next == _page) return;
    setState(() => _page = next);
    _scrollToTop();
  }

  void _goMinePage(int page) {
    final next = materialChannelPageClamp(page, _mine.length);
    if (next == _minePage) return;
    setState(() => _minePage = next);
    _scrollToTop();
  }

  // ═══════════════════════════════════════════════════════════════════
  // 频道身份：方向 + 排序后的已选子分类 → 稳定 id（快照按 id 存,不能漂）
  // ═══════════════════════════════════════════════════════════════════

  String get _shortTitle {
    final label = _def.label.replaceAll('找材料', '').trim();
    return label.isEmpty ? _def.label : label;
  }

  MaterialChannel get _channel {
    final ids = _selected.toList()..sort();
    final labels = <String>[];
    for (final id in ids) {
      final sub = MaterialTaxonomy.subtopicOf(widget.direction, id);
      if (sub != null) labels.add(sub.label);
    }
    final needSummary = _need.summary;
    final needText = widget.direction == MaterialDirection.need
        ? (needSummary.trim().isEmpty ? '按我的需求找真实材料' : needSummary)
        : <String>[
            _shortTitle,
            if (labels.isNotEmpty) labels.join('、'),
          ].join(' · ');
    return MaterialChannel(
      id: '${widget.direction.name}:${ids.isEmpty ? 'all' : ids.join(',')}',
      title: labels.isEmpty
          ? _shortTitle
          : '$_shortTitle · ${labels.join('、')}',
      direction: widget.direction,
      subtopicIds: ids,
      queries: _buildQueries(ids),
      needText: needText,
    );
  }

  /// 当前频道范围的一行摘要（迷你玻璃条 / 页头用）：
  /// 「按题材 · 科技、商业」/「按题材 · 整个方向」/「需求:…」。
  String _scopeSummary() {
    if (widget.direction == MaterialDirection.need) {
      final summary = _need.summary.trim();
      return summary.isEmpty ? '整个需求 · 还没设置' : '需求:$summary';
    }
    if (_selected.isEmpty) return '$_shortTitle · 整个方向';
    final ids = _selected.toList()..sort();
    final labels = <String>[];
    for (final id in ids) {
      final sub = MaterialTaxonomy.subtopicOf(widget.direction, id);
      if (sub != null) labels.add(sub.label);
    }
    return '$_shortTitle · ${labels.isEmpty ? '整个方向' : labels.join('、')}';
  }

  // ── 「我的」的键：方向级，不是子分类组合级（QA N1）───────────────
  // 保存关系写方向级 `topic:all` / `form:all` / `scene:all` / `need:all`；
  // 读的时候同时兼容旧的组合级 key，升级不会丢已保存的材料（只读不迁）。

  String get _mineStoreId => '${widget.direction.name}:all';

  List<String> get _mineStoreKeys {
    final keys = <String>{_mineStoreId, _channel.id};
    return keys.toList(growable: false);
  }

  Future<Set<String>> _loadSavedIds() async {
    final out = <String>{};
    for (final key in _mineStoreKeys) {
      out.addAll(await MaterialChannelStore.savedMaterialIds(key));
    }
    return out;
  }

  Future<Set<String>> _loadHiddenIds() async {
    final out = <String>{};
    for (final key in _mineStoreKeys) {
      out.addAll(await MaterialChannelStore.hiddenMaterialIds(key));
    }
    return out;
  }

  List<String> _buildQueries(List<String> selectedIds) =>
      MaterialTaxonomy.buildChannelQueries(
        direction: widget.direction,
        def: _def,
        selectedIds: selectedIds,
        goals: _prefs.examGoals,
        interests: _prefs.interests,
        extraNeed: _need.extra,
        fallbackQueries: _subQueryFallback,
      );

  String get _channelPromptHint => MaterialTaxonomy.buildChannelPromptHint(
        direction: widget.direction,
        def: _def,
        selectedIds: _selected.toList(),
        bandHint: _need.band.isAny ? '' : _need.band.hintForAi,
      );

  static const Map<String, List<String>> _subQueryFallback =
      <String, List<String>>{
        'topic:sci_tech': <String>['science technology news'],
        'topic:business': <String>['business politics news'],
        'topic:health': <String>['health lifestyle news'],
        'topic:culture': <String>['culture arts news'],
        'topic:travel': <String>['travel experience article'],
        'topic:language': <String>['language learning english'],
        'form:textbook': <String>['english textbook'],
        'form:book': <String>['english book'],
        'form:news': <String>['english news magazine'],
        'form:paper': <String>['academic paper'],
        'form:exam': <String>['exam paper'],
        'form:fragment': <String>['english article'],
        'form:other': <String>[],
      };

  // ═══════════════════════════════════════════════════════════════════
  // 数据加载
  // ═══════════════════════════════════════════════════════════════════

  void _refreshPrefsAndNeed() {
    try {
      _prefs = InputPreferences.load();
    } catch (e) {
      debugPrint('ReadFlow 频道页读取输入偏好失败(用空偏好继续): $e');
    }
    try {
      _need = MaterialNeed.load();
    } catch (e) {
      debugPrint('ReadFlow 频道页读取需求失败(用空需求继续): $e');
    }
  }

  /// 换频道（改子分类）或首次进入：读快照 + 保存关系 + 材料库，重置分页。
  ///
  /// - **按方向找**（v2.40）：读快照 → 先显示上次结果；快照过期（> 12h）→
  ///   首帧置 `updating`，后台重新拉公开源 feed（替换池）；**没有快照 → 首帧
  ///   直接去拉 feed**（免费，不需要用户点"开始找"）；快照新鲜 → 不联网，
  ///   只把缺中文译名的条目补译（走缓存/批量翻译，不阻塞渲染）。
  /// - **按需求**（v2.39 保留）：同上但走官方搜索替换（`_runReplace`）。
  ///
  /// 每个频道本页生命周期内最多自动尝试 1 次（[_autoRefreshTried]），绝不循环重跑。
  Future<void> _reloadAll({bool showPageLoading = true}) async {
    _refreshPrefsAndNeed();
    final channel = _channel;
    // 重载/换频道 = 开启新世代：进行中的检索（只可能是后台自动更新，或被
    // 「恢复已隐藏」打断的检索）回来后一律静默作废，不污染新频道。
    _searchEpoch++;
    final int epoch = _searchEpoch;
    setState(() {
      _loading = showPageLoading;
      _running = false;
      _runKind = null;
      _error = null;
      _errorFromMore = false;
      _events.clear();
      _showProcess = false;
      _ranThisSession = false;
      _autoPhase = _AutoPhase.none;
      _sourcesFailedCount = 0;
      _sourcesFailedLabels = const <String>[];
      _aiRan = false;
      _aiPickedCount = 0;
      _aiFailureNote = null;
      _aiRequests = 0;
      _aiCostCny = 0;
      _coverBackfillTried.clear();
    });
    ChannelRunSnapshot? snapshot;
    Set<String> savedIds = <String>{};
    Set<String> hiddenIds = <String>{};
    List<ShelfItem> shelf = const <ShelfItem>[];
    try {
      // v2.41：方向页只认当前 schema（旧 v2.39/v2.40 快照当没有快照并删旧 key，
      // 首次进页直接重新拉新；`need` 保持 minSchema 0 读旧快照）。
      snapshot = await MaterialChannelStore.loadSnapshot(
        channel.id,
        minSchema: _isDirection ? kDirectionSnapshotSchema : 0,
      );
      savedIds = await _loadSavedIds();
      hiddenIds = await _loadHiddenIds();
      shelf = await MaterialLibrary.shelf(limit: materialChannelMineShelfLimit);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '读取频道数据失败:$e';
      });
      return;
    }
    if (!mounted || channel.id != _channel.id || epoch != _searchEpoch) return;

    final poolItems = <_ChannelItem>[];
    if (snapshot != null) {
      for (final map in snapshot.items) {
        // v2.41 读侧再校验一次：即使快照被手改/来源不明，栏目页/站点简介/
        // `DeepSeek 搜索` 来源/首页/栏目 URL 也不能当文章显示（图3 的旧垃圾）。
        if (_isDirection) {
          final reject = rejectDirectionSnapshotItem(
            title: '${map['title'] ?? ''}',
            url: '${map['url'] ?? ''}',
            kind: '${map['kind'] ?? 'article'}',
            sourceLabel: '${map['sourceLabel'] ?? ''}',
          );
          if (reject != null) continue;
        }
        final item = _ChannelItem.fromSnapshot(map, seq: poolItems.length);
        if (item != null) poolItems.add(item);
      }
    }
    // schema 对但条目全是垃圾（被手改/脏数据）→ 也当没有快照：删 key、重新拉新，
    // 不显示"共 0 篇"假空态也不拿旧垃圾凑数。
    if (_isDirection &&
        snapshot != null &&
        poolItems.isEmpty &&
        snapshot.items.isNotEmpty) {
      await MaterialChannelStore.clearSnapshot(channel.id);
      snapshot = null;
    }
    // 快照里可能还留着用户已经点过「不感兴趣」的条目（账本比快照晚写）：
    // 进页面时统一剔掉，用户才能"重进也不再出现"。
    final hiddenKeys = MaterialHideLedger.hiddenKeys();
    final visibleItems = filterHiddenMaterialItems<_ChannelItem>(
      poolItems,
      hiddenKeys,
      _itemHideKey,
    );
    _markSavedFromShelf(poolItems, shelf, savedIds);
    _sessionSeen
      ..clear()
      ..addAll(<String>[
        for (final item in visibleItems)
          if (item.url.trim().isNotEmpty) item.url.trim(),
      ]);

    // 快照过期 → 首帧就显示"已过期，正在更新…"，首帧后自动跑一次替换。
    // 仅测试注入（debugItems）或已经自动尝试过的频道不触发。
    final bool stale = snapshot != null && channelSnapshotIsStale(snapshot);
    final bool auto = stale &&
        widget.debugItems.isEmpty &&
        !_autoRefreshTried.contains(channel.id);
    if (auto) _autoRefreshTried.add(channel.id);
    // 方向页没有快照（首次进 / 换了新子分类）：直接拉公开源（免费）
    final bool firstDirectionLoad = _isDirection &&
        snapshot == null &&
        widget.debugItems.isEmpty;

    setState(() {
      _loading = false;
      _directionPoolItems = poolItems;
      _items = visibleItems;
      _hiddenKeys = hiddenKeys;
      _updatedAt = snapshot?.updatedAt;
      _apiRequests = snapshot?.apiRequests ?? 0;
      _costCny = snapshot?.costCny ?? 0;
      _notes = <String>[];
      _savedIds = savedIds;
      _hiddenIds = hiddenIds;
      _removed.clear();
      _mine = _mineFrom(shelf, savedIds);
      _mineLoading = false;
      _page = 0;
      _minePage = 0;
      _collapseT = 0;
      _autoPhase = auto ? _AutoPhase.updating : _AutoPhase.none;
    });
    // 重建列表不会把滚动位置归零,要显式滚一次(两个 Tab 都可能在旧偏移上)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_discoverScroll.hasClients) _discoverScroll.jumpTo(0);
      if (_mineScroll.hasClients) _mineScroll.jumpTo(0);
      if (epoch != _searchEpoch || channel.id != _channel.id) return;
      if (_isDirection) {
        if (widget.debugItems.isNotEmpty) return;
        if (auto || firstDirectionLoad) {
          if (_running) {
            // 有别的检索在跑：这次让位（不叠加、不重试）
            setState(() => _autoPhase = _AutoPhase.none);
            return;
          }
          unawaited(_runDirectionRefresh(
            kind: auto ? _RunKind.auto : _RunKind.refresh,
          ));
        } else {
          // 快照新鲜：补中文译名 + 给缺图条目补抓封面（都不阻塞首帧、不花钱）
          unawaited(_ensureDirectionTranslations(epoch: epoch));
          unawaited(_runDirectionCoverBackfill(epoch: epoch));
        }
        return;
      }
      if (!auto) return;
      if (_running) {
        // 用户已经手动触发了别的检索：这次自动更新让位，不叠加、不重试
        setState(() => _autoPhase = _AutoPhase.none);
        return;
      }
      unawaited(_runReplace(kind: _RunKind.auto));
    });

    if (widget.debugItems.isNotEmpty) {
      // 仅渲染/质检测试:预置"实跑一轮后"的结果与质量过滤汇总(生产不传)。
      final injected = <_ChannelItem>[];
      for (final map in widget.debugItems) {
        final item = _ChannelItem.fromSnapshot(map, seq: injected.length);
        if (item != null) injected.add(item);
      }
      final visibleInjected = filterHiddenMaterialItems<_ChannelItem>(
        injected,
        hiddenKeys,
        _itemHideKey,
      );
      _markSavedFromShelf(injected, shelf, savedIds);
      if (!mounted) return;
      setState(() {
        _directionPoolItems = injected;
        _items = visibleInjected;
        _notes = widget.debugNotes;
        _updatedAt = DateTime.now();
        _ranThisSession = true;
        _page = 0;
        _autoPhase = _AutoPhase.none;
      });
    }
  }

  /// 推荐条目的账本键（URL 归一;没有 URL 的条目返回空串 = 不参与隐藏）。
  String _itemHideKey(_ChannelItem item) => materialHideKey(url: item.url);

  // ═══════════════════════════════════════════════════════════════════
  // v2.40「按方向找」：公开源聚合刷新 + 中文译名 + 打开正文
  // ═══════════════════════════════════════════════════════════════════

  /// 当前子分类的展示名（按 `_selected` 排序）。
  List<String> get _selectedLabels {
    final ids = _selected.toList()..sort();
    final labels = <String>[];
    for (final id in ids) {
      final sub = MaterialTaxonomy.subtopicOf(widget.direction, id);
      if (sub != null) labels.add(sub.label);
    }
    return labels;
  }

  /// 方向页页头/迷你条标题：`按题材 · 整个方向` / `按题材 · 科学与技术`；
  /// 多选超过 2 个时收成「科学与技术 等 3 类」（28 号标题不截断）。
  String get _directionScopeTitle {
    if (!_isDirection) return _scopeSummary();
    if (_selected.isEmpty) return '$_shortTitle · 整个方向';
    final labels = _selectedLabels;
    if (labels.isEmpty) return '$_shortTitle · 整个方向';
    if (labels.length <= 2) return '$_shortTitle · ${labels.join('、')}';
    return '$_shortTitle · ${labels.first} 等 ${labels.length} 类';
  }

  /// 方向页"更新于"时刻：今天 `HH:mm`；跨天 `MM-DD HH:mm`（不显示"今天"等词，
  /// 因为「今天」用在卡片发布时间上，这里要精确到分钟）。
  String _fmtUpdatedAt(DateTime time) {
    final now = DateTime.now();
    final sameDay =
        time.year == now.year && time.month == now.month && time.day == now.day;
    if (sameDay) return '${_two(time.hour)}:${_two(time.minute)}';
    return '${_two(time.month)}-${_two(time.day)} ${_two(time.hour)}:${_two(time.minute)}';
  }

  /// 真题搜索执行器：测试注入 `debugSwapDiscover`；生产走 `MaterialDiscovery`。
  DirectionExamSearcher get _directionExamSearcher {
    final debug = widget.debugSwapDiscover;
    if (debug != null) {
      return (List<String> queries) => debug(const <String>{});
    }
    return (List<String> queries) async {
      final vocab = context.read<VocabProvider>().vocabularies;
      final run = await MaterialDiscovery().discover(
        queries: queries,
        excludeUrls: const <String>{},
        prefs: _prefs,
        model: LearnerModelStore.load(),
        vocab: vocab,
        maxFetch: 8,
        userQuery: _channel.needText,
        promptHintOverride: _channelPromptHint,
        categoryHint: _channel.title,
      );
      return run.items;
    };
  }

  /// 方向页刷新（拉公开源 feed；免费、无付费确认；测试注入假 pool）。
  ///
  /// - `auto`：快照过期后台更新（保留旧结果直到新结果到、失败保留旧 + 状态行）；
  /// - `refresh`：下拉/顶部刷新/重试（已有结果时失败也保留旧 + 如实提示）。
  Future<void> _runDirectionRefresh({
    required _RunKind kind,
    bool withAi = false,
  }) async {
    if (_running) return;
    final int epoch = ++_searchEpoch;
    final channel = _channel;
    final selectedIds = _selected.toList();
    final DirectionAiRunner? aiRunner = withAi ? _aiRunner : null;
    setState(() {
      _running = true;
      _runKind = kind;
      _error = null;
      _errorFromMore = false;
      _showProcess = false;
      _events.clear();
      _autoPhase = _AutoPhase.updating;
    });
    try {
      final DirectionFeedResult result = await _directionPool.load(
        direction: widget.direction,
        selectedIds: selectedIds,
        examSearcher: _directionExamSearcher,
        aiRunner: aiRunner,
      );
      if (!mounted || epoch != _searchEpoch || channel.id != _channel.id) {
        return;
      }
      // AI 本次成本/结果（仅一行说明用；没跑 AI 时全为 0）
      String? aiFail;
      for (final String n in result.notes) {
        if (n.startsWith('AI 选材没成功')) {
          aiFail = n;
          break;
        }
      }
      final int aiReq = result.aiRan ? result.aiRequests : 0;
      final double aiCost = result.aiRan ? result.aiCostCny : 0;
      final bool aiRan = result.aiRan;
      final int aiPicked = result.aiPickedCount;

      final hiddenNow = MaterialHideLedger.hiddenKeys();
      final pool = <_ChannelItem>[
        for (var i = 0; i < result.items.length; i++)
          _ChannelItem.fromDirectionArticle(result.items[i], seq: i),
      ];
      final visible = filterHiddenMaterialItems<_ChannelItem>(
        pool,
        hiddenNow,
        _itemHideKey,
      );
      _markSavedFromShelf(pool, _mine, _savedIds);
      final bool hadItems = _items.isNotEmpty;

      void applyAi() {
        _aiRan = aiRan;
        _aiPickedCount = aiPicked;
        _aiRequests = aiReq;
        _aiCostCny = aiCost;
        _aiFailureNote = aiFail;
        _apiRequests = aiReq;
        _costCny = aiCost;
      }

      if (visible.isEmpty) {
        if (hadItems) {
          // 没拿到新文章/源全失败：保留旧结果，如实说
          setState(() {
            _running = false;
            _runKind = null;
            _hiddenKeys = hiddenNow;
            _sourcesFailedCount = result.sourcesFailedCount;
            _sourcesFailedLabels = result.sourcesFailed;
            _notes = result.notes;
            _autoPhase = _AutoPhase.failed;
            applyAi();
          });
          _snack(
            result.notes.isNotEmpty
                ? result.notes.first
                : '这次没有找到新文章，先看上次结果',
          );
          return;
        }
        final bool allFailed = result.sourcesTotal > 0 &&
            result.sourcesFailedCount >= result.sourcesTotal;
        setState(() {
          _running = false;
          _runKind = null;
          _directionPoolItems = pool;
          _items = visible;
          _hiddenKeys = hiddenNow;
          _sourcesFailedCount = result.sourcesFailedCount;
          _sourcesFailedLabels = result.sourcesFailed;
          _notes = result.notes;
          _page = 0;
          applyAi();
          if (allFailed) {
            // 源全挂：错误态（不写空快照，下次/重试再拉）
            _updatedAt = null;
            _error = result.notes.isNotEmpty ? result.notes.first : '公开源这次都没连上';
            _autoPhase = _AutoPhase.none;
          } else {
            // 源通了但没文章：如实空态（写空快照，12h 内不重复拉）
            _updatedAt = DateTime.now();
            _error = null;
            _autoPhase = _AutoPhase.none;
          }
        });
        if (!allFailed) {
          await _saveDirectionSnapshot(channel.id, quiet: true);
        }
        return;
      }

      setState(() {
        _running = false;
        _runKind = null;
        _directionPoolItems = pool;
        _items = visible;
        _hiddenKeys = hiddenNow;
        _updatedAt = DateTime.now();
        _sourcesFailedCount = result.sourcesFailedCount;
        _sourcesFailedLabels = result.sourcesFailed;
        _notes = result.notes;
        _page = 0;
        _autoPhase = _AutoPhase.updated;
        _error = null;
        _ranThisSession = true;
        applyAi();
      });
      // 自动更新不把正在看的位置拽回顶部；手动刷新回顶
      if (kind != _RunKind.auto) _scrollToTop();
      // 译名/封面都不等快照写盘：先跑翻译（setState 换中文主标题），快照写盘
      // 与其并行/随后；避免 Hive 写慢时英文卡在屏幕上。
      unawaited(_runDirectionCoverBackfill(epoch: epoch));
      final Future<void> saveFuture = _saveDirectionSnapshot(channel.id, quiet: true);
      await _ensureDirectionTranslations(epoch: epoch);
      await saveFuture;
    } catch (e) {
      if (!mounted || epoch != _searchEpoch) return;
      final bool hadItems = _items.isNotEmpty;
      setState(() {
        _running = false;
        _runKind = null;
        if (hadItems) {
          _autoPhase = _AutoPhase.failed;
        } else {
          _error = '公开源更新失败:$e';
          _autoPhase = _AutoPhase.none;
        }
        if (withAi) {
          _aiRan = true;
          _aiPickedCount = 0;
          _aiFailureNote = 'AI 选材没成功';
        }
      });
      if (hadItems) _snack('更新失败，已保留上次结果');
    }
  }

  /// AI 成本/结果一行说明（仅跑过 AI 才有；不刷技术词）：
  /// `AI 精选 3 篇 · 本次约 ¥0.025` / `AI 没找到合适的文章 · 本次约 ¥0.005`。
  String? _aiNoteText() {
    if (!_aiRan) return null;
    final String cost = directionAiCostLabel(_aiCostCny);
    if (_aiPickedCount > 0) return 'AI 精选 $_aiPickedCount 篇 · 本次约 $cost';
    if (_aiFailureNote != null) {
      return _aiRequests > 0
          ? 'AI 选材没成功，已用公开源结果 · 本次约 $cost'
          : 'AI 选材没成功，已用公开源结果';
    }
    if (_aiRequests > 0) return 'AI 没找到合适的文章 · 本次约 $cost';
    return 'AI 没找到合适的文章';
  }

  /// 写方向快照（池全量，含被隐藏条目 + 中文译名 + 封面 + AI 花费；TTL 12h；
  /// v2.41 起带 `schema: kDirectionSnapshotSchema`，旧快照读侧会被当无快照）。
  Future<void> _saveDirectionSnapshot(
    String channelId, {
    bool quiet = false,
  }) async {
    final saved = await MaterialChannelStore.saveRun(
      channelId,
      items: <Map<String, Object?>>[
        for (final item in _directionPoolItems) _snapshotMapOf(item),
      ],
      apiRequests: _isDirection ? _apiRequests : 0,
      costCny: _isDirection ? _costCny : 0,
      queriesUsed: const <String>[],
      schema: kDirectionSnapshotSchema,
    );
    if (!saved && !quiet && mounted) {
      _snack('结果已显示,但保存频道快照失败(下次进入可能看不到这批)。');
    }
  }

  /// 方向条目：feed 没带图的，后台按页补抓 og:image/正文首图（≤8 条/批、
  /// 并发 2、单 URL 失败冷却；不阻塞首屏、不花钱）。拿到图 → 卡片换真封面 +
  /// 回写快照 + 已入库/「我的」同 URL 材料的 `materials.cover_url` 一并更新。
  Future<void> _runDirectionCoverBackfill({required int epoch}) async {
    if (!_isDirection ||
        _coverBackfillRunning ||
        widget.debugSkipCoverBackfill) {
      return;
    }
    final targets = <_ChannelItem>[];
    for (final item in _items) {
      if (usableMaterialCoverUrl(item.imageUrl)) continue;
      if (item.sourceDoc != null) continue; // Gutenberg/arXiv 入库自带源封面
      if (!_coverBackfillTried.add(item.url)) continue;
      targets.add(item);
      if (targets.length >= kDirectionCoverBackfillBatch) break;
    }
    if (targets.isEmpty) return;
    _coverBackfillRunning = true;
    try {
      var next = 0;
      Future<void> worker() async {
        while (true) {
          final int i = next++;
          if (i >= targets.length) return;
          final _ChannelItem item = targets[i];
          final String? cover = await MaterialDirectionCoverBackfill.fetchCover(
            item.url,
            fetch: widget.debugCoverFetcher,
          );
          if (!mounted || epoch != _searchEpoch) return;
          if (cover == null || !usableMaterialCoverUrl(cover)) continue;
          item.imageUrl = cover;
          // 已入库（本次会话打开过/保存过）或「我的」里同 URL 材料：写同一张图。
          final int? mid = item.materialId;
          if (mid != null && mid > 0) {
            try {
              await DatabaseService.setMaterialCover(mid, cover);
            } catch (e) {
              debugPrint('ReadFlow 回写封面失败(materialId=$mid): $e');
            }
          }
          final String key = normalizedUrlKey(item.url);
          for (final ShelfItem m in _mine) {
            if ((m.coverUrl ?? '').trim().isNotEmpty) continue;
            if (normalizedUrlKey(m.url) != key) continue;
            try {
              await DatabaseService.setMaterialCover(m.id, cover);
            } catch (e) {
              debugPrint('ReadFlow 回写封面失败(materialId=${m.id}): $e');
            }
          }
          if (!mounted || epoch != _searchEpoch) return;
          setState(() {});
          await _saveDirectionSnapshot(_channel.id, quiet: true);
        }
      }

      await Future.wait(<Future<void>>[worker(), worker()]);
    } finally {
      _coverBackfillRunning = false;
    }
  }

  /// 异步补中文译名（不阻塞首帧；拿到就 setState 更新主标题并写回快照）。
  ///
  /// 只翻：尚无 `titleCn` 且原题不是中文的条目；`MaterialTitleTranslation`
  /// 自带 30 天成功缓存 / 6h 失败冷却 / 20 条批 / Hive 持久化。
  Future<void> _ensureDirectionTranslations({required int epoch}) async {
    if (!_isDirection || _directionPoolItems.isEmpty) return;
    final need = <String>[];
    for (final item in _directionPoolItems) {
      if (item.titleCn.isNotEmpty) continue;
      if (hasCjk(item.title)) continue;
      if (!need.contains(item.title)) need.add(item.title);
    }
    if (need.isEmpty) return;
    Map<String, String> translated;
    try {
      translated = await _titleTranslation.translateAll(need);
    } catch (e) {
      debugPrint('ReadFlow 频道标题翻译失败(保持英文): $e');
      return;
    }
    if (!mounted || epoch != _searchEpoch) return;
    if (translated.isEmpty) return;
    var changed = false;
    for (final item in _directionPoolItems) {
      if (item.titleCn.isNotEmpty || hasCjk(item.title)) continue;
      final cn = translated[item.title]?.trim() ?? '';
      if (cn.isEmpty) continue;
      item.titleCn = cn;
      changed = true;
    }
    if (!changed) return;
    setState(() {});
    await _saveDirectionSnapshot(_channel.id, quiet: true);
  }

  /// 「换一批」= 池内下一批（下一页；不联网、不花钱）；池用完如实提示。
  void _directionAdvanceBatch() {
    if (!_isDirection || _items.isEmpty) return;
    final pageCount = materialChannelPageCount(_items.length);
    final page = materialChannelPageClamp(_page, _items.length);
    if (page < pageCount - 1) {
      _goPage(page + 1);
      return;
    }
    _snack('已看完 ${_items.length} 篇，点刷新看新文章');
  }

  /// 方向页状态行文案（**最多两行里的第二行**，不再重复篇数）：
  /// - 更新中：`已过期（3 小时前）· 正在更新公开源…` / `正在更新公开源…`；
  /// - 更新成功：`已更新 · 刚刚`；有源未连上：`1 个源未连上（NPR）` + 可点重试；
  /// - 失败：`更新失败，先看上次结果（3 小时前）` + 可点重试；
  /// - null = 不显示（新鲜快照进页）。
  String? _directionStatusText() {
    final at = _updatedAt;
    final age = at == null ? '' : channelSnapshotAgeLabel(at);
    switch (_autoPhase) {
      case _AutoPhase.none:
        return null;
      case _AutoPhase.updating:
        if (_runKind == _RunKind.auto && age.isNotEmpty) {
          return '已过期（$age）· 正在更新公开源…';
        }
        return '正在更新公开源…';
      case _AutoPhase.updated:
        if (_items.isEmpty) return null;
        if (_sourcesFailedCount > 0) {
          final shown = _sourcesFailedLabels.take(3).join('、');
          final more = _sourcesFailedLabels.length > 3 ? ' 等' : '';
          return shown.isEmpty
              ? '${_sourcesFailedCount} 个源未连上'
              : '${_sourcesFailedCount} 个源未连上（$shown$more）';
        }
        return '已更新 · 刚刚';
      case _AutoPhase.failed:
        return age.isEmpty
            ? '更新失败，先看上次结果'
            : '更新失败，先看上次结果（$age）';
    }
  }

  /// 方向页结果元信息卡（**最多两行**）：
  /// 行 1 `共 N 篇 · 第 1/2 批 · 更新于 14:30`；行 2 状态（更新中/已更新/源未连上·重试/
  /// 更新失败·重试）；「换一批」（池内下一批）+ 有隐藏时的「恢复已隐藏」。
  /// 不再显示「已更新：N 篇」重复计数、也不另起一行灰字源名（来源与标准在
  /// 范围胶囊下方一行 `_directionSourceLine()`，失败源名只放在状态行里）。
  Widget _directionMetaCard(V4Skin s) {
    final at = _updatedAt;
    final pageCount = materialChannelPageCount(_items.length);
    final page = materialChannelPageClamp(_page, _items.length);
    final batch = pageCount > 1 ? ' · 第 ${page + 1}/$pageCount 批' : '';
    final summary = at == null
        ? '共 ${_items.length} 篇$batch'
        : '共 ${_items.length} 篇$batch · 更新于 ${_fmtUpdatedAt(at)}';
    final status = _directionStatusText();
    final String? aiNote = _aiNoteText();
    final bool showRetry = _autoPhase == _AutoPhase.failed ||
        (_autoPhase == _AutoPhase.updated && _sourcesFailedCount > 0);
    return MaterialDirectionMetaCard(
      summary: summary,
      status: status,
      updated: _autoPhase == _AutoPhase.updated,
      statusFailed: _autoPhase == _AutoPhase.failed,
      updating: _autoPhase == _AutoPhase.updating,
      notes: aiNote == null ? const <String>[] : <String>[aiNote],
      onStatusAction: showRetry
          ? () => _runDirectionRefresh(kind: _RunKind.refresh)
          : null,
      onSwap: _items.isEmpty ? null : _directionAdvanceBatch,
      hiddenCount: _hiddenKeys.length,
      onRestoreHidden: _restoreHidden,
    );
  }

  /// 方向页结果卡（中文主标题 + 英文副题 + 来源/日期 + 开始读/收藏/更多）。
  Widget _directionCard(_ChannelItem item) {
    final busy = _busyUrl == item.url;
    final canRead = !item.contentUnavailable && !busy;
    final String? image =
        usableMaterialCoverUrl(item.imageUrl) ? item.imageUrl!.trim() : null;
    return MaterialDirectionArticleCard(
      title: item.title,
      titleCn: item.titleCn,
      sourceLabel: item.sourceLabel,
      kind: item.kind,
      publishedAt: item.date,
      imageUrl: image,
      coverImageProvider: image != null && widget.debugCoverImageProvider != null
          ? widget.debugCoverImageProvider!(image)
          : null,
      saved: item.saved,
      busy: busy,
      unavailableHint: item.contentUnavailable ? _unavailableHint(item) : null,
      onRead: canRead ? () => _startRead(item) : null,
      onSave: canRead && !item.saved ? () => _saveToMine(item) : null,
      onMore: busy ? null : () => _showDirectionItemActions(item),
    );
  }

  /// 溢出菜单：打开原文 / 不感兴趣（Rf 底部 sheet，与全 App 交互一致）。
  Future<void> _showDirectionItemActions(_ChannelItem item) async {
    final title = item.titleCn.trim().isNotEmpty ? item.titleCn : item.title;
    final action = await showRfSheet<String>(
      context: context,
      title: title,
      subtitle: '这篇文章',
      body: (ctx) => Column(
        children: <Widget>[
          RfListRow(
            title: '打开原文',
            subtitle: '在浏览器里看原文',
            icon: Icons.open_in_new_rounded,
            tintIndex: 1,
            onTap: () => Navigator.pop(ctx, 'open'),
          ),
          RfListRow(
            title: '不感兴趣',
            subtitle: '之后不再推这篇（可在顶部「恢复已隐藏」找回）',
            icon: Icons.thumb_down_alt_outlined,
            tintIndex: 2,
            last: true,
            onTap: () => Navigator.pop(ctx, 'hide'),
          ),
        ],
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'open') {
      await _openOriginal(item);
    } else if (action == 'hide') {
      await _hideItem(item);
    }
  }

  /// 方向页空态（公开源通了但没有可读新文章）；如实说，给刷新。
  Widget _directionEmptyState(V4Skin s) {
    // 只展示目录侧的一句（AI 的 0 篇/失败在成本行里说，不重复也不让技术词顶掉）
    final others = <String>[
      for (final n in _notes)
        if (!n.contains('AI ')) n,
    ];
    final hint = others.isNotEmpty
        ? others.take(2).join('\n')
        : '暂时没有可读的新文章，点刷新再试。';
    return RfEmptyState(
      icon: Icons.article_outlined,
      title: '这次没有找到新文章',
      hint: hint,
      action: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          RfSecondaryButton(
            label: '刷新',
            icon: Icons.refresh_rounded,
            onPressed: _onDirectionRefreshRequested,
          ),
        ],
      ),
    );
  }

  /// 方向页错误态（公开源都没连上）：标题一句 + 正文一句（不把同一句说三遍）+ 重试。
  /// 具体哪几个源失败已在状态/日志里；错误页不再复述长 note。
  Widget _directionErrorState(V4Skin s) {
    final String? aiNote = _aiNoteText();
    return RfEmptyState(
      icon: Icons.cloud_off_rounded,
      title: '公开源这次都没连上',
      hint: '可能网络不通；稍后重试或下拉刷新。文章都还在源站，没有丢。'
          '${aiNote == null ? '' : '\n$aiNote'}',
      action: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          RfSecondaryButton(
            label: '重试',
            icon: Icons.refresh_rounded,
            onPressed: _running
                ? null
                : () => _runDirectionRefresh(kind: _RunKind.refresh),
          ),
        ],
      ),
    );
  }

  /// 方向条目打开正文（v2.40）：Gutenberg/arXiv 走专属抓取器；其它 `fetchAnyUrl`
  /// → `stripLeadingBoilerplate` 清开头导航/元信息/重复标题 → 质量闸门；
  /// 失败再退官方 Fetch（同样清理）；都不行给可读原因，不把导航页当正文。
  Future<String?> _fetchDirectionContentFor(_ChannelItem item) async {
    final debug = widget.debugFetchContent;
    if (debug != null) {
      try {
        final raw = ((await debug(item.url, item.title)) ?? '').trim();
        if (raw.isEmpty) {
          item.contentUnavailableReason = '抓到的正文太短';
          return null;
        }
        final cleaned = stripLeadingBoilerplate(raw, title: item.title);
        final reason = ContentQuality.rejectReason(cleaned);
        if (reason == null) return cleaned;
        item.contentUnavailableReason = reason;
        return null;
      } catch (e) {
        debugPrint('ReadFlow 方向正文抓取(测试替身)失败: $e');
        item.contentUnavailableReason = '抓取失败';
        return null;
      }
    }
    final int? bookId = MaterialSourceService.gutenbergIdOf(item.url);
    if (bookId != null) {
      try {
        final doc = await MaterialSourceService.instance.fetchDocument(
          'gutenberg',
          url: item.url,
          id: '$bookId',
        );
        item.sourceDoc = doc;
        final text =
            doc.chunks.map((c) => c.text).join('\n\n').trim();
        // 公版书全文已由 gutenbergBody 切好（含章节标题）→ 不再剥开头
        final reason = ContentQuality.rejectReason(text);
        if (reason == null) return text;
        item.contentUnavailableReason = reason;
        return null;
      } catch (e) {
        debugPrint('ReadFlow 方向公版书抓取失败(${item.url}): $e');
        item.contentUnavailableReason = '公版书全文抓取失败';
        return null;
      }
    }
    final String? arxivId = MaterialSourceService.arxivIdOf(item.url);
    if (arxivId != null) {
      try {
        final doc = await MaterialSourceService.instance.fetchDocument(
          'arxiv',
          url: item.url,
          id: arxivId,
        );
        item.sourceDoc = doc;
        final text =
            doc.chunks.map((c) => c.text).join('\n\n').trim();
        final reason = ContentQuality.rejectReason(text);
        if (reason == null) return text;
        item.contentUnavailableReason = reason;
        return null;
      } catch (e) {
        debugPrint('ReadFlow 方向论文抓取失败(${item.url}): $e');
        item.contentUnavailableReason = '论文摘要页抓取失败';
        return null;
      }
    }
    String? lastReason;
    try {
      final doc = await MaterialSourceService.instance.fetchAnyUrl(
        item.url,
        titleHint: item.title,
      );
      _rememberCover(item, doc.coverUrl, baseUrl: item.url);
      final raw = doc.chunks.map((chunk) => chunk.text).join('\n\n').trim();
      final cleaned = stripLeadingBoilerplate(raw, title: item.title);
      final reason = ContentQuality.rejectReason(cleaned);
      if (reason == null) return cleaned;
      lastReason = reason;
      debugPrint('ReadFlow 方向普通抓取不合格(${item.url}): $reason');
    } catch (e) {
      debugPrint('ReadFlow 方向普通抓取失败(${item.url}): $e');
    }
    try {
      final client = DeepSeekSearchClient();
      if (!client.available) {
        item.contentUnavailableReason = lastReason;
        return null;
      }
      final page = await client.fetch(item.url);
      if (page == null) {
        item.contentUnavailableReason = lastReason;
        return null;
      }
      final markdown = page.content;
      _rememberCover(
        item,
        ContentQuality.firstImageFromMarkdown(markdown, baseUrl: item.url),
      );
      final cleaned = stripLeadingBoilerplate(
        plainTextFromMarkdown(markdown).trim(),
        title: item.title,
      );
      final reason = ContentQuality.rejectReason(cleaned);
      if (reason == null) return cleaned;
      item.contentUnavailableReason = reason;
      return null;
    } catch (e) {
      debugPrint('ReadFlow 方向官方抓取失败(${item.url}): $e');
      item.contentUnavailableReason = lastReason;
      return null;
    }
  }

  /// 重读「我的」:保存关系 + 材料库(阅读进度会变,读完回来要刷)。
  Future<void> _loadMine({bool showLoading = true}) async {
    final channelId = _channel.id;
    if (showLoading) setState(() => _mineLoading = true);
    Set<String> savedIds = <String>{};
    Set<String> hiddenIds = <String>{};
    List<ShelfItem> shelf = const <ShelfItem>[];
    String? error;
    try {
      savedIds = await _loadSavedIds();
      hiddenIds = await _loadHiddenIds();
      shelf = await MaterialLibrary.shelf(limit: materialChannelMineShelfLimit);
    } catch (e) {
      // P2-2:读失败 ≠ 没有材料。
      debugPrint('ReadFlow 频道页读取我的材料失败: $e');
      error = '本地材料读取失败';
    }
    if (!mounted || channelId != _channel.id) return;
    setState(() {
      _savedIds = savedIds;
      _hiddenIds = hiddenIds;
      _mine = error == null ? _mineFrom(shelf, savedIds) : <ShelfItem>[];
      _minePage = materialChannelPageClamp(_minePage, _mine.length);
      _mineError = error;
      _mineLoading = false;
    });
  }

  List<ShelfItem> _mineFrom(List<ShelfItem> shelf, Set<String> savedIds) {
    if (shelf.isEmpty) return const <ShelfItem>[];
    final out = <ShelfItem>[];
    for (final item in shelf) {
      if (_removed.contains(item.id)) continue;
      if (_hiddenIds.contains('${item.id}')) continue;
      if (savedIds.contains('${item.id}') || _matchesLegacy(item)) {
        out.add(item);
      }
    }
    return out;
  }

  bool _matchesLegacy(ShelfItem item) {
    if (_selected.isEmpty) return false;
    final ids = _selected.toList()..sort();
    if (widget.direction == MaterialDirection.form) {
      final kinds = <String>{};
      for (final id in ids) {
        final sub = MaterialTaxonomy.subtopicOf(MaterialDirection.form, id);
        if (sub != null) kinds.addAll(sub.kinds);
      }
      if (kinds.isEmpty) return false;
      return kinds.contains(item.kind);
    }
    final keys = <String>[];
    for (final id in ids) {
      final sub = MaterialTaxonomy.subtopicOf(widget.direction, id);
      if (sub == null) continue;
      keys.add(sub.label);
      keys.addAll(sub.queries);
    }
    if (keys.isEmpty) return false;
    final haystack = '${item.title} ${item.titleCn} ${item.group ?? ''}'
        .toLowerCase();
    return keys.any((key) {
      final needle = key.trim().toLowerCase();
      return needle.isNotEmpty && haystack.contains(needle);
    });
  }

  /// 把快照条目和材料库里的材料对上号（按 url/标题都能对上；不只匹配"已保存"）。
  void _markSavedFromShelf(
    List<_ChannelItem> items,
    List<ShelfItem> shelf,
    Set<String> savedIds,
  ) {
    if (items.isEmpty || shelf.isEmpty) return;
    final byUrl = <String, ShelfItem>{};
    final byTitle = <String, ShelfItem>{};
    for (final item in shelf) {
      final urlKey = normalizedUrlKey(item.url);
      if (urlKey.isNotEmpty) byUrl[urlKey] = item;
      final titleKey = item.title.trim().toLowerCase();
      if (titleKey.isNotEmpty) byTitle[titleKey] = item;
    }
    for (final item in items) {
      final found = byUrl[normalizedUrlKey(item.url)] ??
          byTitle[item.title.trim().toLowerCase()];
      if (found == null) continue;
      item.materialId = found.id;
      item.saved = savedIds.contains('${found.id}');
    }
  }

  // ═══════════════════════════════════════════════════════════════════
  // 检索：替换一批（换一批 / 刷新 / 自动更新）与追加（继续找更多）
  // ═══════════════════════════════════════════════════════════════════

  void _event(String label, {SearchStage stage = SearchStage.searching}) {
    if (!mounted) return;
    setState(() => _events.add(SearchEvent(stage: stage, label: label)));
  }

  /// 「换一批」的排除集：当前列表所有 URL + 本次会话展示过的。
  Set<String> _swapExcludeUrls() => <String>{
        for (final item in _items)
          if (item.url.trim().isNotEmpty) item.url.trim(),
        ..._sessionSeen,
      };

  /// 替换当前一批（swap / refresh / auto 共用同一条生产路径）。
  ///
  /// - swap：排除当前 + 已见 → 给新的一批；空结果保留旧结果并如实报数；
  /// - refresh（下拉/顶部刷新）：不排除当前（同一频道重找），替换；
  /// - auto（快照过期）：不弹窗、不滚动；失败/空结果保留旧结果并标失败。
  ///
  /// 真实检索与测试注入（[MaterialChannelScreen.debugSwapDiscover]）共用同一条
  /// 替换路径，所以测试验证的就是线上逻辑。
  Future<void> _runReplace({required _RunKind kind}) async {
    if (_running) return;
    final int epoch = ++_searchEpoch;
    final vocab = context.read<VocabProvider>().vocabularies;
    _refreshPrefsAndNeed();
    final channel = _channel;
    final neutralHint = _channelPromptHint;
    final bool isSwap = kind == _RunKind.swap;
    final Set<String> hiddenNow = <String>{
      ..._hiddenKeys,
      ...MaterialHideLedger.hiddenKeys(),
    };
    final Set<String> exclude =
        isSwap ? <String>{..._swapExcludeUrls(), ...hiddenNow} : hiddenNow;
    setState(() {
      _running = true;
      _runKind = kind;
      // 自动更新在后台跑：过程卡默认收起（只留一行"正在找材料"，点开才看时间线），
      // 否则展开的时间线会把"要先看到的旧结果"顶到屏幕外；手动检索保持展开。
      _showProcess = kind != _RunKind.auto;
      _error = null;
      _errorFromMore = false;
      _events.clear();
      _autoPhase = kind == _RunKind.auto ? _AutoPhase.updating : _AutoPhase.none;
    });
    try {
      _event(switch (kind) {
        _RunKind.swap => '换一批:避开本次会话已经看过的 ${exclude.length} 条…',
        _RunKind.refresh => '重新检索:公开源 + DeepSeek 官方搜索…',
        _RunKind.auto => '上次结果已过期,正在更新…',
        _RunKind.more => '继续找更多…',
      });
      List<DiscoveredCandidate> candidates;
      int apiRequests = 0;
      double costCny = 0;
      List<String> notes = const <String>[];
      final debugReplace = widget.debugSwapDiscover;
      if (debugReplace != null) {
        // 仅测试注入:不联网也能验收"自动更新/刷新/换一批真的换了"
        candidates = await debugReplace(exclude);
      } else {
        final run = await MaterialDiscovery().discover(
          queries: channel.queries,
          excludeUrls: exclude,
          prefs: _prefs,
          model: LearnerModelStore.load(),
          vocab: vocab,
          maxFetch: 8,
          userQuery: channel.needText,
          promptHintOverride: neutralHint,
          categoryHint: channel.title,
          onEvent: (String label) {
            // 旧世代的进度事件不再写进新频道的过程卡
            if (epoch == _searchEpoch) _event(label);
          },
        );
        candidates = run.items;
        apiRequests = run.searchApiRequests;
        costCny = run.estimatedCostCny;
        notes = run.notes;
      }
      // 检索期间用户改了子分类 / 重载了频道：这批属于旧频道，epoch 已变 → 静默丢弃
      if (!mounted || epoch != _searchEpoch || channel.id != _channel.id) return;
      await _applyReplacedBatch(
        kind,
        candidates,
        apiRequests: apiRequests,
        costCny: costCny,
        notes: notes,
        queriesUsed: channel.queries,
        epoch: epoch,
      );
    } catch (e) {
      if (!mounted || epoch != _searchEpoch) return;
      final bool hadItems = _items.isNotEmpty;
      setState(() {
        _running = false;
        _runKind = null;
        _showProcess = false;
        if (kind == _RunKind.auto) {
          // 自动更新失败:保留旧结果,状态行如实说"更新失败，先看上次结果"
          _autoPhase = _AutoPhase.failed;
        } else if (!hadItems) {
          _error = '$e';
        }
      });
      if (kind == _RunKind.auto) return;
      if (hadItems) {
        // 手动刷新/换一批失败:旧结果原样保留,只弹一句如实说明(不弹错误卡挡内容)
        _snack('检索失败,已保留当前结果');
      } else {
        _snack('检索失败');
      }
    }
  }

  /// 把替换批次应用到界面（过滤 → 替换 → 存快照）。
  Future<void> _applyReplacedBatch(
    _RunKind kind,
    List<DiscoveredCandidate> candidates, {
    int apiRequests = 0,
    double costCny = 0,
    List<String> notes = const <String>[],
    required List<String> queriesUsed,
    required int epoch,
  }) async {
    final channel = _channel;
    final hiddenNow = MaterialHideLedger.hiddenKeys();
    final fresh = <_ChannelItem>[
      for (var i = 0; i < candidates.length; i++)
        _ChannelItem.fromCandidate(candidates[i], seq: i),
    ];
    for (final item in fresh) {
      final url = item.url.trim();
      if (url.isNotEmpty) _sessionSeen.add(url);
    }
    final visible = filterHiddenMaterialItems<_ChannelItem>(
      fresh,
      hiddenNow,
      _itemHideKey,
    );

    if (visible.isEmpty) {
      if (kind == _RunKind.swap || _items.isNotEmpty) {
        // 没拿到可读的新内容：绝不毁掉手上的旧结果；如实报。
        setState(() {
          _running = false;
          _runKind = null;
          _showProcess = false;
          _hiddenKeys = hiddenNow;
          if (kind == _RunKind.auto) _autoPhase = _AutoPhase.failed;
        });
        if (kind == _RunKind.swap) {
          final exclude = _swapExcludeUrls();
          _event('这次没有更多新材料', stage: SearchStage.sourceEmpty);
          _snack(
            exclude.isEmpty
                ? '暂时没有更多新推荐,稍后再试或换个子分类'
                : '暂时没有更多新推荐(已经看完全部 ${exclude.length} 条)',
          );
        } else if (kind == _RunKind.refresh) {
          _event('这次没有找到可读的新内容', stage: SearchStage.sourceEmpty);
          _snack('这次没有找到可读的新内容,先看上次结果');
        }
        return;
      }
      // 本来就没结果（首次 / 空快照）：如实落空结果与说明，页数回落。
      setState(() {
        _running = false;
        _runKind = null;
        _showProcess = false;
        _items = visible;
        _hiddenKeys = hiddenNow;
        _updatedAt = DateTime.now();
        _apiRequests = apiRequests;
        _costCny = costCny;
        _notes = List<String>.of(notes);
        _ranThisSession = true;
        _page = 0;
        _autoPhase = _AutoPhase.none;
      });
      await MaterialChannelStore.saveRun(
        channel.id,
        items: const <Map<String, Object?>>[],
        apiRequests: apiRequests,
        costCny: costCny,
        queriesUsed: queriesUsed,
      );
      return;
    }

    _markSavedFromShelf(visible, _mine, _savedIds);
    setState(() {
      _running = false;
      _runKind = null;
      _showProcess = false;
      _items = visible;
      _hiddenKeys = hiddenNow;
      _updatedAt = DateTime.now();
      _apiRequests = apiRequests;
      _costCny = costCny;
      _notes = List<String>.of(notes);
      _ranThisSession = true;
      _page = 0;
      _autoPhase = kind == _RunKind.auto ? _AutoPhase.updated : _AutoPhase.none;
    });
    // 自动更新在后台进行：不把用户正在看的位置拽回顶部；手动换/刷新才回顶
    if (kind != _RunKind.auto) _scrollToTop();
    _event(
      switch (kind) {
        _RunKind.auto => '已更新:找到 ${visible.length} 篇',
        _RunKind.refresh => '已刷新:找到 ${visible.length} 篇',
        _RunKind.swap => '换了一批:找到 ${visible.length} 篇新的',
        _RunKind.more => '找到 ${visible.length} 篇',
      },
      stage: SearchStage.done,
    );
    final snapshotSaved = await MaterialChannelStore.saveRun(
      channel.id,
      items: <Map<String, Object?>>[
        for (final item in visible) _snapshotMapOf(item),
      ],
      apiRequests: apiRequests,
      costCny: costCny,
      queriesUsed: queriesUsed,
    );
    if (!snapshotSaved && mounted && epoch == _searchEpoch) {
      _snack('新一批已显示,但保存频道快照失败(下次进入可能看不到这批)。');
    }
  }

  /// 「继续找更多」：追加（append）新结果；先让模型看真实已见候选换检索词。
  Future<void> _findMore() async {
    if (_running || _items.isEmpty) return;
    if (_items.length >= MaterialChannelStore.maxSnapshotItems) {
      _snack(
        '这个频道的结果已到上限(${MaterialChannelStore.maxSnapshotItems} 篇)。'
        '先读或保存已有结果,或点右上角刷新重新找一批。',
      );
      return;
    }
    final int epoch = ++_searchEpoch;
    final vocab = context.read<VocabProvider>().vocabularies;
    _refreshPrefsAndNeed();
    final channel = _channel;
    final neutralHint = _channelPromptHint;
    final modelHint = neutralHint.isEmpty ? _prefs.promptHint : neutralHint;
    final beforeCount = _items.length;
    setState(() {
      _running = true;
      _runKind = _RunKind.more;
      _showProcess = true;
      _error = null;
      _errorFromMore = false;
      _events.clear();
      _autoPhase = _AutoPhase.none;
    });
    try {
      _event('让 AI 根据已找到的结果想新的检索词…');
      var extraQueries = const <String>[];
      try {
        extraQueries = await MaterialDiscovery().planNextQueries(
          userQuery: channel.needText,
          seenCandidates: <Map<String, Object?>>[
            for (final item in _items) _snapshotMapOf(item),
          ],
          prefsHint: modelHint,
        );
      } catch (e) {
        debugPrint('ReadFlow 频道页换检索词失败: $e');
        extraQueries = const <String>[];
      }
      if (!mounted || epoch != _searchEpoch) return;
      if (extraQueries.isEmpty) {
        setState(() {
          _running = false;
          _runKind = null;
          _showProcess = false;
        });
        _snack('没想出新的检索词。可以换个子分类,或点「刷新」重试。');
        return;
      }
      _event('新检索词:${extraQueries.join(' / ')}');
      final run = await MaterialDiscovery().discover(
        queries: channel.queries,
        extraQueries: extraQueries,
        excludeUrls: <String>{
          for (final item in _items) item.url,
          ..._hiddenKeys,
          ...MaterialHideLedger.hiddenKeys(),
        },
        prefs: _prefs,
        model: LearnerModelStore.load(),
        vocab: vocab,
        maxFetch: 8,
        userQuery: channel.needText,
        promptHintOverride: neutralHint,
        categoryHint: channel.title,
        onEvent: (String label) {
          if (epoch == _searchEpoch) _event(label);
        },
      );
      if (!mounted || epoch != _searchEpoch) return;
      final fresh = <_ChannelItem>[
        for (var i = 0; i < run.items.length; i++)
          _ChannelItem.fromCandidate(run.items[i], seq: _items.length + i),
      ];
      final hiddenNow = MaterialHideLedger.hiddenKeys();
      final visibleFresh = filterHiddenMaterialItems<_ChannelItem>(
        fresh,
        hiddenNow,
        _itemHideKey,
      );
      for (final item in visibleFresh) {
        final url = item.url.trim();
        if (url.isNotEmpty) _sessionSeen.add(url);
      }
      final merged = _mergeItems(_items, visibleFresh);
      final added = merged.length - _items.length;
      final runQueries = <String>[...channel.queries, ...extraQueries];
      _event(
        run.items.isEmpty
            ? '这次没有抓到可读正文'
            : '找到 ${run.items.length} 篇可读材料'
                '${run.estimatedCostCny > 0 ? ' · 官方搜索约 ${run.estimatedCostCny.toStringAsFixed(3)} 元' : ''}',
        stage: run.items.isEmpty ? SearchStage.sourceEmpty : SearchStage.done,
      );
      if (!mounted) return;
      setState(() {
        _running = false;
        _runKind = null;
        _showProcess = false;
        _items = merged;
        _hiddenKeys = hiddenNow;
        _updatedAt = DateTime.now();
        _apiRequests = _apiRequests + run.searchApiRequests;
        _costCny = _costCny + run.estimatedCostCny;
        _notes = List<String>.of(run.notes);
        _ranThisSession = true;
        if (added > 0) {
          _page = materialChannelPageClamp(
            beforeCount ~/ materialChannelPageSize,
            merged.length,
          );
        }
      });
      if (added > 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _tab.index == 0) _scrollToTop();
        });
      }
      if (added <= 0) {
        _snack('这次没有新增结果,可以换个子分类或稍后再试。');
      }
      final snapshotSaved = await MaterialChannelStore.saveRun(
        channel.id,
        items: <Map<String, Object?>>[
          for (final item in visibleFresh) _snapshotMapOf(item),
        ],
        apiRequests: run.searchApiRequests,
        costCny: run.estimatedCostCny,
        queriesUsed: runQueries,
        append: true,
      );
      if (!snapshotSaved && mounted && epoch == _searchEpoch) {
        _snack('结果已显示,但保存频道快照失败(下次进入可能看不到这批结果)。');
      }
    } catch (e) {
      if (!mounted || epoch != _searchEpoch) return;
      setState(() {
        _running = false;
        _runKind = null;
        _showProcess = false;
        _error = '$e';
        _errorFromMore = true;
      });
      _snack('继续找更多失败,已保留当前结果');
    }
  }

  /// 错误态「重试」：来自「继续找更多」就重跑追加，否则走替换刷新。
  void _retryAfterError() {
    if (_running) return;
    if (_errorFromMore) {
      unawaited(_findMore());
    } else {
      unawaited(_runReplace(kind: _RunKind.refresh));
    }
  }

  void _onSwapTap() {
    if (_isDirection) {
      // 「按方向找」：换一批 = 池内下一批（下一页，不联网、不花钱）
      _directionAdvanceBatch();
      return;
    }
    if (_running) return;
    unawaited(_runReplace(kind: _RunKind.swap));
  }

  /// 合并新旧结果：按 URL 归一去重（旧条目优先保留，新条目只追加没见过的）。
  List<_ChannelItem> _mergeItems(
    List<_ChannelItem> oldItems,
    List<_ChannelItem> freshItems,
  ) {
    final out = <_ChannelItem>[...oldItems];
    final seen = <String>{
      for (final item in oldItems) normalizedUrlKey(item.url),
    };
    for (final item in freshItems) {
      final key = normalizedUrlKey(item.url);
      if (key.isEmpty || !seen.add(key)) continue;
      out.add(item);
    }
    return out;
  }

  /// 快照 map（v2.40 契约 10 键：v2.39 的 9 个 + `titleCn`；正文/难度/相关性/
  /// 搜索来源一律不存。`titleCn` 让方向页重进频道不用重译即可显示中文主标题）。
  Map<String, Object?> _snapshotMapOf(_ChannelItem item) => <String, Object?>{
        'title': item.title,
        'titleCn': item.titleCn,
        'url': item.url,
        'sourceLabel': item.sourceLabel,
        'kind': item.kind,
        'snippet': item.snippet,
        'imageUrl': item.imageUrl,
        'authority': item.authority,
        'date': item.date?.toIso8601String(),
        'fromSearchApi': item.fromSearchApi,
      };

  // ═══════════════════════════════════════════════════════════════════
  // 发现：不感兴趣 / 换一批 / 恢复
  // ═══════════════════════════════════════════════════════════════════

  /// 「不感兴趣」：记账 → 当前列表立刻移除（不重进页面、不重新检索、不花钱）。
  Future<void> _hideItem(_ChannelItem item) async {
    final key = _itemHideKey(item);
    if (key.isEmpty) {
      _snack('这条没有可记的链接,换一条试试');
      return;
    }
    final saved = await MaterialHideLedger.hide(key);
    if (!mounted) return;
    final url = item.url.trim();
    if (url.isNotEmpty) _sessionSeen.add(url);
    setState(() {
      _hiddenKeys = <String>{..._hiddenKeys, key};
      _items = filterHiddenMaterialItems<_ChannelItem>(
        _items,
        _hiddenKeys,
        _itemHideKey,
      );
      _page = materialChannelPageClamp(_page, _items.length);
    });
    _snack(
      saved
          ? '已记下:这条不会再推给你(可在顶部「恢复已隐藏」找回)'
          : '没能把这条记下来(本地存储写失败),下次它可能还会出现',
    );
  }

  /// 「恢复已隐藏的材料」：清空账本，重读一遍（隐藏过的条目重新出现）。
  Future<void> _restoreHidden() async {
    final cleared = await MaterialHideLedger.clearAll();
    if (!mounted) return;
    setState(() => _hiddenKeys = <String>{});
    await _reloadAll(showPageLoading: false);
    if (!mounted) return;
    _snack(cleared > 0 ? '已恢复 $cleared 条被隐藏的推荐' : '没有需要恢复的推荐');
  }

  // ═══════════════════════════════════════════════════════════════════
  // 发现：补抓正文 / 入库 / 保存
  // ═══════════════════════════════════════════════════════════════════

  Future<String?> _fetchContentFor(_ChannelItem item) async {
    String? lastReason;
    try {
      final doc = await MaterialSourceService.instance.fetchAnyUrl(
        item.url,
        titleHint: item.title,
      );
      _rememberCover(item, doc.coverUrl, baseUrl: item.url);
      final text = doc.chunks.map((chunk) => chunk.text).join('\n\n').trim();
      final reason = ContentQuality.rejectReason(text);
      if (reason == null) return text;
      lastReason = reason;
      debugPrint('ReadFlow 频道页普通抓取不合格(${item.url}): $reason');
    } catch (e) {
      debugPrint('ReadFlow 频道页普通抓取失败(${item.url}): $e');
    }
    try {
      final client = DeepSeekSearchClient();
      if (!client.available) {
        item.contentUnavailableReason = lastReason;
        return null;
      }
      final page = await client.fetch(item.url);
      if (page == null) {
        item.contentUnavailableReason = lastReason;
        return null;
      }
      final markdown = page.content;
      _rememberCover(
        item,
        ContentQuality.firstImageFromMarkdown(markdown, baseUrl: item.url),
      );
      final text = plainTextFromMarkdown(markdown).trim();
      final reason = ContentQuality.rejectReason(text);
      if (reason == null) return text;
      item.contentUnavailableReason = reason;
      return null;
    } catch (e) {
      debugPrint('ReadFlow 频道页官方抓取失败(${item.url}): $e');
      item.contentUnavailableReason = lastReason;
      return null;
    }
  }

  void _rememberCover(_ChannelItem item, String? raw, {String? baseUrl}) {
    if (usableMaterialCoverUrl(item.imageUrl)) return;
    final cover = ContentQuality.absoluteHttpUrl(raw ?? '', baseUrl: baseUrl);
    if (!usableMaterialCoverUrl(cover)) return;
    item.imageUrl = cover!.trim();
  }

  Future<bool> _ensureContent(_ChannelItem item) async {
    final cached = item.content;
    if (cached != null && cached.trim().isNotEmpty) return true;
    if (item.contentUnavailable) return false;
    final fetched = _isDirection
        ? await _fetchDirectionContentFor(item)
        : await _fetchContentFor(item);
    if (fetched == null || fetched.trim().isEmpty) {
      item.contentUnavailable = true;
      return false;
    }
    item.content = fetched;
    return true;
  }

  Future<int> _ingestToLibrary(_ChannelItem item) async {
    final vocab = context.read<VocabProvider>().vocabularies;
    final content = item.content;
    if (content == null || content.trim().isEmpty) {
      throw StateError('这篇还没抓到正文,不能入库');
    }
    final String titleEn =
        item.title.trim().isEmpty ? item.url : item.title.trim();
    // v2.41：列表卡片上那张真封面（feed 自带或后台补抓到的）入库写进
    // `materials.cover_url`（唯一字段）→ 阅读器 hero / 「我的」卡读同一张图。
    final String? itemCover =
        usableMaterialCoverUrl(item.imageUrl) ? item.imageUrl!.trim() : null;
    final int materialId;
    final MaterialDoc? doc = item.sourceDoc;
    if (doc != null) {
      // Gutenberg 全文 / arXiv 摘要页：走 ingestDoc（保留分块与真实封面）
      final ingested = await MaterialLibrary.ingestDoc(
        doc,
        model: LearnerModelStore.load(),
        vocab: vocab,
      );
      materialId = ingested.materialId;
      // 目录卡上有图（feed 图/补抓图）→ 以卡片同一张为准；否则保留 doc 自带封面
      // （公版书官方封面 / 论文站 og:image）。
      if (itemCover != null) {
        try {
          final ok = await DatabaseService.setMaterialCover(materialId, itemCover);
          if (!ok) debugPrint('ReadFlow 回写封面失败(materialId=$materialId)');
        } catch (e) {
          debugPrint('ReadFlow 回写封面异常(materialId=$materialId): $e');
        }
      }
    } else {
      final ingested = await MaterialLibrary.ingestText(
        title: titleEn,
        text: content,
        model: LearnerModelStore.load(),
        vocab: vocab,
        kind: item.kind,
        url: item.url,
        coverUrl: itemCover,
      );
      materialId = ingested.materialId;
      // 兜底：ingestText 未写入（老实现/异常）时显式写同一张封面
      if (itemCover != null) {
        try {
          await DatabaseService.setMaterialCover(materialId, itemCover);
        } catch (e) {
          debugPrint('ReadFlow 回写封面异常(materialId=$materialId): $e');
        }
      }
    }
    // v2.40：方向页条目的中文主标题落库为 title_cn（title 仍是英文原题）→
    // 「我的」/书架/阅读器都能「中文主标题 + 英文副题」，不重复翻译。
    final String cn = item.titleCn.trim();
    if (cn.isNotEmpty) {
      try {
        final ok = await DatabaseService.setMaterialTitleCn(materialId, cn);
        if (!ok) {
          debugPrint('ReadFlow 保存中文标题失败(materialId=$materialId, 标题仍旧英文)');
        }
      } catch (e) {
        debugPrint('ReadFlow 保存中文标题异常(materialId=$materialId): $e');
      }
    }
    return materialId;
  }

  /// 「开始读」：若本地已有这篇（读过/保存过）→ 直接打开；否则补抓正文 → 入库 → 阅读器。
  Future<void> _startRead(_ChannelItem item) async {
    if (_busyUrl != null) return;
    setState(() => _busyUrl = item.url);
    try {
      var materialId = item.materialId;
      if (materialId == null) {
        final ok = await _ensureContent(item);
        if (!ok) {
          item.contentUnavailable = true;
          if (!mounted) return;
          setState(() {});
          _snack(_unavailableHint(item));
          return;
        }
        if (!mounted) return;
        materialId = await _ingestToLibrary(item);
        item.materialId = materialId;
      }
      if (!mounted) return;
      final Widget reader = widget.debugReaderBuilder != null
          ? widget.debugReaderBuilder!(materialId)
          : MaterialReaderScreen(materialId: materialId);
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => reader),
      );
      if (!mounted) return;
      await _loadMine(showLoading: false);
    } catch (e) {
      if (mounted) _snack('打开失败:$e');
    } finally {
      if (mounted) setState(() => _busyUrl = null);
    }
  }

  /// 「保存到我的」：本地已有 → 只记方向级保存关系；否则补抓正文 → 入库 → 记录。
  Future<void> _saveToMine(_ChannelItem item) async {
    if (_busyUrl != null || item.saved) return;
    setState(() => _busyUrl = item.url);
    try {
      var materialId = item.materialId;
      if (materialId == null) {
        final ok = await _ensureContent(item);
        if (!ok) {
          item.contentUnavailable = true;
          if (!mounted) return;
          setState(() {});
          _snack(_unavailableHint(item, saving: true));
          return;
        }
        if (!mounted) return;
        materialId = await _ingestToLibrary(item);
        item.materialId = materialId;
      }
      final saved = await MaterialChannelStore.addSavedMaterial(
        _mineStoreId,
        materialId,
      );
      if (!saved) {
        if (mounted) _snack('保存失败:本地存储写入出错,请重试');
        return;
      }
      for (final key in _mineStoreKeys) {
        final cleared =
            await MaterialChannelStore.removeHiddenMaterial(key, materialId);
        if (!cleared) {
          debugPrint(
            'ReadFlow 撤销频道隐藏失败(key=$key, materialId=$materialId):'
            '已保存,但重进频道可能仍被过滤',
          );
        }
      }
      await _loadMine(showLoading: false);
      if (!mounted) return;
      setState(() {
        item.saved = true;
        _savedIds.add('$materialId');
        _hiddenIds.remove('$materialId');
        _removed.remove(materialId);
      });
      _snack('已保存到「我的」,可以在那里离线读、改中文名、删除。');
    } catch (e) {
      if (mounted) _snack('保存失败:$e');
    } finally {
      if (mounted) setState(() => _busyUrl = null);
    }
  }

  /// 打开原文 / PDF（系统浏览器兜底：抓不到正文的结果也必须能点动）
  Future<void> _openOriginal(_ChannelItem item) async {
    if (item.url.trim().isEmpty) return;
    final ok = await launchExternalUrl(item.url);
    if (!ok && mounted) {
      _snack('这个链接打不开,可以换一篇或稍后再试。');
    }
  }

  // ═══════════════════════════════════════════════════════════════════
  // 我的：打开 / 编辑 / 移除 / 删除
  // ═══════════════════════════════════════════════════════════════════

  Future<void> _openMine(ShelfItem item) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MaterialReaderScreen(materialId: item.id),
      ),
    );
    if (mounted) await _loadMine(showLoading: false);
  }

  /// 长按 / 点「⋯」都走同一个管理面板（Rf 底部 sheet，与全 App 交互一致）。
  Future<void> _showMineActions(ShelfItem item) async {
    final title = item.titleCn.isNotEmpty ? item.titleCn : item.title;
    final action = await showRfSheet<String>(
      context: context,
      title: title,
      subtitle: '管理这份频道材料',
      body: (ctx) => Column(
        children: <Widget>[
          RfListRow(
            title: '打开阅读',
            icon: Icons.menu_book_rounded,
            tintIndex: 1,
            onTap: () => Navigator.pop(ctx, 'open'),
          ),
          RfListRow(
            title: '编辑中文标题',
            icon: Icons.drive_file_rename_outline_rounded,
            tintIndex: 0,
            onTap: () => Navigator.pop(ctx, 'rename'),
          ),
          RfListRow(
            title: '从本频道移除',
            subtitle: '材料保留在材料库,重进也不会再出现',
            icon: Icons.bookmark_remove_outlined,
            tintIndex: 2,
            onTap: () => Navigator.pop(ctx, 'remove'),
          ),
          RfListRow(
            title: '删除材料(不可恢复)',
            subtitle: '正文、阅读进度和译文会一起删除',
            icon: Icons.delete_outline_rounded,
            tintIndex: 3,
            last: true,
            onTap: () => Navigator.pop(ctx, 'delete'),
          ),
        ],
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'open') {
      await _openMine(item);
    } else if (action == 'rename') {
      await _renameMine(item);
    } else if (action == 'remove') {
      await _removeFromChannel(item);
    } else if (action == 'delete') {
      await _deleteMine(item);
    }
  }

  Future<void> _renameMine(ShelfItem item) async {
    final controller = TextEditingController(
      text: item.titleCn.isNotEmpty ? item.titleCn : item.title,
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('编辑中文标题'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: '给这篇材料起个中文名(方便在列表里认出来)',
            isDense: true,
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    final text = controller.text.trim();
    controller.dispose();
    if (ok != true || text.isEmpty) return;
    final updated = await DatabaseService.setMaterialTitleCn(item.id, text);
    if (!updated) {
      if (mounted) _snack('改标题失败:数据库没写进去,请重试');
      return;
    }
    if (!mounted) return;
    await _loadMine(showLoading: false);
    _snack('标题已更新');
  }

  /// 从频道移除：只删"保存关系" + 记频道级移除表，材料本体/阅读进度都不动。
  Future<void> _removeFromChannel(ShelfItem item) async {
    var unlinked = true;
    for (final key in _mineStoreKeys) {
      final ok = await MaterialChannelStore.removeSavedMaterial(key, item.id);
      unlinked = ok && unlinked;
    }
    final hidden =
        await MaterialChannelStore.addHiddenMaterial(_mineStoreId, item.id);
    if (!unlinked || !hidden) {
      if (mounted) _snack('移除失败:本地存储写入出错,请重试');
      return;
    }
    if (!mounted) return;
    setState(() {
      _savedIds.remove('${item.id}');
      _hiddenIds.add('${item.id}');
      _removed.add(item.id);
      _mine = _mine.where((entry) => entry.id != item.id).toList();
      _markUnsavedInDiscovery(item.id);
    });
    showFeedbackSnack(context, '已从本频道移除(材料仍在材料库,重进也不会再出现)');
  }

  Future<void> _deleteMine(ShelfItem item) async {
    final title = item.titleCn.isNotEmpty ? item.titleCn : item.title;
    final ok = await confirmDestructive(
      context,
      title: '删除这份材料?',
      message: '「$title」的正文、阅读进度和译文会一起删除,不能恢复。',
    );
    if (!ok || !mounted) return;
    final deleted = await DatabaseService.deleteMaterial(item.id);
    if (deleted < 0) {
      if (mounted) _snack('删除失败:数据库操作出错,材料还在,请重试');
      return;
    }
    for (final key in _mineStoreKeys) {
      await MaterialChannelStore.removeSavedMaterial(key, item.id);
    }
    if (!mounted) return;
    setState(() {
      _savedIds.remove('${item.id}');
      _removed.add(item.id);
      _mine = _mine.where((entry) => entry.id != item.id).toList();
      _markUnsavedInDiscovery(item.id);
    });
    showFeedbackSnack(context, '已删除');
  }

  /// 材料被移出频道/删除后,把发现 Tab 里对应卡片的"已在我的"状态回退。
  void _markUnsavedInDiscovery(int materialId) {
    for (final discoveryItem in _items) {
      if (discoveryItem.materialId == materialId) discoveryItem.saved = false;
    }
  }

  // ═══════════════════════════════════════════════════════════════════
  // 子分类 / 需求设置
  // ═══════════════════════════════════════════════════════════════════

  /// 子分类胶囊是否锁住：
  /// - 按方向找（v2.40）：**永不锁**（刷新中也能改范围；旧请求回来由
  ///   `_searchEpoch` 丢弃 —— brief：自动更新中改子分类 → 丢弃旧频道结果）；
  /// - 按需求（v2.39）：手动检索中锁（防花钱搜旧频道），后台自动更新时允许改。
  bool get _subtopeLocked =>
      _isDirection ? false : (_running && _runKind != _RunKind.auto);

  void _toggleSubtopic(String id) {
    if (_subtopeLocked) return;
    setState(() {
      if (!_selected.remove(id)) _selected.add(id);
    });
    unawaited(_reloadAll());
  }

  void _clearSelection() {
    if (_subtopeLocked || _selected.isEmpty) return;
    setState(() => _selected.clear());
    unawaited(_reloadAll());
  }

  /// 按需求方向：去「设置需求」页改需求（难度/形式/目标），回来重读。
  Future<void> _openNeedSettings() async {
    if (_subtopeLocked) return;
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => const MaterialBrowseScreen(
          direction: MaterialDirection.need,
          settingsOnly: true,
        ),
      ),
    );
    if (!mounted) return;
    _refreshPrefsAndNeed();
    await _reloadAll();
    if (saved == true) _snack('需求已保存:全 App 的材料会按它排序/推荐');
  }

  // ═══════════════════════════════════════════════════════════════════
  // 刷新：顶部按钮 / 下拉 / 到上限替换
  // ═══════════════════════════════════════════════════════════════════

  Future<void> _onHeaderRefresh() async {
    if (_running) {
      // 进行中：不做第二次刷新，但给一句可见反馈（L5）
      if (_isDirection) {
        _snack('公开源正在更新，稍等片刻…');
      } else if (_runKind == _RunKind.auto) {
        _snack('上次结果已过期,正在后台更新,稍等片刻…');
      }
      return;
    }
    if (_tab.index == 1) {
      await _loadMine();
      return;
    }
    if (_isDirection) {
      // 按方向找：刷新 = 重新拉公开源（免费）；仅已配官方 Key 时轻确认是否
      // 加 AI 全网选材（付费，默认绝不静默调用）。
      await _onDirectionRefreshRequested();
      return;
    }
    // 结果已到快照上限：走"重新找一批（替换）"，避免 append 把新结果丢掉还照付费。
    if (_items.length >= MaterialChannelStore.maxSnapshotItems) {
      await _refreshAtCap();
      return;
    }
    // 已有结果时先确认（会重新调官方搜索、可能计费）；没有结果直接找。
    if (_items.isNotEmpty) {
      final confirmed = await _confirmPaidResearch();
      if (!confirmed || !mounted) return;
    }
    await _runReplace(kind: _RunKind.refresh);
  }

  /// 发现 Tab 下拉刷新 = **真的更新**（v2.39 按需求；v2.40 按方向找）。
  ///
  /// - 按方向找：直接重新拉公开源 feed（免费、不弹付费确认）；进行中不重复
  ///   触发；失败/空结果保留旧结果并如实提示。
  /// - 按需求：已有结果时先按 `_confirmPaidResearch` 的诚实口径确认；空/首次
  ///   直接找；进行中不重复触发；失败/空结果保留旧结果。
  Future<void> _onPullRefresh() async {
    if (_running) {
      if (_isDirection) {
        _snack('公开源正在更新，稍等片刻…');
      } else if (_runKind == _RunKind.auto) {
        _snack('正在后台更新,稍等片刻…');
      }
      return;
    }
    if (_isDirection) {
      await _onDirectionRefreshRequested();
      return;
    }
    if (_items.isNotEmpty) {
      final confirmed = await _confirmPaidResearch();
      if (!confirmed || !mounted) return;
    }
    await _runReplace(kind: _RunKind.refresh);
  }

  /// 方向页手动刷新入口（右上刷新 / 下拉 / 空态「刷新」）。
  ///
  /// - 无 DeepSeek 官方 Key（且非测试注入）：**不弹任何确认**，直接免费拉公开源；
  /// - 已配 Key 且当前有非真题子分类：弹一个轻选择——
  ///   `用 AI 去全网找好文章`（本次最多约 ¥0.03，按成功请求计费）
  ///   / `只用公开源（免费）`；取消/下滑 = 不刷新、不花钱；
  /// - 仅真题子分类：保持现有官方真题搜索刷新逻辑（不提供额外 AI 选项）。
  /// 每次手动刷新都会问，**绝不静默计费**；进页首载/TTL 自动更新/换一批永不跑 AI。
  Future<void> _onDirectionRefreshRequested() async {
    if (_running) {
      _snack('正在更新，稍等片刻…');
      return;
    }
    if (!_aiRefreshAvailable) {
      await _runDirectionRefresh(kind: _RunKind.refresh);
      return;
    }
    final String? choice = await showRfSheet<String>(
      context: context,
      title: '刷新并找好文章',
      subtitle: '可以让 AI 在全网再找几篇高质量文章，也可以只用免费公开源。',
      body: (BuildContext ctx) => Column(
        children: <Widget>[
          RfListRow(
            title: '用 AI 去全网找好文章',
            subtitle:
                '另用官方搜索与抓取，本次最多约 ${directionAiCostLabel(kDirectionAiMaxCostCny)}（按成功请求计费）',
            icon: Icons.auto_awesome_rounded,
            tintIndex: 1,
            onTap: () => Navigator.pop(ctx, 'ai'),
          ),
          RfListRow(
            title: '只用公开源（免费）',
            subtitle: '重新拉公开源的最新文章，不调用付费搜索',
            icon: Icons.refresh_rounded,
            tintIndex: 0,
            last: true,
            onTap: () => Navigator.pop(ctx, 'free'),
          ),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    await _runDirectionRefresh(
      kind: _RunKind.refresh,
      withAi: choice == 'ai',
    );
  }

  /// 「我的」Tab 下拉：只重读本地材料（保持轻量，不联网搜索）。
  Future<void> _onMinePullRefresh() async {
    if (_mineLoading) return;
    await _loadMine(showLoading: false);
  }

  /// 结果已到上限时的"重新找一批"（整批替换，不追加）。
  Future<void> _refreshAtCap() async {
    final confirmed = await showRfConfirm(
      context,
      title: '重新找一批?',
      message: '当前已有 ${_items.length} 条结果,已经到频道上限'
          '(${MaterialChannelStore.maxSnapshotItems} 篇)。\n\n'
          '再找一批会整体替换当前结果(不是追加),这样新结果不会因为超上限被丢掉;'
          '已保存到「我的」的材料不受影响。\n\n'
          '这会重新调用公开源 + DeepSeek 官方搜索(按成功请求计费,模型调用另计)。',
      confirmLabel: '重新找一批',
    );
    if (!confirmed || !mounted) return;
    await _runReplace(kind: _RunKind.refresh);
  }

  /// 发现 Tab 刷新前的付费确认。返回 true = 用户确认重新检索。
  Future<bool> _confirmPaidResearch() async {
    final lastRound = _apiRequests > 0
        ? '上一批累计官方搜索 $_apiRequests 次、约 ${_costCny.toStringAsFixed(3)} 元。'
        : '每次会重新调用公开源 + DeepSeek 官方搜索(按成功请求计费,模型调用另计)。';
    return showRfConfirm(
      context,
      title: '重新检索一批?',
      message: '$lastRound\n\n这会重新检索并可能产生新的费用;'
          '新结果回来前会保留当前结果,失败/没找到也不会清空。',
      confirmLabel: '重新检索',
    );
  }

  // ═══════════════════════════════════════════════════════════════════
  // 构建
  // ═══════════════════════════════════════════════════════════════════

  String _refreshTooltip(int tab) {
    if (tab == 1) return '刷新频道材料';
    if (_isDirection) return '刷新公开源（重新拉 feed）';
    if (_items.length >= MaterialChannelStore.maxSnapshotItems) {
      return '重新找一批（已到上限，会替换当前结果）';
    }
    return '再找一批（重新检索）';
  }

  /// 静态加载态（不放无限转圈：老测试里的 `pumpAndSettle` 会被转圈拖到超时；
  /// 静态图标 + 一句说明同样清楚，且不会在低端机上白烧帧）。
  Widget _loadingHint(String label) {
    final V4Skin s = V4Skin.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: RfGap.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                gradient: RfGlass.tileGradient(s, 1),
                borderRadius: BorderRadius.circular(RfRadius.tile),
              ),
              alignment: Alignment.center,
              child: Icon(
                Icons.hourglass_empty_rounded,
                size: 20,
                color: s.ink,
              ),
            ),
            const SizedBox(height: RfGap.sm),
            Text(label, style: RfType.meta(s)),
          ],
        ),
      ),
    );
  }

  Widget _pageHeader({required int tab}) {
    final bool direction = _isDirection;
    final String title = direction ? _directionScopeTitle : _shortTitle;
    // v2.41 文案：不写"来自 N 个公开源"（AI 全网选材后来源不止目录；用户也不
    // 关心工程来源），只留一句排序口径。
    final String subtitle = direction ? '按质量与发布时间排序' : _def.subtitle;
    return RfPageHeader(
      title: title,
      eyebrow: direction ? '材料中心 · 按方向找' : '材料中心 · 频道',
      subtitle: subtitle,
      showBack: Navigator.of(context).canPop(),
      actions: <Widget>[
        RfHeaderAction(
          icon: Icons.refresh_rounded,
          glass: true,
          tooltip: _refreshTooltip(tab),
          onTap: _onHeaderRefresh,
        ),
      ],
    );
  }

  Widget _tabsAndScope({required int active}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        MaterialChannelTabs(
          index: active,
          onChanged: (int i) {
            if (i != _tab.index) _tab.animateTo(i);
          },
        ),
        const SizedBox(height: RfGap.sm),
        if (widget.direction == MaterialDirection.need)
          MaterialChannelNeedBar(
            summary: _need.summary,
            isEmpty: _need.isEmpty,
            onSettings: _openNeedSettings,
            locked: _subtopeLocked,
          )
        else
          MaterialChannelScopeBar(
            subtopics: _def.subtopics,
            selected: _selected,
            onToggle: _toggleSubtopic,
            onClear: _clearSelection,
            helper: _subtopeLocked
                ? '正在检索中,先不要改子分类…'
                : '可多选 · 不选 = 整个方向',
            locked: _subtopeLocked,
          ),
        if (_isDirection) ...<Widget>[
          const SizedBox(height: RfGap.xs),
          Text(
            '按方向找只看方向，不按你的需求；按需找去「找材料」',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: RfType.metaFaint(V4Skin.of(context)).copyWith(height: 1.45),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool canPop = Navigator.of(context).canPop();
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const RfBackdrop(),
          SafeArea(
            bottom: false,
            child: _loading
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      _pageHeader(tab: _tab.index),
                      Expanded(child: _loadingHint('正在打开频道…')),
                    ],
                  )
                : NotificationListener<ScrollNotification>(
                    onNotification: _onScrollNotification,
                    child: TabBarView(
                      controller: _tab,
                      children: <Widget>[_discoverView(), _mineView()],
                    ),
                  ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: MaterialChannelCollapsedBar(
              visible: !_loading && _collapseT >= 0.6,
              title: _isDirection ? _directionScopeTitle : _scopeSummary(),
              showBack: canPop,
              onBack: () => Navigator.of(context).maybePop(),
              onExpand: _scrollToTop,
              onRefresh: _onHeaderRefresh,
              refreshTooltip: _refreshTooltip(_tab.index),
            ),
          ),
        ],
      ),
    );
  }

  // ── 发现 Tab ────────────────────────────────────────────────────

  Widget _discoverView() {
    return RefreshIndicator(
      onRefresh: _onPullRefresh,
      child: CustomScrollView(
        controller: _discoverScroll,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: <Widget>[
          // 页头是滚动内容的第一块（L1）：下滑时大标题整块滚走，
          // 滚过阈值后由 Positioned 的迷你玻璃条接住范围摘要/改范围/刷新。
          SliverToBoxAdapter(child: _pageHeader(tab: 0)),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
            sliver: SliverList(
              delegate: SliverChildListDelegate(<Widget>[
                _tabsAndScope(active: 0),
                ..._discoverChildren(),
                const SizedBox(height: RfGap.xl),
              ]),
            ),
          ),
        ],
      ),
    );
  }

  /// 自动更新状态行文案（null = 不显示，如快照仍新鲜/已手动刷新）。
  String? _autoStatusText() {
    final at = _updatedAt;
    final age = at == null ? '' : channelSnapshotAgeLabel(at);
    switch (_autoPhase) {
      case _AutoPhase.none:
        return null;
      case _AutoPhase.updating:
        return age.isEmpty ? '正在更新…' : '已过期（$age）· 正在更新…';
      case _AutoPhase.updated:
        return '已更新 · 刚刚';
      case _AutoPhase.failed:
        return age.isEmpty
            ? '更新失败，先看上次结果'
            : '更新失败，先看上次结果（$age）';
    }
  }

  /// 「按方向找」发现列表（v2.40）：元信息卡 → 更新行/错误态 → 当前批 10 张卡 → 空态。
  ///
  /// **只留一套翻批控制**：顶部元信息卡里的「换一批」= 池内下一批（替换当前
  /// 10 条；到最后一页提示可刷新）；删掉底部分页条/「继续找更多」/「还有 N 页」
  /// （池子有限，新文章靠右上刷新；两套翻页控件曾在预览里重复迷惑）。
  List<Widget> _directionChildren(V4Skin s) {
    final children = <Widget>[];
    if (_updatedAt != null || _items.isNotEmpty) {
      children.add(_directionMetaCard(s));
      children.add(const SizedBox(height: RfGap.sm));
    }
    if (_running && _items.isEmpty) {
      children.add(const MaterialDirectionUpdatingCard());
      children.add(const SizedBox(height: RfGap.sm));
    }
    if (_error != null) {
      children.add(_directionErrorState(s));
      children.add(const SizedBox(height: RfGap.sm));
    }
    if (_items.isNotEmpty) {
      final page = materialChannelPageClamp(_page, _items.length);
      final range = materialChannelPageRange(page, _items.length);
      final visible = _items.sublist(range.start, range.end);
      for (var i = 0; i < visible.length; i++) {
        children.add(
          AppStagger(index: i, child: _directionCard(visible[i])),
        );
        children.add(const SizedBox(height: RfGap.sm));
      }
    } else if (!_running && _error == null && _updatedAt != null) {
      children.add(_directionEmptyState(s));
    }
    return children;
  }

  List<Widget> _discoverChildren() {
    final V4Skin s = V4Skin.of(context);
    if (_isDirection) return _directionChildren(s);
    final children = <Widget>[];
    if (_items.isNotEmpty || _updatedAt != null) {
      children.add(_metaCard(s));
      children.add(const SizedBox(height: RfGap.sm));
    }
    if (_running || _events.isNotEmpty) {
      children.add(
        MaterialChannelProcessCard(
          running: _running,
          expanded: _showProcess,
          stepCount: _events.length,
          onToggle: () => setState(() => _showProcess = !_showProcess),
          timeline: SearchTimeline(events: _events, loading: _running),
        ),
      );
      children.add(const SizedBox(height: RfGap.sm));
    }
    if (_error != null) {
      children.add(
        RfErrorState(
          message: '这次检索没成功:${_error!}',
          onRetry: _running ? null : _retryAfterError,
        ),
      );
      children.add(const SizedBox(height: RfGap.sm));
    }
    if (_items.isNotEmpty) {
      final atCap = _items.length >= MaterialChannelStore.maxSnapshotItems;
      final pageCount = materialChannelPageCount(_items.length);
      final page = materialChannelPageClamp(_page, _items.length);
      final slices = _pageGroupSlices(page);
      var stagger = 0;
      for (final slice in slices) {
        children.add(
          MaterialResultGroupHeader(
            label: slice.label,
            visible: slice.items.length,
            total: slice.groupTotal,
          ),
        );
        for (final item in slice.items) {
          children.add(
            AppStagger(index: stagger++, child: _resultCard(item)),
          );
          children.add(const SizedBox(height: RfGap.sm));
        }
      }
      children.add(const SizedBox(height: RfGap.xxs));
      children.add(
        MaterialResultPageBar(
          page: page,
          pageCount: pageCount,
          total: _items.length,
          onGo: _goPage,
        ),
      );
      children.add(const SizedBox(height: RfGap.sm));
      children.add(
        RfSecondaryButton(
          label: _running && _runKind == _RunKind.more
              ? '正在找更多…'
              : atCap
                  ? '结果已到上限(${MaterialChannelStore.maxSnapshotItems} 篇)'
                  : '继续找更多',
          icon: Icons.travel_explore_rounded,
          expand: true,
          height: 44,
          onPressed: _running || atCap ? null : _findMore,
        ),
      );
      if (page < pageCount - 1) {
        children.add(const SizedBox(height: RfGap.xs));
        children.add(
          Center(
            child: Text(
              '还有 ${pageCount - 1 - page} 页',
              style: RfType.metaFaint(s),
            ),
          ),
        );
      }
    } else if (!_running && _error == null) {
      if (_items.isEmpty && _updatedAt != null) {
        children.add(_emptyAfterRun());
      } else {
        children.add(_ranThisSession ? _emptyAfterRun() : _introCard());
      }
    }
    return children;
  }

  /// 结果摘要 + 过期/更新状态 + 说明/花费 + 「换一批 / 恢复已隐藏」。
  Widget _metaCard(V4Skin s) {
    if (_isDirection) return _directionMetaCard(s);
    final buffer = <String>[_ranThisSession ? '本次结果' : '上次结果'];
    if (_updatedAt != null) buffer.add(_fmtDateTime(_updatedAt!));
    buffer.add('${_items.length} 篇');
    if (_items.isNotEmpty) {
      final pageCount = materialChannelPageCount(_items.length);
      if (pageCount > 1) {
        final page = materialChannelPageClamp(_page, _items.length);
        buffer.add('第 ${page + 1}/$pageCount 页');
      }
    }
    final status = _autoStatusText();
    return MaterialChannelMetaCard(
      summary: buffer.join(' · '),
      status: status,
      statusBusy: _autoPhase == _AutoPhase.updating,
      statusFailed: _autoPhase == _AutoPhase.failed,
      updated: _autoPhase == _AutoPhase.updated,
      notes: _notes,
      costLine: _apiRequests > 0
          ? '官方搜索 $_apiRequests 次 · 约 ${_costCny.toStringAsFixed(3)} 元（模型未计）'
          : null,
      hint: _items.isNotEmpty &&
              _items.any((e) => e.content == null && !e.contentUnavailable)
          ? '上次结果只存链接;点「开始读」会补抓正文。'
          : null,
      onSwap: _running ? null : _onSwapTap,
      swapping: _running && _runKind == _RunKind.swap,
      hiddenCount: _hiddenKeys.length,
      // 手动检索中不打断（付费那轮还没回来）；后台自动更新时可以恢复
      onRestoreHidden:
          (_running && _runKind != _RunKind.auto) ? null : _restoreHidden,
    );
  }

  /// 还没找过时的引导卡（整屏唯一 RfHeroCard）。
  Widget _introCard() {
    final channel = _channel;
    final scopeLabel = channel.subtopicIds.isEmpty
        ? '整个方向'
        : '已选 ${channel.subtopicIds.length} 个子分类';
    final intro = widget.direction == MaterialDirection.need
        ? '按你设置的需求去公开源 + DeepSeek 官方搜索里找真实材料;'
            '每条结果都有真实链接,抓到正文的可以直接读、保存到「我的」。'
        : '先在你选的子分类里检索真实材料(公开源 + DeepSeek 官方搜索),'
            '抓到正文后本地算难度;结果按材料类型分组,每页最多 10 条。';
    return MaterialChannelIntroCard(
      scopeLabel: scopeLabel,
      intro: intro,
      queries: channel.queries,
      running: _running,
      onStart: () => _runReplace(kind: _RunKind.refresh),
    );
  }

  /// 找过但没找到可读正文：明确告诉用户下一步（换检索词 / 换子分类）。
  Widget _emptyAfterRun() {
    final hint = _notes.isEmpty
        ? '换个检索方向,或换一个子分类再找。'
        : '${_notes.take(3).join('\n')}\n\n换个检索方向,或换一个子分类再找。';
    return RfEmptyState(
      icon: Icons.travel_explore_outlined,
      title: '这次没找到能读的正文',
      hint: hint,
      action: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          RfSecondaryButton(
            label: '再找一次',
            icon: Icons.refresh_rounded,
            onPressed:
                _running ? null : () => _runReplace(kind: _RunKind.refresh),
          ),
        ],
      ),
    );
  }

  List<MaterialResultGroup<_ChannelItem>> _groupedResults() =>
      groupMaterialResultItems<_ChannelItem>(
        _items,
        kindOf: (item) => item.kind,
        coverageOf: (item) => item.analysis?.knownTokenRatio,
        authorityOf: (item) => item.authority,
        seqOf: (item) => item.seq,
      );

  List<MaterialResultPageSlice<_ChannelItem>> _pageGroupSlices(int page) =>
      materialResultPageSlices<_ChannelItem>(
        _groupedResults(),
        page,
        _items.length,
      );

  Widget _resultCard(_ChannelItem item) {
    final isPdf = MaterialDiscovery.looksLikePdfUrl(item.url);
    final busy = _busyUrl == item.url;
    final canRead = !item.contentUnavailable && !busy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        MaterialResultCard(
          title: item.title,
          url: item.url,
          sourceLabel: item.sourceLabel,
          kind: item.kind,
          snippet: item.snippet,
          imageUrl: item.imageUrl,
          date: item.date,
          fromSearchApi: item.fromSearchApi,
          authority: item.authority,
          coverage: item.analysis?.knownTokenRatio,
          cefr: item.analysis?.cefr ?? '',
          saved: item.saved,
          busy: busy,
          contentUnavailable: item.contentUnavailable,
          pdf: isPdf,
          unavailableHint:
              item.contentUnavailable ? _unavailableHint(item) : null,
          onRead: canRead ? () => _startRead(item) : null,
          onSave: canRead && !item.saved ? () => _saveToMine(item) : null,
          onOpenOriginal: busy ? null : () => _openOriginal(item),
        ),
        _hideItemRow(item),
      ],
    );
  }

  /// 卡片下方的「不感兴趣」一行：否决操作，低调不抢主操作。
  Widget _hideItemRow(_ChannelItem item) {
    final V4Skin s = V4Skin.of(context);
    return Align(
      alignment: Alignment.centerRight,
      child: RfTapScale(
        onTap: () => _hideItem(item),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 4, 6, 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.thumb_down_alt_outlined, size: 13, color: s.inkFaint),
              const SizedBox(width: 4),
              Text('不感兴趣', style: RfType.metaFaint(s)),
            ],
          ),
        ),
      ),
    );
  }

  // ── 我的 Tab ────────────────────────────────────────────────────

  Widget _mineView() {
    return RefreshIndicator(
      onRefresh: _onMinePullRefresh,
      child: CustomScrollView(
        controller: _mineScroll,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: <Widget>[
          SliverToBoxAdapter(child: _pageHeader(tab: 1)),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
            sliver: SliverList(
              delegate: SliverChildListDelegate(<Widget>[
                _tabsAndScope(active: 1),
                ..._mineChildren(),
                const SizedBox(height: RfGap.xl),
              ]),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _mineChildren() {
    final V4Skin s = V4Skin.of(context);
    if (_mineLoading) {
      return <Widget>[_loadingHint('正在读取频道材料…')];
    }
    if (_mineError != null) {
      // P2-2:读失败给错误态 + 重试,不要显示"还没有材料"。
      return <Widget>[
        RfEmptyState(
          icon: Icons.error_outline_rounded,
          title: '频道材料读取失败',
          hint: '$_mineError。你的材料没有丢,重新读一次就好。',
          action: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              RfSecondaryButton(
                label: '重试',
                icon: Icons.refresh_rounded,
                onPressed: () => _loadMine(),
              ),
            ],
          ),
        ),
      ];
    }
    if (_mine.isEmpty) {
      return <Widget>[
        RfEmptyState(
          icon: Icons.bookmark_border_rounded,
          title: '这个频道里还没有材料',
          hint: '在「发现」里找到合适的,点「保存到我的」;'
              '读过的、并且属于这个频道子分类的材料也会自动出现在这里。',
          action: RfPrimaryButton(
            label: '去发现里找',
            icon: Icons.travel_explore_rounded,
            height: 44,
            onPressed: () => _tab.animateTo(0),
          ),
        ),
      ];
    }
    final pageCount = materialChannelPageCount(_mine.length);
    final page = materialChannelPageClamp(_minePage, _mine.length);
    final range = materialChannelPageRange(page, _mine.length);
    final visible = _mine.sublist(range.start, range.end);
    return <Widget>[
      RfSectionTitle(
        title: '频道材料 ${_mine.length} 篇',
        padding: const EdgeInsets.only(top: RfGap.sm, bottom: RfGap.xxs),
        action: RfTertiaryButton(
          label: '去发现里找',
          onPressed: () => _tab.animateTo(0),
        ),
      ),
      Text(
        '按最近更新排序 · 长按卡片可管理',
        style: RfType.metaFaint(s).copyWith(height: 1.45),
      ),
      // QA N2:材料库读取有 300 条上限(DB 层本轮不改)。到上限时**明说**。
      if (_mine.length >= materialChannelMineShelfLimit)
        Padding(
          padding: const EdgeInsets.only(top: RfGap.xxs),
          child: Text(
            '只显示前 $materialChannelMineShelfLimit 篇;更早的到「材料库」看。',
            style: RfType.metaFaint(s).copyWith(height: 1.45),
          ),
        ),
      const SizedBox(height: RfGap.sm),
      for (var i = 0; i < visible.length; i++)
        AppStagger(
          index: i,
          child: Padding(
            padding: const EdgeInsets.only(bottom: RfGap.sm),
            child: GestureDetector(
              onLongPress: () => _showMineActions(visible[i]),
              child: MaterialChannelMineCard(
                item: visible[i],
                saved: _savedIds.contains('${visible[i].id}'),
                onTap: () => _openMine(visible[i]),
                onManage: () => _showMineActions(visible[i]),
                coverImageProvider: widget.debugCoverImageProvider != null &&
                        usableMaterialCoverUrl(visible[i].coverUrl)
                    ? widget.debugCoverImageProvider!(visible[i].coverUrl!)
                    : null,
              ),
            ),
          ),
        ),
      // 只有 1 页时不显示分页条（v2.40：Lead 反馈"只有 1 页还显示第 1/1 页 + 每页 10 条"
      // 是多余控件；多页时才需要上一页/下一页）。
      if (pageCount > 1) ...<Widget>[
        const SizedBox(height: RfGap.xxs),
        MaterialResultPageBar(
          page: page,
          pageCount: pageCount,
          total: _mine.length,
          onGo: _goMinePage,
        ),
      ],
    ];
  }

  /// 抓不到正文时给用户的解释（有具体原因就说原因，没有就退回兜底文案）。
  String _unavailableHint(_ChannelItem item, {bool saving = false}) {
    final reason = (item.contentUnavailableReason ?? '').trim();
    if (reason.isEmpty) {
      return saving
          ? '这篇抓不到正文,暂时不能保存;可以点「打开原文」直接看。'
          : '这篇抓不到正文(常见于 PDF/反爬站点),可以点「打开原文/PDF」直接看。';
    }
    return saving
        ? '这篇不能当正文保存:$reason。可以点「打开原文」直接看。'
        : '这篇不能当正文读:$reason。可以点「打开原文/PDF」直接看。';
  }

  // ── 小工具 ──────────────────────────────────────────────────────

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  static String _two(int value) => value.toString().padLeft(2, '0');

  static String _fmtDateTime(DateTime time) =>
      '${_two(time.month)}-${_two(time.day)} ${_two(time.hour)}:${_two(time.minute)}';
}
