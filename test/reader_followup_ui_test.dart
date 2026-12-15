// 阅读器 v2.39 · 追问抽屉 / 丰富形式（行为测试）
//
// 覆盖用户 2026-11-08 三条反馈里与工具坞/工具箱重排相关的两条：
// A. 追问抽屉：阅读场景只留「梳理内容」「评价材料」两个快捷提问；
// B. 丰富形式：点击后弹的是"选形式" sheet（不是静默滚到文末），且关闭后
//    阅读位置保持不动。
// 入口改为 v2.39 的真入口：追问 = 工具坞「追问」1 次点击；丰富形式在工具箱里。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'reader_v239_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ReaderTestEnv env;

  setUpAll(() async {
    env = await readerTestSetUpAll(tag: 'reader_v239_followup');
  });

  tearDownAll(() async {
    await readerTestTearDownAll(env);
  });

  testWidgets('A. 工具坞点「追问」→ 抽屉只留「梳理内容」「评价材料」两个快捷提问',
      (tester) async {
    await pumpReader(tester, env);
    await tester.tap(find.byKey(const ValueKey<String>('reader-dock-followup')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 240));
    await tester.pump(const Duration(milliseconds: 240));

    expect(find.text('追问材料'), findsOneWidget);
    expect(find.text('梳理内容'), findsOneWidget);
    expect(find.text('评价材料'), findsOneWidget);
    // 识图场景的常置按钮不应再出现在阅读追问里
    expect(find.text('英英词典'), findsNothing);
    expect(find.text('逐句翻译'), findsNothing);
    expect(find.text('考我一下'), findsNothing);
    await disposeReader(tester);
  });

  testWidgets('B. 工具箱「丰富形式」→ 选形式 sheet，关闭后阅读位置不变', (tester) async {
    await pumpReader(tester, env);
    final pos =
        tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    pos.jumpTo(pos.maxScrollExtent * 0.4);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.pump(const Duration(milliseconds: 80));
    final before = pos.pixels;
    expect(before, greaterThan(0));

    await openReaderToolbox(tester);
    await tester.tap(find.byKey(const ValueKey<String>('reader-console-rich')));
    await settleSheet(tester);

    // sheet 真的弹出来了（不是滚到文末）
    expect(find.text('丰富阅读形式'), findsOneWidget);
    // 阅读位置没有被挪走
    expect((pos.pixels - before).abs(), lessThan(1.0));

    // 关掉 sheet：兜底逻辑也不应该把阅读位置改掉
    await closeSheet(tester);
    expect(find.text('丰富阅读形式'), findsNothing);
    expect((pos.pixels - before).abs(), lessThan(1.0));
    await disposeReader(tester);
  });
}
