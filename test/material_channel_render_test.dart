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
import 'package:readflow/providers/vocab_provider.dart';
import 'package:readflow/screens/input/material_channel_screen.dart';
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

import 'channel_hide_harness.dart' show fakeDirectionPool, fakeTitleTranslation;

/// v2.40「按方向找」**真实页面渲染**（生产 `MaterialChannelScreen` + 真实 Rf 组件 /
/// Noto 字体 / 真 SQLite + Hive；不是方案稿 mockup）。
///
/// 出 8 张（393×852 @2x）到 `docs/ui-preview/real/`：
/// - `v240-direction-discover-{light,dark}.png`：发现 Tab（按题材 · 整个方向）——
///   新鲜快照（不联网）：中文主标题 + 英文原题 + 来源 + 日期 + 开始读/收藏/更多；
///   元信息卡 `共 11 篇 · 第 1/2 批 · 更新于 HH:mm` + 换一批 + 恢复已隐藏（1 条）；
/// - `v240-direction-mine-{light,dark}.png`：我的 Tab（3 张频道材料卡；单页不显示分页条）；
/// - `v240-direction-empty-{light,dark}.png`：空态 —— 公开源连上但没文章（真实页面
///   走 fake pool：全源成功返回空 → `这次没有找到新文章` + 刷新）；
/// - `v240-direction-error-{light,dark}.png`：错误态 —— 公开源全没连上（fake pool
///   全源抛错 → `公开源这次都没连上` + 重试）。
///
/// 全部不联网：feed 用 fake pool，标题译名用 fake translator（快照已带 titleCn），
/// 封面懒加载注入"抓不到"。
const String _fontFamily = 'PreviewCJK';
const String _outDir = r'D:\readflow\docs\ui-preview\real';
const String _channelId = 'topic:all';

Future<void> _loadFont() async {
  for (final String path in <String>[
    r'C:\Windows\Fonts\NotoSansSC-VF.ttf',
    r'C:\Windows\Fonts\Deng.ttf',
  ]) {
    final File f = File(path);
    if (!f.existsSync()) continue;
    final ByteData bytes = ByteData.sublistView(f.readAsBytesSync());
    await (FontLoader('Roboto')..addFont(Future<ByteData>.value(bytes))).load();
    await (FontLoader(_fontFamily)..addFont(Future<ByteData>.value(bytes)))
        .load();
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
          ..addFont(Future<ByteData>.value(
              ByteData.sublistView(f.readAsBytesSync()))))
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
          const TextStyle(
              fontFamily: _fontFamily, fontSize: 14, fontWeight: FontWeight.w700),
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

Future<void> _waitFor(WidgetTester tester, Finder finder, {int rounds = 28}) async {
  for (var r = 0; r < rounds; r++) {
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    if (finder.evaluate().isNotEmpty) break;
  }
  // AppStagger 入场（假时钟 40ms×index）+ 滚动/淡入收尾
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

/// 打开真实频道页（方向找 = topic 整个方向）：用 fake pool / fake translator，
/// 不联网；`ready` 是"这一屏数据已到"的完成信号。
Future<GlobalKey> _pumpPage(
  WidgetTester tester, {
  required bool dark,
  required Finder ready,
  MaterialDirectionPool? pool,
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
        // 真实入口是从材料中心 push 进来的（可返回）→ 垫一层 '/' 路由让
        // `Navigator.canPop()` 为 true，页头/迷你条才会画出返回圆钮。
        initialRoute: '/channel',
        routes: <String, WidgetBuilder>{
          '/': (_) => const SizedBox.shrink(),
          '/channel': (_) => MultiProvider(
                providers: <ChangeNotifierProvider<VocabProvider>>[
                  ChangeNotifierProvider<VocabProvider>(
                    create: (_) => VocabProvider(),
                  ),
                ],
                child: MaterialChannelScreen(
                  direction: MaterialDirection.topic,
                  debugDirectionPool: pool ?? fakeDirectionPool(),
                  debugTitleTranslation: fakeTitleTranslation(),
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
    tmp = await Directory.systemTemp.createTemp('rf_direction_render_v240');
    await databaseFactory.setDatabasesPath(tmp.path);
    await DatabaseService.resetForTest();
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
    MaterialCoverProbeCache.debugReset();
    MaterialCoverProbeCache.debugOverride = (_) async => null;
  });

  tearDown(() async {
    MaterialCoverProbeCache.debugReset();
    // 页面里 fire-and-forget 的 Hive/DB 写可能还没排空：reset/close 加超时与吞错，
    // 不让收尾把测试挂死（临时目录删不掉就算了，系统会清）。
    try {
      await DatabaseService.resetForTest().timeout(const Duration(seconds: 2));
    } catch (_) {}
    try {
      await Hive.close().timeout(const Duration(seconds: 2));
    } catch (_) {}
    try {
      await databaseFactory
          .deleteDatabase(p.join(tmp.path, AppConstants.dbName));
    } catch (_) {}
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  /// 12 条快照：前 10 条好文章（中文主标题 + 英文原题 + 来源 + 相对发布时间），
  /// 第 11 条放第 2 批；第 12 条隐藏掉（→ 恢复已隐藏 1 条；可见 11 条 = 第 1/2 批）。
  Future<void> seedDiscover() async {
    final DateTime now = DateTime.now();
    String d(int days) => now.subtract(Duration(days: days)).toIso8601String();
    Map<String, Object?> item(
      String title,
      String titleCn,
      String source,
      String kind,
      int daysAgo,
      String url,
    ) =>
        <String, Object?>{
          'title': title,
          'titleCn': titleCn,
          'url': url,
          'sourceLabel': source,
          'kind': kind,
          'snippet': '',
          'imageUrl': null,
          'authority': -1,
          'date': d(daysAgo),
          'fromSearchApi': false,
        };
    final items = <Map<String, Object?>>[
      item(
        'Space telescope catches a wandering black hole devouring a star',
        '太空望远镜捕捉到一颗“吞噬”恒星的流浪黑洞',
        'Phys.org',
        'news',
        0,
        'https://example.com/space-black-hole',
      ),
      item(
        'Scrolling before bed cuts deep sleep by 20 percent, study finds',
        '科学家发现：睡前一小时刷手机会让深度睡眠减少两成',
        'ScienceDaily',
        'news',
        1,
        'https://example.com/sleep-scrolling',
      ),
      item(
        "Why we can't finish long reads anymore",
        '为什么我们越忙越读不进长文：注意力经济的隐形税',
        'NPR',
        'news',
        1,
        'https://example.com/long-reads',
      ),
      item(
        'The forgotten story of how USB went from useless to universal',
        '从 USB 的失败到万能接口：一段被遗忘的技术史',
        'Fast Company',
        'news',
        2,
        'https://example.com/usb-history',
      ),
      item(
        "How a California 'pencil factory' turns e-waste into batteries",
        '加州的“铅笔工厂”如何把旧电子垃圾变成新电池',
        'Ars Technica',
        'news',
        3,
        'https://example.com/pencil-factory',
      ),
      item(
        'AI is rewriting the language classroom',
        'AI 正在重写语言学习的课堂：教师还剩下什么角色',
        'NPR',
        'news',
        4,
        'https://example.com/ai-classroom',
      ),
      item(
        'Why deep reading still matters',
        '读得慢一点：深度阅读为何仍然值得',
        'Smithsonian',
        'article',
        6,
        'https://example.com/deep-reading',
      ),
      item(
        'Why your brain would rather scroll than read',
        '为什么你的大脑更爱“刷”而不是“读”：多巴胺与注意力',
        'NPR',
        'news',
        6,
        'https://example.com/brain-scroll',
      ),
      item(
        'Spaced repetition works better when you speak it out loud',
        '把复习变成对话：间隔重复为什么在口语里更有效',
        'ScienceDaily',
        'news',
        8,
        'https://example.com/spaced-repetition',
      ),
      item(
        'Open models are reshaping the language-learning stack',
        '开源模型正在改变语言学习工具的底座',
        'TechXplore',
        'news',
        9,
        'https://example.com/open-models',
      ),
      item(
        'A field guide to better notes',
        '更好的笔记：从摘抄到结构化复述',
        'The Verge',
        'article',
        10,
        'https://example.com/better-notes',
      ),
      item(
        'What we learned from a year of reading slow',
        '慢读一年之后，我们学到了什么',
        'WIRED',
        'article',
        12,
        'https://example.com/hidden-slow-reading',
      ),
    ];
    await MaterialHideLedger.clearAllForTest();
    await MaterialChannelStore.clearAllForTest();
    await MaterialChannelStore.saveRun(
      _channelId,
      items: items,
      apiRequests: 0,
      costCny: 0,
      queriesUsed: const <String>[],
    );
    await MaterialHideLedger.hide(
      materialHideKey(url: 'https://example.com/hidden-slow-reading'),
    );
  }

  /// 「我的」3 张卡：今天（已读 42%）/ 昨天（未开始）/ 4 天前（已读完、导入）。
  Future<void> seedMine() async {
    final DateTime now = DateTime.now();
    final db = await DatabaseService.database;
    Future<int> addMaterial(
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
      return id;
    }

    await addMaterial(
      <String, Object?>{
        'kind': 'news',
        'source': 'npr',
        'title': 'How AI Is Rewiring the Way We Learn Languages',
        'title_cn': 'AI 如何改写语言学习',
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
        'kind': 'exam',
        'source': 'import',
        'title': 'CET-4 真题 2024 年 6 月阅读（附答案解析）',
        'title_cn': '四级真题 2024 · 阅读',
        'word_count': 3200,
        'coverage': 0.9,
        'cefr': 'B1',
        'est_minutes': 16,
        'origin': 'import',
        'url': 'https://example.com/exam/cet4',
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

  testWidgets('发现 Tab 真实渲染（浅 / 深）', (tester) async {
    await tester.runAsync(seedDiscover);
    for (final bool dark in <bool>[false, true]) {
      final GlobalKey key = await _pumpPage(
        tester,
        dark: dark,
        ready: find.text('太空望远镜捕捉到一颗“吞噬”恒星的流浪黑洞'),
      );
      // 真实页面状态：中文主标题 + 英文副题 + 来源/日期 + 元信息卡两行内 + 换一批
      expect(find.text('太空望远镜捕捉到一颗“吞噬”恒星的流浪黑洞'), findsOneWidget);
      expect(
        find.text('Space telescope catches a wandering black hole devouring a star'),
        findsOneWidget,
      );
      expect(find.text('Phys.org'), findsWidgets);
      expect(find.text('今天'), findsOneWidget);
      expect(find.textContaining('共 11 篇'), findsOneWidget);
      expect(find.textContaining('第 1/2 批'), findsOneWidget);
      expect(find.textContaining('更新于'), findsOneWidget);
      expect(find.text('换一批'), findsOneWidget);
      expect(find.textContaining('恢复已隐藏（1 条）'), findsOneWidget);
      // 去 slop：旧卡字段/栏目页/搜索标签一律不出现
      for (final slop in <String>[
        'DeepSeek 搜索',
        '覆盖率',
        '权威度',
        'Nature News & Comment',
        'Latest science news',
        '继续找更多',
        '下一页',
        '每页 10 条',
        '不感兴趣',
      ]) {
        expect(find.textContaining(slop), findsNothing, reason: '不该出现「$slop」');
      }
      await _capture(
        tester,
        key,
        'v240-direction-discover-${dark ? 'dark' : 'light'}.png',
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 60));
    }
  });

  testWidgets('我的 Tab 真实渲染（浅 / 深）', (tester) async {
    await tester.runAsync(seedDiscover);
    await tester.runAsync(seedMine);
    for (final bool dark in <bool>[false, true]) {
      final GlobalKey key = await _pumpPage(
        tester,
        dark: dark,
        ready: find.text('太空望远镜捕捉到一颗“吞噬”恒星的流浪黑洞'),
      );
      await tester.tap(find.text('我的').first);
      await _waitFor(tester, find.textContaining('频道材料'));
      expect(find.text('频道材料 3 篇'), findsOneWidget);
      expect(find.text('最近更新 今天'), findsOneWidget);
      expect(find.text('最近更新 昨天'), findsOneWidget);
      expect(find.text('最近更新 4 天前'), findsOneWidget);
      // 只有 1 页 → 不显示分页条/每页 10 条
      expect(find.text('下一页'), findsNothing);
      expect(find.textContaining('每页 10 条'), findsNothing);
      await _capture(
        tester,
        key,
        'v240-direction-mine-${dark ? 'dark' : 'light'}.png',
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 60));
    }
  });

  testWidgets('空态真实渲染（浅 / 深）：公开源连上了但没文章', (tester) async {
    // 0 篇的新鲜快照（= 上次刷新源都通了但没文章的真实落盘状态）：进页不联网、
    // 不再在测试里 fire-and-forget 写 Hive（避免收尾等待）；fake pool 仅兜底。
    await tester.runAsync(() async {
      await MaterialHideLedger.clearAllForTest();
      await MaterialChannelStore.clearAllForTest();
      await MaterialChannelStore.saveRun(
        _channelId,
        items: const <Map<String, Object?>>[],
        apiRequests: 0,
        costCny: 0,
        queriesUsed: const <String>[],
      );
    });
    final emptyPool = MaterialDirectionPool(
      fetcher: (DirectionSource source) async => const <FeedItem>[],
    );
    for (final bool dark in <bool>[false, true]) {
      final GlobalKey key = await _pumpPage(
        tester,
        dark: dark,
        pool: emptyPool,
        ready: find.text('这次没有找到新文章'),
      );
      expect(find.text('这次没有找到新文章'), findsOneWidget);
      expect(find.textContaining('共 0 篇'), findsOneWidget);
      expect(find.text('刷新'), findsOneWidget);
      // 0 篇不摆灰掉的「换一批」；空态不是错误态：不出现"都没连上"/重试
      expect(find.text('换一批'), findsNothing);
      expect(find.textContaining('都没连上'), findsNothing);
      expect(find.textContaining('重试'), findsNothing);
      await _capture(
        tester,
        key,
        'v240-direction-empty-${dark ? 'dark' : 'light'}.png',
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 60));
    }
  });

  testWidgets('错误态真实渲染（浅 / 深）：公开源都没连上', (tester) async {
    // 无快照 → 进页面直接拉公开源（fake：全部抛错 = 网络不通）
    final failingPool = MaterialDirectionPool(
      fetcher: (DirectionSource source) async => throw StateError('offline'),
    );
    for (final bool dark in <bool>[false, true]) {
      final GlobalKey key = await _pumpPage(
        tester,
        dark: dark,
        pool: failingPool,
        ready: find.text('公开源这次都没连上'),
      );
      expect(find.text('公开源这次都没连上'), findsOneWidget);
      expect(find.textContaining('稍后重试或下拉刷新'), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);
      // 错误态：不显示"共 0 篇"的空元信息卡，也不假装"没有新文章"
      expect(find.textContaining('共 0 篇'), findsNothing);
      expect(find.text('这次没有找到新文章'), findsNothing);
      await _capture(
        tester,
        key,
        'v240-direction-error-${dark ? 'dark' : 'light'}.png',
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 60));
    }
  });
}
