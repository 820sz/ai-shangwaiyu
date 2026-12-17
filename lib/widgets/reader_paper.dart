import 'package:flutter/material.dart';

import '../config/v4_theme.dart';
import '../services/reader_settings.dart';

/// 阅读器的「阅读面」调色板与排印令牌（v2.39 起接入全局 Rf 皮肤）。
///
/// 历史：C 方案（2026-11-06）曾给阅读器一套独立的纸色 + 砖红强调色；用户
/// 2026-12-15 反馈「阅读器咋这么腻和 ai 味呢，重新渲染几个符合软件全局 ui
/// 走向的风格」→ 现在**阅读器不再另起一套强调色**：
/// - 顶栏 / 工具坞 / 工具箱 / 弹层全部走 `V4Skin` + `Rf` 令牌（见 `reader_*` 组件）；
/// - 正文面有两种皮肤（[ReaderSkin]）：
///   - A 全玻璃（默认）：淡紫琉璃底 + 一张玻璃"纸"卡 → [glassPalette]；
///   - B 纸面正文 + 玻璃外壳：安静纸面（纸白 / 米黄 / 墨夜）→ [paperPalette]。
/// 两套皮肤**只差正文容器与纸色**，强调色一律取 `V4Skin.accent`（靛青），
/// 不再出现第二种强调色。
///
/// 对比度（正文 / 译文 / 强调 / 选中态）由 `contrastRatio` 守住，见
/// `test/reader_c_paper_test.dart` —— 三种纸 + 全玻璃皮肤（浅/深）都必须过
/// WCAG AA（≥4.5 正文 / 译文）。
class ReaderPalette {
  const ReaderPalette({
    required this.paper,
    required this.dark,
    required this.page,
    required this.sheet,
    required this.ink,
    required this.inkSoft,
    required this.inkFaint,
    required this.hairline,
    required this.accent,
    required this.onAccent,
    required this.transBg,
    required this.selectedBg,
  });

  /// 正文面对应的纸张（A 全玻璃皮肤没有"纸"的概念，固定记纸白占位）
  final ReaderPaper paper;

  /// 是否深色（A 跟随主题明暗；B 的墨夜纸为 true）
  final bool dark;

  /// 正文面底色
  final Color page;

  /// 弹层/浮层底（仅旧组件兼容；新弹层走 `V4Skin.surface`）
  final Color sheet;

  /// 正文（近黑，不是纯黑）
  final Color ink;

  /// 次要文字（译文 / 署名 / 说明）
  final Color inkSoft;

  /// 极淡文字（栏目标签 / 元信息 / 进度说明）
  final Color inkFaint;

  /// 1px 分隔线 / 轨道底
  final Color hairline;

  /// 唯一强调色：= `V4Skin.accent`（靛青；墨夜/深色主题下是提亮版）
  final Color accent;

  /// 强调色底上的字色（= `V4Skin.onAccent`）
  final Color onAccent;

  /// 译文块底（强调色极淡一层叠在纸面/玻璃面上）
  final Color transBg;

  /// 选中态底（设置里的选中卡 / 分段 / 当前行）
  final Color selectedBg;

  /// 主按钮（= ink 底）上的字色：浅色用白，深色用页面底色（反色）
  Color get onInk => dark ? page : const Color(0xFFF7F7F4);

  /// 弹层遮罩（浅色 34% 黑，深色要更深一点才压得住）
  Color get scrim => Colors.black.withValues(alpha: dark ? 0.52 : 0.34);

  /// 纸张的「冷灰纸 / 暖纸 / 深色纸」那一行说明（设置色卡下用）
  String get paperHint => paper.hint;
}

/// 三张纸的**纸面色**（设置里的色卡直接用；不依赖当前主题）。
///
/// - 纸白：安静中性纸 `#F4F4F1`（对齐方案稿 B 的浅色纸面）；
/// - 米黄：暖纸 `#F4EFE3`；
/// - 墨夜：深色纸 `#16181C`。
Color paperSurfaceOf(ReaderPaper paper) => switch (paper) {
      ReaderPaper.white => const Color(0xFFF4F4F1),
      ReaderPaper.beige => const Color(0xFFF4EFE3),
      ReaderPaper.night => const Color(0xFF16181C),
    };

/// A 全玻璃阅读（默认）：正文面颜色全部来自 `V4Skin`（玻璃纸卡上的字）。
ReaderPalette glassPalette(V4Skin s) {
  final Color tintBase = s.surface;
  return ReaderPalette(
    paper: ReaderPaper.white,
    dark: s.dark,
    page: s.pageBg,
    sheet: s.surface,
    ink: s.ink,
    inkSoft: s.inkSoft,
    inkFaint: s.inkFaint,
    hairline: s.hairline,
    accent: s.accent,
    onAccent: s.onAccent,
    transBg: Color.alphaBlend(
      s.accent.withValues(alpha: s.dark ? 0.16 : 0.07),
      tintBase,
    ),
    selectedBg: Color.alphaBlend(
      s.accent.withValues(alpha: s.dark ? 0.20 : 0.11),
      tintBase,
    ),
  );
}

/// B 纸面正文 + 玻璃外壳：安静纸面 + 全局强调色（不引入第二种强调色）。
ReaderPalette paperPalette(ReaderPaper paper, V4Skin s) {
  final Color surface = paperSurfaceOf(paper);
  final bool dark = paper == ReaderPaper.night;
  // 纸面自成一套明暗：纸白/米黄在深色 App 主题下仍是浅纸深字，墨夜在浅色
  // App 下仍是深纸浅字。不能拿当前 App 的 s.ink/s.accent（用户真机图4：
  // 浅色 App + 墨夜纸 → 深字叠深底看不见）。这里的 token 只按纸张明暗取。
  final V4Skin paperSkin = dark ? V4Skin.jellyDark : V4Skin.jellyLight;
  final Color ink;
  final Color inkSoft;
  final Color inkFaint;
  switch (paper) {
    case ReaderPaper.white:
      ink = paperSkin.ink;
      inkSoft = paperSkin.inkSoft;
      inkFaint = paperSkin.inkFaint;
    case ReaderPaper.beige:
      ink = const Color(0xFF26221B);
      inkSoft = const Color(0xFF665F52);
      inkFaint = const Color(0xFF978F7F);
    case ReaderPaper.night:
      ink = paperSkin.ink;
      inkSoft = paperSkin.inkSoft;
      inkFaint = paperSkin.inkFaint;
  }
  final Color hairline = dark
      ? paperSkin.hairline
      : Color.alphaBlend(ink.withValues(alpha: 0.12), surface);
  return ReaderPalette(
    paper: paper,
    dark: dark,
    page: surface,
    sheet: surface,
    ink: ink,
    inkSoft: inkSoft,
    inkFaint: inkFaint,
    hairline: hairline,
    accent: paperSkin.accent,
    onAccent: paperSkin.onAccent,
    transBg: Color.alphaBlend(
      paperSkin.accent.withValues(alpha: dark ? 0.16 : 0.07),
      surface,
    ),
    selectedBg: Color.alphaBlend(
      paperSkin.accent.withValues(alpha: dark ? 0.22 : 0.08),
      surface,
    ),
  );
}

/// 按当前皮肤取正文面调色板（A 看 `V4Skin` 明暗；B 看所选纸张）。
ReaderPalette readerPaletteFor(
  ReaderSkin skin,
  ReaderPaper paper,
  V4Skin s,
) =>
    skin == ReaderSkin.glass ? glassPalette(s) : paperPalette(paper, s);

/// C 方案的 6 档字阶（标题 / 栏目标签 / 署名 / 首段 / 正文 / 译文）。
///
/// 号数全部相对**正文号数**给：用户在阅读设置里调字号时，整页按比例放大，
/// 不会出现"正文变大了、标题还是 28"这种失衡。默认正文 18 号时就是设计稿
/// 的 28 / 9.5 / 10.5 / 20 / 18 / 13.5 六档。
class ReaderType {
  const ReaderType({required this.body, required this.lineHeight});

  /// 从阅读设置（5 档字号 × 3 档行距）构造
  factory ReaderType.fromSettings() => ReaderType(
        body: ReaderSettings.cBodyFontSize(),
        lineHeight: ReaderSettings.cBodyLineHeight(),
      );

  /// 正文号数（默认 18）
  final double body;

  /// 正文行高（默认 1.8）
  final double lineHeight;

  /// 正文基准号数（v2.39 默认 17；所有档位相对它等比缩放）
  static const double baseBody = 17;

  /// 文章标题：26 / 1.15 / w800 / -0.5（默认 17 号正文时 = 26）
  double get title => body * 26 / baseBody;
  static const double titleHeight = 1.15;
  static const double titleSpacing = -0.5;

  /// 栏目标签（kicker）：11 / 1.3 / +1.4 / w800
  double get kicker => body * 11 / baseBody;
  static const double kickerHeight = 1.3;
  static const double kickerSpacing = 1.4;

  /// 署名 / 元信息：12 / 1.4 / +0.3
  double get signature => body * 12 / baseBody;
  static const double signatureHeight = 1.4;
  static const double signatureSpacing = 0.3;

  /// 首段（导语）：20 / 1.82
  double get lead => body * 20 / baseBody;
  static const double leadHeight = 1.82;

  /// 译文：15 / 1.72（v2.40：译文卡改为整宽；中文正文 15 号比旧 13.5 好读，
  /// 仍明显小于英文正文，不抢原文）
  double get translation => body * 15 / baseBody;
  static const double translationHeight = 1.72;

  /// 译文卡头部「中译」小标：11 / 1.2 / +1.0
  static const double transLabel = 11;

  /// 正文颜色在这里不进（由 ReaderPalette 决定），只有排印数值
}

/// WCAG 对比度（1~21）。三张纸 + 全玻璃皮肤的正文字色都用它守门。
///
/// 纯函数，单测里逐条断言；`test/reader_c_paper_test.dart` 是"都可读"
/// 这条验收标准的机器可核对版本。
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final lighter = la > lb ? la : lb;
  final darker = la > lb ? lb : la;
  return (lighter + 0.05) / (darker + 0.05);
}
