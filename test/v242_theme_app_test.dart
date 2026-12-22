import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:provider/provider.dart';

import 'package:readflow/app.dart';
import 'package:readflow/config/constants.dart';
import 'package:readflow/config/v4_theme.dart';
import 'package:readflow/providers/article_provider.dart';
import 'package:readflow/providers/bookmark_provider.dart';
import 'package:readflow/providers/stats_provider.dart';
import 'package:readflow/providers/vocab_provider.dart';
import 'package:readflow/screens/splash_screen.dart';
import 'package:readflow/services/theme_controller.dart';

/// v2.42 大肥鱼主题骨架：app.dart 双 notifier 接线。
///
/// 钉住两件事：
/// 1. 冷启动第一次构建就拿到上次 persist 的 fish（不是先果冻再闪过去）；
/// 2. 切换 themeMode / flavor 任一，MaterialApp 的 theme + darkTheme 都重建。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('rf_theme_app');
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
    ThemeController.mode.value = ThemeMode.system;
    ThemeController.flavor.value = V4Flavor.jelly;
  });

  tearDown(() async {
    try {
      await Hive.deleteFromDisk();
    } catch (_) {}
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } catch (_) {}
    ThemeController.mode.value = ThemeMode.system;
    ThemeController.flavor.value = V4Flavor.jelly;
  });

  testWidgets('冷启动读回 fish；切深浅/风格后 MaterialApp 与当前 Theme 同步更新', (tester) async {
    final Box<dynamic> box = Hive.box(AppConstants.hiveBoxSettings);
    // testWidgets 的 fake-async 里直接 await Hive 写入会永久挂起；
    // 预置“上次选择”必须放进 runAsync（有真实 I/O 的用例都一样）。
    await tester.runAsync(() async {
      await box.put(AppConstants.keyThemeMode, 'light');
      await box.put(AppConstants.keyThemeFlavor, 'fish');
    });
    // main.dart 在 runApp 前只调一次 load()；这里复刻同一入口。
    expect(ThemeController.load(), ThemeMode.light);
    expect(ThemeController.flavor.value, V4Flavor.fish);

    tester.view.physicalSize = const Size(393 * 2, 852 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<VocabProvider>(create: (_) => VocabProvider()),
          ChangeNotifierProvider<ArticleProvider>(
            create: (_) => ArticleProvider(),
          ),
          ChangeNotifierProvider<StatsProvider>(create: (_) => StatsProvider()),
          ChangeNotifierProvider<BookmarkProvider>(
            create: (_) => BookmarkProvider(),
          ),
        ],
        child: const ReadFlowApp(),
      ),
    );
    await tester.pump();

    MaterialApp app() => tester.widget<MaterialApp>(find.byType(MaterialApp));
    ThemeData currentTheme() =>
        Theme.of(tester.element(find.byType(SplashScreen)));

    // 第一帧(开屏还在播)就已是鱼主题，不是先果冻再跳。
    expect(app().themeMode, ThemeMode.light);
    expect(app().theme!.extension<V4Skin>(), same(V4Skin.fishLight));
    expect(app().darkTheme!.extension<V4Skin>(), same(V4Skin.fishDark));
    expect(currentTheme().extension<V4Skin>(), same(V4Skin.fishLight));
    expect(currentTheme().brightness, Brightness.light);

    // 深浅模式独立切换：仍是 fish，但切到深海夜航。
    await tester.runAsync(() => ThemeController.set(ThemeMode.dark));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(app().themeMode, ThemeMode.dark);
    expect(app().theme!.extension<V4Skin>(), same(V4Skin.fishLight));
    expect(app().darkTheme!.extension<V4Skin>(), same(V4Skin.fishDark));
    expect(currentTheme().extension<V4Skin>(), same(V4Skin.fishDark));
    expect(currentTheme().brightness, Brightness.dark);

    // 风格切回果冻：themeMode 仍保持深色，两套 Theme 都回果冻。
    await tester.runAsync(() => ThemeController.setFlavor(V4Flavor.jelly));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(ThemeController.flavor.value, V4Flavor.jelly);
    expect(app().themeMode, ThemeMode.dark);
    expect(app().theme!.extension<V4Skin>(), same(V4Skin.jellyLight));
    expect(app().darkTheme!.extension<V4Skin>(), same(V4Skin.jellyDark));
    expect(currentTheme().extension<V4Skin>(), same(V4Skin.jellyDark));

    // 让 Splash 的动画/定时器在拆卸前停掉，避免测试尾部残留。
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  });
}
