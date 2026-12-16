// 阅读器 v2.39 · 布局验收（390×844）
//
// 验收标准（PLAN-READER-v2.40 §6）：
// - 工具坞只占底部约 68px + 安全区，**正文可视高度 ≥ 屏高 65%**；
// - 工具坞不压字（正文/玻璃卡底边在工具坞顶边之上）；
// - 工具坞 5 格等宽、都在屏内、标签不被裁；
// - 正文列不被挤窄（A 玻璃纸卡内 322px / B 纸面 350px，390 宽下）。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/reader_settings.dart';
import 'package:readflow/widgets/reader_text.dart';

import 'reader_v239_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ReaderTestEnv env;

  setUpAll(() async {
    env = await readerTestSetUpAll(tag: 'reader_v239_layout');
  });

  tearDownAll(() async {
    await readerTestTearDownAll(env);
  });

  testWidgets('A 全玻璃：玻璃纸卡 ≥ 65% 屏高、工具坞不压字、5 格等宽', (tester) async {
    await pumpReader(tester, env);
    const screenH = 844.0;

    final dock = tester.getRect(
        find.byKey(const ValueKey<String>('reader-tool-dock')));
    final card = tester.getRect(
        find.byKey(const ValueKey<String>('reader-surface-glass')));

    // ① 正文可视高度 ≥ 屏高 65%
    expect(card.height, greaterThanOrEqualTo(screenH * 0.65),
        reason: '玻璃纸卡可视高度 ${card.height} 应 ≥ 65% 屏高');
    // ② 工具坞不压字：卡片底边在工具坞顶边之上（留出间隙）
    expect(card.bottom, lessThanOrEqualTo(dock.top + 0.5),
        reason: '正文/玻璃卡不能被工具坞盖住');
    // 工具坞本身在屏内
    expect(dock.bottom, lessThanOrEqualTo(screenH + 0.5));
    expect(dock.height, lessThan(96), reason: '工具坞只占底部约 68px + 外边距');

    // ③ 工具坞 5 格等宽 + 标签完整在屏内
    final keys = <String>[
      'reader-dock-translate',
      'reader-dock-followup',
      'reader-dock-picked',
      'reader-dock-toc',
      'reader-dock-toolbox',
    ];
    final widths = <double>[];
    for (final k in keys) {
      final r = tester.getRect(find.byKey(ValueKey<String>(k)));
      widths.add(r.width);
      expect(r.left, greaterThanOrEqualTo(0));
      expect(r.right, lessThanOrEqualTo(390.5));
      expect(r.top, greaterThanOrEqualTo(dock.top));
      expect(r.bottom, lessThanOrEqualTo(dock.bottom + 0.5));
    }
    for (final w in widths) {
      expect((w - widths.first).abs(), lessThan(1.0),
          reason: '5 格应等宽：$widths');
    }
    for (final label in <String>['翻译', '追问', '收词', '目录', '工具箱']) {
      expect(find.text(label), findsOneWidget);
    }

    // ④ 正文列宽（玻璃纸卡内左右各 18 内边距）
    final passage = tester.getRect(find.byType(TappablePassage).first);
    expect(passage.width, closeTo(390 - 32 - 36, 1.5),
        reason: 'A 皮肤正文列 = 390 - 16*2(卡片外边距) - 18*2(卡内边距)');
    expect(passage.width, greaterThan(315));

    // ⑤ 顶部：返回 / 进度胶囊 / Aa 叠在正文上、都在屏内（v2.40 顶栏是浮层，
    // 卡片从安全区顶开始；首屏正文从顶栏下方开始，不压字）
    final badge = tester.getRect(
        find.byKey(const ValueKey<String>('reader-rail-percent')));
    expect(card.top, lessThanOrEqualTo(badge.top));
    expect(badge.top, lessThan(80));
    expect(find.byKey(const ValueKey<String>('reader-top-back')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('reader-top-aa')), findsOneWidget);
    expect(passage.top, greaterThan(badge.bottom),
        reason: '首屏正文要在顶栏下方开始，不能被顶栏按钮压住');

    await disposeReader(tester);
  });

  testWidgets('B 纸面：文字不压工具坞（滚到底也能读到最后一段全貌）', (tester) async {
    await pumpReader(tester, env, skin: ReaderSkin.paper, paper: ReaderPaper.white);
    expect(find.byKey(const ValueKey<String>('reader-surface-paper')),
        findsOneWidget);

    final dock =
        tester.getRect(find.byKey(const ValueKey<String>('reader-tool-dock')));
    // 纸面正文列 = 390 - 20*2 = 350（比旧 C 的 354 只窄 4px，给纸面留边）
    final passage = tester.getRect(find.byType(TappablePassage).first);
    expect(passage.width, closeTo(350, 1.5));

    // 滚到底：最后一段的底边在工具坞顶边之上（底部留白 ≥ 工具坞高度）
    await jumpToReaderRatio(tester, 1.0);
    final passages = find.byType(TappablePassage);
    final last = tester.getRect(passages.last);
    expect(last.bottom, lessThanOrEqualTo(dock.top + 0.5),
        reason: '滚到底时最后一段不能被工具坞盖住（底部留白要够）');

    await disposeReader(tester);
  });
}
