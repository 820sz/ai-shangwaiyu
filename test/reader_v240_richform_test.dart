// 阅读器 v2.40 · 丰富形式生成提示（行为测试）
//
// 用户 2026-12-16 下午：「工具箱提供的几个工具『丰富形式』这些惦记后也没有系统
// 提示用户『正在生成，请在文章末尾查看』『生成完毕』」。
// 这里按用户操作顺序：工具箱 → 丰富形式 → 选「表格」→ 立刻看到「正在生成」→
// 生成器完成 → 看到「生成完毕」→ 点「查看」真的滚到块。
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/material_blocks.dart' as blocks;

import 'reader_v239_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ReaderTestEnv env;

  setUpAll(() async {
    env = await readerTestSetUpAll(tag: 'reader_v240_richform');
  });

  tearDownAll(() async {
    await readerTestTearDownAll(env);
  });

  testWidgets('选「表格」→ 正在生成提示 → 生成完毕提示 → 查看滚到块', (tester) async {
    final gate = Completer<void>();
    var calls = 0;
    blocks.debugGenerateBlocksOverride = ({
      required int materialId,
      required String text,
      required blocks.MaterialBlockKind kind,
      String? title,
      int chunkIndex = -1,
    }) async {
      calls++;
      await gate.future;
      return blocks.MaterialBlocksResult(
        kind: kind,
        draft: blocks.MaterialBlockDraft(
          kind: kind,
          title: '数据对比',
          data: <String, Object?>{
            'title': '数据对比',
            'columns': <String>['指标', '数值'],
            'rows': <List<String>>[
              <String>['关注度', '12'],
              <String>['完成率', '78%'],
            ],
          },
          chunkIndex: chunkIndex,
          id: 1,
        ),
        note: '按数据整理',
        savedId: 1,
      );
    };
    addTearDown(() => blocks.debugGenerateBlocksOverride = null);

    await pumpReader(tester, env);
    await openReaderToolbox(tester);
    await tester.tap(find.byKey(const ValueKey<String>('reader-console-rich')));
    await settleSheet(tester);
    expect(find.text('丰富阅读形式'), findsOneWidget);

    // 选「表格」→ 弹层关闭 + 立刻出现「正在生成」系统提示
    await tester.tap(find.text('表格'));
    await settleSheet(tester, frames: 2);
    await tester.pump(const Duration(milliseconds: 120));
    expect(calls, 1, reason: '选完形式应发起一次生成');
    expect(find.textContaining('正在生成「表格」'), findsOneWidget,
        reason: '生成开始必须明确告诉用户正在生成、去哪里看');
    expect(find.textContaining('节末尾'), findsOneWidget,
        reason: '多节材料要说明生成到哪一节末尾');

    // 生成器还没回来：块位置应出现等待时间线（不是静默转圈）
    expect(find.textContaining('正在生成'), findsWidgets);

    // 完成 → 「生成完毕」+ 查看动作
    gate.complete();
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
      });
      await tester.pump(const Duration(milliseconds: 80));
      if (find.textContaining('生成完毕').evaluate().isNotEmpty) break;
    }
    expect(find.textContaining('「表格」生成完毕'), findsOneWidget);
    expect(find.text('查看'), findsOneWidget);
    // 等提示条入场动画完成（上一条「正在生成」退场 + 新条进场）
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 80));
    }

    // 点「查看」→ 滚到生成块（位置发生变化）
    final pos = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    final before = pos.pixels;
    await tester.tap(find.text('查看'));
    for (var i = 0; i < 14; i++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
    expect(pos.pixels, isNot(before), reason: '点查看应滚到生成的内容块');

    await disposeReader(tester);
  });
}
