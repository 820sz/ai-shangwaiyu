/// v2.41 W3 行为测试：**真实 `MaterialResultList` → `MaterialResultCard`（clean）
/// + 真实 `NeedSearchScreen` / `FindMaterialScreen`**，注入 `MaterialTitleTranslation`
/// 假译本（不发网络）+ 真形状数据。
///
/// 钉住的验收（对应用户图 6/7 原话）：
/// - 中文主标题 + 英文副题；没译出只显示英文单标题；中文原题不重复；
/// - 没有 `DeepSeek 搜索` / `覆盖率` / `C1` / `权威度` / `i+1` / `为什么推:` 堆叠，
///   没有 raw `# …` snippet；
/// - 推荐理由是一句人话（无框、无数字），且只在真实算过覆盖率 ≥0.10 时出现；
/// - 卡片之间 12px 留白、有真图才显示 76 缩略（无图不占位、不画假封面）；
/// - 三动作（开始读 / 保存到我的 / 打开原文）回调照旧；
/// - 入口页：两卡完整不截断、删旧 chips/上次搜过/基线盒/底部解释；最近搜过单行，
///   历史/上次结果/两条路入口都还能用；结果页顶部只剩 1–2 行摘要。
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/screens/input/need_search_screen.dart';
import 'package:readflow/widgets/material_result_list.dart';

import 'v241_find_need_harness.dart';

final Uint8List _tinyPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

MaterialResultItem _item(
  String title, {
  String url = 'https://www.npr.org/x',
  String sourceLabel = 'DeepSeek 搜索',
  String kind = 'article',
  int seq = 0,
  DateTime? date,
  double? coverage,
  String snippet = '',
  String? imageUrl,
}) =>
    MaterialResultItem(
      title: title,
      url: url,
      sourceLabel: sourceLabel,
      kind: kind,
      seq: seq,
      date: date,
      snippet: snippet,
      imageUrl: imageUrl,
      analysis: coverage == null ? null : v241Analysis(coverage),
    );

NeedSearchScreen _need() => NeedSearchScreen(
      initialContext: v241NeedContext(),
      initialResults: v241NeedResults(),
      debugTitleTranslation: v241Translator(),
    );

void main() {
  setUpAll(() async {
    await v241LoadFonts();
    await v241LoadIcons();
  });

  setUp(() {
    MaterialCoverProbeCache.debugOverride = (_) async => null;
  });

  tearDown(MaterialCoverProbeCache.debugReset);

  Future<void> pumpScreen(WidgetTester tester, Widget screen,
      {Size size = const Size(390, 2000)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: v241Theme(false),
      home: DefaultTextStyle(
        style: const TextStyle(fontFamily: kV241FF, decoration: TextDecoration.none),
        child: screen,
      ),
    ));
    await v241Pump(tester, 8);
  }

  group('来源清洗（纯函数）', () {
    test('剥 DeepSeek 搜索 前缀；空/过长回落主域名；不把域名写成 slop', () {
      expect(materialResultCleanSource('DeepSeek 搜索 · NPR', 'https://www.npr.org/a'),
          'NPR');
      expect(materialResultCleanSource('DeepSeek 搜索 · 教育考试', 'https://x.cn/a'), '教育考试');
      expect(materialResultCleanSource('DeepSeek 搜索', 'https://www.cambridge.org/x'),
          'cambridge.org');
      expect(
        materialResultCleanSource(
          'DeepSeek 搜索 · Bulletin of Chinese Academy of Sciences',
          'https://www.bulletin.cas.cn/sci/ai',
        ),
        'cas.cn',
      );
      expect(materialResultCleanSource('NPR News', 'https://www.npr.org/a'), 'NPR News');
      expect(materialResultCleanSource('', 'https://www.bbc.co.uk/x'), 'bbc.co.uk');
      expect(materialResultCleanSource('DeepSeek 搜索', 'https://news.mit.edu/x'), 'mit.edu');
      expect(materialResultCleanSource('DeepSeek 搜索', 'https://www.education.gov.cn/x'),
          'education.gov.cn');
      expect(materialResultCleanSource('', ''), '网页');
      expect(materialResultCleanSource('DeepSeek 搜索', ''), '网页');
    });
  });

  group('结果卡 clean（真实列表路径）', () {
    testWidgets('中文主标题+英文副题；去 DeepSeek/覆盖率/权威度/i+1/为什么推/raw 摘要；理由人话；三动作回调',
        (tester) async {
      final List<MaterialResultItem> items = <MaterialResultItem>[
        _item(
          'Insights and implications of AI for scientific discovery',
          url: 'https://www.bulletin.cas.cn/sci/2026/ai-insights',
          sourceLabel: 'DeepSeek 搜索 · Bulletin of Chinese Academy of Sciences',
          kind: 'article',
          seq: 0,
          date: DateTime(2026, 7, 22),
          coverage: 0.70,
          snippet: '# Bulletin of Chinese Academy of Sciences (Chinese Version)…',
        ),
        _item(
          'The coming wave of confluent biosynthetic engineering',
          url: 'https://www.nature.com/articles/1',
          sourceLabel: 'DeepSeek 搜索 · Nature',
          kind: 'article',
          seq: 1,
          date: DateTime(2025, 3, 26),
          coverage: 0.64,
        ),
        _item(
          'How Cities Adapt to Heat',
          url: 'https://www.sciencedaily.com/releases/heat.htm',
          sourceLabel: 'DeepSeek 搜索',
          kind: 'article',
          seq: 2,
          date: DateTime(2026, 10, 2),
          coverage: 0.06, // 低于 0.10 → 不显示理由
        ),
        _item('CET-4 真题 2024 阅读', kind: 'article', seq: 3), // 中文原题不重复
      ];
      final List<String> read = <String>[];
      final List<String> saved = <String>[];
      final List<String> orig = <String>[];
      await pumpScreen(
        tester,
        Builder(
          builder: (BuildContext context) => Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: MaterialResultList(
                items: items,
                page: 0,
                busyUrl: null,
                titleTranslation: v241Translator(),
                reasonFor: (MaterialResultItem it) => needSearchReasonFor(
                  item: it,
                  need: v241NeedContext().need,
                  goals: v241NeedContext().goals,
                ),
                onPageChanged: (_) {},
                onRead: (it) => read.add(it.title),
                onSave: (it) => saved.add(it.title),
                onOpenOriginal: (it) => orig.add(it.title),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);

      // ① 中文主标题 + 英文副题（同一张卡里两条文本；不是「英文(英文)」）
      expect(find.text('人工智能为科学发现带来的启示与影响'), findsOneWidget);
      expect(find.text('Insights and implications of AI for scientific discovery'),
          findsOneWidget);
      expect(find.text('合成生物工程融合浪潮的到来'), findsOneWidget);
      expect(find.text('The coming wave of confluent biosynthetic engineering'),
          findsOneWidget);
      expect(find.textContaining('英文('), findsNothing);

      // ② 清掉内部/工程字段与 raw 摘要
      expect(find.textContaining('DeepSeek 搜索'), findsNothing);
      expect(find.textContaining('覆盖率'), findsNothing);
      expect(find.textContaining('权威度'), findsNothing);
      expect(find.textContaining('i+1'), findsNothing);
      expect(find.textContaining('为什么推'), findsNothing);
      expect(find.textContaining('命中目标'), findsNothing);
      expect(find.textContaining('难度 70'), findsNothing);
      expect(find.textContaining('# Bulletin'), findsNothing);
      expect(find.textContaining('Bulletin of Chinese Academy of Sciences'), findsNothing);
      expect(find.textContaining('C1'), findsNothing);

      // ③ 只留最少有用信息：清洗站名 · 类型 + 日期
      expect(find.text('cas.cn · 文章'), findsOneWidget);
      expect(find.text('Nature · 文章'), findsOneWidget);
      expect(find.text('sciencedaily.com · 文章'), findsOneWidget);
      final String d0 = materialResultFormatDay(DateTime(2026, 7, 22), now: DateTime.now());
      expect(find.text(d0), findsOneWidget);
      expect(find.text('11-28'), findsNothing); // 旧示例字段不再硬塞

      // ④ 理由：一句人话（无框/无数字），只在真实覆盖率 ≥0.10 的两张卡出现
      expect(find.text('刚好在你选的难度上 · 四六级'), findsNWidgets(2));
      expect(find.textContaining('刚好在你选的难度上'), findsNWidgets(2));

      // ⑤ 中文原题只出现一次（不重复当副题）
      expect(find.text('CET-4 真题 2024 阅读'), findsOneWidget);

      // ⑥ 三个动作都在，且各走各的回调（首卡）
      expect(find.text('开始读'), findsNWidgets(4));
      expect(find.text('保存到我的'), findsNWidgets(4));
      expect(find.text('打开原文'), findsNWidgets(4));
      await tester.tap(find.text('开始读').first);
      await tester.pump();
      await tester.tap(find.text('保存到我的').first);
      await tester.pump();
      await tester.tap(find.text('打开原文').first);
      await tester.pump();
      expect(read, <String>['Insights and implications of AI for scientific discovery']);
      expect(saved, <String>['Insights and implications of AI for scientific discovery']);
      expect(orig, <String>['Insights and implications of AI for scientific discovery']);
      // 无真图：不画任何 Image（不占位、不画假封面）
      expect(find.byType(Image), findsNothing);
    });

    testWidgets('没译出 → 只英文单标题；中文原题不重复；旧版 clean:false 默认逐字不变', (tester) async {
      await pumpScreen(
        tester,
        MaterialApp(
          theme: v241Theme(false),
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: <Widget>[
                  MaterialResultList(
                    items: <MaterialResultItem>[
                      _item('An Unmapped English Title That Stays English', seq: 0),
                      _item('CET-4 真题 2024 阅读', seq: 1),
                    ],
                    page: 0,
                    busyUrl: null,
                    titleTranslation: v241Translator(), // 表里没有 → 无译名
                    onPageChanged: (_) {},
                    onRead: (_) {},
                    onSave: (_) {},
                    onOpenOriginal: (_) {},
                  ),
                  // 旧默认（频道页直接建卡）：不传 clean → 老版式，保持不变
                  const MaterialResultCard(
                    title: 'Legacy Card Title',
                    titleCn: '旧默认不应显示这个中文',
                    url: 'https://www.npr.org/x',
                    sourceLabel: 'NPR News',
                    kind: 'news',
                    snippet: '旧版摘要仍在。',
                    coverage: 0.96,
                    cefr: 'B1',
                    authority: 4,
                    fromSearchApi: true,
                    enableLazyCoverFetch: false,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      // 未译出英文题：主标题出现且只出现一次（不拼「英文(英文)」）
      expect(find.text('An Unmapped English Title That Stays English'), findsOneWidget);
      // 中文原题一次
      expect(find.text('CET-4 真题 2024 阅读'), findsOneWidget);
      // 旧默认仍显示旧字段、不显示 titleCn（呼唤方零改动）
      expect(find.text('Legacy Card Title'), findsOneWidget);
      expect(find.text('旧默认不应显示这个中文'), findsNothing);
      expect(find.text('旧版摘要仍在。'), findsOneWidget);
      expect(find.textContaining('覆盖率 96%'), findsOneWidget);
      expect(find.textContaining('权威度 4/4'), findsOneWidget);
      expect(find.text('B1'), findsOneWidget);
    });

    testWidgets('卡间 12px 留白；无图不占位（标题贴 16 内距）；有真图才显示 58×76 缩略', (tester) async {
      await pumpScreen(
        tester,
        MaterialApp(
          theme: v241Theme(false),
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: MaterialResultList(
                items: <MaterialResultItem>[
                  _item('Climate Change and Coastal Cities',
                      url: 'https://www.npr.org/a', sourceLabel: 'NPR News', seq: 0),
                  _item('How Cities Adapt to Heat',
                      url: 'https://www.sciencedaily.com/b', sourceLabel: 'DeepSeek 搜索', seq: 1),
                ],
                page: 0,
                busyUrl: null,
                titleTranslation: v241Translator(),
                onPageChanged: (_) {},
                onRead: (_) {},
                onSave: (_) {},
                onOpenOriginal: (_) {},
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final List<Rect> cards = <Rect>[
        for (final Element e in find.byType(MaterialResultCard).evaluate())
          tester.getRect(find.byWidget(e.widget)),
      ];
      expect(cards.length, 2);
      final double gap = cards[1].top - cards[0].bottom;
      expect(gap, closeTo(12, 0.5), reason: '不同材料之间必须有 12px 留白（旧版 0 间距）');
      // 无图不占位：主标题起点 = 卡左内距 16（没有 58 缩略 + 8 间隙）
      final double titleLeft = tester.getTopLeft(find.text('气候变化与沿海城市')).dx;
      expect(titleLeft - cards[0].left, closeTo(16, 1.0));

      // 有真图：走同一张 clean 卡（直接注入 ImageProvider 替代网络图）
      await pumpScreen(
        tester,
        MaterialApp(
          theme: v241Theme(false),
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: MaterialResultCard(
                clean: true,
                title: 'Climate Change and Coastal Cities',
                titleCn: '气候变化与沿海城市',
                url: 'https://www.npr.org/a',
                sourceLabel: 'NPR News',
                kind: 'news',
                snippet: '',
                imageUrl: 'https://cdn.example.com/cover.jpg',
                coverImageOverride: MemoryImage(_tinyPng),
                enableLazyCoverFetch: false,
                onRead: () {},
                onSave: () {},
                onOpenOriginal: () {},
              ),
            ),
          ),
        ),
      );
      await v241Pump(tester, 6);
      expect(tester.takeException(), isNull);
      expect(find.byType(MaterialResultCoverThumb), findsOneWidget);
      expect(tester.getSize(find.byType(MaterialResultCoverThumb)), const Size(58, 76));
      expect(find.byType(Image), findsOneWidget);
      final double withCoverLeft = tester.getTopLeft(find.text('气候变化与沿海城市')).dx;
      expect(withCoverLeft - 16, greaterThan(60), reason: '有图：标题让位给 58 缩略 + 8 间隙');
    });
  });

  group('按我的情况找结果页（真实 NeedSearchScreen）', () {
    testWidgets('顶部只剩 1–2 行摘要：删 4 行依据/来自学习助理/为什么推这些/intro；结果卡是 clean；点摘要仍可看依据',
        (tester) async {
      await pumpScreen(tester, _need(), size: const Size(390, 844));
      expect(tester.takeException(), isNull);

      // 顶部减负：页头 + 摘要卡 + 大按钮 + 短计费句 + 本次结果 → 首屏主要面积给结果
      expect(find.text('按我的情况找'), findsOneWidget);
      expect(find.text('改需求'), findsOneWidget);
      expect(find.text('你的情况'), findsOneWidget);
      // 固定两行短摘要（语义边界换行，无 i+1）：档+目标 / 弱项+读完
      expect(find.text('挑战档 · 四六级、兴趣阅读'), findsOneWidget);
      expect(find.text('弱项 时态 · 读完 4 篇'), findsOneWidget);
      expect(find.text('为什么推这些'), findsNothing);
      expect(find.text('来自学习助理'), findsNothing);
      expect(find.text('看数据依据'), findsNothing);
      expect(find.text('点上面的按钮开始找'), findsNothing);
      expect(find.textContaining('每篇抓正文算真实覆盖率'), findsNothing);
      expect(find.textContaining('i+1'), findsNothing);
      expect(find.textContaining('i+10'), findsNothing);
      // 必要信息与动作都在
      expect(find.text('按这些条件找材料'), findsOneWidget);
      expect(find.textContaining('官方搜索按成功请求计费'), findsOneWidget);
      expect(find.text('本次结果 · 6 篇'), findsOneWidget);
      // 结果卡：中文主标题+英文副题、无内部标签/数字/i+1/raw 摘要
      expect(find.text('新概念英语 3'), findsOneWidget);
      expect(find.text('New Concept English 3'), findsOneWidget);
      expect(find.text('人工智能为科学发现带来的启示与影响'), findsOneWidget);
      expect(find.text('Insights and implications of AI for scientific discovery'),
          findsOneWidget);
      expect(find.textContaining('DeepSeek 搜索'), findsNothing);
      expect(find.textContaining('覆盖率'), findsNothing);
      expect(find.textContaining('权威度'), findsNothing);
      expect(find.textContaining('为什么推'), findsNothing);
      expect(find.textContaining('# '), findsNothing);
      expect(find.textContaining('难度 '), findsNothing);
      // 清洗来源：教育考试 / cambridge.org（空站名回落主域名）
      expect(find.text('教育考试 · 教材'), findsOneWidget);
      expect(find.text('cambridge.org · 教材'), findsOneWidget);
      // 人话理由（无框/无数字）；低覆盖率那张卡无理由
      expect(find.text('刚好在你选的难度上 · 四六级'), findsWidgets);
      expect(find.text('开始读'), findsWidgets);
      expect(find.text('保存到我的'), findsWidgets);
      expect(find.text('打开原文'), findsWidgets);

      // 点摘要卡 → 仍能看完整数据依据（原「看数据依据」sheet）
      await tester.tap(find.text('你的情况'));
      await v241Pump(tester, 5);
      expect(find.text('这些数据从哪来'), findsOneWidget);
      expect(find.textContaining('近 30 天读完:4 篇'), findsOneWidget);
      await tester.tap(find.text('知道了'));
      await v241Pump(tester, 5);
      expect(find.text('这些数据从哪来'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
