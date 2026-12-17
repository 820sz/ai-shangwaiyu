/// 材料中心 · 频道页的「卡片件」（v2.39 重设计）。
///
/// 三块：
/// - [MaterialChannelMetaCard]：发现 Tab 顶部的结果摘要 + 过期/更新状态 +
///   说明/花费 + 「换一批 / 恢复已隐藏」；
/// - [MaterialChannelIntroCard]：还没找过时的引导卡（整屏唯一 `RfHeroCard`）；
/// - [MaterialChannelMineCard]：「我的」Tab 的材料卡（含最近更新时间）。
///
/// 与 [MaterialResultCard]（`widgets/material_result_list.dart`）的分工：
/// 结果卡是频道页与自由搜/按需找共用的；这里的卡只服务频道页。
library;

import 'package:flutter/material.dart';

import '../../../config/v4_theme.dart';
import '../../../services/material_library.dart';
import '../../../widgets/material_result_list.dart';
import '../../../widgets/rf/rf.dart';
import '../../../widgets/shelf_cover_grid.dart';

/// 搜索过程卡（默认折叠）：跑完只留一行「搜索过程 · N 步」，点开看时间线。
///
/// [timeline] 由页面传入（展开时才构建 `SearchTimeline`），这里只管 Rf 外壳。
class MaterialChannelProcessCard extends StatelessWidget {
  const MaterialChannelProcessCard({
    super.key,
    required this.running,
    required this.expanded,
    required this.onToggle,
    required this.stepCount,
    this.timeline,
  });

  final bool running;
  final bool expanded;
  final VoidCallback onToggle;
  final int stepCount;
  final Widget? timeline;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return RfCard(
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      radius: 20,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          RfTapScale(
            onTap: onToggle,
            child: Row(
              children: <Widget>[
                Icon(
                  running ? Icons.autorenew_rounded : Icons.timeline_rounded,
                  size: 17,
                  color: s.accent,
                ),
                const SizedBox(width: RfGap.xs),
                Expanded(
                  child: Text(
                    running ? '正在找材料（点开看过程）' : '搜索过程 · $stepCount 步',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: RfType.rowTitle(s),
                  ),
                ),
                Text(
                  expanded ? '收起' : '展开',
                  style: RfType.label(s).copyWith(
                    color: s.accent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Icon(
                  expanded
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                  size: 18,
                  color: s.inkFaint,
                ),
              ],
            ),
          ),
          if (expanded && timeline != null) ...<Widget>[
            const SizedBox(height: RfGap.xs),
            timeline!,
          ],
        ],
      ),
    );
  }
}

/// 发现 Tab 的结果摘要卡：**上次结果 · 时间 · N 篇** + 更新状态 + 动作。
///
/// 状态文案由页面决定（页面知道现在是在自动更新、刚更新完还是更新失败）：
/// - 正在更新：`已过期（3 小时前）· 正在更新…`（带转圈）；
/// - 刚更新完：`已更新 · 刚刚`；
/// - 更新失败：`更新失败，先看上次结果（3 小时前）`（低饱和危险色）。
class MaterialChannelMetaCard extends StatelessWidget {
  const MaterialChannelMetaCard({
    super.key,
    required this.summary,
    required this.onSwap,
    this.swapping = false,
    this.hiddenCount = 0,
    this.onRestoreHidden,
    this.status,
    this.statusBusy = false,
    this.statusFailed = false,
    this.updated = false,
    this.notes = const <String>[],
    this.costLine,
    this.hint,
  });

  /// 主摘要行：`上次结果 · 12-15 22:03 · 12 篇 · 第 1/2 页`
  final String summary;

  /// 换一批（进行中/自动更新中传 null → 禁用态，不抢动作）
  final VoidCallback? onSwap;

  /// 正在进行「换一批」（文案变「正在换…」；自动更新不算）
  final bool swapping;

  /// 被「不感兴趣」隐藏的条数（>0 才出现恢复入口）
  final int hiddenCount;
  final VoidCallback? onRestoreHidden;

  /// 更新状态行（null = 不显示，如快照仍新鲜）
  final String? status;
  final bool statusBusy;
  final bool statusFailed;

  /// 更新成功（勾号 + 强调色；失败优先）
  final bool updated;

  /// 运行说明（质量过滤汇总等，最多显示 2 行）
  final List<String> notes;

  /// 计费口径：`官方搜索 3 次 · 约 0.015 元（模型未计）`
  final String? costLine;

  /// 诚实提示：`上次结果只存链接;点「开始读」会补抓正文。`
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final String? statusText = (status ?? '').trim().isEmpty ? null : status!.trim();
    return RfCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      radius: 22,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.history_rounded, size: 15, color: s.accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  summary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: RfType.meta(s).copyWith(
                    color: s.ink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          if (statusText != null) ...<Widget>[
            const SizedBox(height: RfGap.xs),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SizedBox(
                  width: 16,
                  height: 16,
                  child: statusBusy
                      ? Padding(
                          padding: const EdgeInsets.all(2),
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(s.accent),
                          ),
                        )
                      : Icon(
                          statusFailed
                              ? Icons.error_outline_rounded
                              : updated
                                  ? Icons.check_circle_rounded
                                  : Icons.autorenew_rounded,
                          size: 15,
                          color: statusFailed
                              ? rfDanger(context)
                              : s.accent,
                        ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    statusText,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: RfType.meta(s).copyWith(
                      color: statusFailed ? rfDanger(context) : s.accent,
                      fontWeight: FontWeight.w700,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (notes.isNotEmpty || (costLine ?? '').trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: RfGap.xs),
            if (notes.isNotEmpty)
              Text(
                notes.take(2).join(' · '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: RfType.metaFaint(s).copyWith(height: 1.45),
              ),
            if ((costLine ?? '').trim().isNotEmpty)
              Padding(
                padding: EdgeInsets.only(top: notes.isEmpty ? 0 : 2),
                child: Text(
                  costLine!.trim(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: RfType.metaFaint(s).copyWith(height: 1.45),
                ),
              ),
          ],
          if ((hint ?? '').trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: RfGap.xxs),
            Text(
              hint!.trim(),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: RfType.metaFaint(s).copyWith(height: 1.45),
            ),
          ],
          const SizedBox(height: RfGap.sm),
          Wrap(
            spacing: RfGap.xs,
            runSpacing: RfGap.xs,
            children: <Widget>[
              // Rf 按钮在 Wrap 的松约束下会被撑成整宽；套 `Row(min)` 按内容自撑。
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  RfSecondaryButton(
                    label: swapping ? '正在换…' : '换一批',
                    icon: Icons.shuffle_rounded,
                    height: 36,
                    onPressed: onSwap,
                  ),
                ],
              ),
              if (hiddenCount > 0)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    RfSecondaryButton(
                      label: '恢复已隐藏（$hiddenCount 条）',
                      icon: Icons.visibility_outlined,
                      height: 36,
                      onPressed: onRestoreHidden,
                    ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 还没找过时的引导卡：整屏唯一 `RfHeroCard` + 唯一主按钮。
class MaterialChannelIntroCard extends StatelessWidget {
  const MaterialChannelIntroCard({
    super.key,
    required this.scopeLabel,
    required this.intro,
    required this.onStart,
    this.queries = const <String>[],
    this.running = false,
  });

  /// `整个方向` / `已选 1 个子分类`
  final String scopeLabel;
  final String intro;
  final VoidCallback onStart;
  final List<String> queries;
  final bool running;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return RfHeroCard(
      eyebrow: scopeLabel,
      title: '在这个频道里找真实材料',
      meta: '公开源 + DeepSeek 官方搜索 · 每条都有真实链接',
      actionLabel: running ? '正在找…' : '开始找真实材料',
      onAction: running ? null : onStart,
      actionIcon: Icons.auto_awesome,
      bottom: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            intro,
            style: RfType.meta(s).copyWith(color: s.inkSoft, height: 1.5),
          ),
          if (queries.isNotEmpty) ...<Widget>[
            const SizedBox(height: RfGap.xs),
            Text(
              '检索词:${queries.take(3).join(' · ')}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: RfType.metaFaint(s).copyWith(height: 1.45),
            ),
          ],
          const SizedBox(height: RfGap.xs),
          Text(
            '每次最多抓 8 篇正文;官方搜索按成功请求计费(几厘到几分钱)。',
            style: RfType.metaFaint(s).copyWith(height: 1.45),
          ),
        ],
      ),
    );
  }
}

/// 「我的」Tab 的材料卡：真封面才显示封面；文字版式含**最近更新时间**。
///
/// 长按 / 右上「⋯」都进同一个管理面板（打开 / 改中文名 / 从频道移除 / 删除）。
class MaterialChannelMineCard extends StatelessWidget {
  const MaterialChannelMineCard({
    super.key,
    required this.item,
    required this.saved,
    required this.onTap,
    required this.onManage,
    this.coverImageProvider,
  });

  final ShelfItem item;
  final bool saved;
  final VoidCallback onTap;
  final VoidCallback onManage;

  /// **仅测试/真实渲染用**的本地封面源（生产 null → `Image.network(item.coverUrl)`）。
  final ImageProvider? coverImageProvider;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final String titleCn = item.titleCn.trim();
    final String title = titleCn.isNotEmpty ? titleCn : item.title;
    final String titleEn = item.title.trim() == title ? '' : item.title.trim();
    final bool hasCover = shelfCoverHasImage(item.coverUrl);
    final List<String> metaParts = <String>[
      if (item.wordCount > 0) '${item.wordCount} 词',
      if (item.estMinutes > 0) '约 ${item.estMinutes} 分钟',
      if (item.cefr.isNotEmpty) item.cefr,
    ];
    final DateTime? updatedAt = item.updatedAt;
    // `ShelfItem.percent` 是 0~100 的口径（与 `progressLabel` 一致），不是 0~1。
    final double progress =
        item.finished ? 1.0 : (item.percent / 100).clamp(0.0, 1.0);
    final String updatedLabel = updatedAt == null
        ? '最近更新 未知'
        : '最近更新 ${materialResultFormatDay(updatedAt)}';
    return RfCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      radius: 22,
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (hasCover) ...<Widget>[
            MaterialResultCoverThumb(
              url: item.coverUrl!,
              title: item.title,
              kind: item.kind,
              width: 58,
              height: 76,
              radius: 12,
              imageProvider: coverImageProvider,
            ),
            const SizedBox(width: RfGap.sm),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: RfType.cardTitle(s).copyWith(height: 1.32),
                        ),
                      ),
                    ),
                    RfHeaderAction(
                      icon: Icons.more_horiz_rounded,
                      onTap: onManage,
                      tooltip: '管理',
                      size: 18,
                      dimension: 28,
                    ),
                  ],
                ),
                if (titleEn.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    titleEn,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: RfType.meta(s).copyWith(color: s.inkSoft),
                  ),
                ],
                if (metaParts.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(
                    metaParts.join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: RfType.meta(s).copyWith(color: s.inkSoft),
                  ),
                ],
                const SizedBox(height: RfGap.xs),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(RfRadius.pill),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 4,
                          backgroundColor: s.hairline,
                          color: s.accent,
                        ),
                      ),
                    ),
                    const SizedBox(width: RfGap.xs),
                    Text(
                      item.progressLabel,
                      style: RfType.metaFaint(s),
                    ),
                  ],
                ),
                const SizedBox(height: RfGap.xs),
                Wrap(
                  spacing: RfGap.xs,
                  runSpacing: RfGap.xxs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Text(
                      updatedLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: RfType.meta(s).copyWith(
                        color: updatedAt == null ? s.inkFaint : s.accent,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (saved) const RfTag(label: '已保存', solid: true),
                    RfTag(
                      label: MaterialLibrary.kindLabel(item.kind),
                      tintIndex: 1,
                    ),
                    if (item.origin == 'import')
                      const RfTag(label: '导入', tintIndex: 2),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
