/// 材料中心 · 频道页 v2.39 方案稿的公共渲染件（**不是生产页**，生产页是
/// `lib/screens/input/material_channel_screen.dart`）。
///
/// 方案稿**不用外来设计稿风格**：页头 / 玻璃卡 / 靛青强调色 / 胶囊筛选全部用
/// App 自己的 Rf 组件与 `V4Skin` 令牌渲染；结果卡直接复用生产
/// `MaterialResultCard`，所以"预览图长什么样，落地后就长什么样"。
///
/// 出图在 `test/v239_material_channel_preview_test.dart`：
/// `docs/ui-preview/plan/v239-material-channel-*.png`。
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/config/theme.dart';
import 'package:readflow/config/v4_theme.dart';
import 'package:readflow/screens/input/widgets/material_channel_cards.dart';
import 'package:readflow/screens/input/widgets/material_channel_chrome.dart';
import 'package:readflow/services/material_library.dart';
import 'package:readflow/services/material_taxonomy.dart';
import 'package:readflow/widgets/material_result_list.dart';
import 'package:readflow/widgets/rf/rf.dart';

import 'v239_material_channel_preview_data.dart';

const String _ff = 'PreviewCJK';
const String mcpOutDir = r'D:\readflow\docs\ui-preview\plan';

Future<void> mcpLoadFonts() async {
  for (final String p in <String>[
    r'C:\Windows\Fonts\NotoSansSC-VF.ttf',
    r'C:\Windows\Fonts\Deng.ttf',
  ]) {
    final File f = File(p);
    if (!f.existsSync()) continue;
    final ByteData b = ByteData.sublistView(f.readAsBytesSync());
    await (FontLoader('Roboto')..addFont(Future<ByteData>.value(b))).load();
    await (FontLoader(_ff)..addFont(Future<ByteData>.value(b))).load();
    return;
  }
}

Future<void> mcpLoadIcons() async {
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

ThemeData mcpTheme(bool dark) {
  final ThemeData base = dark ? AppTheme.darkTheme : AppTheme.lightTheme;
  return base.copyWith(
    textTheme: base.textTheme.apply(fontFamily: _ff),
    primaryTextTheme: base.primaryTextTheme.apply(fontFamily: _ff),
    filledButtonTheme: FilledButtonThemeData(
      style: base.filledButtonTheme.style?.copyWith(
        textStyle: WidgetStatePropertyAll<TextStyle?>(
          const TextStyle(fontFamily: _ff, fontSize: 14, fontWeight: FontWeight.w700),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: base.textButtonTheme.style?.copyWith(
        textStyle: WidgetStatePropertyAll<TextStyle?>(
          const TextStyle(fontFamily: _ff, fontSize: 13),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: base.outlinedButtonTheme.style?.copyWith(
        textStyle: WidgetStatePropertyAll<TextStyle?>(
          const TextStyle(fontFamily: _ff, fontSize: 13),
        ),
      ),
    ),
  );
}

/// 出图：393×852 @2x（786×1704）。
Future<void> mcpShoot(
  WidgetTester tester,
  Widget page,
  String fileName, {
  required bool dark,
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
        theme: mcpTheme(dark),
        home: page,
      ),
    ),
  );
  // 页面无真实 I/O；给两帧让 AnimatedContainer/进度条稳定
  await tester.pump(const Duration(milliseconds: 60));
  await tester.pump(const Duration(milliseconds: 60));
  final RenderRepaintBoundary boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final ui.Image img = await boundary.toImage(pixelRatio: 2);
    final ByteData? data = await img.toByteData(format: ui.ImageByteFormat.png);
    final File f = File('$mcpOutDir/$fileName');
    f.parent.createSync(recursive: true);
    f.writeAsBytesSync(data!.buffer.asUint8List());
    img.dispose();
  });
}

// ═══════════════════════════════════════════════════════════════════════
// 方案稿页面
// ═══════════════════════════════════════════════════════════════════════

Widget _header(V4Skin s) => RfPageHeader(
      title: '按题材',
      eyebrow: '材料中心 · 频道',
      subtitle: '先选想读的内容领域,再看子分类',
      showBack: true,
      onBack: () {},
      actions: <Widget>[
        RfHeaderAction(
          icon: Icons.refresh_rounded,
          glass: true,
          tooltip: '再找一批（会重新检索）',
          onTap: () {},
        ),
      ],
    );

Widget _scope() => MaterialChannelScopeBar(
      subtopics: MaterialTaxonomy.topic.subtopics,
      selected: const <String>{'sci_tech'},
      onToggle: (_) {},
      onClear: () {},
      helper: '可多选 · 不选 = 整个方向',
      locked: false,
    );

/// 发现 Tab 方案稿：[state] = 'updating'（已过期、正在更新）| 'updated'（刚更新完）。
Widget mcpDiscoverPage({
  required bool dark,
  String state = 'updating',
  bool scrolled = false,
}) {
  final bool updating = state == 'updating';
  return Scaffold(
    backgroundColor: Colors.transparent,
    body: Stack(
      children: <Widget>[
        const RfBackdrop(),
        SafeArea(
          bottom: false,
          child: Builder(
            builder: (BuildContext context) {
              final V4Skin s = V4Skin.of(context);
              return SingleChildScrollView(
                controller: ScrollController(
                  initialScrollOffset: scrolled ? 9999 : 0,
                ),
                padding: EdgeInsets.zero,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _header(s),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          MaterialChannelTabs(index: 0, onChanged: (_) {}),
                          const SizedBox(height: RfGap.sm),
                          _scope(),
                          const SizedBox(height: RfGap.sm),
                          MaterialChannelMetaCard(
                            summary: updating
                                ? '上次结果 · 12-15 22:03 · 12 篇 · 第 1/2 页'
                                : '本次结果 · 12-16 01:18 · 12 篇 · 第 1/2 页',
                            status: updating
                                ? '已过期（3 小时前）· 正在更新…'
                                : '已更新 · 刚刚',
                            statusBusy: updating,
                            updated: !updating,
                            notes: const <String>[
                              '已过滤 3 条质量不合格的候选(公告/报名页 1 条、非英文内容 2 条)。',
                            ],
                            costLine: '官方搜索 3 次 · 约 0.015 元（模型未计）',
                            hint: updating ? '上次结果只存链接;点「开始读」会补抓正文。' : null,
                            swapping: false,
                            onSwap: () {},
                          ),
                          if (updating) ...<Widget>[
                            const SizedBox(height: RfGap.xs),
                            MaterialChannelProcessCard(
                              running: true,
                              expanded: false,
                              stepCount: 0,
                              onToggle: () {},
                            ),
                          ],
                          ...mcpDiscoverPage1(),
                          MaterialResultPageBar(
                            page: 0,
                            pageCount: 2,
                            total: 12,
                            onGo: (_) {},
                          ),
                          const SizedBox(height: RfGap.sm),
                          RfSecondaryButton(
                            label: '继续找更多',
                            icon: Icons.travel_explore_rounded,
                            expand: true,
                            height: 44,
                            onPressed: () {},
                          ),
                          const SizedBox(height: RfGap.xs),
                          Center(
                            child: Text(
                              '还有 1 页',
                              style: RfType.metaFaint(s),
                            ),
                          ),
                          const SizedBox(height: RfGap.xl),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: MaterialChannelCollapsedBar(
            visible: scrolled,
            title: '按题材 · 科学与技术',
            showBack: true,
            onBack: () {},
            onExpand: () {},
            onRefresh: () {},
            refreshTooltip: '再找一批（会重新检索）',
          ),
        ),
      ],
    ),
  );
}

/// 「我的」Tab 方案稿。
Widget mcpMinePage({required bool dark}) {
  return Scaffold(
    backgroundColor: Colors.transparent,
    body: Stack(
      children: <Widget>[
        const RfBackdrop(),
        SafeArea(
          bottom: false,
          child: Builder(
            builder: (BuildContext context) {
              final V4Skin s = V4Skin.of(context);
              final List<ShelfItem> items = mcpMineItems();
              return SingleChildScrollView(
                padding: EdgeInsets.zero,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _header(s),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          MaterialChannelTabs(index: 1, onChanged: (_) {}),
                          const SizedBox(height: RfGap.sm),
                          _scope(),
                          const SizedBox(height: RfGap.sm),
                          RfSectionTitle(
                            title: '频道材料 ${items.length} 篇',
                            padding: const EdgeInsets.only(
                                top: RfGap.sm, bottom: RfGap.xxs),
                            action: RfTertiaryButton(
                              label: '去发现里找',
                              onPressed: () {},
                            ),
                          ),
                          Text(
                            '按最近更新排序 · 长按卡片可管理',
                            style: RfType.metaFaint(s).copyWith(height: 1.45),
                          ),
                          const SizedBox(height: RfGap.sm),
                          for (int i = 0; i < items.length; i++) ...<Widget>[
                            MaterialChannelMineCard(
                              item: items[i],
                              saved: i < 2,
                              onTap: () {},
                              onManage: () {},
                            ),
                            const SizedBox(height: RfGap.sm),
                          ],
                          MaterialResultPageBar(
                            page: 0,
                            pageCount: 1,
                            total: items.length,
                            onGo: (_) {},
                          ),
                          const SizedBox(height: RfGap.xl),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    ),
  );
}
