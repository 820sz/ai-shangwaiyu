/// v2.33 跟读：句子切分（纯函数）+ 页面真实渲染。
/// 不联网不录音：录音/识别只在用户点按钮时才发生。
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/input/listening/listening_shadowing_screen.dart';
import 'package:readflow/services/listening/listening_shadowing.dart';

const String _ff = 'PreviewCJK';
const String _outDir = r'D:\readflow\docs\ui-preview\real';

const String _summary =
    'A doctor explains a five-minute bedtime routine. No screens after ten, '
    'a cool room, and the same bedtime every night. This sounds boring but it works. '
    'Hi there.';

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

  group('跟读句切分（纯函数）', () {
    test('按句末标点切，太短的句子丢掉，最多 3 句', () {
      final List<String> s = ReferenceSentences.from(_summary);
      expect(s.length, 3, reason: '简介有 4 句，其中 "Hi there." 太短被滤掉');
      expect(s.first, contains('five-minute bedtime routine'));
      expect(s.last, contains('sounds boring'));
      expect(s.join(' '), isNot(contains('Hi there')),
          reason: '少于 4 个词的句子不值得跟读');
    });

    test('换行当作分隔；没有句末标点的句子也能切出来并补句号', () {
      final List<String> s = ReferenceSentences.from(
          'First line has enough words here\nSecond line also has enough words');
      expect(s.length, 2);
      expect(s.first.endsWith('.'), isTrue);
      expect(s.last.endsWith('.'), isTrue);
    });

    test('空串 / 全是短句 → 空列表（界面据此说"切不出跟读句"）', () {
      expect(ReferenceSentences.from(''), isEmpty);
      expect(ReferenceSentences.from('Hi. Ok. Yes.'), isEmpty);
    });
  });

  testWidgets('跟读页真实渲染：句子 + 听示范/跟读 + 口径说明', (tester) async {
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
          child: const ListeningShadowingScreen(
            summary: _summary,
            sourceLabel: 'NPR · Life Kit',
            episodeTitle: 'How to sleep better',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 16));

    expect(find.textContaining('five-minute bedtime routine'), findsOneWidget);
    expect(find.text('听示范'), findsWidgets);
    expect(find.text('跟读'), findsWidgets);
    // 诚实口径必须出现在页面上
    expect(find.textContaining('不是主播原声'), findsOneWidget);
    expect(find.textContaining('不做音素级发音评分'), findsOneWidget);
    expect(tester.takeException(), isNull);

    final RenderRepaintBoundary b =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final ui.Image img = await b.toImage(pixelRatio: 2);
      final ByteData? data =
          await img.toByteData(format: ui.ImageByteFormat.png);
      final File f = File('$_outDir/v233-listening-shadowing-light.png');
      f.parent.createSync(recursive: true);
      f.writeAsBytesSync(data!.buffer.asUint8List());
    });
  });
}
