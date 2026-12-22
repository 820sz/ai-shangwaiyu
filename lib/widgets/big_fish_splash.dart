/// 大肥鱼主题的专属开屏（v2.43）。
///
/// 保留原开屏的所有行为约定（1.5s 时间轴、点击任意处跳过、用户自定义 tagline、
/// 减少动效直接终帧、结束后交叉淡出由 SplashScreen 负责）；只把画面换成：
/// 奶油蓝渐变底 + 软气泡 + 原品牌标/字标 + 抱鲸鱼坐在书上的小肥鱼。
///
/// 所有颜色取 `V4Skin`（浅色海盐奶油 / 深色深海夜航），不写裸色值。
library;

import 'package:flutter/material.dart';

import '../config/v4_theme.dart';
import 'big_fish_mascot.dart';
import 'big_fish_motifs.dart';

class BigFishSplash extends StatelessWidget {
  const BigFishSplash({
    super.key,
    required this.t,
    required this.dark,
    required this.tagline,
    this.plainBackdrop = false,
  });

  /// 已播放秒数（0 ~ 1.5），与 SplashKineticA 共用同一时间轴。
  final double t;
  final bool dark;
  final String tagline;

  /// 低端机降级：本实现本来就不用大半径模糊，保留参数以保持调用一致。
  final bool plainBackdrop;

  static double _seg(double t, double a, double b) =>
      ((t - a) / (b - a)).clamp(0.0, 1.0);

  static double _ease(double x) => Curves.easeOutCubic.transform(x);

  static double _lerp(double a, double b, double x) => a + (b - a) * x;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    final double markT = _ease(_seg(t, 0.04, 0.52));
    final double wordT = _ease(_seg(t, 0.30, 0.74));
    final double tagT = _ease(_seg(t, 0.44, 0.86));
    final double artT = _ease(_seg(t, 0.10, 0.66));
    final double skipT = _seg(t, 0.90, 1.20) * 0.8;

    final Color ink = s.ink;
    final Color glow = s.accent.withValues(alpha: dark ? 0.24 : 0.13);

    return DecoratedBox(
      // 底色保持奶油/夜航本色；蓝色只放在底部柔光里，避免把「海盐奶油」
      // 整体洗成灰。深色则由 fishDark.pageBg 自然变暗。
      decoration: BoxDecoration(color: s.pageBg),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          // 底部柔光，让角色从纸页里“浮”出来一点，不做玻璃/模糊。
          Positioned(
            left: -90,
            right: -90,
            bottom: -120,
            height: 520,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    colors: <Color>[glow, glow.withValues(alpha: 0)],
                  ),
                ),
              ),
            ),
          ),
          // 底部浪花：很淡的两三条波线，藏在角色和书本后面。
          Positioned(
            left: -24,
            right: -24,
            bottom: -8,
            height: 180,
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: BigFishWaveField(
                  height: 180,
                  opacity: dark ? 0.50 : 0.42,
                ),
              ),
            ),
          ),
          // 三只很淡的小气泡；只在主题里出现，静止不抢动画。
          Positioned(
            right: 38,
            top: 156,
            child: _Bubble(size: 46, color: s.accent.withValues(alpha: 0.12)),
          ),
          Positioned(
            left: 44,
            top: 244,
            child: _Bubble(size: 19, color: s.accent.withValues(alpha: 0.10)),
          ),
          Positioned(
            right: 72,
            top: 292,
            child: _Bubble(size: 12, color: s.accent.withValues(alpha: 0.10)),
          ),
          SafeArea(
            child: Column(
              children: <Widget>[
                const SizedBox(height: 46),
                Opacity(
                  opacity: markT,
                  child: Transform.translate(
                    offset: Offset(0, _lerp(12, 0, markT)),
                    child: Image.asset(
                      dark
                          ? 'assets/logo/logo_mark_inverted.png'
                          : 'assets/logo/logo_mark_clear.png',
                      width: 62,
                      height: 62,
                      fit: BoxFit.contain,
                      excludeFromSemantics: true,
                      errorBuilder: (BuildContext _, Object _, StackTrace? _) =>
                          const SizedBox(width: 62, height: 62),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Opacity(
                  opacity: wordT,
                  child: Transform.translate(
                    offset: Offset(0, _lerp(10, 0, wordT)),
                    child: Text(
                      'AI上外语',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 28,
                        height: 1.15,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 2.4,
                        color: ink,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Opacity(
                  opacity: tagT,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Text(
                      tagline,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.5,
                        letterSpacing: 2.4,
                        color: s.inkSoft,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Opacity(
                    opacity: artT,
                    child: Transform.translate(
                      offset: Offset(0, _lerp(16, 0, artT)),
                      child: Transform.scale(
                        scale: _lerp(0.96, 1.0, artT),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(4, 0, 4, 2),
                          child: Center(
                            child: BigFishArtImage(
                              key: const ValueKey<String>('bigfish-splash-art'),
                              asset: BigFishArt.splash,
                              fit: BoxFit.contain,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Opacity(
                  opacity: skipT,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      const BigFishWhaleMark(height: 14, opacity: 0.8),
                      const SizedBox(width: 5),
                      Text(
                        '轻触任意处跳过',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.2,
                          letterSpacing: 1.6,
                          color: s.inkSoft,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color,
          border: Border.all(color: color.withValues(alpha: 0.6)),
        ),
      ),
    );
  }
}
