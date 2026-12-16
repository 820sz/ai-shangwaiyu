// 阅读器 v2.40 · 顶栏收起 / 整宽译文 / 丰富形式提示 · 真实渲染（生产页）
//
// 出图（`docs/ui-preview/real/`，同步 `build/ui_real/`）：
// - `v240-reader-topbar-visible-{light,dark}.png`：读到中间、顶栏在位
// - `v240-reader-topbar-hidden-{light,dark}.png`：继续下滑、顶栏收起（正文占满顶部）
// - `v240-reader-translation-{light,dark}.png`：整宽译文卡（15 号字/头部动作）
// - `v240-reader-richform-toast-{light,dark}.png`：选完丰富形式后的「正在生成」提示
// - `v240-reader-richform-done-light.png`：「生成完毕 + 查看」提示
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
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
import 'package:readflow/services/deepseek_api.dart';
import 'package:readflow/services/material_blocks.dart' as blocks;
import 'package:readflow/services/reader_settings.dart';

const String _cjk = 'PreviewCJK';

Future<void> _loadFont() async {
  for (final path in <String>[
    r'C:\Windows\Fonts\NotoSansSC-VF.ttf',
    r'C:\Windows\Fonts\Deng.ttf',
    r'C:\Windows\Fonts\msyh.ttc',
  ]) {
    final f = File(path);
    if (!f.existsSync()) continue;
    final bytes = Future<ByteData>.value(ByteData.sublistView(f.readAsBytesSync()));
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
          ..addFont(Future<ByteData>.value(ByteData.sublistView(f.readAsBytesSync()))))
        .load();
    return;
  }
}

ThemeData _theme({required bool dark}) {
  final base = dark ? AppTheme.darkTheme : AppTheme.lightTheme;
  const fallback = <String>['Roboto'];
  return base.copyWith(
    textTheme: base.textTheme.apply(
      fontFamily: _cjk,
      fontFamilyFallback: fallback,
    ),
    primaryTextTheme: base.primaryTextTheme.apply(
      fontFamily: _cjk,
      fontFamilyFallback: fallback,
    ),
    // SnackBar 的 contentTextStyle 在 AppTheme 里是裸 TextStyle(不继承 textTheme);
    // 渲染测试里显式补字体,否则中文会掉进 Ahem 方块(真机由系统字体兜底)。
    snackBarTheme: base.snackBarTheme.copyWith(
      contentTextStyle:
          (base.snackBarTheme.contentTextStyle ?? const TextStyle()).copyWith(
        fontFamily: _cjk,
        fontFamilyFallback: fallback,
        fontSize: 13.5,
      ),
    ),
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
    'source_id': 'reader-v240-1',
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

Future<void> _capture(WidgetTester tester, GlobalKey key, String fileName) async {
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
    if (find.byKey(const ValueKey<String>('reader-dock-toolbox')).evaluate().isNotEmpty) {
      return;
    }
  }
}

class _LongTranslateApi extends DeepseekApiService {
  @override
  bool get isConfigured => true;

  @override
  Future<TranslateOutcome> translateParagraphsRich(
    List<String> paragraphs, {
    CancelToken? cancelToken,
    Duration receiveTimeout = const Duration(seconds: 45),
  }) async {
    return TranslateOutcome(
      translations: <String>[
        for (final _ in paragraphs)
          '一项涵盖 22 项研究的综述发现：鱼类摄入与更好的心理健康之间关联最一致，'
              '而禽肉总体呈现有利或中性关联；红肉与加工肉类的图景则更复杂，'
              '需要结合摄入量与烹饪方式一起看。',
      ],
    );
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
    tmp = Directory.systemTemp.createTempSync('readflow_reader_v240_');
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
      await DatabaseService.resetForTest().timeout(const Duration(seconds: 5));
    } catch (_) {}
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<GlobalKey> pumpReader(
    WidgetTester tester, {
    bool dark = false,
    DeepseekApiService? api,
  }) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      final box = Hive.box(AppConstants.hiveBoxSettings);
      await box.clear();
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
        home: MaterialReaderScreen(materialId: materialId, translateApi: api),
      ),
    ));
    await _settle(tester);
    return key;
  }

  Future<void> scrollTo(WidgetTester tester, double ratio) async {
    final pos = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    pos.jumpTo(pos.maxScrollExtent * ratio);
    await tester.pump(const Duration(milliseconds: 80));
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 40));
      });
      await tester.pump(const Duration(milliseconds: 80));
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

  Future<void> settleTopbar(WidgetTester tester) async {
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 160));
  }

  for (final dark in <bool>[false, true]) {
    final tone = dark ? 'dark' : 'light';

    testWidgets('顶栏在位 · $tone', (tester) async {
      final key = await pumpReader(tester, dark: dark);
      await scrollTo(tester, 0.37);
      // 下滑收起后，再往回滑一点点 → 顶栏滑回来（模拟"读到中间抬头"）
      final pos = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
      pos.jumpTo(pos.pixels - 90);
      await settleTopbar(tester);
      mustSeeTopbar(tester, visible: true);
      await _capture(tester, key, 'v240-reader-topbar-visible-$tone.png');
      await disposeReader(tester);
    });

    testWidgets('顶栏收起 · $tone', (tester) async {
      final key = await pumpReader(tester, dark: dark);
      await scrollTo(tester, 0.37);
      // 往下滚一点并等动画完成：顶栏滑出
      final pos = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
      pos.jumpTo(pos.pixels + 60);
      await settleTopbar(tester);
      mustSeeTopbar(tester, visible: false);
      await _capture(tester, key, 'v240-reader-topbar-hidden-$tone.png');
      await disposeReader(tester);
    });

    testWidgets('整宽译文卡 · $tone', (tester) async {
      final key = await pumpReader(tester, dark: dark, api: _LongTranslateApi());
      await tester.tap(find.byKey(const ValueKey<String>('reader-dock-translate')));
      for (var i = 0; i < 24; i++) {
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 30));
        });
        await tester.pump(const Duration(milliseconds: 60));
        if (find.byKey(const ValueKey<String>('reader-translation-0')).evaluate().isNotEmpty) {
          break;
        }
      }
      expect(find.byKey(const ValueKey<String>('reader-translation-0')), findsOneWidget);
      await _capture(tester, key, 'v240-reader-translation-$tone.png');
      // 译文落库是后台异步（不阻塞界面）；截图后等这些写盘收尾，别把
      // sqflite 的 10s 事务保护 Timer 留到用例结束。
      for (var i = 0; i < 30; i++) {
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 40));
        });
        await tester.pump(const Duration(milliseconds: 80));
      }
      await disposeReader(tester);
    });
  }

  for (final dark in <bool>[false, true]) {
    final tone = dark ? 'dark' : 'light';
    testWidgets('丰富形式 · 正在生成提示 · $tone', (tester) async {
      final gate = Completer<void>();
    blocks.debugGenerateBlocksOverride = ({
      required int materialId,
      required String text,
      required blocks.MaterialBlockKind kind,
      String? title,
      int chunkIndex = -1,
    }) async {
      await gate.future;
      return blocks.MaterialBlocksResult(
        kind: kind,
        draft: blocks.MaterialBlockDraft(
          kind: kind,
          title: '数据对比',
          data: const <String, Object?>{
            'title': '数据对比',
            'columns': <String>['指标', '数值'],
            'rows': <List<String>>[
              <String>['关注度', '12'],
              <String>['完成率', '78%'],
            ],
          },
          chunkIndex: chunkIndex,
          id: 1,
        ),
        note: '按数据整理',
        savedId: 1,
      );
    };
    addTearDown(() => blocks.debugGenerateBlocksOverride = null);

    final key = await pumpReader(tester, dark: dark);
    await tester.tap(find.byKey(const ValueKey<String>('reader-dock-toolbox')));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    await tester.tap(find.byKey(const ValueKey<String>('reader-console-rich')));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    await tester.tap(find.text('表格'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.textContaining('正在生成「表格」'), findsOneWidget);
    await _capture(tester, key, 'v240-reader-richform-toast-$tone.png');
    gate.complete();
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
      });
      await tester.pump(const Duration(milliseconds: 80));
      if (find.textContaining('生成完毕').evaluate().isNotEmpty) break;
    }
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
    expect(find.textContaining('「表格」生成完毕'), findsOneWidget);
    await _capture(tester, key, 'v240-reader-richform-done-$tone.png');
    await disposeReader(tester);
    });
  }
}

void mustSeeTopbar(WidgetTester tester, {required bool visible}) {
  final bar = find.byKey(const ValueKey<String>('reader-topbar'));
  final slide = tester.widget<AnimatedSlide>(bar);
  if (visible) {
    expect(slide.offset, Offset.zero, reason: '顶栏应滑回来');
  } else {
    expect(slide.offset.dy, lessThan(-0.5), reason: '顶栏应收起');
  }
}
