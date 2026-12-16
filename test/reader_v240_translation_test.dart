// 阅读器 v2.40 · 译文整宽卡片（行为测试）
//
// 用户 2026-12-16 下午：「阅读器里的中文翻译的 ui 利用率和布局也挺烂」。
// 验收：译文出现 → 卡片占满正文宽度（不再被左竖列挤窄）→ 15 号左右可读 →
// 头部一行有「中译」+ 追问/重翻小动作（旧「…」弹层菜单不再占一列）。
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/deepseek_api.dart';

import 'reader_v239_harness.dart';

class _LongTranslateApi extends DeepseekApiService {
  int calls = 0;

  @override
  bool get isConfigured => true;

  @override
  Future<TranslateOutcome> translateParagraphsRich(
    List<String> paragraphs, {
    CancelToken? cancelToken,
    Duration receiveTimeout = const Duration(seconds: 45),
  }) async {
    calls++;
    return TranslateOutcome(
      translations: <String>[
        for (final p in paragraphs)
          '这是一段中文译文，用来验证译文卡片按整宽排版：卡片不应再被左侧的'
              '「中译」竖列和右侧菜单列挤窄，中文正文应占满可用宽度、字号够大、'
              '行距舒展，读起来不像一条细长的窄栏。',
      ],
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ReaderTestEnv env;

  setUpAll(() async {
    env = await readerTestSetUpAll(tag: 'reader_v240_translation');
  });

  tearDownAll(() async {
    await readerTestTearDownAll(env);
  });

  testWidgets('点翻译 → 整宽译文卡 + 15 号字 + 头部追问/重翻可用', (tester) async {
    final api = _LongTranslateApi();
    await pumpReader(tester, env, api: api);

    await tester.tap(find.byKey(const ValueKey<String>('reader-dock-translate')));
    for (var i = 0; i < 24; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
      });
      await tester.pump(const Duration(milliseconds: 60));
      if (find.byKey(const ValueKey<String>('reader-translation-0')).evaluate().isNotEmpty) {
        break;
      }
    }
    expect(api.calls, greaterThan(0), reason: '点翻译应真的发起翻译');
    final card = find.byKey(const ValueKey<String>('reader-translation-0'));
    expect(card, findsOneWidget, reason: '第 1 段下方应出现译文卡');
    expect(find.text('中译'), findsWidgets);

    // 整宽：390 宽 − 玻璃卡左右 16×2 − 卡片内边距 18×2 ≈ 322
    final size = tester.getSize(card);
    expect(size.width, greaterThan(300),
        reason: '译文卡应占满正文宽度（实际 ${size.width.toStringAsFixed(1)}）');
    // 高度不能是极窄竖条：中文应换行成多行，卡片宽度/高度比例合理
    expect(size.height, greaterThan(40));

    // 字号：默认 17 号正文下译文 15 号（旧 13.5 偏小）
    final text = tester.widget<Text>(
      find
          .descendant(of: card, matching: find.textContaining('这是一段中文译文'))
          .first,
    );
    expect(text.style?.fontSize, closeTo(15, 0.01));
    expect(text.style?.height, closeTo(1.72, 0.01));

    // 头部小动作：追问 / 重翻（不再有旧「译文操作」弹出菜单）
    expect(find.byTooltip('追问这段'), findsWidgets);
    expect(find.byTooltip('重翻这段'), findsWidgets);
    expect(find.byTooltip('译文操作'), findsNothing,
        reason: '旧「…」菜单不再单独占一列');

    // 点重翻 → 真的重新请求（行为仍在）
    final before = api.calls;
    await tester.tap(find.byTooltip('重翻这段').first);
    for (var i = 0; i < 16; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
      });
      await tester.pump(const Duration(milliseconds: 60));
      if (api.calls > before) break;
    }
    expect(api.calls, greaterThan(before), reason: '点重翻这段应重新发起请求');

    await disposeReader(tester);
  });
}
