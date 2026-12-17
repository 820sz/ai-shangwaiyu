/// v2.41 W3 行为测试 ·「找材料」入口页（真实 `FindMaterialScreen`）：
/// - 两条路 = 上下全宽大卡：完整「按我的情况找」不截断（不是「按我的情…」）；
/// - 删副标 / 4 chips / 上次搜过·基线盒 / 底部解释；
/// - 最近搜过 = 单行横滑（空则整段隐藏），上次结果一行，历史 sheet 仍可回填；
/// - 点「自由搜」/「按我的情况找」/ 历史里的一条都还能进对应页。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/screens/input/find_material_screen.dart';
import 'package:readflow/screens/input/free_search_screen.dart';
import 'package:readflow/screens/input/need_search_screen.dart';
import 'package:readflow/widgets/material_result_list.dart';

import 'v241_find_need_harness.dart';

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

  group('找材料入口页（真实 FindMaterialScreen）', () {
    testWidgets('两条路上下大卡完整不截断；删副标/chips/上次搜过/基线/底部解释；最近/上次/历史/入口仍可用',
        (tester) async {
      await pumpScreen(
        tester,
        FindMaterialScreen(
          initialContext: v241NeedContext(),
          initialHistory: const <String>['原子习惯', '写作这回事', 'climate change'],
          initialLastRun: FindMaterialLastRun(
            count: 6,
            updatedAt: DateTime.now().subtract(const Duration(minutes: 2)),
          ),
        ),
        size: const Size(390, 844),
      );
      expect(tester.takeException(), isNull);

      // 标题完整（无省略号/无 maxLines 截断），两大卡上下排列
      expect(find.text('找材料'), findsOneWidget);
      expect(find.text('自由搜'), findsOneWidget);
      expect(find.text('按我的情况找'), findsOneWidget);
      expect(find.textContaining('按我的情…'), findsNothing);
      expect(find.textContaining('按我的情...'), findsNothing);
      final Text needTitle = tester.widget<Text>(find.text('按我的情况找'));
      expect(needTitle.maxLines, isNull, reason: '入口卡标题不设 maxLines，完整显示');
      expect(tester.getSize(find.text('按我的情况找')).height, lessThan(34),
          reason: '完整一行（不折行也不截断）');
      final Rect freeCard = tester.getRect(find.text('自由搜'));
      final Rect needCard = tester.getRect(find.text('按我的情况找'));
      expect(needCard.top, greaterThan(freeCard.bottom), reason: '两条路上下排列（不再并排挤成小卡）');
      expect(find.text('输入关键词，搜公开原文。'), findsOneWidget);
      expect(find.text('按水平、目标和弱项挑。'), findsOneWidget);
      expect(find.text('去搜'), findsOneWidget);
      expect(find.text('按情况找'), findsOneWidget);

      // 删掉的旧块
      expect(find.textContaining('两条路'), findsNothing);
      expect(find.textContaining('两张卡各进一个独立页面'), findsNothing);
      expect(find.textContaining('不花 AI 钱'), findsNothing);
      expect(find.text('关键词'), findsNothing);
      expect(find.text('来源'), findsNothing);
      expect(find.text('类型'), findsNothing);
      expect(find.text('难度'), findsNothing);
      expect(find.text('上次搜过'), findsNothing);
      expect(find.text('基线'), findsNothing);
      expect(find.textContaining('已掌握'), findsNothing);
      expect(find.textContaining('待测'), findsNothing);

      // 最近搜过：单行横向滚动的短胶囊（不是第二主角）；上次结果一行
      expect(find.text('最近搜过'), findsOneWidget);
      expect(find.text('原子习惯'), findsOneWidget);
      expect(find.text('写作这回事'), findsOneWidget);
      expect(find.text('climate change'), findsOneWidget);
      expect(find.text('上次找的结果还在'), findsOneWidget);
      expect(find.textContaining('6 篇 ·'), findsOneWidget);
      expect(find.text('继续看'), findsOneWidget);
      // 历史入口仍在页头
      expect(find.text('历史'), findsOneWidget);

      // 历史 sheet 仍能打开、点一条回填自由搜
      await tester.tap(find.text('历史'));
      await v241Pump(tester, 5);
      expect(find.text('搜索历史'), findsOneWidget);
      await tester.tap(find.text('原子习惯').last);
      await v241Pump(tester, 8);
      expect(find.byType(FreeSearchScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('点「按我的情况找」大卡 → 进独立结果页', (tester) async {
      await pumpScreen(
        tester,
        FindMaterialScreen(
          initialContext: v241NeedContext(),
          initialHistory: const <String>['原子习惯'],
        ),
        size: const Size(390, 844),
      );
      await tester.tap(find.text('按我的情况找'));
      await v241Pump(tester, 8);
      expect(find.byType(NeedSearchScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('点「自由搜」大卡 → 进自由搜页（不带上次关键词也可直接进）', (tester) async {
      await pumpScreen(
        tester,
        FindMaterialScreen(
          initialContext: v241NeedContext(),
          initialHistory: const <String>[],
        ),
        size: const Size(390, 844),
      );
      await tester.tap(find.text('自由搜'));
      await v241Pump(tester, 8);
      expect(find.byType(FreeSearchScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('空历史：最近搜过整段隐藏；无上次结果：不占位', (tester) async {
      await pumpScreen(
        tester,
        FindMaterialScreen(
          initialContext: v241NeedContext(),
          initialHistory: const <String>[],
        ),
        size: const Size(390, 844),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('最近搜过'), findsNothing);
      expect(find.text('上次找的结果还在'), findsNothing);
      expect(find.text('自由搜'), findsOneWidget);
      expect(find.text('按我的情况找'), findsOneWidget);
    });
  });
}
