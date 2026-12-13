/// v2.35 B1：听力频道页 **搜索 / 难度筛选 / 刷新 / 坏域名提示** widget 测试。
///
/// 不联网：页面只在用户点开某个源时才请求 feed；这里只测首屏交互。
/// 守：
/// 1. 按难度筛选 chips 真的过滤源（入门/适中/偏难）；
/// 2. 搜索框真的过滤源（名字/关键词）；
/// 3. 「刷新全部源」清缓存并给反馈；
/// 4. Hive 里的失败域名有记录时，常驻入口显示条数，能一键清掉。
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/input/listening/listening_home_body.dart';
import 'package:readflow/services/listening/listening_probe.dart';
import 'package:readflow/services/listening/listening_reachability.dart';
import 'package:readflow/widgets/rf/rf.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await Directory.systemTemp.createTemp('rf_listening_home_test');
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
    // v2.38：频道页进页面会探测源可达性 —— 这里注入"全部能打开"，
    // 既不联网，也不会把源折叠起来（本文件测的是筛选/搜索/刷新）。
    ListeningReachability.debugProbe = (String feedUrl) async => true;
    ListeningReachability.debugDisableWrites = true;
  });

  // 注意（AGENTS.md 假时钟坑）：widget 测试跑在假时钟里，**任何 await 真实 I/O
  // 都会永久挂住** —— 所以这里不做 setUp 清库、tearDownAll 不 await Hive.close。
  tearDownAll(() {
    ListeningReachability.debugProbe = null;
    ListeningReachability.debugDisableWrites = false;
    try {
      Hive.close(); // 不 await：等它落盘会把测试文件挂死
    } catch (_) {}
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } catch (_) {
      // 临时目录被占用无所谓（系统会回收），不能让收拾现场把测试判失败
    }
  });

  Future<void> pumpHome(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: SingleChildScrollView(
            padding: RfGap.page,
            child: const ListeningHomeBody(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('按难度筛选：chip 过滤源，不匹配的源消失', (tester) async {
    await pumpHome(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('NPR · Life Kit'), findsOneWidget);
    expect(find.text('TED Talks Daily'), findsOneWidget);

    // 偏难 = level ≥ 4：Up First / TED 在，Life Kit(2) / Planet Money(3) 不在
    await tester.tap(find.widgetWithText(RfPillButton, '偏难'));
    await tester.pumpAndSettle();
    expect(find.text('TED Talks Daily'), findsOneWidget);
    expect(find.text('NPR · Up First'), findsOneWidget);
    expect(find.text('NPR · Life Kit'), findsNothing);
    expect(find.text('NPR · Planet Money'), findsNothing);

    // 入门 = level ≤ 2：VOA(1) / Life Kit(2) 在，Up First(4) 不在
    await tester.tap(find.widgetWithText(RfPillButton, '入门'));
    await tester.pumpAndSettle();
    expect(find.text('NPR · Life Kit'), findsOneWidget);
    expect(find.text('VOA Learning English'), findsOneWidget);
    expect(find.text('NPR · Up First'), findsNothing);

    // 全部：恢复
    await tester.tap(find.widgetWithText(RfPillButton, '全部'));
    await tester.pumpAndSettle();
    expect(find.text('NPR · Up First'), findsOneWidget);
    expect(find.text('TED Talks Daily'), findsOneWidget);
  });

  testWidgets('搜索框按源名/关键词过滤', (tester) async {
    await pumpHome(tester);
    final Finder search = find.byType(TextField).first;
    expect(find.byTooltip('刷新(绕过缓存)'), findsOneWidget);

    await tester.enterText(search, 'bbc');
    await tester.pumpAndSettle();
    expect(find.text('BBC · 6 Minute'), findsOneWidget);
    expect(find.text('NPR · Life Kit'), findsNothing);

    // 按关键词（源描述/主题）也能搜到
    await tester.enterText(search, '经济');
    await tester.pumpAndSettle();
    expect(find.text('NPR · Planet Money'), findsOneWidget);
    expect(find.text('BBC · 6 Minute'), findsNothing);

    // 搜不到时给空态，而不是一片空白
    await tester.enterText(search, '没有这个源zzz');
    await tester.pumpAndSettle();
    expect(find.textContaining('没有匹配'), findsWidgets);
    expect(find.text('清空筛选'), findsOneWidget);
    await tester.tap(find.text('清空筛选'));
    await tester.pumpAndSettle();
    expect(find.text('NPR · Life Kit'), findsOneWidget);
  });

  testWidgets('刷新全部源：清缓存 + 给反馈', (tester) async {
    await pumpHome(tester);
    // 这一行在首屏之下：先滚到可见再点，否则点击落在屏幕外
    final Finder row = find.text('刷新全部源');
    await tester.ensureVisible(row);
    await tester.pump();
    await tester.tap(row);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    expect(find.textContaining('已刷新'), findsOneWidget);
  });

  testWidgets('坏域名常驻入口：显示条数，能一键清掉', (tester) async {
    // Hive 写盘是真实 IO：widget 测试在假时钟里，必须放进 runAsync 才不挂
    await tester.runAsync(() async {
      await ListeningBadDomains.remember(
        'https://npr.simplecastaudio.com/a.mp3',
      );
    });
    await pumpHome(tester);
    final Finder row = find.text('清除「可能打不开」标记');
    await tester.ensureVisible(row);
    await tester.pump();
    expect(find.textContaining('已记录 1 个失败域名'), findsOneWidget);

    await tester.tap(row);
    await tester.pump();
    // Hive 写盘是真实 IO：假时钟里得借 runAsync 让它真的落盘，再 pump 出结果
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 80));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    expect(find.textContaining('已清除失败域名标记'), findsOneWidget);
    expect(ListeningBadDomains.all(), isEmpty);
    expect(find.textContaining('当前没有失败域名记录'), findsOneWidget);
  });
}
