/// v2.34 听写：选句（纯函数）+ 页面真实渲染 + 写→核对交互。
/// 不联网：文字用注入的 referenceLines（生产里才去抓节目页）。
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/input/listening/listening_dictation_screen.dart';
import 'package:readflow/services/listening/listening_catalog.dart';
import 'package:readflow/services/listening/listening_dictation.dart';

const String _ff = 'PreviewCJK';
const String _outDir = r'D:\readflow\docs\ui-preview\real';

const ListeningEpisode _ep = ListeningEpisode(
  id: 'ep-dict',
  sourceId: 'npr_life_kit',
  title: 'How to sleep better',
  audioUrl: 'https://cdn.example.com/ep.mp3',
  link: 'https://example.com/ep',
);

const List<String> _lines = <String>[
  'No screens after ten in the evening, and keep the room cool.',
  'The same bedtime every night matters more than total hours.',
];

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('听写选句（纯函数）', () {
    test('过长/过短/含网址/重复的句子都会被剔除，最多 4 句', () {
      const String text = '''
Hi there. Short one.
No screens after ten in the evening, and keep the room cool for better sleep.
No screens after ten in the evening, and keep the room cool for better sleep.
Visit https://example.com for the full show notes and transcript please.
The same bedtime every night matters more than total hours of sleep in bed.
This single sentence is intentionally made extremely and unnecessarily long so that it exceeds the maximum word limit of a dictation item and must be skipped by the picker logic entirely.
''';
      final List<String> s = ListeningDictation.pickSentences(text);
      // 有效句只有两句：10 词那句（重复一次也只留一份）+ 14 词那句；
      // 短句/网址行/超长句都该被剔掉
      expect(s.length, 2);
      expect(s.first, contains('No screens after ten'));
      expect(s.join(' '), isNot(contains('http')));
      expect(s.every((String x) => x.endsWith('.')), isTrue);
    });

    test('空文本 → 空列表', () {
      expect(ListeningDictation.pickSentences(''), isEmpty);
      expect(ListeningDictation.pickSentences('   '), isEmpty);
    });
  });

  testWidgets('听写页：写一句 → 对一下 → 出漏词/准确率；并渲染一张', (tester) async {
    await _font();
    await _icons();
    tester.view.physicalSize = const Size(393 * 2, 852 * 2);
    tester.view.devicePixelRatio = 2;
    final GlobalKey key = GlobalKey();

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme.copyWith(
          textTheme: AppTheme.lightTheme.textTheme.apply(fontFamily: _ff),
          primaryTextTheme:
              AppTheme.lightTheme.primaryTextTheme.apply(fontFamily: _ff),
        ),
        home: RepaintBoundary(
          key: key,
          child: const ListeningDictationScreen(
            episode: _ep,
            sourceLabel: 'NPR · Life Kit',
            referenceLines: _lines,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 16));

    // 诚实口径必须在页面上
    expect(find.textContaining('不是逐字稿'), findsOneWidget);
    expect(find.textContaining('不做音素级发音评分'), findsOneWidget);
    expect(find.text('再听一遍'), findsWidgets);
    expect(find.text('对一下'), findsWidgets);

    // 故意漏掉两个词再核对
    await tester.enterText(
      find.byType(TextField).first,
      'No screens after ten in the evening keep the room cool',
    );
    await tester.tap(find.text('对一下').first);
    await tester.pump();

    expect(find.textContaining('漏了'), findsWidgets, reason: '漏词要报出来');
    expect(find.textContaining('词准确率'), findsWidgets);
    expect(find.textContaining('原文：'), findsWidgets);
    expect(tester.takeException(), isNull);

    final RenderRepaintBoundary b =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final ui.Image img = await b.toImage(pixelRatio: 2);
      final ByteData? data =
          await img.toByteData(format: ui.ImageByteFormat.png);
      final File f = File('$_outDir/v234-listening-dictation-light.png');
      f.parent.createSync(recursive: true);
      f.writeAsBytesSync(data!.buffer.asUint8List());
    });
  });
}
