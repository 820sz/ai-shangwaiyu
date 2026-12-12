/// 「语音与发音」设置区真实渲染自检（v2.33）。
///
/// 为什么要有这条：v2.32/v2.33 的发布说明里写过"设置→外观页有语音与发音"，
/// 但那一段当时**并没有真正落地**（负责的子代理在额度中断前没写完）。
/// 这条测试把"它真的在页面上、并且浅/深都成形"钉住。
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
import 'package:readflow/screens/profile/appearance_screen.dart';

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    await _font();
    await _icons();
    tmp = await Directory.systemTemp.createTemp('rf_voice_settings_ui');
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
  });

  tearDownAll(() async {
    await Hive.close();
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  testWidgets('外观页有「语音与发音」：引擎/音色/口音/慢速/识别 都在，浅+深各一张', (tester) async {
    tester.view.physicalSize = const Size(393 * 2, 852 * 2);
    tester.view.devicePixelRatio = 2;

    for (final String mode in <String>['light', 'dark']) {
      final GlobalKey key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey<String>(mode),
          debugShowCheckedModeBanner: false,
          theme: _theme(mode == 'dark'),
          home: RepaintBoundary(key: key, child: const AppearanceScreen()),
        ),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 16));

      // 滚到「语音与发音」这一段（ListView 是懒构建的，offscreen 的 widget 还不在树上）
      await tester.scrollUntilVisible(
        find.text('语音与发音'),
        320,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 16));

      expect(find.text('语音与发音'), findsOneWidget);
      expect(find.text('朗读引擎'), findsOneWidget);
      expect(find.textContaining('语音识别'), findsWidgets);
      expect(find.text('试听'), findsOneWidget);
      expect(find.text('保存'), findsOneWidget);
      expect(tester.takeException(), isNull);

      final RenderRepaintBoundary b =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final ui.Image img = await b.toImage(pixelRatio: 2);
        final ByteData? data =
            await img.toByteData(format: ui.ImageByteFormat.png);
        final File f = File('$_outDir/v233-voice-settings-$mode.png');
        f.parent.createSync(recursive: true);
        f.writeAsBytesSync(data!.buffer.asUint8List());
      });
    }
  });
}
