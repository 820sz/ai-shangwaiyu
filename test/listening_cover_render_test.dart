/// v2.39 听力封面真实渲染:播放页拿到封面后原地换图(浅 + 深各一张)。
///
/// 用户要求「有封面的听力材料也要让 AI 爬取」。这里不联网:
/// - 封面解析注入假解析器 → 返回一个封面地址(走生产 `_cover` 的换图分支);
/// - 图片用测试里现画的一张真实 320×320 PNG(`MemoryImage`)并 precache,
///   所以截图里是真的只见封面、不见耳机占位(不是又拍一张 fallback)。
/// 出图:`docs/ui-preview/real/v239-listening-cover-{light,dark}.png`。
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/input/listening/listening_player_screen.dart';
import 'package:readflow/services/listening/listening_artwork.dart';
import 'package:readflow/services/listening/listening_catalog.dart';
import 'package:readflow/services/listening/listening_transcript.dart';

import 'listening_player_fakes.dart';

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

ListeningEpisode _episode() => const ListeningEpisode(
      id: 'ep-v239-cover-render',
      sourceId: 'npr_life_kit',
      title: 'How to sleep better',
      audioUrl: 'https://cdn.example.com/ep1.mp3',
      summary: 'Better sleep in five minutes. NPR explains the science of rest, '
          'and why a short nap can leave you groggier than no nap at all.',
      published: 'Wed, 10 Dec 2026',
      author: 'NPR',
      link: 'https://example.com/ep1',
    );

/// 画一张像播客封面的真实 PNG(渐变 + 半透明圆 + 两行标题 + 小标)。
Future<Uint8List> _coverPngBytes() async {
  final ui.PictureRecorder recorder = ui.PictureRecorder();
  final Canvas canvas = Canvas(recorder);
  const Size size = Size(320, 320);
  canvas.drawRect(
    Offset.zero & size,
    Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        const Offset(320, 320),
        <Color>[
          const Color(0xFF14213D),
          const Color(0xFF5B3A7A),
          const Color(0xFFE07A5F),
        ],
        <double>[0.0, 0.58, 1.0],
      ),
  );
  // 半透明装饰圆:右下暖色光斑 + 左上冷色光斑
  canvas.drawCircle(
    const Offset(256, 76),
    58,
    Paint()..color = const Color(0x33FFFFFF),
  );
  canvas.drawCircle(
    const Offset(64, 276),
    86,
    Paint()..color = const Color(0x1FFFFFFF),
  );
  canvas.drawCircle(
    const Offset(282, 250),
    44,
    Paint()..color = const Color(0x26FFD7A8),
  );
  canvas.drawRect(
    const Rect.fromLTWH(26, 26, 44, 4),
    Paint()..color = const Color(0xCCFFFFFF),
  );

  void text(
    String value,
    Offset at,
    double fontSize,
    FontWeight weight, {
    Color color = const Color(0xFFFFFFFF),
    double letterSpacing = 0,
    double height = 1.05,
  }) {
    final ui.ParagraphBuilder pb = ui.ParagraphBuilder(
      ui.ParagraphStyle(
        textAlign: TextAlign.left,
        fontFamily: _ff,
        fontSize: fontSize,
        fontWeight: weight,
        height: height,
      ),
    )
      ..pushStyle(ui.TextStyle(color: color, letterSpacing: letterSpacing))
      ..addText(value);
    final ui.Paragraph p = pb.build()
      ..layout(const ui.ParagraphConstraints(width: 280));
    canvas.drawParagraph(p, at);
  }

  text('LIFE KIT · EP 12', const Offset(26, 40), 12, FontWeight.w600,
      color: const Color(0xCCFFFFFF), letterSpacing: 2.2);
  text('SLEEP', const Offset(24, 150), 58, FontWeight.w800, height: 0.98);
  text('BETTER', const Offset(24, 208), 58, FontWeight.w800, height: 0.98);
  text('NPR', const Offset(26, 280), 15, FontWeight.w700,
      color: const Color(0xE6FFFFFF), letterSpacing: 1.5);

  final ui.Image image = await recorder.endRecording().toImage(320, 320);
  final ByteData? data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

Uint8List? _coverBytes;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    await _font();
    await _icons();
    tmp = await Directory.systemTemp.createTemp('rf_listening_cover_render');
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
  });

  // 假时钟坑(AGENTS.md):tearDownAll 不 await Hive.close()
  tearDownAll(() {
    try {
      Hive.close();
    } catch (_) {}
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<void> shoot(
    WidgetTester tester,
    String name, {
    required bool dark,
  }) async {
    final Uint8List bytes =
        _coverBytes ??= (await tester.runAsync(_coverPngBytes))!;
    final MemoryImage cover = MemoryImage(bytes);
    final GlobalKey key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        key: ValueKey<String>(name),
        debugShowCheckedModeBanner: false,
        theme: _theme(dark),
        home: RepaintBoundary(
          key: key,
          child: ListeningPlayerScreen(
            episode: _episode(),
            sourceLabel: 'NPR · Life Kit',
            debugAudio: FakeAudioPort(playing: true),
            debugResolveArtwork: (ListeningEpisode _) async =>
                const ListeningArtwork(
              url: 'https://img.example.com/v239-cover.jpg',
              source: 'page',
            ),
            // 测试环境没有网络:用本地现画的真实封面图走同一封面色块
            debugCoverImage: (_) => cover,
            debugResolveTranscript:
                (ListeningEpisode _, {bool force = false}) async =>
                    const ListeningTranscriptResult.noTranscript(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(
      Theme.of(key.currentContext!).brightness,
      dark ? Brightness.dark : Brightness.light,
      reason: '主题没生效会让浅/深两张图一模一样',
    );

    // 真实图片要解码进内存,截图里才是真封面(不是空块)
    await tester.runAsync(() async {
      final BuildContext context = tester.element(
        find.byType(ListeningPlayerScreen),
      );
      await precacheImage(
        cover,
        context,
        onError: (Object e, StackTrace? st) {},
      );
    });
    await tester.pump();
    await tester.pump();

    expect(find.byKey(kListeningCoverImageKey), findsOneWidget,
        reason: '封面解析完成后封面位要换成真图');
    expect(find.byIcon(Icons.headphones_rounded), findsNothing,
        reason: '有封面时不该还露出耳机占位');
    expect(tester.takeException(), isNull, reason: '布局不能溢出');

    final RenderRepaintBoundary b =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final ui.Image img = await b.toImage(pixelRatio: 2);
      final ByteData? data =
          await img.toByteData(format: ui.ImageByteFormat.png);
      final File f = File('$_outDir/v239-listening-cover-$name.png');
      f.parent.createSync(recursive: true);
      f.writeAsBytesSync(data!.buffer.asUint8List());
    });
  }

  testWidgets('播放页:抓到封面后原地换图(浅色)', (tester) async {
    tester.view.physicalSize = const Size(393 * 2, 852 * 2);
    tester.view.devicePixelRatio = 2;
    await shoot(tester, 'light', dark: false);
  });

  testWidgets('播放页:抓到封面后原地换图(深色)', (tester) async {
    tester.view.physicalSize = const Size(393 * 2, 852 * 2);
    tester.view.devicePixelRatio = 2;
    await shoot(tester, 'dark', dark: true);
  });
}
