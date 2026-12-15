import 'package:flutter_test/flutter_test.dart';

import 'v239_material_channel_preview_harness.dart';

/// v2.39 材料中心 · 频道页**方案预览图**（真实 V4Skin / Rf 渲染，不是 AI 生图）。
///
/// 出 4 张必需图（393×852 @2x）到 `docs/ui-preview/plan/`：
/// - `v239-material-channel-discover-{light,dark}.png`：发现 Tab —— 页头随内容
///   滚走的设计、玻璃分段 Tab、子分类胶囊、上次结果 + 已过期/正在更新状态、
///   结果卡的发布时间（今天/昨天/N 天前/MM-DD）与按钮层级；
/// - `v239-material-channel-mine-{light,dark}.png`：我的 Tab —— 频道材料卡
///   （进度条 + 最近更新时间 + 已保存/类型标签）。
/// 另出 4 张补充图：`updated`（更新完成后的状态）、`bottom`（滚到底：迷你玻璃条
/// + 分页 + 继续找更多），用来验收"页头怎么收 / 分页怎么排"。
///
/// 跑法：`tool/lockrun.sh test test/v239_material_channel_preview_test.dart --no-pub`。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await mcpLoadFonts();
    await mcpLoadIcons();
  });

  testWidgets('发现 · 已过期正在更新 · 浅色', (tester) async {
    await mcpShoot(
      tester,
      mcpDiscoverPage(dark: false, state: 'updating'),
      'v239-material-channel-discover-light.png',
      dark: false,
    );
  });

  testWidgets('发现 · 已过期正在更新 · 深色', (tester) async {
    await mcpShoot(
      tester,
      mcpDiscoverPage(dark: true, state: 'updating'),
      'v239-material-channel-discover-dark.png',
      dark: true,
    );
  });

  testWidgets('我的 · 浅色', (tester) async {
    await mcpShoot(
      tester,
      mcpMinePage(dark: false),
      'v239-material-channel-mine-light.png',
      dark: false,
    );
  });

  testWidgets('我的 · 深色', (tester) async {
    await mcpShoot(
      tester,
      mcpMinePage(dark: true),
      'v239-material-channel-mine-dark.png',
      dark: true,
    );
  });

  testWidgets('补充 · 发现 · 已更新 · 浅色', (tester) async {
    await mcpShoot(
      tester,
      mcpDiscoverPage(dark: false, state: 'updated'),
      'v239-material-channel-discover-updated-light.png',
      dark: false,
    );
  });

  testWidgets('补充 · 发现 · 滚到底（迷你玻璃条 + 分页 + 继续找更多）· 浅色', (tester) async {
    await mcpShoot(
      tester,
      mcpDiscoverPage(dark: false, state: 'updated', scrolled: true),
      'v239-material-channel-discover-bottom-light.png',
      dark: false,
    );
  });

  testWidgets('补充 · 发现 · 滚到底 · 深色', (tester) async {
    await mcpShoot(
      tester,
      mcpDiscoverPage(dark: true, state: 'updated', scrolled: true),
      'v239-material-channel-discover-bottom-dark.png',
      dark: true,
    );
  });
}
