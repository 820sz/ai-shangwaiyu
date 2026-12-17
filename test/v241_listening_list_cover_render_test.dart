/// v2.41 听力列表/收藏缩略图真实渲染（浅 + 深）：有图（本地大图缓存文件）与
/// 无图（耳机占位）同屏对照。
///
/// 不联网：feed 走假 Dio adapter；缩略图走 `ListeningArtworkService.cached`
/// 的本地文件（与播放页 200 大图同一份缓存），本地真实 PNG 由 PictureRecorder
/// 现画并 precache，截图里是真图不是空块。出图：
/// - docs/ui-preview/real/v241-listening-list-cover-{light,dark}.png
/// - docs/ui-preview/real/v241-listening-saved-cover-{light,dark}.png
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
import 'package:readflow/screens/input/listening/listening_episode_row.dart';
import 'package:readflow/screens/input/listening/listening_home_body.dart';
import 'package:readflow/services/listening/listening_artwork.dart';
import 'package:readflow/services/listening/listening_catalog.dart';
import 'package:readflow/services/listening/listening_reachability.dart';
import 'package:readflow/services/listening/listening_store.dart';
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
          ..addFont(
              Future<ByteData>.value(ByteData.sublistView(f.readAsBytesSync()))))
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

Widget _shell() => RfPage(
      back: false,
      eyebrow: '12 月 17 日 · 星期四',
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

/// 画一张方形真实封面（渐变 + 两枚圆点 + 一条标题条）；46px 缩略图里像真封面。
Future<Uint8List> _coverPngBytes() async {
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  final Canvas canvas = Canvas(recorder);
  const Size size = Size(160, 160);
  canvas.drawRect(
    Offset.zero & size,
    Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        const Offset(160, 160),
        <Color>[const Color(0xFF1B2A52), const Color(0xFF7B4B94), const Color(0xFFE07A5F)],
        <double>[0.0, 0.58, 1.0],
      ),
  );
  canvas.drawCircle(const Offset(126, 38), 30, Paint()..color = const Color(0x33FFFFFF));
  canvas.drawCircle(const Offset(34, 132), 42, Paint()..color = const Color(0x1FFFFFFF));
  canvas.drawRect(
    const Rect.fromLTWH(20, 74, 96, 14),
    Paint()..color = const Color(0xE6FFFFFF),
  );
  canvas.drawRect(
    const Rect.fromLTWH(20, 96, 64, 10),
    Paint()..color = const Color(0xB3FFFFFF),
  );
  final ui.Image image = await recorder.endRecording().toImage(160, 160);
  final ByteData? data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

ListeningEpisode _saved(int i, {bool withImage = true}) => ListeningEpisode(
      id: 'saved-$i',
      sourceId: 'npr_life_kit',
      title: '收藏的第 $i 集：怎么睡得更好',
      audioUrl: 'https://cdn.example.com/saved-$i.mp3',
      link: 'https://example.com/saved-$i',
      imageUrl: withImage
          ? 'https://npr.brightspotcdn.com/dims3/default/strip/false/crop/'
              '3000x3000+0+0/resize/3000/quality/66/format/jpg/'
              '?url=https%3A%2F%2Fnpr-production-npr.s3.us-east-1.amazonaws.com'
              '%2Fsaved%2F$i.jpg'
          : null,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  late File coverFile;

  setUpAll(() async {
    await _font();
    await _icons();
    tmp = await Directory.systemTemp.createTemp('rf_v241_list_render');
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
    ListeningReachability.debugProbe = (String feedUrl) async => feedUrl.contains('npr');
    ListeningReachability.debugDisableWrites = true;
    ListeningArtworkService.debugDisableWrites = true;

    final Uint8List bytes = await _coverPngBytes();
    coverFile = File('${tmp.path}${Platform.pathSeparator}v241_cover.png')
      ..writeAsBytesSync(bytes);
    final int nowMs = DateTime.now().millisecondsSinceEpoch;

    // 收藏 3 集：前 2 集有本地大图缓存（与播放页同源），第 3 集无图 → 占位。
    await Hive.box(AppConstants.hiveBoxSettings).put(
      ListeningStore.keySaved,
      <Map<String, Object?>>[
        _saved(1).toMap(),
        _saved(2).toMap(),
        _saved(3, withImage: false).toMap(),
      ],
    );
    // 源弹层（假 feed：guid = ep-0/ep-1/ep-2）前 2 集有缓存图，第 3 集无图。
    await Hive.box(AppConstants.hiveBoxSettings).put(
      kListeningArtworkCacheKey,
      <String, Object?>{
        for (final String id in <String>['ep-0', 'ep-1', 'saved-1', 'saved-2'])
          ListeningArtworkService.cacheKeyOf(id): <String, Object?>{
            'at': nowMs,
            'url': 'https://img.example.com/$id.jpg',
            'file': coverFile.path,
            'source': 'page',
          },
      },
    );
    // 「继续听」卡：saved-1 有进度 + 有缓存图 → 带缩略图。
    await Hive.box(AppConstants.hiveBoxSettings).put(
      ListeningStore.keyProgress,
      <String, Object?>{
        'saved-1': <String, Object?>{
          'title': '收藏的第 1 集：怎么睡得更好',
          'sourceId': 'npr_life_kit',
          'audioUrl': 'https://cdn.example.com/saved-1.mp3',
          'positionSec': 125,
          'finished': false,
          'updatedAt': DateTime.now().toIso8601String(),
        },
      },
    );
  });

  tearDownAll(() {
    ListeningReachability.debugProbe = null;
    ListeningReachability.debugDisableWrites = false;
    ListeningArtworkService.debugDisableWrites = false;
    try {
      Hive.close();
    } catch (_) {}
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  /// 必须在挂载任何 `Image.file`（继续听/收藏行）**之前** precache：
  /// 否则 Image.file 在假时钟里发起的读盘 Future 会让 runAsync 的 precache 挂住。
  Future<void> precacheBeforePump(WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: SizedBox.expand()));
    await tester.runAsync(() async {
      final BuildContext ctx = tester.element(find.byType(SizedBox).first);
      await precacheImage(
        FileImage(coverFile),
        ctx,
        onError: (Object e, StackTrace? st) {},
      );
    });
  }

  Future<void> capture(WidgetTester tester, GlobalKey key, String name) async {
    expect(tester.takeException(), isNull, reason: '布局不能溢出');
    await tester.runAsync(() async {
      final RenderRepaintBoundary b =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final ui.Image img = await b.toImage(pixelRatio: 2);
      final ByteData? data =
          await img.toByteData(format: ui.ImageByteFormat.png);
      final File f = File('$_outDir/$name.png');
      f.parent.createSync(recursive: true);
      f.writeAsBytesSync(data!.buffer.asUint8List());
    });
  }

  testWidgets('源弹层单集列表：有封面缩略图 + 无图占位（浅 + 深）', (tester) async {
    tester.view.physicalSize = const Size(393 * 2, 852 * 2);
    tester.view.devicePixelRatio = 2;
    for (final bool dark in <bool>[false, true]) {
      final _SheetFeedAdapter adapter = _SheetFeedAdapter(_rss(3));
      final Dio dio = Dio()..httpClientAdapter = adapter;
      ListeningCatalog.debugInjectDio(dio);
      await precacheBeforePump(tester);
      final GlobalKey key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            key: ValueKey<String>('list-$dark'),
            debugShowCheckedModeBanner: false,
            theme: _theme(dark),
            home: _shell(),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 16));
      await tester.tap(find.text('NPR · Life Kit'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      await tester.pump();

      expect(find.text('第 0 集 标题'), findsOneWidget);
      expect(find.byKey(listeningThumbImageKey('ep-0')), findsOneWidget,
          reason: 'ep-0 走本地大图缓存 → Image.file 缩略图');
      expect(find.byKey(listeningThumbImageKey('ep-1')), findsOneWidget);
      expect(find.byKey(listeningThumbImageKey('ep-2')), findsNothing,
          reason: 'ep-2 无图 → 不画假封面');
      expect(find.byIcon(Icons.headphones_rounded), findsWidgets,
          reason: '无图/占位保持耳机图标');
      expect(
        Theme.of(tester.element(find.byType(Scaffold).first)).brightness,
        dark ? Brightness.dark : Brightness.light,
      );
      await capture(
        tester,
        key,
        dark ? 'v241-listening-list-cover-dark' : 'v241-listening-list-cover-light',
      );
      ListeningCatalog.debugInjectDio(null);
    }
  });

  testWidgets('收藏的集弹层：有图缩略图 + 无图占位；首页继续听带小图（浅 + 深）', (tester) async {
    tester.view.physicalSize = const Size(393 * 2, 852 * 2);
    tester.view.devicePixelRatio = 2;
    for (final bool dark in <bool>[false, true]) {
      await precacheBeforePump(tester);
      final GlobalKey key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            key: ValueKey<String>('saved-$dark'),
            debugShowCheckedModeBanner: false,
            theme: _theme(dark),
            home: _shell(),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 16));
      expect(find.text('继续听'), findsOneWidget);
      final Finder savedRow = find.text('收藏的集');
      await tester.scrollUntilVisible(savedRow, 180,
          scrollable: find.byType(Scrollable).first);
      await tester.pump();
      await tester.tap(savedRow);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('收藏的第 1 集'), findsWidgets);
      expect(find.byKey(listeningThumbImageKey('saved-1')), findsWidgets,
          reason: 'saved-1 有本地图（继续听卡 + 收藏行）');
      expect(find.byKey(listeningThumbImageKey('saved-2')), findsOneWidget);
      expect(find.byKey(listeningThumbImageKey('saved-3')), findsNothing,
          reason: 'saved-3 无图 → 占位');
      expect(find.byIcon(Icons.headphones_rounded), findsWidgets);
      await capture(
        tester,
        key,
        dark ? 'v241-listening-saved-cover-dark' : 'v241-listening-saved-cover-light',
      );
    }
  });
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
