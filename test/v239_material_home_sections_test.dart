import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/input/material_hub/material_hub_home_view.dart';
import 'package:readflow/services/material_need.dart';
import 'package:readflow/services/material_taxonomy.dart';

/// 首页区块的**入口契约**（v2.39 重设计后逐条回归）：点哪进哪、动作各走各的回调。
///
/// 重设计把旧的"找材料卡 / 2+1 方向卡 / 2 资源卡"换成了新组件，容易把回调接丢；
/// 这里照用户操作顺序点一遍：找材料、三个方向、我的书架/材料库、恢复已隐藏；
/// 以及卡片上的开始阅读 / 换一篇 / 原文链接 / 不感兴趣。
/// （纯展示层，不碰 SQLite/Hive/网络，因此可以和其它轻用例同文件。）
/// 记录各入口回调被点到的次数/参数（纯展示层契约用）。
class _Recorder {
  final List<String> needs = <String>[];
  final List<MaterialDirection> directions = <MaterialDirection>[];
  final List<String> opened = <String>[];
  final List<String> originals = <String>[];
  final List<String> hidden = <String>[];
  int shuffle = 0;
  int library = 0;
  int bookshelf = 0;
  int restore = 0;
}

void main() {
  final DateTime now = DateTime(2026, 12, 16, 10, 0);
  final List<MaterialHubDaily> daily = <MaterialHubDaily>[
    MaterialHubDaily(
      title: 'Alpha story',
      url: 'https://example.com/alpha',
      sourceLabel: 'NPR News',
      kind: 'news',
      knownPercent: 74,
      wordCount: 900,
      estMinutes: 5,
      adviceLine: '预计 B1~B2 · 中等',
      reason: '公开源最新发布的一篇',
      publishedAt: DateTime(2026, 12, 16, 8, 0),
    ),
    MaterialHubDaily(
      title: 'Beta story',
      url: 'https://example.com/beta',
      sourceLabel: 'NASA 新闻',
      kind: 'news',
      publishedAt: DateTime(2026, 12, 15, 8, 0),
    ),
  ];

  Future<_Recorder> pumpHub(WidgetTester tester) async {
    final _Recorder r = _Recorder();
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
        home: Scaffold(
          body: SafeArea(
            bottom: false,
            child: MaterialHubHomeView(
              daily: daily,
              need: const MaterialNeed(),
              libraryCount: 128,
              bookshelfCount: 3,
              now: now,
              updatedAt: DateTime(2026, 12, 16, 9, 30),
              hiddenCount: 1,
              onScrollOffset: (_) {},
              onOpenDaily: (d) => r.opened.add(d.title),
              onOpenOriginal: (d) => r.originals.add(d.url),
              onHideDaily: (d) => r.hidden.add(d.url),
              onShuffleDaily: () => r.shuffle++,
              onRestoreHidden: () => r.restore++,
              onOpenNeed: () => r.needs.add('need'),
              onOpenDirection: (def) => r.directions.add(def.id),
              onOpenLibrary: () => r.library++,
              onOpenBookshelf: () => r.bookshelf++,
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 240));
    return r;
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump(const Duration(milliseconds: 120));
    await tester.tap(finder);
    await tester.pump(const Duration(milliseconds: 120));
  }

  testWidgets('点入口：找材料 → 三个方向 → 我的书架/材料库 → 恢复已隐藏，各走各的回调', (tester) async {
    final _Recorder r = await pumpHub(tester);

    await tapVisible(tester, find.text('找材料'));
    expect(r.needs.length, 1, reason: '「找材料」整行入口 → onOpenNeed');

    await tapVisible(tester, find.text('按题材'));
    await tapVisible(tester, find.text('按形式'));
    await tapVisible(tester, find.text('按场景'));
    expect(r.directions, <MaterialDirection>[
      MaterialDirection.topic,
      MaterialDirection.form,
      MaterialDirection.scene,
    ]);

    await tapVisible(tester, find.text('我的书架'));
    await tapVisible(tester, find.text('我的材料库'));
    expect(r.bookshelf, 1);
    expect(r.library, 1);

    final Finder restore = find.textContaining('恢复已隐藏');
    await tapVisible(tester, restore);
    expect(r.restore, 1);
    expect(tester.widget<Text>(restore).data, contains('1 条'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('卡片动作：开始阅读 / 换一篇 / 原文链接 / 不感兴趣 各走各的回调', (tester) async {
    final _Recorder r = await pumpHub(tester);

    // v2.40 轮播：第 2 张邻卡也会被 build；用 hitTestable 取当前这一张的动作。
    // 卡片在首屏直接可见，用 tap 即可 —— 别对 PageView 里的按钮调 ensureVisible：
    // 那会让 PageView 的 Scrollable 把按钮滚到视口左缘，邻卡的按钮也跟着可点。
    Future<void> tapCard(Finder finder) async {
      await tester.tap(finder);
      await tester.pump(const Duration(milliseconds: 140));
    }

    expect(find.text('开始阅读').hitTestable(), findsOneWidget);
    await tapCard(find.text('开始阅读').hitTestable());
    expect(r.opened, <String>['Alpha story']);

    await tapCard(find.text('换一篇').hitTestable());
    expect(r.shuffle, 1);

    await tapCard(find.text('原文链接').hitTestable());
    expect(r.originals, <String>['https://example.com/alpha']);

    await tapCard(find.byTooltip('不感兴趣').hitTestable());
    expect(r.hidden, <String>['https://example.com/alpha']);
    expect(tester.takeException(), isNull);
  });
}
