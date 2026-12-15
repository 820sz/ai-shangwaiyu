import 'dart:async';

import 'package:flutter/material.dart';

import '../../config/v4_theme.dart';
import '../../services/database.dart';
import '../../services/external_link.dart';
import '../../services/learner_model_store.dart';
import '../../services/material_daily.dart';
import '../../services/material_daily_cache.dart';
import '../../services/material_daily_pool.dart';
import '../../services/material_hide_ledger.dart';
import '../../services/material_library.dart';
import '../../services/material_need.dart';
import '../../services/material_taxonomy.dart';
import '../../widgets/rf/rf.dart';

import 'find_material_screen.dart';
import 'material_channel_screen.dart';
import 'material_hub/material_hub_header.dart';
import 'material_hub/material_hub_home_view.dart';
import 'material_import_flow.dart';
import 'bookshelf_screen.dart';
import 'material_library_screen.dart';
import 'material_reader_screen.dart';

// 旧版材料中心里仍被「输入首页」与测试共用的公共组件(BandAdviceBanner /
// warmUpWordFrequency)做**选择性再导出** —— 它们与材料中心入口无关,只是历史位置
// 在旧文件里。新首页不重写它们,避免动输入首页与既有测试。
export 'legacy_material_center_screen.dart'
    show BandAdviceBanner, warmUpWordFrequency;

/// 材料中心 v6（v2.39 · 2026-12-16 用户反馈后重设计）。
///
/// 首页只保留：**今日精读(左右切)** + **找材料** + **按题材/按形式/按场景** +
/// **我的书架 / 我的材料库**（+ 隐藏过才出现的「恢复已隐藏」）。
///
/// 数据与排序：所有列表统一走 [MaterialNeed.rank]；今日精读候选池由
/// `services/material_daily.dart` 从 5 个实测可达公开源并发拉取（带发布时间），
/// 书库未读完条目作兜底；当天结果落 Hive 缓存（`material_daily_cache.dart`），
/// 进页面先显示缓存 → 过期/跨天才后台真拉；下拉刷新强制拉；「换一篇」先在池里
/// 轮换，池里没有没看过的条目就强制刷新（同一批时如实提示，不假装换到了新内容）。
class MaterialCenterScreen extends StatefulWidget {
  const MaterialCenterScreen({super.key, this.debugListItems, this.debugNow});

  /// 测试注入：假的公开源列表（不连真网）；null = 真实 `MaterialSourceService`。
  final MaterialDailyListItems? debugListItems;

  /// 测试注入：固定"现在"（TTL / 日期文案确定性）；null = `DateTime.now()`。
  final DateTime Function()? debugNow;

  @override
  State<MaterialCenterScreen> createState() => _MaterialCenterScreenState();
}

class _MaterialCenterScreenState extends State<MaterialCenterScreen> {
  MaterialNeed _need = const MaterialNeed();
  List<ShelfItem> _shelf = const <ShelfItem>[];

  /// 公开源候选（来自缓存或本次拉取；不含书库兜底）。
  List<MaterialHubDaily> _publicItems = const <MaterialHubDaily>[];

  /// 当前展示的今日精读列表（公开源在前 + 书库兜底在后；已剔隐藏/已编排）。
  List<MaterialHubDaily> _daily = const <MaterialHubDaily>[];

  bool _loading = true;
  bool _loadingDaily = false;
  bool _dailyStale = false;
  DateTime? _dailyUpdatedAt;
  int _bookshelfCount = 0;

  /// 「不感兴趣」账本里的键(URL 归一键 / `id:<材料 id>`)。
  Set<String> _hiddenKeys = <String>{};

  /// 本次会话开始时 Hive 里记的"上次首屏"（编排时把上次给过的排后面）。
  Set<String> _lastTopKeys = <String>{};
  bool _lastTopLoaded = false;
  bool _cacheLoaded = false;

  /// 本次会话里已经当过首屏的条目（「换一篇」优先换到没看过的）。
  Set<String> _revealedKeys = <String>{};

  bool _fetching = false;

  /// 0 = 大头部完全展开;1 = 已滚到顶、只留紧凑条
  double _collapseT = 0;

  DateTime _now() => widget.debugNow?.call() ?? DateTime.now();

  MaterialDailyListItems get _listItems =>
      widget.debugListItems ?? defaultMaterialDailyListItems;

  static String _keyOf(MaterialHubDaily d) =>
      materialHideKey(url: d.url, materialId: d.materialId);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  /// 进页面 / 从下级页面返回：重读本地状态（需求 / 书架 / 账本），再走今日精读。
  Future<void> _load() async {
    setState(() => _loading = true);
    await _reloadLocalState();
    if (!mounted) return;
    setState(() => _loading = false);
    await _loadDaily();
  }

  /// 从下级页面返回时用：不闪"正在打开材料中心…"，只静默刷新。
  Future<void> _refreshAfterReturn() async {
    await _reloadLocalState();
    if (!mounted) return;
    await _loadDaily();
  }

  Future<void> _reloadLocalState() async {
    MaterialNeed need = _need;
    List<ShelfItem> shelf = _shelf;
    int books = _bookshelfCount;
    Set<String> hidden = _hiddenKeys;
    try {
      hidden = MaterialHideLedger.hiddenKeys();
      need = MaterialNeed.load();
      shelf = await MaterialLibrary.shelf(limit: 300);
      shelf = need.rank(shelf);
      books = (await DatabaseService.bookshelfItems()).length;
    } catch (_) {
      // 读库失败不阻塞页面:空态里给"去导入/去找"的出口
    }
    if (!mounted) return;
    setState(() {
      _need = need;
      _shelf = shelf;
      _bookshelfCount = books;
      _hiddenKeys = hidden;
    });
  }

  /// 用当前公开源候选 + 书库兜底重排今日精读（剔除隐藏、按天稳定、上次首屏后移）。
  ///
  /// 公开源有结果时书库排后（作"书库"候选）；公开源全失败时书库自然上前。
  /// [preserveTop] = 会话内返回/恢复时保持当前首屏不跳。
  void _applyArrangement({required DateTime now, bool preserveTop = false}) {
    final String? currentTop =
        preserveTop && _daily.isNotEmpty ? _keyOf(_daily.first) : null;
    List<MaterialHubDaily> next = arrangeMaterialDailyPool(
      publicItems: _publicItems,
      shelfItems: buildMaterialDailyShelfCandidates(shelf: _shelf, need: _need),
      day: now,
      hiddenKeys: _hiddenKeys,
      lastTopKeys: _lastTopKeys,
      keyOf: _keyOf,
    );
    if (currentTop != null && currentTop.isNotEmpty) {
      final int i = next.indexWhere((d) => _keyOf(d) == currentTop);
      if (i > 0) {
        final MaterialHubDaily top = next.removeAt(i);
        next.insert(0, top);
      }
    }
    _daily = next;
    if (_daily.isNotEmpty) _revealedKeys.add(_keyOf(_daily.first));
  }

  /// 今日精读主流程：先读当日缓存 → 新鲜就直接显示（不联网）→ 过期/跨天/无缓存
  /// 则先显示旧内容或书架兜底，再后台真拉。`force` = 下拉刷新（必须重新拉）。
  Future<void> _loadDaily({bool force = false}) async {
    if (!_lastTopLoaded) {
      _lastTopLoaded = true;
      _lastTopKeys = MaterialHideLedger.lastDailyTopKeys();
    }
    final DateTime now = _now();
    if (!_cacheLoaded) {
      _cacheLoaded = true;
      final MaterialDailyCache? cache = MaterialDailyStore.read(now: now);
      if (cache != null) {
        _publicItems = cache.items;
        _dailyUpdatedAt = cache.fetchedAt;
        _dailyStale = materialDailyCacheIsStale(cache, now: now);
      }
    }
    final bool hadDaily = _daily.isNotEmpty;
    _applyArrangement(now: now, preserveTop: hadDaily);
    final bool willFetch = force || _publicItems.isEmpty || _dailyStale;
    if (mounted) {
      setState(() {
        _loadingDaily = willFetch;
        _daily = List<MaterialHubDaily>.of(_daily);
      });
    }
    if (!willFetch) {
      await _saveTop();
      return;
    }
    await _fetchDaily(force: force);
  }

  /// 真的去拉公开源：成功后替换公开源候选 + 写缓存 + 更新"更新于"；失败/无结果
  /// **保留旧缓存/旧候选**并标记 stale（不假装成功、不清空）。
  Future<_DailyFetchOutcome> _fetchDaily({required bool force}) async {
    if (_fetching) return const _DailyFetchOutcome(ok: false, newBatch: false);
    _fetching = true;
    if (mounted) setState(() => _loadingDaily = true);
    final DateTime startedAt = _now();
    MaterialDailyFetchResult result;
    try {
      result = await fetchMaterialDailyPool(listItems: _listItems, need: _need);
    } catch (_) {
      result = const MaterialDailyFetchResult.empty();
    }
    _fetching = false;
    if (!mounted) return const _DailyFetchOutcome(ok: false, newBatch: false);
    final List<MaterialHubDaily> beforePublic = _publicItems;
    if (result.hasPublic) {
      final DateTime fetchedAt = _now();
      _publicItems = result.publicItems;
      _dailyUpdatedAt = fetchedAt;
      _dailyStale = false;
      // 写缓存失败不影响展示：下次进页面会重新拉（不假装缓存写成功）
      await MaterialDailyStore.write(
        publicItems: _publicItems,
        fetchedAt: fetchedAt,
        now: startedAt,
      );
      if (!mounted) return const _DailyFetchOutcome(ok: false, newBatch: false);
    } else {
      _dailyStale = true;
    }
    _applyArrangement(now: _now());
    if (mounted) setState(() => _loadingDaily = false);
    if (_daily.isNotEmpty) await _saveTop();
    return _DailyFetchOutcome(
      ok: result.hasPublic,
      newBatch: !materialDailySameBatch(beforePublic, _publicItems),
    );
  }

  Future<void> _saveTop() async {
    if (_daily.isEmpty) return;
    final List<String> keys = <String>[
      for (final MaterialHubDaily d in _daily.take(kMaterialDailyTopCount))
        if (_keyOf(d).isNotEmpty) _keyOf(d),
    ];
    if (keys.isEmpty) return;
    await MaterialHideLedger.saveDailyTop(keys);
  }

  /// 下拉刷新：重读本地状态 + **强制**重新拉公开源（不再只重读本地快照）。
  Future<void> _refresh() async {
    await _reloadLocalState();
    if (!mounted) return;
    final _DailyFetchOutcome outcome = await _fetchDaily(force: true);
    if (!mounted) return;
    if (!outcome.ok) {
      _snack(_daily.isEmpty ? '公开源暂时连不上，书架里也还没有材料' : '更新失败，先看上次结果');
    } else if (outcome.newBatch) {
      _snack('已更新，换上新的一批');
    } else if (_daily.isNotEmpty) {
      _snack('已更新 · 公开源还是这一批，有新文章会换上来');
    }
  }

  /// 「换一篇」：先在池里轮换到本次没用过首屏的条目；池里没有没看过的（或只剩 1 篇）
  /// → 触发强制刷新；拉回来还是同一批 → 换到下一张并如实提示（不能点了没反应）。
  Future<void> _shuffleDaily() async {
    if (_daily.isEmpty) {
      final _DailyFetchOutcome outcome = await _fetchDaily(force: true);
      if (mounted && _daily.isEmpty) {
        _snack(outcome.ok ? '今天公开源还没出新文章，稍后再试' : '公开源暂时连不上，稍后再试');
      }
      return;
    }
    // ① 池里还有本次会话没当过头条的 → 轮换（真换人）
    final int unseen =
        _daily.indexWhere((d) => !_revealedKeys.contains(_keyOf(d)));
    if (unseen > 0) {
      final MaterialHubDaily next = _daily[unseen];
      setState(() {
        _daily = <MaterialHubDaily>[
          next,
          ..._daily.where((d) => !identical(d, next)),
        ];
        _revealedKeys = <String>{..._revealedKeys, _keyOf(next)};
      });
      unawaited(_saveTop());
      if (_dailyStale) unawaited(_fetchDaily(force: true));
      return;
    }
    // ② 池里没有没看过的 → 强制重新拉
    final String beforeTop = _keyOf(_daily.first);
    final _DailyFetchOutcome outcome = await _fetchDaily(force: true);
    if (!mounted) return;
    final String? afterTop = _daily.isEmpty ? null : _keyOf(_daily.first);
    if (outcome.ok && afterTop != null && afterTop != beforeTop) {
      if (!outcome.newBatch) _snack('今天公开源还没出新文章，先看另一篇');
      return;
    }
    // ③ 同一批且首屏没变 → 在当前池里换到下一张（可见变化）+ 如实说明
    if (_daily.length > 1) {
      setState(() {
        _daily = <MaterialHubDaily>[..._daily.sublist(1), _daily.first];
        _revealedKeys = <String>{..._revealedKeys, _keyOf(_daily.first)};
      });
      unawaited(_saveTop());
      _snack(outcome.ok ? '今天公开源还没出新文章，先换一篇别的' : '公开源暂时连不上，先换一篇别的');
      return;
    }
    _snack(outcome.ok ? '今天公开源还没出新文章，稍后再试' : '公开源暂时连不上，稍后再试');
  }

  /// 「不感兴趣」:记账 → 当前列表立刻移除(setState,不用重进页面)。
  Future<void> _hideDaily(MaterialHubDaily d) async {
    final String key = _keyOf(d);
    if (key.isEmpty) {
      _snack('这条没有原文链接,记不成「不感兴趣」');
      return;
    }
    final bool saved = await MaterialHideLedger.hide(key);
    if (!mounted) return;
    setState(() {
      _hiddenKeys = <String>{..._hiddenKeys, key};
      _daily = filterHiddenMaterialItems<MaterialHubDaily>(
        _daily,
        _hiddenKeys,
        _keyOf,
      );
      if (_daily.isNotEmpty) {
        _revealedKeys = <String>{..._revealedKeys, _keyOf(_daily.first)};
      }
    });
    if (!saved) {
      _snack('没能把这条记下来(本地存储写失败),下次它可能还会出现');
      return;
    }
    _snack('已记下:这篇以后不会再推给你');
    unawaited(_saveTop());
  }

  /// 「恢复已隐藏的材料(N 条)」:清空账本并从当前候选池重排首屏（不联网）。
  Future<void> _restoreHidden() async {
    final int cleared = await MaterialHideLedger.clearAll();
    if (!mounted) return;
    setState(() => _hiddenKeys = <String>{});
    _applyArrangement(now: _now(), preserveTop: true);
    if (mounted) setState(() => _daily = List<MaterialHubDaily>.of(_daily));
    if (_daily.isEmpty && !_loadingDaily) unawaited(_loadDaily());
    _snack(cleared > 0 ? '已恢复 $cleared 篇材料的推荐' : '没有需要恢复的材料');
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
      ));
  }

  /// 打开今日精读：书库条目走 `materialId` 进阅读器；公开源用 `d.sourceId`
  /// 构造 `OriginalHit`（不再写死 npr，gutenberg/arxiv 才走对抓取器）。
  Future<void> _openDaily(MaterialHubDaily d) async {
    if (d.materialId != null) {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => MaterialReaderScreen(materialId: d.materialId!),
        ),
      );
    } else if (d.url.isNotEmpty) {
      final hit = materialDailyOpenHit(d);
      if (hit == null) return;
      try {
        await MaterialImportFlow.openHitWithProgress(
          context,
          hit: hit,
          model: LearnerModelStore.load(),
        );
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(const SnackBar(
              content: Text('这篇暂时打不开,换一篇或稍后再试'),
              behavior: SnackBarBehavior.floating,
            ));
        }
      }
    }
    if (mounted) await _refreshAfterReturn();
  }

  void _openDirection(MaterialDirectionDef def) {
    // 方案 2「频道化」(用户 11/05 拍板):四个大分类统一进频道页,
    // 每个频道 = 「发现(真实检索结果) / 我的(可管理材料)」两个 Tab。
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MaterialChannelScreen(direction: def.id),
      ),
    ).then((_) {
      if (mounted) unawaited(_refreshAfterReturn());
    });
  }

  /// 「找材料」(2026-11-06 用户选型 A):并列大卡入口,两条路各自独立页面。
  void _openFindMaterial() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const FindMaterialScreen()),
    ).then((_) {
      if (mounted) unawaited(_refreshAfterReturn());
    });
  }

  void _openLibrary() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const MaterialLibraryScreen()),
    ).then((_) {
      if (mounted) unawaited(_refreshAfterReturn());
    });
  }

  void _openBookshelf() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const BookshelfScreen()),
    ).then((_) {
      if (mounted) unawaited(_refreshAfterReturn());
    });
  }

  Future<void> _openImport() async {
    await MaterialImportFlow.run(context, model: LearnerModelStore.load());
    if (mounted) await _refreshAfterReturn();
  }

  void _onScrollOffset(double px) {
    final double t = (px / 120).clamp(0.0, 1.0);
    if ((t - _collapseT).abs() > 0.02 && mounted) {
      setState(() => _collapseT = t);
    }
  }

  @override
  Widget build(BuildContext context) {
    final V4Skin skin = V4Skin.of(context);
    final DateTime now = _now();
    final Widget header = MaterialHubHeader(
      need: _need,
      now: now,
      onBack: () => Navigator.maybePop(context),
      onOpenNeed: _openFindMaterial,
      onImport: _openImport,
    );
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const RfBackdrop(),
          SafeArea(
            bottom: false,
            child: _loading
                ? ListView(
                    padding: EdgeInsets.zero,
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: <Widget>[
                      header,
                      const RfLoading(label: '正在打开材料中心…'),
                    ],
                  )
                : RefreshIndicator(
                    color: skin.accent,
                    backgroundColor: skin.surface,
                    onRefresh: _refresh,
                    child: MaterialHubHomeView(
                      header: header,
                      daily: _daily,
                      need: _need,
                      libraryCount: _shelf.length,
                      bookshelfCount: _bookshelfCount,
                      loadingDaily: _loadingDaily,
                      updatedAt: _dailyUpdatedAt,
                      dailyStale: _dailyStale,
                      now: now,
                      onScrollOffset: _onScrollOffset,
                      onOpenDaily: _openDaily,
                      onOpenOriginal: (d) async {
                        if (d.url.isEmpty) return;
                        final bool ok = await launchExternalUrl(d.url);
                        if (!ok) {
                          if (!mounted) return;
                          ScaffoldMessenger.of(this.context)
                            ..hideCurrentSnackBar()
                            ..showSnackBar(const SnackBar(
                              content: Text('打不开这篇的原文链接,可以点卡片进软件内阅读'),
                              behavior: SnackBarBehavior.floating,
                            ));
                        }
                      },
                      onShuffleDaily: () {
                        unawaited(_shuffleDaily());
                      },
                      onHideDaily: _hideDaily,
                      hiddenCount: _hiddenKeys.length,
                      onRestoreHidden: _restoreHidden,
                      onOpenNeed: _openFindMaterial,
                      onOpenDirection: _openDirection,
                      onOpenLibrary: _openLibrary,
                      onOpenBookshelf: _openBookshelf,
                    ),
                  ),
          ),
          // 下滑后的迷你玻璃条：接住「材料中心」标题 + 两个动作
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: MaterialHubCompactBar(
              visible: _collapseT >= 0.6,
              onBack: () => Navigator.maybePop(context),
              onOpenNeed: _openFindMaterial,
              onImport: _openImport,
            ),
          ),
        ],
      ),
    );
  }
}

/// `_fetchDaily` 的结果：`ok` = 拿到公开源结果；`newBatch` = 公开源候选换了新一批。
class _DailyFetchOutcome {
  final bool ok;
  final bool newBatch;

  const _DailyFetchOutcome({required this.ok, required this.newBatch});
}
