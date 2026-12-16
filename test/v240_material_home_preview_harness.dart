/// v2.40 材料中心首页 · **今日精读横滑轮播**方案预览稿的公共件：
/// 字体/主题、假数据、整页装配（复用生产页头/方向/资源/卡片组件）与出图。
///
/// 出图：`docs/ui-preview/plan/v240-home-carousel-{light,dark}.png`（第 1 张，右侧露
/// 第 2 张边）与 `v240-home-carousel-page2-{light,dark}.png`（横滑到第 2 张、计数
/// `2 / 4`）。确认后新轮播搬进生产 `material_hub_daily.dart`，实图改由
/// `v240_material_home_render_test.dart` 用生产 `MaterialHubHomeView` 渲染。
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/input/material_hub/material_hub_daily.dart';
import 'package:readflow/screens/input/material_hub/material_hub_header.dart';
import 'package:readflow/screens/input/material_hub/material_hub_sections.dart';
import 'package:readflow/services/material_daily.dart';
import 'package:readflow/services/material_need.dart';
import 'package:readflow/services/material_prefs.dart';
import 'package:readflow/widgets/rf/rf.dart';

const String v240FF = 'PreviewCJK';
const String v240PlanDir = r'D:\readflow\docs\ui-preview\plan';

Future<void> v240LoadFonts() async {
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
    await (FontLoader(v240FF)..addFont(Future<ByteData>.value(b))).load();
    return;
  }
}

Future<void> v240LoadIcons() async {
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

ThemeData v240Theme(bool dark) {
  final ThemeData base = dark ? AppTheme.darkTheme : AppTheme.lightTheme;
  return base.copyWith(
    textTheme: base.textTheme.apply(fontFamily: v240FF),
    primaryTextTheme: base.primaryTextTheme.apply(fontFamily: v240FF),
    // flutter_tester 无系统 CJK 字体：TextButton 按钮文字样式不带 fontFamily 会变方框
    textButtonTheme: TextButtonThemeData(
      style: base.textButtonTheme.style?.copyWith(
        textStyle: WidgetStatePropertyAll<TextStyle?>(
          const TextStyle(
            fontFamily: v240FF,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ),
  );
}

const MaterialNeed kV240Need = MaterialNeed(
  band: MaterialBand.i10,
  goals: <String>['四六级'],
  kinds: <String>{'news'},
);

List<MaterialHubDaily> v240Daily(DateTime now) {
  final DateTime day = DateTime(now.year, now.month, now.day);
  return <MaterialHubDaily>[
    MaterialHubDaily(
      title: "For Ukraine's Kherson region, a short ceasefire",
      titleCn: '对乌克兰赫尔松地区而言，短暂停火',
      sourceLabel: 'NPR News',
      sourceId: 'npr',
      kind: 'news',
      levelLabel: 'Lv8',
      knownPercent: 74,
      wordCount: 1010,
      estMinutes: 6,
      accentLabel: '美音',
      adviceLine: '预计 B1~B2 · 中等',
      reason: '公开源最新发布的一篇；符合你的目标：四六级',
      url: 'https://www.npr.org/2026/12/15/kherson-ceasefire',
      publishedAt: day.add(const Duration(minutes: 5)),
    ),
    MaterialHubDaily(
      title: "NASA's Artemis II crew completes a final rehearsal",
      titleCn: 'NASA「阿耳忒弥斯 2 号」乘组完成最后一次演练',
      sourceLabel: 'NASA 新闻',
      sourceId: 'nasa',
      kind: 'news',
      levelLabel: 'Lv7',
      knownPercent: 71,
      wordCount: 860,
      estMinutes: 5,
      accentLabel: '美音',
      adviceLine: '预计 B1~B2 · 中等',
      reason: '公开源最新发布的一篇；符合你的目标：四六级',
      url: 'https://www.nasa.gov/2026/12/15/artemis-rehearsal',
      publishedAt:
          day.subtract(const Duration(days: 1)).add(const Duration(hours: 15)),
    ),
    MaterialHubDaily(
      title: 'Why deep sleep clears the brain better than a nap',
      titleCn: '为什么深睡比小睡更能清理大脑',
      sourceLabel: 'ScienceDaily（科学新闻）',
      sourceId: 'sciencedaily',
      kind: 'news',
      levelLabel: 'Lv8',
      knownPercent: 63,
      wordCount: 1200,
      estMinutes: 7,
      accentLabel: '美音',
      adviceLine: '预计 B2~C1 · 进阶',
      reason: '公开源最新发布的一篇；符合你的目标：四六级',
      url: 'https://www.sciencedaily.com/releases/2026/12/deep-sleep.htm',
      publishedAt:
          day.subtract(const Duration(days: 3)).add(const Duration(hours: 9)),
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
      adviceLine: 'C1 · 舒适区，适合长期积累',
      reason: '认知率 86%，正好落在你选的 i+10 档；符合你的目标：四六级',
      url: 'https://www.npr.org/2026/12/10/the-quiet-hour',
      fromShelf: true,
      started: true,
      activityAt:
          day.subtract(const Duration(days: 3)).add(const Duration(hours: 21)),
    ),
  ];
}

/// 复刻 `MaterialCenterScreen` 的整页骨架（同款 `RfBackdrop` + 生产页头/方向/资源卡），
/// 只把今日精读换成 v2.40 的横滑轮播方案稿，数据/时钟固定，不连 SQLite/Hive/网。
class V240HomePreview extends StatefulWidget {
  final List<MaterialHubDaily> daily;
  final MaterialNeed need;
  final DateTime now;
  final DateTime? updatedAt;
  final int hiddenCount;

  const V240HomePreview({
    super.key,
    required this.daily,
    required this.need,
    required this.now,
    this.updatedAt,
    this.hiddenCount = 0,
  });

  @override
  State<V240HomePreview> createState() => _V240HomePreviewState();
}

class _V240HomePreviewState extends State<V240HomePreview> {
  @override
  Widget build(BuildContext context) {
    final Widget header = MaterialHubHeader(
      need: widget.need,
      now: widget.now,
      onBack: () {},
      onOpenNeed: () {},
      onImport: () {},
    );
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const RfBackdrop(),
          SafeArea(
            bottom: false,
            child: ListView(
              padding: EdgeInsets.zero,
              physics: const AlwaysScrollableScrollPhysics(),
              children: <Widget>[
                header,
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                      RfGap.md, RfGap.xxs, RfGap.md, RfGap.xl),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      MaterialHubDailySection(
                        daily: widget.daily,
                        now: widget.now,
                        updatedAt: widget.updatedAt,
                        onOpenDaily: (_) {},
                        onOpenOriginal: (_) {},
                        onHideDaily: (_) {},
                        onShuffleDaily: () {},
                        onOpenNeed: () {},
                      ),
                      const SizedBox(height: RfGap.lg),
                      MaterialFindRow(onTap: () {}),
                      RfSectionTitle(
                        index: '02',
                        title: '按方向找',
                        padding: const EdgeInsets.only(
                            top: RfGap.lg, bottom: RfGap.xs),
                      ),
                      MaterialDirectionGrid(onOpenDirection: (_) {}),
                      RfSectionTitle(
                        index: '03',
                        title: '我的材料',
                        padding: const EdgeInsets.only(
                            top: RfGap.lg, bottom: RfGap.xs),
                      ),
                      MaterialResourceRow(
                        bookshelfCount: 3,
                        libraryCount: 128,
                        onOpenBookshelf: () {},
                        onOpenLibrary: () {},
                      ),
                      if (widget.hiddenCount > 0) ...<Widget>[
                        const SizedBox(height: RfGap.sm),
                        MaterialRestoreRow(
                          count: widget.hiddenCount,
                          onRestore: () {},
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 出 393×852@2x 到 `docs/ui-preview/plan/`。[page] = 0 第 1 张（露第 2 张边）；
/// 1 = 横滑到第 2 张（计数 `2 / 4`）。
Future<void> v240ShootCarousel(
  WidgetTester tester, {
  required bool dark,
  required int page,
}) async {
  final DateTime now = DateTime.now();
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final GlobalKey key = GlobalKey();
  final String name = page == 0
      ? 'v240-home-carousel-${dark ? 'dark' : 'light'}'
      : 'v240-home-carousel-page2-${dark ? 'dark' : 'light'}';
  await tester.pumpWidget(
    RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: v240Theme(dark),
        builder: (BuildContext context, Widget? child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: true,
            textScaler: TextScaler.noScaling,
          ),
          child: child!,
        ),
        home: V240HomePreview(
          daily: v240Daily(now),
          need: kV240Need,
          now: now,
          updatedAt: now.subtract(const Duration(minutes: 12)),
          hiddenCount: 2,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 360));
  if (page > 0) {
    // 真横滑：拖 PageView 一段并等翻页吸附完成
    await tester.drag(find.byType(PageView), const Offset(-330, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 300));
  }
  final RenderRepaintBoundary b =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final ui.Image img = await b.toImage(pixelRatio: 2);
    final ByteData? data = await img.toByteData(format: ui.ImageByteFormat.png);
    final File f = File('$v240PlanDir/$name.png');
    f.parent.createSync(recursive: true);
    f.writeAsBytesSync(data!.buffer.asUint8List());
    img.dispose();
  });
}
