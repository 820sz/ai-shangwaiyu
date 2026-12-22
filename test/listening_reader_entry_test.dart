/// v2.42 读稿入口：收藏行/面板按钮的更新确认、无稿引导、离线打开与面板显隐。
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/input/listening/listening_player_screen.dart';
import 'package:readflow/screens/input/listening/listening_read_button.dart';
import 'package:readflow/screens/input/listening/listening_transcript_panel.dart';
import 'package:readflow/services/database.dart';
import 'package:readflow/services/listening/listening_ai_transcript.dart';
import 'package:readflow/services/listening/listening_catalog.dart';
import 'package:readflow/services/listening/listening_reader_material.dart';
import 'package:readflow/services/listening/listening_store.dart';
import 'package:readflow/services/listening/listening_transcript.dart';
import 'package:readflow/services/word_frequency.dart';

import 'listening_player_fakes.dart';
import 'listening_transcript_fixture.dart';

const List<String> _words = <String>[
  'the', 'of', 'and', 'to', 'a', 'in', 'is', 'it', 'you', 'that',
  'time', 'people', 'water', 'run', 'jump', 'sleep', 'better', 'morning',
  'spoken', 'sentence', 'about', 'feel', 'rested', 'host', 'guest', 'today',
];

ListeningEpisode _ep({String id = 'ep-entry', String sourceId = 'npr_life_kit'}) =>
    ListeningEpisode(
      id: id,
      sourceId: sourceId,
      title: 'How to sleep better',
      audioUrl: 'https://cdn.example.com/$id.mp3',
      link: 'https://example.com/$id',
      summary: 'Sleep tips.',
      author: 'NPR',
      imageUrl: 'https://img.example.com/$id.jpg',
    );

ListeningTranscript _tr(String prefix, {bool ai = false}) {
  final List<TranscriptSentence> ss = <TranscriptSentence>[
    for (int i = 0; i < 8; i++)
      TranscriptSentence(
        text: '$prefix ${i + 1}: this is a spoken sentence about how to sleep '
            'better and feel rested in the morning.',
        speaker: ai ? null : (i.isEven ? 'HOST' : 'GUEST'),
        startFrac: i / 8,
        endFrac: (i + 1) / 8,
      ),
  ];
  return ListeningTranscript(
    sentences: ss,
    sourceUrl: ai ? 'https://cdn.example.com/ep-entry.mp3' : 'https://example.com/t',
    fetchedAt: DateTime(2026, 12, 22, 12),
    aiGenerated: ai,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    WordFrequency.debugInject(
      words: _words,
      counts: List<int>.generate(_words.length, (i) => 9000 - i),
    );
    tmp = await Directory.systemTemp.createTemp('rf_listening_reader_entry');
    await databaseFactory.setDatabasesPath(tmp.path);
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
    ListeningTranscriptService.debugDisableWrites = true;
    ListeningStudyCache.debugDisableWrites = true;
  });

  tearDownAll(() {
    ListeningTranscriptService.debugDisableWrites = false;
    ListeningStudyCache.debugDisableWrites = false;
    // 假时钟坑：不 await Hive.close()/resetForTest（真实 I/O 会挂住测试进程）。
    unawaited(DatabaseService.resetForTest().catchError((Object _) {}));
    try {
      Hive.close();
    } catch (_) {}
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<void> resetAll(WidgetTester tester) async {
    await tester.runAsync(() async {
      await DatabaseService.resetForTest();
      try {
        await databaseFactory
            .deleteDatabase(p.join(tmp.path, AppConstants.dbName));
      } catch (_) {}
      await Hive.box(AppConstants.hiveBoxSettings).clear();
    });
  }

  Future<void> settle(
    WidgetTester tester,
    bool Function() done, {
    int rounds = 60,
  }) async {
    for (int i = 0; i < rounds; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      await tester.pump(const Duration(milliseconds: 20));
      if (done()) return;
    }
  }

  Widget button(
    ListeningEpisode ep, {
    ListeningTranscript? initial,
    ListeningTranscriptResolver? resolver,
    VoidCallback? onNeedPlayer,
    required List<int> opened,
  }) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: Center(
          child: ListeningReadButton(
            episode: ep,
            sourceLabel: 'NPR · Life Kit',
            initialTranscript: initial,
            resolver: resolver,
            onNeedPlayer: onNeedPlayer,
            debugOpenMaterial: (BuildContext ctx, int id) async {
              opened.add(id);
            },
          ),
        ),
      ),
    );
  }

  testWidgets('无稿：提示「这集还没有录音稿」+「去播放页」，不建材料、不调 AI', (tester) async {
    await resetAll(tester);
    final ListeningEpisode ep = _ep(id: 'ep-none');
    bool player = false;
    int resolverCalls = 0;
    final List<int> opened = <int>[];
    await tester.pumpWidget(button(
      ep,
      onNeedPlayer: () => player = true,
      opened: opened,
      resolver: (ListeningEpisode e, {bool force = false}) async {
        resolverCalls++;
        return const ListeningTranscriptResult.noTranscript();
      },
    ));
    await tester.tap(find.text('读稿'));
    await settle(tester, () => find.text('这集还没有录音稿').evaluate().isNotEmpty);
    expect(resolverCalls, 1);
    expect(find.text('这集还没有录音稿'), findsOneWidget);
    expect(find.byKey(kListeningReadPlayerKey), findsOneWidget);
    expect(find.textContaining('不会自动扣费'), findsOneWidget);
    expect(opened, isEmpty);
    expect(await tester.runAsync(() => ListeningReaderMaterialService.findExisting(ep)),
        isNull);
    expect(await tester.runAsync(() async {
      final db = await DatabaseService.database;
      final rows = await db.query('materials', where: 'source = ?', whereArgs: <Object?>['listening']);
      return rows.length;
    }), 0);
    expect(ListeningAiTranscriptService.cached(ep.id), isNull);

    await tester.tap(find.byKey(kListeningReadPlayerKey));
    await settle(tester, () => player);
    expect(player, isTrue);
    expect(find.text('这集还没有录音稿'), findsNothing);
  });

  testWidgets('无材料但有公开稿：resolve 一次 → 固化并打开；再次点直接打开旧材料（离线）', (tester) async {
    await resetAll(tester);
    final ListeningEpisode ep = _ep(id: 'ep-new');
    final ListeningTranscript tr = _tr('Fresh');
    int resolverCalls = 0;
    final List<int> opened = <int>[];
    await tester.pumpWidget(button(
      ep,
      opened: opened,
      resolver: (ListeningEpisode e, {bool force = false}) async {
        resolverCalls++;
        return ListeningTranscriptResult.ok(tr);
      },
    ));
    await tester.tap(find.text('读稿'));
    await settle(tester, () => opened.isNotEmpty);
    expect(resolverCalls, 1);
    expect(opened.length, 1);
    final int id = opened.single;
    final Map<String, Object?>? row =
        await tester.runAsync<Map<String, Object?>?>(
            () => DatabaseService.getMaterialById(id));
    expect(row, isNotNull);
    expect(row!['source'], 'listening');
    expect(row['source_id'], 'npr_life_kit:ep-new');
    expect(listeningTranscriptRefMatches('${row['transcript_ref']}', tr), isTrue);
    await settle(tester, () => find.text('读稿').evaluate().isNotEmpty);

    // 第二次：即使 resolver 会失败且断网，也直接打开已有材料，不再 resolve。
    await tester.tap(find.text('读稿'));
    await settle(tester, () => opened.length == 2);
    expect(opened[1], id);
    expect(resolverCalls, 1, reason: '已有影子材料直接打开，不联网');
  });

  testWidgets('已有材料 + 新稿：先问「录音稿有更新」；旧稿保留 / 新稿确认后才重建', (tester) async {
    await resetAll(tester);
    final ListeningEpisode ep = _ep(id: 'ep-update');
    final ListeningTranscript oldTr = _tr('Old');
    final ListeningTranscript newTr = _tr('New', ai: true);
    final int id = (await tester.runAsync(() async {
      final ListeningReaderMaterialResult r =
          await ListeningReaderMaterialService.ensureMaterial(ep,
              sourceLabel: 'NPR · Life Kit', transcript: oldTr);
      return r.materialId!;
    }))!;
    final List<int> opened = <int>[];
    int resolverCalls = 0;
    await tester.pumpWidget(button(
      ep,
      initial: newTr,
      opened: opened,
      resolver: (ListeningEpisode e, {bool force = false}) async {
        resolverCalls++;
        return const ListeningTranscriptResult.noTranscript();
      },
    ));
    await tester.tap(find.text('读稿'));
    await settle(tester, () => find.text('录音稿有更新').evaluate().isNotEmpty);
    expect(find.text('录音稿有更新'), findsOneWidget);
    expect(find.textContaining('旧译文和 AI 笔记可能对不上原文'), findsOneWidget);
    await tester.tap(find.byKey(kListeningReadOldKey));
    await settle(tester, () => opened.isNotEmpty);
    expect(opened.single, id);
    expect(resolverCalls, 0);
    String text = (await tester.runAsync<String>(() async =>
            (await DatabaseService.getMaterialChunks(id))
                .map((c) => c['text']).join('\n'))) ??
        '';
    expect(text, contains('Old'));
    expect(text, isNot(contains('New')));
    await settle(tester, () => find.text('读稿').evaluate().isNotEmpty);

    // 再点：确认「使用新稿」→ 同一 id 重建，标 AI 转写。
    await tester.tap(find.text('读稿'));
    await settle(tester, () => find.text('录音稿有更新').evaluate().isNotEmpty);
    await tester.tap(find.byKey(kListeningReadNewKey));
    await settle(tester, () => opened.length == 2);
    expect(opened[1], id);
    final Map<String, Object?> row = (await tester.runAsync<Map<String, Object?>?>(
        () => DatabaseService.getMaterialById(id)))!;
    expect('${row['transcript_ref']}', startsWith('listening:v1:ai:'));
    expect(listeningTranscriptRefMatches('${row['transcript_ref']}', newTr), isTrue);
    text = (await tester.runAsync<String>(() async =>
            (await DatabaseService.getMaterialChunks(id))
                .map((c) => c['text']).join('\n'))) ??
        '';
    expect(text, contains('New'));
    expect(text, isNot(contains('Old')));
  });

  testWidgets('播放页面板：有稿显示「读稿」，无稿不显示；390 宽不溢出', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final ListeningEpisode ep = _ep(id: 'ep-panel');
    FakeAudioPort port = FakeAudioPort(playing: true);
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: ListeningPlayerScreen(
        episode: ep,
        sourceLabel: 'NPR · Life Kit',
        debugAudio: port,
        debugResolveArtwork: (_) async => null,
        debugResolveTranscript: (ListeningEpisode e, {bool force = false}) async =>
            ListeningTranscriptResult.ok(sampleTranscript(count: 12)),
      ),
    ));
    await tester.pump();
    await tester.pump();
    await tester.ensureVisible(find.text('录音稿'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull);
    expect(find.byKey(kTranscriptReadKey), findsOneWidget);
    expect(find.text('读稿'), findsOneWidget);
    await port.close();

    port = FakeAudioPort(playing: true);
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: ListeningPlayerScreen(
        key: const ValueKey<String>('no-transcript'),
        episode: ep,
        sourceLabel: 'NPR · Life Kit',
        debugAudio: port,
        debugResolveArtwork: (_) async => null,
        debugResolveTranscript: (ListeningEpisode e, {bool force = false}) async =>
            const ListeningTranscriptResult.noTranscript(),
      ),
    ));
    await tester.pump();
    await tester.pump();
    await tester.ensureVisible(find.text('录音稿'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull);
    expect(find.byKey(kTranscriptReadKey), findsNothing);
    await port.close();
  });

}
