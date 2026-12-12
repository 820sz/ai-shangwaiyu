// v2.31 de-slop 批1 · 真实渲染验收图(我的首页 / 助理首页)。
//
// 用途:批1 只做"减法"(删说明灰字、把小字抬到 12px),所以验收必须看**真截屏**,
// 不能只看 diff。这里渲染真实生产屏(`ProfileHomeScreen` / `TutorHomeScreen`),
// 建一份最小数据集(7 天日志 + 2 条任务 + 20 个生词),不再是骨架屏。
//
// 产物(390×844 @3x,同时写 build/ui_real 与 docs/ui-preview/real):
//   v231-deslop-mine.png       我的首页(浅色)
//   v231-deslop-assistant.png  助理首页(浅色)
//
// 跑法:`bash tool/lockrun.sh test test/v231_deslop_render_test.dart --no-pub`

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/models/learning_record.dart';
import 'package:readflow/models/vocabulary.dart';
import 'package:readflow/providers/bookmark_provider.dart';
import 'package:readflow/providers/stats_provider.dart';
import 'package:readflow/providers/vocab_provider.dart';
import 'package:readflow/screens/profile/profile_home.dart';
import 'package:readflow/screens/tutor/tutor_home.dart';
import 'package:readflow/services/database.dart';
import 'package:readflow/services/tutor_engine.dart';
import 'package:readflow/services/tutor_snapshot.dart';

const String _ff = 'PreviewCJK';

Future<void> _loadFont() async {
  for (final String path in <String>[
    r'C:\Windows\Fonts\NotoSansSC-VF.ttf',
    r'C:\Windows\Fonts\Deng.ttf',
  ]) {
    final File f = File(path);
    if (!f.existsSync()) continue;
    for (final String family in <String>[
      'Roboto',
      _ff,
      'monospace',
      'Noto Sans',
      'Noto Sans SC',
      'sans-serif',
    ]) {
      final Future<ByteData> bytes =
          Future<ByteData>.value(ByteData.sublistView(f.readAsBytesSync()));
      await (FontLoader(family)..addFont(bytes)).load();
    }
    for (final String lp in <String>[
      r'C:\Windows\Fonts\segoeui.ttf',
      r'C:\Windows\Fonts\arial.ttf',
    ]) {
      final File lf = File(lp);
      if (!lf.existsSync()) continue;
      final String family = lp.contains('segoeui') ? 'Segoe UI' : 'Arial';
      final Future<ByteData> bytes =
          Future<ByteData>.value(ByteData.sublistView(lf.readAsBytesSync()));
      await (FontLoader(family)..addFont(bytes)).load();
    }
    return;
  }
}

Future<void> _loadIcons() async {
  for (final String path in <String>[
    r'D:\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf',
    r'C:\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf',
  ]) {
    final File f = File(path);
    if (!f.existsSync()) continue;
    final FontLoader loader = FontLoader('MaterialIcons')
      ..addFont(
          Future<ByteData>.value(ByteData.sublistView(f.readAsBytesSync())));
    await loader.load();
    return;
  }
}

ThemeData _theme() {
  final ThemeData base = AppTheme.lightTheme;
  const List<String> fallback = <String>[
    _ff,
    'Noto Sans',
    'Segoe UI',
    'Arial',
    'sans-serif',
  ];
  TextStyle cjk(TextStyle? s, {double? size, FontWeight? weight}) =>
      (s ?? const TextStyle()).copyWith(
        fontFamily: _ff,
        fontFamilyFallback: fallback,
        fontSize: size,
        fontWeight: weight,
      );
  return base.copyWith(
    textTheme: base.textTheme.apply(
      fontFamily: _ff,
      fontFamilyFallback: fallback,
    ),
    primaryTextTheme: base.primaryTextTheme.apply(
      fontFamily: _ff,
      fontFamilyFallback: fallback,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: (base.filledButtonTheme.style ?? const ButtonStyle()).copyWith(
        textStyle: WidgetStatePropertyAll<TextStyle?>(
          cjk(base.textTheme.labelLarge, size: 14, weight: FontWeight.w700),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: (base.textButtonTheme.style ?? const ButtonStyle()).copyWith(
        textStyle: WidgetStatePropertyAll<TextStyle?>(
          cjk(base.textTheme.labelLarge, size: 14),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: (base.outlinedButtonTheme.style ?? const ButtonStyle()).copyWith(
        textStyle: WidgetStatePropertyAll<TextStyle?>(
          cjk(base.textTheme.labelLarge, size: 14),
        ),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      labelStyle: cjk(base.textTheme.labelLarge, size: 13),
    ),
    snackBarTheme: base.snackBarTheme.copyWith(
      contentTextStyle: cjk(base.textTheme.bodyMedium, size: 13),
    ),
  );
}

Directory? _tmp;

/// 助理首页的注入数据(与线上同一条装配路径:`TutorSnapshotService.load`)
TutorDashboard? _dash;

Future<void> _seed() async {
  final DateTime now = DateTime.now();
  await DatabaseService.insertTutorTask(
    planDate: now,
    kind: 'review',
    title: '复习 42 个到期词',
    targetMinutes: 12,
    origin: 'auto',
    goalTag: 'vocab',
    payload: <String, Object?>{
      'reason': '3 天内到期 · 复习准确率 82%',
      'jump': 'review',
    },
  );
  await DatabaseService.insertTutorTask(
    planDate: now,
    kind: 'reading',
    title: '精读《The Four Million》第二节',
    targetMinutes: 20,
    origin: 'auto',
    goalTag: 'reading',
    payload: <String, Object?>{
      'reason': '近 7 天只读完 1 篇 · 平均 148 wpm',
      'jump': 'reading',
    },
  );

  const List<int> newWords = <int>[4, 9, 0, 12, 6, 3, 8];
  const List<int> reviewed = <int>[10, 18, 0, 26, 14, 5, 12];
  for (var i = 0; i < 7; i++) {
    await DatabaseService.upsertDailyLog(
      LearningRecord(
        date: DateTime(now.year, now.month, now.day)
            .subtract(Duration(days: 6 - i)),
        newWordsCount: newWords[i],
        reviewedCount: reviewed[i],
        exerciseCompleted: i.isEven ? 1 : 0,
        studyMinutes: 10 + i * 3,
      ),
    );
  }

  for (var i = 0; i < 20; i++) {
    await DatabaseService.insertVocabulary(
      Vocabulary(
        word: 'sample$i',
        translation: '示例词 ${i + 1}',
        createdAt: now.subtract(Duration(days: i % 7)),
      ),
    );
  }
}

Future<void> _capture(
    WidgetTester tester, GlobalKey key, String fileName) async {
  await tester.pump();
  final RenderRepaintBoundary boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final ui.Image image = await boundary.toImage(pixelRatio: 3);
    final ByteData? bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final List<int> data = bytes!.buffer.asUint8List();
    for (final String dir in <String>[
      'build/ui_real',
      'docs/ui-preview/real',
    ]) {
      Directory(dir).createSync(recursive: true);
      File('$dir/$fileName').writeAsBytesSync(data);
    }
    image.dispose();
  });
}

Future<void> _render(
  WidgetTester tester,
  String fileName,
  Widget screen,
) async {
  addTearDown(tester.view.reset);
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  final GlobalKey key = GlobalKey();
  final Widget app = MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: _theme(),
    home: MediaQuery(
      data: const MediaQueryData(
        size: Size(390, 844),
        padding: EdgeInsets.only(top: 44),
        viewPadding: EdgeInsets.only(top: 44),
        devicePixelRatio: 1,
      ),
      child: RepaintBoundary(key: key, child: screen),
    ),
  );
  final Widget wrapped = MultiProvider(
    providers: [
      ChangeNotifierProvider<StatsProvider>(create: (_) => StatsProvider()),
      ChangeNotifierProvider<VocabProvider>(create: (_) => VocabProvider()),
      ChangeNotifierProvider<BookmarkProvider>(create: (_) => BookmarkProvider()),
    ],
    child: app,
  );
  await tester.pumpWidget(wrapped);
  await tester.pump();
  // 真实 I/O(建表/查询)在 fake-async 里不推进 → 反复 runAsync + pump
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 250)));
    await tester.pump(const Duration(milliseconds: 80));
  }
  await _capture(tester, key, fileName);
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 4));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await _loadFont();
    await _loadIcons();
  });

  setUp(() async {
    _tmp = await Directory.systemTemp.createTemp('rf_v231_deslop');
    await databaseFactory.setDatabasesPath(_tmp!.path);
    await DatabaseService.resetForTest();
    Hive.init(_tmp!.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
    await _seed();
    _dash = await TutorSnapshotService.load(now: DateTime.now());
  });

  tearDown(() async {
    await DatabaseService.resetForTest();
    await Hive.close();
    try {
      await databaseFactory
          .deleteDatabase(p.join(_tmp!.path, AppConstants.dbName));
    } catch (_) {}
    if (_tmp != null && _tmp!.existsSync()) _tmp!.deleteSync(recursive: true);
  });

  testWidgets('render 我的首页(de-slop 批1)', (WidgetTester tester) async {
    await _render(tester, 'v231-deslop-mine.png', const ProfileHomeScreen());
  });

  testWidgets('render 助理首页(de-slop 批1)', (WidgetTester tester) async {
    await _render(
      tester,
      'v231-deslop-assistant.png',
      TutorHomeScreen(
        previewDashboard: _dash,
        previewTasks: _dash?.todayTasks,
      ),
    );
  });
}
