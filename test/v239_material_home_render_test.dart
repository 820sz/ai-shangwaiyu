/// v2.39 材料中心首页（全局）重设计 · **真实渲染图**（生产组件 + 假数据，393×852@2x）。
///
/// 出图到 `docs/ui-preview/real/`：
/// - `v239-material-home-{light,dark}.png`：首屏（RfPageHeader + 今日精读 Hero 卡 +
///   找材料 + 方向卡）；卡上有**发布时间**与**更新于 HH:mm**；
/// - `v239-material-home-scrolled-{light,dark}.png`：真实滑动后，紧凑毛玻璃顶栏接住
///   标题 + 动作，露出方向卡 / 资源卡 / 恢复已隐藏；
/// - `v239-material-home-scale13.png`：系统字号 1.3 不裁字（T9 的教训）。
///
/// 这里用的是**生产组件**（`MaterialHubHomeView` / `MaterialHubHeader` /
/// `MaterialHubCompactBar` + 真正的 `MaterialCenterScreen` 页面结构），只把数据与
/// 时钟换成固定的假数据（不连网/不连库）。交互行为另见 `v239_material_home_*_test.dart`。
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/input/material_hub/material_hub_header.dart';
import 'package:readflow/screens/input/material_hub/material_hub_home_view.dart';
import 'package:readflow/services/material_daily.dart';
import 'package:readflow/services/material_need.dart';
import 'package:readflow/services/material_prefs.dart';
import 'package:readflow/widgets/rf/rf.dart';

const String _ff = 'PreviewCJK';

Future<void> _loadFonts() async {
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
    await (FontLoader(_ff)..addFont(Future<ByteData>.value(b))).load();
    return;
  }
}

Future<void> _loadIcons() async {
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

ThemeData _theme(bool dark) {
  final ThemeData base = dark ? AppTheme.darkTheme : AppTheme.lightTheme;
  return base.copyWith(
    textTheme: base.textTheme.apply(fontFamily: _ff),
    primaryTextTheme: base.primaryTextTheme.apply(fontFamily: _ff),
    textButtonTheme: TextButtonThemeData(
      style: base.textButtonTheme.style?.copyWith(
        textStyle: WidgetStatePropertyAll<TextStyle?>(
          const TextStyle(fontFamily: _ff, fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ),
    ),
  );
}

const MaterialNeed _need = MaterialNeed(
  band: MaterialBand.i10,
  goals: <String>['四六级'],
  kinds: <String>{'news'},
);

List<MaterialHubDaily> _daily(DateTime now) {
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
      estimateNote: '根据来源/类型估算，非精确覆盖率 · 开始阅读后按你的词频算真实认知率',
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
      publishedAt: day.subtract(const Duration(days: 1)).add(const Duration(hours: 15)),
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
      activityAt: day.subtract(const Duration(days: 3)).add(const Duration(hours: 21)),
    ),
  ];
}

/// 复刻 `MaterialCenterScreen` 的页面骨架（同款 `RfBackdrop` + 页头 + 紧凑条 +
/// `MaterialHubHomeView`）；只是数据/时钟是固定的，且不连 SQLite/Hive/网络。
class _HomeShell extends StatefulWidget {
  final List<MaterialHubDaily> daily;
  final MaterialNeed need;
  final DateTime now;
  final DateTime? updatedAt;
  final int hiddenCount;

  const _HomeShell({
    required this.daily,
    required this.need,
    required this.now,
    this.updatedAt,
    this.hiddenCount = 0,
  });

  @override
  State<_HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<_HomeShell> {
  double _collapseT = 0;

  void _onScroll(double px) {
    final double t = (px / 120).clamp(0.0, 1.0);
    if ((t - _collapseT).abs() > 0.02 && mounted) {
      setState(() => _collapseT = t);
    }
  }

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
            child: MaterialHubHomeView(
              header: header,
              daily: widget.daily,
              need: widget.need,
              libraryCount: 128,
              bookshelfCount: 3,
              updatedAt: widget.updatedAt,
              now: widget.now,
              hiddenCount: widget.hiddenCount,
              onRestoreHidden: widget.hiddenCount > 0 ? () {} : null,
              onScrollOffset: _onScroll,
              onOpenDaily: (_) {},
              onOpenOriginal: (_) {},
              onHideDaily: (_) {},
              onShuffleDaily: () {},
              onOpenNeed: () {},
              onOpenDirection: (_) {},
              onOpenLibrary: () {},
              onOpenBookshelf: () {},
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: MaterialHubCompactBar(
              visible: _collapseT >= 0.6,
              onBack: () {},
              onOpenNeed: () {},
              onImport: () {},
            ),
          ),
        ],
      ),
    );
  }
}

Future<GlobalKey> _pumpHome(
  WidgetTester tester, {
  required bool dark,
  double textScale = 1.0,
}) async {
  final DateTime now = DateTime.now();
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final GlobalKey key = GlobalKey();
  await tester.pumpWidget(
    RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: _theme(dark),
        builder: (BuildContext context, Widget? child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: true,
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
        home: _HomeShell(
          daily: _daily(now),
          need: _need,
          now: now,
          updatedAt: now.subtract(const Duration(minutes: 12)),
          hiddenCount: 2,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 360));
  return key;
}

Future<void> _capture(WidgetTester tester, GlobalKey key, String name) async {
  final RenderRepaintBoundary b =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final ui.Image image = await b.toImage(pixelRatio: 2);
    final ByteData? bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    Directory('docs/ui-preview/real').createSync(recursive: true);
    File('docs/ui-preview/real/$name.png')
        .writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  setUpAll(() async {
    await _loadFonts();
    await _loadIcons();
  });

  testWidgets('真实渲染 · 浅色首屏（发布时间 + 更新于）', (tester) async {
    final GlobalKey key = await _pumpHome(tester, dark: false);
    // 大头部 + 收起后才会出现的迷你条里都有「材料中心」（迷你条此时透明）
    expect(find.text('材料中心'), findsWidgets);
    expect(find.text('今日精读'), findsWidgets);
    expect(find.text('今天发布'), findsOneWidget);
    expect(find.textContaining('更新于'), findsOneWidget);
    expect(find.text('开始阅读'), findsOneWidget);
    expect(find.text('找材料'), findsOneWidget);
    expect(find.text('按题材'), findsOneWidget);
    expect(find.text('按形式'), findsOneWidget);
    expect(find.text('按场景'), findsOneWidget);
    expect(find.text('我的书架'), findsOneWidget);
    expect(find.text('我的材料库'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _capture(tester, key, 'v239-material-home-light');
  });

  testWidgets('真实渲染 · 深色首屏', (tester) async {
    final GlobalKey key = await _pumpHome(tester, dark: true);
    expect(find.text('今天发布'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _capture(tester, key, 'v239-material-home-dark');
  });

  testWidgets('真实渲染 · 滚到方向/资源卡：紧凑玻璃顶栏接住标题 + 动作', (tester) async {
    final GlobalKey key = await _pumpHome(tester, dark: false);
    await tester.drag(find.byType(ListView), const Offset(0, -560));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 360));
    // 紧凑条里的标题（大字页头已滚走）
    expect(find.text('材料中心'), findsWidgets);
    // 滚完资源卡与恢复已隐藏都在视口里
    expect(find.text('我的书架'), findsOneWidget);
    expect(find.text('恢复已隐藏的材料（2 条）'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _capture(tester, key, 'v239-material-home-scrolled-light');

    // 深色滚动状态单独测，避免拖拽状态互相影响
  });

  testWidgets('真实渲染 · 深色滚动状态', (tester) async {
    final GlobalKey key = await _pumpHome(tester, dark: true);
    await tester.drag(find.byType(ListView), const Offset(0, -560));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 360));
    expect(find.text('恢复已隐藏的材料（2 条）'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _capture(tester, key, 'v239-material-home-scrolled-dark');
  });

  testWidgets('真实渲染 · 系统字号 1.3 不裁字（T9）', (tester) async {
    final GlobalKey key = await _pumpHome(tester, dark: false, textScale: 1.3);
    expect(tester.takeException(), isNull);
    expect(find.text('开始阅读'), findsOneWidget);
    expect(find.text('换一篇'), findsOneWidget);
    // 主按钮文字完整落在按钮高度内（按钮按内容自撑 / 不套更矮的固定盒）
    final Size btn = tester.getSize(find.byType(RfPrimaryButton).first);
    final Size label = tester.getSize(find.text('开始阅读'));
    expect(btn.height, greaterThanOrEqualTo(44));
    expect(btn.height, greaterThan(label.height + 8));
    await _capture(tester, key, 'v239-material-home-scale13');
  });

  testWidgets('今日精读「下一篇」→ 书库条目显示"最近活动/读过"时间', (tester) async {
    await _pumpHome(tester, dark: false);
    expect(find.text('今天发布'), findsOneWidget);
    await tester.tap(find.byTooltip('下一篇'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 360));
    expect(find.text('昨天发布'), findsOneWidget);
    await tester.tap(find.byTooltip('下一篇'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 360));
    // 第三张是书库条目：显示"3 天前读过"，不是"发布"
    expect(find.text('3 天前读过'), findsOneWidget);
    expect(find.textContaining('发布'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
