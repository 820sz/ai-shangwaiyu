/// v2.33 听力频道（输入 tab「听」档）真实渲染自检。
///
/// 想证明的不是"能跑"，而是三件事：
/// 1. 它和「读」档长在同一套骨架里（同一个 RfPage 页头 + 分段 + 玻璃卡）；
/// 2. v2.38：**能打开的源排前面、打不开的折叠成一节（点开还在）** + 难度档 +
///    可达性提示 + 「添加 RSS」+ 我的听力 + 版权口径都在；
/// 3. 浅色/深色都成立，没有溢出（`takeException` 空）；
///    外加单集弹层的「刷新换一批」真实样子。
///
/// 不联网：feed 与源可达性探测都注入假实现。
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/input/listening/listening_home_body.dart';
import 'package:readflow/services/listening/listening_catalog.dart';
import 'package:readflow/services/listening/listening_reachability.dart';
import 'package:readflow/widgets/rf/rf.dart';

const String _ff = 'PreviewCJK';
const String _outDir = r'D:\readflow\docs\ui-preview\real';

Future<void> _font() async {
  for (final String p in <String>[
    r'C:\Windows\Fonts\NotoSansSC-VF.ttf',
    r'C:\Windows\Fonts\Deng.ttf',
  ]) {
    final File f = File(p);
    if (!f.existsSync()) continue;
    final ByteData b = ByteData.sublistView(f.readAsBytesSync());
    await (FontLoader('Roboto')..addFont(Future<ByteData>.value(b))).load();
    await (FontLoader(_ff)..addFont(Future<ByteData>.value(b))).load();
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

ThemeData _theme(bool dark) {
  final ThemeData base = dark ? AppTheme.darkTheme : AppTheme.lightTheme;
  return base.copyWith(
    textTheme: base.textTheme.apply(fontFamily: _ff),
    primaryTextTheme: base.primaryTextTheme.apply(fontFamily: _ff),
  );
}

/// 与生产里「输入」tab 一样的壳：同一个 RfPage + 读/听 分段。
Widget _shell() => RfPage(
      back: false,
      eyebrow: '12 月 13 日 · 星期六',
      title: '输入',
      subHeader: Row(
        children: <Widget>[
          const RfPillButton(label: '读', icon: Icons.menu_book_rounded),
          const SizedBox(width: RfGap.xs),
          const RfPillButton(
            label: '听',
            icon: Icons.headphones_rounded,
            selected: true,
          ),
        ],
      ),
      body: const ListeningHomeBody(),
    );

/// 拍一张真实渲染图；[beforeShot] 在截图前跑（用来展开折叠区/滚到目标段落）。
Future<void> _shoot(
  WidgetTester tester,
  String name, {
  Future<void> Function()? beforeShot,
}) async {
  final GlobalKey key = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      key: ValueKey<String>(name),
      debugShowCheckedModeBanner: false,
      theme: _theme(name.endsWith('dark')),
      home: RepaintBoundary(key: key, child: _shell()),
    ),
  );
  await tester.pumpAndSettle(const Duration(milliseconds: 16));
  if (beforeShot != null) await beforeShot();
  expect(
    Theme.of(key.currentContext!).brightness,
    name.endsWith('dark') ? Brightness.dark : Brightness.light,
    reason: '主题没生效会让浅/深两张图一模一样',
  );
  expect(tester.takeException(), isNull, reason: '布局不能溢出');
  final RenderRepaintBoundary b =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final ui.Image img = await b.toImage(pixelRatio: 2);
    final ByteData? data = await img.toByteData(format: ui.ImageByteFormat.png);
    final File f = File('$_outDir/v233-listening-$name.png');
    f.parent.createSync(recursive: true);
    f.writeAsBytesSync(data!.buffer.asUint8List());
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    await _font();
    await _icons();
    tmp = await Directory.systemTemp.createTemp('rf_listening_ui');
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
    // v2.38：按"实测网络"注入探测结论 —— NPR 能开、BBC/VOA/TED 打不开，
    // 渲染图要能如实表现「能打开的排前面 + 打不开的收起」。
    ListeningReachability.debugProbe =
        (String feedUrl) async => feedUrl.contains('npr');
    ListeningReachability.debugDisableWrites = true;
  });

  tearDownAll(() async {
    ListeningReachability.debugProbe = null;
    ListeningReachability.debugDisableWrites = false;
    await Hive.close();
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  testWidgets('听力频道：源/难度/可达性/我的听力/版权口径 都在，浅+深各一张', (tester) async {
    tester.view.physicalSize = const Size(393 * 2, 852 * 2);
    tester.view.devicePixelRatio = 2;

    await _shoot(tester, 'light');
    // 关键内容必须真的在（不是空壳）
    expect(find.textContaining('选一个源'), findsOneWidget);
    expect(find.text('添加 RSS'), findsOneWidget);
    expect(find.textContaining('我的听力'), findsOneWidget);
    expect(find.textContaining('NPR · Life Kit'), findsOneWidget,
        reason: '实测能打开的源直接列在前面');
    // v2.38：打不开的源折叠成一节（行内断网图标 + 一段说明），不是删掉
    expect(find.textContaining('可能打不开的源（'), findsOneWidget);
    expect(find.byIcon(Icons.wifi_off_rounded), findsWidgets,
        reason: 'BBC/VOA/TED 打不开要看得见');
    expect(find.textContaining('当前网络可能打不开'), findsWidgets);
    expect(find.text('TED Talks Daily'), findsNothing,
        reason: '打不开的源默认收起，别让用户一个个点进去失望');
    expect(find.textContaining('不下载、不再分发'), findsOneWidget);

    await _shoot(tester, 'dark');
  });

  testWidgets('打不开的源展开后仍然都在（可试，不是删掉）', (tester) async {
    tester.view.physicalSize = const Size(393 * 2, 852 * 2);
    tester.view.devicePixelRatio = 2;
    // 展开后再拍：这张图是"折叠区打开"的真实样子（不是又拍一张折叠态）
    await _shoot(tester, 'fold', beforeShot: () async {
      final Finder fold = find.textContaining('可能打不开的源（');
      await tester.ensureVisible(fold);
      await tester.pump();
      await tester.tap(fold);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
    });

    expect(find.text('TED Talks Daily'), findsOneWidget);
    expect(find.text('BBC · 6 Minute'), findsOneWidget);
    expect(find.text('VOA Learning English'), findsOneWidget);
  });

  testWidgets('单集弹层：刷新"换一批"有可见反馈（真实渲染）', (tester) async {
    tester.view.physicalSize = const Size(393 * 2, 852 * 2);
    tester.view.devicePixelRatio = 2;

    final _SheetFeedAdapter adapter = _SheetFeedAdapter(_rss(3));
    final Dio dio = Dio()..httpClientAdapter = adapter;
    ListeningCatalog.debugInjectDio(dio);
    addTearDown(() => ListeningCatalog.debugInjectDio(null));

    // v2.38：弹层自己带滚动 + 下拉刷新，所以它盖在 MaterialApp 的 overlay 上 ——
    // 截图边界必须包住整个 MaterialApp，否则拍不到弹层。
    final GlobalKey key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: _theme(false),
          home: _shell(),
        ),
      ),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 16));

    // ⚠️ 不要在这里 ensureVisible：它会把行滚到视口最顶部，正好被 RfPage 的
    // 玻璃页头盖住（tap 会打在页头上）。393x852 下这一行本来就在可视区里。
    final Finder row = find.text('NPR · Life Kit');
    await tester.tap(row);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.pump();
    expect(find.text('第 0 集 标题'), findsOneWidget);

    // 源站还是那 3 集：刷新要如实说"暂时没有新的一集"
    await tester.tap(find.byTooltip('刷新这一源（换一批）'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('这一源暂时没有新的一集'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: '弹层新布局不能溢出');

    await tester.runAsync(() async {
      final RenderRepaintBoundary b =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final ui.Image img = await b.toImage(pixelRatio: 2);
      final ByteData? data =
          await img.toByteData(format: ui.ImageByteFormat.png);
      final File f = File('$_outDir/v238-listening-sheet-light.png');
      f.parent.createSync(recursive: true);
      f.writeAsBytesSync(data!.buffer.asUint8List());
    });
  });
}

/// 假 feed（可换内容）—— 单集弹层的刷新走真实的 Dio 管道，只是不联网。
class _SheetFeedAdapter implements HttpClientAdapter {
  _SheetFeedAdapter(this.body);

  String body;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async =>
      ResponseBody.fromString(
        body,
        200,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>['application/xml; charset=utf-8'],
        },
      );

  @override
  void close({bool force = false}) {}
}

String _rss(int count) {
  final StringBuffer b = StringBuffer(
    '<?xml version="1.0" encoding="UTF-8"?><rss version="2.0"><channel>'
    '<title>Test Feed</title>',
  );
  for (int i = 0; i < count; i++) {
    b.write('<item>'
        '<title>第 $i 集 标题</title>'
        '<link>https://example.com/ep$i</link>'
        '<guid>ep-$i</guid>'
        '<description>简介 $i</description>'
        '<enclosure url="https://cdn.example.com/ep$i.mp3" '
        'type="audio/mpeg" length="1234"/>'
        '</item>');
  }
  b.write('</channel></rss>');
  return b.toString();
}
