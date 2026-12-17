// 模拟机截图用数据种子：在 D:\readflow 下跑
//   flutter test tool/emu_seed_test.dart --no-pub
// 产物：build/emu_seed/readflow.db（带一篇正常带封面文章 + 一篇 NASA 栏目垃圾）
// 再把 db push 到 emulator-5554 的 app databases 目录（见 docs/05-2026-12_整理/BRIEF-v241-qa-release.md）。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/services/database.dart';

const List<String> _quietParas = <String>[
  'For decades the office celebrated the busy generalist: the person who '
      'answers email during a call and edits a deck while replying to a '
      'message. The evidence is unusually consistent. What multitasking '
      'produces is not more output but a thinner, more distracted version of '
      'it, and the cost is paid in working memory.',
  'That is why a quiet hour can feel more productive than a crowded '
      'afternoon. A quiet hour does not mean an empty calendar. It means one '
      'task, one window, and a door that is actually shut. The effort is '
      'simply continuous, and the mind finally has enough room to connect two '
      'ideas that were sitting on opposite sides of the day.',
  'The remedy is unglamorous. Protect one block of the day, close the inbox, '
      'and let attention settle into a single task for ninety minutes at a '
      'stretch. None of this requires heroics. It requires a decision about '
      'what deserves the next hour of your attention, and then protecting it.',
  'Teams that tried it reported fewer, better decisions, and the same amount '
      'of work finished by five o’clock. The habit is hard to start because '
      'the reward arrives late. The first ten minutes feel wasteful; the next '
      'eighty do not. That is why a quiet hour can feel more productive.',
];

const String _junk = 'Multimedia\n\nNASA+\n\nHighlights\n\n5 min read\n\n'
    "NASA's Chandra Confirms Record-Breaking Black Hole Pair\n\narticle\n\n"
    '7 days ago\n\n9 min read\n\n'
    "NASA's IMAP Reveals New Structures at Solar System's Edge\n\narticle\n\n"
    '3 days ago\n\n7 min read\n\narticle\n\nHighlights';

void main() {
  test('seed emulator database', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final String dir = await getDatabasesPath();
    final String dbPath = p.join(dir, AppConstants.dbName);
    final File dbFile = File(dbPath);
    if (dbFile.existsSync()) dbFile.deleteSync();
    await DatabaseService.resetForTest();
    final db = await DatabaseService.database;
    final String now = DateTime.now().toIso8601String();

    Future<int> addMaterial({
      required String sourceId,
      required String title,
      required String? url,
      required String? coverUrl,
      required List<Map<String, Object?>> chunks,
      int wordCount = 0,
    }) async {
      final int id = await db.insert('materials', <String, Object?>{
        'kind': 'article',
        'source': 'seed',
        'source_id': sourceId,
        'title': title,
        'author': 'The Atlantic',
        'url': url,
        'cover_url': coverUrl,
        'language': 'en',
        'word_count': wordCount,
        'cefr': 'C1',
        'est_minutes': 4,
        'chapters': chunks.length,
        'created_at': now,
        'cached_at': now,
      });
      for (var i = 0; i < chunks.length; i++) {
        await db.insert('material_content', <String, Object?>{
          'material_id': id,
          'chunk_index': i,
          'title': chunks[i]['title'],
          'text': chunks[i]['text'],
        });
      }
      return id;
    }

    // 用公开可访问的测试配图（Picsum，稳定返回 1200×675 JPEG）。
    final int goodId = await addMaterial(
      sourceId: 'emu-seed-quiet-hour',
      title: 'The Quiet Hour',
      url: null,
      coverUrl: 'https://picsum.photos/seed/readflow-quiet-hour/1200/675',
      wordCount: 176,
      chunks: <Map<String, Object?>>[
        <String, Object?>{'title': 'The quiet hour', 'text': _quietParas[0]},
        <String, Object?>{'title': 'A practice, not a mood', 'text': _quietParas[1]},
        <String, Object?>{'title': 'The unglamorous remedy', 'text': _quietParas[2]},
        <String, Object?>{'title': 'What you get back', 'text': _quietParas[3]},
      ],
    );
    await db.insert('material_progress', <String, Object?>{
      'material_id': goodId,
      'position': 0,
      'percent': 0.0,
      'minutes': 0,
      'lookups': 0,
      'picked_words': 0,
      'started_at': now,
      'updated_at': now,
    });

    await addMaterial(
      sourceId: 'emu-seed-nasa-plus-highlights',
      title: 'NASA+ Highlights',
      url: 'https://www.nasa.gov/news/',
      coverUrl: null,
      wordCount: 86,
      chunks: <Map<String, Object?>>[
        <String, Object?>{'title': 'Highlights', 'text': _junk},
      ],
    );

    await DatabaseService.resetForTest();
    final Directory outDir = Directory('build/emu_seed')..createSync(recursive: true);
    final File outFile = File(p.join(outDir.path, AppConstants.dbName));
    if (outFile.existsSync()) outFile.deleteSync();
    dbFile.copySync(outFile.path);
    // ignore: avoid_print
    print('EMU_SEED_DB=${outFile.path} bytes=${outFile.lengthSync()}');
  });
}
