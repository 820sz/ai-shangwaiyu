/// v2.40 材料中心首页 · 今日精读「横滑轮播」方案预览图（先给 Lead 确认，再落生产）。
///
/// 出图（393×852@2x → 786×1704）到 `docs/ui-preview/plan/`：
/// - `v240-home-carousel-{light,dark}.png`：第 1 张 + 右侧露第 2 张边；
/// - `v240-home-carousel-page2-{light,dark}.png`：真横滑到第 2 张、计数 `2 / 4`。
library;

import 'package:flutter_test/flutter_test.dart';

import 'v240_material_home_preview_harness.dart';

void main() {
  setUpAll(() async {
    await v240LoadFonts();
    await v240LoadIcons();
  });

  testWidgets('预览 · 轮播第 1 张（浅）', (tester) async {
    await v240ShootCarousel(tester, dark: false, page: 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('预览 · 轮播第 1 张（深）', (tester) async {
    await v240ShootCarousel(tester, dark: true, page: 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('预览 · 横滑到第 2 张（浅）', (tester) async {
    await v240ShootCarousel(tester, dark: false, page: 1);
    expect(find.text('2 / 4'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('预览 · 横滑到第 2 张（深）', (tester) async {
    await v240ShootCarousel(tester, dark: true, page: 1);
    expect(find.text('2 / 4'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
