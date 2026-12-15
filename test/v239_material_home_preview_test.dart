/// v2.39 材料中心首页（全局）重设计 · 方案预览图。
///
/// 出图（393×852@2x）到 `docs/ui-preview/plan/`：
/// - `v239-material-home-{light,dark}.png`：首屏（大头部 + 今日精读 Hero 卡 + 找材料 + 方向卡）
/// - `v239-material-home-scrolled-{light,dark}.png`：滚到方向卡/资源卡 + 紧凑玻璃顶栏
///
/// 这张图是**给用户/Lead 确认方案**用的：用真实 V4Skin / Rf 组件 / Noto 字体渲染，
/// 不是 AI 生图；确认前不改生产 UI。公共件在 `v239_material_home_preview_harness.dart`。
library;

import 'package:flutter_test/flutter_test.dart';

import 'v239_material_home_preview_harness.dart';

void main() {
  setUpAll(() async {
    await mhpLoadFonts();
    await mhpLoadIcons();
  });

  testWidgets('预览 · 首屏浅色', (tester) async {
    await mhpShoot(tester, dark: false, scrolled: false);
    expect(tester.takeException(), isNull);
  });

  testWidgets('预览 · 首屏深色', (tester) async {
    await mhpShoot(tester, dark: true, scrolled: false);
    expect(tester.takeException(), isNull);
  });

  testWidgets('预览 · 滚动后浅色（紧凑顶栏 + 方向/资源卡）', (tester) async {
    await mhpShoot(tester, dark: false, scrolled: true);
    expect(tester.takeException(), isNull);
  });

  testWidgets('预览 · 滚动后深色（紧凑顶栏 + 方向/资源卡）', (tester) async {
    await mhpShoot(tester, dark: true, scrolled: true);
    expect(tester.takeException(), isNull);
  });
}
