import 'dart:async';

import 'package:flutter/material.dart';

import '../../config/design_tokens.dart';
import '../../config/v4_theme.dart';
import '../../widgets/rf/rf.dart';
import '../../services/find_need_context.dart';
import '../../services/material_channel.dart';
import 'free_search_screen.dart';
import 'need_search_screen.dart';

/// 「找材料」入口页(用户 2026-11-06 选型 **A · 并列大卡**)。
///
/// 一屏说清两条路,点哪张卡进哪个独立页面:
/// 1. **自由搜** → [FreeSearchScreen](关键词 + 来源/类型/难度/场景);
/// 2. **按我的情况找** → [NeedSearchScreen](读学习助理的统计:难度档/目标/弱项/最近阅读)。
///
/// 卡内数值全部是真数据(来自 [FindNeedContext] / [FindSearchHistory]):
/// - 自由搜卡:"上次搜过"(`MaterialPrefs` 的搜索历史)+ 能筛什么;
/// - 按情况找卡:难度档 / 学习目标 / 词汇量基线(**没测过就写"待测"**)。
///
/// 右上角 `[历史]`(设计 A 线框)弹出轻量 sheet:列全部搜索历史、点一条回填搜索、
/// 可清空(数据就是 `MaterialPrefs.rememberQuery` 那一份,不新建存储)。
class FindMaterialScreen extends StatefulWidget {
  /// **仅渲染测试用**:注入预置数据后跳过异步读取(生产永不传)。
  final FindNeedContext? initialContext;
  final List<String>? initialHistory;
  final FindMaterialLastRun? initialLastRun;

  const FindMaterialScreen({
    super.key,
    this.initialContext,
    this.initialHistory,
    this.initialLastRun,
  });

  @override
  State<FindMaterialScreen> createState() => _FindMaterialScreenState();
}

/// 入口页"上次结果卡"需要的真实数据(快照条数 + 更新时间)。
class FindMaterialLastRun {
  final int count;
  final DateTime updatedAt;

  const FindMaterialLastRun({required this.count, required this.updatedAt});
}

class _FindMaterialScreenState extends State<FindMaterialScreen> {
  FindNeedContext? _ctx;
  List<String> _history = const <String>[];
  FindMaterialLastRun? _lastRun;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    if (widget.initialContext != null) {
      // 渲染测试路径:不碰 Hive/DB,直接用注入数据
      _ctx = widget.initialContext;
      _history = widget.initialHistory ?? const <String>[];
      _lastRun = widget.initialLastRun;
      _loading = false;
      return;
    }
    unawaited(_load());
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    FindNeedContext? ctx;
    try {
      ctx = await FindNeedContext.load();
    } catch (_) {
      ctx = _ctx; // 刷新失败保留已有内容，不把整页打回 loading
    }
    List<String> history = _history;
    try {
      history = FindSearchHistory.load();
    } catch (_) {
      // 保留旧历史（首次失败 = 空）
    }
    FindMaterialLastRun? lastRun = _lastRun;
    try {
      final snapshot = await MaterialChannelStore.loadSnapshot('need:all');
      if (snapshot != null && snapshot.items.isNotEmpty) {
        lastRun = FindMaterialLastRun(
          count: snapshot.items.length,
          updatedAt: snapshot.updatedAt,
        );
      } else {
        lastRun = null;
      }
    } catch (_) {
      // 保留旧的上次结果（首次失败 = 不显示）
    }
    if (!mounted) return;
    setState(() {
      _ctx = ctx ?? _ctx;
      _history = history;
      _lastRun = lastRun;
      _loading = false;
    });
  }

  Future<void> _openFreeSearch({String? initialQuery}) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => FreeSearchScreen(initialQuery: initialQuery),
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _openNeedSearch() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const NeedSearchScreen()),
    );
    if (mounted) await _load();
  }

  /// 设计 A 右上角 `[历史]`:轻量 sheet(列历史 / 点一条回填搜索 / 清空)。
  Future<void> _openHistory() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _HistorySheet(
        history: _history,
        onClear: () async {
          await FindSearchHistory.clear();
          if (!mounted) return;
          setState(() => _history = const <String>[]);
        },
      ),
    );
    if (!mounted || picked == null) return;
    await _openFreeSearch(initialQuery: picked);
  }

  @override
  Widget build(BuildContext context) {
    final V4Skin skin = V4Skin.of(context);
    final ctx = _ctx;
    final bool loading = _loading;
    // v2.41 清爽入口（用户图 7）：
    // - RfPage 统一玻璃页头（返回 / 找材料 / 历史）；
    // - 两条路 = 上下全宽大卡：完整标题 + 一句短说明 + 箭头（没有 chips/上次搜过/基线盒）；
    // - 最近搜过 = 单行横滑胶囊（空则整段隐藏）；上次结果 = 一行瘦身卡；
    // - 删掉副标与底部解释段。
    return RfPage(
      title: '找材料',
      back: true,
      actions: <Widget>[
        RfPillButton(
          label: '历史',
          icon: Icons.history_rounded,
          onTap: _openHistory,
        ),
      ],
      scroll: false,
      body: RefreshIndicator(
        onRefresh: _load,
        color: skin.accent,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
          children: <Widget>[
            if (loading)
              _loadingBody(skin)
            else if (ctx == null)
              _loadErrorBody(skin)
            else ...<Widget>[
              _routeCard(
                skin,
                tint: skin.pastelAt(3).first,
                icon: Icons.manage_search_rounded,
                title: '自由搜',
                desc: '输入关键词，搜公开原文。',
                cta: '去搜',
                onTap: () => _openFreeSearch(),
              ),
              const SizedBox(height: 12),
              _routeCard(
                skin,
                tint: skin.pastelAt(0).first,
                icon: Icons.auto_awesome_rounded,
                title: '按我的情况找',
                desc: '按水平、目标和弱项挑。',
                cta: '按情况找',
                onTap: _openNeedSearch,
              ),
              if (_history.isNotEmpty) ...<Widget>[
                const SizedBox(height: 20),
                RfSectionTitle(
                  title: '最近搜过',
                  padding: const EdgeInsets.only(bottom: 8),
                ),
                _recentRow(),
              ],
              if (_lastRun != null) ...<Widget>[
                const SizedBox(height: 16),
                _lastRunRow(skin, _lastRun!),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _loadingBody(V4Skin skin) {
    return Padding(
      padding: const EdgeInsets.only(top: 72),
      child: Center(child: RfLoading(label: '正在准备…')),
    );
  }

  /// 首次读取失败：给一句原因 + 重试（不永远转圈）。
  Widget _loadErrorBody(V4Skin skin) {
    return RfCard(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
      child: Column(
        children: <Widget>[
          Text(
            '学习情况暂时读不到',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: skin.ink,
            ),
          ),
          const SizedBox(height: 10),
          RfSecondaryButton(
            label: '重试',
            icon: Icons.refresh_rounded,
            height: 38,
            onPressed: _load,
          ),
        ],
      ),
    );
  }

  /// 一条路 = 全宽大卡（上下排列）：图标块 + 完整标题 + 一句短说明 + 右侧箭头。
  /// 标题**不设 maxLines / 不省略**——390 宽 + 1.3 字号下「按我的情况找」也完整。
  Widget _routeCard(
    V4Skin skin, {
    required Color tint,
    required IconData icon,
    required String title,
    required String desc,
    required String cta,
    required VoidCallback onTap,
  }) {
    return RfTapScale(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 16, 14, 16),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[
              Color.alphaBlend(tint.withValues(alpha: 0.75), skin.surface),
              skin.surface,
            ],
          ),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: skin.hairline),
          boxShadow: skin.shadow,
        ),
        child: Row(
          children: <Widget>[
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: skin.surface,
                borderRadius: BorderRadius.circular(15),
                border: Border.all(color: skin.hairline),
              ),
              alignment: Alignment.center,
              child: Icon(icon, size: 22, color: skin.ink),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 21,
                      height: 1.15,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.5,
                      color: skin.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    desc,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.45,
                      color: skin.inkSoft,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  cta,
                  style: AppFont.tagStyle.copyWith(
                    color: skin.accent,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(width: 2),
                Icon(Icons.arrow_forward_rounded,
                    size: 15, color: skin.accent),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// 最近搜过：只留**单行横向滚动**的胶囊（不是第二主角）；没有记录时整段隐藏。
  Widget _recentRow() {
    final List<String> shown = _history.take(6).toList();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(
        children: <Widget>[
          for (int i = 0; i < shown.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(width: RfGap.xs),
            RfPillButton(
              label: shown[i],
              icon: Icons.history_rounded,
              onTap: () => _openFreeSearch(initialQuery: shown[i]),
            ),
          ],
        ],
      ),
    );
  }

  /// 上次结果：一行瘦身（标题 / 几篇·多久 / 继续看），点它回按需找。
  Widget _lastRunRow(V4Skin skin, FindMaterialLastRun run) {
    return RfCard(
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      radius: 18,
      child: RfTapScale(
        onTap: _openNeedSearch,
        child: Row(
          children: <Widget>[
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: skin.pastelAt(2).first.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: Icon(Icons.travel_explore_rounded,
                  size: 17, color: skin.ink),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    '上次找的结果还在',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: skin.ink,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    '${run.count} 篇 · ${_ago(run.updatedAt)}',
                    style: TextStyle(fontSize: 11, color: skin.inkSoft),
                  ),
                ],
              ),
            ),
            Text(
              '继续看',
              style: AppFont.tagStyle.copyWith(
                color: skin.accent,
                fontWeight: FontWeight.w700,
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 17, color: skin.accent),
          ],
        ),
      ),
    );
  }

  static String _ago(DateTime time) {
    final diff = DateTime.now().difference(time);
    if (diff.inMinutes < 1) return '刚刚';
    if (diff.inMinutes < 60) return '${diff.inMinutes} 分钟前';
    if (diff.inHours < 24) return '${diff.inHours} 小时前';
    String two(int value) => value.toString().padLeft(2, '0');
    return '${time.year}-${two(time.month)}-${two(time.day)} '
        '${two(time.hour)}:${two(time.minute)}';
  }
}

/// 搜索历史 sheet(D6):列全部历史、点一条回填搜索、可清空。
/// 搜索历史 sheet(D6):列全部历史、点一条回填搜索、可清空。
class _HistorySheet extends StatefulWidget {
  final List<String> history;
  final Future<void> Function() onClear;

  const _HistorySheet({required this.history, required this.onClear});

  @override
  State<_HistorySheet> createState() => _HistorySheetState();
}

class _HistorySheetState extends State<_HistorySheet> {
  late List<String> _items = List<String>.of(widget.history);
  bool _clearing = false;

  @override
  Widget build(BuildContext context) {
    final skin = V4Skin.of(context);
    final bottom = MediaQuery.of(context).padding.bottom;
    return Container(
      padding: EdgeInsets.fromLTRB(Gap.page, 12, Gap.page, 12 + bottom),
      decoration: BoxDecoration(
        color: skin.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: skin.hairline,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: Gap.sm),
          Row(
            children: <Widget>[
              Text('搜索历史',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                    color: skin.ink,
                  )),
              const Spacer(),
              if (_items.isNotEmpty)
                TextButton(
                  onPressed: _clearing ? null : _clear,
                  child: Text(
                    _clearing ? '清空中…' : '清空',
                    style: AppFont.metaStyle.copyWith(color: skin.accent),
                  ),
                ),
            ],
          ),
          if (_items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Gap.lg),
              child: Center(
                child: Text(
                  '还没有搜索记录',
                  style: AppFont.metaStyle.copyWith(color: skin.inkFaint),
                ),
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: _items.length,
                separatorBuilder: (BuildContext context, int index) =>
                    Divider(height: 1, color: skin.hairline),
                itemBuilder: (context, index) {
                  final query = _items[index];
                  return InkWell(
                    onTap: () => Navigator.pop(context, query),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      child: Row(
                        children: <Widget>[
                          Icon(Icons.history_rounded,
                              size: 16, color: skin.inkFaint),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              query,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: skin.ink,
                              ),
                            ),
                          ),
                          Icon(Icons.north_west_rounded,
                              size: 14, color: skin.inkFaint),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          const SizedBox(height: Gap.xs),
        ],
      ),
    );
  }

  Future<void> _clear() async {
    setState(() => _clearing = true);
    await widget.onClear();
    if (!mounted) return;
    setState(() {
      _items = const <String>[];
      _clearing = false;
    });
  }
}
