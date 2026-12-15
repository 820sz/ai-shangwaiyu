/// v2.39 材料中心首页（全局）重设计 · 方案预览稿的**出图入口**。
///
/// 拆成五个文件（每个 ≤20,000 字节，提交钩子要求）：
/// - `v239_material_home_preview_data.dart`：假数据 / 日期时间口径 / 字体与主题；
/// - `v239_material_home_preview_daily.dart`：今日精读区块（Hero 卡 + 长按预览）；
/// - `v239_material_home_preview_sections.dart`：找材料 / 方向 / 资源 / 恢复已隐藏；
/// - `v239_material_home_preview_page.dart`：整页骨架 + 紧凑玻璃顶栏；
/// - 本文件：出图；
/// - `v239_material_home_preview_test.dart`：预览用例。
///
/// 出图（393×852@2x，逻辑 393×852 → PNG 786×1704）到
/// `docs/ui-preview/plan/`：首屏与滚动后（紧凑顶栏 + 方向/资源卡），浅 + 深。
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'v239_material_home_preview_data.dart';
import 'v239_material_home_preview_page.dart';

export 'v239_material_home_preview_data.dart' show mhpLoadFonts, mhpLoadIcons;

/// 出 393×852@2x。 [scrolled] 时滚到方向卡/资源卡 + 紧凑顶栏。
Future<void> mhpShoot(
  WidgetTester tester, {
  required bool dark,
  required bool scrolled,
}) async {
  final DateTime now = DateTime.now();
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final GlobalKey key = GlobalKey();
  final String name = 'v239-material-home${scrolled ? '-scrolled' : ''}-'
      '${dark ? 'dark' : 'light'}';
  await tester.pumpWidget(
    RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: mhpTheme(dark),
        builder: (BuildContext context, Widget? child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: true,
            textScaler: TextScaler.noScaling,
          ),
          child: child!,
        ),
        home: MhpHomePage(
          daily: scrolled ? mhpDaily(now).sublist(1) : mhpDaily(now),
          need: kMhpNeed,
          now: now,
          fetchedAt: now.subtract(const Duration(minutes: 12)),
          bookshelfCount: 3,
          libraryCount: 128,
          hiddenCount: scrolled ? 2 : 0,
          initialScrollOffset: scrolled ? 560 : 0,
          onOpenDaily: (_) {},
          onOpenOriginal: (_) {},
          onHideDaily: (_) {},
          onShuffleDaily: () {},
          onOpenNeed: () {},
          onOpenDirection: (_) {},
          onOpenLibrary: () {},
          onOpenBookshelf: () {},
          onRestoreHidden: () {},
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 420));
  final RenderRepaintBoundary b =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final ui.Image img = await b.toImage(pixelRatio: 2);
    final ByteData? data = await img.toByteData(format: ui.ImageByteFormat.png);
    final File f = File('$mhpPlanDir/$name.png');
    f.parent.createSync(recursive: true);
    f.writeAsBytesSync(data!.buffer.asUint8List());
    img.dispose();
  });
}
