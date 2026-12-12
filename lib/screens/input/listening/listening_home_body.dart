/// 听力频道主体(v2.33) —— 作为「输入」tab 的「听」模式内容。
///
/// 为什么是 body 而不是独立页:输入 = 读 + 听,两者是同一件事的两种输入方式,
/// 顶部一个分段切换就够;多一层页面只会多一次点击(用户 12-12 抱怨过入口冗余)。
///
/// 内容顺序按"今天最可能要做什么"排:
/// 1. **继续听**(有进度才有):一句话 + 一个主按钮;
/// 2. **选一个源**:每个源带难度档与可达性(不可达的写清楚,不假装能用);
/// 3. **我的听力**:收藏 / 听完数。
///
/// 版权边界:只用订阅源自带的音频地址,界面显示来源与"NPR/BBC/TED 版权归各自所有,
/// 仅限个人学习收听"口径,不内置音频、不再分发。
library;

import 'package:flutter/material.dart';

import '../../../config/v4_theme.dart';
import '../../../services/listening/listening_catalog.dart';
import '../../../services/listening/listening_source.dart';
import '../../../services/listening/listening_store.dart';
import '../../../widgets/rf/rf.dart';
import 'listening_player_screen.dart';

class ListeningHomeBody extends StatefulWidget {
  const ListeningHomeBody({super.key});

  @override
  State<ListeningHomeBody> createState() => _ListeningHomeBodyState();
}

class _ListeningHomeBodyState extends State<ListeningHomeBody> {
  /// 每个源只拉一次(重试按钮复用同一个 future,避免连点打爆对方服务器)
  final Map<String, Future<List<ListeningEpisode>>> _feeds =
      <String, Future<List<ListeningEpisode>>>{};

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

  Future<List<ListeningEpisode>> _feedOf(ListeningSource source) =>
      _feeds[source.id] ??= ListeningCatalog.fetch(source);

  void _openPlayer(ListeningSource source, ListeningEpisode ep) {
    Navigator.of(context)
        .push(
          MaterialPageRoute<void>(
            builder: (_) => ListeningPlayerScreen(
              episode: ep,
              sourceLabel: source.label,
            ),
          ),
        )
        .then((_) => _refreshLocal());
  }

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final List<ListeningSource> sources = ListeningSources.all();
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
                  onPressed: () => _openPlayer(resumeSource, resume),
                ),
              ],
            ),
          ),
          const SizedBox(height: RfGap.xs),
        ],
        const RfSectionTitle(index: '01', title: '选一个源'),
        RfCard(
          padding: const EdgeInsets.symmetric(horizontal: RfGap.md, vertical: 2),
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
                      if (sources[i].reach == ListeningReach.maybeBlocked) ...<Widget>[
                        Icon(Icons.wifi_off_rounded, size: 14, color: s.inkFaint),
                        const SizedBox(width: 4),
                      ],
                      RfTag(
                        label: ListeningCatalog.levelLabel(sources[i].level),
                      ),
                    ],
                  ),
                  onTap: () => _openSource(sources[i]),
                  last: false,
                ),
              RfListRow(
                title: '添加 RSS',
                subtitle: '把自己的播客订阅放进来(公开 feed 地址)',
                icon: Icons.add_link_rounded,
                tintIndex: 3,
                onTap: _addRss,
                last: true,
              ),
            ],
          ),
        ),
        if (sources.any(
            (ListeningSource x) => x.reach == ListeningReach.maybeBlocked))
          const Padding(
            padding: EdgeInsets.only(top: RfGap.xs),
            child: RfNotice(
              icon: Icons.wifi_off_rounded,
              text: '带断网图标的源,当前网络可能打不开(实测超时);打不开就换一个源,或用「添加 RSS」。',
            ),
          ),
        const RfSectionTitle(index: '02', title: '我的听力'),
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
      body: (BuildContext ctx) => FutureBuilder<List<ListeningEpisode>>(
        future: _feedOf(source),
        builder: (BuildContext c, AsyncSnapshot<List<ListeningEpisode>> snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const RfLoading(label: '正在读这一集的列表…');
          }
          if (snap.hasError) {
            return RfErrorState(
              message: '$snap.error'.replaceFirst('Instance of ', ''),
              onRetry: () {
                _feeds.remove(source.id);
                Navigator.of(ctx).pop();
                _openSource(source);
              },
            );
          }
          final List<ListeningEpisode> eps = snap.data ?? const <ListeningEpisode>[];
          if (eps.isEmpty) {
            return const RfEmptyState(
              icon: Icons.headphones_outlined,
              title: '这个源暂时没有可播的条目',
              hint: '换个源，或稍后再来',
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
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _openPlayer(source, eps[i]);
                  },
                  last: i == eps.length - 1,
                ),
            ],
          );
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
              subtitle: ListeningSources.byId(_savedList[i].sourceId)?.label ?? '我的订阅',
              icon: Icons.bookmark_rounded,
              tintIndex: i % 4,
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
                _openPlayer(src, _savedList[i]);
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
        if (err != null) {
          // 留在弹层里让用户改地址，而不是关掉重来
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(err)));
          return;
        }
        Navigator.of(context).pop();
        _refreshLocal();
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
