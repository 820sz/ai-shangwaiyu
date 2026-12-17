import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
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
import 'package:readflow/providers/vocab_provider.dart';
import 'package:readflow/screens/input/material_channel_screen.dart';
import 'package:readflow/screens/input/widgets/material_direction_card.dart';
import 'package:readflow/services/database.dart';
import 'package:readflow/services/feed_parser.dart';
import 'package:readflow/services/material_channel.dart';
import 'package:readflow/services/material_direction_catalog.dart';
import 'package:readflow/services/material_direction_pool.dart';
import 'package:readflow/services/material_hide_ledger.dart';
import 'package:readflow/services/material_library.dart';
import 'package:readflow/services/material_taxonomy.dart';
import 'package:readflow/services/material_title_translation.dart';
import 'package:readflow/widgets/material_result_list.dart';

import 'channel_hide_harness.dart'
    show fakeDirectionPool, fakeTitleTranslation;

/// v2.41「按方向找」**真实页面渲染**（生产 `MaterialChannelScreen` + 真实 Rf 组件 /
/// Noto 字体 / 真 SQLite + Hive；图片用本地真实照片 fixture 经 `MemoryImage` 注入，
/// 生产路径是 `Image.network`；不联网）。
///
/// 出 10 张（393×852 @2x）到 `docs/ui-preview/real/`：
/// - `v241-direction-discover-{light,dark}.png`：发现（按题材·整个方向）——
///   页头 `按质量与发布时间排序`（无来源数量/汇总行）、104×104 真封面卡 + 无图
///   占位卡、中文主标题+英文副题+站名+日期、`共 11 篇 · 第 1/2 批 · 更新于 HH:mm`
///   + 换一批/恢复已隐藏；
/// - `v241-direction-mine-{light,dark}.png`：我的（3 张带真封面的材料卡；单页无分页条）；
/// - `v241-direction-upgrade-{light,dark}.png`：**旧 v2.39 快照升级**——Hive 里预置
///   图3 同款无 schema 旧快照（Nature 栏目/DeepSeek 来源），页面不显示旧垃圾、
///   自动重拉后显示带封面新文章；
/// - `v241-direction-empty-{light,dark}.png` / `v241-direction-error-{light,dark}.png`。
const String _fontFamily = 'PreviewCJK';
const String _outDir = r'D:\readflow\docs\ui-preview\real';
const String _channelId = 'topic:all';

/// 本地真实照片 fixture（6 张）→ 封面 URL 映射（只用于渲染/测试注入）。
final Map<String, Uint8List> _covers = <String, Uint8List>{
  for (var i = 1; i <= 6; i++)
    'https://covers.local/$i.jpg': File('test/fixtures/v241/cover_$i.jpg').readAsBytesSync(),
};

ImageProvider _coverProvider(String url) {
  final bytes = _covers[url];
  if (bytes != null) return MemoryImage(bytes);
  return MemoryImage(_covers['https://covers.local/1.jpg']!);
}

Future<void> _loadFont() async {
  for (final String path in <String>[
    r'C:\Windows\Fonts\NotoSansSC-VF.ttf',
    r'C:\Windows\Fonts\Deng.ttf',
  ]) {
    final File f = File(path);
    if (!f.existsSync()) continue;
    final ByteData bytes = ByteData.sublistView(f.readAsBytesSync());
    await (FontLoader('Roboto')..addFont(Future<ByteData>.value(bytes))).load();
    await (FontLoader(_fontFamily)..addFont(Future<ByteData>.value(bytes))).load();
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
    await (FontLoader('MaterialIcons')
          ..addFont(Future<ByteData>.value(ByteData.sublistView(f.readAsBytesSync()))))
        .load();
    return;
  }
}

ThemeData _theme(bool dark) {
  final ThemeData base = dark ? AppTheme.darkTheme : AppTheme.lightTheme;
  return base.copyWith(
    textTheme: base.textTheme.apply(fontFamily: _fontFamily),
    primaryTextTheme: base.primaryTextTheme.apply(fontFamily: _fontFamily),
    filledButtonTheme: FilledButtonThemeData(
      style: base.filledButtonTheme.style?.copyWith(
        textStyle: WidgetStatePropertyAll<TextStyle?>(
          const TextStyle(fontFamily: _fontFamily, fontSize: 14, fontWeight: FontWeight.w700),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: base.textButtonTheme.style?.copyWith(
        textStyle: WidgetStatePropertyAll<TextStyle?>(
          const TextStyle(fontFamily: _fontFamily, fontSize: 13),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: base.outlinedButtonTheme.style?.copyWith(
        textStyle: WidgetStatePropertyAll<TextStyle?>(
          const TextStyle(fontFamily: _fontFamily, fontSize: 13),
        ),
      ),
    ),
  );
}

Future<void> _capture(WidgetTester tester, GlobalKey key, String fileName) async {
  final RenderRepaintBoundary boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final ui.Image image = await boundary.toImage(pixelRatio: 2);
    final ByteData? bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    Directory(_outDir).createSync(recursive: true);
    File('$_outDir/$fileName').writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

Future<void> _waitFor(WidgetTester tester, Finder finder, {int rounds = 30}) async {
  for (var r = 0; r < rounds; r++) {
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    if (finder.evaluate().isNotEmpty) break;
  }
  // 等图片解码（MemoryImage 真实 JPEG）+ AppStagger 入场 + 淡入收尾
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 60));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
  }
}

Future<GlobalKey> _pumpPage(
  WidgetTester tester, {
  required bool dark,
  required Finder ready,
  MaterialDirectionPool? pool,
  MaterialTitleTranslation? translation,
}) async {
  addTearDown(tester.view.reset);
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1.0;
  final GlobalKey key = GlobalKey();
  await tester.pumpWidget(
    RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: _theme(dark),
        initialRoute: '/channel',
        routes: <String, WidgetBuilder>{
          '/': (_) => const SizedBox.shrink(),
          '/channel': (_) => MultiProvider(
                providers: <ChangeNotifierProvider<VocabProvider>>[
                  ChangeNotifierProvider<VocabProvider>(create: (_) => VocabProvider()),
                ],
                child: MaterialChannelScreen(
                  direction: MaterialDirection.topic,
                  debugDirectionPool: pool ?? fakeDirectionPool(),
                  debugTitleTranslation: translation ?? fakeTitleTranslation(),
                  debugCoverImageProvider: _coverProvider,
                  // 渲染不联网：有图=seed 的真实封面；没图保持类型占位（不补抓）
                  debugSkipCoverBackfill: true,
                ),
              ),
        },
      ),
    ),
  );
  await _waitFor(tester, ready);
  return key;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await _loadFont();
    await _loadIcons();
  });

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('rf_direction_render_v241');
    await databaseFactory.setDatabasesPath(tmp.path);
    await DatabaseService.resetForTest();
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
    MaterialCoverProbeCache.debugReset();
    MaterialCoverProbeCache.debugOverride = (_) async => null;
  });

  tearDown(() async {
    MaterialCoverProbeCache.debugReset();
    try {
      await DatabaseService.resetForTest().timeout(const Duration(seconds: 2));
    } catch (_) {}
    try {
      await Hive.close().timeout(const Duration(seconds: 2));
    } catch (_) {}
    try {
      await databaseFactory.deleteDatabase(p.join(tmp.path, AppConstants.dbName));
    } catch (_) {}
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  const List<List<String>> rows = <List<String>>[
    <String>[
      'Space telescope catches a wandering black hole devouring a star',
      '太空望远镜捕捉到一颗“吞噬”恒星的流浪黑洞',
      'Phys.org',
      'news',
      'https://covers.local/1.jpg',
      '0',
    ],
    <String>[
      'Scrolling before bed cuts deep sleep by 20 percent, study finds',
      '科学家发现：睡前一小时刷手机会让深度睡眠减少两成',
      'ScienceDaily',
      'news',
      '',
      '1',
    ],
    <String>[
      "Why we can't finish long reads anymore",
      '为什么我们越忙越读不进长文：注意力经济的隐形税',
      'NPR',
      'news',
      'https://covers.local/2.jpg',
      '1',
    ],
    <String>[
      'The forgotten story of how USB went from useless to universal',
      '从 USB 的失败到万能接口：一段被遗忘的技术史',
      'Fast Company',
      'news',
      'https://covers.local/3.jpg',
      '2',
    ],
    <String>[
      "How a California 'pencil factory' turns e-waste into batteries",
      '加州的“铅笔工厂”如何把旧电子垃圾变成新电池',
      'Ars Technica',
      'news',
      'https://covers.local/4.jpg',
      '3',
    ],
    <String>[
      'AI is rewriting the language classroom',
      'AI 正在重写语言学习的课堂：教师还剩下什么角色',
      'NPR',
      'news',
      'https://covers.local/5.jpg',
      '4',
    ],
    <String>[
      'Why deep reading still matters',
      '读得慢一点：深度阅读为何仍然值得',
      'Smithsonian',
      'article',
      'https://covers.local/6.jpg',
      '6',
    ],
    <String>[
      'Why your brain would rather scroll than read',
      '为什么你的大脑更爱“刷”而不是“读”：多巴胺与注意力',
      'NPR',
      'news',
      '',
      '6',
    ],
    <String>[
      'Spaced repetition works better when you speak it out loud',
      '把复习变成对话：间隔重复为什么在口语里更有效',
      'ScienceDaily',
      'news',
      '',
      '8',
    ],
    <String>[
      'Open models are reshaping the language-learning stack',
      '开源模型正在改变语言学习工具的底座',
      'TechXplore',
      'news',
      '',
      '9',
    ],
    <String>[
      'A field guide to better notes',
      '更好的笔记：从摘抄到结构化复述',
      'The Verge',
      'article',
      '',
      '10',
    ],
    <String>[
      'What we learned from a year of reading slow',
      '慢读一年之后，我们学到了什么',
      'WIRED',
      'article',
      '',
      '12',
    ],
  ];

  /// 12 条 schema=2 快照：前 10 条好文章（6 条带真封面、其余无图占位），
  /// 第 12 条隐藏（→ 恢复已隐藏 1 条；可见 11 篇 = 第 1/2 批）。
  Future<void> seedDiscover() async {
    final DateTime now = DateTime.now();
    final items = <Map<String, Object?>>[
      for (final r in rows)
        <String, Object?>{
          'title': r[0],
          'titleCn': r[1],
          'url': 'https://example.com/news/${r[0].hashCode.abs()}-article',
          'imageUrl': r[4].isEmpty ? null : r[4],
          'sourceLabel': r[2],
          'kind': r[3],
          'snippet': '',
          'authority': -1,
          'date': now.subtract(Duration(days: int.parse(r[5]))).toIso8601String(),
          'fromSearchApi': false,
        },
    ];
    await MaterialHideLedger.clearAllForTest();
    await MaterialChannelStore.clearAllForTest();
    await MaterialChannelStore.saveRun(
      _channelId,
      items: items,
      apiRequests: 0,
      costCny: 0,
      queriesUsed: const <String>[],
      schema: kDirectionSnapshotSchema,
    );
    await MaterialHideLedger.hide(
      materialHideKey(url: items.last['url'] as String),
    );
  }

  /// 「我的」3 张卡（都带封面图）：今天 42% / 昨天未开始 / 4 天前读完。
  Future<void> seedMine() async {
    final DateTime now = DateTime.now();
    final db = await DatabaseService.database;
    Future<void> addMaterial(
      Map<String, Object?> row,
      Map<String, Object?> progress,
    ) async {
      final int id = await db.insert('materials', row);
      await db.insert('material_progress', <String, Object?>{
        'material_id': id,
        'position': 0,
        'minutes': 0,
        'lookups': 0,
        ...progress,
      });
      await MaterialChannelStore.addSavedMaterial('topic:all', id);
    }

    await addMaterial(
      <String, Object?>{
        'kind': 'news',
        'source': 'the-atlantic',
        'title': 'How AI Is Rewiring the Way We Learn Languages',
        'title_cn': 'AI 如何改写语言学习',
        'cover_url': 'https://covers.local/2.jpg',
        'word_count': 2140,
        'coverage': 0.93,
        'cefr': 'B1',
        'est_minutes': 12,
        'origin': 'browse',
        'url': 'https://example.com/news/ai-language',
        'created_at': now.subtract(const Duration(days: 2)).toIso8601String(),
      },
      <String, Object?>{
        'percent': 42.0,
        'minutes': 5,
        'picked_words': 18,
        'started_at': now.subtract(const Duration(days: 1)).toIso8601String(),
        'updated_at': now.toIso8601String(),
      },
    );
    await addMaterial(
      <String, Object?>{
        'kind': 'news',
        'source': 'sciencedaily',
        'title': 'The Science of Sleep and Memory',
        'title_cn': '睡眠与记忆的科学',
        'cover_url': 'https://covers.local/4.jpg',
        'word_count': 1860,
        'coverage': 0.96,
        'cefr': 'B2',
        'est_minutes': 9,
        'origin': 'browse',
        'url': 'https://example.com/news/sleep',
        'created_at': now.subtract(const Duration(days: 3)).toIso8601String(),
      },
      <String, Object?>{
        'percent': 0.0,
        'updated_at': now.subtract(const Duration(days: 1)).toIso8601String(),
      },
    );
    await addMaterial(
      <String, Object?>{
        'kind': 'article',
        'source': 'smithsonian',
        'title': "How a California 'pencil factory' turns e-waste into batteries",
        'title_cn': '加州的“铅笔工厂”如何把旧电子垃圾变成新电池',
        'cover_url': 'https://covers.local/6.jpg',
        'word_count': 3200,
        'coverage': 0.9,
        'cefr': 'B1',
        'est_minutes': 16,
        'origin': 'browse',
        'url': 'https://example.com/news/pencil-factory',
        'created_at': now.subtract(const Duration(days: 5)).toIso8601String(),
      },
      <String, Object?>{
        'percent': 100.0,
        'minutes': 16,
        'picked_words': 31,
        'finished_at': now.subtract(const Duration(days: 4)).toIso8601String(),
        'updated_at': now.subtract(const Duration(days: 4)).toIso8601String(),
      },
    );
  }

  testWidgets('发现 Tab 真实渲染（浅 / 深）：真封面 + 无图占位 + 无 slop', (tester) async {
    await tester.runAsync(seedDiscover);
    for (final bool dark in <bool>[false, true]) {
      final key = await _pumpPage(
        tester,
        dark: dark,
        ready: find.text('太空望远镜捕捉到一颗“吞噬”恒星的流浪黑洞'),
      );
      final t1 = '太空望远镜捕捉到一颗“吞噬”恒星的流浪黑洞';
      final t2 = '科学家发现：睡前一小时刷手机会让深度睡眠减少两成';
      expect(find.text(t1), findsOneWidget);
      expect(find.text(t2), findsOneWidget);
      // #1 有真实封面 → 卡片内有 Image；#2 无图 → 只有类型占位（不画假封面）
      Finder inCard(String title, Finder f) => find.descendant(
            of: find.ancestor(
              of: find.text(title),
              matching: find.byType(MaterialDirectionArticleCard),
            ),
            matching: f,
          );
      expect(inCard(t1, find.byType(Image)), findsOneWidget, reason: '第一条显示真封面');
      expect(inCard(t2, find.byType(Image)), findsNothing, reason: '无图条目不画假封面，用类型占位');
      expect(find.text('Phys.org'), findsWidgets);
      expect(find.text('ScienceDaily'), findsWidgets);
      expect(find.textContaining('共 11 篇'), findsOneWidget);
      expect(find.textContaining('第 1/2 批'), findsOneWidget);
      expect(find.textContaining('更新于'), findsOneWidget);
      expect(find.text('换一批'), findsOneWidget);
      expect(find.textContaining('恢复已隐藏（1 条）'), findsOneWidget);
      // 页头/文案：只讲质量+时间；不写来源数量/汇总行/工程词；旧 slop 全无
      expect(find.text('按质量与发布时间排序'), findsOneWidget);
      expect(find.textContaining('个公开源'), findsNothing);
      expect(find.textContaining('公开源：'), findsNothing);
      for (final slop in <String>[
        'DeepSeek', '覆盖率', '权威度', 'Nature News', 'Latest science',
        '继续找更多', '下一页', '每页 10 条', '不感兴趣', '公开源 + AI',
      ]) {
        expect(find.textContaining(slop), findsNothing, reason: '不该出现「$slop」');
      }
      await _capture(tester, key, 'v241-direction-discover-${dark ? 'dark' : 'light'}.png');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 60));
    }
  });

  testWidgets('我的 Tab 真实渲染（浅 / 深）：3 张卡都有真封面；单页无分页条', (tester) async {
    await tester.runAsync(seedDiscover);
    await tester.runAsync(seedMine);
    for (final bool dark in <bool>[false, true]) {
      final key = await _pumpPage(
        tester,
        dark: dark,
        ready: find.text('太空望远镜捕捉到一颗“吞噬”恒星的流浪黑洞'),
      );
      await tester.tap(find.text('我的').first);
      await _waitFor(tester, find.textContaining('频道材料'));
      expect(find.text('频道材料 3 篇'), findsOneWidget);
      expect(find.byType(MaterialResultCoverThumb), findsNWidgets(3),
          reason: '3 张我的卡都显示 cover_url 真封面');
      expect(find.text('最近更新 今天'), findsOneWidget);
      expect(find.text('下一页'), findsNothing);
      expect(find.textContaining('每页 10 条'), findsNothing);
      await _capture(tester, key, 'v241-direction-mine-${dark ? 'dark' : 'light'}.png');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 60));
    }
  });

  testWidgets('旧 v2.39 快照升级（浅 / 深）：不显示 Nature/DeepSeek 旧垃圾，自动重拉带封面新文章', (tester) async {
    final now = DateTime.now();
    final oldItems = <Map<String, Object?>>[
      for (var i = 0; i < 3; i++)
        <String, Object?>{
          'title': i == 1
              ? 'Latest science news, discoveries and analysis'
              : 'Nature News & Comment',
          'url': 'https://www.nature.com/news/comment-$i',
          'sourceLabel': 'DeepSeek 搜索 · 自然',
          'kind': 'article',
          'snippet': '旧摘要',
          'date': '2026-12-09T08:00:00.000Z',
          'fromSearchApi': true,
        },
    ];
    await tester.runAsync(() async {
      await MaterialHideLedger.clearAllForTest();
      await MaterialChannelStore.clearAllForTest();
      await Hive.box(AppConstants.hiveBoxSettings).put(
        '${MaterialChannelStore.boxKeyPrefix}$_channelId',
        jsonEncode(<String, Object?>{
          'items': oldItems,
          'updated_at': now.subtract(const Duration(minutes: 30)).toIso8601String(),
          'api_requests': 1,
          'cost_cny': 0.005,
          'queries_used': <String>['science news'],
        }),
      );
    });
    final pool = fakeDirectionPool(
      feeds: <String, List<FeedItem>>{
        'smith_science': <FeedItem>[
          FeedItem(
            title: 'Why deep reading still matters',
            link: 'https://www.smithsonianmag.com/science-nature/why-deep-reading-still-matters-180989881/',
            published: now.subtract(const Duration(hours: 5)).toIso8601String(),
            imageUrl: 'https://covers.local/1.jpg',
          ),
        ],
        'npr_science': <FeedItem>[
          FeedItem(
            title: 'The quiet power of a slow morning',
            link: 'https://www.npr.org/2026/12/16/nx-s1-6666666/the-quiet-power-of-a-slow-morning',
            published: now.subtract(const Duration(hours: 8)).toIso8601String(),
            imageUrl: 'https://covers.local/2.jpg',
          ),
        ],
      },
    );
    final translation = fakeTitleTranslation(
      dict: const <String, String>{
        'Why deep reading still matters': '读得慢一点：深度阅读为何仍然值得',
        'The quiet power of a slow morning': '慢早晨的安静力量',
      },
    );
    for (final bool dark in <bool>[false, true]) {
      final key = await _pumpPage(
        tester,
        dark: dark,
        pool: pool,
        translation: translation,
        ready: find.text('读得慢一点：深度阅读为何仍然值得'),
      );
      // 旧快照垃圾一条都不出现；新文章带真封面出现
      expect(find.textContaining('Nature News'), findsNothing);
      expect(find.textContaining('《自然》'), findsNothing);
      expect(find.textContaining('DeepSeek'), findsNothing);
      expect(find.textContaining('Latest science'), findsNothing);
      expect(find.text('读得慢一点：深度阅读为何仍然值得'), findsOneWidget);
      expect(find.text('慢早晨的安静力量'), findsOneWidget);
      expect(find.byType(Image), findsWidgets, reason: '新文章带真封面');
      expect(find.textContaining('共 2 篇'), findsOneWidget);
      await _capture(tester, key, 'v241-direction-upgrade-${dark ? 'dark' : 'light'}.png');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 60));
    }
  });

  testWidgets('空态 / 错误态真实渲染（浅 / 深）', (tester) async {
    // 空态：0 篇新鲜快照（源通了但没文章）；不显示灰换一批
    await tester.runAsync(() async {
      await MaterialHideLedger.clearAllForTest();
      await MaterialChannelStore.clearAllForTest();
      await MaterialChannelStore.saveRun(
        _channelId,
        items: const <Map<String, Object?>>[],
        apiRequests: 0,
        costCny: 0,
        queriesUsed: const <String>[],
        schema: kDirectionSnapshotSchema,
      );
    });
    for (final bool dark in <bool>[false, true]) {
      final key = await _pumpPage(
        tester,
        dark: dark,
        ready: find.text('这次没有找到新文章'),
      );
      expect(find.text('这次没有找到新文章'), findsOneWidget);
      expect(find.textContaining('共 0 篇'), findsOneWidget);
      expect(find.text('刷新'), findsOneWidget);
      expect(find.text('换一批'), findsNothing);
      await _capture(tester, key, 'v241-direction-empty-${dark ? 'dark' : 'light'}.png');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 60));
    }

    // 错误态：无快照 + 全部源失败 → 错误态（标题一句 + 一行说明 + 重试）
    await tester.runAsync(() async {
      await MaterialHideLedger.clearAllForTest();
      await MaterialChannelStore.clearAllForTest();
    });
    final failingPool = MaterialDirectionPool(
      fetcher: (DirectionSource source) async => throw StateError('offline'),
    );
    for (final bool dark in <bool>[false, true]) {
      final key = await _pumpPage(
        tester,
        dark: dark,
        pool: failingPool,
        ready: find.text('公开源这次都没连上'),
      );
      expect(find.text('公开源这次都没连上'), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);
      expect(find.textContaining('稍后重试或下拉刷新'), findsOneWidget);
      expect(find.textContaining('共 0 篇'), findsNothing);
      await _capture(tester, key, 'v241-direction-error-${dark ? 'dark' : 'light'}.png');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 60));
    }
  });
}
