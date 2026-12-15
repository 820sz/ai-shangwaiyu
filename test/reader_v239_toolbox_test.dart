// 阅读器 v2.39 · 工具箱（行为测试）
//
// 用户 2026-12-15：「工具箱是必须要保留的，只是说优化每个阅读器工具的定位、
// 使用方式、交互」。工具箱四组：进度 / 学习 / 阅读设置 / 目录；每一行都
// 必须点得出真实结果（没有"点了没反应"的行）。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'reader_v239_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ReaderTestEnv env;

  setUpAll(() async {
    env = await readerTestSetUpAll(tag: 'reader_v239_toolbox');
  });

  tearDownAll(() async {
    await readerTestTearDownAll(env);
  });

  testWidgets('点工具坞「工具箱」→ 四组都在；字号与行距 / 模型与思考档都能打开',
      (tester) async {
    await pumpReader(tester, env);
    await openReaderToolbox(tester);

    // 标题 + 四组（「工具箱/翻译/追问/收词」工具坞上也有同名标签 → findsWidgets）
    expect(find.text('工具箱'), findsWidgets);
    expect(find.text('学习'), findsOneWidget);
    expect(find.text('阅读设置'), findsOneWidget);
    expect(find.text('继续阅读'), findsOneWidget);
    // 学习三格
    expect(find.text('翻译'), findsWidgets);
    expect(find.text('追问'), findsWidgets);
    expect(find.text('收词'), findsWidgets);
    // 阅读设置四行（含当前值）
    expect(find.text('字号与行距'), findsOneWidget);
    expect(find.textContaining('17 号'), findsOneWidget);
    expect(find.text('模型与思考档'), findsOneWidget);
    expect(find.text('丰富形式'), findsOneWidget);
    expect(find.text('导出 / 听写 / 读完'), findsOneWidget);
    // 目录行：当前第 X 节 / 共 N 节 + 全部 N 节
    expect(find.textContaining('目录 · 当前第'), findsOneWidget);
    expect(find.text('全部 6 节'), findsOneWidget);
    // 进度百分比来自真实滚动（刚打开是 0%）
    expect(
      tester
          .widget<Text>(
              find.byKey(const ValueKey<String>('reader-console-percent')))
          .data,
      '0',
    );

    // 点「字号与行距」→ 阅读设置（皮肤 + 字号行距）
    await tester.tap(find.byKey(const ValueKey<String>('reader-console-settings')));
    await settleSheet(tester);
    expect(find.text('阅读设置'), findsOneWidget);
    expect(find.text('皮肤'), findsOneWidget);
    await closeSheet(tester);

    // 点「模型与思考档」→ 模型面板
    await openReaderToolbox(tester);
    await tester.tap(find.byKey(const ValueKey<String>('reader-console-model')));
    await settleSheet(tester);
    expect(find.text('模型与思考档'), findsOneWidget);
    expect(find.textContaining('翻译、点词、追问都走这里选的模型'), findsOneWidget);
    await closeSheet(tester);

    await disposeReader(tester);
  });

  testWidgets('丰富形式 / 导出·听写·读完 / 目录行 都点得出真实结果', (tester) async {
    await pumpReader(tester, env);

    // 丰富形式 → 选形式弹层
    await openReaderToolbox(tester);
    await tester.tap(find.byKey(const ValueKey<String>('reader-console-rich')));
    await settleSheet(tester);
    expect(find.text('丰富阅读形式'), findsOneWidget);
    await closeSheet(tester);
    expect(find.text('丰富阅读形式'), findsNothing);

    // 导出 / 听写 / 读完 → 材料动作弹层
    await openReaderToolbox(tester);
    await tester.tap(
        find.byKey(const ValueKey<String>('reader-console-material')));
    await settleSheet(tester);
    expect(find.text('材料'), findsOneWidget);
    expect(find.text('导出这篇(Markdown)'), findsOneWidget);
    expect(find.text('听写练习'), findsOneWidget);
    expect(find.text('读完了(进度记 100%)'), findsOneWidget);
    await closeSheet(tester);

    // 目录行 → 完整目录
    await openReaderToolbox(tester);
    await tester.tap(find.byKey(const ValueKey<String>('reader-console-toc')));
    await settleSheet(tester);
    expect(find.text('目录'), findsWidgets);
    expect(find.text('共 6 节'), findsOneWidget);
    await closeSheet(tester);

    // 「继续阅读」= 收起工具箱，留在阅读页（不退出阅读器）
    await openReaderToolbox(tester);
    await tester.tap(find.byKey(const ValueKey<String>('reader-console-continue')));
    await settleSheet(tester, frames: 3);
    expect(find.text('共 6 节'), findsNothing);
    expect(find.text('工具箱'), findsOneWidget, reason: '只剩工具坞的「工具箱」标签');
    expect(find.byKey(const ValueKey<String>('reader-dock-toolbox')),
        findsOneWidget);
    expect(find.text('The Quiet Hour'), findsWidgets);

    await disposeReader(tester);
  });
}
