import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/config/v4_theme.dart';
import 'package:readflow/screens/profile/appearance_screen.dart';
import 'package:readflow/services/theme_controller.dart';
import 'package:readflow/widgets/theme_flavor_picker.dart';

/// v2.42 大肥鱼主题骨架：外观页的「主题风格」选择与预览随主题刷新。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('rf_theme_widget');
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
    ThemeController.mode.value = ThemeMode.light;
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

  /// 与 app.dart 相同的双 notifier 接线：切风格/切深浅都会重建 MaterialApp。
  Widget host() => ValueListenableBuilder<ThemeMode>(
    valueListenable: ThemeController.mode,
    builder: (context, mode, _) => ValueListenableBuilder<V4Flavor>(
      valueListenable: ThemeController.flavor,
      builder: (context, flavor, _) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.forFlavor(flavor: flavor, brightness: Brightness.light),
        darkTheme: AppTheme.forFlavor(
          flavor: flavor,
          brightness: Brightness.dark,
        ),
        themeMode: mode,
        home: const AppearanceScreen(),
      ),
    ),
  );

  void usePhoneSurface(WidgetTester tester) {
    addTearDown(tester.view.reset);
    tester.view.physicalSize = const Size(390 * 2, 844 * 2);
    tester.view.devicePixelRatio = 2;
  }

  testWidgets('默认明亮果冻；点大肥鱼即时换肤、预览跟随并持久化', (tester) async {
    usePhoneSurface(tester);
    await tester.pumpWidget(host());
    await tester.pump();

    ThemeData themeNow() =>
        Theme.of(tester.element(find.byType(AppearanceScreen)));

    expect(ThemeController.flavor.value, V4Flavor.jelly);
    expect(themeNow().extension<V4Skin>(), same(V4Skin.jellyLight));
    expect(find.text('主题风格'), findsOneWidget);
    expect(find.text('海盐奶油 · 深海夜航'), findsOneWidget);

    final Finder fishTile = find.byKey(
      ThemeFlavorPicker.optionKey(V4Flavor.fish),
    );
    expect(fishTile, findsOneWidget);
    await tester.ensureVisible(fishTile);
    await tester.pump();
    // 点选会触发 Hive 写入；放进 runAsync，让真实 I/O 在这条用例的 zone 里跑完，
    // 否则写入挂起，tearDown 的 Hive.deleteFromDisk 会等不到锁（踩过：测试挂死）。
    await tester.runAsync(() async {
      await tester.tap(fishTile);
      await Future<void>.delayed(const Duration(milliseconds: 80));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(ThemeController.flavor.value, V4Flavor.fish);
    expect(themeNow().extension<V4Skin>(), same(V4Skin.fishLight));
    expect(themeNow().colorScheme.primary, V4Skin.fishLight.accent);
    expect(themeNow().scaffoldBackgroundColor, V4Skin.fishLight.pageBg);

    // 选择器的选中值真的换了（不是只改了颜色）。
    final RadioGroup<V4Flavor> group = tester.widget<RadioGroup<V4Flavor>>(
      find.byType(RadioGroup<V4Flavor>),
    );
    expect(group.groupValue, V4Flavor.fish);

    // 静态预览里的文字/按钮已经处在 fish 主题之下。
    final Finder previewLine = find.text(
      'The prefrontal cortex handles planning and self-control.',
    );
    expect(previewLine, findsOneWidget);
    final BuildContext previewCtx = tester.element(previewLine);
    expect(Theme.of(previewCtx).extension<V4Skin>(), same(V4Skin.fishLight));
    final ButtonStyle previewButtonStyle = Theme.of(
      previewCtx,
    ).filledButtonTheme.style!;
    expect(
      previewButtonStyle.backgroundColor!.resolve(<WidgetState>{}),
      V4Skin.fishLight.accent,
    );
    expect(find.widgetWithText(FilledButton, '认识'), findsOneWidget);

    // 点选后 Hive 写入是在 fake-async 里异步发起的；用 runAsync 放真实 I/O 跑完，
    // 否则测试结束时清理会等这笔挂起的写入（踩过：测试挂死）。
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    expect(
      Hive.box(AppConstants.hiveBoxSettings).get(AppConstants.keyThemeFlavor),
      'fish',
    );

    // 切回果冻：必须完整恢复默认 token，不残留鱼主题色。
    final Finder jellyTile = find.byKey(
      ThemeFlavorPicker.optionKey(V4Flavor.jelly),
    );
    await tester.ensureVisible(jellyTile);
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(jellyTile);
      await Future<void>.delayed(const Duration(milliseconds: 80));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(ThemeController.flavor.value, V4Flavor.jelly);
    expect(themeNow().extension<V4Skin>(), same(V4Skin.jellyLight));
    expect(themeNow().colorScheme.primary, AppTheme.primary);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    expect(
      Hive.box(AppConstants.hiveBoxSettings).get(AppConstants.keyThemeFlavor),
      'jelly',
    );
  });

  testWidgets('主题风格与深浅模式正交：大肥鱼浅→深走 fishDark', (tester) async {
    usePhoneSurface(tester);
    ThemeController.flavor.value = V4Flavor.fish;
    await tester.pumpWidget(host());
    await tester.pump();

    ThemeData themeNow() =>
        Theme.of(tester.element(find.byType(AppearanceScreen)));

    expect(
      Theme.of(tester.element(find.byType(AppearanceScreen))).brightness,
      Brightness.light,
    );
    expect(themeNow().extension<V4Skin>(), same(V4Skin.fishLight));

    final Finder darkMode = find.text('深色');
    await tester.runAsync(() async {
      await tester.tap(darkMode);
      await Future<void>.delayed(const Duration(milliseconds: 80));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(ThemeController.mode.value, ThemeMode.dark);
    expect(ThemeController.flavor.value, V4Flavor.fish);
    expect(themeNow().brightness, Brightness.dark);
    expect(themeNow().extension<V4Skin>(), same(V4Skin.fishDark));
    expect(themeNow().colorScheme.primary, V4Skin.fishDark.accent);
    expect(themeNow().scaffoldBackgroundColor, V4Skin.fishDark.pageBg);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
  });
}
