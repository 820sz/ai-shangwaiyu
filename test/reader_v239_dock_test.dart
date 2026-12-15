// 阅读器 v2.39 · 底部玻璃工具坞（行为测试）
//
// 用户 2026-12-15：「工具箱必须保留，只是优化每个阅读器工具的定位、使用方式、交互」。
// 工具坞 = 翻译 / 追问 / 收词 / 目录 + 工具箱，全部 1 次点击可达。
// 这里照用户操作顺序点：翻译（出现译文、再点隐藏）→ 目录（弹层、点节跳转）→ 收词。
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/config/v4_theme.dart';
import 'package:readflow/services/deepseek_api.dart';

import 'reader_v239_harness.dart';

/// 假翻译服务：不联网、立即返回每段一句中文译文（用来验证"点翻译真的有译文"）。
class _FakeTranslateApi extends DeepseekApiService {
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
          '译文:${p.length <= 12 ? p : p.substring(0, 12)}…',
      ],
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ReaderTestEnv env;

  setUpAll(() async {
    env = await readerTestSetUpAll(tag: 'reader_v239_dock');
  });

  tearDownAll(() async {
    await readerTestTearDownAll(env);
  });

  testWidgets('工具坞 5 格都在；点「翻译」→ 逐段译文出现（1 次点击），再点隐藏',
      (tester) async {
    final api = _FakeTranslateApi();
    await pumpReader(tester, env, api: api);
    final light = V4Skin.jellyLight;

    for (final key in <String>[
      'reader-dock-translate',
      'reader-dock-followup',
      'reader-dock-picked',
      'reader-dock-toc',
      'reader-dock-toolbox',
    ]) {
      expect(find.byKey(ValueKey<String>(key)), findsOneWidget,
          reason: '工具坞必须有 $key');
    }

    // 点「翻译」：不用先开工具箱，1 次点击就开始翻当前屏
    await tester.tap(find.byKey(const ValueKey<String>('reader-dock-translate')));
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
      });
      await tester.pump(const Duration(milliseconds: 60));
      if (find.text('中译').evaluate().isNotEmpty) break;
    }
    expect(api.calls, greaterThan(0), reason: '点翻译应该真的发起翻译请求');
    expect(find.text('中译'), findsWidgets, reason: '译文要贴在当前段落下面');
    expect(find.textContaining('译文:'), findsWidgets);

    // 翻译格高亮（选中态 = 靛青图标，不再是旧的砖红）
    final activeIcon = tester.widget<Icon>(find.descendant(
      of: find.byKey(const ValueKey<String>('reader-dock-translate')),
      matching: find.byType(Icon),
    ));
    expect(activeIcon.color, light.accent);

    // 再点一次：只隐藏译文（不重翻、不删已翻内容）
    final callsBefore = api.calls;
    await tester.tap(find.byKey(const ValueKey<String>('reader-dock-translate')));
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.text('中译'), findsNothing);
    expect(api.calls, callsBefore, reason: '关掉译文不该再发翻译请求');
    final idleIcon = tester.widget<Icon>(find.descendant(
      of: find.byKey(const ValueKey<String>('reader-dock-translate')),
      matching: find.byType(Icon),
    ));
    expect(idleIcon.color, light.inkSoft);

    await disposeReader(tester);
  });

  testWidgets('点「目录」→ 目录弹层（当前节高亮）→ 点一节真的跳过去', (tester) async {
    await pumpReader(tester, env);
    final pos =
        tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    expect(pos.pixels, 0);

    await tester.tap(find.byKey(const ValueKey<String>('reader-dock-toc')));
    await settleSheet(tester);
    // 工具有「目录」标签 + 弹层标题「目录」→ 至少 2 处
    expect(find.text('目录'), findsWidgets);
    expect(find.text('共 6 节'), findsOneWidget);
    expect(find.text('What multitasking costs'), findsWidgets);

    // 点第 4 节 → 弹层关闭、正文滚过去
    await tester.tap(find.text('The unglamorous remedy').last);
    await settleSheet(tester, frames: 2);
    expect(find.text('共 6 节'), findsNothing, reason: '点完一节目录弹层应关闭');
    expect(pos.pixels, greaterThan(50), reason: '应该跳到那一节的位置');

    // 点「收词」→ 收词袋（还没收词时明确说没有，不是空弹层）
    await tester.tap(find.byKey(const ValueKey<String>('reader-dock-picked')));
    await settleSheet(tester);
    expect(find.text('还没有收词'), findsOneWidget);
    await closeSheet(tester);
    expect(find.text('还没有收词'), findsNothing);

    await disposeReader(tester);
  });
}
