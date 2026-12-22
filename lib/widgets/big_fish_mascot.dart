/// 大肥鱼主题的角色素材与小组件（v2.43）。
///
/// 纪律：
/// - 只有 `V4Flavor.fish` 时才显示这些角色素材；默认明亮果冻完全不受影响；
/// - 素材是透明 WebP，来自 `docs/ui-preview/theme-bigfish/` 已确认的 GPT 概念稿；
/// - 只做装饰、不接点击、不进语义树；每个页面克制使用，不抢正文和主按钮。
library;

import 'package:flutter/material.dart';

import '../config/v4_theme.dart';

/// 六张已定稿素材的逻辑名（对应 `assets/images/bigfish/bigfish_<file>.webp`）。
enum BigFishArt {
  /// 开屏主视觉：女仆装抱鲸鱼玩偶坐在书上
  splash('splash'),

  /// 退出趴睡：冬装鲸鱼帽、趴鲸鱼抱枕
  exitSleep('exit_sleep'),

  /// AI 助手头像：软萌浅笑（v2）
  avatar('avatar'),

  /// 阅读器文末：趴在书堆旁合上书
  readerEnd('reader_end'),

  /// 材料中心坐姿：抱书坐在卡片上沿
  sit('sit'),

  /// 顶一只/探头：头 + 双手搭在卡片上沿
  peek('peek'),

  /// 思考中：托腮 + 小思考泡泡（替换鱼主题里的鲸鱼尾思考态）
  think('think'),

  /// 鲸鱼小标志：圆滚滚小蓝鲸，做气泡/页眉/水印的轻元素
  whaleMark('whale_mark');

  const BigFishArt(this.file);

  /// 文件名里 `bigfish_` 之后的片段。
  final String file;

  String get assetPath => 'assets/images/bigfish/bigfish_$file.webp';
}

/// 所有已打包的大肥鱼素材（渲染测试/预加载用）。
const List<String> kBigFishAssetPaths = <String>[
  'assets/images/bigfish/bigfish_splash.webp',
  'assets/images/bigfish/bigfish_exit_sleep.webp',
  'assets/images/bigfish/bigfish_avatar.webp',
  'assets/images/bigfish/bigfish_reader_end.webp',
  'assets/images/bigfish/bigfish_sit.webp',
  'assets/images/bigfish/bigfish_peek.webp',
  'assets/images/bigfish/bigfish_think.webp',
  'assets/images/bigfish/bigfish_whale_mark.webp',
];

/// 当前是不是大肥鱼主题（默认主题永远 false）。
bool isBigFishTheme(BuildContext context) =>
    V4Skin.of(context).flavor == V4Flavor.fish;

/// 透明角色图。加载失败就什么都不画，绝不退回一张假图或裂图。
///
/// 调用方负责给宽/高之一；给高的同时按等比算宽（`SizedBox` + `BoxFit.contain`）。
class BigFishArtImage extends StatelessWidget {
  const BigFishArtImage({
    super.key,
    required this.asset,
    this.height,
    this.width,
    this.fit = BoxFit.contain,
    this.alignment = Alignment.center,
  });

  final BigFishArt asset;
  final double? height;
  final double? width;
  final BoxFit fit;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      asset.assetPath,
      height: height,
      width: width,
      fit: fit,
      alignment: alignment,
      filterQuality: FilterQuality.medium,
      excludeFromSemantics: true,
      errorBuilder: (BuildContext _, Object _, StackTrace? _) => SizedBox(
        width: width,
        height: height,
      ),
    );
  }
}

/// 区块标题右侧的小「顶一只」：只在大肥鱼主题显示，其他主题宽度为 0。
class BigFishSectionPeek extends StatelessWidget {
  const BigFishSectionPeek({super.key, this.height = 34});

  final double height;

  @override
  Widget build(BuildContext context) {
    if (!isBigFishTheme(context)) return const SizedBox.shrink();
    return IgnorePointer(
      child: ExcludeSemantics(
        child: BigFishArtImage(asset: BigFishArt.peek, height: height),
      ),
    );
  }
}

/// 角色旁边的小对话泡（只在主题里用；文字是短句，不接功能说明）。
class BigFishSpeech extends StatelessWidget {
  const BigFishSpeech({
    super.key,
    required this.text,
    this.maxWidth = 196,
    this.fontSize = 11.5,
  });

  final String text;
  final double maxWidth;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return Container(
      constraints: BoxConstraints(maxWidth: maxWidth),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: s.surface.withValues(alpha: s.dark ? 0.94 : 0.96),
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(14),
          topRight: Radius.circular(14),
          bottomLeft: Radius.circular(14),
          bottomRight: Radius.circular(4),
        ),
        border: Border.all(color: s.accent.withValues(alpha: 0.18)),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: s.accent.withValues(alpha: s.dark ? 0.18 : 0.10),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: BigFishArtImage(
              asset: BigFishArt.whaleMark,
              height: 15,
            ),
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: fontSize,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: s.inkSoft,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 预热素材（只给渲染/截图测试用；线上 Image 自己会缓存）。
Future<void> precacheBigFishAssets(BuildContext context) async {
  for (final String asset in kBigFishAssetPaths) {
    await precacheImage(AssetImage(asset), context);
  }
}
