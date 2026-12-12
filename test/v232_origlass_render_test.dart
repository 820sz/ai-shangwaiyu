// 原味琉璃 · 统一版 mockup（2026-12-13 用户：要原来的琉璃玻璃，且 hero 要有文章插图）
// 只做预览：不改 lib/、不 commit。配色/材质直接取 V4Skin.jellyLight / jellyDark。
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:readflow/config/v4_theme.dart';

const String _ff = 'PreviewCJK';
const String _cover = r'D:\readflow\docs\ui-preview\real\_cover-nvidia.png';
late Uint8List _coverBytes;

Future<void> _font() async {
  for (final String p in <String>[
    r'C:\Windows\Fonts\NotoSansSC-VF.ttf',
    r'C:\Windows\Fonts\Deng.ttf',
  ]) {
    final File f = File(p);
    if (!f.existsSync()) continue;
    for (final String fam in <String>['Roboto', _ff]) {
      await (FontLoader(fam)
            ..addFont(Future<ByteData>.value(
                ByteData.sublistView(f.readAsBytesSync()))))
          .load();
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
    await (FontLoader('MaterialIcons')
          ..addFont(Future<ByteData>.value(
              ByteData.sublistView(f.readAsBytesSync()))))
        .load();
    return;
  }
}

TextStyle _ts(V4Skin s, double size,
        {FontWeight w = FontWeight.w400, Color? c, double? h}) =>
    TextStyle(
      fontFamily: _ff,
      fontSize: size,
      height: h,
      fontWeight: w,
      color: c ?? s.ink,
    );

/// 页面底：页底色 + 两张柔光斑（让玻璃卡有可模糊的东西）
Widget _pageBg(V4Skin s) => Stack(
      fit: StackFit.expand,
      children: <Widget>[
        ColoredBox(color: s.pageBg),
        Positioned(top: -160, left: -120, child: _orb(s.pastels[1].first, 460)),
        Positioned(bottom: -200, right: -160, child: _orb(s.pastels[2].last, 520)),
        Positioned(top: 420, right: -120, child: _orb(s.pastels[0].first, 380)),
      ],
    );

Widget _orb(Color c, double size) => SizedBox(
      width: size,
      height: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(colors: <Color>[
            c.withValues(alpha: 0.38),
            c.withValues(alpha: 0),
          ]),
        ),
      ),
    );

/// 玻璃卡：磨砂 + 半透白 + 1px 高光边 + 轻阴影（V4 原味）
Widget _glass(V4Skin s, Widget child,
        {double radius = 26,
        EdgeInsets pad = const EdgeInsets.all(16),
        List<BoxShadow>? shadow}) =>
    Container(
      padding: pad,
      decoration: BoxDecoration(
        color: s.glass,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
            color: s.dark
                ? Colors.white.withValues(alpha: 0.10)
                : Colors.white.withValues(alpha: 0.85),
            width: 1),
        boxShadow: shadow ?? s.shadow,
      ),
      child: child,
    );

Widget _hero(V4Skin s) {
  final List<Color> g = s.heroGradient;
  return Container(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(s.heroRadius),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: g,
      ),
      border: Border.all(color: Colors.white.withValues(alpha: 0.65)),
      boxShadow: s.heroShadow,
    ),
    padding: const EdgeInsets.all(14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: Image.memory(_coverBytes,
                  width: 96, height: 96, fit: BoxFit.cover),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('继续读', style: _ts(s, 11, w: FontWeight.w700, c: s.accent)),
                  const SizedBox(height: 4),
                  Text('英伟达黄仁勋在众议院被质询时说了 138 次“我…”',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: _ts(s, 16, w: FontWeight.w800, h: 1.3)),
                  const SizedBox(height: 6),
                  Text('上次读到 62% · 约 9 分钟读完',
                      style: _ts(s, 12, c: s.inkSoft)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Text('62%', style: _ts(s, 20, w: FontWeight.w800)),
                Text('已读', style: _ts(s, 11, c: s.inkFaint)),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Container(
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(gradient: s.accentFill),
            child: Text('继续读',
                style: _ts(s, 14, w: FontWeight.w700, c: s.onAccent)),
          ),
        ),
      ],
    ),
  );
}

Widget _section(String no, String title, V4Skin s) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Row(children: <Widget>[
        Text(no, style: _ts(s, 10.5, w: FontWeight.w800, c: s.accent)),
        const SizedBox(width: 8),
        Text(title, style: _ts(s, 15, w: FontWeight.w800)),
      ]),
    );

Widget _row(V4Skin s, IconData icon, String title, String sub, Color tint,
        {bool last = false}) =>
    Container(
      decoration: BoxDecoration(
        border: last
            ? null
            : Border(bottom: BorderSide(color: s.hairline.withValues(alpha: 0.7))),
      ),
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(children: <Widget>[
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: <Color>[tint, tint.withValues(alpha: 0.6)]),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(icon, size: 18, color: s.ink),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(title, style: _ts(s, 13.5, w: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _ts(s, 12, c: s.inkSoft)),
            ],
          ),
        ),
        Icon(Icons.chevron_right, size: 18, color: s.inkFaint),
      ]),
    );

Widget _input(V4Skin s) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _hero(s),
          _section('01', '今天读什么', s),
          _glass(s, Column(children: <Widget>[
            _row(s, Icons.travel_explore, '找材料', '频道 / 自由搜 / 按我的情况', s.pastels[3].first),
            _row(s, Icons.photo_camera_outlined, '上传材料', '拍照 / 相册 / 链接 / 文件', s.pastels[0].first, last: true),
          ])),
          _section('02', '我的内容', s),
          _glass(s, Column(children: <Widget>[
            _row(s, Icons.auto_awesome, 'AI 生词定制文章', '用生词写一篇 · 已有 3 篇', s.pastels[1].first),
            _row(s, Icons.menu_book_outlined, '我的词汇本', '共 486 词 · 12 个待复习', s.pastels[2].last, last: true),
          ])),
        ],
      ),
    );

Widget _output(V4Skin s) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _glass(s, Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
            Text('继续练习', style: _ts(s, 11, w: FontWeight.w700, c: s.accent)),
            const SizedBox(height: 4),
            Text('上次写到第 2 篇 · 差 1 处升级', style: _ts(s, 16, w: FontWeight.w800)),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Container(
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(gradient: s.accentFill),
                child: Text('继续练',
                    style: _ts(s, 14, w: FontWeight.w700, c: s.onAccent)),
              ),
            ),
          ])),
          _section('01', '四阶', s),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.35,
            children: <Widget>[
              for (var i = 0; i < 4; i++)
                _glass(s, Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Icon(Icons.edit_note, size: 20,
                        color: s.ink),
                    Text(<String>['写词', '写句', '写段', '写篇'][i],
                        style: _ts(s, 16, w: FontWeight.w800)),
                    Text(<String>['认词 / 拼写', '中译英回译', '摘要 / 续写', '批改 / 复盘'][i],
                        style: _ts(s, 11.5, c: s.inkSoft)),
                  ],
                ), radius: 20, pad: const EdgeInsets.all(12)),
            ],
          ),
          _section('02', '写译与复盘', s),
          _glass(s, Column(children: <Widget>[
            _row(s, Icons.rate_review_outlined, '写译批改', '按目标考试 rubric 给维度分', s.pastels[0].last),
            _row(s, Icons.history, '写译记录', '看历史批改与问题', s.pastels[3].last),
            _row(s, Icons.inventory_2_outlined, '题库', '做过的题组可重练', s.pastels[1].last, last: true),
          ])),
        ],
      ),
    );

Widget _shell(V4Skin s, String eyebrow, String title, Widget body) =>
    Material(
      color: Colors.transparent,
      child: DefaultTextStyle(
        style:
            TextStyle(fontFamily: _ff, color: s.ink, decoration: TextDecoration.none),
        child: Stack(
      fit: StackFit.expand,
      children: <Widget>[
        _pageBg(s),
        SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: s.dark
                        ? <Color>[Color(0xFF171A24), Color(0x00171A24)]
                        : <Color>[Colors.white.withValues(alpha: 0.75), Colors.white.withValues(alpha: 0)],
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(eyebrow, style: _ts(s, 12, c: s.inkSoft)),
                    const SizedBox(height: 2),
                    Text(title, style: _ts(s, 28, w: FontWeight.w800)),
                  ],
                ),
              ),
              Expanded(child: body),
            ],
          ),
        ),
      ],
        ),
      ),
    );

Future<void> _capture(WidgetTester tester, GlobalKey key, String name) async {
  final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final img = await b.toImage(pixelRatio: 3);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    final data = bytes!.buffer.asUint8List();
    Directory('docs/ui-preview/real').createSync(recursive: true);
    File('docs/ui-preview/real/$name.png').writeAsBytesSync(data);
    img.dispose();
  });
}

void main() {
  testWidgets('original glass mockups', (tester) async {
    _coverBytes = File(_cover).readAsBytesSync();
    await _font();
    await _icons();
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    Future<void> shot(String name, V4Skin skin, String eyebrow, String title,
        Widget body) async {
      final key = GlobalKey();
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(useMaterial3: true, fontFamily: _ff),
        home: RepaintBoundary(
          key: key,
          child: SizedBox(
            width: 390,
            height: 844,
            child: _shell(skin, eyebrow, title, body),
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 600)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      await _capture(tester, key, name);
    }

    await shot('v232-origlass-input-light', V4Skin.jellyLight, '2026 年 12 月 13 日 · 周六', '输入', _input(V4Skin.jellyLight));
    await shot('v232-origlass-input-dark', V4Skin.jellyDark, '2026 年 12 月 13 日 · 周六', '输入', _input(V4Skin.jellyDark));
    await shot('v232-origlass-output-light', V4Skin.jellyLight, '2026 年 12 月 13 日 · 周六', '输出', _output(V4Skin.jellyLight));
    await shot('v232-origlass-output-dark', V4Skin.jellyDark, '2026 年 12 月 13 日 · 周六', '输出', _output(V4Skin.jellyDark));
  });
}
