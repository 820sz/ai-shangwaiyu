/// v2.40 材料中心首页（全局）· **真实渲染 + 行为断言**（生产组件 + 假数据，393×852@2x）。
///
/// 出图到 `docs/ui-preview/real/`：
/// - `v240-material-home-{light,dark}.png`：首屏（真 PageView 轮播第 1 张 + 右侧露
///   第 2 张边 + `1 / 4` + 箭头；卡片保留日期/来源·今天发布/建议/开始阅读/换一篇/
///   原文链接/不感兴趣；封面只剩左上「外刊/新闻」+ 左下 Lv，无重复右下类型灰字）；
/// - `v240-material-home-page2-{light,dark}.png`：横滑到第 2 张（`2 / 4`、昨天发布）；
/// - `v240-material-home-scrolled-{light,dark}.png`：滚到方向/资源卡 + 紧凑毛玻璃顶栏；
/// - `v240-material-home-stale-{light,dark}.png`：旧缓存 + 正在更新（如实显示
///   "上次更新 · HH:mm · 正在更新中…"）；
/// - `v240-material-home-scale13.png`：系统字号 1.3 不裁字 / 不溢出。
///
/// 假数据/字体/主题复用 `v240_material_home_preview_harness.dart`；页面壳与
/// `MaterialCenterScreen` 同结构（`RfBackdrop` + 页头 + `MaterialHubHomeView` +
/// 紧凑条），只把数据/时钟固定（不连 SQLite/Hive/网络）。行为细节另见
/// `v240_material_home_carousel_test.dart` 与 `v239_material_home_*` 页面测试。
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/screens/input/material_hub/material_hub_header.dart';
import 'package:readflow/screens/input/material_hub/material_hub_home_view.dart';
import 'package:readflow/services/material_need.dart';
import 'package:readflow/widgets/rf/rf.dart';

import 'v240_material_home_preview_harness.dart'
    show kV240Need, v240Daily, v240LoadFonts, v240LoadIcons, v240Theme;

/// 复刻 `MaterialCenterScreen` 的页面骨架（同款 `RfBackdrop` + 页头 + 紧凑条 +
/// 生产 `MaterialHubHomeView`）；行为/状态参数可注入，不连库不联网。
class _HomeShell extends StatefulWidget {
  final List<MaterialHubDaily> daily;
  final MaterialNeed need;
  final DateTime now;
  final DateTime? updatedAt;
  final bool loadingDaily;
  final bool dailyStale;
  final int hiddenCount;

  const _HomeShell({
    required this.daily,
    required this.need,
    required this.now,
    this.updatedAt,
    this.loadingDaily = false,
    this.dailyStale = false,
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
              loadingDaily: widget.loadingDaily,
              dailyStale: widget.dailyStale,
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
  DateTime? nowOverride,
  DateTime Function(DateTime now)? updatedAtOf,
  bool loadingDaily = false,
  bool dailyStale = false,
}) async {
  final DateTime now = nowOverride ?? DateTime.now();
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final GlobalKey key = GlobalKey();
  await tester.pumpWidget(
    RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: v240Theme(dark),
        builder: (BuildContext context, Widget? child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: true,
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
        home: _HomeShell(
          daily: v240Daily(now),
          need: kV240Need,
          now: now,
          updatedAt: (updatedAtOf ?? (DateTime n) => n.subtract(const Duration(minutes: 12)))(now),
          loadingDaily: loadingDaily,
          dailyStale: dailyStale,
          hiddenCount: 2,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 380));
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

Future<void> _next(WidgetTester tester) async {
  await tester.tap(find.byTooltip('下一篇'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 420));
}

Future<void> _swipeNext(WidgetTester tester) async {
  await tester.drag(find.byType(PageView), const Offset(-320, 0));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    await v240LoadFonts();
    await v240LoadIcons();
  });

  testWidgets('真实渲染 · 浅色首屏（PageView 第 1 张 + 露边 + 今天发布 + 更新于）', (tester) async {
    final GlobalKey key = await _pumpHome(tester, dark: false);
    expect(find.byType(PageView), findsOneWidget);
    expect(find.text('1 / 4'), findsOneWidget);
    expect(find.text('今天发布').hitTestable(), findsOneWidget);
    expect(find.textContaining('更新于').hitTestable(), findsOneWidget);
    expect(find.text('开始阅读').hitTestable(), findsOneWidget);
    expect(find.text('换一篇').hitTestable(), findsOneWidget);
    expect(find.text('原文链接').hitTestable(), findsOneWidget);
    expect(find.byTooltip('不感兴趣').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _capture(tester, key, 'v240-material-home-light');
  });

  testWidgets('真实渲染 · 深色首屏', (tester) async {
    final GlobalKey key = await _pumpHome(tester, dark: true);
    expect(find.text('今天发布').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _capture(tester, key, 'v240-material-home-dark');
  });

  testWidgets('真实渲染 · 横滑到第 2 张（2 / 4，昨天发布）', (tester) async {
    final GlobalKey key = await _pumpHome(tester, dark: false);
    await _swipeNext(tester);
    expect(find.text('2 / 4'), findsOneWidget);
    expect(find.text('昨天发布').hitTestable(), findsOneWidget);
    expect(find.text('今天发布').hitTestable(), findsNothing);
    expect(
      find.text("NASA's Artemis II crew completes a final rehearsal").hitTestable(),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await _capture(tester, key, 'v240-material-home-page2-light');
  });

  testWidgets('真实渲染 · 横滑到第 2 张（深色）', (tester) async {
    final GlobalKey key = await _pumpHome(tester, dark: true);
    await _swipeNext(tester);
    expect(find.text('2 / 4'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _capture(tester, key, 'v240-material-home-page2-dark');
  });

  testWidgets('真实渲染 · 滚到方向/资源卡：紧凑玻璃顶栏接住标题 + 动作', (tester) async {
    final GlobalKey key = await _pumpHome(tester, dark: false);
    await tester.drag(find.byType(ListView), const Offset(0, -560));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 380));
    // 大字页头滚走 → 只有紧凑条里的「材料中心」可点/可见
    expect(find.text('材料中心').hitTestable(), findsOneWidget);
    expect(find.text('我的书架').hitTestable(), findsOneWidget);
    expect(find.text('恢复已隐藏的材料（2 条）').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _capture(tester, key, 'v240-material-home-scrolled-light');
  });

  testWidgets('真实渲染 · 滚动后（深色）', (tester) async {
    final GlobalKey key = await _pumpHome(tester, dark: true);
    await tester.drag(find.byType(ListView), const Offset(0, -560));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 380));
    expect(find.text('恢复已隐藏的材料（2 条）').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _capture(tester, key, 'v240-material-home-scrolled-dark');
  });

  testWidgets('真实渲染 · 旧缓存 + 正在更新（上次更新 · HH:mm，不假装更新成功）', (tester) async {
    final GlobalKey key = await _pumpHome(
      tester,
      dark: false,
      loadingDaily: true,
      dailyStale: true,
      updatedAtOf: (DateTime n) => n.subtract(const Duration(hours: 3, minutes: 20)),
    );
    expect(find.textContaining('上次更新').hitTestable(), findsOneWidget);
    expect(find.textContaining('正在更新中').hitTestable(), findsOneWidget);
    expect(find.textContaining('更新于').hitTestable(), findsNothing);
    // 旧内容仍然在屏上（不清空）
    expect(find.text("For Ukraine's Kherson region, a short ceasefire").hitTestable(),
        findsOneWidget);
    expect(tester.takeException(), isNull);
    await _capture(tester, key, 'v240-material-home-stale-light');
  });

  testWidgets('真实渲染 · 系统字号 1.3 不裁字不溢出', (tester) async {
    final GlobalKey key = await _pumpHome(tester, dark: false, textScale: 1.3);
    expect(tester.takeException(), isNull);
    expect(find.text('开始阅读').hitTestable(), findsOneWidget);
    expect(find.text('换一篇').hitTestable(), findsOneWidget);
    final Size btn = tester.getSize(find.byType(RfPrimaryButton).first);
    final Size label = tester.getSize(find.text('开始阅读').first);
    expect(btn.height, greaterThanOrEqualTo(44));
    expect(btn.height, greaterThan(label.height + 8));
    await _capture(tester, key, 'v240-material-home-scale13');
  });

  testWidgets('轮播「下一篇」翻到第 4 张：书库条目显示"3 天前读过"', (tester) async {
    await _pumpHome(tester, dark: false);
    await _next(tester); // 2 / 4 NASA
    await _next(tester); // 3 / 4 ScienceDaily
    await _next(tester); // 4 / 4 书库条目
    expect(find.text('4 / 4'), findsOneWidget);
    expect(find.text('3 天前读过').hitTestable(), findsOneWidget);
    expect(find.textContaining('发布').hitTestable(), findsNothing);
    expect(find.byTooltip('下一篇'), findsOneWidget); // 最后一张：右箭头 disabled 仍在
    expect(tester.takeException(), isNull);
  });
}
