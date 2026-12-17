/// v2.41 W3「找材料入口 + 按我的情况找」测试/渲染公共脚手架：
/// 字体/主题、注入式中文标题译名（`MaterialTitleTranslation(translator: …)` 假实现，
/// 不发网络）、真实形状的 `FindNeedContext` / `MaterialResultItem` 数据、出图。
///
/// 图片写到 `docs/ui-preview/{plan|real}/`；屏幕逻辑全部走**生产组件**
/// （`FindMaterialScreen` / `NeedSearchScreen` / `MaterialResultList`），
/// 只有数据/译文/时钟是注入的。
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/config/theme.dart';
import 'package:readflow/models/learner_model.dart';
import 'package:readflow/services/find_need_context.dart';
import 'package:readflow/services/input_prefs.dart';
import 'package:readflow/services/material_library.dart';
import 'package:readflow/services/material_need.dart';
import 'package:readflow/services/material_prefs.dart';
import 'package:readflow/services/material_title_translation.dart';
import 'package:readflow/services/tutor_insights.dart';
import 'package:readflow/widgets/material_result_list.dart';

const String kV241FF = 'PreviewCJK';

Future<void> v241LoadFonts() async {
  for (final String p in <String>[
    r'C:\Windows\Fonts\NotoSansSC-VF.ttf',
    r'C:\Windows\Fonts\Deng.ttf',
    r'C:\Windows\Fonts\msyh.ttc',
  ]) {
    final File f = File(p);
    if (!f.existsSync()) continue;
    final ByteData b = ByteData.sublistView(f.readAsBytesSync());
    await (FontLoader('Roboto')..addFont(Future<ByteData>.value(b))).load();
    await (FontLoader('Ahem')..addFont(Future<ByteData>.value(b))).load();
    await (FontLoader(kV241FF)..addFont(Future<ByteData>.value(b))).load();
    return;
  }
}

Future<void> v241LoadIcons() async {
  for (final String p in <String>[
    r'D:\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf',
    r'C:\flutter\bin\cache\artifacts\material_fonts\MaterialIcons-Regular.otf',
  ]) {
    final File f = File(p);
    if (!f.existsSync()) continue;
    await (FontLoader('MaterialIcons')
          ..addFont(Future<ByteData>.value(
              ByteData.sublistView(f.readAsBytesSync()))))
        .load();
    return;
  }
}

ThemeData v241Theme(bool dark) {
  final ThemeData base = dark ? AppTheme.darkTheme : AppTheme.lightTheme;
  return base.copyWith(
    textTheme: base.textTheme.apply(fontFamily: kV241FF),
    primaryTextTheme: base.primaryTextTheme.apply(fontFamily: kV241FF),
    filledButtonTheme: FilledButtonThemeData(
      style: base.filledButtonTheme.style?.copyWith(
        textStyle: WidgetStatePropertyAll<TextStyle?>(
          const TextStyle(
              fontFamily: kV241FF, fontSize: 13, fontWeight: FontWeight.w700),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: base.textButtonTheme.style?.copyWith(
        textStyle: WidgetStatePropertyAll<TextStyle?>(
          const TextStyle(fontFamily: kV241FF, fontSize: 13),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: base.outlinedButtonTheme.style?.copyWith(
        textStyle: WidgetStatePropertyAll<TextStyle?>(
          const TextStyle(fontFamily: kV241FF, fontSize: 13),
        ),
      ),
    ),
  );
}

/// 假译名表：英文原题 → 中文主标题（真实形状，不含「英文(英文)」）。
const Map<String, String> kV241TitleCn = <String, String>{
  'Insights and implications of AI for scientific discovery':
      '人工智能为科学发现带来的启示与影响',
  'The coming wave of confluent biosynthetic engineering':
      '合成生物工程融合浪潮的到来',
  'Climate Change and Coastal Cities': '气候变化与沿海城市',
  'How Cities Adapt to Heat': '城市如何应对高温',
  'New Concept English 3': '新概念英语 3',
  'English Grammar in Use (Intermediate)': '剑桥中级英语语法',
  'The Art of Small Talk': '闲聊的艺术',
  'Reading Comprehension Strategies': '阅读理解策略',
  'The Gift of the Magi': '麦琪的礼物',
  'Why Reading Slowly Helps': '为什么慢读更有用',
};

/// 注入假 translator 的 `MaterialTitleTranslation`；**不发网络**。
/// 没在表里的标题不返回 → 卡片回落英文主标题（测试无译文分支）。
MaterialTitleTranslation v241Translator() =>
    MaterialTitleTranslation(translator: (List<String> titles) async {
      final Map<String, String> out = <String, String>{};
      for (final String t in titles) {
        final String? cn = kV241TitleCn[t.trim()];
        if (cn != null) out[t] = cn;
      }
      return out;
    });

/// 与 `find_material_render_test._richContext` 同形状：i+10 挑战 / 四六级·兴趣阅读 /
/// 时态 8 次 · 冠词 5 次 / 近 30 天读完 4 篇 · 180 词/分 / 读过 2 篇。
FindNeedContext v241NeedContext({bool empty = false}) => empty
    ? FindNeedContext(
        need: const MaterialNeed(),
        prefs: InputPreferences(),
        model: LearnerModel(),
      )
    : FindNeedContext(
        need: const MaterialNeed(
            band: MaterialBand.i10, goals: <String>['四六级']),
        prefs: InputPreferences(
          examGoals: const <String>['四六级', '兴趣阅读'],
          interests: const <String>['science', 'history'],
          blockedTopics: const <String>['影视娱乐'],
          dailyMinutes: 25,
        ),
        model: LearnerModel(),
        insight: const InsightSource(
          vocabEstimate: 4200,
          vocabCi: 350,
          cefr: 'B1',
          errorTagCounts: <String, int>{'时态': 8, '冠词': 5},
          readingWpm: 180,
          materialsFinished30d: 4,
          materialsReading: 2,
          dailyMinutes: 25,
          examGoals: <String>['四六级', '兴趣阅读'],
        ),
      );

MaterialAnalysis v241Analysis(double coverage) => MaterialAnalysis(
      wordCount: 760,
      uniqueWords: 320,
      newTypes: 40,
      estMinutes: 6,
      coverage: coverage,
      knownTokenRatio: coverage,
      newWordDensity: 4,
      cefr: 'B1',
      topNewWords: const <String>[],
    );

/// 按需找结果（6 条，覆盖：长英文题→中文主标题、站名清洗、空站名回落主域名、
/// 低覆盖率无理由、中文原题不重复、封面缺省）。日期/来源均按真实形状。
List<MaterialResultItem> v241NeedResults() => <MaterialResultItem>[
      MaterialResultItem(
        title: 'New Concept English 3',
        url: 'https://www.neea.edu.cn/cet/nce3',
        sourceLabel: 'DeepSeek 搜索 · 教育考试',
        kind: 'textbook',
        snippet: '经典教材,长难句密度高,适合系统补语法与表达。',
        seq: 0,
        date: DateTime(2026, 12, 12),
        analysis: v241Analysis(0.96),
        fromSearchApi: true,
        authority: 4,
      ),
      MaterialResultItem(
        title: 'English Grammar in Use (Intermediate)',
        url: 'https://www.cambridge.org/grammar-in-use',
        sourceLabel: 'DeepSeek 搜索',
        kind: 'textbook',
        snippet: '按语法点分章,正好补你的弱项「时态」。',
        seq: 1,
        date: DateTime(2026, 11, 28),
        analysis: v241Analysis(0.94),
        fromSearchApi: true,
        authority: 4,
      ),
      MaterialResultItem(
        title: 'Insights and implications of AI for scientific discovery',
        url: 'https://www.bulletin.cas.cn/sci/2026/ai-insights',
        sourceLabel: 'DeepSeek 搜索 · Bulletin of Chinese Academy of Sciences',
        kind: 'article',
        snippet: '# Bulletin of Chinese Academy of Sciences (Chinese Version)…',
        seq: 2,
        date: DateTime(2026, 7, 22),
        analysis: v241Analysis(0.70),
        fromSearchApi: true,
        authority: 4,
      ),
      MaterialResultItem(
        title: 'The coming wave of confluent biosynthetic engineering',
        url: 'https://www.nature.com/articles/s41587-025-0001',
        sourceLabel: 'DeepSeek 搜索 · Nature',
        kind: 'paper',
        snippet: 'The coming wave of confluent biosynthetic, bio…',
        seq: 3,
        date: DateTime(2025, 3, 26),
        analysis: v241Analysis(0.64),
        fromSearchApi: true,
        authority: 4,
      ),
      MaterialResultItem(
        title: 'Climate Change and Coastal Cities',
        url: 'https://www.npr.org/2026/12/15/climate-cities',
        sourceLabel: 'NPR News',
        kind: 'news',
        snippet: 'NPR 报道:海平面上升正在改变沿海城市的基础设施规划与迁移政策。',
        seq: 4,
        date: DateTime(2026, 12, 15),
        analysis: v241Analysis(0.97),
      ),
      MaterialResultItem(
        title: 'How Cities Adapt to Heat',
        url: 'https://www.sciencedaily.com/releases/2026/10/heat.htm',
        sourceLabel: 'DeepSeek 搜索',
        kind: 'news',
        snippet: '科学新闻:城市热岛与适应策略,科普英语常见句式。',
        seq: 5,
        date: DateTime(2026, 10, 2),
        analysis: v241Analysis(0.06), // 低于阈值 → 不出现理由
        fromSearchApi: true,
      ),
    ];

/// 自由搜结果（共用 clean 卡：同样中文主标题+英文副题、无内部标签、卡间 12px）。
List<MaterialResultItem> v241FreeResults() => <MaterialResultItem>[
      MaterialResultItem(
        title: 'Climate Change and Coastal Cities',
        url: 'https://www.npr.org/2026/12/15/climate-cities',
        sourceLabel: 'DeepSeek 搜索 · NPR',
        kind: 'news',
        snippet: 'NPR 报道:海平面上升正在改变沿海城市的基础设施规划。',
        seq: 0,
        date: DateTime(2026, 12, 15),
      ),
      MaterialResultItem(
        title: 'The Art of Small Talk',
        url: 'https://www.bbc.co.uk/learningenglish/small-talk',
        sourceLabel: 'DeepSeek 搜索 · BBC',
        kind: 'podcast',
        snippet: '6 Minute English:口语材料。',
        seq: 1,
        date: DateTime(2026, 11, 8),
      ),
      MaterialResultItem(
        title: 'The Gift of the Magi',
        url: 'https://www.gutenberg.org/ebooks/7256',
        sourceLabel: 'DeepSeek 搜索',
        kind: 'book',
        snippet: 'O. Henry 经典短篇。',
        seq: 2,
        date: DateTime(2026, 10, 20),
      ),
      MaterialResultItem(
        title: 'CET-4 真题 2024 阅读',
        url: 'https://www.neea.edu.cn/cet4/2024',
        sourceLabel: 'DeepSeek 搜索 · 教育考试',
        kind: 'exam',
        seq: 3,
        date: DateTime(2026, 9, 1),
      ),
    ];

void v241PhoneView(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// 推帧等待（有界；不 pumpAndSettle，避免译者/动画等真实异步卡住）。
Future<void> v241Pump(WidgetTester tester, [int rounds = 6]) async {
  for (int i = 0; i < rounds; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

/// 出一个真实渲染图：`docs/ui-preview/{subdir}/{name}.png`（390×844@2x=780×1688，
/// 系统字号 [textScale] 可调；[scroll] > 0 先竖向拖列表再截）。
Future<void> v241Shoot(
  WidgetTester tester,
  Widget screen, {
  required String name,
  String subdir = 'plan',
  bool dark = false,
  double textScale = 1.0,
  double scroll = 0,
  double pixelRatio = 2,
}) async {
  v241PhoneView(tester);
  final GlobalKey key = GlobalKey();
  await tester.pumpWidget(
    RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: v241Theme(dark),
        builder: (BuildContext context, Widget? child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: true,
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
        home: screen,
      ),
    ),
  );
  await v241Pump(tester);
  expect(tester.takeException(), isNull, reason: '$name 有布局异常(overflow?)');
  if (scroll > 0) {
    final Finder vertical = find.byWidgetPredicate(
      (Widget w) => w is ListView && w.scrollDirection == Axis.vertical,
    );
    await tester.drag(vertical.first, Offset(0, -scroll),
        warnIfMissed: false);
    await v241Pump(tester, 8);
    expect(tester.takeException(), isNull, reason: '$name 滚动后有布局异常');
  }
  final RenderRepaintBoundary boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final ui.Image image = await boundary.toImage(pixelRatio: pixelRatio);
    final ByteData? bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final Directory dir = Directory('docs/ui-preview/$subdir');
    dir.createSync(recursive: true);
    File('${dir.path}/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}
