/// ReadFlow 统一设计系统「Rf」· 令牌层（v2.32）
///
/// 为什么要有这一层（用户 2026-12-12/13 的投诉原话）：
/// 「各种 ui 设计学不统一、输入和输出顶部玻璃 ui 也不一样、字体膨出」——
/// 根因不是某个页面丑，而是**同一个 App 里有 5 套组件库**（v4_kit / design_kit /
/// brief_kit / dash_kit / paper_kit），每套自己定字号、圆角、阴影和页头。
///
/// 这一层把用户 2026-12-13 拍板的「原味琉璃玻璃」定成唯一一份数值：
/// 页面底 + 三枚柔光斑（让玻璃有东西可透）、磨砂玻璃面、1px 高光边、柔彩影、
/// 大圆角、pastel 小色块。颜色**不新开**，全部来自 [V4Skin.jellyLight]/[jellyDark]。
///
/// 纪律：
/// - 页面/组件只许读 [RfType] / [RfGap] / [RfRadius] / [RfGlass] / [RfBackdrop]；
/// - 不许再写裸字号（最小 12，badge 例外）、不许自己拼 BoxShadow；
/// - 旧组件（AppCard/V4JellyAppBar/…）内部改为委托本层，页面调用点不用改。
library;

import 'package:flutter/material.dart';

import '../../config/v4_theme.dart';
import '../big_fish_motifs.dart';

/// 间距刻度：4 / 8 / 12 / 16 / 20 / 24。
///
/// 只有这几档，没有 6、10、14、18——刻度越多越不统一（Refactoring UI 原则）。
class RfGap {
  RfGap._();

  /// 4：图标与文字之间
  static const double xxs = 4;

  /// 8：同一组内的元素
  static const double xs = 8;

  /// 12：组内小块
  static const double sm = 12;

  /// 16：卡片内边距 / 页面左右边距
  static const double md = 16;

  /// 20：两个区块之间
  static const double lg = 20;

  /// 24：大区块之间 / 页面底部留白
  static const double xl = 24;

  /// 页面内容边距（左右 16、顶 4、底 28：底部要多留，避开底栏）
  static const EdgeInsets page = EdgeInsets.fromLTRB(16, 4, 16, 28);

  /// 页头内边距
  static const EdgeInsets header = EdgeInsets.fromLTRB(20, 10, 20, 14);

  /// 卡片内边距
  static const EdgeInsets card = EdgeInsets.all(16);
}

/// 圆角：控件 14 / 卡片 26 / 主角卡 32 / 小色块 11 / 弹层 28 / 胶囊 999。
class RfRadius {
  RfRadius._();

  static const double control = 14;
  static const double card = 26;
  static const double hero = 32;
  static const double tile = 11;
  static const double sheet = 28;
  static const double pill = 999;

  static const BorderRadius controlR =
      BorderRadius.all(Radius.circular(control));
  static const BorderRadius cardR = BorderRadius.all(Radius.circular(card));
  static const BorderRadius heroR = BorderRadius.all(Radius.circular(hero));
  static const BorderRadius tileR = BorderRadius.all(Radius.circular(tile));
  static const BorderRadius sheetR = BorderRadius.only(
    topLeft: Radius.circular(sheet),
    topRight: Radius.circular(sheet),
  );
}

/// 字号阶梯（9 档）。
///
/// 语义选档，不按像素凑；一屏最多 4 种字号。
/// 最小 12（[badge] 11 只用于角标/序号，不允许承载句子）。
class RfType {
  RfType._();

  /// 页面大标题（每屏 1 处，28 w800）
  static TextStyle pageTitle(V4Skin s) => TextStyle(
        fontSize: 28,
        height: 1.15,
        fontWeight: FontWeight.w800,
        color: s.ink,
        letterSpacing: -0.4,
      );

  /// 超大数字 / Hero 卡主结论（20 w800）
  static TextStyle heroNumber(V4Skin s) => TextStyle(
        fontSize: 20,
        height: 1.15,
        fontWeight: FontWeight.w800,
        color: s.ink,
        letterSpacing: -0.2,
      );

  /// 卡片标题（16 w800）
  static TextStyle cardTitle(V4Skin s) => TextStyle(
        fontSize: 16,
        height: 1.3,
        fontWeight: FontWeight.w800,
        color: s.ink,
        letterSpacing: -0.1,
      );

  /// 区块标题（15 w800）
  static TextStyle sectionTitle(V4Skin s) => TextStyle(
        fontSize: 15,
        height: 1.3,
        fontWeight: FontWeight.w800,
        color: s.ink,
      );

  /// 列表行标题（13.5 w700）
  static TextStyle rowTitle(V4Skin s) => TextStyle(
        fontSize: 13.5,
        height: 1.35,
        fontWeight: FontWeight.w700,
        color: s.ink,
      );

  /// 正文（14 w400，行高 1.6——释义/句子读起来不挤）
  static TextStyle body(V4Skin s) => TextStyle(
        fontSize: 14,
        height: 1.6,
        fontWeight: FontWeight.w400,
        color: s.ink,
      );

  /// 行标题/按钮文字（13 w600）
  static TextStyle label(V4Skin s) => TextStyle(
        fontSize: 13,
        height: 1.4,
        fontWeight: FontWeight.w600,
        color: s.ink,
      );

  /// 元信息（12 w400：时间、来源、一句说明）
  static TextStyle meta(V4Skin s) => TextStyle(
        fontSize: 12,
        height: 1.45,
        fontWeight: FontWeight.w400,
        color: s.inkSoft,
      );

  /// 更弱的元信息（12 w400，用 faint 色：已读、字数）
  static TextStyle metaFaint(V4Skin s) => TextStyle(
        fontSize: 12,
        height: 1.45,
        fontWeight: FontWeight.w400,
        color: s.inkFaint,
      );

  /// 角标/序号（11 w700，不允许写句子）
  static TextStyle badge(V4Skin s) => TextStyle(
        fontSize: 11,
        height: 1.2,
        fontWeight: FontWeight.w700,
        color: s.ink,
        letterSpacing: 0.3,
      );

  /// 强调角标（11 w700 强调色：eyebrow / 序号）
  static TextStyle badgeAccent(V4Skin s) =>
      badge(s).copyWith(color: s.accent);
}

/// 玻璃/毛玻璃面：半透明玻璃色 + 1px 高光边 + 柔影。
///
/// 三件套缺一不可——只加半透明会"发灰"，只加边没有深度，只加影变成塑料卡片。
class RfGlass {
  RfGlass._();

  /// 玻璃高光边（浅色 = 白 85%；深色 = 白 10%）
  static Color edge(V4Skin s) => s.dark
      ? Colors.white.withValues(alpha: 0.10)
      : Colors.white.withValues(alpha: 0.85);

  /// 细分割线（比 [V4Skin.hairline] 再淡一点，压在玻璃上不抢戏）
  static Color hairline(V4Skin s) => s.hairline.withValues(alpha: 0.7);

  /// 玻璃面装饰（[radius] 默认卡片 26）
  static BoxDecoration decoration(
    V4Skin s, {
    double radius = RfRadius.card,
    List<BoxShadow>? shadow,
    Color? color,
    bool gradientEdge = false,
  }) =>
      BoxDecoration(
        color: color ?? s.glass,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: edge(s), width: 1),
        boxShadow: shadow ?? s.shadow,
        gradient: null,
      );

  /// pastel 小色块（图标底座）：用 [V4Skin.pastelAt] 的第 [i] 组
  static LinearGradient tileGradient(V4Skin s, int i) => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: <Color>[s.pastelAt(i).first, s.pastelAt(i).last],
      );

  /// 主行动渐变底
  static BoxDecoration accentDecoration(V4Skin s, {double radius = RfRadius.control}) =>
      BoxDecoration(
        gradient: s.accentFill,
        borderRadius: BorderRadius.circular(radius),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: s.accent.withValues(alpha: s.dark ? 0.35 : 0.22),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      );

  /// Hero 渐变底（主角卡唯一允许的彩色大面积）
  static BoxDecoration heroDecoration(V4Skin s) => BoxDecoration(
        gradient: s.heroFill,
        borderRadius: BorderRadius.circular(s.heroRadius),
        border: Border.all(
          color: Colors.white.withValues(alpha: s.dark ? 0.10 : 0.65),
          width: 1,
        ),
        boxShadow: s.heroShadow,
      );
}

/// 危险/删除文字色：取主题的 error（深色模式下自动变亮），
/// 不在组件里写"浅色深色两档裸色值"——那会触发 theme_test 的硬编码闸门。
Color rfDanger(BuildContext context) => Theme.of(context).colorScheme.error;

/// 一枚柔光斑（页面底部的彩色光晕）。
///
/// 它不是装饰画：玻璃是半透明的，**背后必须有明暗差**才看得出"琉璃"；
/// 页面纯色底上的玻璃卡只会显成普通白卡。
Widget rfOrb(Color c, double size) => SizedBox(
      width: size,
      height: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: <Color>[
              c.withValues(alpha: 0.38),
              c.withValues(alpha: 0),
            ],
          ),
        ),
      ),
    );

/// 全 App 统一的页面底：底色 + 三枚柔光斑。
///
/// 位置固定（左上/右下/右上偏下），所有页面同一个"光线方向"，
/// 这样切换页面时背景不会跳。
class RfBackdrop extends StatelessWidget {
  const RfBackdrop({super.key, this.opacity = 1});

  /// 可整体压暗（子页面想更安静时用 0.6）
  final double opacity;

  @override
  Widget build(BuildContext context) {
    final V4Skin s = V4Skin.of(context);
    return IgnorePointer(
      child: Opacity(
        opacity: opacity,
        child: Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.hardEdge,
          children: <Widget>[
            ColoredBox(color: s.pageBg),
            Positioned(
              top: -160,
              left: -120,
              child: rfOrb(s.pastelAt(1).first, 460),
            ),
            Positioned(
              bottom: -200,
              right: -160,
              child: rfOrb(s.pastelAt(2).last, 520),
            ),
            Positioned(
              top: 420,
              right: -120,
              child: rfOrb(s.pastelAt(0).first, 380),
            ),
            // 大肥鱼主题：页面底加一层很淡的尾鳍水印 + 浪花（内容在其上，
            // 低对比、不接点击；默认果冻主题完全不画）。
            if (s.flavor == V4Flavor.fish)
              Positioned.fill(
                child: IgnorePointer(
                  child: ExcludeSemantics(
                    child: BigFishAmbientMotifs(opacity: opacity),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 按下轻微缩放的点击包装（卡片/大按钮用）。
///
/// 玻璃面没有 Material 的涟漪，光靠颜色变化反馈太弱；缩到 0.985 + 120ms 就够
/// 让人感觉"点到了"，又不会晃眼。
class RfTapScale extends StatefulWidget {
  const RfTapScale({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.scale = 0.985,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scale;

  @override
  State<RfTapScale> createState() => _RfTapScaleState();
}

class _RfTapScaleState extends State<RfTapScale> {
  bool _down = false;

  void _set(bool v) {
    if (_down == v) return;
    setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final bool enabled = widget.onTap != null || widget.onLongPress != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: enabled ? (_) => _set(true) : null,
      onTapCancel: enabled ? () => _set(false) : null,
      onTapUp: enabled ? (_) => _set(false) : null,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: Duration(milliseconds: _down ? 90 : 160),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}
