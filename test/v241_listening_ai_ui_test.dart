/// v2.41 AI 转写 UI 行为测试：公开文稿优先 / 无 Key 不请求 / 轻确认才调用 /
/// 进度可取消 / 失败重试(force) / 成功后明确标「AI 转写」/ 缓存直出。
///
/// 不联网、不出声：播放器、公开文稿解析、AI 启动器全部注入假件。
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/input/listening/listening_player_screen.dart';
import 'package:readflow/screens/input/listening/listening_transcript_panel.dart';
import 'package:readflow/services/listening/listening_ai_transcript.dart';
import 'package:readflow/services/listening/listening_catalog.dart';
import 'package:readflow/services/listening/listening_store.dart';
import 'package:readflow/services/listening/listening_transcript.dart';

import 'listening_player_fakes.dart';
import 'listening_transcript_fixture.dart';

ListeningEpisode _ep(String id) => ListeningEpisode(
      id: id,
      sourceId: 'npr_life_kit',
      title: 'How to sleep better',
      audioUrl: 'https://cdn.example.com/$id.mp3',
      link: 'https://example.com/$id',
      summary: '',
    );

/// 一份标了 aiGenerated 的示例转写。
ListeningTranscript _aiTranscript({int count = 8, String prefix = 'AI'}) {
  final ListeningTranscript base = sampleTranscript(count: count, prefix: prefix);
  return ListeningTranscript(
    sentences: base.sentences,
    sourceUrl: 'https://cdn.example.com/ai.mp3',
    fetchedAt: DateTime(2026, 12, 17, 1),
    aiGenerated: true,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await Directory.systemTemp.createTemp('rf_v241_ai_ui_test');
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
    ListeningStudyCache.debugDisableWrites = true;
    ListeningAiTranscriptService.debugDisableWrites = true;
    ListeningTranscriptService.debugDisableWrites = true;
  });

  tearDownAll(() {
    ListeningStudyCache.debugDisableWrites = false;
    ListeningAiTranscriptService.debugDisableWrites = false;
    ListeningTranscriptService.debugDisableWrites = false;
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
    required ListeningEpisode episode,
    ListeningTranscriptResolver? transcript,
    bool? aiConfigured,
    ListeningAiTranscriptStarter? aiStarter,
    ListeningTranscript? aiCached,
    List<ListeningEpisode>? playlist,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        home: ListeningPlayerScreen(
          episode: episode,
          sourceLabel: 'NPR · Life Kit',
          playlist: playlist,
          debugAudio: port,
          debugResolveArtwork: (_) async => null,
          debugResolveTranscript: transcript ??
              (ListeningEpisode e, {bool force = false}) async =>
                  const ListeningTranscriptResult.noTranscript(),
          debugAiConfigured: aiConfigured,
          debugStartAiTranscript: aiStarter,
          debugAiCached: aiCached,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.ensureVisible(find.text('录音稿'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
  }

  testWidgets('无文稿 + 已配 Key：先轻确认（含费用），点击才调用；进度→成功标「AI 转写」', (tester) async {
    final Completer<ListeningAiTranscriptResult> gate =
        Completer<ListeningAiTranscriptResult>();
    int starts = 0;
    final ListeningTranscript ai = _aiTranscript(count: 8);
    final FakeAudioPort port =
        FakeAudioPort(playing: true, duration: const Duration(minutes: 3));
    await pumpPlayer(
      tester,
      port: port,
      episode: _ep('ep-ai-ui-1'),
      aiConfigured: true,
      aiStarter: (
        ListeningEpisode e, {
        required Duration duration,
        required ListeningAiTranscriptCancelToken cancel,
        void Function(ListeningAiTranscriptProgress)? onProgress,
        bool force = false,
      }) async {
        starts++;
        onProgress?.call(const ListeningAiTranscriptProgress(
          stage: ListeningAiTranscriptStage.downloading,
          fraction: 0.5,
        ));
        onProgress?.call(const ListeningAiTranscriptProgress(
          stage: ListeningAiTranscriptStage.transcribing,
          done: 1,
          total: 2,
        ));
        return gate.future;
      },
    );
    expect(tester.takeException(), isNull);
    // 未点击前：不发起任何 AI 请求；显示确认 + 费用说明（不静默扣费）
    expect(starts, 0);
    expect(find.byKey(kTranscriptAiStartKey), findsOneWidget);
    expect(find.textContaining('按用量计费'), findsOneWidget);
    expect(find.textContaining('用 DeepSeek 语音识别转写这一集的音频'), findsOneWidget);
    expect(find.text('AI 转写'), findsNothing);

    await tester.tap(find.byKey(kTranscriptAiStartKey));
    await tester.pump();
    await tester.pump();
    expect(starts, 1);
    expect(find.byKey(kTranscriptAiProgressKey), findsOneWidget);
    expect(find.textContaining('正在 AI 转写'), findsOneWidget);
    expect(find.byKey(kTranscriptAiCancelKey), findsOneWidget);

    gate.complete(ListeningAiTranscriptResult.ok(ai));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('AI 转写'), findsOneWidget, reason: '来源必须明确标 AI 转写');
    expect(find.text('来源公开文稿'), findsNothing);
    expect(find.textContaining('来自本集音频'), findsWidgets);
    expect(find.textContaining('非 AI 生成'), findsNothing);
    expect(find.byKey(kTranscriptActiveKey), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(kTranscriptActiveKey),
        matching: find.text(ai.sentences[0].text),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await port.close();
  });

  testWidgets('无文稿 + 未配 Key：不显示 AI 入口、不调用 starter、仍如实无文稿', (tester) async {
    int starts = 0;
    final FakeAudioPort port = FakeAudioPort(playing: true);
    await pumpPlayer(
      tester,
      port: port,
      episode: _ep('ep-ai-ui-nokey'),
      aiConfigured: false,
      aiStarter: (e,
          {required duration,
          required cancel,
          onProgress,
          bool force = false}) async {
        starts++;
        return const ListeningAiTranscriptResult.failed(
            ListeningAiTranscriptFailure.notConfigured, 'x');
      },
    );
    expect(starts, 0);
    expect(find.byKey(kTranscriptEmptyKey), findsOneWidget);
    expect(find.text('这一集的来源没有公开文稿'), findsOneWidget);
    expect(find.byKey(kTranscriptAiStartKey), findsNothing);
    expect(find.text('AI 转写'), findsNothing);
    expect(tester.takeException(), isNull);
    await port.close();
  });

  testWidgets('公开文稿存在：直接显示公开文稿，绝不出 AI 入口、不调 starter', (tester) async {
    int starts = 0;
    final ListeningTranscript publicTr =
        sampleTranscript(count: 6, prefix: 'Public');
    final FakeAudioPort port = FakeAudioPort(playing: true);
    await pumpPlayer(
      tester,
      port: port,
      episode: _ep('ep-ai-ui-public'),
      aiConfigured: true,
      transcript: (ListeningEpisode e, {bool force = false}) async =>
          ListeningTranscriptResult.ok(publicTr),
      aiStarter: (e,
          {required duration,
          required cancel,
          onProgress,
          bool force = false}) async {
        starts++;
        return ListeningAiTranscriptResult.ok(_aiTranscript());
      },
    );
    expect(starts, 0);
    expect(find.text('来源公开文稿'), findsOneWidget);
    expect(find.text('AI 转写'), findsNothing);
    expect(find.byKey(kTranscriptAiStartKey), findsNothing);
    expect(find.textContaining('非 AI 生成'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(kTranscriptActiveKey),
        matching: find.text(publicTr.sentences[0].text),
      ),
      findsOneWidget,
    );
    await port.close();
  });

  testWidgets('转写中取消：回到轻确认（不写失败）、迟到的成功结果被忽略', (tester) async {
    final Completer<ListeningAiTranscriptResult> gate =
        Completer<ListeningAiTranscriptResult>();
    ListeningAiTranscriptCancelToken? token;
    final FakeAudioPort port = FakeAudioPort(playing: true);
    await pumpPlayer(
      tester,
      port: port,
      episode: _ep('ep-ai-ui-cancel'),
      aiConfigured: true,
      aiStarter: (
        ListeningEpisode e, {
        required Duration duration,
        required ListeningAiTranscriptCancelToken cancel,
        void Function(ListeningAiTranscriptProgress)? onProgress,
        bool force = false,
      }) {
        token = cancel;
        onProgress?.call(const ListeningAiTranscriptProgress(
          stage: ListeningAiTranscriptStage.transcoding,
        ));
        return gate.future;
      },
    );
    await tester.tap(find.byKey(kTranscriptAiStartKey));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(kTranscriptAiProgressKey), findsOneWidget);
    await tester.tap(find.byKey(kTranscriptAiCancelKey));
    await tester.pump();
    await tester.pump();
    expect(token?.isCancelled, isTrue, reason: '取消要通知转写 token（停原生/下载）');
    expect(find.byKey(kTranscriptAiProgressKey), findsNothing);
    expect(find.byKey(kTranscriptAiStartKey), findsOneWidget,
        reason: '取消后回到未开始：可再点');
    expect(find.text('AI 转写'), findsNothing);

    // 迟到的结果不能覆盖（epoch 已作废）
    gate.complete(ListeningAiTranscriptResult.ok(_aiTranscript(count: 4)));
    await tester.pump();
    await tester.pump();
    expect(find.text('AI 转写'), findsNothing);
    expect(find.byKey(kTranscriptActiveKey), findsNothing);
    expect(tester.takeException(), isNull);
    await port.close();
  });

  testWidgets('失败显示人话 + 重试（force）；成功后换「AI 转写」并显示句子', (tester) async {
    final List<bool> forces = <bool>[];
    final ListeningTranscript ai = _aiTranscript(count: 6);
    final FakeAudioPort port = FakeAudioPort(playing: true);
    await pumpPlayer(
      tester,
      port: port,
      episode: _ep('ep-ai-ui-retry'),
      aiConfigured: true,
      aiStarter: (
        ListeningEpisode e, {
        required Duration duration,
        required ListeningAiTranscriptCancelToken cancel,
        void Function(ListeningAiTranscriptProgress)? onProgress,
        bool force = false,
      }) async {
        forces.add(force);
        if (!force) {
          return const ListeningAiTranscriptResult.failed(
            ListeningAiTranscriptFailure.asrFailed,
            '语音识别请求失败，检查网络再试',
          );
        }
        return ListeningAiTranscriptResult.ok(ai);
      },
    );
    await tester.tap(find.byKey(kTranscriptAiStartKey));
    await tester.pump();
    await tester.pump();
    expect(find.text('语音识别请求失败，检查网络再试'), findsOneWidget);
    expect(find.byKey(kTranscriptAiRetryKey), findsOneWidget);
    expect(find.text('AI 转写'), findsNothing);

    await tester.tap(find.byKey(kTranscriptAiRetryKey));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(forces, <bool>[false, true], reason: '重试要绕过 1h 失败冷却');
    expect(find.text('AI 转写'), findsOneWidget);
    expect(find.byKey(kTranscriptActiveKey), findsOneWidget);
    expect(tester.takeException(), isNull);
    await port.close();
  });

  testWidgets('已缓存的 AI 转写：进页直接显示「AI 转写」，不再出现确认按钮', (tester) async {
    int starts = 0;
    final ListeningTranscript ai = _aiTranscript(count: 5, prefix: 'Cached');
    final FakeAudioPort port = FakeAudioPort(playing: true);
    await pumpPlayer(
      tester,
      port: port,
      episode: _ep('ep-ai-ui-cache'),
      aiConfigured: true,
      aiCached: ai,
      aiStarter: (e,
          {required duration,
          required cancel,
          onProgress,
          bool force = false}) async {
        starts++;
        return ListeningAiTranscriptResult.ok(ai);
      },
    );
    expect(starts, 0);
    expect(find.text('AI 转写'), findsOneWidget);
    expect(find.byKey(kTranscriptAiStartKey), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(kTranscriptActiveKey),
        matching: find.text(ai.sentences[0].text),
      ),
      findsOneWidget,
    );
    await port.close();
  });
}
