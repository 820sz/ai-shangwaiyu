// 阅读器 v2.39 行为测试 · 公共脚手架（不是测试文件、不会被单独跑）。
//
// 为什么单独抽：`MaterialReaderScreen` 是重异步页面（真 sqflite + 真 Hive），
// 每个测试文件只放 1~2 个用例（DESIGN-PITFALLS T6），共用同一套种子/泵页/收尾。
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
import 'package:readflow/services/deepseek_api.dart';
import 'package:readflow/services/reader_settings.dart';

/// 一篇 6 节的外刊（与方案稿同一篇），给行为测试用。
const List<String> kReaderTestParas = <String>[
  'For decades the office celebrated the busy generalist: the person who '
      'answers email during a call and edits a deck while replying to a '
      'message.',
  'The evidence is unusually consistent. What multitasking produces is not '
      'more output but a thinner, more distracted version of it — and the '
      'cost is paid in working memory.',
  'That is why a quiet hour can feel more productive than a crowded '
      'afternoon: the effort is simply continuous.',
  'A quiet hour does not mean an empty calendar. It means one task, one '
      'window, and a door that is actually shut.',
  'The remedy is unglamorous. Protect one block of the day, close the '
      'inbox, and let attention settle into a single task for ninety '
      'minutes at a stretch.',
  'Teams that tried it reported fewer, better decisions — and the same '
      'amount of work finished by five o’clock.',
  'The habit is hard to start because the reward arrives late. The first '
      'ten minutes feel wasteful; the next eighty do not.',
  'None of this requires heroics. It requires a decision about what not '
      'to do next.',
];

const List<String> kReaderTestTitles = <String>[
  'The quiet hour',
  'What multitasking costs',
  'A practice, not a mood',
  'The unglamorous remedy',
  'Making it survive',
  'What you get back',
];

class ReaderTestEnv {
  ReaderTestEnv(this.materialId, this.tmp);

  final int materialId;
  final Directory tmp;
}

/// 初始化 sqflite ffi + 真 Hive + 种一篇 6 节材料（每文件 setUpAll 调一次）。
Future<ReaderTestEnv> readerTestSetUpAll({String tag = 'reader_v239'}) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  final tmp = Directory.systemTemp.createTempSync('readflow_${tag}_');
  Hive.init(tmp.path);
  await Hive.openBox(AppConstants.hiveBoxSettings);
  final dbPath = p.join(await getDatabasesPath(), AppConstants.dbName);
  try {
    await databaseFactory.deleteDatabase(dbPath);
  } catch (_) {}
  await DatabaseService.resetForTest();
  final db = await DatabaseService.database;
  final materialId = await db.insert('materials', <String, Object?>{
    'kind': 'article',
    'source': 'seed',
    'source_id': 'reader-v239-$tag',
    'title': 'The Quiet Hour',
    'author': 'The Atlantic',
    'url': 'https://example.com/quiet-hour',
    'language': 'en',
    'word_count': 930,
    'unique_words': 410,
    'cefr': 'C1',
    'est_minutes': 8,
    'chapters': 6,
    'difficulty_json': '{"word_count":930,"unique_words":410,"new_types":5,'
        '"est_minutes":8,"coverage":0.92,"known_token_ratio":0.92,'
        '"new_word_density":3.2,"cefr":"C1",'
        '"top_new_words":["generalist","multitasking","distracted",'
        '"unglamorous","remedy"]}',
    'created_at': DateTime.now().toIso8601String(),
    'cached_at': DateTime.now().toIso8601String(),
  });
  final chunkTexts = <String>[
    '${kReaderTestParas[0]}\n\n${kReaderTestParas[1]}',
    kReaderTestParas[2],
    '${kReaderTestParas[3]}\n\n${kReaderTestParas[4]}',
    '${kReaderTestParas[5]}\n\n${kReaderTestParas[6]}',
    kReaderTestParas[7],
    '${kReaderTestParas[2]}\n\n${kReaderTestParas[4]}',
  ];
  for (var i = 0; i < chunkTexts.length; i++) {
    await db.insert('material_content', <String, Object?>{
      'material_id': materialId,
      'chunk_index': i,
      'title': kReaderTestTitles[i],
      'text': chunkTexts[i],
    });
  }
  return ReaderTestEnv(materialId, tmp);
}

Future<void> readerTestTearDownAll(ReaderTestEnv env) async {
  try {
    await DatabaseService.resetForTest().timeout(const Duration(seconds: 5));
  } catch (_) {}
  try {
    if (env.tmp.existsSync()) env.tmp.deleteSync(recursive: true);
  } catch (_) {}
}

ThemeData readerTestTheme({required bool dark}) {
  final base = dark ? AppTheme.darkTheme : AppTheme.lightTheme;
  return base.copyWith(
    textTheme: base.textTheme.apply(fontFamily: 'Roboto'),
    primaryTextTheme: base.primaryTextTheme.apply(fontFamily: 'Roboto'),
  );
}

/// 推帧 + 真实 I/O 轮转，直到正文与工具坞出来。
Future<void> settleReader(WidgetTester tester, {int rounds = 24}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 24));
    });
    await tester.pump(const Duration(milliseconds: 80));
    if (find.byKey(const ValueKey<String>('reader-dock-toolbox'))
        .evaluate()
        .isNotEmpty) {
      return;
    }
  }
}

/// 收尾：先卸掉页面（触发退出落盘），再让真实 I/O 完成，避免 pending timer。
Future<void> disposeReader(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump(const Duration(milliseconds: 40));
  }
}

/// 泵起生产阅读页；默认清空 Hive 设置（= 默认皮肤 A 全玻璃）。
Future<void> pumpReader(
  WidgetTester tester,
  ReaderTestEnv env, {
  bool dark = false,
  bool clearSettings = true,
  ReaderSkin? skin,
  ReaderPaper? paper,
  DeepseekApiService? api,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.runAsync(() async {
    final box = Hive.box(AppConstants.hiveBoxSettings);
    if (clearSettings) await box.clear();
    if (skin != null) await box.put(ReaderSettings.keyReaderSkin, skin.name);
    if (paper != null) await box.put(ReaderSettings.keyReaderPaper, paper.name);
    final db = await DatabaseService.database;
    await db.delete('material_progress',
        where: 'material_id = ?', whereArgs: [env.materialId]);
  });
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: readerTestTheme(dark: dark),
    home: MaterialReaderScreen(materialId: env.materialId, translateApi: api),
  ));
  await settleReader(tester);
}

/// 把正文滚到指定比例（会触发进度落库：真实 I/O，必须 runAsync 轮转）。
Future<void> jumpToReaderRatio(WidgetTester tester, double ratio) async {
  final pos =
      tester.state<ScrollableState>(find.byType(Scrollable).first).position;
  pos.jumpTo(pos.maxScrollExtent * ratio);
  await tester.pump(const Duration(milliseconds: 80));
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 40));
    });
    await tester.pump(const Duration(milliseconds: 80));
  }
}

/// 底部弹层展开动画（M3 比旧 400ms 长）推几帧，确保完全展开再断言/截图。
Future<void> settleSheet(WidgetTester tester, {int frames = 4}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 300));
  }
}

Future<void> openReaderToolbox(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey<String>('reader-dock-toolbox')));
  await settleSheet(tester);
}

Future<void> openReaderSettings(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey<String>('reader-top-aa')));
  await settleSheet(tester);
}

/// 点遮罩关掉当前底部弹层（默认 isDismissible:true）。
Future<void> closeSheet(WidgetTester tester) async {
  await tester.tapAt(const Offset(8, 8));
  await settleSheet(tester, frames: 3);
}

/// Hive 里当前保存的皮肤 / 纸张。
ReaderSkin savedSkin() => ReaderSettings.skin();
ReaderPaper savedPaper() => ReaderSettings.paper();
