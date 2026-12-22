/// 听力频道主体(v2.33 起;v2.35 补 刷新/筛选/搜索/其它源;v2.38 补可达性优先)。
///
/// 为什么是 body 而不是独立页:输入 = 读 + 听,两者是同一件事的两种输入方式,
/// 顶部一个分段切换就够;多一层页面只会多一次点击(用户 12-12 抱怨过入口冗余)。
///
/// v2.38 用户反馈两条:
/// 1. **「部分板块一直打不开」→ 优先展示能打开的**：进页面先渲染列表(不阻塞首屏),
///    同时对 6 个源各做一次轻量探测(并发、6s、结果记 24h)，探完把能打开的排前面，
///    打不开的**折叠**进「可能打不开的源（展开）」一节 —— **不删**，用户网络可能变了；
/// 2. **「刷新没用，还是那批材料」**：刷新 = 绕过本地快照 + 绕开源站缓存 +
///    排除本会话已展示过的集(换一批)；换不到就如实说，失败保留旧列表。
///
/// 版权边界:只用订阅源自带的音频地址,界面显示来源与"NPR/BBC/TED 版权归各自所有,
/// 仅限个人学习收听"口径,不内置音频、不再分发。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../config/v4_theme.dart';
import '../../../widgets/big_fish_mascot.dart';
import '../../../services/listening/listening_catalog.dart';
import '../../../services/listening/listening_probe.dart';
import '../../../services/listening/listening_reachability.dart';
import '../../../services/listening/listening_source.dart';
import '../../../services/listening/listening_store.dart';
import '../../../widgets/rf/rf.dart';
import 'listening_episode_row.dart';
import 'listening_player_screen.dart';
import 'listening_read_button.dart';
import 'listening_source_sheet.dart';

/// 频道页的难度筛选(按源难度档,不是单集:源才有稳定难度口径)
enum ListeningLevelFilter {
  all('全部'),
  easy('入门'),
  medium('适中'),
  hard('偏难');

  const ListeningLevelFilter(this.label);

  final String label;

  /// 这个源的难度档是否命中筛选
  bool matches(int level) {
    switch (this) {
      case ListeningLevelFilter.all:
        return true;
      case ListeningLevelFilter.easy:
        return level <= 2;
      case ListeningLevelFilter.medium:
        return level == 3;
      case ListeningLevelFilter.hard:
        return level >= 4;
    }
  }
}

class ListeningHomeBody extends StatefulWidget {
  const ListeningHomeBody({super.key});

  @override
  State<ListeningHomeBody> createState() => _ListeningHomeBodyState();
}

class _ListeningHomeBodyState extends State<ListeningHomeBody> {
  /// 每个源只拉一次(重试按钮复用同一个 future,避免连点打爆对方服务器)
  final Map<String, Future<ListeningFeedPage>> _feeds =
      <String, Future<ListeningFeedPage>>{};

  /// 本会话里这个源**已经展示过**的集(刷新时据此"换一批")
  final Map<String, List<ListeningEpisode>> _lastBatch =
      <String, List<ListeningEpisode>>{};

  /// 探测结论（sourceId → 能不能打开）；空 = 还没探完，先按注册表结论渲染
  Map<String, bool> _reach = <String, bool>{};
  bool _probing = false;
  bool _blockedExpanded = false;
  String? _refreshNote;

  /// 搜索词:先过滤源;打开源后继续过滤单集标题
  String _query = '';
  ListeningLevelFilter _levelFilter = ListeningLevelFilter.all;

  ListeningProgress? _progress;
  List<ListeningEpisode> _savedList = const <ListeningEpisode>[];

  @override
  void initState() {
    super.initState();
    _refreshLocal();
    // 不 await：先渲染首屏，探测结果回来了再重排（BRIEF 第 3 条第 4 点）
    _probeSources();
  }

  void _refreshLocal() {
    setState(() {
      _progress = ListeningStore.latestUnfinished();
      _savedList = ListeningStore.saved();
    });
  }

  /// 探测 6 个源的可达性（并发、各 6s、24h 复用）
  Future<void> _probeSources({bool force = false}) async {
    if (_probing) return;
    setState(() => _probing = true);
    final Map<String, bool> reach = await ListeningReachability.probeAll(
      ListeningSources.all(),
      force: force,
    );
    if (!mounted) return;
    setState(() {
      _reach = reach;
      _probing = false;
    });
  }

  /// 刷新：绕过本地快照 + 重新探测（能打开的会排到前面）
  Future<void> _refreshAll() async {
    if (_probing) return;
    setState(() {
      _feeds.clear(); // 本地快照作废：下次打开源重新拉（并带 no-cache）
      _refreshNote = null;
      _probing = true;
    });
    final List<ListeningSource> all = ListeningSources.all();
    final Map<String, bool> reach =
        await ListeningReachability.probeAll(all, force: true);
    if (!mounted) return;
    final int open =
        ListeningReachability.split(sources: all, reach: reach).open.length;
    final String snack = '已刷新：$open / ${all.length} 个源能打开'
        '（能打开的排前面；打不开的收在下面一节，没删）';
    setState(() {
      _reach = reach;
      _probing = false;
      // 页面上留一条可见的结论（不只靠会消失的 snackbar）
      _refreshNote = '刷新完成：$open / ${all.length} 个源能打开，列表已按"能打开的优先"重排';
    });
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(snack)));
  }

  /// 首次打开某源：拉一次列表，并记为本会话"已展示过的集"
  Future<ListeningFeedPage> _loadFirstBatch(ListeningSource source) async {
    final List<ListeningEpisode> eps = await ListeningCatalog.fetch(source);
    _lastBatch[source.id] = eps;
    return ListeningFeedPage(episodes: eps);
  }

  /// 刷新某源 = **换一批**（不是把同一批重新排一遍）
  Future<ListeningFeedPage> _loadFreshBatch(ListeningSource source) async {
    _feeds.remove(source.id);
    final List<ListeningEpisode> shown =
        _lastBatch[source.id] ?? const <ListeningEpisode>[];
    final Set<String> shownIds =
        shown.map((ListeningEpisode e) => e.id).toSet();
    try {
      // 绕开源站缓存 + 多要一倍条目，才有"下 30 集"可换
      final List<ListeningEpisode> all = await ListeningCatalog.fetch(
        source,
        forceRefresh: true,
        limit: 60,
      );
      final List<ListeningEpisode> fresh =
          ListeningCatalog.unseen(all, shownIds);
      if (fresh.isEmpty) {
        // 换不到就如实说，不假装刷新成功
        return ListeningFeedPage(
          episodes: shown.isEmpty ? all : shown,
          note: '这一源暂时没有新的一集（源站返回的还是这些）；'
              '过一会儿再刷新,或换个源',
        );
      }
      _lastBatch[source.id] = fresh;
      final ListeningFeedPage page =
          ListeningFeedPage(episodes: fresh, note: _freshNote(fresh), fresh: true);
      _feeds[source.id] = Future<ListeningFeedPage>.value(page);
      return page;
    } catch (e) {
      // 失败保留旧列表（BRIEF 第 2 条）
      return ListeningFeedPage(
        episodes: shown,
        note: '刷新失败：${'$e'.replaceFirst('Exception: ', '')}；下面的列表保持原样',
      );
    }
  }

  static String _freshNote(List<ListeningEpisode> fresh) =>
      '换了一批：${fresh.length} 集这次新出现的（上次看的已收起来）';

  Future<ListeningFeedPage> _feedOf(
    ListeningSource source, {
    bool force = false,
  }) {
    if (force) return _loadFreshBatch(source);
    return _feeds[source.id] ??= _loadFirstBatch(source);
  }

  void _openPlayer(
    ListeningSource source,
    List<ListeningEpisode> episodes,
    int index,
  ) {
    Navigator.of(context)
        .push(
          MaterialPageRoute<void>(
            builder: (_) => ListeningPlayerScreen(
              episode: episodes[index],
              sourceLabel: source.label,
              playlist: episodes,
              initialIndex: index,
            ),
          ),
        )
        .then((_) => _refreshLocal());
  }

  /// 源是否命中搜索词(名字 / 说明 / 主题)
  bool _sourceMatches(ListeningSource source) {
    if (!_levelFilter.matches(source.level)) return false;
    final String q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return source.label.toLowerCase().contains(q) ||
        source.description.toLowerCase().contains(q) ||
        source.topics.any((String t) => t.toLowerCase().contains(q));
  }

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final List<ListeningSource> sources =
        ListeningSources.all().where(_sourceMatches).toList();
    final ({List<ListeningSource> open, List<ListeningSource> blocked}) split =
        ListeningReachability.split(sources: sources, reach: _reach);
    final List<ListeningSource> openSources = split.open;
    final List<ListeningSource> blockedSources = split.blocked;
    final ListeningEpisode? resume = _progress?.toEpisode();
    final ListeningSource? resumeSource =
        resume == null ? null : ListeningSources.byId(resume.sourceId);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (resume != null && resumeSource != null) ...<Widget>[
          RfCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    // v2.41:与播放页同一份大图缓存 → 听过/抓过的集这里直接出小图
                    ListeningEpisodeThumb(
                      episode: resume,
                      size: 56,
                      tintIndex: 1,
                    ),
                    const SizedBox(width: RfGap.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text('继续听', style: RfType.badgeAccent(s)),
                          const SizedBox(height: RfGap.xxs),
                          Text(
                            _progress!.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: RfType.cardTitle(s),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${resumeSource.label} · 已听 ${AudioDuration.text(_progress!.position)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: RfType.meta(s),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: RfGap.sm),
                RfPrimaryButton(
                  label: '接着听',
                  height: 44,
                  icon: Icons.play_arrow_rounded,
                  onPressed: () =>
                      _openPlayer(resumeSource, <ListeningEpisode>[resume], 0),
                ),
              ],
            ),
          ),
          const SizedBox(height: RfGap.xs),
        ],
        const RfSectionTitle(
          index: '01',
          title: '选一个源',
          action: BigFishSectionPeek(height: 34),
        ),
        // 搜索 + 刷新:一行工具栏;刷新是"绕过缓存重新拉 + 重新探测"
        RfCard(
          padding: const EdgeInsets.fromLTRB(RfGap.md, RfGap.xs, RfGap.xs, RfGap.xs),
          child: Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  onChanged: (String v) => setState(() => _query = v),
                  textInputAction: TextInputAction.search,
                  decoration: const InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    icon: Icon(Icons.search_rounded, size: 18),
                    hintText: '搜源名 / 关键词',
                  ),
                ),
              ),
              RfHeaderAction(
                icon: Icons.refresh_rounded,
                tooltip: '刷新(绕过缓存)',
                onTap: _refreshAll,
              ),
            ],
          ),
        ),
        const SizedBox(height: RfGap.xs),
        // 难度筛选 chips:按源的难度档(入门 / 适中 / 偏难)
        Wrap(
          spacing: RfGap.xs,
          runSpacing: RfGap.xxs,
          children: <Widget>[
            for (final ListeningLevelFilter f in ListeningLevelFilter.values)
              RfPillButton(
                label: f.label,
                selected: _levelFilter == f,
                onTap: () => setState(() => _levelFilter = f),
              ),
          ],
        ),
        // 探测中的细进度条：不阻塞首屏，但用户能看见"它在重排"
        if (_probing)
          Padding(
            padding: const EdgeInsets.only(top: RfGap.xs),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                minHeight: 2,
                color: s.accent,
                backgroundColor: s.inkFaint.withValues(alpha: 0.15),
              ),
            ),
          ),
        if (_refreshNote != null)
          Padding(
            padding: const EdgeInsets.only(top: RfGap.xs),
            child: RfNotice(icon: Icons.refresh_rounded, text: _refreshNote!),
          ),
        const SizedBox(height: RfGap.xs),
        if (sources.isEmpty)
          _buildEmptySources(s)
        else ...<Widget>[
          RfCard(
            padding:
                const EdgeInsets.symmetric(horizontal: RfGap.md, vertical: 2),
            child: Column(
              children: <Widget>[
                for (int i = 0; i < openSources.length; i++)
                  _sourceRow(openSources[i], i,
                      last: i == openSources.length - 1),
              ],
            ),
          ),
          if (blockedSources.isNotEmpty) ...<Widget>[
            const SizedBox(height: RfGap.xs),
            RfCard(
              padding: const EdgeInsets.symmetric(
                  horizontal: RfGap.md, vertical: 2),
              child: Column(
                children: <Widget>[
                  RfListRow(
                    title: '可能打不开的源（${blockedSources.length}）',
                    subtitle: _blockedExpanded
                        ? '点一下收起'
                        : '点开展开 · 不删除',
                    icon: Icons.wifi_off_rounded,
                    tintIndex: 0,
                    showChevron: !_blockedExpanded,
                    last: !_blockedExpanded,
                    onTap: () => setState(
                        () => _blockedExpanded = !_blockedExpanded),
                  ),
                  if (_blockedExpanded)
                    for (int i = 0; i < blockedSources.length; i++)
                      _sourceRow(blockedSources[i], i,
                          last: i == blockedSources.length - 1),
                ],
              ),
            ),
            const Padding(
              padding: EdgeInsets.only(top: RfGap.xs),
              child: RfNotice(
                icon: Icons.wifi_off_rounded,
                text: '这些源在当前网络可能打不开（实测超时/连不上）：已收起，点开照样能试；'
                    '打不开就换一个源，或用「添加 RSS」。',
              ),
            ),
          ],
        ],
        const RfSectionTitle(index: '02', title: '其它源'),
        RfCard(
          padding: const EdgeInsets.symmetric(horizontal: RfGap.md, vertical: 2),
          child: Column(
            children: <Widget>[
              RfListRow(
                title: '添加 RSS',
                subtitle: '把自己的播客订阅放进来(公开 feed 地址)',
                icon: Icons.add_link_rounded,
                tintIndex: 3,
                onTap: _addRss,
              ),
              RfListRow(
                title: '刷新全部源',
                subtitle: '绕过缓存重新拉取 + 重新探测哪些源能打开',
                icon: Icons.refresh_rounded,
                tintIndex: 2,
                onTap: _refreshAll,
              ),
              RfListRow(
                title: '清除「可能打不开」标记',
                subtitle: ListeningBadDomains.all().isEmpty
                    ? '当前没有失败域名记录'
                    : '已记录 ${ListeningBadDomains.all().length} 个失败域名',
                icon: Icons.cleaning_services_rounded,
                tintIndex: 1,
                showChevron: false,
                last: true,
                onTap: ListeningBadDomains.all().isEmpty
                    ? null
                    : () async {
                        // 先拿好 messenger：await 之后不再碰 context
                        final ScaffoldMessengerState messenger =
                            ScaffoldMessenger.of(context);
                        await ListeningBadDomains.clear();
                        if (!mounted) return;
                        setState(() {});
                        messenger.showSnackBar(
                          const SnackBar(content: Text('已清除失败域名标记')),
                        );
                      },
              ),
            ],
          ),
        ),
        const RfSectionTitle(index: '03', title: '我的听力'),
        RfCard(
          padding: const EdgeInsets.symmetric(horizontal: RfGap.md, vertical: 2),
          child: Column(
            children: <Widget>[
              RfListRow(
                title: '收藏的集',
                subtitle: _savedList.isEmpty
                    ? '还没有收藏:在播放页点「收藏」'
                    : '已收藏 ${_savedList.length} 集',
                icon: Icons.bookmark_border_rounded,
                tintIndex: 1,
                trailingText: '${_savedList.length}',
                onTap: _savedList.isEmpty ? null : _showSaved,
                showChevron: _savedList.isNotEmpty,
              ),
              RfListRow(
                title: '听完的集',
                subtitle: ListeningStore.finishedCount() == 0
                    ? '还没有听完的集'
                    : '累计 ${ListeningStore.finishedCount()} 集 · 进度自动记住',
                icon: Icons.task_alt_rounded,
                tintIndex: 2,
                trailingText: '${ListeningStore.finishedCount()}',
                last: true,
                showChevron: false,
              ),
            ],
          ),
        ),
        const SizedBox(height: RfGap.sm),
        const RfNotice(
          text: '音频来自各播客公开发布的订阅源(enclosure),版权归 NPR / TED / BBC 等各自所有;'
              '本应用只做播放与练习,不下载、不再分发。',
          icon: Icons.copyright_rounded,
        ),
      ],
    );
  }

  /// 一行源（能打开的列表与折叠区共用同一个写法）
  Widget _sourceRow(ListeningSource source, int index, {required bool last}) {
    final V4Skin s = V4Skin.of(context);
    final bool maybeBlocked =
        source.reach == ListeningReach.maybeBlocked && _reach[source.id] != true;
    return RfListRow(
      title: source.label,
      subtitle: source.description,
      icon: Icons.headphones_rounded,
      tintIndex: index % 4,
      // 难度 + "可能打不开"都收在右侧：副标只留一句短说明，
      // 不然 320 宽的小屏上副标会被截成半句（用户原话是"挤"）。
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (maybeBlocked) ...<Widget>[
            Icon(Icons.wifi_off_rounded, size: 14, color: s.inkFaint),
            const SizedBox(width: 4),
          ],
          RfTag(label: ListeningCatalog.levelLabel(source.level)),
        ],
      ),
      onTap: () => _openSource(source),
      last: last,
    );
  }

  Widget _buildEmptySources(V4Skin s) => RfCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              _query.trim().isEmpty ? '这个难度档还没有预置源' : '没有匹配「$_query」的源',
              style: RfType.cardTitle(s),
            ),
            const SizedBox(height: 4),
            Text(
              '换个关键词 / 换成「全部」;也可以把别的播客 RSS 加进来。',
              style: RfType.meta(s),
            ),
            const SizedBox(height: RfGap.sm),
            RfSecondaryButton(
              label: '清空筛选',
              icon: Icons.filter_alt_off_rounded,
              expand: true,
              onPressed: () => setState(() {
                _query = '';
                _levelFilter = ListeningLevelFilter.all;
              }),
            ),
          ],
        ),
      );

// ── 源 → 单集列表（底部弹层） ────────────────────────────────────────

  Future<void> _openSource(ListeningSource source) async {
    await showRfSheet<void>(
      context: context,
      title: source.label,
      subtitle: <String>[
        ListeningCatalog.levelDetail(source.level),
        if (_reach[source.id] == false)
          '当前网络探测不到这个源,打不开就换一个'
        else if (source.reach == ListeningReach.maybeBlocked)
          '当前网络可能打不开,打不开就换一个'
        else
          '公开播客订阅 · 个人学习收听',
      ].join('\n'),
      // 自己带滚动 + 下拉刷新（弹层默认的 SingleChildScrollView 包不了 RefreshIndicator）
      scrollable: false,
      expand: true,
      body: (BuildContext ctx) => ListeningSourceSheetBody(
        source: source,
        initialQuery: _query,
        load: ({bool force = false}) => _feedOf(source, force: force),
        onPlay: (List<ListeningEpisode> episodes, int index) {
          Navigator.of(ctx).pop();
          _openPlayer(source, episodes, index);
        },
      ),
    );
  }

  Future<void> _showSaved() async {
    await showRfSheet<void>(
      context: context,
      title: '收藏的集',
      body: (BuildContext ctx) => Column(
        children: <Widget>[
          for (int i = 0; i < _savedList.length; i++) _savedRow(ctx, i),
        ],
      ),
    );
  }

  /// 收藏弹层的一行：点行听播放页，点「读稿」进阅读器（v2.42）。
  /// 每行都有读稿入口；没有稿时由按钮提示并「去播放页」。
  Widget _savedRow(BuildContext sheetCtx, int i) {
    final ListeningEpisode ep = _savedList[i];
    final ListeningSource src = ListeningSources.byId(ep.sourceId) ??
        const ListeningSource(
          id: '',
          label: '我的订阅',
          feedUrl: '',
          description: '',
          license: '',
        );
    final String label = ListeningSources.byId(ep.sourceId)?.label ?? '我的订阅';
    final String subtitle = ListeningBadDomains.contains(ep.audioUrl)
        ? '$label · 可能打不开'
        : label;
    return ListeningEpisodeRow(
      episode: ep,
      subtitle: subtitle,
      tintIndex: i % 4,
      trailing: ListeningReadButton(
        key: listeningReadButtonKey(ep.id),
        episode: ep,
        sourceLabel: src.label,
        onNeedPlayer: () {
          Navigator.of(sheetCtx).pop();
          _openPlayer(src, <ListeningEpisode>[ep], 0);
        },
      ),
      onTap: () {
        Navigator.of(sheetCtx).pop();
        _openPlayer(src, <ListeningEpisode>[ep], 0);
      },
      last: i == _savedList.length - 1,
    );
  }

  // ── 添加 RSS ────────────────────────────────────────────────────────

  Future<void> _addRss() async {
    final TextEditingController ctrl = TextEditingController();
    await showRfSheet<void>(
      context: context,
      title: '添加订阅源',
      subtitle: '只支持公开发布的 RSS/Atom 地址（https://…）',
      primaryLabel: '添加',
      body: (BuildContext ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          TextField(
            controller: ctrl,
            autofocus: true,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              hintText: 'https://example.com/podcast.xml',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: RfGap.xs),
          Text(
            '提示：不是所有网站都提供订阅源；加了之后如果读不出条目，说明这个地址不是 feed。',
            style: RfType.meta(V4Skin.of(ctx)),
          ),
        ],
      ),
      onPrimary: () async {
        final String? err = await ListeningSources.addUser(ctrl.text);
        if (!mounted) return;
        // 提前拿好 Navigator/ScaffoldMessenger:await 之后不要再碰 context
        final NavigatorState nav = Navigator.of(context);
        final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
        if (err != null) {
          // 留在弹层里让用户改地址，而不是关掉重来
          messenger.showSnackBar(SnackBar(content: Text(err)));
          return;
        }
        nav.pop();
        setState(() => _feeds.clear());
        _refreshLocal();
        unawaited(_probeSources());
      },
    );
    ctrl.dispose();
  }
}

/// 时长/进度的人话（本地小工具，避免为此再开一个文件）
class AudioDuration {
  AudioDuration._();

  static String text(Duration d) {
    if (d <= Duration.zero) return '刚开始';
    final int m = d.inMinutes;
    final int s = d.inSeconds.remainder(60);
    return m > 0 ? '$m 分 $s 秒' : '$s 秒';
  }
}
