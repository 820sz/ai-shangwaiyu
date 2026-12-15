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
import 'package:readflow/widgets/rf/rf.dart';

/// v2.39 · 材料中心「今日精读」卡主按钮「开始阅读」的**不裁字验收**（浅 + 深 + 字号 1.3）。
///
/// 历史：v2.38 用户 12-14 截图反馈「'开始'按钮文字被裁了一点」，根因是按钮被套在
/// `SizedBox(height: 42)` 里，而主题按钮自身内容更高。v2.39 重设计后主按钮换成
/// `RfPrimaryButton`（固定 46 高、文字 `Flexible + maxLines:1`、按内容居中），
/// 这里钉三件事：① 按钮高度容得下文字；② 系统字号 1.3 不裁字；③ 无布局异常。
/// 真实整页图在 `v239_material_home_render_test.dart`。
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
    // 文字动作（原文链接 / 不感兴趣）是 RfTertiaryButton(TextButton 内核)；
    // flutter_tester 无系统 CJK 字体，按钮文字样式不挂 fontFamily 会变方框。
    textButtonTheme: TextButtonThemeData(
      style: base.textButtonTheme.style?.copyWith(
        textStyle: WidgetStatePropertyAll<TextStyle?>(
          const TextStyle(
            fontFamily: _fontFamily,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ),
  );
}

final DateTime _now = DateTime(2026, 12, 16, 10, 0);

final List<MaterialHubDaily> _daily = <MaterialHubDaily>[
  MaterialHubDaily(
    title: "For Ukraine's Kherson region, a short ceasefire",
    titleCn: '对乌克兰赫尔松地区而言,短暂停火',
    sourceLabel: 'NPR News',
    kind: 'news',
    levelLabel: 'Lv8',
    knownPercent: 74,
    wordCount: 1010,
    estMinutes: 6,
    summarySentences: 2,
    accentLabel: '美音',
    adviceLine: '预计 B1~B2 · 中等',
    estimateNote: '预计难度按来源/类型估算,不是实测认知率 · 开始阅读后按你的词频算真实认知率',
    reason: '公开源最新发布的一篇；符合你的目标:四六级',
    url: 'https://www.npr.org/story/1',
    publishedAt: DateTime(2026, 12, 16, 8, 0),
  ),
];

Future<void> _capture(WidgetTester tester, GlobalKey key, String fileName) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 3);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    Directory('build/ui_real').createSync(recursive: true);
    File('build/ui_real/$fileName').writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

Future<GlobalKey> _pumpHub(
  WidgetTester tester, {
  required bool dark,
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = const Size(393, 852);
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
              now: _now,
              updatedAt: DateTime(2026, 12, 16, 9, 30),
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
    final Size buttonSize = tester.getSize(find.byType(RfPrimaryButton));
    final Size labelSize = tester.getSize(find.text('开始阅读'));
    expect(buttonSize.height, greaterThanOrEqualTo(44));
    expect(
      buttonSize.height,
      greaterThan(labelSize.height + 8),
      reason: '按钮高度要留出上下内边距，文字才不会被裁',
    );
    expect(tester.takeException(), isNull);
    await _capture(tester, key, 'v239-hub-button-light.png');
  });

  testWidgets('今日精读卡「开始阅读」按钮 · 深色', (tester) async {
    final key = await _pumpHub(tester, dark: true);
    expect(find.text('开始阅读'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _capture(tester, key, 'v239-hub-button-dark.png');
  });

  testWidgets('系统字号放大到 1.3 也不裁字（用户手机未必是 1.0）', (tester) async {
    final key = await _pumpHub(tester, dark: false, textScale: 1.3);
    expect(find.text('开始阅读'), findsOneWidget);
    final Size buttonSize = tester.getSize(find.byType(RfPrimaryButton));
    final Size labelSize = tester.getSize(find.text('开始阅读'));
    expect(buttonSize.height, greaterThanOrEqualTo(44));
    expect(buttonSize.height, greaterThan(labelSize.height + 8));
    expect(tester.takeException(), isNull);
    await _capture(tester, key, 'v239-hub-button-scale13.png');
  });
}
