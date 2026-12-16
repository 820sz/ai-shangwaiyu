/// v2.40 播放页录音稿状态行为：切集不串 / 无文稿如实 / 失败重试 / 全文弹层。
///
/// 不联网、不出声：播放器与文稿解析器都是注入的假件。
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
import 'package:readflow/services/listening/listening_catalog.dart';
import 'package:readflow/services/listening/listening_store.dart';
import 'package:readflow/services/listening/listening_transcript.dart';

import 'listening_player_fakes.dart';
import 'listening_transcript_fixture.dart';

ListeningEpisode _ep(String id) => ListeningEpisode(
      id: id,
      sourceId: 'npr_life_kit',
      title: 'How to sleep better ($id)',
      audioUrl: 'https://cdn.example.com/$id.mp3',
      link: 'https://example.com/$id',
      summary: '',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await Directory.systemTemp.createTemp('rf_player_tr_state_test');
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
    ListeningStudyCache.debugDisableWrites = true;
    ListeningTranscriptService.debugDisableWrites = true;
  });

  tearDownAll(() {
    ListeningStudyCache.debugDisableWrites = false;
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
    required ListeningTranscriptResolver transcript,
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
          debugResolveTranscript: transcript,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Future<void> scrollToTranscript(WidgetTester tester) async {
    await tester.ensureVisible(find.text('录音稿'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  testWidgets('切集：上一集迟到的文稿不串到新集；新集显示自己的文稿', (tester) async {
    final Map<String, Completer<ListeningTranscriptResult>> pending =
        <String, Completer<ListeningTranscriptResult>>{};
    Future<ListeningTranscriptResult> resolver(
      ListeningEpisode e, {
      bool force = false,
    }) {
      final Completer<ListeningTranscriptResult> c =
          Completer<ListeningTranscriptResult>();
      pending[e.id] = c;
      return c.future;
    }

    final List<ListeningEpisode> list = <ListeningEpisode>[
      _ep('ep-a'),
      _ep('ep-b'),
    ];
    final FakeAudioPort port = FakeAudioPort(playing: true);
    await pumpPlayer(
      tester,
      port: port,
      episode: list.first,
      playlist: list,
      transcript: resolver,
    );
    expect(pending.containsKey('ep-a'), isTrue);
    expect(find.text('正在获取这一集的录音稿…'), findsOneWidget);

    // 切到下一集（A 的文稿还在路上）
    await tester.tap(find.byTooltip('下一集'));
    await tester.pump();
    await tester.pump();
    expect(pending.containsKey('ep-b'), isTrue);

    // A 的文稿迟到：不能出现在 B 的录音稿区
    final ListeningTranscript trA2 =
        sampleTranscript(count: 10, prefix: 'Alpha');
    pending['ep-a']!.complete(ListeningTranscriptResult.ok(trA2));
    await tester.pump();
    await tester.pump();
    await scrollToTranscript(tester);
    expect(find.text(trA2.sentences[0].text), findsNothing,
        reason: '上一集迟到的文稿不能盖到新集上（key/epoch）');
    expect(find.byKey(kTranscriptActiveKey), findsNothing);

    // B 自己的文稿到了 → 显示 B 的句子
    final ListeningTranscript trB =
        sampleTranscript(count: 12, prefix: 'Bravo');
    pending['ep-b']!.complete(ListeningTranscriptResult.ok(trB));
    await tester.pump();
    await tester.pump();
    await scrollToTranscript(tester);
    expect(tester.takeException(), isNull);
    expect(find.byKey(kTranscriptActiveKey), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(kTranscriptActiveKey),
        matching: find.text(trB.sentences[0].text),
      ),
      findsOneWidget,
      reason: '新集显示自己的文稿',
    );
    expect(find.text(trA2.sentences[0].text), findsNothing);
    await port.close();
  });

  testWidgets('无公开文稿：如实说「这一集的来源没有公开文稿」，不显示假逐字稿', (tester) async {
    final FakeAudioPort port = FakeAudioPort(playing: true);
    await pumpPlayer(
      tester,
      port: port,
      episode: _ep('ep-none'),
      transcript: (ListeningEpisode e, {bool force = false}) async =>
          const ListeningTranscriptResult.noTranscript(),
    );
    await scrollToTranscript(tester);
    expect(tester.takeException(), isNull);
    expect(find.byKey(kTranscriptEmptyKey), findsOneWidget);
    expect(find.text('这一集的来源没有公开文稿'), findsOneWidget);
    expect(find.textContaining('不会用 AI 文字冒充逐字稿'), findsOneWidget);
    expect(find.byKey(kTranscriptActiveKey), findsNothing);
    expect(find.byKey(kTranscriptRetryKey), findsNothing,
        reason: '没有就是没有：不给"重试"假装能抓出文稿');
    await port.close();
  });

  testWidgets('抓取失败：人话提示 + 重试（force）→ 成功后显示文稿', (tester) async {
    final List<bool> forces = <bool>[];
    final ListeningTranscript tr = sampleTranscript(count: 9);
    Future<ListeningTranscriptResult> resolver(
      ListeningEpisode e, {
      bool force = false,
    }) async {
      forces.add(force);
      if (!force) return const ListeningTranscriptResult.unreachable();
      return ListeningTranscriptResult.ok(tr);
    }

    final FakeAudioPort port = FakeAudioPort(playing: true);
    await pumpPlayer(
      tester,
      port: port,
      episode: _ep('ep-fail'),
      transcript: resolver,
    );
    await scrollToTranscript(tester);
    expect(tester.takeException(), isNull);
    expect(find.byKey(kTranscriptFailedKey), findsOneWidget);
    expect(find.text('没能拿到这一集的录音稿'), findsOneWidget);
    expect(find.byKey(kTranscriptRetryKey), findsOneWidget);

    await tester.tap(find.byKey(kTranscriptRetryKey));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(forces, <bool>[false, true],
        reason: '重试要绕过失败冷却（force: true）');
    expect(find.byKey(kTranscriptFailedKey), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(kTranscriptActiveKey),
        matching: find.text(tr.sentences[0].text),
      ),
      findsOneWidget,
    );
    await port.close();
  });

  testWidgets('全文弹层：头部「全文 · 第 k/N 句」、全部句子可读、点句也跳转', (tester) async {
    final ListeningTranscript tr = sampleTranscript(count: 10);
    const Duration total = Duration(minutes: 3);
    final FakeAudioPort port = FakeAudioPort(playing: true, duration: total);
    await pumpPlayer(
      tester,
      port: port,
      episode: _ep('ep-full'),
      transcript: (ListeningEpisode e, {bool force = false}) async =>
          ListeningTranscriptResult.ok(tr),
    );
    await scrollToTranscript(tester);
    await tester.tap(find.byKey(kTranscriptFullKey));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();

    final Finder sheet = find.byKey(kTranscriptSheetKey);
    expect(sheet, findsOneWidget);
    expect(
      find.descendant(of: sheet, matching: find.text('全文 · 第 1 / 10 句')),
      findsOneWidget,
    );
    // 全文都能看（最后一句也在树里）
    expect(
      find.descendant(of: sheet, matching: find.text(tr.sentences[9].text)),
      findsOneWidget,
    );
    // 弹层里点第 2 句 → seek 到该句起点，头部句号更新
    final Finder second =
        find.descendant(of: sheet, matching: find.text(tr.sentences[1].text));
    await tester.ensureVisible(second);
    await tester.pump();
    await tester.tap(second);
    await tester.pump();
    await tester.pump();
    expect(
      port.lastSeek,
      transcriptSentenceStart(tr.sentences[1], total),
      reason: '弹层里点句同样要 seek',
    );
    expect(
      find.descendant(of: sheet, matching: find.text('全文 · 第 2 / 10 句')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await port.close();
  });
}
