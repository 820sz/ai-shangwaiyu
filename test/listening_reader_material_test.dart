/// v2.42 听力稿影子材料：纯函数（分段/分块/hash/ref）+ 固化/幂等/隔离/缓存过期。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/services/database.dart';
import 'package:readflow/services/listening/listening_ai_transcript.dart';
import 'package:readflow/services/listening/listening_catalog.dart';
import 'package:readflow/services/listening/listening_reader_material.dart';
import 'package:readflow/services/listening/listening_transcript.dart';
import 'package:readflow/services/material_library.dart';
import 'package:readflow/services/word_frequency.dart';

const List<String> _words = <String>[
  'the', 'of', 'and', 'to', 'a', 'in', 'is', 'it', 'you', 'that',
  'time', 'people', 'water', 'run', 'jump', 'sleep', 'better', 'morning',
  'spoken', 'sentence', 'about', 'feel', 'rested', 'host', 'guest', 'today',
];

ListeningEpisode _ep({
  String id = 'ep-1',
  String sourceId = 'npr_life_kit',
  String title = 'How to sleep better',
  String audioUrl = 'https://cdn.example.com/ep1.mp3',
  String link = 'https://example.com/ep1',
}) =>
    ListeningEpisode(
      id: id,
      sourceId: sourceId,
      title: title,
      audioUrl: audioUrl,
      link: link,
      summary: 'Sleep tips.',
      published: 'Tue, 22 Dec 2026',
      author: 'NPR',
      imageUrl: 'https://img.example.com/ep1.jpg',
    );

List<TranscriptSentence> _plain(int n, {String prefix = 'Line', int words = 4}) {
  final List<TranscriptSentence> out = <TranscriptSentence>[];
  for (int i = 0; i < n; i++) {
    final String body = <String>[
      '$prefix ${i + 1}',
      for (int k = 0; k < words - 2; k++) _words[(i + k) % _words.length],
      'good.',
    ].join(' ');
    final double a = i / n;
    final double b = (i + 1) / n;
    out.add(TranscriptSentence(text: body, startFrac: a, endFrac: b));
  }
  return out;
}

ListeningTranscript _public(int count, {String prefix = 'Public'}) =>
    ListeningTranscript(
      sentences: _plain(count, prefix: prefix),
      sourceUrl: 'https://example.com/transcript',
      fetchedAt: DateTime(2026, 12, 22, 10),
    );

ListeningTranscript _ai(int count, {String prefix = 'Ai'}) => ListeningTranscript(
      sentences: _plain(count, prefix: prefix),
      sourceUrl: 'https://cdn.example.com/ep1.mp3',
      fetchedAt: DateTime(2026, 12, 22, 11),
      aiGenerated: true,
    );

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
    tmp = await Directory.systemTemp.createTemp('rf_listening_reader_material');
    await databaseFactory.setDatabasesPath(tmp.path);
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
    ListeningTranscriptService.debugDisableWrites = true;
    ListeningAiTranscriptService.debugDisableWrites = true;
  });

  setUp(() async {
    await DatabaseService.resetForTest();
    try {
      await databaseFactory.deleteDatabase(p.join(tmp.path, AppConstants.dbName));
    } catch (_) {}
    final box = Hive.box(AppConstants.hiveBoxSettings);
    await box.clear();
  });

  tearDownAll(() async {
    ListeningTranscriptService.debugDisableWrites = false;
    ListeningAiTranscriptService.debugDisableWrites = false;
    try {
      await DatabaseService.resetForTest();
    } catch (_) {}
    try {
      await Hive.close();
    } catch (_) {}
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<void> putPublicCache(String id, ListeningTranscript tr) async {
    final box = Hive.box(AppConstants.hiveBoxSettings);
    final key = ListeningTranscriptService.cacheKeyOf(id);
    await box.put(kListeningTranscriptCacheKey, <String, Object?>{
      key: <String, Object?>{
        'at': tr.fetchedAt.millisecondsSinceEpoch,
        'sourceUrl': tr.sourceUrl,
        'sentences': <Map<String, Object?>>[
          for (final TranscriptSentence s in tr.sentences) s.toMap(),
        ],
      },
    });
  }

  Future<void> putAiCache(String id, ListeningTranscript tr) async {
    final box = Hive.box(AppConstants.hiveBoxSettings);
    final key = ListeningAiTranscriptService.cacheKeyOf(id);
    await box.put(kListeningAiTranscriptCacheKey, <String, Object?>{
      key: <String, Object?>{
        'at': tr.fetchedAt.millisecondsSinceEpoch,
        'audioUrl': tr.sourceUrl,
        'sentences': <Map<String, Object?>>[
          for (final TranscriptSentence s in tr.sentences) s.toMap(),
        ],
      },
    });
  }

  group('纯函数：分段', () {
    test('公开稿按说话人轮次聚合，段首带 speaker，同轮空格连接', () {
      final List<TranscriptSentence> ss = <TranscriptSentence>[
        const TranscriptSentence(
            text: 'Hello there.', speaker: 'HOST', startFrac: 0, endFrac: .1),
        const TranscriptSentence(
            text: 'How are you?', speaker: 'HOST', startFrac: .1, endFrac: .2),
        const TranscriptSentence(
            text: 'Fine.', speaker: 'GUEST', startFrac: .2, endFrac: .3),
        const TranscriptSentence(
            text: 'Thanks.', speaker: 'GUEST', startFrac: .3, endFrac: .4),
      ];
      expect(buildListeningReaderParagraphs(ss), <String>[
        'HOST: Hello there. How are you?',
        'GUEST: Fine. Thanks.',
      ]);
    });

    test('无 speaker：约 3–5 句成段、约 70–110 词、≤520 字符且不丢字', () {
      final List<TranscriptSentence> ss = _plain(7, words: 20);
      final List<String> ps = buildListeningReaderParagraphs(ss);
      expect(ps.length, greaterThanOrEqualTo(2));
      for (final String p in ps) {
        final int words = p.split(RegExp(r'\s+')).length;
        final int sentences =
            RegExp(r'[.!?](?:\s|$)').allMatches('$p ').length;
        expect(p.length, lessThanOrEqualTo(kListeningReaderNoSpeakerMaxChars));
        expect(words, lessThanOrEqualTo(110));
        if (ps.length > 1 && p != ps.last) {
          expect(words, greaterThanOrEqualTo(70));
        }
        expect(sentences, inInclusiveRange(1, 5));
      }
      expect(ps.join(' '), ss.map((s) => s.text).join(' '));
    });

    test('大停顿另起段；每段不超过 600 字符；长 speaker 轮次按句末拆', () {
      final List<TranscriptSentence> gap = <TranscriptSentence>[
        TranscriptSentence(text: 'A ${'word ' * 12}end.', startFrac: 0, endFrac: .05),
        TranscriptSentence(text: 'B ${'word ' * 12}end.', startFrac: .2, endFrac: .25),
        TranscriptSentence(text: 'C ${'word ' * 12}end.', startFrac: .25, endFrac: .3),
      ];
      final List<String> gapPs = buildListeningReaderParagraphs(gap);
      expect(gapPs.first, gap[0].text);
      expect(gapPs.length, greaterThanOrEqualTo(2));

      final String longBody = 'Long sentence ${'detail ' * 40}end.';
      final List<TranscriptSentence> speaker = <TranscriptSentence>[
        TranscriptSentence(text: longBody, speaker: 'HOST', startFrac: 0, endFrac: .2),
        TranscriptSentence(text: longBody, speaker: 'HOST', startFrac: .2, endFrac: .4),
      ];
      final List<String> spPs = buildListeningReaderParagraphs(speaker);
      expect(spPs.length, 2);
      for (final String p in spPs) {
        expect(p.length, lessThanOrEqualTo(kListeningReaderMaxChars));
        expect(p.startsWith('HOST: '), isTrue);
        expect(p.contains(longBody), isTrue);
      }
    });
  });

  group('纯函数：分块 / hash / ref', () {
    test('约 1000–1500 词分块，chunk_index 从 0，段落用空行保留', () {
      final List<String> paras = <String>[
        for (int i = 0; i < 27; i++)
          'Paragraph $i ${List<String>.filled(90, 'word').join(' ')}.',
      ];
      final List<ListeningReaderChunk> chunks =
          chunkListeningReaderParagraphs(paras);
      expect(chunks.length, 2);
      expect(chunks.map((c) => c.index).toList(), <int>[0, 1]);
      for (final ListeningReaderChunk c in chunks) {
        expect(c.title, isNull);
        final int words = c.text.split(RegExp(r'\s+')).length;
        expect(words, inInclusiveRange(1000, 1500));
        expect(c.text, contains('\n\n'));
      }
      expect(chunks.map((c) => c.text).join('\n\n'), paras.join('\n\n'));
    });

    test('hash 稳定；文本变化 hash 变化；ref 可解析 public/ai 与 fetchedAt', () {
      final ListeningTranscript pub = _public(5);
      final ListeningTranscript pub2 = _public(5);
      expect(listeningTranscriptHash(pub), listeningTranscriptHash(pub2));
      final ListeningTranscript changed = _public(5, prefix: 'Changed');
      expect(listeningTranscriptHash(changed), isNot(listeningTranscriptHash(pub)));

      final String ref = buildListeningTranscriptRef(pub);
      expect(ref.startsWith('listening:v1:public:'), isTrue);
      final ListeningTranscriptRefInfo? info = parseListeningTranscriptRef(ref);
      expect(info, isNotNull);
      expect(info!.source, 'public');
      expect(info.aiGenerated, isFalse);
      expect(info.fetchedAt, pub.fetchedAt);
      expect(listeningTranscriptRefMatches(ref, pub), isTrue);
      expect(listeningTranscriptRefMatches(ref, changed), isFalse);
      expect(listeningTranscriptRefMatches('bad', pub), isFalse);
      expect(listeningReaderSourceLabel(ref), '公开文稿');

      final ListeningTranscript ai = _ai(5);
      final String aiRef = buildListeningTranscriptRef(ai);
      expect(aiRef.startsWith('listening:v1:ai:'), isTrue);
      expect(listeningReaderSourceLabel(aiRef), 'AI 转写');
      expect(listeningTranscriptRefMatches(aiRef, ai), isTrue);
      expect(listeningTranscriptRefMatches(ref, ai), isFalse);
    });
  });

  group('服务：固化 / 幂等 / 隔离 / 离线', () {
    test('公开稿固化：字段映射、分析结果、transcript_ref、幂等与隔离', () async {
      final ListeningEpisode ep = _ep();
      final ListeningTranscript tr = _public(18);
      final ListeningReaderMaterialResult r =
          await ListeningReaderMaterialService.ensureMaterial(
        ep,
        sourceLabel: 'NPR · Life Kit',
        transcript: tr,
      );
      expect(r.ok, isTrue);
      expect(r.status, ListeningReaderMaterialStatus.created);
      final int id = r.materialId!;
      final Map<String, Object?>? row = await DatabaseService.getMaterialById(id);
      expect(row, isNotNull);
      expect(row!['kind'], 'podcast');
      expect(row['source'], 'listening');
      expect(row['source_id'], 'npr_life_kit:ep-1');
      expect(row['title'], ep.title);
      expect(row['author'], 'NPR · Life Kit');
      expect(row['url'], ep.link);
      expect(row['cover_url'], ep.imageUrl);
      expect(row['audio_url'], ep.audioUrl);
      expect(row['language'], 'en');
      expect(row['word_count'], greaterThan(0));
      expect(row['est_minutes'], greaterThanOrEqualTo(0));
      expect(row['cefr'], isNotEmpty);
      expect(row['difficulty_json'], isNotEmpty);
      final Map<String, Object?> diff =
          jsonDecode('${row['difficulty_json']}') as Map<String, Object?>;
      expect(diff['word_count'], row['word_count']);
      expect(diff['est_minutes'], row['est_minutes']);
      expect(row['chapters'], greaterThanOrEqualTo(1));
      final String? ref = row['transcript_ref'] as String?;
      expect(ref, startsWith('listening:v1:public:'));
      expect(listeningTranscriptRefMatches(ref, tr), isTrue);

      final List<Map<String, Object?>> chunks =
          await DatabaseService.getMaterialChunks(id);
      expect(chunks, isNotEmpty);
      expect(chunks.first['chunk_index'], 0);
      expect('${chunks.map((c) => c['text']).join('\n\n')}', contains('Public 1'));

      // 第二次：同一条，不再建；传不同稿但未 forceUpdate 仍返回旧 id。
      final ListeningReaderMaterialResult r2 =
          await ListeningReaderMaterialService.ensureMaterial(
        ep,
        transcript: _public(18, prefix: 'New'),
      );
      expect(r2.status, ListeningReaderMaterialStatus.existing);
      expect(r2.materialId, id);
      final db = await DatabaseService.database;
      final List<Map<String, Object?>> rows = await db.query(
        'materials',
        where: 'source = ? AND source_id = ?',
        whereArgs: <Object?>['listening', 'npr_life_kit:ep-1'],
      );
      expect(rows.length, 1);

      // 隔离：不进 shelf / getRecentMaterials，但阅读器仍能按 id 读。
      final int normal = await DatabaseService.upsertMaterial(<String, Object?>{
        'kind': 'article',
        'source': 'manual',
        'source_id': 'normal-1',
        'title': 'Normal article',
      });
      final List<Map<String, Object?>> recent =
          await DatabaseService.getRecentMaterials(limit: 20);
      expect(recent.map((e) => e['id']), contains(normal));
      expect(recent.map((e) => e['id']), isNot(contains(id)));
      final List<ShelfItem> shelf = await MaterialLibrary.shelf(limit: 20);
      expect(shelf.map((e) => e.id), contains(normal));
      expect(shelf.map((e) => e.id), isNot(contains(id)));
      expect(await DatabaseService.getMaterialById(id), isNotNull);

      // 缓存过期/被清后仍可读（正文在 SQLite；不再调用 resolver）。
      final box = Hive.box(AppConstants.hiveBoxSettings);
      await box.delete(kListeningTranscriptCacheKey);
      await box.delete(kListeningAiTranscriptCacheKey);
      bool called = false;
      final ListeningReaderMaterialResult offline =
          await ListeningReaderMaterialService.ensureMaterial(
        ep,
        allowNetwork: false,
        resolver: (ListeningEpisode e, {bool force = false}) async {
          called = true;
          return const ListeningTranscriptResult.noTranscript();
        },
      );
      expect(called, isFalse);
      expect(offline.ok, isTrue);
      expect(offline.materialId, id);
      expect(await DatabaseService.getMaterialChunks(id), isNotEmpty);
    });

    test('缓存选择：公开缓存优先于 AI；公开无缓存用 AI 缓存；无缓存才 resolve', () async {
      final ListeningEpisode epA = _ep(id: 'ep-cache');
      await putPublicCache(epA.id, _public(10, prefix: 'PublicCache'));
      await putAiCache(epA.id, _ai(10, prefix: 'AiCache'));
      bool called = false;
      final ListeningReaderMaterialResult ra =
          await ListeningReaderMaterialService.ensureMaterial(
        epA,
        resolver: (ListeningEpisode e, {bool force = false}) async {
          called = true;
          return const ListeningTranscriptResult.noTranscript();
        },
      );
      expect(ra.ok, isTrue);
      expect(called, isFalse);
      Map<String, Object?> rowA =
          (await DatabaseService.getMaterialById(ra.materialId!))!;
      expect(parseListeningTranscriptRef('${rowA['transcript_ref']}')!.source,
          'public');
      expect((await DatabaseService.getMaterialChunks(ra.materialId!))
          .map((c) => c['text']).join(), contains('PublicCache'));

      // 只有 AI 缓存：不联网直接用 AI 缓存。
      await Hive.box(AppConstants.hiveBoxSettings)
          .delete(kListeningTranscriptCacheKey);
      final ListeningEpisode epB = _ep(id: 'ep-ai-cache');
      await putAiCache(epB.id, _ai(10, prefix: 'AiOnly'));
      bool calledB = false;
      final ListeningReaderMaterialResult rb =
          await ListeningReaderMaterialService.ensureMaterial(
        epB,
        resolver: (ListeningEpisode e, {bool force = false}) async {
          calledB = true;
          return const ListeningTranscriptResult.noTranscript();
        },
      );
      expect(rb.ok, isTrue);
      expect(calledB, isFalse);
      final Map<String, Object?> rowB =
          (await DatabaseService.getMaterialById(rb.materialId!))!;
      expect(parseListeningTranscriptRef('${rowB['transcript_ref']}')!.source,
          'ai');
      expect(rowB['transcript_ref'], startsWith('listening:v1:ai:'));

      // 无缓存 → resolve 一次公开稿。
      final ListeningEpisode epC = _ep(id: 'ep-network');
      int calls = 0;
      final ListeningReaderMaterialResult rc =
          await ListeningReaderMaterialService.ensureMaterial(
        epC,
        resolver: (ListeningEpisode e, {bool force = false}) async {
          calls++;
          return ListeningTranscriptResult.ok(_public(10, prefix: 'Net'));
        },
      );
      expect(rc.ok, isTrue);
      expect(calls, 1);
      final Map<String, Object?> rowC =
          (await DatabaseService.getMaterialById(rc.materialId!))!;
      expect(parseListeningTranscriptRef('${rowC['transcript_ref']}')!.source,
          'public');
    });

    test('无稿：不建材料、不自动 AI、不扣费；AI 缓存仍为空', () async {
      final ListeningEpisode ep = _ep(id: 'ep-none');
      int calls = 0;
      final ListeningReaderMaterialResult r =
          await ListeningReaderMaterialService.ensureMaterial(
        ep,
        resolver: (ListeningEpisode e, {bool force = false}) async {
          calls++;
          return const ListeningTranscriptResult.noTranscript();
        },
      );
      expect(calls, 1);
      expect(r.ok, isFalse);
      expect(r.status, ListeningReaderMaterialStatus.noTranscript);
      expect(r.materialId, isNull);
      expect(await ListeningReaderMaterialService.findExisting(ep), isNull);
      expect(ListeningAiTranscriptService.cached(ep.id), isNull);
      expect(await DatabaseService.getRecentMaterials(limit: 20), isEmpty);
    });

    test('更新：forceUpdate 用新稿重建同一材料，hash/正文变化', () async {
      final ListeningEpisode ep = _ep(id: 'ep-update');
      final ListeningTranscript oldTr = _public(12, prefix: 'Old');
      final ListeningReaderMaterialResult r1 =
          await ListeningReaderMaterialService.ensureMaterial(
        ep,
        transcript: oldTr,
      );
      final int id = r1.materialId!;
      final String oldRef =
          '${(await DatabaseService.getMaterialById(id))!['transcript_ref']}';
      final ListeningTranscript newTr = _public(12, prefix: 'Updated');
      final ListeningReaderMaterialResult r2 =
          await ListeningReaderMaterialService.ensureMaterial(
        ep,
        transcript: newTr,
        forceUpdate: true,
      );
      expect(r2.ok, isTrue);
      expect(r2.status, ListeningReaderMaterialStatus.updated);
      expect(r2.materialId, id);
      final Map<String, Object?> row =
          (await DatabaseService.getMaterialById(id))!;
      final String newRef = '${row['transcript_ref']}';
      expect(newRef, isNot(oldRef));
      expect(listeningTranscriptRefMatches(newRef, newTr), isTrue);
      final String text = (await DatabaseService.getMaterialChunks(id))
          .map((c) => c['text'])
          .join('\n');
      expect(text, contains('Updated'));
      expect(text, isNot(contains('Old 1')));
    });
  });

}
