/// 阅读器 · 方案 A/B 渲染（v2.40 方案稿，**不是生产页**）。
///
/// 用户 2026-12-15 反馈：上一版 mockup「腻、AI 味」；要「符合软件全局 ui 走向」且
/// 「工具箱必须保留，只是优化每个阅读器工具的定位、使用方式、交互」。
///
/// - A「全玻璃阅读」：淡紫琉璃底 + 玻璃纸正文 + 底部常驻玻璃工具坞；
/// - B「纸面正文 + 玻璃外壳」：安静纸面正文，外壳/工具坞/工具箱用全局玻璃语言。
///
/// 公共渲染件在 `reader_style_preview_harness.dart`；工具箱在
/// `reader_toolbox_preview_test.dart`。出图：`docs/ui-preview/plan/reader-style-*.png`
library;

import 'package:flutter/material.dart' show Size;
import 'package:flutter_test/flutter_test.dart';

import 'reader_style_preview_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await rspLoadFonts();
    await rspLoadIcons();
  });

  testWidgets('阅读器方案 A/B（浅 + 深）', (tester) async {
    tester.view.physicalSize = const Size(393 * 2, 852 * 2);
    tester.view.devicePixelRatio = 2;
    await rspShoot(tester, readerA(dark: false), 'A-light');
    await rspShoot(tester, readerA(dark: true), 'A-dark', dark: true);
    await rspShoot(tester, readerB(dark: false), 'B-light');
    await rspShoot(tester, readerB(dark: true), 'B-dark', dark: true);
  });
}
