/// v2.42 听力稿阅读器适配：来源标签、跳过正文体检/书架、音频续播初始位置。
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/input/material_reader_screen.dart';
import 'package:readflow/services/database.dart';
import 'package:readflow/services/listening/listening_catalog.dart';
import 'package:readflow/services/listening/listening_reader_material.dart';
import 'package:readflow/services/listening/listening_store.dart';
import 'package:readflow/services/listening/listening_transcript.dart';
import 'package:readflow/services/material_content_review.dart';
import 'package:readflow/services/word_frequency.dart';

const List<String> _words = <String>[
  'the', 'of', 'and', 'to', 'a', 'in', 'is', 'it', 'you', 'that',
  'time', 'people', 'water', 'run', 'jump', 'sleep', 'better', 'morning',
  'spoken', 'sentence', 'about', 'feel', 'rested', 'host', 'guest', 'today',
];

ListeningEpisode _ep({String id = 'ep-reader', String sourceId = 'npr_life_kit'}) =>
    ListeningEpisode(
      id: id,
      sourceId: sourceId,
      title: 'A short listening dialogue',
      audioUrl: 'https://cdn.example.com/$id.mp3',
      link: 'https://example.com/$id',
      summary: 'Summary.',
      author: 'NPR',
      imageUrl: 'https://img.example.com/$id.jpg',
    );

/// 12 个短轮次：若走普通正文体检，会被「短段/列表页」规则拦下；
/// 听力来源必须跳过质检照常进入正文（也用来验证 390 宽不溢出）。
ListeningTranscript _shortDialogue({bool ai = false}) {
  final List<String> lines = <String>[
    'Yeah.', 'Right.', 'Okay.', 'Sure.', 'Fine.', 'Good.',
    'Yeah.', 'Right.', 'Okay.', 'Sure.', 'Fine.', 'Good.',
  ];
  final List<TranscriptSentence> ss = <TranscriptSentence>[
    for (int i = 0; i < lines.length; i++)
      TranscriptSentence(
        text: lines[i],
        speaker: ai ? null : (i.isEven ? 'HOST' : 'GUEST'),
        startFrac: i / lines.length,
        endFrac: (i + 1) / lines.length,
      ),
  ];
  return ListeningTranscript(
    sentences: ss,
    sourceUrl: 'https://example.com/transcript',
    fetchedAt: DateTime(2026, 12, 22, 13),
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
    tmp = await Directory.systemTemp.createTemp('rf_listening_reader_ui');
    await databaseFactory.setDatabasesPath(tmp.path);
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
    ListeningTranscriptService.debugDisableWrites = true;
  });

  tearDownAll(() {
    ListeningTranscriptService.debugDisableWrites = false;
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

  Future<void> settle(WidgetTester tester, {int rounds = 40}) async {
    for (int i = 0; i < rounds; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      });
      await tester.pump(const Duration(milliseconds: 80));
      if (find.byKey(const ValueKey<String>('reader-dock-toolbox'))
              .evaluate()
              .isNotEmpty ||
          find.byKey(const ValueKey<String>('reader-content-blocked'))
              .evaluate()
              .isNotEmpty) {
        return;
      }
    }
  }

  Future<void> disposeReader(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    for (int i = 0; i < 6; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 40));
      });
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  Widget launcher(
    int materialId, {
    Widget Function(BuildContext, String, String, Duration)? audioBuilder,
  }) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: Builder(
        builder: (BuildContext ctx) => Scaffold(
          body: Center(
            child: ElevatedButton(
              key: const ValueKey<String>('open-reader'),
              onPressed: () => Navigator.of(ctx).push(
                MaterialPageRoute<void>(
                  builder: (_) => MaterialReaderScreen(
                    materialId: materialId,
                    audioBarBuilder: audioBuilder,
                  ),
                ),
              ),
              child: const Text('open reader'),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> openReader(WidgetTester tester, int materialId,
      {Widget Function(BuildContext, String, String, Duration)? audioBuilder}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(launcher(materialId, audioBuilder: audioBuilder));
    await tester.tap(find.byKey(const ValueKey<String>('open-reader')));
    await tester.pump();
    await settle(tester);
  }

  testWidgets('公开听力稿：听力稿标签+公开文稿+跳质检+无书架星标+退出不问+音频续播位置', (tester) async {
    await resetAll(tester);
    final ListeningEpisode ep = _ep(id: 'ep-public');
    final int id = (await tester.runAsync(() async {
      final ListeningReaderMaterialResult r =
          await ListeningReaderMaterialService.ensureMaterial(
        ep,
        sourceLabel: 'NPR · Life Kit',
        transcript: _shortDialogue(),
      );
      expect(r.ok, isTrue);
      await ListeningStore.saveProgress(
        episode: ep,
        position: const Duration(seconds: 75),
      );
      return r.materialId!;
    }))!;
    // 证明若不跳过体检，这份短轮次稿确实会被普通规则拦下。
    final MaterialContentFinding finding = (await tester.runAsync(() async {
      final chunks = await DatabaseService.getMaterialChunks(id);
      return MaterialContentReview.evaluateChunks(chunks,
          title: ep.title);
    }))!;
    expect(finding.isArticle, isFalse);

    Duration? audioStart;
    await openReader(
      tester,
      id,
      audioBuilder: (BuildContext ctx, String url, String title, Duration start) {
        audioStart = start;
        expect(url, ep.audioUrl);
        expect(title, ep.title);
        return const SizedBox(key: ValueKey<String>('fake-audio-bar'), height: 24);
      },
    );
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey<String>('reader-content-blocked')), findsNothing);
    expect(find.textContaining('READING · 听力稿'), findsOneWidget);
    expect(find.textContaining('READING · 文章'), findsNothing);
    expect(find.textContaining('来自 NPR · Life Kit · 公开文稿'), findsOneWidget);
    expect(find.text('来自 NPR · Life Kit · 公开文稿'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('fake-audio-bar')), findsOneWidget);
    expect(audioStart, const Duration(seconds: 75));
    expect(find.textContaining('HOST: Yeah.'), findsOneWidget);

    // 工具箱：听力稿没有「加入书架」星标；阅读工具箱本身照常。
    await tester.tap(find.byKey(const ValueKey<String>('reader-dock-toolbox')));
    for (int i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.byKey(const ValueKey<String>('reader-console-shelf')), findsNothing);
    await tester.tapAt(const Offset(8, 8));
    for (int i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }

    // 返回：不弹「放进书架/收藏夹」问句，回到启动页。
    await tester.tap(find.byKey(const ValueKey<String>('reader-top-back')));
    for (int i = 0; i < 10; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 40));
      });
      await tester.pump(const Duration(milliseconds: 60));
      if (find.byKey(const ValueKey<String>('open-reader')).evaluate().isNotEmpty) {
        break;
      }
    }
    expect(find.textContaining('这篇要留下吗'), findsNothing);
    expect(find.byKey(const ValueKey<String>('open-reader')), findsOneWidget);
    expect(await tester.runAsync(() => DatabaseService.isOnBookshelf(id)), isFalse);
    await disposeReader(tester);
  });

  testWidgets('AI 听力稿：标「AI 转写」与估算说明；普通文章不会显示听力稿标签/仍可进工具箱书架', (tester) async {
    await resetAll(tester);
    final ListeningEpisode ep = _ep(id: 'ep-ai');
    final int aiId = (await tester.runAsync(() async {
      final ListeningReaderMaterialResult r =
          await ListeningReaderMaterialService.ensureMaterial(
        ep,
        sourceLabel: 'NPR · Life Kit',
        transcript: _shortDialogue(ai: true),
      );
      return r.materialId!;
    }))!;
    await openReader(tester, aiId);
    expect(find.textContaining('READING · 听力稿'), findsOneWidget);
    expect(find.text('来自 NPR · Life Kit · AI 转写 · 时间轴为估算'), findsOneWidget);
    expect(find.text('来自 NPR · Life Kit · 公开文稿'), findsNothing);
    await tester.tap(find.byKey(const ValueKey<String>('reader-dock-toolbox')));
    for (int i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.byKey(const ValueKey<String>('reader-console-shelf')), findsNothing);
    await tester.tapAt(const Offset(8, 8));
    for (int i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    await disposeReader(tester);

    // 普通材料：不走听力特判，仍显示原标题分类且有书架开关。
    final int normalId = (await tester.runAsync(() => DatabaseService.upsertMaterial(
      <String, Object?>{
        'kind': 'article',
        'source': 'manual',
        'source_id': 'normal-reader-test',
        'title': 'A Quiet Hour',
        'author': 'Tester',
        'word_count': 80,
        'cefr': 'B1',
        'est_minutes': 2,
        'difficulty_json': '{"word_count":80,"unique_words":20,"est_minutes":2,'
            '"coverage":0.9,"known_token_ratio":0.9,"new_word_density":2.0,'
            '"cefr":"B1","top_new_words":[]}',
        'chapters': 1,
      },
      chunks: <Map<String, Object?>>[
        <String, Object?>{
          'chunk_index': 0,
          'title': '',
          'text': 'The quiet hour is not an empty calendar. It is one task, one '
              'window, and a door that is actually shut.\n\n'
              'The remedy is unglamorous. Protect one block of the day, close '
              'the inbox, and let attention settle into a single task for '
              'ninety minutes at a stretch.',
        },
      ],
    )))!;
    await openReader(tester, normalId);
    expect(find.textContaining('READING · 文章'), findsOneWidget);
    expect(find.textContaining('READING · 听力稿'), findsNothing);
    expect(find.textContaining('公开文稿'), findsNothing);
    await tester.tap(find.byKey(const ValueKey<String>('reader-dock-toolbox')));
    for (int i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.byKey(const ValueKey<String>('reader-console-shelf')), findsOneWidget);
    await disposeReader(tester);
  });
}
