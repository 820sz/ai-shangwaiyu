import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/big_fish_copy.dart';
import 'package:readflow/config/constants.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/config/v4_theme.dart';
import 'package:readflow/screens/input/material_hub/material_hub_sections.dart';
import 'package:readflow/screens/input/widgets/model_avatars.dart';
import 'package:readflow/services/splash_settings.dart';
import 'package:readflow/widgets/big_fish_companion.dart';
import 'package:readflow/widgets/big_fish_mascot.dart';
import 'package:readflow/widgets/big_fish_splash.dart';
import 'package:readflow/widgets/bottom_nav.dart';
import 'package:readflow/widgets/exit_prompt.dart';
import 'package:readflow/widgets/reader_action_bar.dart';
import 'package:readflow/widgets/rf/rf_overlays.dart';
import 'package:readflow/widgets/whale_thinking.dart';

/// v2.43 大肥鱼主题落点：头像 / 材料中心坐一只 / 开屏 / 退出弹层。
///
/// 只测主题专属行为；默认果冻主题的回归由旧测试与 theme_test 覆盖。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  ThemeData fish(Brightness brightness) =>
      AppTheme.forFlavor(flavor: V4Flavor.fish, brightness: brightness);

  setUpAll(() async {
    tmp = await Directory.systemTemp.createTemp('rf_v243_bigfish_ui');
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
  });

  tearDownAll(() async {
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('八张角色/元素素材都在 assets 里', () {
    for (final String path in kBigFishAssetPaths) {
      expect(File(path).existsSync(), isTrue, reason: path);
    }
  });

  testWidgets('思考中：鱼主题用小肥鱼思考脸，默认主题仍是鲸鱼尾', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: fish(Brightness.light),
      home: const Scaffold(body: Center(child: WhaleThinking(size: 24))),
    ));
    await tester.pump(const Duration(milliseconds: 80));
    expect(
      find.byWidgetPredicate((Widget w) =>
          w is Image &&
          w.image is AssetImage &&
          (w.image as AssetImage).assetName.contains('bigfish_think')),
      findsOneWidget,
    );

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: const Scaffold(body: Center(child: WhaleThinking(size: 24))),
    ));
    await tester.pump(const Duration(milliseconds: 350));
    expect(
      find.byWidgetPredicate((Widget w) =>
          w is Image &&
          w.image is AssetImage &&
          (w.image as AssetImage).assetName.contains('bigfish_think')),
      findsNothing,
    );
    expect(
      find.byWidgetPredicate((Widget w) =>
          w is Image &&
          w.image is AssetImage &&
          (w.image as AssetImage).assetName.contains('whale_tail')),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('常驻小监工：挂在底栏上沿；点一下冒出一句，2 秒收起', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: fish(Brightness.light),
      home: Scaffold(
        body: SizedBox.expand(),
        bottomNavigationBar: ReadFlowBottomNav(
          currentTab: ReadFlowTab.input,
          onTabChanged: (_) {},
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('bigfish-companion')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(BigFishCompanion.lines.first), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text(BigFishCompanion.lines.first), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('空态 / 加载：鱼主题换成探头与思考脸，默认主题保留原组件',
      (tester) async {
    bool hasAsset(String name) => find
        .byWidgetPredicate((Widget w) =>
            w is Image &&
            w.image is AssetImage &&
            (w.image as AssetImage).assetName.contains(name))
        .evaluate()
        .isNotEmpty;

    await tester.pumpWidget(MaterialApp(
      theme: fish(Brightness.light),
      themeAnimationDuration: Duration.zero,
      home: const Scaffold(
        body: Column(
          children: <Widget>[
            Expanded(child: RfEmptyState(title: '空空的', hint: '先放点东西')),
            Expanded(child: RfLoading(label: '正在准备')),
          ],
        ),
      ),
    ));
    await tester.pump();
    expect(hasAsset('bigfish_peek'), isTrue);
    expect(hasAsset('bigfish_think'), isTrue);
    expect(find.byIcon(Icons.inbox_outlined), findsNothing);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      themeAnimationDuration: Duration.zero,
      home: const Scaffold(
        body: Column(
          children: <Widget>[
            Expanded(child: RfEmptyState(title: '空空的', hint: '先放点东西')),
            Expanded(child: RfLoading(label: '正在准备')),
          ],
        ),
      ),
    ));
    await tester.pump();
    expect(hasAsset('bigfish_peek'), isFalse);
    expect(find.byIcon(Icons.inbox_outlined), findsOneWidget);
  });

  testWidgets('阅读器工具坞：鱼主题上沿多一只探头小肥鱼', (tester) async {
    final ValueNotifier<double> progress = ValueNotifier<double>(0.32);
    addTearDown(progress.dispose);
    await tester.pumpWidget(MaterialApp(
      theme: fish(Brightness.light),
      home: Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: ReaderToolDock(
            progress: progress,
            showTranslation: false,
            onToggleTranslation: () {},
            onFollowUp: () {},
            onPicked: () {},
            onOpenToc: () {},
            onOpenToolbox: () {},
          ),
        ),
      ),
    ));
    await tester.pump();
    expect(find.byKey(const ValueKey<String>('bigfish-reader-dock-peek')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AI 头像：大肥鱼主题用软萌小脸；默认主题仍用原厂商头像', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: fish(Brightness.light),
      home: Builder(
        builder: (BuildContext context) => Scaffold(
          body: Center(
            child: aiAvatar(
              context: context,
              radius: 24,
              modelName: 'deepseek-chat',
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate((Widget w) =>
          w is Image &&
          w.image is AssetImage &&
          (w.image as AssetImage).assetName.contains('bigfish_avatar')),
      findsOneWidget,
    );

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: Builder(
        builder: (BuildContext context) => Scaffold(
          body: Center(
            child: aiAvatar(
              context: context,
              radius: 24,
              modelName: 'deepseek-chat',
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate((Widget w) =>
          w is Image &&
          w.image is AssetImage &&
          (w.image as AssetImage).assetName.contains('bigfish_avatar')),
      findsNothing,
    );
  });

  testWidgets('材料中心：找材料卡上沿坐一只监工鱼（只主题显示）', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: fish(Brightness.light),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: MaterialFindRow(onTap: () {}),
        ),
      ),
    ));
    await tester.pump();
    expect(find.byKey(const ValueKey<String>('bigfish-material-find-sit')),
        findsOneWidget);
    expect(find.text(BigFishCopy.materialCenterBubble), findsOneWidget);
    expect(find.text('找材料'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: MaterialFindRow(onTap: () {}),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('bigfish-material-find-sit')),
        findsNothing);
    expect(find.text(BigFishCopy.materialCenterBubble), findsNothing);
  });

  testWidgets('大肥鱼开屏：终帧有 logo、文案、角色与跳过提示，窄屏不溢出', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: fish(Brightness.light),
      home: const BigFishSplash(
        t: 1.5,
        dark: false,
        tagline: SplashSettings.defaultTagline,
      ),
    ));
    await tester.pump();
    expect(find.byKey(const ValueKey<String>('bigfish-splash-art')),
        findsOneWidget);
    expect(find.text('AI上外语'), findsOneWidget);
    expect(find.text(SplashSettings.defaultTagline), findsOneWidget);
    expect(find.text('轻触任意处跳过'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('退出弹层：冬装趴睡 + 软萌文案；默认主题不动旧文案', (tester) async {
    Future<void> open(ThemeData theme) async {
      await tester.pumpWidget(MaterialApp(
        theme: theme,
        home: Builder(
          builder: (BuildContext context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () {
                  ExitPrompt.show(context, forceAsk: true);
                },
                child: const Text('open-exit'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open-exit'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(
            const Duration(milliseconds: 80),
          ));
      await tester.pumpAndSettle();
    }

    await open(fish(Brightness.light));
    expect(find.byKey(const ValueKey<String>('bigfish-exit-sleep')),
        findsOneWidget);
    expect(find.text(BigFishCopy.exitTitle), findsOneWidget);
    expect(find.text(BigFishCopy.exitLeave), findsOneWidget);
    expect(find.text(SplashSettings.exitStay), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('再学一会儿'));
    await tester.pumpAndSettle();

    await open(AppTheme.lightTheme);
    expect(find.byKey(const ValueKey<String>('bigfish-exit-sleep')),
        findsNothing);
    expect(find.text(SplashSettings.exitStay), findsOneWidget);
    expect(find.text(SplashSettings.exitLeave), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('再学一会儿'));
    await tester.pumpAndSettle();
  });
}
