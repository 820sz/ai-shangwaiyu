import 'package:flutter_test/flutter_test.dart';

import 'v240_material_direction_preview_harness.dart';

/// v2.40「按方向找」**方案预览图**（真实 V4Skin / Rf 组件 / Noto 字体渲染，
/// 不是 AI 生图；卡片/元信息卡/分段 Tab/范围胶囊/迷你条都直接用生产组件）。
///
/// 出 4 张必需图（393×852 @2x）到 `docs/ui-preview/plan/`：
/// - `v240-direction-discover-{light,dark}.png`：发现 Tab —— 页头（按题材 · 整个方向）
///   + 一句来源说明 + 按方向找定位说明 + 范围胶囊 + 元信息卡（共 N 篇 · 更新于
///   HH:mm / 已更新：N 篇（1 个源未连上）/ 换一批 / 恢复已隐藏）+ 结果卡
///   （中文译名主标题 + 英文原题副题 + 来源 + 发布时间 + 开始读/收藏/更多）；
/// - `v240-direction-mine-{light,dark}.png`：我的 Tab（中文主标题 + 英文副题 +
///   进度 + 最近更新）。
/// 另出 2 张补充图：滚到底（迷你玻璃条 + 页码 + 继续找更多）。
///
/// 跑法：`tool/lockrun.sh test test/v240_material_direction_preview_test.dart --no-pub`。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await mdpLoadFonts();
    await mdpLoadIcons();
  });

  testWidgets('按方向找 · 发现 · 浅色', (tester) async {
    await mdpShoot(
      tester,
      mdpDiscoverPage(dark: false),
      'v240-direction-discover-light.png',
      dark: false,
    );
  });

  testWidgets('按方向找 · 发现 · 深色', (tester) async {
    await mdpShoot(
      tester,
      mdpDiscoverPage(dark: true),
      'v240-direction-discover-dark.png',
      dark: true,
    );
  });

  testWidgets('按方向找 · 我的 · 浅色', (tester) async {
    await mdpShoot(
      tester,
      mdpMinePage(dark: false),
      'v240-direction-mine-light.png',
      dark: false,
    );
  });

  testWidgets('按方向找 · 我的 · 深色', (tester) async {
    await mdpShoot(
      tester,
      mdpMinePage(dark: true),
      'v240-direction-mine-dark.png',
      dark: true,
    );
  });

  testWidgets('补充 · 发现滚到底（迷你条 + 分页 + 继续找更多）· 浅色', (tester) async {
    await mdpShoot(
      tester,
      mdpDiscoverPage(dark: false, bottom: true),
      'v240-direction-discover-bottom-light.png',
      dark: false,
    );
  });

  testWidgets('补充 · 发现滚到底 · 深色', (tester) async {
    await mdpShoot(
      tester,
      mdpDiscoverPage(dark: true, bottom: true),
      'v240-direction-discover-bottom-dark.png',
      dark: true,
    );
  });
}
