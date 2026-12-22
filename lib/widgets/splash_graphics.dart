import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'big_fish_splash.dart';

/// 开屏视觉件(v2.29.0,2026-11-07)。
///
/// 用户原话:「现在素白背景,我想改成你软件内置那个琉璃玻璃,然后 logo 和开屏动画
/// 想想有没有更好的方案」。方案 A「琉璃凝结」:一块 132 的琉璃从磨砂凝到澄澈,
/// 「引号(language)」与「星芒(AI)」两条元素相向滑入、相撞、合成一个标。
///
/// 设计规格与关键帧见 `docs/04-2026-11下_四主题整改与真机修复/前端/视觉与开屏/SPLASH-LOGO-OPTIONS-2026-11-07.md`(数值一一对应);
/// 这里**不读 V4Skin**:开屏要的是"琉璃",而 V4Skin 是果冻屏的令牌,两者混用会让
/// 阅读器/材料中心的配色语义被开屏带偏。颜色收在 [SplashColors] 一处。
///
/// 全部纯 Canvas 绘制:**无图片、无视频、无新依赖**;「引号·星」的 Path 还供
/// `test/gen_icons_test.dart` 生成桌面图标,保证开屏与 launcher 是同一个字形。
class SplashColors {
  SplashColors._();

  // 文字
  static const Color ink = Color(0xFF1E2233);
  static const Color darkInk = Color(0xFFF5F6FF);

  // 品牌
  static const Color brand = Color(0xFF5B6CFF);
  static const Color brandAlt = Color(0xFFC86BFF);

  /// 标的白投影:rgba(50,60,150,.25)
  static const Color markShadow = Color(0x40213896);

  // 浅色背景(160° 三段)
  static const Color bg0 = Color(0xFFF2F5FF);
  static const Color bg1 = Color(0xFFEDEBFF);
  static const Color bg2 = Color(0xFFFDF7F4);

  // 深色背景
  static const Color dark0 = Color(0xFF0E1220);
  static const Color dark1 = Color(0xFF141A2E);

  // 柔光斑
  static const Color blobA = Color(0xFF7C9BFF);
  static const Color blobB = Color(0xFFC7B6FF);
  static const Color blobC = Color(0xFFFFD9E8);

  // 琉璃填充
  static const Color glassBottom = Color(0xFFDDE3FF);
  static const Color glassBottomDark = Color(0xFF8FA0FF);
}

// ── 时间/数值工具(t 是"已播放秒数",与预览渲染逐行一致)────────────────────

double _seg(double t, double start, double end) {
  if (end <= start) return t >= end ? 1 : 0;
  return ((t - start) / (end - start)).clamp(0.0, 1.0);
}

double _ease(double x) => Curves.easeOutCubic.transform(x);

double _lerp(double a, double b, double x) => a + (b - a) * x;

// ── 图形基元(纯 Path,任何平台不掉字形)────────────────────────────────

/// 一枚「逗号」形引号:圆头 + 左下勾尾。
void _drawComma(Canvas canvas, Offset c, double r, Color color) {
  final paint = Paint()..color = color;
  canvas.drawCircle(c, r, paint);
  final tail = Path()
    ..moveTo(c.dx - r * 0.98, c.dy + r * 0.05)
    ..cubicTo(c.dx - r * 0.95, c.dy + r * 1.05, c.dx - r * 0.62,
        c.dy + r * 1.95, c.dx + r * 0.10, c.dy + r * 1.80)
    ..cubicTo(c.dx - r * 0.50, c.dy + r * 1.15, c.dx - r * 0.32,
        c.dy + r * 0.55, c.dx - r * 0.98, c.dy + r * 0.05)
    ..close();
  canvas.drawPath(tail, paint);
}

/// 四角星芒(AI 的通用符号 ✨):外径 R,内凹 0.30R。
Path _starPath(Offset c, double R) {
  final r = R * 0.30;
  final path = Path();
  for (var i = 0; i < 4; i++) {
    final a0 = -math.pi / 2 + i * (math.pi / 2);
    final a1 = a0 + math.pi / 4;
    final po = Offset(c.dx + math.cos(a0) * R, c.dy + math.sin(a0) * R);
    final pi = Offset(c.dx + math.cos(a1) * r, c.dy + math.sin(a1) * r);
    if (i == 0) {
      path.moveTo(po.dx, po.dy);
    } else {
      path.lineTo(po.dx, po.dy);
    }
    path.lineTo(pi.dx, pi.dy);
  }
  path.close();
  return path;
}

/// 把「引号 · 星」品牌标画进任意 Canvas。
///
/// 抽成公开函数是为了**开屏与桌面图标共用同一份字形**(launcher 由
/// `test/gen_icons_test.dart` 用它画 PNG);比例按 96pt 设计稿归一化:
/// 引号圆心 (0.255, 0.600)/(0.500, 0.600) r=0.120,星芒 (0.655, 0.340) R=0.205。
void paintSplashMark(Canvas canvas, Size size, Color color) {
  final s = size.width;
  _drawComma(canvas, Offset(s * 0.255, s * 0.600), s * 0.120, color);
  _drawComma(canvas, Offset(s * 0.500, s * 0.600), s * 0.120, color);
  canvas.drawPath(
    _starPath(Offset(s * 0.655, s * 0.340), s * 0.205),
    Paint()..color = color,
  );
}

/// 品牌标(白 + 可选投影)。开屏里带投影,图标里不带。
class SplashMark extends StatelessWidget {
  /// 标的边长(设计稿基准 96,开屏用 84)
  final double size;

  /// 是否带 `rgba(50,60,150,.25) blur 6` 投影
  final bool shadow;

  final Color color;

  const SplashMark({
    super.key,
    required this.size,
    this.shadow = true,
    this.color = Colors.white,
  });

  @override
  Widget build(BuildContext context) {
    final mark = CustomPaint(
      size: Size(size, size),
      painter: _MarkPainter(color: color),
    );
    if (!shadow) return mark;
    return Stack(
      alignment: Alignment.center,
      children: <Widget>[
        Positioned.fill(
          child: ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: 6, sigmaY: 6),
            child: Transform.translate(
              offset: const Offset(0, 3),
              child: Center(
                child: CustomPaint(
                  size: Size(size, size),
                  painter: const _MarkPainter(color: SplashColors.markShadow),
                ),
              ),
            ),
          ),
        ),
        mark,
      ],
    );
  }
}

class _MarkPainter extends CustomPainter {
  final Color color;
  const _MarkPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) => paintSplashMark(canvas, size, color);

  @override
  bool shouldRepaint(covariant _MarkPainter old) => old.color != color;
}

/// 语言层:一对引号(不含星)。开屏里从左侧滑入的那一层。
// ── 方案 A 的整帧:纯函数 (t, dark) → 画面 ──────────────────────────────

/// 方案 A「琉璃凝结」的一帧。
///
/// **纯函数**:同一个 [t] 永远画同一帧——所以预览渲染
/// (`test/splash_preview_test.dart`)与生产动画是同一份代码,零落差。
/// 生产端只需 `AnimatedBuilder(animation: ctrl, builder: (_, __) =>
/// SplashKineticA(t: ctrl.value * 1.5, ...))`。
class SplashKineticA extends StatelessWidget {
  /// 已播放秒数(0 ~ 1.5)
  final double t;

  /// 深色主题
  final bool dark;

  /// 开屏文案(来自 SplashSettings.tagline(),用户可自定义)
  final String tagline;

  /// 低端机降级:背景不用大半径模糊
  final bool plainBackdrop;

  /// 大肥鱼主题专属开屏（v2.43）。默认 false = 原品牌开屏，其他主题一点都不变。
  final bool bigFish;

  const SplashKineticA({
    super.key,
    required this.t,
    required this.dark,
    required this.tagline,
    this.plainBackdrop = false,
    this.bigFish = false,
  });

  @override
  Widget build(BuildContext context) {
    if (bigFish) {
      return BigFishSplash(
        t: t,
        dark: dark,
        tagline: tagline,
        plainBackdrop: plainBackdrop,
      );
    }
    // 2026-12-12 用户拍板：定稿「墨线语 + 对话气泡 + 红花瓣」标，白底（深色主题反白）。
    // 动效只做三件事：标淡入上浮 → 字标 → 文案；不再有玻璃/光斑/引号汇合。
    final markT = _ease(_seg(t, 0.04, 0.52));
    final wordT = _ease(_seg(t, 0.30, 0.74));
    final tagT = _ease(_seg(t, 0.44, 0.86));
    final skipT = _seg(t, 0.90, 1.20) * 0.8;
    final ink = dark ? SplashColors.darkInk : SplashColors.ink;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF0E1017) : Colors.white,
      ),
      child: Stack(
        children: <Widget>[
          Align(
            alignment: const Alignment(0, -0.10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Opacity(
                  opacity: markT,
                  child: Transform.translate(
                    offset: Offset(0, _lerp(14, 0, markT)),
                    child: Transform.scale(
                      scale: _lerp(0.94, 1.0, markT),
                      child: _BrandMarkImage(size: 196, dark: dark),
                    ),
                  ),
                ),
                const SizedBox(height: 30),
                Opacity(
                  opacity: wordT,
                  child: Text(
                    'AI上外语',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 32,
                      height: 1.15,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 2,
                      color: ink,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Opacity(
                  opacity: tagT,
                  child: Transform.translate(
                    offset: Offset(0, _lerp(10, 0, tagT)),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 32),
                      child: Text(
                        tagline,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.5,
                          letterSpacing: 3,
                          color: ink.withValues(alpha: 0.55),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 40,
            child: Opacity(
              opacity: skipT,
              child: Text(
                '轻触任意处跳过',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.2,
                  letterSpacing: 1.6,
                  color: ink.withValues(alpha: 0.35),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 定稿品牌标：`assets/logo/logo_mark_clear.png`（透明白底墨线）/
/// `logo_mark_inverted.png`（深色主题反白）。位图本身就是成品，不再叠玻璃块。
class _BrandMarkImage extends StatelessWidget {
  final double size;
  final bool dark;

  const _BrandMarkImage({required this.size, required this.dark});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Image.asset(
        dark ? 'assets/logo/logo_mark_inverted.png' : 'assets/logo/logo_mark_clear.png',
        width: size,
        height: size,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        errorBuilder: (BuildContext _, Object _, StackTrace? _) =>
            const SizedBox.shrink(),
      ),
    );
  }
}
