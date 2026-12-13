/// v2.38 bug 1 行为测试：**能播的音频，播放按钮不能一直转圈**。
///
/// 用户真机截图证据：进度 00:09 / 17:49、已缓冲 01:05，中央还是转圈。
/// 根因：`_loading` 在 `await play()` 之后才复位，而 just_audio 的 `play()`
/// 要到"播完/被暂停"才 resolve —— 音频已经在响，按钮永远在连接中。
///
/// 这里注入假播放器，照用户看的顺序断言：
/// 1. 「已在播 + 仍在缓冲」→ 中央是**暂停**图标，没有转圈，缓冲只在进度条旁写小字；
/// 2. 「载入完成但没在播」→ 中央是**播放**图标；
/// 3. 状态流变成"暂停"后按钮跟着变（不是只看第一帧）；
/// 4. 切集把旧订阅退掉（只留 1 个订阅者，上一集不会覆盖这一集）。
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/input/listening/listening_player_screen.dart';
import 'package:readflow/services/listening/listening_catalog.dart';

import 'listening_player_fakes.dart';

ListeningEpisode _ep(String id) => ListeningEpisode(
      id: id,
      sourceId: 'npr_life_kit',
      title: '第 $id 集',
      audioUrl: 'https://cdn.example.com/$id.mp3',
      summary: '',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await Directory.systemTemp.createTemp('rf_player_state_test');
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
  });

  // 假时钟坑（AGENTS.md）：tearDownAll 不 await Hive.close()，否则挂死
  tearDownAll(() {
    try {
      Hive.close();
    } catch (_) {}
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<void> pumpPlayer(
    WidgetTester tester, {
    required FakeAudioPort port,
    List<ListeningEpisode>? playlist,
    int initialIndex = 0,
  }) async {
    final List<ListeningEpisode> list =
        playlist ?? <ListeningEpisode>[_ep('1')];
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        home: ListeningPlayerScreen(
          episode: list[initialIndex],
          sourceLabel: 'NPR · Life Kit',
          playlist: list,
          initialIndex: initialIndex,
          debugAudio: port,
        ),
      ),
    );
    // load 是异步的（真实播放器也是）；再 pump 两次让流事件/重建跑完
    await tester.pump();
    await tester.pump();
  }

  testWidgets('已在播 + 仍在缓冲：中央是暂停图标，不转圈', (tester) async {
    final FakeAudioPort port = FakeAudioPort(playing: true, buffering: true);
    await pumpPlayer(tester, port: port);
    expect(tester.takeException(), isNull);

    expect(find.byIcon(Icons.pause_rounded), findsOneWidget,
        reason: 'playing == true 时中央必须是暂停图标（用户截图那个 bug）');
    expect(find.byType(CircularProgressIndicator), findsNothing,
        reason: '已经在播就不该还画转圈');
    expect(find.textContaining('缓冲中'), findsOneWidget,
        reason: '缓冲状态只能写在进度条旁的小字里');
    expect(find.textContaining('正在连接音频'), findsNothing);
    // 进度/时长/已缓冲来自假播放器的流
    expect(find.text('00:00'), findsOneWidget);
    expect(find.text('17:49'), findsOneWidget);
    expect(find.textContaining('已缓冲 01:05'), findsOneWidget);

    await port.close();
  });

  testWidgets('还没开始播：中央是播放图标', (tester) async {
    final FakeAudioPort port = FakeAudioPort(playing: false);
    await pumpPlayer(tester, port: port);

    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    expect(find.byIcon(Icons.pause_rounded), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await port.close();
  });

  testWidgets('状态流变成暂停：按钮跟着变（不是只看第一帧）', (tester) async {
    final FakeAudioPort port = FakeAudioPort(playing: true);
    await pumpPlayer(tester, port: port);
    expect(find.byIcon(Icons.pause_rounded), findsOneWidget);

    port.emit(playing: false);
    await tester.pump();
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);

    port.emit(playing: true, buffering: true);
    await tester.pump();
    expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await port.close();
  });

  testWidgets('切集：重新载入并且只留一个状态订阅（旧订阅必须退掉）', (tester) async {
    final FakeAudioPort port = FakeAudioPort(playing: true);
    final List<ListeningEpisode> list = <ListeningEpisode>[
      _ep('1'),
      _ep('2'),
    ];
    await pumpPlayer(tester, port: port, playlist: list);
    expect(port.loadCalls, 1);
    expect(port.stateListeners, 1);

    // 切集：落进度是 fire-and-forget，不需要等真实写盘
    await tester.tap(find.byTooltip('下一集'));
    await tester.pump();
    await tester.pump();

    expect(port.loadCalls, 2, reason: '切集要重新载入这一集');
    expect(port.stateListeners, 1,
        reason: '切集必须取消上一集的订阅，否则上一集的状态会覆盖这一集');
    expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
    expect(find.text('第 2 集'), findsOneWidget);

    await port.close();
  });
}
