// 阅读器 v2.39 · 两套皮肤切换（行为测试）
//
// 用户 2026-12-16 拍板：A 全玻璃默认 / B 纸面正文 + 玻璃外壳；在阅读设置里切，
// 立刻生效 + 落 Hive + 重开保留。这里照用户操作顺序点：阅读页 → Aa → 皮肤 →
// 纸张 → 关弹层 → 看正文面/纸色 → 重开页面看还在不在。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/config/v4_theme.dart';
import 'package:readflow/services/reader_settings.dart';
import 'package:readflow/widgets/reader_paper.dart';

import 'reader_v239_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ReaderTestEnv env;

  setUpAll(() async {
    env = await readerTestSetUpAll(tag: 'reader_v239_skin');
  });

  tearDownAll(() async {
    await readerTestTearDownAll(env);
  });

  testWidgets('默认 A 全玻璃；Aa → 切 B 纸面 + 米黄：立刻生效 + 落 Hive + 重开保留',
      (tester) async {
    await pumpReader(tester, env);
    final light = V4Skin.jellyLight;

    // ① 默认 = A 全玻璃：玻璃纸卡在、纸面不在、Scaffold 透明（底是 RfBackdrop）
    expect(find.byKey(const ValueKey<String>('reader-surface-glass')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('reader-surface-paper')),
        findsNothing);
    expect(tester.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor,
        Colors.transparent);

    // ② 点右上 Aa 打开阅读设置 → 皮肤卡两张都在
    await openReaderSettings(tester);
    expect(find.text('阅读设置'), findsOneWidget);
    expect(find.text('皮肤'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('reader-skin-glass')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('reader-skin-paper')),
        findsOneWidget);
    // A 时不显示纸张三色卡（纸色只属于 B）
    expect(find.text('纸张'), findsNothing);

    // ③ 点「纸面正文」→ 纸张三色卡出现 → 选米黄
    await tester.tap(find.byKey(const ValueKey<String>('reader-skin-paper')));
    await tester.pump(const Duration(milliseconds: 160));
    expect(find.text('纸张'), findsOneWidget);
    expect(find.text('纸白'), findsOneWidget);
    expect(find.text('米黄'), findsOneWidget);
    expect(find.text('墨夜'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('reader-paper-beige')));
    await tester.pump(const Duration(milliseconds: 160));

    // ④ 关掉设置弹层 → 正文面已经换成纸面，纸色是米黄
    await closeSheet(tester);
    expect(find.byKey(const ValueKey<String>('reader-surface-paper')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('reader-surface-glass')),
        findsNothing);
    expect(tester.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor,
        paperSurfaceOf(ReaderPaper.beige));
    final title = tester.widget<Text>(find.text('The Quiet Hour'));
    expect(title.style?.color, paperPalette(ReaderPaper.beige, light).ink,
        reason: '标题墨色要跟着纸走（米黄用暖墨色）');

    // ⑤ 落 Hive
    expect(savedSkin(), ReaderSkin.paper);
    expect(savedPaper(), ReaderPaper.beige);

    // ⑥ 重开页面（新 State，不清 Hive）→ 仍然是 B 米黄
    await disposeReader(tester);
    await pumpReader(tester, env, clearSettings: false);
    expect(find.byKey(const ValueKey<String>('reader-surface-paper')),
        findsOneWidget);
    expect(tester.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor,
        paperSurfaceOf(ReaderPaper.beige));

    // 收尾：切回 A，别把 Hive 留给下一个用例（下一个用例独立文件，但保持整洁）
    await disposeReader(tester);
  });
}
