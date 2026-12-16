// 阅读器 v2.40 · 顶栏随滚动自然收起（行为测试）
//
// 用户 2026-12-16 下午：「划下的时候，上端顶部的 ui 依然挂在那，我要的是顶部 ui
// 会随着内容往下滑自然收起」。
// 这里照用户操作顺序：打开 → 往下滑 → 顶栏滑出且不可点 → 往上滑 → 顶栏回来。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'reader_v239_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ReaderTestEnv env;

  setUpAll(() async {
    env = await readerTestSetUpAll(tag: 'reader_v240_topbar');
  });

  tearDownAll(() async {
    await readerTestTearDownAll(env);
  });

  testWidgets('下滑后顶栏收起且不接收点击；上滑后顶栏回来', (tester) async {
    await pumpReader(tester, env);
    final topbar = find.byKey(const ValueKey<String>('reader-topbar'));
    expect(topbar, findsOneWidget);

    // 初始：顶栏在位（offset = 0，可点）
    expect(tester.widget<AnimatedSlide>(topbar).offset, Offset.zero);
    expect(
      tester
          .widget<IgnorePointer>(find
              .ancestor(of: topbar, matching: find.byType(IgnorePointer))
              .first)
          .ignoring,
      isFalse,
      reason: '初始顶栏应可点',
    );

    final scroll = find.byType(Scrollable).first;
    final pos = tester.state<ScrollableState>(scroll).position;
    expect(pos.maxScrollExtent, greaterThan(120),
        reason: '测试材料要能滚出一段，才能验收起');

    // 往下滑（用户手指上推）：顶栏应收起
    await tester.drag(scroll, const Offset(0, -220));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(pos.pixels, greaterThan(28));
    expect(
      tester.widget<AnimatedSlide>(topbar).offset.dy,
      lessThan(-0.5),
      reason: '下滑后顶栏应向上滑出',
    );
    expect(
      tester
          .widget<IgnorePointer>(find
              .ancestor(of: topbar, matching: find.byType(IgnorePointer))
              .first)
          .ignoring,
      isTrue,
      reason: '收起后的顶栏不能挡住正文点击',
    );
    // 正文确实还在（不是把列表隐藏了）
    expect(find.textContaining('multitasking'), findsWidgets);

    // 往上滑（用户手指下拉）：顶栏回来
    await tester.drag(scroll, const Offset(0, 120));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      tester.widget<AnimatedSlide>(topbar).offset,
      Offset.zero,
      reason: '上滑后顶栏应滑回来',
    );
    expect(
      tester
          .widget<IgnorePointer>(find
              .ancestor(of: topbar, matching: find.byType(IgnorePointer))
              .first)
          .ignoring,
      isFalse,
    );

    await disposeReader(tester);
  });
}
