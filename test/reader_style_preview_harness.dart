/// 阅读器方案稿 · 公共渲染件（v2.40 方案稿，**不是生产页**）。
///
/// 用户 2026-12-15 反馈：上一版 mockup「腻、AI 味」，且「工具箱必须保留，
/// 只是优化每个工具的定位、使用方式、交互」。
///
/// 所以这里**不用外来设计稿风格**：全部用 App 自己的设计令牌（V4Skin / Rf / 全局
/// sans 字阶 + 靛青强调色 + 玻璃面）渲染。具体出图在两个测试文件里：
/// - `reader_style_preview_test.dart`：A 全玻璃阅读 / B 纸面正文 + 玻璃外壳
/// - `reader_toolbox_preview_test.dart`：C 工具箱（阅读控制台）重排
///
/// 出图：`docs/ui-preview/plan/reader-style-*.png`
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/config/theme.dart';
import 'package:readflow/config/v4_theme.dart';
import 'package:readflow/widgets/rf/rf.dart';

const String _ff = 'PreviewCJK';

/// 供其它方案稿文件复用的字体族名（同一份已加载的预览中文字体）
const String rspFF = 'PreviewCJK';
const String _outDir = r'D:\readflow\docs\ui-preview\plan';

Future<void> rspLoadFonts() async {
  for (final String p in <String>[
    r'C:\Windows\Fonts\NotoSansSC-VF.ttf',
    r'C:\Windows\Fonts\Deng.ttf',
    r'C:\Windows\Fonts\msyh.ttc',
  ]) {
    final File f = File(p);
    if (!f.existsSync()) continue;
    final ByteData b = ByteData.sublistView(f.readAsBytesSync());
    await (FontLoader('Roboto')..addFont(Future<ByteData>.value(b))).load();
    await (FontLoader(_ff)..addFont(Future<ByteData>.value(b))).load();
    await (FontLoader('Ahem')..addFont(Future<ByteData>.value(b))).load();
    return;
  }
}

Future<void> rspLoadIcons() async {
  for (final String p in <String>[
    r'D:\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf',
    r'C:\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf',
  ]) {
    final File f = File(p);
    if (!f.existsSync()) continue;
    await (FontLoader('MaterialIcons')
          ..addFont(Future<ByteData>.value(
              ByteData.sublistView(f.readAsBytesSync()))))
        .load();
    return;
  }
}

ThemeData rspTheme(bool dark) {
  final ThemeData base = dark ? AppTheme.darkTheme : AppTheme.lightTheme;
  return base.copyWith(
    textTheme: base.textTheme.apply(fontFamily: _ff),
    primaryTextTheme: base.primaryTextTheme.apply(fontFamily: _ff),
  );
}

// ── 文章内容（和真实阅读器同一篇，方便比较）──────────────────────────

const String _kicker = 'READING · 文章';
const String _title = 'The Quiet Hour';
const String _meta = 'The Atlantic · C1 · 约 8 分钟 · 930 词';

const List<(String, List<String>)> _paras = <(String, List<String>)>[
  (
    'For decades the office celebrated the busy generalist: the person who '
        'answers email during a call and edits a deck while replying to a '
        'message.',
    <String>['generalist'],
  ),
  (
    'The evidence is unusually consistent. What multitasking produces is not '
        'more output but a thinner, more distracted version of it — and the '
        'cost is paid in working memory.',
    <String>['multitasking', 'distracted'],
  ),
  (
    'That is why a quiet hour can feel more productive than a crowded '
        'afternoon: the effort is simply continuous.',
    <String>[],
  ),
];

/// 把 `marked` 里的词染成强调色 + 下划线（模拟真实阅读器里的点词高亮）
TextSpan _rich(V4Skin s, String text, List<String> marked,
    {double size = 17, double height = 1.8, Color? color, FontWeight? weight}) {
  final TextStyle base = TextStyle(
    fontFamily: _ff,
    fontSize: size,
    height: height,
    color: color ?? s.ink,
    fontWeight: weight ?? FontWeight.w400,
  );
  final String lower = text.toLowerCase();
  final List<(int, int)> hits = <(int, int)>[];
  for (final String m in marked) {
    final int i = lower.indexOf(m.toLowerCase());
    if (i >= 0) hits.add((i, m.length));
  }
  hits.sort((a, b) => a.$1.compareTo(b.$1));
  final List<InlineSpan> out = <InlineSpan>[];
  int at = 0;
  for (final (int i, int len) in hits) {
    if (i < at) continue;
    if (i > at) out.add(TextSpan(text: text.substring(at, i)));
    out.add(TextSpan(
      text: text.substring(i, i + len),
      style: TextStyle(
        color: s.accent,
        fontWeight: FontWeight.w700,
        decoration: TextDecoration.underline,
        decorationColor: s.accent.withValues(alpha: 0.55),
        decorationThickness: 1.6,
      ),
    ));
    at = i + len;
  }
  if (at < text.length) out.add(TextSpan(text: text.substring(at)));
  return TextSpan(style: base, children: out);
}

Widget _article(V4Skin s, {bool onGlass = false}) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: <Widget>[
      Text(
        _kicker,
        style: TextStyle(
          fontFamily: _ff,
          fontSize: 11,
          letterSpacing: 1.4,
          fontWeight: FontWeight.w800,
          color: s.accent,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        _title,
        style: TextStyle(
          fontFamily: _ff,
          fontSize: 26,
          height: 1.15,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.5,
          color: s.ink,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        _meta,
        style: TextStyle(
          fontFamily: _ff,
          fontSize: 12,
          height: 1.4,
          color: s.inkSoft,
        ),
      ),
      const SizedBox(height: 14),
      Container(height: 1, color: s.hairline),
      const SizedBox(height: 16),
      for (final (String p, List<String> m) in _paras) ...<Widget>[
        Text.rich(_rich(s, p, m), textAlign: TextAlign.start),
        const SizedBox(height: 16),
      ],
    ],
  );
}

// ── 通用：顶部玻璃条 ─────────────────────────────────────────────────

Widget _topBar(V4Skin s, {bool showTitle = false}) {
  return Padding(
    padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
    child: Row(
      children: <Widget>[
        RfHeaderAction(
          icon: Icons.arrow_back_ios_new_rounded,
          glass: true,
          size: 15,
          dimension: 30,
          onTap: () {},
        ),
        const SizedBox(width: 10),
        if (showTitle)
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '阅读',
                  style: TextStyle(
                    fontFamily: _ff,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: s.ink,
                  ),
                ),
              ],
            ),
          )
        else
          const Spacer(),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: s.glass,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: RfGlass.edge(s)),
          ),
          child: Text(
            '37%',
            style: TextStyle(
              fontFamily: _ff,
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: s.ink,
            ),
          ),
        ),
        const SizedBox(width: 8),
        RfHeaderAction(
          icon: Icons.text_fields_rounded,
          glass: true,
          size: 17,
          dimension: 30,
          onTap: () {},
        ),
      ],
    ),
  );
}

// ── 通用：底部工具坞 ─────────────────────────────────────────────────

Widget _dockItem(V4Skin s, IconData icon, String label,
    {bool active = false, bool last = false}) {
  return Expanded(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 34,
          height: 30,
          decoration: active
              ? BoxDecoration(
                  color: s.accent.withValues(alpha: s.dark ? 0.22 : 0.12),
                  borderRadius: BorderRadius.circular(10),
                )
              : null,
          alignment: Alignment.center,
          child: Icon(
            icon,
            size: 20,
            color: active ? s.accent : s.inkSoft,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: TextStyle(
            fontFamily: _ff,
            fontSize: 10.5,
            height: 1.2,
            fontWeight: active ? FontWeight.w700 : FontWeight.w600,
            color: active ? s.accent : s.inkSoft,
          ),
        ),
      ],
    ),
  );
}

/// 底部工具坞：进度线 + 4 个高频工具 + 右侧「工具箱」入口。
Widget _dock(V4Skin s, {int active = 0}) {
  return Container(
    decoration: RfGlass.decoration(s, radius: 28),
    padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        // 进度线（贴工具坞顶边）
        ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          child: SizedBox(
            height: 3,
            child: Row(
              children: <Widget>[
                Expanded(
                  flex: 37,
                  child: Container(color: s.accent),
                ),
                Expanded(
                  flex: 63,
                  child: Container(color: s.hairline),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: <Widget>[
            _dockItem(s, Icons.translate_rounded, '翻译', active: active == 0),
            _dockItem(s, Icons.chat_bubble_outline_rounded, '追问',
                active: active == 1),
            _dockItem(s, Icons.bookmark_add_outlined, '收词',
                active: active == 2),
            _dockItem(s, Icons.list_alt_rounded, '目录', active: active == 3),
            Container(width: 1, height: 30, color: s.hairline),
            const SizedBox(width: 4),
            _dockItem(s, Icons.apps_rounded, '工具箱', last: true),
          ],
        ),
      ],
    ),
  );
}

// ── 方案 A：全玻璃阅读（正文放在玻璃纸上）──────────────────────────

Widget readerA({required bool dark}) {
  return Scaffold(
    backgroundColor: Colors.transparent,
    body: Stack(
      children: <Widget>[
        const RfBackdrop(),
        SafeArea(
          child: Builder(
            builder: (BuildContext context) {
              final V4Skin s = V4Skin.of(context);
              return Column(
                children: <Widget>[
                  _topBar(s),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                      child: RfCard(
                        radius: 26,
                        padding: const EdgeInsets.fromLTRB(18, 18, 18, 6),
                        child: _article(s, onGlass: true),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        Positioned(
          left: 12,
          right: 12,
          bottom: 12,
          child: SafeArea(
            top: false,
            child: Builder(
              builder: (BuildContext context) => _dock(V4Skin.of(context)),
            ),
          ),
        ),
      ],
    ),
  );
}

// ── 方案 B：纸面正文 + 玻璃外壳 ──────────────────────────────────────

Widget readerB({required bool dark}) {
  return Scaffold(
    body: Stack(
      children: <Widget>[
        Builder(
          builder: (BuildContext context) {
            final V4Skin s = V4Skin.of(context);
            return Column(
              children: <Widget>[
                Container(
                  color: s.dark ? const Color(0xFF16181C) : const Color(0xFFF4F4F1),
                  child: SafeArea(
                    bottom: false,
                    child: _topBar(s),
                  ),
                ),
                Expanded(
                  child: Container(
                    color: s.dark ? const Color(0xFF16181C) : const Color(0xFFF4F4F1),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 110),
                      child: _article(s),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
        Positioned(
          left: 12,
          right: 12,
          bottom: 12,
          child: SafeArea(
            top: false,
            child: Builder(
              builder: (BuildContext context) => _dock(V4Skin.of(context)),
            ),
          ),
        ),
      ],
    ),
  );
}

// ── 出图 ─────────────────────────────────────────────────────────────

Future<void> rspShoot(WidgetTester tester, Widget page, String name,
    {bool dark = false}) async {
  final GlobalKey key = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      key: ValueKey<String>(name),
      debugShowCheckedModeBanner: false,
      theme: rspTheme(dark),
      home: RepaintBoundary(key: key, child: page),
    ),
  );
  await tester.pumpAndSettle(const Duration(milliseconds: 16));
  final RenderRepaintBoundary b =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final ui.Image img = await b.toImage(pixelRatio: 2);
    final ByteData? data = await img.toByteData(format: ui.ImageByteFormat.png);
    final File f = File('$_outDir/reader-style-$name.png');
    f.parent.createSync(recursive: true);
    f.writeAsBytesSync(data!.buffer.asUint8List());
  });
}

