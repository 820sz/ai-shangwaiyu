/// v2.38 播放页真实渲染自检：**中文导读 → 英文折叠 → 看学习全文（流式）**。
///
/// 用户这轮要求「简介先中文再英文、原文全文流式」。布局改动不能只看代码
/// （DESIGN-PITFALLS T5）：这里真的渲染浅/深两张图，并且 `read_image` 亲眼看。
///
/// 不联网、不出声：播放器与 AI 文本都是注入的假件。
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
import 'package:readflow/services/listening/listening_ai_text.dart';
import 'package:readflow/services/listening/listening_catalog.dart';
import 'package:readflow/services/listening/listening_store.dart';
import 'package:readflow/services/listening/listening_transcript.dart';

import 'listening_player_fakes.dart';

const String _ff = 'PreviewCJK';
const String _outDir = r'D:\readflow\docs\ui-preview\real';

const String _englishSummary =
    'Better sleep in five minutes. NPR explains the science of rest, and why a '
    'short nap can leave you groggier than no nap at all.';

const String _cnSummary =
    '这一集谈的是睡眠：为什么"补觉"不如固定作息，小睡多久才不会越睡越困。'
    'NPR 的 Life Kit 请睡眠专家拆解常见误区，最后给出今晚就能用上的三条做法。';

const String _fullText =
    'Sleep is one of those things everyone thinks they already know how to do.\n\n'
    'But the science of rest is more surprising than it looks: a short nap can '
    'leave you groggier than no nap at all, and catching up on the weekend does '
    'not undo a week of late nights.\n\n'
    'In this episode, sleep experts walk through the habits that actually move '
    'the needle: a fixed wake-up time, daylight in the morning, and a '
    'wind-down ritual that starts before you feel tired.';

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
      id: 'ep-preview-1',
      sourceId: 'npr_life_kit',
      title: 'How to sleep better',
      audioUrl: 'https://cdn.example.com/ep1.mp3',
      summary: _englishSummary,
      published: 'Wed, 10 Dec 2026',
      author: 'NPR',
      link: 'https://example.com/ep1',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    await _font();
    await _icons();
    tmp = await Directory.systemTemp.createTemp('rf_listening_player_preview');
    Hive.init(tmp.path);
    final Box<dynamic> box = await Hive.openBox(AppConstants.hiveBoxSettings);
    // 让页面认为"AI 可用"；真正的往返被 debugStream 拦住
    await box.put(AppConstants.keyDeepseekApiKey, 'sk-test');
    ListeningStudyCache.debugDisableWrites = true;
    ListeningAiText.debugStream = (String system, String user) {
      if (system.contains('导读助手')) {
        return Stream<String>.fromIterable(<String>[_cnSummary]);
      }
      return Stream<String>.fromIterable(<String>[_fullText]);
    };
  });

  // 假时钟坑（AGENTS.md）：这里**不能** await Hive.close() —— 播放页 dispose 会
  // fire-and-forget 落一次进度，等它会把 tearDownAll 挂死（历史挂死点）。
  tearDownAll(() {
    ListeningAiText.debugStream = null;
    ListeningStudyCache.debugDisableWrites = false;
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
    bool dark = false,
    Future<void> Function()? beforeShot,
  }) async {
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
            // v2.39/v2.40:这张预览只验证"无封面 → 耳机占位"与旧笔记布局;
            // v239/v240 渲染另有专门测试,这里注入 null 保证不联网。
            debugResolveArtwork: (_) async => null,
            debugResolveTranscript:
                (ListeningEpisode _, {bool force = false}) async =>
                    const ListeningTranscriptResult.noTranscript(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    if (beforeShot != null) await beforeShot();
    await tester.pumpAndSettle(const Duration(milliseconds: 16));
    expect(tester.takeException(), isNull, reason: '布局不能溢出');
    final RenderRepaintBoundary b =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final ui.Image img = await b.toImage(pixelRatio: 2);
      final ByteData? data =
          await img.toByteData(format: ui.ImageByteFormat.png);
      final File f = File('$_outDir/v238-listening-player-$name.png');
      f.parent.createSync(recursive: true);
      f.writeAsBytesSync(data!.buffer.asUint8List());
    });
  }

  /// 滚到「这一集讲什么」区块并把学习全文点出来
  Future<void> showNotes(WidgetTester tester,
      {bool withFullText = true}) async {
    final Finder cn = find.text('中文导读');
    await tester.ensureVisible(cn);
    await tester.pump();
    if (!withFullText) return;
    final Finder start = find.text('生成学习全文');
    await tester.ensureVisible(start);
    await tester.pump();
    await tester.tap(start);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
  }

  testWidgets('播放页：控制区 + AI 朗读入口（浅色）', (tester) async {
    tester.view.physicalSize = const Size(393 * 2, 852 * 2);
    tester.view.devicePixelRatio = 2;

    await shoot(tester, 'top-light');
    // 在播就是暂停图标（本轮修的转圈 bug）
    expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('让 AI 朗读'), findsOneWidget);
    expect(find.textContaining('已缓冲'), findsOneWidget);
  });

  testWidgets('播放页：中文导读在前、英文折叠、学习全文（浅 + 深）', (tester) async {
    tester.view.physicalSize = const Size(393 * 2, 1120 * 2);
    tester.view.devicePixelRatio = 2;

    await shoot(tester, 'notes-light', beforeShot: () => showNotes(tester));
    expect(find.text('中文导读'), findsOneWidget);
    expect(find.textContaining('这一集谈的是睡眠'), findsOneWidget);
    expect(find.text('英文原文简介'), findsOneWidget);
    expect(find.text(_englishSummary), findsNothing,
        reason: '英文原文默认折叠（先中文再英文）');
    expect(find.textContaining('Sleep is one of those things'), findsWidgets,
        reason: '学习全文流式生成后要能读');
    expect(find.textContaining('不是逐字稿'), findsWidgets);

    // 先中文后英文：纵向顺序
    final double cnY = tester.getTopLeft(find.text('中文导读')).dy;
    final double enY = tester.getTopLeft(find.text('英文原文简介')).dy;
    expect(cnY, lessThan(enY));

    await shoot(tester, 'notes-dark',
        dark: true,
        beforeShot: () async {
          await showNotes(tester);
          // 深色那张把英文简介也展开，验证两段同屏不挤
          final Finder en = find.text('英文原文简介');
          await tester.ensureVisible(en);
          await tester.pump();
          await tester.tap(en);
          await tester.pump();
        });
    expect(find.text(_englishSummary), findsOneWidget);
  });
}
