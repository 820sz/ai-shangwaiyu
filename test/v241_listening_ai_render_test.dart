/// v2.41 听力 AI 转写真实渲染（浅 + 深）：轻确认 / 转写中 / 成功「AI 转写」。
///
/// 模拟机无 DeepSeek Key 看不到 AI 入口（属预期），这组图用注入的配置/启动器/
/// 缓存走真实播放页面板渲染，给发布说明和验收当视觉证据；不联网、不出声。
/// 出图：
/// - docs/ui-preview/real/v241-listening-ai-confirm-{light,dark}.png
/// - docs/ui-preview/real/v241-listening-ai-progress-{light,dark}.png
/// - docs/ui-preview/real/v241-listening-ai-transcript-{light,dark}.png
library;

import 'dart:async';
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
import 'package:readflow/services/listening/listening_ai_transcript.dart';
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

const ListeningEpisode _episode = ListeningEpisode(
  id: 'ep-v241-ai-render',
  sourceId: 'npr_life_kit',
  title: 'How to sleep better',
  audioUrl: 'https://cdn.example.com/ep1.mp3',
  summary: 'Better sleep in five minutes. NPR explains the science of rest.',
  published: 'Fri, 27 Nov 2026 08:00:01 +0000',
  author: 'NPR',
  link: 'https://example.com/ep1',
);

ListeningTranscript _aiTranscript() {
  final ListeningTranscript base = sampleTranscript(count: 12, prefix: 'AI 句');
  return ListeningTranscript(
    sentences: base.sentences,
    sourceUrl: 'https://cdn.example.com/ep1.mp3',
    fetchedAt: DateTime(2026, 12, 17, 1),
    aiGenerated: true,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    await _font();
    await _icons();
    tmp = await Directory.systemTemp.createTemp('rf_listening_v241_ai_render');
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
    ListeningArtworkService.debugDisableWrites = true;
    ListeningTranscriptService.debugDisableWrites = true;
    ListeningAiTranscriptService.debugDisableWrites = true;
    ListeningStudyCache.debugDisableWrites = true;
  });

  tearDownAll(() {
    ListeningArtworkService.debugDisableWrites = false;
    ListeningTranscriptService.debugDisableWrites = false;
    ListeningAiTranscriptService.debugDisableWrites = false;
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
    required FakeAudioPort port,
    required ListeningTranscriptResult transcript,
    bool? aiConfigured,
    ListeningAiTranscriptStarter? aiStarter,
    ListeningTranscript? aiCached,
    Duration? position,
    Future<void> Function()? afterPump,
  }) async {
    tester.view.physicalSize = const Size(390 * 2, 844 * 2);
    tester.view.devicePixelRatio = 2;
    final GlobalKey key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        key: ValueKey<String>('$name-$dark'),
        debugShowCheckedModeBanner: false,
        theme: _theme(dark),
        home: RepaintBoundary(
          key: key,
          child: ListeningPlayerScreen(
            episode: _episode,
            sourceLabel: 'NPR · Life Kit',
            debugAudio: port,
            debugResolveArtwork: (ListeningEpisode _) async => null,
            debugResolveTranscript:
                (ListeningEpisode _, {bool force = false}) async => transcript,
            debugAiConfigured: aiConfigured,
            debugStartAiTranscript: aiStarter,
            debugAiCached: aiCached,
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
    await tester.ensureVisible(find.text('录音稿'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    if (afterPump != null) await afterPump();
    expect(
      Theme.of(key.currentContext!).brightness,
      dark ? Brightness.dark : Brightness.light,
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

  testWidgets('渲染 v241 · AI 转写轻确认（无文稿+已配 Key，未点击不扣费）浅+深', (tester) async {
    for (final bool dark in <bool>[false, true]) {
      final FakeAudioPort port = FakeAudioPort(
        playing: true,
        duration: const Duration(minutes: 17, seconds: 49),
      );
      int starts = 0;
      await shoot(
        tester,
        dark ? 'v241-listening-ai-confirm-dark' : 'v241-listening-ai-confirm-light',
        dark: dark,
        port: port,
        transcript: const ListeningTranscriptResult.noTranscript(),
        aiConfigured: true,
        aiStarter: (e,
            {required duration,
            required cancel,
            onProgress,
            bool force = false}) {
          starts++;
          return Completer<ListeningAiTranscriptResult>().future;
        },
      );
      expect(starts, 0, reason: '没点之前不能发起请求（不静默扣费）');
      expect(find.byKey(kTranscriptAiStartKey), findsOneWidget);
      expect(find.text('用 AI 转写这集'), findsOneWidget);
      expect(find.textContaining('按用量计费，约 ¥0.12–0.23'), findsOneWidget);
      expect(find.text('这一集的来源没有公开文稿'), findsOneWidget);
      expect(find.text('AI 转写'), findsNothing);
      await port.close();
    }
  });

  testWidgets('渲染 v241 · AI 转写中（进度 + 取消）浅+深', (tester) async {
    for (final bool dark in <bool>[false, true]) {
      final FakeAudioPort port = FakeAudioPort(
        playing: true,
        duration: const Duration(minutes: 17, seconds: 49),
      );
      final Completer<ListeningAiTranscriptResult> gate =
          Completer<ListeningAiTranscriptResult>();
      await shoot(
        tester,
        dark ? 'v241-listening-ai-progress-dark' : 'v241-listening-ai-progress-light',
        dark: dark,
        port: port,
        transcript: const ListeningTranscriptResult.noTranscript(),
        aiConfigured: true,
        aiStarter: (e,
            {required duration,
            required cancel,
            onProgress,
            bool force = false}) {
          onProgress?.call(const ListeningAiTranscriptProgress(
            stage: ListeningAiTranscriptStage.transcribing,
            done: 2,
            total: 10,
          ));
          return gate.future;
        },
        afterPump: () async {
          await tester.tap(find.byKey(kTranscriptAiStartKey));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 120));
        },
      );
      expect(find.byKey(kTranscriptAiProgressKey), findsOneWidget);
      expect(find.textContaining('正在 AI 转写… 2 / 10 段'), findsOneWidget);
      expect(find.byKey(kTranscriptAiCancelKey), findsOneWidget);
      expect(find.text('取消'), findsOneWidget);
      gate.complete(const ListeningAiTranscriptResult.failed(
          ListeningAiTranscriptFailure.cancelled, '已取消'));
      await tester.pump();
      await port.close();
    }
  });

  testWidgets('渲染 v241 · AI 转写成功（来源明确标「AI 转写」+ 高亮）浅+深', (tester) async {
    final ListeningTranscript tr = _aiTranscript();
    const Duration total = Duration(minutes: 4);
    for (final bool dark in <bool>[false, true]) {
      final FakeAudioPort port = FakeAudioPort(playing: true, duration: total);
      await shoot(
        tester,
        dark
            ? 'v241-listening-ai-transcript-dark'
            : 'v241-listening-ai-transcript-light',
        dark: dark,
        port: port,
        transcript: const ListeningTranscriptResult.noTranscript(),
        aiConfigured: true,
        aiCached: tr,
        position: transcriptPositionIn(tr, 4, total),
      );
      expect(find.text('AI 转写'), findsOneWidget);
      expect(find.text('来源公开文稿'), findsNothing);
      expect(find.textContaining('来自本集音频'), findsWidgets);
      expect(find.textContaining('非 AI 生成'), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(kTranscriptActiveKey),
          matching: find.text(tr.sentences[4].text),
        ),
        findsOneWidget,
      );
      await port.close();
    }
  });
}
