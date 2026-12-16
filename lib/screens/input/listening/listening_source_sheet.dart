/// 「某个源的单集列表」弹层内容(v2.35 起;v2.38 换成"刷新真的换一批")。
///
/// 用户反馈「刷新没用，还是那批材料」：
/// 旧实现把同一份 feed 重新排一遍就显示，用户当然看不出变化。
/// 现在的刷新语义（BRIEF v2.38 第 2 条）：
/// 1. 绕过本页快照 + 请求头 `no-cache`（见 `ListeningCatalog.fetch(forceRefresh: true)`）；
/// 2. **排除本次会话已经展示过的集**（换一批，而不是重新排一遍）；
/// 3. 换不到就**如实说**"这一源暂时没有新的一集"，不假装成功；
/// 4. 加载态可见（下拉刷新 + 顶部细进度条），失败时**保留旧列表**。
///
/// 为什么单独一个文件：频道页主体已经够长，这一层有自己的搜索/刷新/翻批状态机。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../config/v4_theme.dart';
import '../../../services/listening/listening_catalog.dart';
import '../../../services/listening/listening_display.dart';
import '../../../services/listening/listening_probe.dart';
import '../../../services/listening/listening_source.dart';
import '../../../widgets/rf/rf.dart';

class ListeningSourceSheetBody extends StatefulWidget {
  const ListeningSourceSheetBody({
    super.key,
    required this.source,
    required this.load,
    required this.onPlay,
    this.initialQuery = '',
  });

  final ListeningSource source;

  /// 拉这一源的集；[force] = 用户要"再换一批"
  final Future<ListeningFeedPage> Function({bool force}) load;

  /// 点某一集 → 打开播放页
  final void Function(List<ListeningEpisode> episodes, int index) onPlay;

  final String initialQuery;

  @override
  State<ListeningSourceSheetBody> createState() =>
      _ListeningSourceSheetBodyState();
}

class _ListeningSourceSheetBodyState extends State<ListeningSourceSheetBody> {
  late Future<ListeningFeedPage> _future;
  late final TextEditingController _ctrl =
      TextEditingController(text: widget.initialQuery);
  String _query = '';

  /// 上一份成功拿到的列表：刷新中/刷新失败时继续显示它（别让用户眼前一空）
  ListeningFeedPage? _lastGood;

  bool _refreshing = false;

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

  /// 刷新一次。force=false 只是重试当前列表；force=true 才"换一批"。
  void _reload({bool force = false}) {
    if (!mounted) return;
    if (!force) {
      setState(() {
        _query = _ctrl.text.trim().toLowerCase();
        _future = widget.load();
      });
      return;
    }
    setState(() {
      _ctrl.clear();
      _query = '';
      _refreshing = true;
    });
    final Future<ListeningFeedPage> next = widget.load(force: true);
    setState(() {
      _future = next;
    });
    // 自己吃掉错误：错误由 FutureBuilder 展示，这里只负责收掉进度条
    next.then<void>(
      (ListeningFeedPage _) {
        if (mounted) setState(() => _refreshing = false);
      },
      onError: (Object _) {
        if (mounted) setState(() => _refreshing = false);
      },
    );
  }

  /// 下拉刷新（用户要求"可见反馈"里的一种）
  Future<void> _pullRefresh() async {
    _reload(force: true);
    try {
      await _future;
    } catch (_) {
      // 人工刷新失败：错误会在列表里如实显示，不抛给下拉控件
    }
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
                onChanged: (String v) =>
                    setState(() => _query = v.trim().toLowerCase()),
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
              tooltip: '刷新这一源（换一批）',
              onTap: () => _reload(force: true),
            ),
          ],
        ),
        // 顶部细进度条：刷新时用户能看见"它在动"
        if (_refreshing)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                minHeight: 2,
                color: s.accent,
                backgroundColor: s.inkFaint.withValues(alpha: 0.15),
              ),
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _pullRefresh,
            child: FutureBuilder<ListeningFeedPage>(
              future: _future,
              builder: (BuildContext c, AsyncSnapshot<ListeningFeedPage> snap) {
                final bool done =
                    snap.connectionState == ConnectionState.done;
                if (done && !snap.hasError && snap.data != null) {
                  _lastGood = snap.data; // 记住这份好列表(不 setState，纯记录)
                }
                final ListeningFeedPage? page =
                    done ? (snap.hasError ? null : snap.data) : _lastGood;
                // 刷新失败但手里有旧列表：显示旧列表 + 如实说明失败原因
                if (done && snap.hasError && _lastGood != null) {
                  return _list(
                    s,
                    _lastGood!,
                    note: '刷新失败：${'${snap.error}'.replaceFirst('Instance of ', '')}'
                        '；下面的列表保持原样',
                  );
                }
                if (done && snap.hasError) {
                  return ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: <Widget>[
                      RfErrorState(
                        message: '${snap.error}'
                            .replaceFirst('Instance of ', ''),
                        onRetry: () => _reload(force: true),
                      ),
                    ],
                  );
                }
                if (!done && page == null) {
                  return ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: const <Widget>[
                      Padding(
                        padding: EdgeInsets.symmetric(vertical: RfGap.md),
                        child: RfLoading(label: '正在读这一集的列表…'),
                      ),
                    ],
                  );
                }
                final ListeningFeedPage view = page ??
                    const ListeningFeedPage(episodes: <ListeningEpisode>[]);
                return _list(s, view, note: view.note);
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _list(V4Skin s, ListeningFeedPage page, {String? note}) {
    final List<ListeningEpisode> all = page.episodes;
    final List<ListeningEpisode> eps = _query.isEmpty
        ? all
        : all
            .where((ListeningEpisode e) =>
                e.title.toLowerCase().contains(_query))
            .toList();
    if (eps.isEmpty && note == null) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: <Widget>[
          RfEmptyState(
            icon: Icons.headphones_outlined,
            title: _query.isEmpty ? '这个源暂时没有可播的条目' : '没有匹配「$_query」的单集',
            hint: _query.isEmpty ? '换个源，或稍后再来' : '清空搜索词，或换一集',
          ),
        ],
      );
    }
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: <Widget>[
        if (note != null && note.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: RfGap.xs),
            child: RfNotice(
              icon: Icons.swap_horiz_rounded,
              text: note,
            ),
          ),
        for (int i = 0; i < eps.length; i++)
          RfListRow(
            title: eps[i].title,
            // v2.40:不直接显示 RFC822 原始串；统一成 今天/昨天/MM-DD 口径
            subtitle: () {
              final String day = listeningPublishedLabel(eps[i].published);
              return day.isEmpty ? '点开收听' : day;
            }(),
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
        const SizedBox(height: RfGap.sm),
      ],
    );
  }
}
