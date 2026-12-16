/// 材料中心首页「今日精读」区块（v2.40：恢复**真横滑轮播**）。
///
/// 用户 2026-12-16 下午：「今日精读材料有所好转，不过我觉得原来那种轮播横览 ui
/// 挺好的，不知道你为什么砍掉了。」—— v2.39 把旧版 `PageView.builder
/// (viewportFraction: 0.96)` 换成了单卡 AnimatedSwitcher；这里恢复**跟手横滑 +
/// 邻卡露边 + 箭头 animateToPage + 1/N 计数**，卡片内容沿用 v2.39 已确认设计
/// （`MaterialHubDailyCard`：日期/来源/发布时间/建议/开始读/换一篇/原文/不感兴趣/
/// 长按预览），不复活旧版 slop（9.5 号字、裸阴影、橙色警告、堆叠徽标）。
///
/// 区块 = 段头（`01 今日精读` + 更新于/上次更新时间 + 左右箭头 + `1 / N` 计数）+
/// 轮播（`PageView.builder`，视口 93% 宽 → 主卡约 328 + 右侧露下一张约 24px）。
/// - 单条结果：不露边、不显示箭头、整宽一张卡；
/// - 「换一篇」= 卡内次级按钮（`onShuffleDaily`，页面层做池内轮换/强制拉）；
/// - 列表首项/条数变了（换一批/刷新/隐藏/恢复）→ 按「首项 key + 条数」重置到第 1 张。
library;

import 'package:flutter/material.dart';

import '../../../config/v4_theme.dart';
import '../../../services/material_daily.dart';
import '../../../services/material_hide_ledger.dart' show materialHideKey;
import '../../../widgets/rf/rf.dart';
import 'material_hub_daily_card.dart';

class MaterialHubDailySection extends StatefulWidget {
  final List<MaterialHubDaily> daily;
  final DateTime now;

  /// 上次成功拉取公开源的时间（无缓存时为 null）。
  final DateTime? updatedAt;

  /// 正在拉取（首次加载 / 后台过期刷新 / 下拉刷新）。
  final bool loading;

  /// 当前展示的是旧缓存或书库兜底（拉取失败/已过期尚未更新成功）。
  final bool stale;

  final ValueChanged<MaterialHubDaily> onOpenDaily;
  final ValueChanged<MaterialHubDaily>? onOpenOriginal;
  final ValueChanged<MaterialHubDaily>? onHideDaily;
  final VoidCallback onShuffleDaily;
  final VoidCallback onOpenNeed;

  const MaterialHubDailySection({
    super.key,
    required this.daily,
    required this.now,
    this.updatedAt,
    this.loading = false,
    this.stale = false,
    required this.onOpenDaily,
    this.onOpenOriginal,
    this.onHideDaily,
    required this.onShuffleDaily,
    required this.onOpenNeed,
  });

  @override
  State<MaterialHubDailySection> createState() => _MaterialHubDailySectionState();
}

class _MaterialHubDailySectionState extends State<MaterialHubDailySection> {
  /// 轮播露边比例：PageView 视口是内容宽（393-32=361），0.93 → 主卡宽约 328、
  /// 右侧露下一张约 24px（与旧版 0.96 的露边量接近，但更明显是"轮播"）。
  static const double _peekFraction = 0.93;

  /// 轮播卡文字缩放封顶 1.35（与 `MaterialHubDailyCard.carouselHeight` 分段一致）：
  /// 再大就交给系统无障碍放大，但轮播固定高度不再跟着长，避免溢出错位。
  static const double _maxScale = 1.35;

  int _page = 0;
  String _sig = '';
  PageController? _ctrl;

  String _keyOf(MaterialHubDaily d) =>
      materialHideKey(url: d.url, materialId: d.materialId);
  String _signature() => widget.daily.isEmpty
      ? ''
      : '${_keyOf(widget.daily.first)}|${widget.daily.length}';
  bool get _paged => widget.daily.length > 1;

  /// 重建 PageView 控制器（列表首项/条数变了，或单条↔多条切换）。
  /// 旧控制器延后一帧销毁：此刻旧 PageView 还挂在树上，立刻 dispose 会报错。
  void _resetPager() {
    final PageController? old = _ctrl;
    _ctrl = PageController(viewportFraction: _paged ? _peekFraction : 1.0);
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
  }

  @override
  void initState() {
    super.initState();
    _sig = _signature();
    _resetPager();
  }

  @override
  void didUpdateWidget(covariant MaterialHubDailySection old) {
    super.didUpdateWidget(old);
    final String next = _signature();
    if (next != _sig) {
      // 首项变了（换一批/刷新）或条数变了（隐藏/恢复）→ 回到第 1 张
      _sig = next;
      _page = 0;
      _resetPager();
    }
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    _ctrl = null;
    super.dispose();
  }

  void _jump(int delta) {
    if (widget.daily.length < 2) return;
    final int next = (_page + delta).clamp(0, widget.daily.length - 1);
    if (next == _page) return;
    final PageController? c = _ctrl;
    if (c != null && c.hasClients) {
      c.animateToPage(
        next,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
    setState(() => _page = next);
  }

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _head(s),
        const SizedBox(height: RfGap.xs),
        _body(s),
      ],
    );
  }

  Widget _head(V4Skin s) {
    final bool multi = widget.daily.length > 1;
    final int shown =
        widget.daily.isEmpty ? 0 : _page.clamp(0, widget.daily.length - 1) + 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text('01', style: RfType.badgeAccent(s)),
            const SizedBox(width: RfGap.xs),
            Expanded(
              child: Text(
                '今日精读',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: RfType.sectionTitle(s),
              ),
            ),
            if (multi) ...[
              Text('$shown / ${widget.daily.length}', style: RfType.metaFaint(s)),
              const SizedBox(width: RfGap.xs),
              _arrow(s, Icons.chevron_left_rounded,
                  _page > 0 ? () => _jump(-1) : null,
                  tooltip: '上一篇'),
              const SizedBox(width: RfGap.xxs),
              _arrow(s, Icons.chevron_right_rounded,
                  _page < widget.daily.length - 1 ? () => _jump(1) : null,
                  tooltip: '下一篇'),
            ],
          ],
        ),
        // 有内容才显示"日期 · 更新于 HH:mm"（空态/加载态由卡片自己说话）
        if (widget.daily.isNotEmpty) ...[
          const SizedBox(height: RfGap.xxs),
          Row(
            children: <Widget>[
              Icon(Icons.schedule_rounded, size: 13, color: s.inkFaint),
              const SizedBox(width: RfGap.xxs),
              Expanded(
                child: Text(
                  materialDailyUpdatedLabel(
                    updatedAt: widget.updatedAt,
                    loading: widget.loading,
                    stale: widget.stale,
                    now: widget.now,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: RfType.meta(s),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _body(V4Skin s) {
    if (widget.loading && widget.daily.isEmpty) {
      return RfCard(child: RfLoading(label: '正在挑今天读的…'));
    }
    if (widget.daily.isEmpty) {
      return RfCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('今天还没挑到精读', style: RfType.cardTitle(s)),
            const SizedBox(height: RfGap.xxs),
            Text(
              '公开源暂时没连上，书架里也还没有可读的材料。可以重试，或按方向挑一篇。',
              style: RfType.meta(s),
            ),
            const SizedBox(height: RfGap.sm),
            Row(
              children: <Widget>[
                Expanded(
                  child: RfPrimaryButton(
                    label: '去找材料',
                    icon: Icons.travel_explore_rounded,
                    height: 44,
                    onPressed: widget.onOpenNeed,
                  ),
                ),
                const SizedBox(width: RfGap.xs),
                RfSecondaryButton(
                  label: '重试',
                  icon: Icons.refresh_rounded,
                  height: 44,
                  onPressed: widget.onShuffleDaily,
                ),
              ],
            ),
          ],
        ),
      );
    }
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: _maxScale,
      child: Builder(
        builder: (BuildContext context) {
          final double h = MaterialHubDailyCard.carouselHeight(context);
          if (!_paged) {
            // 单条结果：不露边、不显示箭头、整宽一张卡（避免空半张）
            return SizedBox(height: h, child: _card(widget.daily.first));
          }
          return SizedBox(
            height: h,
            child: PageView.builder(
              key: ValueKey<String>('v240-carousel-$_sig'),
              controller: _ctrl,
              itemCount: widget.daily.length,
              onPageChanged: (int i) {
                if (i != _page && mounted) setState(() => _page = i);
              },
              itemBuilder: (BuildContext context, int i) => Padding(
                padding: const EdgeInsets.symmetric(horizontal: RfGap.xxs),
                child: _card(widget.daily[i]),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _card(MaterialHubDaily d) => MaterialHubDailyCard(
        data: d,
        now: widget.now,
        fillHeight: true,
        onOpenDaily: widget.onOpenDaily,
        onOpenOriginal: widget.onOpenOriginal,
        onHideDaily: widget.onHideDaily,
        onShuffleDaily: widget.onShuffleDaily,
      );

  Widget _arrow(
    V4Skin s,
    IconData icon,
    VoidCallback? onTap, {
    required String tooltip,
  }) {
    return Tooltip(
      message: tooltip,
      child: RfTapScale(
        onTap: onTap,
        child: Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: s.glass,
            shape: BoxShape.circle,
            border: Border.all(color: RfGlass.hairline(s)),
          ),
          alignment: Alignment.center,
          child: Icon(
            icon,
            size: 18,
            color: onTap == null ? s.inkFaint.withValues(alpha: 0.4) : s.ink,
          ),
        ),
      ),
    );
  }
}
