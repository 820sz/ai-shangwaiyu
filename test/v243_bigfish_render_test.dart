import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/config/v4_theme.dart';
import 'package:readflow/screens/input/material_hub/material_hub_sections.dart';
import 'package:readflow/widgets/big_fish_mascot.dart';
import 'package:readflow/widgets/big_fish_splash.dart';
import 'package:readflow/widgets/exit_prompt.dart';
import 'package:readflow/widgets/rf/rf.dart';

/// v2.43 大肥鱼主题 · 落点真实渲染（开屏 / 退出 / 材料中心坐一只）。
///
/// 输出到 docs/ui-preview/real/ 与 build/ui_real/：
/// - v243-bigfish-splash-light.png / -dark.png
/// - v243-bigfish-exit-light.png / -dark.png
/// - v243-bigfish-material-find-light.png
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const String _ff = 'PreviewCJK';
  const List<String> _fallback = <String>[
    _ff,
    'Noto Sans',
    'Segoe UI',
    'Arial',
    'sans-serif',
  ];

  late Directory tmp;

  Future<void> loadFonts() async {
    for (final String path in <String>[
      r'C:\Windows\Fonts\NotoSansSC-VF.ttf',
      r'C:\Windows\Fonts\Deng.ttf',
    ]) {
      final File f = File(path);
      if (!f.existsSync()) continue;
      final ByteData b = ByteData.sublistView(f.readAsBytesSync());
      for (final String family in <String>[
        'Roboto',
        _ff,
        'monospace',
        'Noto Sans',
        'Noto Sans SC',
        'sans-serif',
      ]) {
        await (FontLoader(family)..addFont(Future<ByteData>.value(b))).load();
      }
      return;
    }
  }

  Future<void> loadIcons() async {
    for (final String path in <String>[
      r'D:\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf',
      r'C:\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf',
    ]) {
      final File f = File(path);
      if (!f.existsSync()) continue;
      await (FontLoader('MaterialIcons')..addFont(
            Future<ByteData>.value(ByteData.sublistView(f.readAsBytesSync())),
          ))
          .load();
      return;
    }
  }

  setUpAll(() async {
    await loadFonts();
    await loadIcons();
    tmp = await Directory.systemTemp.createTemp('rf_v243_bigfish_render');
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
  });

  ThemeData themed(Brightness brightness) {
    final ThemeData base = AppTheme.forFlavor(
      flavor: V4Flavor.fish,
      brightness: brightness,
    );
    TextStyle cjk(TextStyle? s, {double? size, FontWeight? weight}) =>
        (s ?? const TextStyle()).copyWith(
          fontFamily: _ff,
          fontFamilyFallback: _fallback,
          fontSize: size,
          fontWeight: weight,
        );
    return base.copyWith(
      textTheme: base.textTheme.apply(
        fontFamily: _ff,
        fontFamilyFallback: _fallback,
      ),
      primaryTextTheme: base.primaryTextTheme.apply(
        fontFamily: _ff,
        fontFamilyFallback: _fallback,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: (base.filledButtonTheme.style ?? const ButtonStyle()).copyWith(
          textStyle: WidgetStatePropertyAll<TextStyle?>(
            cjk(base.textTheme.labelLarge, size: 15, weight: FontWeight.w700),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: (base.outlinedButtonTheme.style ?? const ButtonStyle()).copyWith(
          textStyle: WidgetStatePropertyAll<TextStyle?>(
            cjk(base.textTheme.labelLarge, size: 14, weight: FontWeight.w600),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: (base.textButtonTheme.style ?? const ButtonStyle()).copyWith(
          textStyle: WidgetStatePropertyAll<TextStyle?>(
            cjk(base.textTheme.labelLarge, size: 14, weight: FontWeight.w600),
          ),
        ),
      ),
    );
  }

  Widget host({
    required Brightness brightness,
    required GlobalKey boundaryKey,
    required Widget home,
  }) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: themed(brightness),
      themeAnimationDuration: Duration.zero,
      builder: (BuildContext context, Widget? child) => RepaintBoundary(
        key: boundaryKey,
        child: child,
      ),
      home: MediaQuery(
        data: const MediaQueryData(
          size: Size(390, 844),
          padding: EdgeInsets.only(top: 44),
          viewPadding: EdgeInsets.only(top: 44),
          devicePixelRatio: 1,
        ),
        child: home,
      ),
    );
  }

  Future<void> capture(WidgetTester tester, GlobalKey key, String name) async {
    await tester.pump();
    final RenderRepaintBoundary boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final ui.Image image = await boundary.toImage(pixelRatio: 3);
      final ByteData? bytes = await image.toByteData(
        format: ui.ImageByteFormat.png,
      );
      for (final String dir in <String>[
        'build/ui_real',
        'docs/ui-preview/real',
      ]) {
        Directory(dir).createSync(recursive: true);
        File('$dir/$name').writeAsBytesSync(bytes!.buffer.asUint8List());
      }
      image.dispose();
    });
  }

  Future<void> warmAssets(WidgetTester tester) async {
    final BuildContext context = tester.element(find.byType(Scaffold).first);
    await tester.runAsync(() => precacheBigFishAssets(context));
    await tester.pump();
  }

  testWidgets('大肥鱼开屏 · 浅色海盐奶油 / 深色深海夜航', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;

    for (final (String name, Brightness b, bool dark) in <(String, Brightness, bool)>[
      ('v243-bigfish-splash-light.png', Brightness.light, false),
      ('v243-bigfish-splash-dark.png', Brightness.dark, true),
    ]) {
      final GlobalKey key = GlobalKey();
      await tester.pumpWidget(host(
        brightness: b,
        boundaryKey: key,
        home: Scaffold(
          backgroundColor: const Color(0x00000000),
          body: BigFishSplash(
            t: 1.5,
            dark: dark,
            tagline: '让语言，回归本质',
          ),
        ),
      ));
      await warmAssets(tester);
      await capture(tester, key, name);
    }
  });

  testWidgets('大肥鱼退出弹层 · 冬装趴睡 + 浪花 + 软萌文案（浅/深）', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;

    Future<void> shoot(Brightness b, String name) async {
      final GlobalKey key = GlobalKey();
      final V4Skin skin = b == Brightness.dark
          ? V4Skin.fishDark
          : V4Skin.fishLight;
      await tester.pumpWidget(host(
        brightness: b,
        boundaryKey: key,
        home: Scaffold(
          body: Container(
            width: double.infinity,
            height: double.infinity,
            color: skin.pageBg,
            alignment: Alignment.topLeft,
            padding: const EdgeInsets.fromLTRB(24, 80, 24, 0),
            child: Text(
              '输入\n今天读什么',
              style: TextStyle(
                fontFamily: _ff,
                fontFamilyFallback: _fallback,
                fontSize: 28,
                height: 1.35,
                fontWeight: FontWeight.w800,
                color: skin.ink,
              ),
            ),
          ),
          floatingActionButton: FloatingActionButton(
            key: const ValueKey<String>('open-exit'),
            onPressed: () {
              ExitPrompt.show(
                tester.element(find.byType(Scaffold).first),
                forceAsk: true,
              );
            },
            child: const Icon(Icons.logout),
          ),
        ),
      ));
      await warmAssets(tester);
      await tester.tap(find.byKey(const ValueKey<String>('open-exit')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await tester.pumpAndSettle();
      await capture(tester, key, name);
      // 关闭弹层，留给下一张。
      await tester.tap(find.text('再学一会儿'));
      await tester.pumpAndSettle();
    }

    await shoot(Brightness.light, 'v243-bigfish-exit-light.png');
    await shoot(Brightness.dark, 'v243-bigfish-exit-dark.png');
  });

  testWidgets('材料中心 · 找材料卡上沿坐一只监工鱼', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;

    final GlobalKey key = GlobalKey();
    await tester.pumpWidget(host(
      brightness: Brightness.light,
      boundaryKey: key,
      home: Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            const RfBackdrop(),
            SafeArea(
              bottom: false,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                children: <Widget>[
                  Text(
                    '材料中心',
                    style: TextStyle(
                      fontFamily: _ff,
                      fontFamilyFallback: _fallback,
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      color: V4Skin.fishLight.ink,
                    ),
                  ),
                  const SizedBox(height: 8),
                  MaterialFindRow(onTap: () {}),
                ],
              ),
            ),
          ],
        ),
      ),
    ));
    await warmAssets(tester);
    await capture(tester, key, 'v243-bigfish-material-find-light.png');
  });
}
