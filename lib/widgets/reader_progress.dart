/// 阅读器 v2.39 的**常驻进度**（对齐全局 Rf 玻璃语言）。
///
/// 历史：C 方案（2026-11-06）用「顶部 % 胶囊 + 右侧 96px 竖轨 + 贴底 2px 线」。
/// v2.39 阅读器重做后：
/// - 顶部右侧 = 玻璃进度胶囊（点开「回到顶部 / 跳到底部」）；
/// - 底部玻璃工具坞顶边 = 3px 进度线（`ReaderProgressLine`）；
/// - 右侧竖轨去掉（工具坞 + 顶栏已经足够有"位置感"，少一个悬浮件不压正文）；
/// - 工具箱进度卡里复用 `ReaderProgressBar`。
///
/// 两个常驻组件都只吃 `ValueListenable<double>`（0~1），配合页面里的
/// `ValueNotifier` —— 滚动每帧只重建这 2 个像素级组件，不 setState 整屏。
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../config/v4_theme.dart';
import 'rf/rf.dart';

/// 顶部右侧的「% 胶囊」（玻璃底 + 1px 高光边，点开跳段菜单）。
class ReaderProgressBadge extends StatelessWidget {
  const ReaderProgressBadge({
    super.key,
    required this.progress,
    this.onTap,
  });

  final ValueListenable<double> progress;

  /// 点胶囊：打开「回到顶部 / 跳到底部」菜单
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return ValueListenableBuilder<double>(
      valueListenable: progress,
      builder: (_, raw, _) {
        final pct = (raw.clamp(0.0, 1.0) * 100).round();
        return RfTapScale(
          onTap: onTap,
          child: Container(
            key: const ValueKey<String>('reader-progress-badge'),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: s.glass,
              borderRadius: BorderRadius.circular(RfRadius.pill),
              border: Border.all(color: RfGlass.edge(s)),
            ),
            child: Text(
              '$pct%',
              key: const ValueKey<String>('reader-rail-percent'),
              style: TextStyle(
                fontSize: 12,
                height: 1.2,
                letterSpacing: -0.2,
                fontWeight: FontWeight.w800,
                color: s.ink,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 3px 进度线（贴工具坞顶边；只吃 `ValueListenable`，每帧只重建自己）。
///
/// 用 `FractionallySizedBox` 而不是 flex 权重：progress=0/1 时权重会退化成 0，
/// 0 宽度的 Expanded 在极限值上会抖一下。
class ReaderProgressLine extends StatelessWidget {
  const ReaderProgressLine({
    super.key,
    required this.progress,
    this.height = 3,
  });

  final ValueListenable<double> progress;
  final double height;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return ValueListenableBuilder<double>(
      valueListenable: progress,
      builder: (_, raw, _) {
        final ratio = raw.clamp(0.0, 1.0);
        return RepaintBoundary(
          child: SizedBox(
            height: height,
            width: double.infinity,
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                ColoredBox(color: s.hairline),
                FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: ratio,
                  child: ColoredBox(color: s.accent),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 纯展示用的一行进度条（给定 0~1 的静态值；工具箱 / 翻译弹层里一次性渲染）。
class ReaderProgressBar extends StatelessWidget {
  const ReaderProgressBar({
    super.key,
    required this.ratio,
    this.height = 4,
  });

  final double ratio;
  final double height;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            ColoredBox(color: s.hairline),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: ratio.clamp(0.0, 1.0),
              child: ColoredBox(color: s.accent),
            ),
          ],
        ),
      ),
    );
  }
}
