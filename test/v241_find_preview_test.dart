/// v2.41 W3 · 方案预览（先给 Lead 看，再落生产）：
/// - `docs/ui-preview/plan/v241-find-entry-{light,dark}.png`：找材料入口清爽版
///   （RfPage + 两张上下全宽大卡：完整「按我的情况找」不截断；无 chips/上次搜过/
///   基线盒/底部解释；最近搜过单行横滑；上次结果一行）；
/// - `docs/ui-preview/plan/v241-need-result-{light,dark}.png`：按我的情况找结果页
///   （条件压成 1–2 行摘要；结果卡：中文主标题+英文副题、无 DeepSeek 搜索/覆盖率/
///   权威度/i+1/「为什么推:」、卡间 12px、理由一句人话；首屏主要面积给结果）。
///
/// 出图走**生产组件** + 注入假 translator / 真形状数据（`v241_find_need_harness.dart`）。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/screens/input/find_material_screen.dart';
import 'package:readflow/screens/input/need_search_screen.dart';
import 'package:readflow/widgets/material_result_list.dart';

import 'v241_find_need_harness.dart';

void main() {
  setUpAll(() async {
    await v241LoadFonts();
    await v241LoadIcons();
  });

  setUp(() {
    // 渲染/预览不碰网络：封面懒加载一律当作"没抓到"（无图 → 纯文字版式）。
    MaterialCoverProbeCache.debugOverride = (_) async => null;
  });

  tearDown(MaterialCoverProbeCache.debugReset);

  FindMaterialScreen entry() => FindMaterialScreen(
        initialContext: v241NeedContext(),
        initialHistory: const <String>[
          '原子习惯',
          '写作这回事',
          'climate change',
          '四六级真题',
        ],
        initialLastRun: FindMaterialLastRun(
          count: 6,
          updatedAt: DateTime.now().subtract(const Duration(minutes: 2)),
        ),
      );

  Widget need() => NeedSearchScreen(
        initialContext: v241NeedContext(),
        initialResults: v241NeedResults(),
        debugTitleTranslation: v241Translator(),
      );

  testWidgets('方案预览 · 找材料入口（浅）', (tester) async {
    await v241Shoot(tester, entry(), name: 'v241-find-entry-light');
  });

  testWidgets('方案预览 · 找材料入口（深）', (tester) async {
    await v241Shoot(tester, entry(), name: 'v241-find-entry-dark', dark: true);
  });

  testWidgets('方案预览 · 按我的情况找结果（浅）', (tester) async {
    await v241Shoot(tester, need(), name: 'v241-need-result-light');
  });

  testWidgets('方案预览 · 按我的情况找结果（深）', (tester) async {
    await v241Shoot(tester, need(), name: 'v241-need-result-dark', dark: true);
  });
}
