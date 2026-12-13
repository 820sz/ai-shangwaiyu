/// v2.38 bug 5 行为测试：**「让 AI 朗读」之后退出听力页面，声音必须停**。
///
/// 用户原话：「选「让 AI 朗读」后退出听力页面，AI 还在读」。
/// 根因：`VoiceService` 是全 App 单例，播放页发起的声音没人停 ——
/// `dispose()` 只暂停了播客播放器。
///
/// 这里注入假语音门面（统计 stop 次数），照用户操作顺序断言：
/// 1. 进页面 → 点「让 AI 朗读」→ 先把播客暂停（同一时刻只能有一个出声）；
/// 2. `pumpWidget` 换掉页面（模拟退出）→ 语音门面收到 stop；
/// 3. 点「暂停」也停 AI 朗读；
/// 4. 切集也停 AI 朗读。
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/input/listening/listening_player_screen.dart';
import 'package:readflow/services/listening/listening_catalog.dart';
import 'package:readflow/services/voice/voice_config.dart';
import 'package:readflow/services/voice/voice_service.dart';

import 'listening_player_fakes.dart';

ListeningEpisode _ep(String id) => ListeningEpisode(
      id: id,
      sourceId: 'npr_life_kit',
      title: '第 $id 集',
      audioUrl: 'https://cdn.example.com/$id.mp3',
      summary: 'Better sleep in five minutes.',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  late FakeVoicePlayer voicePlayer;
  late FakeSystemTts systemTts;
  late VoiceService voice;

  setUpAll(() async {
    tmp = await Directory.systemTemp.createTemp('rf_player_voice_test');
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
  });

  // 假时钟坑（AGENTS.md）：tearDownAll 不 await Hive.close()
  tearDownAll(() {
    try {
      Hive.close();
    } catch (_) {}
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  setUp(() {
    voicePlayer = FakeVoicePlayer();
    systemTts = FakeSystemTts();
    // 只要求"系统发音"档：假后端立刻返回成功，不出声、不联网
    voice = VoiceService(
      config: () => const VoiceConfig(engine: VoiceEngine.system),
      system: systemTts,
      player: voicePlayer,
    );
  });

  Future<void> pumpPlayer(
    WidgetTester tester, {
    required FakeAudioPort port,
    List<ListeningEpisode>? playlist,
  }) async {
    final List<ListeningEpisode> list =
        playlist ?? <ListeningEpisode>[_ep('1')];
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        home: ListeningPlayerScreen(
          episode: list.first,
          sourceLabel: 'NPR · Life Kit',
          playlist: list,
          debugAudio: port,
          debugVoice: voice,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('点「让 AI 朗读」先暂停播客，退出页面时语音被停掉', (tester) async {
    final FakeAudioPort port = FakeAudioPort(playing: true);
    await pumpPlayer(tester, port: port);

    await tester.tap(find.text('让 AI 朗读'));
    await tester.pump();
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(port.pauseCalls, greaterThanOrEqualTo(1),
        reason: 'AI 朗读开始前要先暂停播客（同一时刻只能有一个出声）');
    expect(find.text('停止 AI 朗读'), findsOneWidget,
        reason: '点了之后按钮要变成「停止」，用户才知道能停');
    expect(systemTts.speakCalls + voicePlayer.stopCalls, greaterThan(0));

    // 模拟用户退出页面（路由被替换掉）
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    expect(systemTts.stopCalls, greaterThanOrEqualTo(1),
        reason: '退出页面必须打断系统发音');
    expect(voicePlayer.stopCalls, greaterThanOrEqualTo(1),
        reason: '退出页面必须打断 DeepSeek 语音播放器');

    await port.close();
  });

  testWidgets('点暂停：播客停下，AI 朗读也一起停', (tester) async {
    final FakeAudioPort port = FakeAudioPort(playing: true);
    await pumpPlayer(tester, port: port);

    await tester.tap(find.text('让 AI 朗读'));
    await tester.pump();
    await tester.pump();
    final int stopsAfterRead =
        systemTts.stopCalls + voicePlayer.stopCalls;

    await tester.tap(find.byIcon(Icons.pause_rounded));
    await tester.pump();
    await tester.pump();

    expect(port.pauseCalls, greaterThanOrEqualTo(2),
        reason: 'AI 朗读前暂停一次、点暂停时再停一次');
    expect(
      systemTts.stopCalls + voicePlayer.stopCalls,
      greaterThan(stopsAfterRead),
      reason: '暂停必须同时停掉 AI 朗读，不能一个停了另一个还在响',
    );

    await port.close();
  });

  testWidgets('切集：AI 朗读被打断（不会跟着换到下一集）', (tester) async {
    final FakeAudioPort port = FakeAudioPort(playing: true);
    await pumpPlayer(
      tester,
      port: port,
      playlist: <ListeningEpisode>[_ep('1'), _ep('2')],
    );

    await tester.tap(find.text('让 AI 朗读'));
    await tester.pump();
    await tester.pump();
    final int stopsAfterRead =
        systemTts.stopCalls + voicePlayer.stopCalls;

    await tester.tap(find.byTooltip('下一集'));
    await tester.pump();
    await tester.pump();

    expect(
      systemTts.stopCalls + voicePlayer.stopCalls,
      greaterThan(stopsAfterRead),
      reason: '切集要停掉上一集的 AI 朗读',
    );
    expect(find.text('让 AI 朗读'), findsOneWidget);

    await port.close();
  });
}
