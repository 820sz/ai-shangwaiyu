/// v2.35 B1：播放页**失败态回退** widget 测试（不联网、不出声）。
///
/// 用户反馈的"音频打不开时只有一行 raw exception"要在这里守住：
/// 1. 显示 probe 分类出来的人话原因（不是 `Exception: xxx`）；
/// 2. 「重试」按钮点了不崩（测试里用 debugLoadError 让失败态可复现）；
/// 3. 「用浏览器打开原始音频」点了不崩 —— 测试环境没有 `app/open_url` 通道，
///    必须降级成 SnackBar 提示，而不是抛异常；
/// 4. 有播放列表时页头有「上一集/下一集」，切集不崩。
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/input/listening/listening_player_screen.dart';
import 'package:readflow/services/listening/listening_catalog.dart';

const String _reason = '音频被防盗链拒绝(403):先点「用浏览器打开原始音频」再试';

ListeningEpisode _ep(String id) => ListeningEpisode(
      id: id,
      sourceId: 'npr_life_kit',
      title: '第 $id 集',
      audioUrl: 'https://npr.simplecastaudio.com/$id/default.mp3/$id.mp3',
      summary: '一句话简介',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await Directory.systemTemp.createTemp('rf_player_error_test');
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
  });

  // 注意（AGENTS.md 假时钟坑）：widget 测试跑在假时钟里，**任何 await 真实 I/O
  // 都会永久挂住** —— 所以这里不做 setUp 清库、tearDownAll 不 await Hive.close。
  // 每个用例用到的 Hive 状态都由用例自己在 tester.runAsync 里准备/善后。
  tearDownAll(() {
    try {
      Hive.close(); // 不 await：等它落盘会把测试文件挂死
    } catch (_) {}
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } catch (_) {
      // 临时目录被占用无所谓（系统会回收），不能让收拾现场把测试判失败
    }
  });

  Future<void> pumpPlayer(
    WidgetTester tester, {
    List<ListeningEpisode>? playlist,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        home: ListeningPlayerScreen(
          episode: (playlist ?? <ListeningEpisode>[_ep('1')]).first,
          sourceLabel: 'NPR · Life Kit',
          playlist: playlist,
          debugLoadError: _reason,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('失败态显示人话原因 + 两个可行动按钮', (tester) async {
    await pumpPlayer(tester);
    expect(tester.takeException(), isNull);

    expect(find.text('这一集现在打不开'), findsOneWidget);
    expect(find.textContaining('403'), findsWidgets,
        reason: '要把 probe 的原因显示出来');
    expect(find.text('重试'), findsOneWidget);
    expect(find.text('用浏览器打开原始音频'), findsOneWidget);
    // 不能把 Exception: 前缀直接怼给用户
    expect(find.textContaining('Exception:'), findsNothing);
  });

  testWidgets('点「重试」不崩（仍停在失败态，可继续重试）', (tester) async {
    await pumpPlayer(tester);
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('这一集现在打不开'), findsOneWidget);
  });

  testWidgets('点「用浏览器打开」在无原生通道的测试环境降级成提示，不崩', (tester) async {
    await pumpPlayer(tester);
    // 两个出口按钮在失败卡片里，小屏幕上可能在首屏之外：先滚到可见再点
    final Finder btn = find.text('用浏览器打开原始音频');
    await tester.ensureVisible(btn);
    await tester.pump();
    await tester.tap(btn);
    await tester.pump();
    // 平台通道（app/open_url）的回包走真实事件循环：假时钟里得借 runAsync
    // 让它在真实时间里完成，否则 SnackBar 永远等不到。
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 60));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    expect(find.textContaining('没有可用的浏览器'), findsOneWidget);
  });

  testWidgets('播放列表：有上一集/下一集，切集不崩', (tester) async {
    final List<ListeningEpisode> list = <ListeningEpisode>[
      _ep('1'),
      _ep('2'),
      _ep('3'),
    ];
    await pumpPlayer(tester, playlist: list);

    // 页头工具按钮（错误态里也有同名 pills，用 tooltip 精确定位页头动作）
    expect(find.byTooltip('下一集'), findsOneWidget);
    expect(find.byTooltip('上一集'), findsOneWidget);

    await tester.tap(find.byTooltip('下一集'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // 切到下一集后依旧停在这个 debug 失败态（测试注入的行为）
    expect(find.text('这一集现在打不开'), findsOneWidget);

    // 再点上一集（回到第 1 集）也不崩
    await tester.tap(find.byTooltip('上一集'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('单集（无播放列表）页头动作仍在，但点了也不崩', (tester) async {
    await pumpPlayer(tester);
    expect(find.byTooltip('下一集'), findsOneWidget);
    await tester.tap(find.byTooltip('下一集'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
