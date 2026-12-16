/// 材料中心首页「今日精读」的**一张玻璃大卡**（v2.39 设计；v2.40 从
/// `material_hub_daily.dart` 拆出来，供轮播 PageView 复用与 20KB 拆分）。
///
/// 卡片信息顺序（用户 2026-12-16 要求，Lead 已确认）：
/// 封面/类型角标 → 标题 + 中文标题 → 来源 · **发布时间**（书库显示"最近活动/入库"）·
/// 字数/时长 → 建议一行 → 主按钮「开始阅读」+ 次动作（换一篇 / 原文链接）+
/// 低调的「不感兴趣」；长按或点 ⓘ 打开完整信息与推荐理由（`showRfSheet`）。
///
/// 两种高度模式：
/// - `fillHeight: false`：按内容自撑（v2.39 单卡模式 / 测试直接量内容高度）；
/// - `fillHeight: true`：填满外层固定高度（PageView 每页等高的轮播卡）；余量由
///   建议与按钮之间的 `Spacer` 吸收，按钮仍贴底、翻页不抖。
library;

import 'package:flutter/material.dart';

import '../../../config/v4_theme.dart';
import '../../../services/material_daily.dart';
import '../../../widgets/art_cover.dart';
import '../../../widgets/rf/rf.dart';

class MaterialHubDailyCard extends StatelessWidget {
  final MaterialHubDaily data;
  final DateTime now;

  /// true = 填满外层给定高度（轮播 PageView）；false = 内容自撑。
  final bool fillHeight;

  final ValueChanged<MaterialHubDaily> onOpenDaily;
  final ValueChanged<MaterialHubDaily>? onOpenOriginal;
  final ValueChanged<MaterialHubDaily>? onHideDaily;
  final VoidCallback onShuffleDaily;

  const MaterialHubDailyCard({
    super.key,
    required this.data,
    required this.now,
    this.fillHeight = false,
    required this.onOpenDaily,
    this.onOpenOriginal,
    this.onHideDaily,
    required this.onShuffleDaily,
  });

  /// 轮播卡固定高度（PageView 必须有确定高度）：按系统字号分段放大。
  ///
  /// 为什么固定：`PageView` 需要确定的视口高度；若按内容高度逐张变，翻页时整块
  /// 会上下跳。实测露边卡宽（约 328dp）下长标题卡内容高度：1.0 → 438、
  /// 1.05 → 466（元信息折第二行）、1.15 → 480、1.3 → 501、1.35 → 505；
  /// 这里每个刻度都留 12–21px 余量（内部 `Spacer` 吸收），保证 1.0–1.4 都不溢出、
  /// 按钮贴底。分段是因为 1.05 元信息折行会多一跳，线性公式会在中间刻度溢出。
  static double carouselHeight(BuildContext context) {
    final double raw = MediaQuery.textScalerOf(context).scale(1.0);
    final double s = raw.clamp(1.0, 1.35);
    if (s <= 1.05) return 450 + (s - 1.0) / 0.05 * 32; // 1.0 → 450；1.05 → 482
    if (s <= 1.15) return 482 + (s - 1.05) / 0.10 * 14; // 1.05 → 482；1.15 → 496
    if (s <= 1.3) return 496 + (s - 1.15) / 0.15 * 22; // 1.15 → 496；1.3 → 518
    return 518 + (s - 1.3) / 0.05 * 8; // 1.3 → 518；1.35 → 526
  }

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final MaterialHubDaily d = data;
    final Widget body = Padding(
      padding: const EdgeInsets.fromLTRB(RfGap.md, RfGap.sm, RfGap.md, RfGap.sm),
      child: _body(context, s, d, withSpacer: fillHeight),
    );
    return GestureDetector(
      onLongPress: () => _showPreview(context, d),
      child: RfCard(
        radius: RfRadius.card,
        padding: EdgeInsets.zero,
        clip: true,
        onTap: () => onOpenDaily(d),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            ArtCover(
              title: d.title,
              kind: d.kind,
              imageUrl: d.coverUrl,
              height: 148,
              radius: 0,
              levelLabel: d.levelLabel.isEmpty ? null : d.levelLabel,
              // 封面上只留左上「类型」+ 左下「Lv」；右下不再重复同一行类型小字
              // （Lead 2026-12-16 下午：重复灰字 slop，保留一处即可）。
              showKindText: false,
            ),
            if (fillHeight)
              Expanded(child: body)
            else
              body,
          ],
        ),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    V4Skin s,
    MaterialHubDaily d, {
    required bool withSpacer,
  }) {
    final String timeLabel = materialDailyTimeLabel(d, now: now);
    final List<Widget> meta = <Widget>[
      if (d.knownPercent != null)
        _metaItem(s, Icons.speed_rounded,
            '已知 ${d.knownPercent!.toStringAsFixed(0)}%'),
      if (d.wordCount > 0) _metaItem(s, Icons.notes_rounded, '${d.wordCount} 词'),
      if (d.estMinutes > 0)
        _metaItem(s, Icons.timer_outlined, '约 ${d.estMinutes} 分钟'),
    ];
    return Column(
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
                onTap: () => _showPreview(context, d),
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
                  style: RfType.label(s).copyWith(fontWeight: FontWeight.w700),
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
                child: Icon(Icons.auto_awesome_rounded, size: 13, color: s.accent),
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
        if (withSpacer) const Spacer(),
        Row(
          children: <Widget>[
            Expanded(
              child: RfPrimaryButton(
                label: '开始阅读',
                icon: Icons.play_arrow_rounded,
                height: 46,
                onPressed: () => onOpenDaily(d),
              ),
            ),
            const SizedBox(width: RfGap.xs),
            RfSecondaryButton(
              label: '换一篇',
              icon: Icons.refresh_rounded,
              height: 46,
              onPressed: onShuffleDaily,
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
                // 次要动作弱化成灰字（与「不感兴趣」同排低调，不抢主按钮）
                color: s.inkSoft,
                onPressed: () => onOpenOriginal?.call(d),
              ),
            const Spacer(),
            // 「不感兴趣」:用户点过一次以后,这篇不再出现在推荐里
            // (账本跨会话,见 services/material_hide_ledger.dart)
            if (onHideDaily != null)
              Tooltip(
                message: '不感兴趣',
                child: RfTertiaryButton(
                  label: '不感兴趣',
                  icon: Icons.thumb_down_alt_outlined,
                  color: s.inkFaint,
                  onPressed: () => onHideDaily!(d),
                ),
              ),
          ],
        ),
      ],
    );
  }

  /// 长按 / 点 ⓘ 预览：完整标题 + 中文标题 + 来源/发布时间 + 为什么推这篇 + 口径说明。
  void _showPreview(BuildContext context, MaterialHubDaily d) {
    // 长按预览里也要能看到发布时间 / 最近活动（元信息行最前面就是它）
    final String metaLine = d.metaLineWith(now: now);
    showRfSheet<void>(
      context: context,
      title: d.title,
      primaryLabel: '开始阅读',
      onPrimary: () {
        Navigator.of(context).pop();
        onOpenDaily(d);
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
