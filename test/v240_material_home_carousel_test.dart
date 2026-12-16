import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/input/material_hub/material_hub_home_view.dart';
import 'package:readflow/services/material_need.dart';
import 'package:readflow/widgets/rf/rf.dart';

/// v2.40 材料中心首页「今日精读」**真横滑轮播**行为验收（用户 2026-12-16：
/// 「原来那种轮播横览 ui 挺好的，不知道为什么砍掉了」）。
///
/// 照用户操作顺序：首页出现轮播 → 第一张可见、第二张露边 → 横滑到第二张、计数
/// `2 / 3` → 点左箭头回第一张；换一批（列表首项变了）→ 回第 1 张；点卡/开始阅读、
/// 不感兴趣、长按预览仍工作；单条结果不露边/无箭头/整宽；纵向滚动不被轮播抢。
/// 纯展示层（不碰 SQLite/Hive/网络）。
final DateTime _now = DateTime(2026, 12, 16, 10, 0);

MaterialHubDaily _item(String title, String slug, {int dayOffset = 0}) =>
    MaterialHubDaily(
      title: title,
      titleCn: '中文标题 · $slug',
      sourceLabel: 'NPR News',
      sourceId: 'npr',
      kind: 'news',
      levelLabel: 'Lv8',
      knownPercent: 74,
      wordCount: 900,
      estMinutes: 5,
      adviceLine: '预计 B1~B2 · 中等',
      reason: '公开源最新发布的一篇；符合你的目标：四六级',
      url: 'https://example.com/$slug',
      publishedAt: _now.subtract(Duration(days: dayOffset, hours: 1)),
    );

/// 标题都 > 16 字：程序化封面会把标题截成省略号，于是 `find.text(标题)` 只命中
/// 卡片正文那一处，断言"第几张可见"不会被封面文字干扰。
List<MaterialHubDaily> _items() => <MaterialHubDaily>[
      _item('Alpha story about the long morning commute', 'alpha'),
      _item('Beta story about a quiet afternoon walk', 'beta', dayOffset: 1),
      _item('Gamma story about the evening reading habit', 'gamma', dayOffset: 2),
    ];

class _Stage {
  List<MaterialHubDaily> daily;
  final List<String> opened = <String>[];
  final List<String> hidden = <String>[];
  final List<String> originals = <String>[];
  final List<double> scrollOffsets = <double>[];
  _Stage(this.daily);
}

Future<_Stage> _pumpHome(
  WidgetTester tester, {
  List<MaterialHubDaily>? daily,
  bool shuffleRotates = true,
}) async {
  final _Stage stage = _Stage(daily ?? _items());
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      builder: (BuildContext context, Widget? child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: child!,
      ),
      home: StatefulBuilder(
        builder: (BuildContext context, StateSetter setState) {
          return Scaffold(
            body: SafeArea(
              bottom: false,
              child: MaterialHubHomeView(
                daily: stage.daily,
                need: const MaterialNeed(),
                libraryCount: 3,
                bookshelfCount: 1,
                now: _now,
                updatedAt: DateTime(2026, 12, 16, 9, 50),
                onScrollOffset: stage.scrollOffsets.add,
                onOpenDaily: (MaterialHubDaily d) => stage.opened.add(d.title),
                onOpenOriginal: (MaterialHubDaily d) => stage.originals.add(d.url),
                onHideDaily: (MaterialHubDaily d) => stage.hidden.add(d.title),
                onShuffleDaily: () {
                  if (!shuffleRotates) return;
                  // 模拟页面层「换一批」：池内轮换 → 列表首项换成另一篇
                  setState(() {
                    final List<MaterialHubDaily> d = stage.daily;
                    if (d.length >= 3) {
                      stage.daily = <MaterialHubDaily>[d[2], d[0], d[1]];
                    } else if (d.length == 2) {
                      stage.daily = <MaterialHubDaily>[d[1], d[0]];
                    }
                  });
                },
                onOpenNeed: () {},
                onOpenDirection: (_) {},
                onOpenLibrary: () {},
                onOpenBookshelf: () {},
              ),
            ),
          );
        },
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 240));
  return stage;
}

Future<void> _swipeNext(WidgetTester tester) async {
  await tester.drag(find.byType(PageView), const Offset(-320, 0));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('真 PageView 轮播：第一张可见 + 第二张露边；横滑到第二张计数变 2 / 3；点左箭头回第一张', (tester) async {
    final _Stage stage = await _pumpHome(tester);
    final List<String> t = stage.daily.map((MaterialHubDaily d) => d.title).toList();

    // 真 PageView（不是单卡切换）+ 1 / 3 计数 + 箭头
    expect(find.byType(PageView), findsOneWidget);
    expect(find.text('1 / 3'), findsOneWidget);
    expect(find.byTooltip('上一篇'), findsOneWidget);
    expect(find.byTooltip('下一篇'), findsOneWidget);

    // 第一张完整可见、可点；第二张只露右侧一条边（在视口内但点不到）
    expect(find.text(t[0]).hitTestable(), findsOneWidget);
    expect(find.text(t[1]).hitTestable(), findsNothing);
    final Rect peek = tester.getRect(find.text(t[1]));
    expect(peek.left, lessThan(393), reason: '第二张卡的标题左缘应已进入视口（露边）');
    expect(peek.left, greaterThan(330), reason: '露边只是窄窄一条，不是半张卡');
    expect(find.text('开始阅读').hitTestable(), findsOneWidget);

    // 横滑 → 第二张成为当前，计数 2 / 3（跟手拖拽 + onPageChanged 同步）
    await _swipeNext(tester);
    expect(find.text('2 / 3'), findsOneWidget);
    expect(find.text(t[1]).hitTestable(), findsOneWidget);
    expect(find.text(t[0]).hitTestable(), findsNothing);
    expect(find.text(t[2]).hitTestable(), findsNothing);
    expect(stage.scrollOffsets, isEmpty,
        reason: '横滑轮播不冒泡给页面滚动回调（否则大页头会被误收起）');

    // 点左箭头 → 回第一张
    await tester.tap(find.byTooltip('上一篇'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 420));
    expect(find.text('1 / 3'), findsOneWidget);
    expect(find.text(t[0]).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('换一批（列表首项变了）→ 轮播回到第 1 张并展示新首项', (tester) async {
    final _Stage stage = await _pumpHome(tester);
    final List<String> old = stage.daily.map((MaterialHubDaily d) => d.title).toList();

    await _swipeNext(tester);
    expect(find.text('2 / 3'), findsOneWidget);
    expect(find.text(old[1]).hitTestable(), findsOneWidget);

    // 在第二张卡上点「换一篇」→ 页面层轮换列表（新首项 = 原第三张）
    await tester.tap(find.text('换一篇').hitTestable());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 420));
    await tester.pumpAndSettle();

    expect(find.text('1 / 3'), findsOneWidget, reason: '换一批后回到第 1 张');
    expect(find.text(old[2]).hitTestable(), findsOneWidget, reason: '第 1 张是新首项');
    expect(find.text(old[1]).hitTestable(), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('卡片动作不丢：开始阅读 / 不感兴趣 / 长按预览仍工作', (tester) async {
    final _Stage stage = await _pumpHome(tester);
    final String first = stage.daily[0].title;

    await tester.tap(find.text('开始阅读').hitTestable());
    await tester.pump();
    expect(stage.opened, <String>[first]);

    await tester.tap(find.byTooltip('不感兴趣').hitTestable());
    await tester.pump();
    expect(stage.hidden, <String>[first]);

    // 长按标题 → 完整信息 + 推荐理由弹层（v2.39 行为保留）
    await tester.longPress(find.text(first).hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('为什么推这篇'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('单条结果：不露边、无箭头、无计数、整宽一张卡', (tester) async {
    final _Stage stage = await _pumpHome(
      tester,
      daily: <MaterialHubDaily>[
        _item('Solo story about one quiet morning walk', 'solo'),
      ],
    );
    expect(find.byType(PageView), findsNothing, reason: '单条不进出轮播（避免空半张）');
    expect(find.byTooltip('上一篇'), findsNothing);
    expect(find.byTooltip('下一篇'), findsNothing);
    expect(find.textContaining(' / '), findsNothing);
    expect(find.text(stage.daily[0].title).hitTestable(), findsOneWidget);

    final Size card = tester.getSize(find.byType(RfCard).first);
    expect(card.width, closeTo(361, 0.6),
        reason: '内容宽 393-32=361：单条时整宽，不留露边空位');
    expect(tester.takeException(), isNull);
  });

  testWidgets('纵向滚动页面不被轮播抢：列表照常滚、页码不变', (tester) async {
    final _Stage stage = await _pumpHome(tester);
    expect(find.text('1 / 3'), findsOneWidget);
    final double beforeTop = tester.getTopLeft(find.byType(PageView)).dy;

    await tester.drag(find.byType(ListView), const Offset(0, -260));
    await tester.pumpAndSettle();

    final double afterTop = tester.getTopLeft(find.byType(PageView)).dy;
    expect(afterTop, lessThan(beforeTop - 100), reason: '纵向拖列表应滚走内容');
    expect(stage.scrollOffsets.any((double p) => p > 100), isTrue,
        reason: '真纵向滚动才上报页面（紧凑顶栏据此出现）');
    expect(find.text('1 / 3'), findsOneWidget, reason: '纵向滚动不应翻轮播页');
    expect(stage.daily.length, 3);
    expect(tester.takeException(), isNull);
  });
}
