/// v2.40 听力真实渲染：同步录音稿 / 原文大图 / 无文稿如实态（浅 + 深各一张）。
///
/// 不联网：大图用测试里现画的真实 320×320 PNG 写成临时文件（走生产的
/// `Image.file`），文稿用注入的示例录音稿（走真实高亮/自动跟随），播放器是
/// 假件（可手动推进位置）。出图：
/// - docs/ui-preview/real/v240-listening-transcript-{light,dark}.png
/// - docs/ui-preview/real/v240-listening-artwork-{light,dark}.png
/// - docs/ui-preview/real/v240-listening-no-transcript-{light,dark}.png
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
import 'package:readflow/screens/input/listening/listening_transcript_panel.dart';
import 'package:readflow/services/listening/listening_artwork.dart';
import 'package:readflow/services/listening/listening_catalog.dart';
import 'package:readflow/services/listening/listening_store.dart';
import 'package:readflow/services/listening/listening_transcript.dart';

import 'listening_player_fakes.dart';
import 'listening_transcript_fixture.dart';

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
      id: 'ep-v240-render',
      sourceId: 'npr_life_kit',
      title: 'How to sleep better',
      audioUrl: 'https://cdn.example.com/ep1.mp3',
      summary: 'Better sleep in five minutes. NPR explains the science of rest, '
          'and why a short nap can leave you groggier than no nap at all.',
      published: 'Fri, 27 Nov 2026 08:00:01 +0000',
      author: 'NPR',
      link: 'https://example.com/ep1',
    );

/// 画一张像播客封面的真实 PNG（渐变 + 半透明圆 + 标题）；写临时文件给
/// 生产的 `Image.file` 解，而不是靠网络。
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
  final ByteData? data =
      await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  late File coverFile;

  setUpAll(() async {
    await _font();
    await _icons();
    tmp = await Directory.systemTemp.createTemp('rf_listening_v240_render');
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
    ListeningArtworkService.debugDisableWrites = true;
    ListeningTranscriptService.debugDisableWrites = true;
    ListeningStudyCache.debugDisableWrites = true;
    final Uint8List bytes = await _coverPngBytes();
    coverFile = File('${tmp.path}${Platform.pathSeparator}cover.png')
      ..writeAsBytesSync(bytes);
  });

  tearDownAll(() {
    ListeningArtworkService.debugDisableWrites = false;
    ListeningTranscriptService.debugDisableWrites = false;
    ListeningStudyCache.debugDisableWrites = false;
    try {
      Hive.close();
    } catch (_) {}
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 60));
  }

  Future<void> shoot(
    WidgetTester tester,
    String name, {
    required bool dark,
    required ListeningTranscriptResult transcript,
    required FakeAudioPort port,
    Duration? position,
    String? scrollToText,
  }) async {
    tester.view.physicalSize = const Size(390 * 2, 844 * 2);
    tester.view.devicePixelRatio = 2;

    // 先在真实异步里把本地封面解码进 ImageCache：widget 测试的假时钟不会推进
    // FileImage 的真实读盘 IO，且必须在 Image.file 挂上去**之前** precache ——
    // 否则 Image.file 在假时钟里发起的读盘 Future 会让 runAsync 里的 precache 挂住。
    await tester.pumpWidget(const MaterialApp(home: SizedBox.expand()));
    await tester.runAsync(() async {
      final BuildContext ctx = tester.element(find.byType(SizedBox).first);
      await precacheImage(
        FileImage(coverFile),
        ctx,
        onError: (Object e, StackTrace? st) {},
      );
    });

    final GlobalKey key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        key: ValueKey<String>('$name-$dark'),
        debugShowCheckedModeBanner: false,
        theme: _theme(dark),
        home: RepaintBoundary(
          key: key,
          child: ListeningPlayerScreen(
            episode: _episode(),
            sourceLabel: 'NPR · Life Kit',
            debugAudio: port,
            debugResolveArtwork: (ListeningEpisode _) async => ListeningArtwork(
              filePath: coverFile.path,
              url: 'https://img.example.com/page-cover.jpg',
              source: 'page',
            ),
            debugResolveTranscript:
                (ListeningEpisode _, {bool force = false}) async => transcript,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    if (position != null) {
      port.emitPosition(position);
      await settle(tester);
    }
    if (scrollToText != null) {
      await tester.ensureVisible(find.text(scrollToText));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
    }

    expect(
      Theme.of(key.currentContext!).brightness,
      dark ? Brightness.dark : Brightness.light,
      reason: '主题没生效会让浅/深两张图一模一样',
    );
    expect(tester.takeException(), isNull, reason: '布局不能溢出');

    final RenderRepaintBoundary b =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final ui.Image img = await b.toImage(pixelRatio: 2);
      final ByteData? data =
          await img.toByteData(format: ui.ImageByteFormat.png);
      final File f = File('$_outDir/$name.png');
      f.parent.createSync(recursive: true);
      f.writeAsBytesSync(data!.buffer.asUint8List());
    });
  }

  testWidgets('渲染 v240 · 录音稿同步高亮（浅 + 深）', (tester) async {
    final ListeningTranscript tr = sampleTranscript(count: 14);
    const Duration total = Duration(minutes: 4);
    for (final bool dark in <bool>[false, true]) {
      final FakeAudioPort port = FakeAudioPort(playing: true, duration: total);
      final String name = dark
          ? 'v240-listening-transcript-dark'
          : 'v240-listening-transcript-light';
      await shoot(
        tester,
        name,
        dark: dark,
        port: port,
        transcript: ListeningTranscriptResult.ok(tr),
        position: transcriptPositionIn(tr, 5, total),
        scrollToText: '录音稿',
      );
      // 当前句高亮 + 自动跟随滚到可见 + 不编造声明
      expect(find.byKey(kTranscriptActiveKey), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(kTranscriptActiveKey),
          matching: find.text(tr.sentences[5].text),
        ),
        findsOneWidget,
        reason: '高亮句应是位置所在句',
      );
      expect(find.text('来源公开文稿'), findsOneWidget);
      expect(find.textContaining('非 AI 生成'), findsWidgets);
      expect(find.textContaining('跟随播放'), findsWidgets);
    }
  });

  testWidgets('渲染 v240 · 原文大图 + 页头拆分/日期（浅 + 深）', (tester) async {
    for (final bool dark in <bool>[false, true]) {
      final FakeAudioPort port = FakeAudioPort(playing: true);
      final String name = dark
          ? 'v240-listening-artwork-dark'
          : 'v240-listening-artwork-light';
      await shoot(
        tester,
        name,
        dark: dark,
        port: port,
        transcript: ListeningTranscriptResult.ok(sampleTranscript(count: 8)),
      );
      final Image img = tester.widget(find.byKey(kListeningCoverImageKey));
      expect(img.image, isA<FileImage>(),
          reason: '大图走本地 Image.file（下载缓存）');
      expect(find.byIcon(Icons.headphones_rounded), findsNothing,
          reason: '有图时不能再露耳机占位');
      expect(find.text('Life Kit'), findsOneWidget);
      expect(find.text('听力 · NPR'), findsOneWidget);
      expect(find.text('NPR · Life Kit'), findsNothing);
      expect(find.textContaining('+0000'), findsNothing,
          reason: '日期不能再是 RFC822 原始串');
    }
  });

  testWidgets('渲染 v240 · 无文稿如实态（浅 + 深）', (tester) async {
    for (final bool dark in <bool>[false, true]) {
      final FakeAudioPort port = FakeAudioPort(playing: true);
      final String name = dark
          ? 'v240-listening-no-transcript-dark'
          : 'v240-listening-no-transcript-light';
      await shoot(
        tester,
        name,
        dark: dark,
        port: port,
        transcript: const ListeningTranscriptResult.noTranscript(),
        scrollToText: '录音稿',
      );
      expect(find.byKey(kTranscriptEmptyKey), findsOneWidget);
      expect(find.text('这一集的来源没有公开文稿'), findsOneWidget);
      expect(find.byKey(kTranscriptActiveKey), findsNothing,
          reason: '无文稿不能显示任何"假逐字稿"');
    }
  });
}
