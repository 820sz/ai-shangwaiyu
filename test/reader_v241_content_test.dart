// v2.41 · 阅读器加载时内容体检（用户真机图1/2：NASA 栏目/列表页被当文章读）
// 行为：垃圾正文 → 拦下，不显示工具坞/正文；点「重新抓正文」→ 抓到真文章 → 进正文，
// 且封面 hero 出现在标题之后、正文之前（新需求 标题→插图→正文）。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/screens/input/material_reader_screen.dart';
import 'package:readflow/services/database.dart';
import 'package:readflow/services/material_import.dart';
import 'package:readflow/services/material_source.dart';

import 'reader_v239_harness.dart';

const String _junk = 'Multimedia\n\nNASA+\n\nHighlights\n\n5 min read\n\n'
    "NASA's Chandra Confirms Record-Breaking Black Hole Pair\n\narticle\n\n"
    '7 days ago\n\n9 min read\n\n'
    "NASA's IMAP Reveals New Structures at Solar System's Edge\n\narticle\n\n"
    '3 days ago\n\n7 min read\n\narticle\n\nHighlights';

const String _good = 'The quiet hour is not an empty calendar. It is one task, '
    'one window, and a door that is actually shut. The evidence is unusually '
    'consistent: what multitasking produces is not more output but a thinner, '
    'more distracted version of it, and the cost is paid in working memory.\n\n'
    'That is why a quiet hour can feel more productive than a crowded '
    'afternoon. The effort is simply continuous, and the mind has enough room '
    'to connect two ideas that were sitting on opposite sides of the day.\n\n'
    'None of this requires heroics. It requires a decision about what not to '
    'do next, and then protecting that decision for ninety minutes at a time.';

Future<int> _seedBlocked() async {
  final db = await DatabaseService.database;
  final id = await db.insert('materials', <String, Object?>{
    'kind': 'article',
    'source': 'seed',
    'source_id': 'reader-v241-blocked',
    'title': 'The Quiet Hour',
    'author': 'The Atlantic',
    'url': 'https://example.com/quiet-hour-refetch',
    'cover_url': 'https://example.com/quiet-hour-cover.jpg',
    'language': 'en',
    'word_count': 1240,
    'created_at': DateTime.now().toIso8601String(),
    'cached_at': DateTime.now().toIso8601String(),
  });
  await db.insert('material_content', <String, Object?>{
    'material_id': id,
    'chunk_index': 0,
    'title': 'The quiet hour',
    'text': _junk,
  });
  return id;
}

Future<void> _pump(
  WidgetTester tester,
  int materialId, {
  Future<MaterialDoc> Function(String url, {String? title})? refetcher,
}) async {
  tester.view.physicalSize = const Size(390, 1200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: readerTestTheme(dark: false),
    home: MaterialReaderScreen(
      materialId: materialId,
      contentRefetcher: refetcher,
      heroCoverBuilder: (BuildContext context, String url) => const ColoredBox(
        key: ValueKey<String>('test-hero-image'),
        color: Color(0xFF5B6DB3),
      ),
    ),
  ));
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester, {int rounds = 30}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 30));
    });
    await tester.pump(const Duration(milliseconds: 80));
    final bool dock =
        find.byKey(const ValueKey<String>('reader-dock-toolbox')).evaluate().isNotEmpty;
    final bool blocked =
        find.byKey(const ValueKey<String>('reader-content-blocked')).evaluate().isNotEmpty;
    if (dock || blocked) return;
  }
}

Future<void> _waitForDock(WidgetTester tester, {int rounds = 40}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 30));
    });
    await tester.pump(const Duration(milliseconds: 80));
    if (find.byKey(const ValueKey<String>('reader-dock-toolbox'))
        .evaluate()
        .isNotEmpty) {
      return;
    }
  }
}

Future<void> _dispose(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump(const Duration(milliseconds: 40));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ReaderTestEnv env;

  setUpAll(() async {
    env = await readerTestSetUpAll(tag: 'reader_v241_content');
  });

  tearDownAll(() async {
    await readerTestTearDownAll(env);
  });

  testWidgets('垃圾栏目页 → 拦下不给读；重新抓正文 → 正常读 + 标题-封面-正文', (tester) async {
    final int blockedId = (await tester.runAsync(_seedBlocked))!;
    await _pump(
      tester,
      blockedId,
      refetcher: (String url, {String? title}) async =>
          MaterialImport.fromFileText(
        fileName: 'refetched.txt',
        title: 'The Quiet Hour',
        text: _good,
      ),
    );

    expect(
      find.byKey(const ValueKey<String>('reader-content-blocked')),
      findsOneWidget,
      reason: '栏目/列表页不能进入正文',
    );
    expect(find.text('这篇没抓到正文'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('reader-dock-toolbox')), findsNothing,
        reason: '拦截时不给翻译/工具坞，避免拿垃圾当文章');
    expect(find.byKey(const ValueKey<String>('reader-blocked-refetch')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('reader-blocked-original')), findsOneWidget);
    // 原垃圾文本不应以正文出现
    expect(find.textContaining('NASA+ Highlights'), findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('reader-blocked-refetch')));
    await _waitForDock(tester);

    expect(find.byKey(const ValueKey<String>('reader-content-blocked')), findsNothing,
        reason: '重抓通过后应进入正常阅读');
    expect(find.byKey(const ValueKey<String>('reader-dock-toolbox')), findsOneWidget);
    expect(find.textContaining('The quiet hour is not an empty calendar'),
        findsOneWidget);

    // 标题 → 插图 → 正文（新需求）
    final double titleY = tester.getTopLeft(find.text('The Quiet Hour')).dy;
    final double coverY =
        tester.getTopLeft(find.byKey(const ValueKey<String>('reader-hero-cover'))).dy;
    final double bodyY = tester
        .getTopLeft(find.textContaining('The quiet hour is not an empty calendar'))
        .dy;
    expect(titleY, lessThan(coverY));
    expect(coverY, lessThan(bodyY));
    expect(find.byKey(const ValueKey<String>('test-hero-image')), findsOneWidget);

    await _dispose(tester);
  });

  testWidgets('重抓回来还是栏目垃圾 → 继续拦，不显示正文', (tester) async {
    final int blockedId = (await tester.runAsync(_seedBlocked))!;
    await _pump(
      tester,
      blockedId,
      refetcher: (String url, {String? title}) async =>
          MaterialImport.fromFileText(
        fileName: 'refetched.txt',
        title: 'The Quiet Hour',
        text: _junk,
      ),
    );
    expect(find.byKey(const ValueKey<String>('reader-content-blocked')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('reader-blocked-refetch')));
    // 等重抓+再体检结束（仍拦截）
    for (var i = 0; i < 24; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
      });
      await tester.pump(const Duration(milliseconds: 80));
    }
    expect(find.byKey(const ValueKey<String>('reader-content-blocked')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('reader-dock-toolbox')), findsNothing);
    expect(find.textContaining('重新抓到的还是不像文章正文'), findsOneWidget);
    await _dispose(tester);
  });
}
