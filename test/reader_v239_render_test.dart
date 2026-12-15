// 阅读器 v2.39 · 两套皮肤 + 工具箱 · 真实渲染（生产页 MaterialReaderScreen）
//
// 出图（`docs/ui-preview/real/`，同步 `build/ui_real/`）：
// - `v239-reader-A-{light,dark}.png`：A 全玻璃阅读（默认皮肤）
// - `v239-reader-B-{light,dark}.png`：B 纸面正文 + 玻璃外壳（浅=纸白 / 深=墨夜）
// - `v239-reader-toolbox-{light,dark}.png`：工具箱（四组）
// - `v239-reader-settings-light.png`：阅读设置（皮肤 A/B + 字号行距 + 预览）
//
// 为什么单独一个文件：重异步页面（真 sqflite + 真 Hive + 多次截图）放一个用例里
// 会互相拖住（DESIGN-PITFALLS T6）；这里每个用例只出 1~2 张图、互不共享 State。
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/input/material_reader_screen.dart';
import 'package:readflow/services/database.dart';
import 'package:readflow/services/reader_settings.dart';
import 'package:readflow/widgets/reader_sheets.dart';

const String _cjk = 'PreviewCJK';

Future<void> _loadFont() async {
  for (final path in <String>[
    r'C:\Windows\Fonts\NotoSansSC-VF.ttf',
    r'C:\Windows\Fonts\Deng.ttf',
    r'C:\Windows\Fonts\msyh.ttc',
  ]) {
    final f = File(path);
    if (!f.existsSync()) continue;
    final bytes =
        Future<ByteData>.value(ByteData.sublistView(f.readAsBytesSync()));
    await (FontLoader('Roboto')..addFont(bytes)).load();
    await (FontLoader(_cjk)..addFont(bytes)).load();
    return;
  }
}

Future<void> _loadIcons() async {
  for (final path in <String>[
    r'D:\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf',
    r'C:\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf',
  ]) {
    final f = File(path);
    if (!f.existsSync()) continue;
    await (FontLoader('MaterialIcons')
          ..addFont(
              Future<ByteData>.value(ByteData.sublistView(f.readAsBytesSync()))))
        .load();
    return;
  }
}

ThemeData _theme({required bool dark}) {
  final base = dark ? AppTheme.darkTheme : AppTheme.lightTheme;
  return base.copyWith(
    textTheme: base.textTheme.apply(fontFamily: _cjk),
    primaryTextTheme: base.primaryTextTheme.apply(fontFamily: _cjk),
  );
}

const List<String> _paras = <String>[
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

const List<String> _titles = <String>[
  'The quiet hour',
  'What multitasking costs',
  'A practice, not a mood',
  'The unglamorous remedy',
  'Making it survive',
  'What you get back',
];

Future<int> _seedDatabase() async {
  final db = await DatabaseService.database;
  final materialId = await db.insert('materials', <String, Object?>{
    'kind': 'article',
    'source': 'seed',
    'source_id': 'reader-v239-1',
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
    '${_paras[0]}\n\n${_paras[1]}',
    _paras[2],
    '${_paras[3]}\n\n${_paras[4]}',
    '${_paras[5]}\n\n${_paras[6]}',
    _paras[7],
    '${_paras[2]}\n\n${_paras[4]}',
  ];
  for (var i = 0; i < chunkTexts.length; i++) {
    await db.insert('material_content', <String, Object?>{
      'material_id': materialId,
      'chunk_index': i,
      'title': _titles[i],
      'text': chunkTexts[i],
    });
  }
  return materialId;
}

Future<void> _capture(
    WidgetTester tester, GlobalKey key, String fileName) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final data = bytes!.buffer.asUint8List();
    for (final dir in <String>['build/ui_real', 'docs/ui-preview/real']) {
      Directory(dir).createSync(recursive: true);
      File('$dir/$fileName').writeAsBytesSync(data);
    }
    image.dispose();
  });
}

Future<void> _settle(WidgetTester tester, {int rounds = 20}) async {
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;
  late int materialId;

  setUpAll(() async {
    await _loadFont();
    await _loadIcons();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tmp = Directory.systemTemp.createTempSync('readflow_reader_v239_');
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
    final dbPath = p.join(await getDatabasesPath(), AppConstants.dbName);
    try {
      await databaseFactory.deleteDatabase(dbPath);
    } catch (_) {}
    await DatabaseService.resetForTest();
    materialId = await _seedDatabase();
  });

  tearDownAll(() async {
    try {
      await DatabaseService.resetForTest()
          .timeout(const Duration(seconds: 5));
    } catch (_) {}
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<GlobalKey> pumpReader(
    WidgetTester tester, {
    required ReaderSkin skin,
    required ReaderPaper paper,
    bool dark = false,
  }) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      final box = Hive.box(AppConstants.hiveBoxSettings);
      await box.clear();
      await box.put(ReaderSettings.keyReaderSkin, skin.name);
      await box.put(ReaderSettings.keyReaderPaper, paper.name);
      final db = await DatabaseService.database;
      await db.delete('material_progress',
          where: 'material_id = ?', whereArgs: [materialId]);
    });
    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: _theme(dark: dark),
        home: MaterialReaderScreen(materialId: materialId),
      ),
    ));
    await _settle(tester);
    return key;
  }

  Future<void> jumpToRatio(WidgetTester tester, double ratio) async {
    final scrollable = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    final pos = scrollable.position;
    pos.jumpTo(pos.maxScrollExtent * ratio);
    await tester.pump(const Duration(milliseconds: 80));
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 40));
      });
      await tester.pump(const Duration(milliseconds: 80));
    }
  }

  Future<void> openToolbox(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey<String>('reader-dock-toolbox')));
    // 弹层是模态路由动画(M3 底部弹层比旧 400ms 略长):多推两帧确保完全展开,
    // 否则截图时 sheet 还在半路、底部内容看起来像"被裁掉"。
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> disposeReader(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  testWidgets('A 全玻璃 · 浅色（默认皮肤）', (tester) async {
    final key = await pumpReader(
      tester,
      skin: ReaderSkin.glass,
      paper: ReaderPaper.white,
    );
    await jumpToRatio(tester, 0.37);
    await _capture(tester, key, 'v239-reader-A-light.png');
    await disposeReader(tester);
  });

  testWidgets('A 全玻璃 · 深色', (tester) async {
    final key = await pumpReader(
      tester,
      skin: ReaderSkin.glass,
      paper: ReaderPaper.white,
      dark: true,
    );
    await jumpToRatio(tester, 0.37);
    await _capture(tester, key, 'v239-reader-A-dark.png');
    await disposeReader(tester);
  });

  testWidgets('B 纸面正文 · 浅色（纸白）', (tester) async {
    final key = await pumpReader(
      tester,
      skin: ReaderSkin.paper,
      paper: ReaderPaper.white,
    );
    await jumpToRatio(tester, 0.37);
    await _capture(tester, key, 'v239-reader-B-light.png');
    await disposeReader(tester);
  });

  testWidgets('B 纸面正文 · 深色（墨夜）', (tester) async {
    final key = await pumpReader(
      tester,
      skin: ReaderSkin.paper,
      paper: ReaderPaper.night,
      dark: true,
    );
    await jumpToRatio(tester, 0.37);
    await _capture(tester, key, 'v239-reader-B-dark.png');
    await disposeReader(tester);
  });

  testWidgets('工具箱 · 浅色', (tester) async {
    final key = await pumpReader(
      tester,
      skin: ReaderSkin.glass,
      paper: ReaderPaper.white,
    );
    await jumpToRatio(tester, 0.37);
    await openToolbox(tester);
    // 工具箱最后一组「目录」必须落在屏幕内（弹层完全展开、内容不被裁）
    final toc = tester.getRect(
        find.byKey(const ValueKey<String>('reader-console-toc')));
    expect(toc.bottom, lessThanOrEqualTo(852), reason: '工具箱底部「目录」行不能超出屏幕');
    await _capture(tester, key, 'v239-reader-toolbox-light.png');
    await disposeReader(tester);
  });

  testWidgets('工具箱 · 深色', (tester) async {
    final key = await pumpReader(
      tester,
      skin: ReaderSkin.glass,
      paper: ReaderPaper.white,
      dark: true,
    );
    await jumpToRatio(tester, 0.37);
    await openToolbox(tester);
    await _capture(tester, key, 'v239-reader-toolbox-dark.png');
    await disposeReader(tester);
  });

  testWidgets('阅读设置 · 浅色（皮肤卡 + 字号行距 + 预览）', (tester) async {
    final key = await pumpReader(
      tester,
      skin: ReaderSkin.glass,
      paper: ReaderPaper.white,
    );
    await openToolbox(tester);
    await tester.tap(find.byKey(const ValueKey<String>('reader-console-settings')));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    await _capture(tester, key, 'v239-reader-settings-light.png');
    await disposeReader(tester);
  });

  testWidgets('阅读设置 · 切到 B 纸面（出现三张纸卡）', (tester) async {
    final key = await pumpReader(
      tester,
      skin: ReaderSkin.glass,
      paper: ReaderPaper.white,
    );
    await openToolbox(tester);
    await tester.tap(find.byKey(const ValueKey<String>('reader-console-settings')));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    await tester.tap(find.byKey(const ValueKey<String>('reader-skin-paper')));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 120));
    // 切到 B 后：三张纸卡出现（纸白 / 米黄 / 墨夜）
    expect(find.text('纸张'), findsOneWidget);
    expect(find.text('纸白'), findsOneWidget);
    expect(find.text('米黄'), findsOneWidget);
    expect(find.text('墨夜'), findsOneWidget);
    await _capture(tester, key, 'v239-reader-settings-paper-light.png');
    await disposeReader(tester);
  });
}
