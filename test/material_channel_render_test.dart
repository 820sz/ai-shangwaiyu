import 'dart:async';
import 'dart:convert';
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
import 'package:readflow/services/material_channel.dart';
import 'package:readflow/services/material_discovery.dart';
import 'package:readflow/services/material_taxonomy.dart';
import 'package:readflow/widgets/material_result_list.dart';

/// v2.39 材料中心 · 频道页**真实页面渲染**（生产 `MaterialChannelScreen` + 真实
/// Rf 组件 / Noto 字体 / 真 SQLite + Hive；不是方案稿 mockup）。
///
/// 出 4 张（393×852 @2x）到 `docs/ui-preview/real/`：
/// - `v239-material-channel-discover-{light,dark}.png`：发现 Tab —— 过期快照
///   进频道的真实状态（先显示旧结果 + "已过期（13 小时前）· 正在更新…" + 过程行
///   收起）；结果卡带发布时间（昨天 / 2 天前 / 4 天前 / 6 天前 / 12-06）与
///   `开始读` primary / `保存到我的` secondary / `打开原文` tertiary；
/// - `v239-material-channel-mine-{light,dark}.png`：我的 Tab —— 3 张频道材料卡
///   （进度条 + "最近更新 今天/昨天/4 天前" + 已保存/类型/导入标签）。
///
/// 自动更新用"永不完成的 runner"暂停在"正在更新"状态（不联网）；封面懒加载
/// 注入"抓不到"（不联网）。所有等待都是有界 pump（页面有真实 Hive/SQLite 异步，
/// 不用 pumpAndSettle）。
const String _fontFamily = 'PreviewCJK';
const String _outDir = r'D:\readflow\docs\ui-preview\real';
const String _channelId = 'topic:sci_tech';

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

Future<void> _waitFor(WidgetTester tester, Finder finder, {int rounds = 24}) async {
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

/// 以"自动更新挂起"的方式打开频道页（真实页面 + 过期快照 → 正在更新态）。
Future<GlobalKey> _pumpChannel(WidgetTester tester, {required bool dark}) async {
  addTearDown(tester.view.reset);
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1.0;
  final GlobalKey key = GlobalKey();
  final Completer<List<DiscoveredCandidate>> pending =
      Completer<List<DiscoveredCandidate>>();
  await tester.pumpWidget(
    RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: _theme(dark),
        // 真实入口是从材料中心 push 进来的（可返回）→ 用一层 '/' 路由垫底，
        // 让 `Navigator.canPop()` 为 true，页头/迷你条才会画出返回圆钮。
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
                  initialSubtopic: 'sci_tech',
                  // 自动更新只"挂起"（不联网、不落盘），把真实页面停在"正在更新"状态
                  debugSwapDiscover: (Set<String> exclude) => pending.future,
                ),
              ),
        },
      ),
    ),
  );
  await _waitFor(tester, find.text('全部'));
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
    tmp = await Directory.systemTemp.createTemp('rf_channel_render_v239');
    await databaseFactory.setDatabasesPath(tmp.path);
    await DatabaseService.resetForTest();
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
    MaterialCoverProbeCache.debugReset();
    MaterialCoverProbeCache.debugOverride = (_) async => null;
  });

  tearDown(() async {
    MaterialCoverProbeCache.debugReset();
    await DatabaseService.resetForTest();
    await Hive.close();
    try {
      await databaseFactory
          .deleteDatabase(p.join(tmp.path, AppConstants.dbName));
    } catch (_) {}
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  /// 12 条发现结果（论文 6 + 外刊/新闻 4 + 文章 2）：第 1 页 10 条（论文 + 新闻），
  /// 带真实发布时间（相对当前时间：昨天 / 2 天前 / … / 12-06）。
  Future<void> seedDiscover() async {
    final DateTime now = DateTime.now();
    String d(int days) => now.subtract(Duration(days: days)).toIso8601String();
    Map<String, Object?> item({
      required String title,
      required String source,
      required String kind,
      required String snippet,
      String? date,
      String url = '',
      bool fromSearchApi = false,
      int authority = -1,
    }) =>
        <String, Object?>{
          'title': title,
          'url': url.isEmpty ? 'https://example.com/${title.hashCode}' : url,
          'sourceLabel': source,
          'kind': kind,
          'snippet': snippet,
          'imageUrl': null,
          'authority': authority,
          'date': date,
          'fromSearchApi': fromSearchApi,
        };
    await MaterialChannelStore.clearAllForTest();
    await MaterialChannelStore.saveRun(
      _channelId,
        items: <Map<String, Object?>>[
          item(
            title: 'AI and the Future of Language Learning',
            source: 'DeepSeek 搜索 · 教育技术',
            kind: 'paper',
            snippet: '研究综述：大模型作为语言学习伙伴的效果、边界与课堂落地方式。',
            date: d(2),
            fromSearchApi: true,
            authority: 3,
          ),
          item(
            title: 'Rethinking Vocabulary Acquisition Through Spaced Repetition',
            source: 'arXiv',
            kind: 'paper',
            snippet: '间隔重复与语境输入如何配合：一项 1,200 名学习者的对照实验。',
            date: d(4),
          ),
          item(
            title: 'The Quiet Hour: Why Deep Reading Still Matters',
            source: 'Nature',
            kind: 'paper',
            snippet: '深度阅读的注意力机制与认知收益，附可操作的自测清单。',
            date: d(6),
          ),
          item(
            title: 'Measuring Input Comprehensibility in Informal Contexts',
            source: 'IEEE',
            kind: 'paper',
            snippet: '非正式语境下的可理解输入怎么测：方法、工具与局限。',
            date: d(10),
          ),
          item(
            title: 'Reading Habits and Long-Term Retention',
            source: 'ACM',
            kind: 'paper',
            snippet: '长期阅读习惯与词汇保持率的追踪研究。',
            date: d(10),
          ),
          item(
            title: 'Bilingual Minds and the Self-Study Routine',
            source: 'DeepSeek 搜索 · 语言学',
            kind: 'paper',
            snippet: '双语学习者的自学节奏：输入量、复现与输出之间的平衡。',
            date: d(12),
            fromSearchApi: true,
            authority: 2,
          ),
          item(
            title: 'How AI Is Rewiring the Way We Learn Languages',
            source: 'The Atlantic',
            kind: 'news',
            snippet: '外刊报道：AI 如何改变语言学习方式，以及哪些能力仍然靠人。',
            date: d(1),
          ),
          item(
            title: 'The Science of Sleep and Memory',
            source: 'NPR',
            kind: 'news',
            snippet: '睡眠如何巩固记忆：来自神经科学的最新证据。',
            date: d(3),
          ),
          item(
            title: 'Why We Read: The Case for Deep Reading',
            source: 'The Atlantic',
            kind: 'news',
            snippet: '在碎片化时代重新为阅读辩护：慢读、长文与专注。',
            date: d(6),
          ),
          item(
            title: 'A field guide to better notes',
            source: 'Farnam Street',
            kind: 'news',
            snippet: '怎样记笔记才真正帮助理解：从摘抄到结构化复述。',
            date: d(5),
          ),
          item(
            title: 'How to Take Smart Notes',
            source: 'Farnam Street',
            kind: 'article',
            snippet: '卡片盒笔记法入门：把读到的东西变成自己的问题。',
            date: d(10),
          ),
          item(
            title: 'The Future of Language Learning',
            source: 'NPR',
            kind: 'article',
            snippet: '没有发布时间的条目：卡片不显示日期、也不留空占位。',
          ),
        ],
      apiRequests: 3,
      costCny: 0.015,
      queriesUsed: const <String>['science technology news', 'language learning'],
    );
    // 改写成"13 小时前的旧快照" → 进频道触发自动更新（页面停在正在更新态）
    final box = Hive.box(AppConstants.hiveBoxSettings);
    final Object? raw = box.get('${MaterialChannelStore.boxKeyPrefix}$_channelId');
    final Map<String, dynamic> map = jsonDecode('$raw') as Map<String, dynamic>;
    map['updated_at'] =
        now.subtract(const Duration(hours: 13)).toIso8601String();
    await box.put(
      '${MaterialChannelStore.boxKeyPrefix}$_channelId',
      jsonEncode(map),
    );
  }

  /// 「我的」3 张卡：今天（已读 42%）/ 昨天（未开始）/ 4 天前（已读完、导入）。
  Future<void> seedMine() async {
    final DateTime now = DateTime.now();
    final db = await DatabaseService.database;
    Future<int> addMaterial(Map<String, Object?> row, Map<String, Object?> progress) async {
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
          'kind': 'paper',
          'source': 'arxiv',
          'title': 'The Science of Sleep and Memory',
          'title_cn': '睡眠与记忆的科学',
          'word_count': 1860,
          'coverage': 0.96,
          'cefr': 'B2',
          'est_minutes': 9,
          'origin': 'browse',
          'url': 'https://example.com/paper/sleep',
          'created_at': now.subtract(const Duration(days: 3)).toIso8601String(),
        },
        <String, Object?>{
          'percent': 0.0,
          'updated_at':
              now.subtract(const Duration(days: 1)).toIso8601String(),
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
          'finished_at':
              now.subtract(const Duration(days: 4)).toIso8601String(),
          'updated_at':
              now.subtract(const Duration(days: 4)).toIso8601String(),
        },
    );
  }

  testWidgets('发现 Tab 真实渲染（浅 / 深）', (tester) async {
    await tester.runAsync(seedDiscover);
    for (final bool dark in <bool>[false, true]) {
      final GlobalKey key = await _pumpChannel(tester, dark: dark);
      // 真实页面的"过期自动更新"状态：旧结果已显示 + 正在更新
      expect(find.textContaining('已过期'), findsOneWidget);
      expect(find.textContaining('正在更新'), findsOneWidget);
      expect(find.text('AI and the Future of Language Learning'), findsOneWidget);
      expect(find.text('2 天前'), findsWidgets);
      await _capture(
        tester,
        key,
        'v239-material-channel-discover-${dark ? 'dark' : 'light'}.png',
      );
      // 卸掉这一屏（挂起的自动更新 future 随页面销毁，不再 setState）
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 60));
    }
  });

  testWidgets('我的 Tab 真实渲染（浅 / 深）', (tester) async {
    await tester.runAsync(seedDiscover);
    await tester.runAsync(seedMine);
    for (final bool dark in <bool>[false, true]) {
      final GlobalKey key = await _pumpChannel(tester, dark: dark);
      // 切到「我的」：等真实读库完成（"频道材料 3 篇"出现）
      await tester.tap(find.text('我的').first);
      await _waitFor(tester, find.textContaining('频道材料'));
      expect(find.text('频道材料 3 篇'), findsOneWidget);
      expect(find.text('最近更新 今天'), findsOneWidget);
      expect(find.text('最近更新 昨天'), findsOneWidget);
      expect(find.text('最近更新 4 天前'), findsOneWidget);
      await _capture(
        tester,
        key,
        'v239-material-channel-mine-${dark ? 'dark' : 'light'}.png',
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 60));
    }
  });
}
