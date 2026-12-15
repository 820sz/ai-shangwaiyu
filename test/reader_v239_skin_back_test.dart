// 阅读器 v2.39 · 从 B 纸面切回 A 全玻璃（行为测试，单独一个文件：T6）。
//
// 两套皮肤可来回切：切回 A 后玻璃纸卡回来、纸张记忆保留（下次再切 B 不用重选）。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/config/v4_theme.dart';
import 'package:readflow/services/reader_settings.dart';

import 'reader_v239_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ReaderTestEnv env;

  setUpAll(() async {
    env = await readerTestSetUpAll(tag: 'reader_v239_skin_back');
  });

  tearDownAll(() async {
    await readerTestTearDownAll(env);
  });

  testWidgets('从 B 纸面切回 A 全玻璃：玻璃纸卡回来、B 的纸张记忆保留', (tester) async {
    await pumpReader(tester, env, skin: ReaderSkin.paper, paper: ReaderPaper.beige);
    expect(find.byKey(const ValueKey<String>('reader-surface-paper')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('reader-surface-glass')),
        findsNothing);

    await openReaderSettings(tester);
    // B 皮肤下纸张三色卡可见；点回「全玻璃阅读」
    expect(find.text('纸张'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('reader-skin-glass')));
    await tester.pump(const Duration(milliseconds: 160));
    expect(find.text('纸张'), findsNothing,
        reason: '切回 A 后纸张卡收起（纸色只属于 B）');
    await closeSheet(tester);

    expect(find.byKey(const ValueKey<String>('reader-surface-glass')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('reader-surface-paper')),
        findsNothing);
    expect(tester.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor,
        Colors.transparent);
    final title = tester.widget<Text>(find.text('The Quiet Hour'));
    expect(title.style?.color, V4Skin.jellyLight.ink,
        reason: 'A 全玻璃正文色 = V4Skin.ink');
    // Hive：皮肤回到 glass，纸张记忆还在（下次再切 B 不用重选）
    expect(savedSkin(), ReaderSkin.glass);
    expect(savedPaper(), ReaderPaper.beige);
    await disposeReader(tester);
  });
}
