import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/input/material_hub/material_hub_home_view.dart';
import 'package:readflow/services/material_need.dart';
import 'package:readflow/services/material_prefs.dart';

/// v2.38 · 材料中心「今日精读」卡主按钮「开始阅读」的**真实渲染验收**（浅 + 深）。
///
/// 用户 12-14 截图反馈「'开始'按钮文字被裁了一点」。根因是按钮被套在
/// `SizedBox(height: 42)` 里，而主题 FilledButton 的 `minimumSize` 是 52 +
/// 上下 14 内边距 —— 42 比按钮自己的内容还矮，文字/圆角就被裁。
///
/// 这里出两张图（浅/深**再加一档放大字号**，因为用户手机系统字号不一定是 1.0），
/// 人工 `read_image` 亲眼看文字完整、圆角不缺（DESIGN-PITFALLS T5：
/// 布局类改动必须看真实渲染，不能只跑 analyze）。
const String _fontFamily = 'PreviewCJK';

Future<void> _loadFont() async {
  for (final path in <String>[
    r'C:\Windows\Fonts\NotoSansSC-VF.ttf',
    r'C:\Windows\Fonts\Deng.ttf',
  ]) {
    final f = File(path);
    if (!f.existsSync()) continue;
    final bytes =
        Future<ByteData>.value(ByteData.sublistView(f.readAsBytesSync()));
    await (FontLoader('Roboto')..addFont(bytes)).load();
    await (FontLoader(_fontFamily)..addFont(bytes)).load();
    return;
  }
}

Future<void> _loadIcons() async {
  for (final path in <String>[
    r'D:\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf',
    r'C:\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf',
  ]) {
    final f = File(path);
    if (!f.existsSync()) continue;
    await (FontLoader('MaterialIcons')
          ..addFont(
              Future<ByteData>.value(ByteData.sublistView(f.readAsBytesSync()))))
        .load();
    return;
  }
}

ThemeData _theme({required bool dark}) {
  final base = dark ? AppTheme.darkTheme : AppTheme.lightTheme;
  return base.copyWith(
    textTheme: base.textTheme.apply(fontFamily: _fontFamily),
    primaryTextTheme: base.primaryTextTheme.apply(fontFamily: _fontFamily),
    filledButtonTheme: FilledButtonThemeData(
      style: base.filledButtonTheme.style?.copyWith(
        textStyle: WidgetStatePropertyAll<TextStyle?>(
          const TextStyle(
            fontFamily: _fontFamily,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    ),
  );
}

const _daily = <MaterialHubDaily>[
  MaterialHubDaily(
    title: "For Ukraine's Kherson region, a short ceasefire",
    titleCn: '对乌克兰赫尔松地区而言,短暂停火',
    sourceLabel: 'NPR',
    kind: 'news',
    levelLabel: 'Lv8',
    knownPercent: 74,
    wordCount: 1010,
    estMinutes: 6,
    summarySentences: 2,
    accentLabel: '美音',
    adviceLine: 'C1 · 先攒点基础 · 建议只精读前几段',
    adviceWarning: true,
    estimateNote: '预计难度按来源/类型估算 · 开始阅读后按你的词频算真实认知率',
    reason: '认知率 74%,正好落在你选的 i+10 档',
  ),
];

Future<void> _capture(WidgetTester tester, GlobalKey key, String fileName) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 3);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    Directory('build/ui_real').createSync(recursive: true);
    Directory('docs/ui-preview/real').createSync(recursive: true);
    for (final dir in <String>['build/ui_real', 'docs/ui-preview/real']) {
      File('$dir/$fileName').writeAsBytesSync(bytes!.buffer.asUint8List());
    }
    image.dispose();
  });
}

Future<GlobalKey> _pumpHub(
  WidgetTester tester, {
  required bool dark,
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final key = GlobalKey();
  await tester.pumpWidget(
    RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: _theme(dark: dark),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: true,
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
        home: Scaffold(
          backgroundColor: dark ? const Color(0xFF0E1016) : const Color(0xFFF6F6FD),
          body: SafeArea(
            bottom: false,
            child: MaterialHubHomeView(
              need: const MaterialNeed(
                band: MaterialBand.i10,
                goals: <String>['四六级'],
                kinds: <String>{'news'},
              ),
              libraryCount: 128,
              daily: _daily,
              onOpenDaily: (_) {},
              onShuffleDaily: () {},
              onOpenNeed: () {},
              onOpenDirection: (_) {},
              onOpenLibrary: () {},
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 240));
  return key;
}

void main() {
  setUpAll(() async {
    await _loadFont();
    await _loadIcons();
  });

  testWidgets('今日精读卡「开始阅读」按钮 · 浅色', (tester) async {
    final key = await _pumpHub(tester, dark: false);
    expect(find.text('开始阅读'), findsOneWidget);
    // 按钮高度必须容得下自己的内容（42 的旧写法就是被裁的根因）
    final buttonSize = tester.getSize(find.byType(FilledButton));
    final labelSize = tester.getSize(find.text('开始阅读'));
    expect(buttonSize.height, greaterThanOrEqualTo(44));
    expect(
      buttonSize.height,
      greaterThan(labelSize.height + 8),
      reason: '按钮高度要留出上下内边距，文字才不会被裁',
    );
    expect(tester.takeException(), isNull);
    await _capture(tester, key, 'v238-hub-button-light.png');
  });

  testWidgets('今日精读卡「开始阅读」按钮 · 深色', (tester) async {
    final key = await _pumpHub(tester, dark: true);
    expect(find.text('开始阅读'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _capture(tester, key, 'v238-hub-button-dark.png');
  });

  testWidgets('系统字号放大到 1.3 也不裁字（用户手机未必是 1.0）', (tester) async {
    final key = await _pumpHub(tester, dark: false, textScale: 1.3);
    expect(find.text('开始阅读'), findsOneWidget);
    final buttonSize = tester.getSize(find.byType(FilledButton));
    final labelSize = tester.getSize(find.text('开始阅读'));
    expect(buttonSize.height, greaterThanOrEqualTo(44));
    expect(buttonSize.height, greaterThan(labelSize.height + 8));
    expect(tester.takeException(), isNull);
    await _capture(tester, key, 'v238-hub-button-scale13.png');
  });
}
