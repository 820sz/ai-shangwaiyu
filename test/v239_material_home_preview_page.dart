/// v2.39 材料中心首页（全局）重设计 · 方案预览稿的**整页骨架**。
///
/// 全屏 `RfBackdrop` 淡紫琉璃底；大头部 = `RfPageHeader`（滚动内容的一部分，L1），
/// 滚过阈值后顶部浮出迷你玻璃条（真模糊 + 半透明底 + 细线，V1）接住标题 + 两个动作。
/// 这把页面拆成「页头 / 今日精读 / 找材料 / 方向 / 资源 / 恢复」几块，方便
/// 确认后直接搬进 `material_hub/**` 生产组件。
library;

import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'package:readflow/config/v4_theme.dart';
import 'package:readflow/services/material_need.dart';
import 'package:readflow/services/material_taxonomy.dart';
import 'package:readflow/widgets/rf/rf.dart';

import 'v239_material_home_preview_daily.dart';
import 'v239_material_home_preview_data.dart';
import 'v239_material_home_preview_sections.dart';

class MhpHomePage extends StatefulWidget {
  final List<MhpDaily> daily;
  final MaterialNeed need;
  final DateTime now;
  final DateTime? fetchedAt;
  final bool loadingDaily;
  final bool dailyStale;
  final int bookshelfCount;
  final int libraryCount;
  final int hiddenCount;
  final double initialScrollOffset;
  final ValueChanged<MhpDaily> onOpenDaily;
  final ValueChanged<MhpDaily>? onOpenOriginal;
  final ValueChanged<MhpDaily>? onHideDaily;
  final VoidCallback onShuffleDaily;
  final VoidCallback onOpenNeed;
  final void Function(MaterialDirectionDef def) onOpenDirection;
  final VoidCallback onOpenLibrary;
  final VoidCallback onOpenBookshelf;
  final VoidCallback? onRestoreHidden;

  const MhpHomePage({
    super.key,
    required this.daily,
    required this.need,
    required this.now,
    this.fetchedAt,
    this.loadingDaily = false,
    this.dailyStale = false,
    this.bookshelfCount = 3,
    this.libraryCount = 128,
    this.hiddenCount = 0,
    this.initialScrollOffset = 0,
    required this.onOpenDaily,
    this.onOpenOriginal,
    this.onHideDaily,
    required this.onShuffleDaily,
    required this.onOpenNeed,
    required this.onOpenDirection,
    required this.onOpenLibrary,
    required this.onOpenBookshelf,
    this.onRestoreHidden,
  });

  @override
  State<MhpHomePage> createState() => _MhpHomePageState();
}

class _MhpHomePageState extends State<MhpHomePage> {
  late final ScrollController _scroll;
  bool _barVisible = false;

  @override
  void initState() {
    super.initState();
    _scroll = ScrollController(initialScrollOffset: widget.initialScrollOffset);
    _barVisible = widget.initialScrollOffset > 60;
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    final bool v = _scroll.offset > 60;
    if (v != _barVisible && mounted) setState(() => _barVisible = v);
  }

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const RfBackdrop(),
          SafeArea(
            bottom: false,
            child: ListView(
              controller: _scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              children: <Widget>[
                RfPageHeader(
                  eyebrow: mhpDateLine(widget.now),
                  title: '材料中心',
                  subtitle: widget.need.isEmpty ? '选一篇，今天就读它' : widget.need.summary,
                  showBack: true,
                  onBack: () {},
                  actions: <Widget>[
                    RfHeaderAction(
                      icon: Icons.tune_rounded,
                      glass: true,
                      tooltip: '编辑需求',
                      onTap: widget.onOpenNeed,
                    ),
                    RfHeaderAction(
                      icon: Icons.add_rounded,
                      glass: true,
                      tooltip: '导入材料',
                      onTap: () {},
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                      RfGap.md, RfGap.xxs, RfGap.md, RfGap.xl),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      MhpDailySection(
                        daily: widget.daily,
                        now: widget.now,
                        fetchedAt: widget.fetchedAt,
                        loading: widget.loadingDaily,
                        stale: widget.dailyStale,
                        onOpenDaily: widget.onOpenDaily,
                        onOpenOriginal: widget.onOpenOriginal,
                        onHideDaily: widget.onHideDaily,
                        onShuffleDaily: widget.onShuffleDaily,
                        onOpenNeed: widget.onOpenNeed,
                      ),
                      const SizedBox(height: RfGap.lg),
                      MhpFindRow(onTap: widget.onOpenNeed),
                      RfSectionTitle(
                        index: '02',
                        title: '按方向找',
                        padding: const EdgeInsets.only(
                            top: RfGap.lg, bottom: RfGap.xs),
                      ),
                      MhpDirectionGrid(onOpenDirection: widget.onOpenDirection),
                      RfSectionTitle(
                        index: '03',
                        title: '我的材料',
                        padding: const EdgeInsets.only(
                            top: RfGap.lg, bottom: RfGap.xs),
                      ),
                      MhpResourceRow(
                        bookshelfCount: widget.bookshelfCount,
                        libraryCount: widget.libraryCount,
                        onOpenBookshelf: widget.onOpenBookshelf,
                        onOpenLibrary: widget.onOpenLibrary,
                      ),
                      if (widget.hiddenCount > 0 && widget.onRestoreHidden != null)
                        ...<Widget>[
                          const SizedBox(height: RfGap.sm),
                          MhpRestoreRow(
                            count: widget.hiddenCount,
                            onRestore: widget.onRestoreHidden!,
                          ),
                        ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          Positioned(top: 0, left: 0, right: 0, child: _compactBar(s)),
        ],
      ),
    );
  }

  /// 滚过阈值出现的迷你玻璃条：真模糊 + 半透明底 + 细边（V1），接住标题 + 动作。
  Widget _compactBar(V4Skin s) {
    return IgnorePointer(
      ignoring: !_barVisible,
      child: AnimatedOpacity(
        opacity: _barVisible ? 1 : 0,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        child: ClipRect(
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
              decoration: BoxDecoration(
                color: s.dark
                    ? s.pageBg.withValues(alpha: 0.72)
                    : Colors.white.withValues(alpha: 0.72),
                border: Border(bottom: BorderSide(color: RfGlass.hairline(s))),
              ),
              child: SafeArea(
                bottom: false,
                child: Row(
                  children: <Widget>[
                    RfHeaderAction(
                      icon: Icons.arrow_back_ios_new_rounded,
                      onTap: () {},
                      size: 16,
                      dimension: 30,
                      glass: true,
                    ),
                    const SizedBox(width: RfGap.xs),
                    Expanded(
                      child: Text(
                        '材料中心',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: RfType.rowTitle(s).copyWith(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    RfHeaderAction(
                      icon: Icons.tune_rounded,
                      onTap: widget.onOpenNeed,
                      size: 17,
                      dimension: 30,
                      glass: true,
                    ),
                    const SizedBox(width: RfGap.xs),
                    RfHeaderAction(
                      icon: Icons.add_rounded,
                      onTap: () {},
                      size: 18,
                      dimension: 30,
                      glass: true,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
