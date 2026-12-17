/// 材料中心「按方向找」的结果卡与元信息卡（v2.40，Rf 玻璃语言）。
///
/// 为什么新开一组而不是改 `MaterialResultCard`：`MaterialResultCard` 还服务
/// 「按需求 / 自由搜」的付费搜索结果（覆盖率/权威度/估算难度那些字段在那条链路
/// 有依据、不能删）；「按方向找」是**读公开源新文章**，卡片要彻底去 slop：
/// - 只有：类型小图标/可选真封面 + **中文译名主标题**（2 行 17 w700）+
///   **英文原题副标题**（2 行 12.5 inkSoft；没译出时只显示英文主标题，不重复）+
///   来源名 + 发布时间（`materialDateFormatDay`：今天/昨天/N 天前/MM-DD）；
/// - 动作：主按钮「开始读」+ 收藏图标（tooltip 保存到我的）+ 溢出菜单（打开原文 /
///   不感兴趣）；**没有** snippet 站点简介、覆盖率、B2、权威度、「DeepSeek 搜索」、
///   三颗大按钮、独立「不感兴趣」文字行、成本/搜索关键词。
library;

import 'package:flutter/material.dart';

import '../../../config/v4_theme.dart';
import '../../../services/feed_date.dart';
import '../../../services/material_cover_backfill.dart'
    show usableMaterialCoverUrl;
import '../../../widgets/rf/rf.dart';

/// 「按方向找」结果卡（中文主标题 + 英文原题副题 + 来源 + 日期 + 开始读/收藏/更多）。
class MaterialDirectionArticleCard extends StatelessWidget {
  const MaterialDirectionArticleCard({
    super.key,
    required this.title,
    required this.titleCn,
    required this.sourceLabel,
    required this.kind,
    this.publishedAt,
    this.imageUrl,
    this.coverImageProvider,
    this.saved = false,
    this.busy = false,
    this.unavailableHint,
    this.onRead,
    this.onSave,
    this.onMore,
  });

  /// 英文原题（真题可能是中文原题）
  final String title;

  /// 中文译名（'' = 还没译出 / 原题本身就是中文）
  final String titleCn;
  final String sourceLabel;
  final String kind;
  final DateTime? publishedAt;

  /// 真实封面地址（v2.41：104×104 醒目真封面；null/不可用 → 类型占位，不画假图）。
  final String? imageUrl;

  /// **仅测试/真实渲染注入**的图片源（本地 fixture）；生产永远 null →
  /// 有可用 [imageUrl] 时走 `Image.network`。
  final ImageProvider? coverImageProvider;
  final bool saved;

  /// 打开正文/入库中（主按钮转圈）
  final bool busy;

  /// 抓不到正文时的一句解释（有才显示；不是常驻灰字）
  final String? unavailableHint;
  final VoidCallback? onRead;
  final VoidCallback? onSave;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final String cn = titleCn.trim();
    final bool hasCn = cn.isNotEmpty;
    final String mainTitle = hasCn ? cn : title;
    final String subTitle = hasCn ? title : '';
    final String dateLabel = publishedAt == null
        ? ''
        : materialDateFormatDay(publishedAt!);
    final String hint = (unavailableHint ?? '').trim();
    return RfCard(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _LeadingCover(
                imageUrl: imageUrl,
                kind: kind,
                title: mainTitle,
                imageProvider: coverImageProvider,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      mainTitle,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: RfType.cardTitle(s).copyWith(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        height: 1.32,
                      ),
                    ),
                    if (subTitle.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 3),
                      Text(
                        subTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: RfType.meta(s).copyWith(
                          fontSize: 12.5,
                          color: s.inkSoft,
                          height: 1.4,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            sourceLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: RfType.meta(s).copyWith(
                              fontSize: 12.5,
                              color: s.inkSoft,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (dateLabel.isNotEmpty) ...<Widget>[
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: Text(
                              '·',
                              style: RfType.metaFaint(s),
                            ),
                          ),
                          Text(
                            dateLabel,
                            maxLines: 1,
                            style: RfType.meta(s).copyWith(
                              fontSize: 12.5,
                              color: s.accent,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (hint.isNotEmpty) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              hint,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: RfType.metaFaint(s).copyWith(height: 1.45),
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              // Rf 主按钮在 Row 里按内容自撑（不占整宽；整屏主行动仍是"开始读"）
              RfPrimaryButton(
                label: '开始读',
                icon: Icons.menu_book_rounded,
                expand: false,
                height: 38,
                loading: busy,
                onPressed: busy ? null : onRead,
              ),
              const Spacer(),
              RfHeaderAction(
                icon: saved
                    ? Icons.bookmark_rounded
                    : Icons.bookmark_border_rounded,
                tooltip: saved ? '已在我的' : '保存到我的',
                onTap: busy || saved ? null : onSave,
                size: 19,
                dimension: 32,
                glass: true,
                color: saved ? s.accent : s.inkSoft,
              ),
              const SizedBox(width: 6),
              RfHeaderAction(
                icon: Icons.more_horiz_rounded,
                tooltip: '更多',
                onTap: onMore,
                size: 19,
                dimension: 32,
                glass: true,
                color: s.inkSoft,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 左侧：v2.41 恢复**醒目真封面**（104×104 圆角方图）。
///
/// - 有可用真图（`imageUrl` 为 http(s)，或测试/渲染注入了本地图片源）→ 铺满
///   裁切显示；加载中/失败回落到类型占位（不画渐变假封面图，不留破图）；
/// - 没图 → 类型图标底座（浅/深跟随 V4Skin 渐变），保住"材料爬图"权重但不编造图。
/// 「我的」卡封面来自 `materials.cover_url`（入库时写入同一张图）。
class _LeadingCover extends StatelessWidget {
  const _LeadingCover({
    required this.imageUrl,
    required this.kind,
    required this.title,
    this.imageProvider,
  });

  final String? imageUrl;
  final String kind;
  final String title;
  final ImageProvider? imageProvider;

  /// 卡片封面基准尺寸（与 12px 卡内边距 + 标题列并排；393 宽下约 1/3 宽）。
  static const double size = 104;
  static const double radius = 18;

  static IconData _iconOf(String kind) => switch (kind.trim().toLowerCase()) {
        'news' => Icons.public_rounded,
        'paper' => Icons.science_outlined,
        'book' || 'textbook' => Icons.auto_stories_rounded,
        'exam' => Icons.assignment_outlined,
        _ => Icons.article_outlined,
      };

  static int _tintOf(String kind) => switch (kind.trim().toLowerCase()) {
        'news' => 1,
        'paper' => 2,
        'book' || 'textbook' => 0,
        'exam' => 3,
        _ => 2,
      };

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final String url = (imageUrl ?? '').trim();
    final Widget placeholder = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: RfGlass.tileGradient(s, _tintOf(kind)),
        borderRadius: BorderRadius.circular(radius),
      ),
      alignment: Alignment.center,
      child: Icon(_iconOf(kind), size: 32, color: s.ink),
    );
    final bool usable = usableMaterialCoverUrl(url);
    final ImageProvider? provider =
        imageProvider ?? (usable ? NetworkImage(url) : null);
    if (provider == null) {
      return Semantics(
        image: false,
        label: '$title（无配图）',
        child: SizedBox(width: size, height: size, child: placeholder),
      );
    }
    return Semantics(
      image: true,
      label: title,
      child: SizedBox(
        width: size,
        height: size,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: Image(
            image: provider,
            width: size,
            height: size,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            frameBuilder: (BuildContext context, Widget child, int? frame,
                    bool wasSynchronouslyLoaded) =>
                (wasSynchronouslyLoaded || frame != null) ? child : placeholder,
            errorBuilder: (BuildContext context, Object error,
                    StackTrace? stack) =>
                placeholder,
          ),
        ),
      ),
    );
  }
}

/// 「按方向找」结果区元信息卡：`共 N 篇 · 更新于 HH:mm` + 状态（已更新/正在更新/
/// 更新失败）+ 源未连上说明 + 「换一批 / 恢复已隐藏」。
class MaterialDirectionMetaCard extends StatelessWidget {
  const MaterialDirectionMetaCard({
    super.key,
    required this.summary,
    required this.onSwap,
    this.status,
    this.updated = false,
    this.statusFailed = false,
    this.updating = false,
    this.notes = const <String>[],
    this.hiddenCount = 0,
    this.onRestoreHidden,
    this.onStatusAction,
  });

  /// `共 18 篇 · 更新于 14:30`（0 篇时 `共 0 篇`）
  final String summary;

  /// 换一批 = 池内下一批（下一页）；没更多时页面给「已看完」提示，不在卡片置灰。
  final VoidCallback? onSwap;

  /// 状态行文案（`已更新：18 篇（1 个源未连上）` / `已过期（13 小时前）· 正在更新公开源…`
  /// / `更新失败，先看上次结果（13 小时前）`）
  final String? status;
  final bool updated;
  final bool statusFailed;
  final bool updating;

  /// 源未连上等说明（metaFaint，最多 2 行）
  final List<String> notes;
  final int hiddenCount;
  final VoidCallback? onRestoreHidden;

  /// 状态行可点动作（源未连上/更新失败时 = 重试）；非空时状态行末尾加「· 重试」
  /// 且整行可点（一行内解决，不另起一行灰字）。
  final VoidCallback? onStatusAction;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final String? statusText =
        (status ?? '').trim().isEmpty ? null : status!.trim();
    final Color statusColor = statusFailed ? rfDanger(context) : s.accent;
    final String shownStatus = statusText == null
        ? ''
        : (onStatusAction != null ? '$statusText · 重试' : statusText);
    return RfCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.public_rounded, size: 15, color: s.accent),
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
            Builder(
              builder: (BuildContext context) {
                final Widget row = Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Icon(
                      updating
                          ? Icons.sync_rounded
                          : statusFailed
                              ? Icons.error_outline_rounded
                              : updated
                                  ? Icons.check_circle_rounded
                                  : Icons.info_outline_rounded,
                      size: 15,
                      color: statusColor,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        shownStatus,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: RfType.meta(s).copyWith(
                          color: statusColor,
                          fontWeight: FontWeight.w700,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                );
                return onStatusAction == null
                    ? row
                    : RfTapScale(onTap: onStatusAction, child: row);
              },
            ),
          ],
          if (notes.isNotEmpty) ...<Widget>[
            const SizedBox(height: RfGap.xs),
            Text(
              notes.take(2).join(' · '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: RfType.metaFaint(s).copyWith(height: 1.45),
            ),
          ],
          if (onSwap != null || hiddenCount > 0) ...<Widget>[
            const SizedBox(height: RfGap.sm),
            Wrap(
              spacing: RfGap.xs,
              runSpacing: RfGap.xs,
              children: <Widget>[
                // 换一批在 0 篇时不给（空态下面已有「刷新」，别再摆一颗灰按钮）
                if (onSwap != null)
                  // Rf 按钮在 Wrap 的松约束下会被撑成整宽 → 套 Row(min) 按内容自撑
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      RfSecondaryButton(
                        label: '换一批',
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
        ],
      ),
    );
  }
}

/// 正在更新公开源的简洁过程行（不再有搜索关键词/成本时间线）。
class MaterialDirectionUpdatingCard extends StatelessWidget {
  const MaterialDirectionUpdatingCard({super.key});
  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return RfCard(
      padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
      radius: 20,
      child: Row(
        children: <Widget>[
          Icon(Icons.sync_rounded, size: 17, color: s.accent),
          const SizedBox(width: RfGap.xs),
          Expanded(
            child: Text(
              '正在更新公开源…',
              style: RfType.rowTitle(s),
            ),
          ),
          Text(
            '按发布时间排,稍等片刻',
            style: RfType.metaFaint(s),
          ),
        ],
      ),
    );
  }
}
