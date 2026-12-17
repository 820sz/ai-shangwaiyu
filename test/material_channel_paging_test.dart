import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/input/material_channel_screen.dart';
import 'package:readflow/services/database.dart';
import 'package:readflow/services/material_channel.dart';
import 'package:readflow/services/material_taxonomy.dart';

import 'channel_hide_harness.dart' show channelCard, pumpChannel, settleChannel;

/// 频道页「翻批（换一批=池内下一批）/ 分类条随滚动收起」测试（v2.40 新语义）。
///
/// 三种口径：
/// 1. **纯函数**：页数/夹紧/页区间；
/// 2. **滚动收起**：分类胶囊随内容滚走，滚走后出现迷你玻璃条；点「改范围」回顶；
/// 3. **翻批**：12 条池 → 第 1 批 10 条、第 2 批 2 条；「换一批」= 下一批（不联网）；
///    最后一页再点 → 提示「已看完 12 篇，点刷新看新文章」；不再有底部分页条/继续找更多。
void main() {
  group('分页纯函数', () {
    test('页数:0 条也算 1 页(不会出现"第 1 / 0 页")', () {
      expect(materialChannelPageCount(0), 1);
      expect(materialChannelPageCount(-3), 1);
    });

    test('页数:按每页 10 条向上取整', () {
      expect(materialChannelPageCount(1), 1);
      expect(materialChannelPageCount(10), 1);
      expect(materialChannelPageCount(11), 2);
      expect(materialChannelPageCount(20), 2);
      expect(materialChannelPageCount(21), 3);
      expect(materialChannelPageCount(120), 12);
    });

    test('页数:pageSize 非法时退化成 1 页(防御脏参数)', () {
      expect(materialChannelPageCount(50, pageSize: 0), 1);
      expect(materialChannelPageCount(50, pageSize: -5), 1);
    });

    test('页码夹紧:负数 → 0,越界 → 最后一页', () {
      expect(materialChannelPageClamp(-1, 12), 0);
      expect(materialChannelPageClamp(0, 12), 0);
      expect(materialChannelPageClamp(1, 12), 1);
      expect(materialChannelPageClamp(9, 12), 1);
      expect(materialChannelPageClamp(0, 0), 0);
    });

    test('页区间:第 2 页取 10..12(末页不满也正确)', () {
      expect(materialChannelPageRange(0, 12), (start: 0, end: 10));
      expect(materialChannelPageRange(1, 12), (start: 10, end: 12));
      expect(materialChannelPageRange(5, 12), (start: 10, end: 12));
      expect(materialChannelPageRange(0, 0), (start: 0, end: 0));
    });
  });

  group('频道页翻批 + 滚动收起（渲染）', () {
    late Directory tmp;

    setUp(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      tmp = await Directory.systemTemp.createTemp('rf_channel_paging');
      await databaseFactory.setDatabasesPath(tmp.path);
      await DatabaseService.resetForTest();
      Hive.init(tmp.path);
      await Hive.openBox(AppConstants.hiveBoxSettings);

      // 12 条新鲜快照（第 1 批 10 条、第 2 批 2 条）
      await MaterialChannelStore.saveRun(
        'topic:all',
        items: <Map<String, Object?>>[
          for (var i = 1; i <= 12; i++)
            channelCard(
              'Test material ${i.toString().padLeft(2, '0')}',
              'https://example.com/item/$i',
              sourceLabel: '测试源',
              kind: 'news',
            ),
        ],
        apiRequests: 0,
        costCny: 0,
        queriesUsed: const <String>[],
        schema: kDirectionSnapshotSchema,
      );
    });

    tearDown(() async {
      // 页面有后台封面补抓（失败表写 Hive）等 fire-and-forget：收尾加超时吞错，
      // 避免 Hive.close 等不到排空而把整个测试文件拖成 did not complete。
      try {
        await DatabaseService.resetForTest().timeout(const Duration(seconds: 2));
      } catch (_) {}
      try {
        await Hive.close().timeout(const Duration(seconds: 2));
      } catch (_) {}
      try {
        await databaseFactory
            .deleteDatabase(p.join(tmp.path, AppConstants.dbName));
      } catch (_) {}
      try {
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      } catch (_) {}
    });

    Future<void> pumpScreen(WidgetTester tester) async {
      await pumpChannel(tester, direction: MaterialDirection.topic);
      await settleChannel(tester, rounds: 2, ms: 150);
      expect(find.text('全部'), findsOneWidget);
    }

    /// 迷你玻璃条上的「改范围」所在 AnimatedOpacity 的目标透明度（0 = 未滚走）。
    double compactBarOpacity(WidgetTester tester) {
      final f = find.ancestor(
        of: find.text('改范围'),
        matching: find.byType(AnimatedOpacity),
      );
      return tester.widget<AnimatedOpacity>(f.first).opacity;
    }

    Finder listScrollable() => find.descendant(
          of: find.byType(CustomScrollView).first,
          matching: find.byType(Scrollable),
        );

    testWidgets('分类条随滚动滚走,滚走后出现紧凑范围条;点改范围回顶', (tester) async {
      await pumpScreen(tester);

      // 初始：分类胶囊在视口内；迷你条透明（未滚走）
      expect(find.text('全部'), findsOneWidget);
      expect(find.text('科学与技术'), findsOneWidget);
      expect(compactBarOpacity(tester), 0);

      // 上滑 300px（从页头区域起手，避开卡片上的按钮）→ 分类胶囊滚走、迷你条接住
      await tester.dragFrom(const Offset(195, 120), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(compactBarOpacity(tester), 1);
      expect(find.text('改范围'), findsOneWidget);
      expect(find.text('按题材 · 整个方向'), findsOneWidget);

      // 点「改范围」回顶：分类胶囊回来、迷你条收起
      await tester.tap(find.text('改范围'));
      await tester.pumpAndSettle();
      expect(compactBarOpacity(tester), 0);
      expect(find.text('全部'), findsOneWidget);
    });

    testWidgets('12 条池 10+2：换一批=下一批（不联网）；最后一页提示刷新；无底部分页条', (tester) async {
      await pumpScreen(tester);

      // 第 1 批 10 条（首屏能看到 01；11/12 在第 2 批）
      expect(find.text('Test material 01'), findsOneWidget);
      expect(find.text('Test material 11'), findsNothing);
      expect(find.textContaining('共 12 篇'), findsOneWidget);
      expect(find.textContaining('第 1/2 批'), findsOneWidget);
      // v2.40：只留顶部「换一批」一套翻批；底部页码/继续找更多/还有 N 页删掉
      expect(find.text('下一页'), findsNothing);
      expect(find.text('上一页'), findsNothing);
      expect(find.text('继续找更多'), findsNothing);
      expect(find.textContaining('还有 '), findsNothing);

      // 换一批 → 第 2 批（2 条）：内容替换且不回顶部残留旧卡
      await tester.tap(find.text('换一批'));
      await tester.pumpAndSettle();
      expect(find.text('Test material 11'), findsOneWidget);
      expect(find.text('Test material 12'), findsOneWidget);
      expect(find.text('Test material 01'), findsNothing);
      expect(find.textContaining('第 2/2 批'), findsOneWidget);

      // 最后一页再点换一批 → 如实提示「已看完 12 篇，点刷新看新文章」，当前结果保留
      await tester.tap(find.text('换一批'));
      await settleChannel(tester, rounds: 1, ms: 120);
      expect(find.textContaining('已看完 12 篇'), findsOneWidget);
      expect(find.text('Test material 11'), findsOneWidget);
      // 不重新联网：没有公开源更新行/状态
      expect(find.textContaining('正在更新公开源'), findsNothing);

      await tester.pump(const Duration(seconds: 6));
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
