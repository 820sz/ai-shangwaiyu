/// 「按方向找」v2.40 方案稿的公共渲染件（**不是生产页**，生产页是
/// `lib/screens/input/material_channel_screen.dart`）。
///
/// 全部用 App 自己的 Rf 组件 / `V4Skin` 令牌渲染（不是 AI 生图）；卡片/元信息卡/
/// 分段 Tab/范围胶囊/迷你玻璃条都直接复用生产组件（`material_direction_card.dart`、
/// `material_channel_chrome.dart`、`material_channel_cards.dart`），所以预览图
/// 「长什么样」落地后就「长什么样」。
///
/// 出图在 `test/v240_material_direction_preview_test.dart` →
/// `docs/ui-preview/plan/v240-direction-{discover,mine}-{light,dark}.png`。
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
import 'package:readflow/screens/input/widgets/material_direction_card.dart';
import 'package:readflow/services/material_library.dart';
import 'package:readflow/services/material_taxonomy.dart';
import 'package:readflow/widgets/material_result_list.dart';
import 'package:readflow/widgets/rf/rf.dart';

import 'v239_material_channel_preview_data.dart' show mcpMineItems, mcpNow;

const String _ff = 'PreviewCJK';
const String mdpOutDir = r'D:\readflow\docs\ui-preview\plan';

Future<void> mdpLoadFonts() async {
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

Future<void> mdpLoadIcons() async {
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

ThemeData mdpTheme(bool dark) {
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
Future<void> mdpShoot(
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
        theme: mdpTheme(dark),
        home: page,
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 60));
  await tester.pump(const Duration(milliseconds: 60));
  final RenderRepaintBoundary boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final ui.Image img = await boundary.toImage(pixelRatio: 2);
    final ByteData? data = await img.toByteData(format: ui.ImageByteFormat.png);
    final File f = File('$mdpOutDir/$fileName');
    f.parent.createSync(recursive: true);
    f.writeAsBytesSync(data!.buffer.asUint8List());
    img.dispose();
  });
}

// ═══════════════════════════════════════════════════════════════════════
// 方案稿假数据（标题/译文/来源/时间，只用于预览）
// ═══════════════════════════════════════════════════════════════════════

class _Article {
  const _Article(
    this.titleCn,
    this.titleEn,
    this.source,
    this.kind,
    this.daysAgo, {
    this.saved = false,
  });
  final String titleCn;
  final String titleEn;
  final String source;
  final String kind;
  final int daysAgo;
  final bool saved;
}

const List<_Article> _articles = <_Article>[
  _Article(
    '太空望远镜捕捉到一颗“吞噬”恒星的流浪黑洞',
    'Space telescope catches a wandering black hole devouring a star',
    'Phys.org',
    'news',
    0,
  ),
  _Article(
    '科学家发现：睡前一小时刷手机会让深度睡眠减少两成',
    'Scrolling before bed cuts deep sleep by 20 percent, study finds',
    'ScienceDaily',
    'news',
    1,
    saved: true,
  ),
  _Article(
    '为什么我们越忙越读不进长文：注意力经济的隐形税',
    "Why we can't finish long reads anymore",
    'NPR',
    'news',
    1,
  ),
  _Article(
    '从 USB 的失败到万能接口：一段被遗忘的技术史',
    'The forgotten story of how USB went from useless to universal',
    'Fast Company',
    'news',
    2,
  ),
  _Article(
    '加州的“铅笔工厂”如何把旧电子垃圾变成新电池',
    "How a California 'pencil factory' turns e-waste into batteries",
    'Ars Technica',
    'news',
    3,
  ),
  _Article(
    'AI 正在重写语言学习的课堂：教师还剩下什么角色',
    'AI is rewriting the language classroom',
    'NPR',
    'news',
    4,
  ),
  _Article(
    '读得慢一点：深度阅读为何仍然值得',
    'Why deep reading still matters',
    'Smithsonian',
    'article',
    6,
  ),
  _Article(
    '为什么你的大脑更爱“刷”而不是“读”：多巴胺与注意力',
    "Why your brain would rather scroll than read",
    'NPR',
    'news',
    6,
  ),
  _Article(
    '把复习变成对话：间隔重复为什么在口语里更有效',
    'Spaced repetition works better when you speak it out loud',
    'ScienceDaily',
    'news',
    8,
  ),
  _Article(
    '开源模型正在改变语言学习工具的底座',
    'Open models are reshaping the language-learning stack',
    'TechXplore',
    'news',
    9,
  ),
];

DateTime _at(int daysAgo) => mcpNow.subtract(Duration(days: daysAgo));

Widget _header(V4Skin s) => RfPageHeader(
      title: '按题材 · 整个方向',
      eyebrow: '材料中心 · 按方向找',
      subtitle: '来自 10 个公开源 · 按发布时间排序',
      showBack: true,
      onBack: () {},
      actions: <Widget>[
        RfHeaderAction(
          icon: Icons.refresh_rounded,
          glass: true,
          tooltip: '刷新公开源（重新拉 feed）',
          onTap: () {},
        ),
      ],
    );

Widget _scope() => MaterialChannelScopeBar(
      subtopics: MaterialTaxonomy.topic.subtopics,
      selected: const <String>{},
      onToggle: (_) {},
      onClear: () {},
      helper: '可多选 · 不选 = 整个方向',
      locked: false,
    );

Widget _positioningNote(V4Skin s) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SizedBox(height: RfGap.xs),
        Text(
          '公开源：NPR、ScienceDaily、TechXplore 等',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: RfType.metaFaint(s).copyWith(height: 1.45),
        ),
        const SizedBox(height: 2),
        Text(
          '按方向找只看方向，不按你的需求；按需找去「找材料」',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: RfType.metaFaint(s).copyWith(height: 1.45),
        ),
      ],
    );

/// 发现 Tab 方案稿：页头/分段 Tab/范围胶囊/定位说明/元信息卡/中文主标题+英文副题卡。
Widget mdpDiscoverPage({required bool dark, bool bottom = false}) {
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
                  initialScrollOffset: bottom ? 9999 : 0,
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
                          _positioningNote(s),
                          const SizedBox(height: RfGap.sm),
                          MaterialDirectionMetaCard(
                            summary: '共 18 篇 · 第 1/2 批 · 更新于 14:30',
                            status: '1 个源未连上（NPR）',
                            updated: true,
                            onStatusAction: () {},
                            onSwap: () {},
                            hiddenCount: 1,
                            onRestoreHidden: () {},
                          ),
                          const SizedBox(height: RfGap.sm),
                          for (int i = 0; i < _articles.length; i++) ...<Widget>[
                            MaterialDirectionArticleCard(
                              title: _articles[i].titleEn,
                              titleCn: _articles[i].titleCn,
                              sourceLabel: _articles[i].source,
                              kind: _articles[i].kind,
                              publishedAt: _at(_articles[i].daysAgo),
                              saved: _articles[i].saved,
                              onRead: () {},
                              onSave: () {},
                              onMore: () {},
                            ),
                            const SizedBox(height: RfGap.sm),
                          ],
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
            visible: bottom,
            title: '按题材 · 整个方向',
            showBack: true,
            onBack: () {},
            onExpand: () {},
            onRefresh: () {},
            refreshTooltip: '刷新公开源（重新拉 feed）',
          ),
        ),
      ],
    ),
  );
}

/// 「我的」Tab 方案稿（卡片沿用 v2.39 的 Rf 我的卡：中文主标题 + 英文副题 + 进度 +
/// 最近更新；「我的」逻辑本轮不改）。
Widget mdpMinePage({required bool dark}) {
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
