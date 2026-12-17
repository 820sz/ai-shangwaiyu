/// 听力单集列表行（v2.41）：左侧真封面缩略图 + 标题/副标 + 右 tag/箭头。
///
/// 为什么新建而不是改 `RfListRow`：公共列表行没有图片槽，按约定不动
/// `lib/widgets/rf/**`；这里照 RfListRow 的视觉（34 图标底座 → 46 圆角缩略图、
/// 同一套行高/分割线/箭头/tag）做听力专用版本。
///
/// 缩略图数据源与播放页 200 大图**同一份缓存**：
/// 1. `ListeningArtworkService.cached(ep.id)` 有本地文件 → `Image.file`（播放页
///    下过图，列表秒开；不重复下载）；
/// 2. 没有文件 → 用解过 CDN 包装的 RSS 图 / 旧封面缓存 / 本地缓存记录 URL →
///    `Image.network`（只对可见行懒加载；不批量抓页、不为每行下 1.7MB 原图）；
/// 3. 无图 / 加载失败 → 耳机图标渐变占位（不画假封面）。
library;

import 'dart:io';

import 'package:flutter/material.dart';

import '../../../config/v4_theme.dart';
import '../../../services/listening/listening_artwork.dart';
import '../../../services/listening/listening_catalog.dart';
import '../../../services/listening/listening_cover.dart';
import '../../../services/material_cover_backfill.dart'
    show usableMaterialCoverUrl;
import '../../../widgets/rf/rf.dart';

/// 列表缩略图根节点 key（测试用）。
ValueKey<String> listeningThumbKey(String episodeId) =>
    ValueKey<String>('listening-thumb-$episodeId');

/// 列表缩略图里真实图片节点的 key（测试用；无图时不存在）。
ValueKey<String> listeningThumbImageKey(String episodeId) =>
    ValueKey<String>('listening-thumb-image-$episodeId');

/// 列表行的真封面缩略图（46×46 圆角 12，可调）+ 干净占位。
class ListeningEpisodeThumb extends StatelessWidget {
  const ListeningEpisodeThumb({
    super.key,
    required this.episode,
    this.size = 46,
    this.tintIndex = 0,
    this.placeholderIcon = Icons.headphones_rounded,
  });

  final ListeningEpisode episode;
  final double size;
  final int tintIndex;
  final IconData placeholderIcon;

  Widget _placeholder(V4Skin s, String id) => Container(
        key: ValueKey<String>('listening-thumb-placeholder-$id'),
        decoration: BoxDecoration(
          gradient: RfGlass.tileGradient(s, tintIndex),
          borderRadius: BorderRadius.circular(_radius),
        ),
        alignment: Alignment.center,
        child: Icon(placeholderIcon, size: size * 0.42, color: s.ink),
      );

  double get _radius => (size * 0.26).clamp(10, 14).toDouble();

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final String id = episode.id.trim();
    final Widget placeholder = _placeholder(s, id);

    String? url;
    if (id.isNotEmpty) {
      // ① 与播放页同一份本地大图缓存（有就直接 Image.file）
      final ListeningArtwork? cached = ListeningArtworkService.cached(id);
      final String file = (cached?.filePath ?? '').trim();
      if (file.isNotEmpty) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(_radius),
          child: SizedBox(
            key: listeningThumbKey(id),
            width: size,
            height: size,
            child: Image.file(
              File(file),
              key: listeningThumbImageKey(id),
              fit: BoxFit.cover,
              gaplessPlayback: true,
              // 本地缓存解码头一帧前也先显示干净占位；不要留透明空格。
              frameBuilder: (
                BuildContext context,
                Widget child,
                int? frame,
                bool wasSynchronouslyLoaded,
              ) =>
                  wasSynchronouslyLoaded || frame != null
                      ? child
                      : placeholder,
              errorBuilder: (_, _, _) => placeholder,
            ),
          ),
        );
      }
      // ② 只有 URL：本地缓存记录的 URL → 旧封面缓存 → RSS（解 CDN 包装）
      final String? cachedUrl = ListeningArtworkService.cachedUrl(id);
      if (usableMaterialCoverUrl(cachedUrl)) {
        url = cachedUrl!.trim();
      } else {
        final String? legacy = ListeningCoverService.cachedUrl(id);
        if (usableMaterialCoverUrl(legacy)) url = legacy!.trim();
      }
    }
    if (url == null) {
      final String? rss = unwrapCoverUrl(episode.imageUrl);
      if (usableMaterialCoverUrl(rss)) url = rss!.trim();
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(_radius),
      child: SizedBox(
        key: listeningThumbKey(id),
        width: size,
        height: size,
        child: url == null
            ? placeholder
            : Image.network(
                url,
                key: listeningThumbImageKey(id),
                fit: BoxFit.cover,
                gaplessPlayback: true,
                // 关键：Image.network 在首块数据/首帧到达前 loadingBuilder 的
                // progress 是 null，旧写法 `progress == null ? child : placeholder`
                // 会返回一张空 RawImage → 46px 格子全白（模拟机实测多行空白）。
                // 用 frameBuilder 在首帧前始终画占位，首帧到了再换成真图。
                frameBuilder: (
                  BuildContext context,
                  Widget child,
                  int? frame,
                  bool wasSynchronouslyLoaded,
                ) =>
                    wasSynchronouslyLoaded || frame != null
                        ? child
                        : placeholder,
                errorBuilder: (_, _, _) => placeholder,
              ),
      ),
    );
  }
}

/// 听力单集列表行：缩略图 + 标题 + 一句副标 + 可选 trailing/chevron。
///
/// 视觉与 `RfListRow` 对齐（13.5 w700 标题 / 12 meta 副标 / 底部 hairline /
/// 右 chevron），只把左侧 34 图标换成 46 真封面缩略图。
class ListeningEpisodeRow extends StatelessWidget {
  const ListeningEpisodeRow({
    super.key,
    required this.episode,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.showChevron = true,
    this.last = false,
    this.tintIndex = 0,
    this.thumbSize = 46,
    this.padding = const EdgeInsets.symmetric(vertical: 9),
  });

  final ListeningEpisode episode;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool showChevron;
  final bool last;
  final int tintIndex;
  final double thumbSize;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final Widget row = Container(
      padding: padding,
      decoration: BoxDecoration(
        border: last
            ? null
            : Border(bottom: BorderSide(color: RfGlass.hairline(s))),
      ),
      child: Row(
        children: <Widget>[
          ListeningEpisodeThumb(
            episode: episode,
            size: thumbSize,
            tintIndex: tintIndex,
          ),
          const SizedBox(width: RfGap.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  episode.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: RfType.rowTitle(s),
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: RfType.meta(s),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...<Widget>[
            const SizedBox(width: RfGap.xs),
            trailing!,
          ],
          if (showChevron) ...<Widget>[
            const SizedBox(width: 2),
            Icon(Icons.chevron_right_rounded, size: 18, color: s.inkFaint),
          ],
        ],
      ),
    );
    if (onTap == null) return row;
    return RfTapScale(onTap: onTap, child: row);
  }
}
