/// v2.39 材料中心首页重设计 · 方案预览稿的**今日精读区块**。
///
/// 唯一 Hero 级视觉：一张玻璃大卡。信息顺序（用户 2026-12-16 要求）：
/// 封面/类型角标 → 标题 + 中文标题 → 来源 · **发布时间** · 词数/时长 →
/// 建议一行 → 「开始阅读」+ 换一篇/原文/不感兴趣。长按/点 ⓘ 打开完整信息与推荐理由。
///
/// 页码、左右箭头、左右滑动都在本组件内部；换一篇 = 回调页面层重排/轮换
/// （页面层换掉列表首项后，本组件按首项 key 自动回到第 1 张）。
library;

import 'package:flutter/material.dart';

import 'package:readflow/config/v4_theme.dart';
import 'package:readflow/widgets/material_cover.dart';
import 'package:readflow/widgets/rf/rf.dart';

import 'v239_material_home_preview_data.dart';

class MhpDailySection extends StatefulWidget {
  final List<MhpDaily> daily;
  final DateTime now;
  final DateTime? fetchedAt;
  final bool loading;
  final bool stale;
  final ValueChanged<MhpDaily> onOpenDaily;
  final ValueChanged<MhpDaily>? onOpenOriginal;
  final ValueChanged<MhpDaily>? onHideDaily;
  final VoidCallback onShuffleDaily;
  final VoidCallback onOpenNeed;

  const MhpDailySection({
    super.key,
    required this.daily,
    required this.now,
    this.fetchedAt,
    this.loading = false,
    this.stale = false,
    required this.onOpenDaily,
    this.onOpenOriginal,
    this.onHideDaily,
    required this.onShuffleDaily,
    required this.onOpenNeed,
  });

  @override
  State<MhpDailySection> createState() => _MhpDailySectionState();
}

class _MhpDailySectionState extends State<MhpDailySection> {
  int _page = 0;
  String _lastFirst = '';

  String _keyOf(MhpDaily d) => '${d.materialId ?? ''}|${d.url}|${d.title}';
  String get _firstKey =>
      widget.daily.isEmpty ? '' : _keyOf(widget.daily.first);

  @override
  void initState() {
    super.initState();
    _lastFirst = _firstKey;
  }

  @override
  void didUpdateWidget(covariant MhpDailySection old) {
    super.didUpdateWidget(old);
    // 列表首项变了（换一批 / 刷新 / 隐藏当前这篇）→ 回到第 1 张，别停在越界页
    if (_firstKey != _lastFirst || old.daily.length != widget.daily.length) {
      _lastFirst = _firstKey;
      _page = 0;
    }
    if (_page >= widget.daily.length) _page = 0;
  }

  void _jump(int delta) {
    if (widget.daily.length < 2) return;
    final int next = (_page + delta).clamp(0, widget.daily.length - 1);
    if (next == _page) return;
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
                  _page > 0 ? () => _jump(-1) : null),
              const SizedBox(width: RfGap.xxs),
              _arrow(s, Icons.chevron_right_rounded,
                  _page < widget.daily.length - 1 ? () => _jump(1) : null),
            ],
          ],
        ),
        if (widget.daily.isNotEmpty) ...[
          const SizedBox(height: RfGap.xxs),
          Row(
            children: <Widget>[
              Icon(Icons.schedule_rounded, size: 13, color: s.inkFaint),
              const SizedBox(width: RfGap.xxs),
              Expanded(
                child: Text(
                  mhpUpdatedLine(
                    fetchedAt: widget.fetchedAt,
                    now: widget.now,
                    loading: widget.loading,
                    stale: widget.stale,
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
    final MhpDaily d = widget.daily[_page.clamp(0, widget.daily.length - 1)];
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragEnd: (DragEndDetails details) {
        final double v = details.primaryVelocity ?? 0;
        if (v < -120) _jump(1);
        if (v > 120) _jump(-1);
      },
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        switchInCurve: Curves.easeOut,
        switchOutCurve: Curves.easeIn,
        child: KeyedSubtree(
          key: ValueKey<String>(_keyOf(d)),
          child: _card(s, d),
        ),
      ),
    );
  }

  Widget _card(V4Skin s, MhpDaily d) {
    final String timeLabel = mhpTimeLabel(d, widget.now);
    final List<Widget> meta = <Widget>[
      if (d.knownPercent != null)
        _metaItem(s, Icons.speed_rounded,
            '已知 ${d.knownPercent!.toStringAsFixed(0)}%'),
      if (d.wordCount > 0) _metaItem(s, Icons.notes_rounded, '${d.wordCount} 词'),
      if (d.estMinutes > 0) _metaItem(s, Icons.timer_outlined, '约 ${d.estMinutes} 分钟'),
    ];
    return GestureDetector(
      onLongPress: () => _showPreview(d),
      child: RfCard(
        radius: RfRadius.card,
        padding: EdgeInsets.zero,
        clip: true,
        onTap: () => widget.onOpenDaily(d),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            MaterialCover(
              seed: d.title,
              kind: d.kind,
              imageUrl: d.coverUrl,
              height: 148,
              radius: 0,
              levelLabel: d.levelLabel.isEmpty ? null : d.levelLabel,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  RfGap.md, RfGap.sm, RfGap.md, RfGap.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      _accentPill(s, '今日精读'),
                      const Spacer(),
                      Tooltip(
                        message: '完整信息与推荐理由',
                        child: RfHeaderAction(
                          icon: Icons.info_outline_rounded,
                          size: 17,
                          dimension: 28,
                          color: s.inkFaint,
                          onTap: () => _showPreview(d),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: RfGap.xxs),
                  Text(
                    d.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: RfType.cardTitle(s).copyWith(height: 1.32),
                  ),
                  if (d.titleCn.isNotEmpty) ...[
                    const SizedBox(height: RfGap.xxs),
                    Text(
                      d.titleCn,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: RfType.meta(s),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      if (d.sourceLabel.isNotEmpty)
                        Flexible(
                          child: Text(
                            d.sourceLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: RfType.label(s)
                                .copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                      if (timeLabel.isNotEmpty) ...[
                        const SizedBox(width: RfGap.xs),
                        _timePill(s, timeLabel),
                      ],
                    ],
                  ),
                  if (meta.isNotEmpty) ...[
                    const SizedBox(height: RfGap.xs),
                    Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: meta,
                    ),
                  ],
                  if (d.adviceLine.isNotEmpty) ...[
                    const SizedBox(height: RfGap.xs),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Icon(Icons.auto_awesome_rounded,
                              size: 13, color: s.accent),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            d.adviceLine,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: RfType.meta(s).copyWith(
                              color: s.accent,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: RfGap.sm),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: RfPrimaryButton(
                          label: '开始阅读',
                          icon: Icons.play_arrow_rounded,
                          height: 46,
                          onPressed: () => widget.onOpenDaily(d),
                        ),
                      ),
                      const SizedBox(width: RfGap.xs),
                      RfSecondaryButton(
                        label: '换一篇',
                        icon: Icons.refresh_rounded,
                        height: 46,
                        onPressed: widget.onShuffleDaily,
                      ),
                    ],
                  ),
                  const SizedBox(height: RfGap.xxs),
                  Row(
                    children: <Widget>[
                      if (d.url.isNotEmpty)
                        RfTertiaryButton(
                          label: '原文链接',
                          icon: Icons.link_rounded,
                          onPressed: () => widget.onOpenOriginal?.call(d),
                        ),
                      const Spacer(),
                      if (widget.onHideDaily != null)
                        Tooltip(
                          message: '不感兴趣',
                          child: RfTertiaryButton(
                            label: '不感兴趣',
                            icon: Icons.thumb_down_alt_outlined,
                            color: s.inkFaint,
                            onPressed: () => widget.onHideDaily!(d),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 长按 / 点 ⓘ：完整标题 + 中文标题 + 来源/发布时间 + 为什么推这篇 + 口径说明。
  void _showPreview(MhpDaily d) {
    final String timeLabel = mhpTimeLabel(d, widget.now);
    final String metaLine = <String>[
      if (timeLabel.isNotEmpty) timeLabel,
      if (d.knownPercent != null) '已知 ${d.knownPercent!.toStringAsFixed(0)}%',
      if (d.wordCount > 0) '${d.wordCount} 词',
      if (d.estMinutes > 0) '约 ${d.estMinutes} 分钟',
      if (d.accentLabel.isNotEmpty) d.accentLabel,
    ].join(' · ');
    showRfSheet<void>(
      context: context,
      title: d.title,
      primaryLabel: '开始阅读',
      onPrimary: () {
        Navigator.of(context).pop();
        widget.onOpenDaily(d);
      },
      body: (BuildContext ctx) {
        final V4Skin s = V4Skin.of(ctx);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (d.titleCn.isNotEmpty) ...[
              Text(d.titleCn, style: RfType.cardTitle(s)),
              const SizedBox(height: RfGap.xs),
            ],
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: <Widget>[
                _accentPill(s, '今日精读'),
                RfTag(label: d.kindLabel, tintIndex: 3),
                if (d.levelLabel.isNotEmpty) RfTag(label: d.levelLabel, tintIndex: 0),
                if (d.sourceLabel.isNotEmpty)
                  RfTag(label: '来源 · ${d.sourceLabel}', tintIndex: 1),
                if (timeLabel.isNotEmpty) RfTag(label: timeLabel, tintIndex: 2),
              ],
            ),
            if (d.reason.isNotEmpty) ...[
              const SizedBox(height: RfGap.sm),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(RfGap.sm),
                decoration: BoxDecoration(
                  color: s.accent.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(RfRadius.control),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Icon(Icons.auto_awesome_rounded, size: 14, color: s.accent),
                        const SizedBox(width: 4),
                        Text(
                          '为什么推这篇',
                          style: RfType.badge(s).copyWith(
                            color: s.accent,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(d.reason, style: RfType.meta(s).copyWith(height: 1.55)),
                  ],
                ),
              ),
            ],
            if (metaLine.isNotEmpty) ...[
              const SizedBox(height: RfGap.sm),
              Text(metaLine, style: RfType.meta(s)),
            ],
            if (d.estimateNote.isNotEmpty) ...[
              const SizedBox(height: RfGap.xxs),
              Text(d.estimateNote, style: RfType.metaFaint(s)),
            ],
          ],
        );
      },
    );
  }

  // ── 小部件 ────────────────────────────────────────────────────────

  Widget _arrow(V4Skin s, IconData icon, VoidCallback? onTap) {
    return RfTapScale(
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
    );
  }

  Widget _accentPill(V4Skin s, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: s.accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(RfRadius.pill),
      ),
      child: Text(label, style: RfType.badge(s).copyWith(color: s.accent)),
    );
  }

  Widget _timePill(V4Skin s, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: s.accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(RfRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.schedule_rounded, size: 12, color: s.accent),
          const SizedBox(width: 3),
          Text(
            label,
            style: RfType.meta(s).copyWith(
              color: s.accent,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _metaItem(V4Skin s, IconData icon, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon, size: 13, color: s.inkFaint),
        const SizedBox(width: 3),
        Text(text, style: RfType.meta(s)),
      ],
    );
  }
}
