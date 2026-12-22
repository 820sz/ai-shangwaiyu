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
import 'package:readflow/screens/profile/appearance_screen.dart';
import 'package:readflow/services/theme_controller.dart';
import 'package:readflow/widgets/big_fish_mascot.dart';

/// v2.42 大肥鱼主题骨架 · 外观页真实渲染（浅色「海盐奶油」/ 深色「深海夜航」）。
///
/// 只出 2 张主题骨架图到 docs/ui-preview/real/（同时写 build/ui_real/）：
/// - v242-theme-appearance-fish-light.png
/// - v242-theme-appearance-fish-dark.png
/// 默认果冻的回归由现有 profile_pages_test 的外观渲染覆盖（本文件不改它）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const String _ff = 'PreviewCJK';
  const List<String> _fallback = <String>[
    _ff,
    'Noto Sans',
    'Segoe UI',
    'Segoe UI Emoji',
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
      break;
    }
    // 音标(IPA)字形来自 Segoe UI / Arial；和 profile_pages_test 同一套兜底，
    // 否则预览里的 /ˌpriːˈfrʌntəl…/ 会落成方块（不是产品问题，是测试字体）。
    for (final String lp in <String>[
      r'C:\Windows\Fonts\segoeui.ttf',
      r'C:\Windows\Fonts\arial.ttf',
    ]) {
      final File lf = File(lp);
      if (!lf.existsSync()) continue;
      final String family = lp.contains('segoeui') ? 'Segoe UI' : 'Arial';
      await (FontLoader(family)..addFont(
            Future<ByteData>.value(ByteData.sublistView(lf.readAsBytesSync())),
          ))
          .load();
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
  });

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('rf_theme_render');
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
    ThemeController.flavor.value = V4Flavor.fish;
    ThemeController.mode.value = ThemeMode.light;
  });

  tearDown(() async {
    try {
      await Hive.deleteFromDisk();
    } catch (_) {}
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } catch (_) {}
    ThemeController.flavor.value = V4Flavor.jelly;
    ThemeController.mode.value = ThemeMode.system;
  });

  ThemeData themed(V4Flavor flavor, Brightness brightness) {
    final ThemeData base = AppTheme.forFlavor(
      flavor: flavor,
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

  Widget screenHost({
    required Key boundaryKey,
    required Brightness brightness,
  }) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: themed(V4Flavor.fish, brightness),
      home: MediaQuery(
        data: const MediaQueryData(
          size: Size(390, 844),
          padding: EdgeInsets.only(top: 44),
          viewPadding: EdgeInsets.only(top: 44),
          devicePixelRatio: 1,
        ),
        child: RepaintBoundary(
          key: boundaryKey,
          child: const AppearanceScreen(),
        ),
      ),
    );
  }

  Future<void> capture(
    WidgetTester tester,
    GlobalKey key,
    String fileName,
  ) async {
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
        File('$dir/$fileName').writeAsBytesSync(bytes!.buffer.asUint8List());
      }
      image.dispose();
    });
  }

  testWidgets('大肥鱼主题骨架 · 外观页浅/深两套', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;

    // 浅色「海盐奶油」
    ThemeController.mode.value = ThemeMode.light;
    final GlobalKey lightKey = GlobalKey();
    await tester.pumpWidget(
      screenHost(boundaryKey: lightKey, brightness: Brightness.light),
    );
    await tester.pump();
    await tester.runAsync(
      () => precacheBigFishAssets(tester.element(find.byType(AppearanceScreen))),
    );
    await tester.pump();
    await capture(tester, lightKey, 'v242-theme-appearance-fish-light.png');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));

    // 深色「深海夜航」
    ThemeController.mode.value = ThemeMode.dark;
    final GlobalKey darkKey = GlobalKey();
    await tester.pumpWidget(
      screenHost(boundaryKey: darkKey, brightness: Brightness.dark),
    );
    await tester.pump();
    await tester.runAsync(
      () => precacheBigFishAssets(tester.element(find.byType(AppearanceScreen))),
    );
    await tester.pump();
    await capture(tester, darkKey, 'v242-theme-appearance-fish-dark.png');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
  });
}
