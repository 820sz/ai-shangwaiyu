import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const String rfFF = 'PreviewCJK';

class RfFont {
  RfFont._();
  static const TextStyle display = TextStyle(
      fontSize: 28, height: 1.15, fontWeight: FontWeight.w800);
  static const TextStyle hero = TextStyle(
      fontSize: 22, height: 1.2, fontWeight: FontWeight.w800);
  static const TextStyle title = TextStyle(
      fontSize: 17, height: 1.3, fontWeight: FontWeight.w700);
  static const TextStyle body =
      TextStyle(fontSize: 14, height: 1.6, fontWeight: FontWeight.w400);
  static const TextStyle label = TextStyle(
      fontSize: 13, height: 1.4, fontWeight: FontWeight.w600);
  static const TextStyle meta = TextStyle(
      fontSize: 12, height: 1.4, fontWeight: FontWeight.w400);
  static const TextStyle badge = TextStyle(
      fontSize: 11, height: 1.2, fontWeight: FontWeight.w700);
}

/// 间距刻度:4 / 8 / 12 / 16 / 20 / 24;页边距 16;卡片内边距 16

class RfGap {
  RfGap._();
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double page = 16;
  static const double lg = 20;
  static const double xl = 24;
}

class RfColors {
  final bool dark;
  final bool paper;

  const RfColors({required this.dark, required this.paper});

  Color get page => dark
      ? (paper ? const Color(0xFF17161C) : const Color(0xFF14120F))
      : (paper ? const Color(0xFFF7F4EC) : const Color(0xFFF6F5F1));
  Color get card => dark ? const Color(0xFF201C17) : Colors.white;
  Color get ink =>
      dark ? const Color(0xFFF2EDE6) : const Color(0xFF221F1C);
  Color get inkSoft =>
      dark ? const Color(0xFFA79E92) : const Color(0xFF6B655D);
  Color get hair =>
      dark ? const Color(0xFF3A342C) : const Color(0xFFE7E2D9);
  Color get accent =>
      dark ? const Color(0xFFD98A5B) : const Color(0xFFA8542E);

  /// 统一"柔光玻璃头":浅色暖白→淡紫极浅,深色墨底→深紫极浅(四 tab 同款)
  LinearGradient get headerFill => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: dark
            ? const <Color>[Color(0xFF1C1916), Color(0xFF241E33)]
            : const <Color>[Color(0xFFFDFBFF), Color(0xFFF0EBFF)],
      );

  /// Hero 卡的唯一彩色重点:浅色暖桃→淡紫,深色暖褐→深紫
  LinearGradient get heroFill => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: dark
            ? const <Color>[Color(0xFF2A211B), Color(0xFF31243A)]
            : const <Color>[Color(0xFFFBEBDD), Color(0xFFF0E6FF)],
      );

  Color get accentSoft => accent.withValues(alpha: dark ? 0.22 : 0.10);
}

// ═══════════════════════════════════════════════════════════════════
// Rf 组件预览(DESIGN-SYSTEM §2.1–§2.4)
// ═══════════════════════════════════════════════════════════════════

/// 统一页面骨架:柔光玻璃头(高 96)+ 内容区 padding 16。
/// 一级 tab 与二级页**只用这一个**;二级页 [onBack] 非空时左侧换成返回圆钮。

class RfPageShell extends StatelessWidget {
  final bool dark;
  final bool paper;
  final String? eyebrow;
  final String title;
  final bool showBack;
  final List<Widget> actions;
  final Widget child;

  const RfPageShell({
    super.key,
    required this.dark,
    required this.title,
    required this.child,
    this.paper = false,
    this.eyebrow,
    this.showBack = false,
    this.actions = const <Widget>[],
  });

  @override
  Widget build(BuildContext context) {
    final RfColors c = RfColors(dark: dark, paper: paper);
    return ColoredBox(
      color: c.page,
      child: Column(
        children: <Widget>[
          Container(
            height: 96,
            decoration: BoxDecoration(gradient: c.headerFill),
            padding: const EdgeInsets.fromLTRB(RfGap.lg, 0, RfGap.lg, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                if (showBack) ...<Widget>[
                  RfCircleAction(
                      icon: Icons.arrow_back_ios_new, dark: dark, color: c.ink),
                  const SizedBox(width: RfGap.sm),
                ],
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      if (eyebrow != null) ...<Widget>[
                        Text(eyebrow!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: RfFont.badge.copyWith(
                                color: c.inkSoft, letterSpacing: 1.2)),
                        const SizedBox(height: RfGap.xxs),
                      ],
                      Text(title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: RfFont.display.copyWith(color: c.ink)),
                    ],
                  ),
                ),
                // 右侧最多 2 个圆形按钮
                for (final Widget a in actions.take(2)) ...<Widget>[
                  const SizedBox(width: RfGap.xs),
                  a,
                ],
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                  RfGap.page, RfGap.page, RfGap.page, RfGap.xl),
              child: child,
            ),
          ),
        ],
      ),
    );
  }
}

/// 页头圆形按钮(36,细边,无阴影)

class RfCircleAction extends StatelessWidget {
  final IconData icon;
  final bool dark;
  final Color color;
  const RfCircleAction({
    super.key,
    required this.icon,
    required this.dark,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final RfColors c = RfColors(dark: dark, paper: false);
    return Container(
      width: 36,
      height: 36,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: dark ? Colors.white.withValues(alpha: 0.06) : Colors.white,
        border: Border.all(color: c.hair),
      ),
      child: Icon(icon, size: 18, color: color),
    );
  }
}

/// 分区标题:编号 + 标题 + 右侧动作

class RfSectionTitle extends StatelessWidget {
  final bool dark;
  final String? index;
  final String title;
  final String? trailing;
  const RfSectionTitle({
    super.key,
    required this.dark,
    required this.title,
    this.index,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final RfColors c = RfColors(dark: dark, paper: false);
    return Padding(
      padding: const EdgeInsets.only(
          top: RfGap.lg, bottom: RfGap.sm),
      child: Row(
        children: <Widget>[
          if (index != null) ...<Widget>[
            Text(index!,
                style: RfFont.badge.copyWith(color: c.accent)),
            const SizedBox(width: RfGap.xs),
          ],
          Expanded(
            child: Text(title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: RfFont.title.copyWith(color: c.ink)),
          ),
          if (trailing != null)
            Text(trailing!,
                style: RfFont.meta.copyWith(color: c.inkSoft)),
        ],
      ),
    );
  }
}

/// 普通卡:白面/深面 + 1px 细边 + 圆角 16,无阴影、无渐变

class RfCard extends StatelessWidget {
  final bool dark;
  final Widget child;
  final EdgeInsets padding;
  const RfCard({
    super.key,
    required this.dark,
    required this.child,
    this.padding = const EdgeInsets.all(RfGap.md),
  });

  @override
  Widget build(BuildContext context) {
    final RfColors c = RfColors(dark: dark, paper: false);
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.hair, width: 1),
      ),
      child: child,
    );
  }
}

/// Hero 卡:每屏最多 1 个,圆角 20,允许渐变;内部最多 1 个主按钮

/// 加载中文字体（真假时钟无关，渲染前调用）
Future<void> loadRfPreviewFont() async {
  for (final path in <String>[
    r"C:\Windows\Fonts\NotoSansSC-VF.ttf",
    r"C:\Windows\Fonts\Deng.ttf",
    r"C:\Windows\Fonts\msyh.ttc",
  ]) {
    final f = File(path);
    if (!f.existsSync()) continue;
    final bytes = Future<ByteData>.value(ByteData.sublistView(f.readAsBytesSync()));
    await (FontLoader("Roboto")..addFont(bytes)).load();
    final bytes2 = Future<ByteData>.value(ByteData.sublistView(f.readAsBytesSync()));
    await (FontLoader(rfFF)..addFont(bytes2)).load();
    return;
  }
}

/// 加载 Material Icons（FilledButton 图标等）
Future<void> loadRfPreviewIcons() async {
  for (final path in <String>[
    r"D:\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf",
    r"C:\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf",
  ]) {
    final f = File(path);
    if (!f.existsSync()) continue;
    await (FontLoader("MaterialIcons")
          ..addFont(Future<ByteData>.value(ByteData.sublistView(f.readAsBytesSync()))))
        .load();
    return;
  }
}
