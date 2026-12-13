/// 听力频道主体(v2.33 起;v2.35 补 刷新/筛选/搜索/其它源)。
///
/// 为什么是 body 而不是独立页:输入 = 读 + 听,两者是同一件事的两种输入方式,
/// 顶部一个分段切换就够;多一层页面只会多一次点击(用户 12-12 抱怨过入口冗余)。
///
/// v2.35 用户反馈:「音频大部分没法听,而且没法切换、刷新、筛选、搜索音频」。
/// 这里补齐频道页的四件事(播放页的切换/缓冲/失败出口见 `listening_player_screen`):
/// 1. **刷新**:清掉本页的源缓存(下次打开重新拉,且带 `no-cache`);
/// 2. **按难度筛选**:按源难度档过滤(入门/适中/偏难);
/// 3. **搜索**:源名/关键词过滤当前频道;打开某个源后,同一个搜索词继续过滤单集标题;
/// 4. **其它源常驻入口**:添加 RSS / 刷新全部 / 清掉"可能打不开"标记,永远看得到。
///
/// 版权边界:只用订阅源自带的音频地址,界面显示来源与"NPR/BBC/TED 版权归各自所有,
/// 仅限个人学习收听"口径,不内置音频、不再分发。
library;

import 'package:flutter/material.dart';

import '../../../config/v4_theme.dart';
import '../../../services/listening/listening_catalog.dart';
import '../../../services/listening/listening_probe.dart';
import '../../../services/listening/listening_source.dart';
import '../../../services/listening/listening_store.dart';
import '../../../widgets/rf/rf.dart';
import 'listening_player_screen.dart';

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
  final Map<String, Future<List<ListeningEpisode>>> _feeds =
      <String, Future<List<ListeningEpisode>>>{};

  /// 搜索词:先过滤源;打开源后继续过滤单集标题
  String _query = '';
  ListeningLevelFilter _levelFilter = ListeningLevelFilter.all;

  ListeningProgress? _progress;
  List<ListeningEpisode> _savedList = const <ListeningEpisode>[];

  @override
  void initState() {
    super.initState();
    _refreshLocal();
  }

  void _refreshLocal() {
    setState(() {
      _progress = ListeningStore.latestUnfinished();
      _savedList = ListeningStore.saved();
    });
  }

  Future<List<ListeningEpisode>> _feedOf(
    ListeningSource source, {
    bool force = false,
  }) {
    if (force) {
      _feeds.remove(source.id);
    }
    return _feeds[source.id] ??=
        ListeningCatalog.fetch(source, forceRefresh: force);
  }

  /// 刷新所有源(绕过本页缓存 + 请求头 no-cache)
  void _refreshAll() {
    setState(() => _feeds.clear());
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已刷新:下次打开源会重新拉取最新列表')),
    );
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
    final List<ListeningSource> allSources = ListeningSources.all();
    final List<ListeningSource> sources =
        allSources.where(_sourceMatches).toList();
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
                const SizedBox(height: RfGap.sm),
                RfPrimaryButton(
                  label: '接着听',
                  height: 44,
                  icon: Icons.play_arrow_rounded,
                  onPressed: () => _openPlayer(resumeSource, <ListeningEpisode>[resume], 0),
                ),
              ],
            ),
          ),
          const SizedBox(height: RfGap.xs),
        ],
        const RfSectionTitle(index: '01', title: '选一个源'),
        // 搜索 + 刷新:一行工具栏;刷新是"绕过缓存重新拉",不是重新进页面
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
        const SizedBox(height: RfGap.xs),
        if (sources.isEmpty)
          RfCard(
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
          )
        else
          RfCard(
            padding:
                const EdgeInsets.symmetric(horizontal: RfGap.md, vertical: 2),
            child: Column(
              children: <Widget>[
                for (int i = 0; i < sources.length; i++)
                  RfListRow(
                    title: sources[i].label,
                    subtitle: sources[i].description,
                    icon: Icons.headphones_rounded,
                    tintIndex: i % 4,
                    // 难度 + "可能打不开"都收在右侧：副标只留一句短说明，
                    // 不然 320 宽的小屏上副标会被截成半句（用户原话是"挤"）。
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        if (sources[i].reach ==
                            ListeningReach.maybeBlocked) ...<Widget>[
                          Icon(Icons.wifi_off_rounded,
                              size: 14, color: s.inkFaint),
                          const SizedBox(width: 4),
                        ],
                        RfTag(
                          label: ListeningCatalog.levelLabel(sources[i].level),
                        ),
                      ],
                    ),
                    onTap: () => _openSource(sources[i]),
                    last: i == sources.length - 1,
                  ),
              ],
            ),
          ),
        if (sources.isNotEmpty &&
            sources.any((ListeningSource x) =>
                x.reach == ListeningReach.maybeBlocked))
          const Padding(
            padding: EdgeInsets.only(top: RfGap.xs),
            child: RfNotice(
              icon: Icons.wifi_off_rounded,
              text: '带断网图标的源,当前网络可能打不开(实测超时);打不开就换一个源,或用「添加 RSS」。',
            ),
          ),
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
                subtitle: '绕过缓存重新拉取列表(弱网时先等几秒)',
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
                        await ListeningBadDomains.clear();
                        if (!mounted) return;
                        setState(() {});
                        ScaffoldMessenger.of(context).showSnackBar(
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

// ── 源 → 单集列表（底部弹层） ────────────────────────────────────────

  Future<void> _openSource(ListeningSource source) async {
    await showRfSheet<void>(
      context: context,
      title: source.label,
      subtitle: <String>[
        ListeningCatalog.levelDetail(source.level),
        if (source.reach == ListeningReach.maybeBlocked)
          '当前网络可能打不开,打不开就换一个'
        else
          '公开播客订阅 · 个人学习收听',
      ].join('\n'),
      body: (BuildContext ctx) => _SourceSheetBody(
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
          for (int i = 0; i < _savedList.length; i++)
            RfListRow(
              title: _savedList[i].title,
              subtitle: ListeningSources.byId(_savedList[i].sourceId)?.label ??
                  '我的订阅',
              icon: Icons.bookmark_rounded,
              tintIndex: i % 4,
              trailing: ListeningBadDomains.contains(_savedList[i].audioUrl)
                  ? const RfTag(label: '可能打不开', tintIndex: 0)
                  : null,
              onTap: () {
                final ListeningSource src =
                    ListeningSources.byId(_savedList[i].sourceId) ??
                        const ListeningSource(
                          id: '',
                          label: '我的订阅',
                          feedUrl: '',
                          description: '',
                          license: '',
                        );
                Navigator.of(ctx).pop();
                _openPlayer(src, <ListeningEpisode>[_savedList[i]], 0);
              },
              last: i == _savedList.length - 1,
            ),
        ],
      ),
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
      },
    );
    ctrl.dispose();
  }
}

/// 单集列表弹层(v2.35):自带"按标题搜索 + 刷新列表"。
///
/// 抽成 StatefulWidget 是因为搜索/刷新会改这一层自己的状态,
/// 而 [showRfSheet] 的 body builder 只建一次。
class _SourceSheetBody extends StatefulWidget {
  const _SourceSheetBody({
    required this.source,
    required this.load,
    required this.onPlay,
    this.initialQuery = '',
  });

  final ListeningSource source;
  final Future<List<ListeningEpisode>> Function({bool force}) load;
  final void Function(List<ListeningEpisode> episodes, int index) onPlay;
  final String initialQuery;

  @override
  State<_SourceSheetBody> createState() => _SourceSheetBodyState();
}

class _SourceSheetBodyState extends State<_SourceSheetBody> {
  late Future<List<ListeningEpisode>> _future;
  late final TextEditingController _ctrl =
      TextEditingController(text: widget.initialQuery);
  String _query = '';

  @override
  void initState() {
    super.initState();
    _query = widget.initialQuery.trim().toLowerCase();
    _future = widget.load();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _reload({bool force = false}) {
    setState(() {
      if (force) _ctrl.clear();
      _query = _ctrl.text.trim().toLowerCase();
      _future = widget.load(force: force);
    });
  }

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: TextField(
                controller: _ctrl,
                onChanged: (String v) => setState(() => _query = v.trim().toLowerCase()),
                decoration: const InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  icon: Icon(Icons.search_rounded, size: 18),
                  hintText: '按标题搜这一源的单集',
                ),
              ),
            ),
            RfHeaderAction(
              icon: Icons.refresh_rounded,
              tooltip: '刷新这一源',
              onTap: () => _reload(force: true),
            ),
          ],
        ),
        FutureBuilder<List<ListeningEpisode>>(
          future: _future,
          builder:
              (BuildContext c, AsyncSnapshot<List<ListeningEpisode>> snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: RfGap.md),
                child: RfLoading(label: '正在读这一集的列表…'),
              );
            }
            if (snap.hasError) {
              return RfErrorState(
                message: '${snap.error}'.replaceFirst('Instance of ', ''),
                onRetry: () => _reload(),
              );
            }
            final List<ListeningEpisode> all =
                snap.data ?? const <ListeningEpisode>[];
            final List<ListeningEpisode> eps = _query.isEmpty
                ? all
                : all
                    .where((ListeningEpisode e) =>
                        e.title.toLowerCase().contains(_query))
                    .toList();
            if (eps.isEmpty) {
              return RfEmptyState(
                icon: Icons.headphones_outlined,
                title: _query.isEmpty ? '这个源暂时没有可播的条目' : '没有匹配「$_query」的单集',
                hint: _query.isEmpty ? '换个源，或稍后再来' : '清空搜索词，或换一集',
              );
            }
            return Column(
              children: <Widget>[
                for (int i = 0; i < eps.length; i++)
                  RfListRow(
                    title: eps[i].title,
                    subtitle: (eps[i].published ?? '').isEmpty
                        ? '点开收听'
                        : eps[i].published,
                    icon: Icons.play_circle_outline_rounded,
                    tintIndex: i % 4,
                    // v2.35:域名进过失败账本的单集先标灰,别让用户点进去才失望
                    trailing: ListeningBadDomains.contains(eps[i].audioUrl)
                        ? const RfTag(label: '可能打不开', tintIndex: 0)
                        : null,
                    onTap: () => widget.onPlay(eps, i),
                    last: i == eps.length - 1,
                  ),
                if (all.length > eps.length)
                  Padding(
                    padding: const EdgeInsets.only(top: RfGap.xs),
                    child: Text(
                      '共 ${all.length} 集,当前显示 ${eps.length} 集',
                      style: RfType.meta(s),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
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
