// v2.32 琉璃玻璃配色 · 3 变体 mockup(A 冰蓝 / B 墨夜 / C 月白),9 张。
// 只做预览:不改 lib/、不 commit。结构沿用设计系统 v2(Rf),材质换成琉璃玻璃。
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const String _ff = 'PreviewCJK';

Future<void> _font() async {
  for (final String p in <String>[
    r'C:\Windows\Fonts\NotoSansSC-VF.ttf',
    r'C:\Windows\Fonts\Deng.ttf',
  ]) {
    final File f = File(p);
    if (!f.existsSync()) continue;
    for (final String fam in <String>['Roboto', _ff]) {
      final Future<ByteData> b =
          Future<ByteData>.value(ByteData.sublistView(f.readAsBytesSync()));
      await (FontLoader(fam)..addFont(b)).load();
    }
    return;
  }
}

Future<void> _icons() async {
  for (final String p in <String>[
    r'D:\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf',
    r'C:\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf',
  ]) {
    final File f = File(p);
    if (!f.existsSync()) continue;
    final FontLoader l = FontLoader('MaterialIcons')
      ..addFont(
          Future<ByteData>.value(ByteData.sublistView(f.readAsBytesSync())));
    await l.load();
    return;
  }
}

/// 一个琉璃变体在浅/深两套底色下的完整 token。
class G {
  final bool dark;
  final Color page1;
  final Color page2;
  final Color ink;
  final Color inkSoft;
  final Color accent;
  final Color orb1;
  final Color orb2;

  /// 玻璃卡的白色填充比例(浅 0.5–0.7 / 深 0.07–0.12)
  final double cardA;
  final double heroA;

  /// 页头玻璃填充比例(比卡片更通透一点)
  final double headA;

  /// BackdropFilter 模糊半径
  final double blur;

  /// 1px 高光边
  final Color edge;

  const G({
    required this.dark,
    required this.page1,
    required this.page2,
    required this.ink,
    required this.inkSoft,
    required this.accent,
    required this.orb1,
    required this.orb2,
    required this.cardA,
    required this.heroA,
    required this.headA,
    required this.blur,
    required this.edge,
  });
}

// ── A 冰蓝琉璃:冷白清透,靛蓝克制 ──────────────────────────────────
const G aL = G(
  dark: false,
  page1: Color(0xFFF4F7FB),
  page2: Color(0xFFE9EFF8),
  ink: Color(0xFF14161C),
  inkSoft: Color(0xFF5B6270),
  accent: Color(0xFF4C6FFF),
  orb1: Color(0x388FB6FF),
  orb2: Color(0x2A9FC6FF),
  cardA: 0.58,
  heroA: 0.66,
  headA: 0.62,
  blur: 24,
  edge: Color(0xB3FFFFFF),
);
const G aD = G(
  dark: true,
  page1: Color(0xFF0B0D12),
  page2: Color(0xFF101420),
  ink: Color(0xFFF2F4F8),
  inkSoft: Color(0xFFA7AEBC),
  accent: Color(0xFF8FA8FF),
  orb1: Color(0x4A4C6FFF),
  orb2: Color(0x337FA8FF),
  cardA: 0.08,
  heroA: 0.11,
  headA: 0.10,
  blur: 28,
  edge: Color(0x1FFFFFFF),
);

// ── B 墨夜琉璃:深墨底玻璃层叠,冰蓝强调 ────────────────────────────
const G bL = G(
  dark: false,
  page1: Color(0xFFEEF0F4),
  page2: Color(0xFFE4E7EE),
  ink: Color(0xFF171A20),
  inkSoft: Color(0xFF5D6573),
  accent: Color(0xFF5E7FD0),
  orb1: Color(0x2E7FA8FF),
  orb2: Color(0x1F0C0E14),
  cardA: 0.55,
  heroA: 0.64,
  headA: 0.60,
  blur: 26,
  edge: Color(0xB3FFFFFF),
);
const G bD = G(
  dark: true,
  page1: Color(0xFF0C0E14),
  page2: Color(0xFF12151F),
  ink: Color(0xFFF2F4F8),
  inkSoft: Color(0xFFA7AEBC),
  accent: Color(0xFF7FA8FF),
  orb1: Color(0x4D7FA8FF),
  orb2: Color(0x2E0C0E14),
  cardA: 0.07,
  heroA: 0.12,
  headA: 0.11,
  blur: 28,
  edge: Color(0x1FFFFFFF),
);

// ── C 月白琉璃:最克制,灰蓝强调,零彩色渐变 ────────────────────────
const G cL = G(
  dark: false,
  page1: Color(0xFFF7F7F4),
  page2: Color(0xFFEFEFEA),
  ink: Color(0xFF1B1B1B),
  inkSoft: Color(0xFF666666),
  accent: Color(0xFF7F93B2),
  orb1: Color(0x22A9A9A0),
  orb2: Color(0x1A7F93B2),
  cardA: 0.48,
  heroA: 0.56,
  headA: 0.54,
  blur: 20,
  edge: Color(0xBFFFFFFF),
);
const G cD = G(
  dark: true,
  page1: Color(0xFF121210),
  page2: Color(0xFF171714),
  ink: Color(0xFFF1F1EC),
  inkSoft: Color(0xFFA5A59E),
  accent: Color(0xFF9AA9C0),
  orb1: Color(0x24A9A9A0),
  orb2: Color(0x1A7F93B2),
  cardA: 0.075,
  heroA: 0.11,
  headA: 0.10,
  blur: 24,
  edge: Color(0x1FFFFFFF),
);

const List<G> variants = <G>[aL, aD, bL, bD, cL, cD];

// ── 材质件 ─────────────────────────────────────────────────────────
Widget _orb(Color c, double size) => SizedBox(
      width: size,
      height: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: <Color>[c, c.withValues(alpha: 0)],
          ),
        ),
      ),
    );

Widget _bg(G t) => Stack(
      fit: StackFit.expand,
      children: <Widget>[
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[t.page1, t.page2],
            ),
          ),
        ),
        Positioned(top: -140, left: -100, child: _orb(t.orb1, 460)),
        Positioned(top: 320, right: -160, child: _orb(t.orb2, 440)),
        Positioned(bottom: -180, right: -140, child: _orb(t.orb1, 520)),
        Positioned(bottom: 120, left: -180, child: _orb(t.orb2, 380)),
      ],
    );

/// 玻璃卡:模糊背景 + 白半透明 + 1px 高光边 + 顶部微高光渐变(无阴影、无彩色)。
Widget _glass(
  G t,
  Widget child, {
  EdgeInsets pad = const EdgeInsets.all(16),
  double radius = 16,
  double? a,
}) {
  final double alpha = a ?? t.cardA;
  return ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: BackdropFilter(
      filter: ui.ImageFilter.blur(sigmaX: t.blur, sigmaY: t.blur),
      child: Container(
        padding: pad,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: t.edge, width: 1),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[
              Colors.white.withValues(alpha: alpha + (t.dark ? 0.03 : 0.06)),
              Colors.white.withValues(alpha: alpha),
            ],
          ),
        ),
        child: child,
      ),
    ),
  );
}

TextStyle _s(TextStyle b, G t, {Color? c}) => b.copyWith(
      fontFamily: _ff,
      color: c ?? t.ink,
    );

Widget _h1(String text, G t) => Text(text,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: _s(const TextStyle(
        fontSize: 28, height: 1.15, fontWeight: FontWeight.w800), t));

Widget _h2(String text, G t) => Text(text,
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
    style: _s(const TextStyle(
        fontSize: 22, height: 1.2, fontWeight: FontWeight.w800), t));

Widget _title(String text, G t) => Text(text,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: _s(const TextStyle(
        fontSize: 17, height: 1.3, fontWeight: FontWeight.w700), t));

Widget _label(String text, G t, {Color? c}) => Text(text,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: _s(const TextStyle(
        fontSize: 13, height: 1.4, fontWeight: FontWeight.w600),
        t, c: c));

Widget _meta(String text, G t, {Color? c}) => Text(text,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: _s(const TextStyle(
        fontSize: 12, height: 1.4, fontWeight: FontWeight.w400),
        t, c: c ?? t.inkSoft));

/// 页头:统一柔光玻璃头(二级页左侧返回),96 高,全部变体同款。
Widget _header(G t, String eyebrow, String title, {bool back = false}) {
  return ClipRect(
    child: BackdropFilter(
      filter: ui.ImageFilter.blur(sigmaX: t.blur, sigmaY: t.blur),
      child: Container(
        height: 96,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[
              Colors.white.withValues(alpha: t.headA + (t.dark ? 0.03 : 0.07)),
              Colors.white.withValues(alpha: t.headA),
            ],
          ),
          border: Border(bottom: BorderSide(color: t.edge)),
        ),
        child: Row(
          children: <Widget>[
            if (back)
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Text('\u2039',
                    style: _s(
                        const TextStyle(fontSize: 24, height: 1), t)),
              ),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _meta(eyebrow, t),
                  const SizedBox(height: 2),
                  _h1(title, t),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Widget _section(String no, String title, G t, {String? trailing}) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 12),
      child: Row(
        children: <Widget>[
          _meta(no, t, c: t.accent),
          const SizedBox(width: 8),
          Expanded(child: _title(title, t)),
          if (trailing != null) _meta(trailing, t),
        ],
      ),
    );

Widget _row(G t, String title, String sub, {String? value, bool last = false}) {
  return SizedBox(
    height: 52,
    child: Row(
      children: <Widget>[
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _label(title, t),
              _meta(sub, t),
            ],
          ),
        ),
        if (value != null) ...<Widget>[
          const SizedBox(width: 8),
          _meta(value, t),
        ],
        const SizedBox(width: 6),
        _meta('\u203A', t),
        if (!last) const SizedBox(width: 0),
      ],
    ),
  );
}

Widget _rows(G t, List<List<String>> items) {
  final List<Widget> out = <Widget>[];
  for (var i = 0; i < items.length; i++) {
    out.add(_row(t, items[i][0], items[i][1],
        value: items[i].length > 2 ? items[i][2] : null));
    if (i != items.length - 1) {
      out.add(Divider(height: 0.8, thickness: 0.8, color: t.edge));
    }
  }
  return _glass(t, Column(children: out),
      pad: const EdgeInsets.symmetric(horizontal: 16));
}

Widget _primary(G t, String label) => Container(
      height: 48,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: t.accent,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(label,
          maxLines: 1,
          style: _s(
              const TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w700, height: 1.2),
              t,
              c: Colors.white)),
    );

Widget _hero(G t, String eyebrow, String title, String meta, String metric,
    String metricLabel, String cta) {
  return _glass(
    t,
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _meta(eyebrow, t, c: t.accent),
                  const SizedBox(height: 4),
                  _h2(title, t),
                  const SizedBox(height: 4),
                  _meta(meta, t),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Text(metric,
                    style: _s(
                        const TextStyle(
                            fontSize: 22,
                            height: 1.1,
                            fontWeight: FontWeight.w800),
                        t)),
                _meta(metricLabel, t),
              ],
            ),
          ],
        ),
        const SizedBox(height: 16),
        _primary(t, cta),
      ],
    ),
    radius: 20,
    a: t.heroA,
  );
}

// ── 输入页 / 输出页内容(结构同设计系统 v2,材质由 G 决定)──────────────
Widget _inputBody(G t) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _hero(t, '继续读', 'The Four Million · 第二节', '上次读到 62% · 约 9 分钟读完',
            '62%', '已读', '继续读'),
        _section('01', '今天读什么', t),
        _rows(t, <List<String>>[
          <String>['找材料', '频道 / 自由搜 / 按我的情况'],
          <String>['上传材料', '拍照 / 相册 / 链接 / 文件'],
        ]),
        _section('02', '我的内容', t),
        _rows(t, <List<String>>[
          <String>['AI 生词定制文章', '用生词写一篇 · 已有 3 篇'],
          <String>['我的词汇本', '共 486 词 · 12 个待复习'],
        ]),
      ],
    );

Widget _tier(G t, String no, String name, String done, {bool active = false}) {
  return _glass(
    t,
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _meta(no, t, c: active ? t.accent : t.inkSoft),
        const SizedBox(height: 8),
        _label(name, t),
        const SizedBox(height: 2),
        _meta(done, t),
      ],
    ),
    pad: const EdgeInsets.all(12),
    radius: 16,
    a: active ? t.heroA : t.cardA,
  );
}

Widget _outputBody(G t) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _hero(t, '继续练习', '写译 · 段落练习', '上次 78 分 · 冠词错 3 处', '78', '上次得分',
            '继续练习'),
        _section('01', '四阶练习', t),
        Row(children: <Widget>[
          Expanded(child: _tier(t, '01', '写词', '已完成 12/20', active: true)),
          const SizedBox(width: 12),
          Expanded(child: _tier(t, '02', '写句', '已完成 8/20')),
        ]),
        const SizedBox(height: 12),
        Row(children: <Widget>[
          Expanded(child: _tier(t, '03', '写段', '已完成 5/12')),
          const SizedBox(width: 12),
          Expanded(child: _tier(t, '04', '写篇', '已完成 2/6')),
        ]),
        _section('02', '待办', t),
        _rows(t, <List<String>>[
          <String>['复习到期词', '今天到期 42 个 · 约 12 分钟', '42'],
        ]),
        _section('03', '写译与复盘', t),
        _rows(t, <List<String>>[
          <String>['写译批改', '本周提交 3 篇', '3'],
          <String>['写译记录', '共 18 篇 · 均分 78', '18'],
          <String>['题库', '真题 120 · 按考点筛', '120'],
        ]),
      ],
    );

Widget _page(G t, String eyebrow, String title, Widget body, {bool back = false}) {
  return Stack(
    fit: StackFit.expand,
    children: <Widget>[
      _bg(t),
      Column(
        children: <Widget>[
          _header(t, eyebrow, title, back: back),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              child: body,
            ),
          ),
        ],
      ),
    ],
  );
}

// ── 出图 ───────────────────────────────────────────────────────────
Future<void> _capture(WidgetTester tester, GlobalKey key, String name) async {
  final RenderRepaintBoundary b =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final ui.Image img = await b.toImage(pixelRatio: 3);
    final ByteData? bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    Directory('docs/ui-preview/real').createSync(recursive: true);
    File('docs/ui-preview/real/$name.png')
        .writeAsBytesSync(bytes!.buffer.asUint8List());
    img.dispose();
  });
}

Future<void> _render(
    WidgetTester tester, String name, G t, Widget Function(G) build) async {
  final GlobalKey key = GlobalKey();
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      fontFamily: _ff,
      brightness: t.dark ? Brightness.dark : Brightness.light,
    ),
    home: MediaQuery(
      data: const MediaQueryData(
        size: Size(390, 844),
        padding: EdgeInsets.only(top: 44),
        viewPadding: EdgeInsets.only(top: 44),
        devicePixelRatio: 1,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: DefaultTextStyle(
          style: TextStyle(fontFamily: _ff, color: t.ink),
          child: SizedBox(
            width: 390,
            height: 844,
            child: RepaintBoundary(key: key, child: build(t)),
          ),
        ),
      ),
    ),
  ));
  await tester.pump(const Duration(milliseconds: 120));
  final Object? ex = tester.takeException();
  if (ex != null) {
    File('docs/ui-preview/real/v232-glass-warnings.txt')
      ..createSync(recursive: true)
      ..writeAsStringSync('$name: $ex\n', mode: FileMode.append);
  }
  await _capture(tester, key, name);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('v232 琉璃玻璃 3 变体 · 9 张', (WidgetTester tester) async {
    await _font();
    await _icons();
    addTearDown(tester.view.reset);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;

    const List<String> ids = <String>['A', 'B', 'C'];
    for (var i = 0; i < 3; i++) {
      final G light = <G>[aL, bL, cL][i];
      final G dark = <G>[aD, bD, cD][i];
      await _render(tester, 'v232-glass-${ids[i]}-input', light,
          (G t) => _page(t, '2026 年 12 月 13 日 · 周六', '输入', _inputBody(t)));
      await _render(tester, 'v232-glass-${ids[i]}-output', light,
          (G t) => _page(t, '输出 · 12 月 13 日', '输出', _outputBody(t)));
      await _render(tester, 'v232-glass-${ids[i]}-dark', dark,
          (G t) => _page(t, '2026 年 12 月 13 日 · 周六', '输入', _inputBody(t)));
    }
  });
}
