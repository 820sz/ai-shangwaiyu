/// 大肥鱼主题的轻元素：鲸鱼小标志、尾鳍、浪花、思考小表情。
///
/// 纪律：
/// - 只在 `V4Flavor.fish` 时显示；颜色一律取 `V4Skin`，不写裸色值；
/// - 都是低对比度的水印/装饰，不接点击、不进语义树、不抢正文；
/// - 尾鳍沿用项目原有的 `assets/images/whale_tail.png`（用户指定形象）并跟随主题色。
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../config/v4_theme.dart';
import 'big_fish_mascot.dart';

/// 鲸鱼小标志：圆滚滚的小蓝鲸，用作气泡前的小图标 / 水印 / 主题选择卡装饰。
class BigFishWhaleMark extends StatelessWidget {
  const BigFishWhaleMark({
    super.key,
    this.height = 18,
    this.width,
    this.opacity = 1,
  });

  final double height;
  final double? width;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: opacity.clamp(0.0, 1.0),
      child: BigFishArtImage(
        asset: BigFishArt.whaleMark,
        height: height,
        width: width,
      ),
    );
  }
}

/// 尾鳍小标记：用现有鲸鱼尾素材按主题色染色；可做水印/装饰。
class BigFishTailMark extends StatelessWidget {
  const BigFishTailMark({
    super.key,
    this.height = 22,
    this.color,
    this.opacity = 1,
  });

  final double height;
  final Color? color;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final Color c = color ?? s.accent;
    return Opacity(
      opacity: opacity.clamp(0.0, 1.0),
      child: ColorFiltered(
        colorFilter: ColorFilter.mode(c, BlendMode.srcIn),
        child: Image.asset(
          'assets/images/whale_tail.png',
          height: height,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
          excludeFromSemantics: true,
          errorBuilder: (BuildContext _, Object _, StackTrace? _) =>
              SizedBox(height: height, width: height * 1.2),
        ),
      ),
    );
  }
}

/// 小浪花分隔线（两三条浅浅的弧线），放在文末 / 退出卡片里做收尾。
class BigFishWaveDivider extends StatelessWidget {
  const BigFishWaveDivider({
    super.key,
    this.width = 96,
    this.height = 12,
    this.color,
    this.opacity = 0.55,
  });

  final double width;
  final double height;
  final Color? color;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return ExcludeSemantics(
      child: SizedBox(
        width: width,
        height: height,
        child: CustomPaint(
          painter: _BigFishWavePainter(
            color: color ?? s.accent,
            accent: s.accentAlt,
            opacity: opacity,
            filled: false,
            layers: 2,
          ),
        ),
      ),
    );
  }
}

/// 页面底部的浪花带（半透明波线 + 轻填充），用于开屏 / 页面背景。
class BigFishWaveField extends StatelessWidget {
  const BigFishWaveField({
    super.key,
    this.height = 120,
    this.color,
    this.opacity = 0.45,
  });

  final double height;
  final Color? color;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return ExcludeSemantics(
      child: SizedBox(
        width: double.infinity,
        height: height,
        child: CustomPaint(
          painter: _BigFishWavePainter(
            color: color ?? s.accent,
            accent: s.accentAlt,
            opacity: opacity,
            filled: true,
            layers: 3,
          ),
        ),
      ),
    );
  }
}

/// 全 App 页面底上的大肥鱼轻元素：右上/左下尾鳍水印 + 底部浪花。
///
/// 由 [RfBackdrop] 在鱼主题下挂到内容下层；低对比度、IgnorePointer，
/// 不会影响任何页面的可读性或点击。
class BigFishAmbientMotifs extends StatelessWidget {
  const BigFishAmbientMotifs({super.key, this.opacity = 1});

  final double opacity;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final double o = opacity.clamp(0.0, 1.0);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        return Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.hardEdge,
          children: <Widget>[
            Positioned(
              right: -28,
              top: 86,
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: BigFishTailMark(
                    height: 156,
                    opacity: (s.dark ? 0.13 : 0.07) * o,
                  ),
                ),
              ),
            ),
            Positioned(
              left: -22,
              bottom: 82,
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: Transform.rotate(
                    angle: -0.22,
                    child: BigFishTailMark(
                      height: 106,
                      color: s.accentAlt,
                      opacity: (s.dark ? 0.10 : 0.05) * o,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: BigFishWaveField(
                    height: 112,
                    opacity: (s.dark ? 0.42 : 0.36) * o,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _BigFishWavePainter extends CustomPainter {
  const _BigFishWavePainter({
    required this.color,
    required this.accent,
    required this.opacity,
    required this.filled,
    required this.layers,
  });

  final Color color;
  final Color accent;
  final double opacity;
  final bool filled;
  final int layers;

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    if (w <= 0 || h <= 0) return;
    for (int layer = 0; layer < layers; layer++) {
      final double base = filled
          ? h * (0.40 + layer * 0.16)
          : h * (0.30 + layer * 0.30);
      final double amp = filled ? h * (0.09 - layer * 0.014) : h * 0.17;
      final double cycles = filled ? 1.15 + layer * 0.10 : 1.55;
      final double phase = layer * 1.3;
      final Path path = Path();
      for (double x = 0; x <= w; x += 2) {
        final double y =
            base + math.sin((x / w) * 2 * math.pi * cycles + phase) * amp;
        if (x == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      if (filled && layer > 0) {
        final Path band = Path.from(path)
          ..lineTo(w, h)
          ..lineTo(0, h)
          ..close();
        canvas.drawPath(
          band,
          Paint()
            ..style = PaintingStyle.fill
            ..color = (layer == 1 ? accent : color).withValues(
              alpha: opacity * (0.035 + layer * 0.012),
            ),
        );
      }
      final bool primary = layer == 0;
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = primary ? 1.6 : 1.15
          ..strokeCap = StrokeCap.round
          ..color = (primary ? color : accent).withValues(
            alpha: opacity * (primary ? 0.60 : 0.34),
          ),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BigFishWavePainter old) =>
      old.color != color ||
      old.accent != accent ||
      old.opacity != opacity ||
      old.filled != filled ||
      old.layers != layers;
}
