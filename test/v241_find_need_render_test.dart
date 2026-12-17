/// v2.41 W3 · **真实渲染**（生产组件 + 注入假译名/数据，无网络；390×844@2x）：
/// - `docs/ui-preview/real/v241-find-entry-{light,dark}.png` + `-scale13.png`
/// - `docs/ui-preview/real/v241-need-result-{light,dark}.png` + `-scale13.png` + `-scrolled-light.png`
/// - `docs/ui-preview/real/v241-free-result-{light,dark}.png`（自由搜共用同一 clean 卡）
///
/// 版式断言（真机字号 1.3 不裁字/不溢出）由 `v241Shoot` 的 `takeException` 兜底；
/// 文案/行为见 `v241_need_result_card_test.dart` 与 `need_search_reason_test.dart`。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/screens/input/find_material_screen.dart';
import 'package:readflow/screens/input/free_search_screen.dart';
import 'package:readflow/screens/input/need_search_screen.dart';
import 'package:readflow/widgets/material_result_list.dart';

import 'v241_find_need_harness.dart';

void main() {
  setUpAll(() async {
    await v241LoadFonts();
    await v241LoadIcons();
  });

  setUp(() {
    // 真实渲染不碰网络：无真图结果一律走「无图不占位」的纯文字版式。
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

  Widget free() => FreeSearchScreen(
        initialQuery: 'climate change',
        initialResults: v241FreeResults(),
        debugTitleTranslation: v241Translator(),
      );

  testWidgets('真实渲染 · 找材料入口（浅/深 + 1.3 字号）', (tester) async {
    await v241Shoot(tester, entry(), name: 'v241-find-entry-light', subdir: 'real');
    await v241Shoot(tester, entry(),
        name: 'v241-find-entry-dark', subdir: 'real', dark: true);
    await v241Shoot(tester, entry(),
        name: 'v241-find-entry-scale13', subdir: 'real', textScale: 1.3);
  });

  testWidgets('真实渲染 · 按我的情况找结果（浅/深 + 1.3 字号 + 滚到后面看分隔）', (tester) async {
    await v241Shoot(tester, need(), name: 'v241-need-result-light', subdir: 'real');
    await v241Shoot(tester, need(),
        name: 'v241-need-result-dark', subdir: 'real', dark: true);
    await v241Shoot(tester, need(),
        name: 'v241-need-result-scale13', subdir: 'real', textScale: 1.3);
    await v241Shoot(tester, need(),
        name: 'v241-need-result-scrolled-light', subdir: 'real', scroll: 640);
  });

  testWidgets('真实渲染 · 自由搜共用同一张 clean 结果卡（浅/深）', (tester) async {
    await v241Shoot(tester, free(), name: 'v241-free-result-light', subdir: 'real');
    await v241Shoot(tester, free(),
        name: 'v241-free-result-dark', subdir: 'real', dark: true);
  });
}
