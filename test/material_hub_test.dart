import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/input/material_hub/material_hub_home_view.dart';
import 'package:readflow/screens/input/material_library_screen.dart';
import 'package:readflow/services/material_library.dart';
import 'package:readflow/services/material_need.dart';
import 'package:readflow/services/material_prefs.dart';
import 'package:readflow/services/material_taxonomy.dart';

const String _fontFamily = 'PreviewCJK';

Future<void> _loadFont() async {
  for (final path in <String>[
    r'C:\Windows\Fonts\NotoSansSC-VF.ttf',
    r'C:\Windows\Fonts\Deng.ttf',
  ]) {
    final f = File(path);
    if (!f.existsSync()) continue;
    final bytes =
        Future<ByteData>.value(ByteData.sublistView(f.readAsBytesSync()));
    await (FontLoader('Roboto')..addFont(bytes)).load();
    await (FontLoader(_fontFamily)..addFont(bytes)).load();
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
    final loader = FontLoader('MaterialIcons')
      ..addFont(
          Future<ByteData>.value(ByteData.sublistView(f.readAsBytesSync())));
    await loader.load();
    return;
  }
}

ThemeData _theme() {
  final base = AppTheme.lightTheme;
  return base.copyWith(
    textTheme: base.textTheme.apply(fontFamily: _fontFamily),
    primaryTextTheme: base.primaryTextTheme.apply(fontFamily: _fontFamily),
    filledButtonTheme: FilledButtonThemeData(
      style: base.filledButtonTheme.style?.copyWith(
        textStyle: WidgetStatePropertyAll<TextStyle?>(
          const TextStyle(
              fontFamily: _fontFamily,
              fontSize: 14,
              fontWeight: FontWeight.w700),
        ),
      ),
    ),
    // v2.39：首页「原文链接 / 不感兴趣」用 RfTertiaryButton(TextButton 内核)；
    // flutter_tester 没有系统 CJK 字体，按钮文字样式不挂 fontFamily 会渲染成方框。
    textButtonTheme: TextButtonThemeData(
      style: base.textButtonTheme.style?.copyWith(
        textStyle: WidgetStatePropertyAll<TextStyle?>(
          const TextStyle(
              fontFamily: _fontFamily,
              fontSize: 13,
              fontWeight: FontWeight.w600),
        ),
      ),
    ),
  );
}

ShelfItem _shelf(int id, String title, String kind, double coverage) =>
    ShelfItem(
      id: id,
      title: title,
      titleCn: title,
      kind: kind,
      source: 'npr',
      cefr: 'B2',
      wordCount: 900 + id * 100,
      estMinutes: 5,
      coverage: coverage,
      percent: 0,
      minutesRead: 0,
      pickedWords: 0,
      url: '',
    );

void main() {
  group('材料分类法', () {
    test('四个方向都存在,且子类 id 不重复', () {
      expect(MaterialTaxonomy.all.map((d) => d.id).toSet(), <MaterialDirection>{
        MaterialDirection.need,
        MaterialDirection.topic,
        MaterialDirection.form,
        MaterialDirection.scene,
      });
      for (final d in MaterialTaxonomy.all) {
        final ids = d.subtopics.map((s) => s.id).toList();
        expect(ids.toSet().length, ids.length, reason: '${d.label} 子类 id 重复');
      }
    });

    test('按形式的外刊子类映射到 news', () {
      final sub =
          MaterialTaxonomy.subtopicOf(MaterialDirection.form, 'news');
      expect(sub, isNotNull);
      expect(sub!.kinds, contains('news'));
    });

    test('按场景四个子类齐全', () {
      final labels = MaterialTaxonomy.scene.subtopics.map((s) => s.label);
      expect(labels, containsAll(<String>['应试', '出国旅游', '生活聊天', '生产力英语']));
    });
  });

  group('MaterialNeed(全局推送)', () {
    test('难度档 i+10:覆盖率在 0.90~0.98 的材料排最前', () {
      final need = const MaterialNeed(band: MaterialBand.i10);
      final ranked = need.rank(<ShelfItem>[
        _shelf(1, 'too easy', 'news', 0.99),
        _shelf(2, 'challenge', 'news', 0.95),
        _shelf(3, 'too hard', 'news', 0.85),
      ]);
      expect(ranked.first.title, 'challenge');
    });

    test('目标会影响加权(四六级让 exam/news 更靠前)', () {
      final need = const MaterialNeed(
        band: MaterialBand.any,
        goals: <String>['四六级'],
      );
      final ranked = need.rank(<ShelfItem>[
        _shelf(1, 'plain article', 'article', 0.96),
        _shelf(2, 'cet-4 真题', 'exam', 0.96),
      ]);
      expect(ranked.first.title, contains('cet-4'));
    });

    test('summary 把需求拼成一行', () {
      const need = MaterialNeed(
        band: MaterialBand.i10,
        goals: <String>['四六级'],
        kinds: <String>{'news'},
      );
      expect(need.summary, contains('i+10'));
      expect(need.summary, contains('四六级'));
      expect(need.summary, contains('外刊新闻'));
    });
  });

  testWidgets('材料中心首页(生产组件)真实渲染：发布时间 / 更新于 / 长按预览', (tester) async {
    await _loadFont();
    await _loadIcons();
    addTearDown(tester.view.reset);

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    final DateTime now = DateTime(2026, 12, 16, 10, 0);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: _theme(),
          home: Scaffold(
            backgroundColor: const Color(0xFFF6F6FD),
            body: SafeArea(
              bottom: false,
              child: MaterialHubHomeView(
                need: const MaterialNeed(
                  band: MaterialBand.i10,
                  goals: <String>['四六级'],
                  kinds: <String>{'news'},
                ),
                libraryCount: 128,
                // 固定"现在"与上次拉取时间：日期/更新于文案可断言
                now: now,
                updatedAt: DateTime(2026, 12, 16, 9, 30),
                daily: <MaterialHubDaily>[
                  MaterialHubDaily(
                    title: 'For Ukraine\'s Kherson region, a short ceasefire',
                    titleCn: '对乌克兰赫尔松地区而言,短暂停火',
                    sourceLabel: 'NPR News',
                    sourceId: 'npr',
                    kind: 'news',
                    levelLabel: 'Lv8',
                    knownPercent: 74,
                    wordCount: 1010,
                    estMinutes: 6,
                    summarySentences: 2,
                    accentLabel: '美音',
                    adviceLine: '预计 B1~B2 · 中等',
                    estimateNote:
                        '预计难度按来源/类型估算,不是实测认知率 · 开始阅读后按你的词频算真实认知率',
                    reason: '公开源最新发布的一篇；符合你的目标:四六级',
                    url: 'https://www.npr.org/story/1',
                    publishedAt: DateTime(2026, 12, 16, 8, 0),
                  ),
                  MaterialHubDaily(
                    title: 'A drag queen brings out the best in a small town',
                    titleCn: '变装皇后让小城看见更好的自己',
                    sourceLabel: 'NASA 新闻',
                    sourceId: 'nasa',
                    kind: 'news',
                    levelLabel: 'Lv7',
                    knownPercent: 88,
                    wordCount: 382,
                    estMinutes: 2,
                    summarySentences: 3,
                    accentLabel: '美音',
                    adviceLine: '预计 B1~B2 · 中等',
                    reason: '公开源最新发布的一篇；符合你的目标:四六级',
                    url: 'https://www.nasa.gov/story/2',
                    publishedAt: DateTime(2026, 12, 15, 15, 0),
                  ),
                  MaterialHubDaily(
                    materialId: 42,
                    title: 'The Quiet Hour',
                    titleCn: '安静的一小时',
                    sourceLabel: 'NPR News',
                    kind: 'news',
                    levelLabel: 'Lv7',
                    knownPercent: 86,
                    wordCount: 930,
                    estMinutes: 6,
                    accentLabel: '美音',
                    adviceLine: 'C1 · 舒适区,适合长期积累',
                    reason: '认知率 86%,正好落在你选的 i+10 档',
                    url: 'https://www.npr.org/story/3',
                    fromShelf: true,
                    started: true,
                    activityAt: DateTime(2026, 12, 13, 21, 0),
                  ),
                ],
                onOpenDaily: (_) {},
                onOpenOriginal: (_) {},
                onShuffleDaily: () {},
                onHideDaily: (_) {},
                onOpenNeed: () {},
                onOpenDirection: (_) {},
                onOpenLibrary: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    // 新设计的层级都在：今日精读 / 找材料 / 三个方向 / 两个资源入口
    expect(find.text('今日精读'), findsWidgets);
    expect(find.text('找材料'), findsOneWidget);
    expect(find.text('按题材'), findsOneWidget);
    expect(find.text('按形式'), findsOneWidget);
    expect(find.text('按场景'), findsOneWidget);
    expect(find.text('我的材料库'), findsOneWidget);
    expect(find.text('我的书架'), findsOneWidget);

    // 发布时间与"更新于"必须看得见（用户 12-16：材料中心没有发布时间）
    expect(find.text('今天发布'), findsOneWidget);
    expect(find.textContaining('12 月 16 日 · 更新于 09:30'), findsOneWidget);
    // 卡片上的操作都在（v2.40 轮播：相邻卡也会被 build，按"可点/可见"断言当前卡）
    expect(find.text('开始阅读').hitTestable(), findsOneWidget);
    expect(find.text('换一篇').hitTestable(), findsOneWidget);
    expect(find.text('原文链接').hitTestable(), findsOneWidget);
    expect(find.byTooltip('不感兴趣').hitTestable(), findsOneWidget);

    // 先截"干净首页"(长按会把预览弹层也截进去)
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 3);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      Directory('build/ui_real').createSync(recursive: true);
      File('build/ui_real/material_hub_home.png')
          .writeAsBytesSync(bytes!.buffer.asUint8List());
      image.dispose();
    });

    // 长按今日精读卡 → 预览完整信息/推荐理由(用户 11/04 要求)
    await tester.longPress(
      find.text("For Ukraine's Kherson region, a short ceasefire").hitTestable(),
    );
    await tester.pumpAndSettle();
    expect(find.text('为什么推这篇'), findsOneWidget);
    // 预览里也能看到来源与发布时间
    expect(find.textContaining('今天发布'), findsWidgets);
  });

  group('材料库分组(浏览/导入分开管理)', () {
    test('浏览记录按来源分组,组内按 id 倒序', () {
      final groups = groupBrowsedBySource(<ShelfItem>[
        _shelf(1, 'a', 'news', 0.95).copyWithSource('npr'),
        _shelf(2, 'b', 'news', 0.95).copyWithSource('npr'),
        _shelf(3, 'c', 'news', 0.95).copyWithSource('gutenberg'),
      ]);
      expect(groups.length, 2);
      final npr = groups.firstWhere((g) => g.id == 'src:npr');
      expect(npr.items.map((e) => e.id).toList(), <int>[2, 1]);
    });

    test('外部导入按分组名分组,"未分组"排最后', () {
      final groups = groupImportedByGroupName(<ShelfItem>[
        _shelf(1, 'a', 'book', 0.95)
            .copyWithOriginGroup('import', '新视野教材'),
        _shelf(2, 'b', 'article', 0.95)
            .copyWithOriginGroup('import', ''),
        _shelf(3, 'c', 'article', 0.95)
            .copyWithOriginGroup('import', '新视野教材'),
      ]);
      expect(groups.length, 2);
      expect(groups.first.label, '新视野教材');
      expect(groups.last.label, '未分组');
      expect(groups.first.items.length, 2);
    });
  });
}

/// 测试专用:改来源(ShelfItem 是 const 模型,用扩展方法造数据)
extension on ShelfItem {
  ShelfItem copyWithSource(String source) => ShelfItem(
        id: id,
        title: title,
        titleCn: titleCn,
        kind: kind,
        source: source,
        cefr: cefr,
        wordCount: wordCount,
        coverage: coverage,
        estMinutes: estMinutes,
        percent: percent,
        minutesRead: minutesRead,
        pickedWords: pickedWords,
        url: url,
      );

  ShelfItem copyWithOriginGroup(String origin, String group) => ShelfItem(
        id: id,
        title: title,
        titleCn: titleCn,
        kind: kind,
        source: source,
        group: group,
        origin: origin,
        cefr: cefr,
        wordCount: wordCount,
        coverage: coverage,
        estMinutes: estMinutes,
        percent: percent,
        minutesRead: minutesRead,
        pickedWords: pickedWords,
        url: url,
      );
}
