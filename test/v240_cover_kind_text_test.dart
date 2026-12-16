import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/input/material_hub/material_hub_daily_card.dart';
import 'package:readflow/services/material_daily.dart';
import 'package:readflow/widgets/art_cover.dart';
import 'package:readflow/widgets/material_cover.dart';
import 'package:readflow/widgets/rf/rf.dart';

/// v2.40 封面类型小字去重（Lead 2026-12-16 下午：「卡片封面上『外刊/新闻』出现了
/// 两次…保留一处即可」）。
///
/// `MaterialCover.showKindText` 是**可选参数、默认 true**（其它页面行为不变）；
/// 材料中心首页轮播卡传 false → 只留左上类型胶囊 + 左下 Lv 徽标，右下不再重复。
/// 这里钉四件事：默认仍是两处（旧行为）；传 false 后只剩左上；`ArtCover` 透传；
/// 真实卡片（`MaterialHubDailyCard`）只出现一处类型文字。
void main() {
  Widget host(Widget child, {double width = 328, double height = 148}) => MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: Center(
            child: SizedBox(width: width, height: height, child: child),
          ),
        ),
      );

  testWidgets('默认 MaterialCover（大卡、无真图）仍画两处类型文字：左上胶囊 + 右下小字', (tester) async {
    await tester.pumpWidget(host(const MaterialCover(
      seed: 'For Ukraine Kherson ceasefire',
      kind: 'news',
      height: 148,
      levelLabel: 'Lv8',
    )));
    await tester.pump();
    expect(find.text('外刊/新闻'), findsNWidgets(2));
    expect(find.text('Lv8'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('MaterialCover.showKindText:false → 只留左上类型胶囊 + 左下 Lv', (tester) async {
    await tester.pumpWidget(host(const MaterialCover(
      seed: 'For Ukraine Kherson ceasefire',
      kind: 'news',
      height: 148,
      levelLabel: 'Lv8',
      showKindText: false,
    )));
    await tester.pump();
    expect(find.text('外刊/新闻'), findsOneWidget);
    expect(find.text('Lv8'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ArtCover 透传 showKindText（禁网渲染）', (tester) async {
    await tester.pumpWidget(host(const ArtCover(
      title: 'For Ukraine Kherson ceasefire',
      kind: 'news',
      height: 148,
      levelLabel: 'Lv8',
      enableFetch: false,
      showKindText: false,
    )));
    await tester.pump();
    expect(find.text('外刊/新闻'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(host(const ArtCover(
      title: 'For Ukraine Kherson ceasefire',
      kind: 'news',
      height: 148,
      levelLabel: 'Lv8',
      enableFetch: false,
    )));
    await tester.pump();
    expect(find.text('外刊/新闻'), findsNWidgets(2), reason: '不传仍按旧行为');
  });

  testWidgets('首页真实卡片：封面上类型文字只出现一次（无右下重复灰字）', (tester) async {
    final DateTime now = DateTime(2026, 12, 16, 10, 0);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: ListView(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: MaterialHubDailyCard(
                data: MaterialHubDaily(
                  title: "For Ukraine's Kherson region, a short ceasefire",
                  titleCn: '对乌克兰赫尔松地区而言，短暂停火',
                  sourceLabel: 'NPR News',
                  kind: 'news',
                  levelLabel: 'Lv8',
                  knownPercent: 74,
                  wordCount: 1010,
                  estMinutes: 6,
                  adviceLine: '预计 B1~B2 · 中等',
                  url: 'https://www.npr.org/story/1',
                  publishedAt: DateTime(2026, 12, 16, 0, 5),
                ),
                now: now,
                fillHeight: false,
                onOpenDaily: (_) {},
                onShuffleDaily: () {},
              ),
            ),
          ],
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 240));
    expect(find.text('外刊/新闻'), findsOneWidget, reason: '类型只在左上角出现一次');
    expect(find.text('Lv8'), findsOneWidget);
    expect(find.byType(RfCard), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
