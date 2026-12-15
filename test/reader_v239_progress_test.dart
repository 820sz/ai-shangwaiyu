// 阅读器 v2.39 · 进度胶囊（行为测试）
//
// 点顶部右侧 % 胶囊 → 小菜单「回到顶部 / 跳到底部」；平滑滚动后进度照常更新
// 并落库（未读完最多 99%，100% 只留给"读完了"）。胶囊 key 沿用 reader-rail-percent。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/database.dart';

import 'reader_v239_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ReaderTestEnv env;

  setUpAll(() async {
    env = await readerTestSetUpAll(tag: 'reader_v239_progress');
  });

  tearDownAll(() async {
    await readerTestTearDownAll(env);
  });

  testWidgets('% 胶囊菜单：跳到底部 / 回到顶部 都生效，进度是真值', (tester) async {
    await pumpReader(tester, env);
    final pos =
        tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    expect(pos.maxScrollExtent, greaterThan(100));

    Text badge() => tester.widget<Text>(
          find.byKey(const ValueKey<String>('reader-rail-percent')),
        );
    expect(badge().data, '0%');

    /// 等滚动动画停到终点（ListView.builder 的 maxScrollExtent 是估算值，
    /// 滚到末段后会被修正；所以用"多推几帧直到稳定"而不是断言旧 max）。
    Future<void> settleScroll() async {
      for (var i = 0; i < 24; i++) {
        await tester.pump(const Duration(milliseconds: 80));
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 25));
        });
      }
    }

    // 点 % 胶囊 → 小菜单
    await tester.tap(find.byKey(const ValueKey<String>('reader-rail-percent')));
    await settleSheet(tester);
    expect(find.text('回到顶部'), findsOneWidget);
    expect(find.text('跳到底部'), findsOneWidget);

    // 跳到底部：停到底、进度显示 99%（未点"读完了"前最多 99%）
    await tester.tap(find.text('跳到底部'));
    await settleScroll();
    expect(pos.pixels, closeTo(pos.maxScrollExtent, 2.0),
        reason: '跳到底部应停在列表末尾');
    expect(pos.maxScrollExtent, greaterThan(500));
    expect(badge().data, '99%', reason: '未点"读完了"前最多 99%');

    // 再开菜单 → 回到顶部
    await tester.tap(find.byKey(const ValueKey<String>('reader-rail-percent')));
    await settleSheet(tester);
    await tester.tap(find.text('回到顶部'));
    await settleScroll();
    expect(pos.pixels, lessThan(2.0));
    expect(badge().data, '0%');

    // 滚到底时进度真的落过库（percent 在 0~99 之间，不是旧实现的 0/100 跳变）
    final rows = await tester.runAsync(() async {
      final d = await DatabaseService.database;
      return d.query('material_progress',
          where: 'material_id = ?', whereArgs: [env.materialId]);
    });
    expect(rows, isNotNull);
    expect(rows!, isNotEmpty, reason: '滚动后应写入 material_progress');
    final pct = (rows.first['percent'] as num?)?.toDouble() ?? -1;
    expect(pct, inInclusiveRange(0, 99.5));
    await disposeReader(tester);
  });
}
