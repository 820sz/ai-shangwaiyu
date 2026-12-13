/// v2.38 bug 3 行为测试：**打不开的源要收起 / 能打开的排前面（但不删）**。
///
/// 用户原话：「部分板块一直打不开」「打不开就要优先提高能打开的」。
///
/// 这里不联网：
/// - [ListeningReachability.probeAll] 走注入的假探测；
/// - [ListeningReachability.split] 是纯函数，直接断言排序与分组；
/// - 频道页用假探测结果渲染，断言"能打开的在上面、打不开的折叠、展开还在"。
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/config/theme.dart';
import 'package:readflow/screens/input/listening/listening_home_body.dart';
import 'package:readflow/services/listening/listening_reachability.dart';
import 'package:readflow/services/listening/listening_source.dart';
import 'package:readflow/widgets/rf/rf.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await Directory.systemTemp.createTemp('rf_listening_reach_test');
    Hive.init(tmp.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
  });

  // 假时钟坑（AGENTS.md）：tearDownAll 不 await Hive.close()
  tearDownAll(() {
    ListeningReachability.debugProbe = null;
    ListeningReachability.debugDisableWrites = false;
    try {
      Hive.close();
    } catch (_) {}
    try {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  setUp(() async {
    ListeningReachability.debugProbe = null;
    await ListeningReachability.clear();
    ListeningReachability.debugDisableWrites = true;
  });

  group('纯函数：分组与排序', () {
    test('没有探测结论时按注册表结论分组（预置源的老口径）', () {
      final ({List<ListeningSource> open, List<ListeningSource> blocked}) s =
          ListeningReachability.split(
        sources: ListeningSources.presets,
        reach: const <String, bool>{},
      );
      expect(s.open.map((ListeningSource x) => x.id),
          <String>['npr_life_kit', 'npr_planet_money', 'npr_up_first']);
      expect(s.blocked.map((ListeningSource x) => x.id),
          <String>['ted_talks', 'bbc_6min', 'voa_le']);
    });

    test('探测结论优先：实测能打开的挪到前面，实测打不开的收起来（都不删）', () {
      final ({List<ListeningSource> open, List<ListeningSource> blocked}) s =
          ListeningReachability.split(
        sources: ListeningSources.presets,
        reach: const <String, bool>{
          'ted_talks': true, // 这次网络能开
          'npr_life_kit': false, // 这次打不开
        },
      );
      expect(s.open.map((ListeningSource x) => x.id), contains('ted_talks'));
      expect(s.blocked.map((ListeningSource x) => x.id), contains('npr_life_kit'));
      expect(s.open.length, 3);
      expect(s.blocked.length, 3);
      expect(s.open.length + s.blocked.length, ListeningSources.presets.length,
          reason: '分组不能丢源（用户网络会变）');
    });
  });

  group('探测（注入假网络）', () {
    test('probeAll 并发探测并写进 24h 缓存（第二次不再发请求）', () async {
      ListeningReachability.debugDisableWrites = false;
      final List<String> probed = <String>[];
      ListeningReachability.debugProbe = (String url) async {
        probed.add(url);
        return url.contains('npr');
      };
      final Map<String, bool> r = await ListeningReachability.probeAll(
        ListeningSources.presets,
      );
      expect(r.length, ListeningSources.presets.length);
      expect(r['npr_life_kit'], isTrue);
      expect(r['ted_talks'], isFalse);
      expect(probed.length, ListeningSources.presets.length,
          reason: '第一次没有任何缓存，每个源都要探一次');

      // 再探一次：结论已落盘（24h 内），不该再发请求
      probed.clear();
      final Map<String, bool> again = await ListeningReachability.probeAll(
        ListeningSources.presets,
      );
      expect(again['ted_talks'], isFalse);
      expect(probed, isEmpty, reason: '24h 内复用缓存，不要每次都重新探');
    });

    test('记住结论 + 过期（>24h）重新探测', () async {
      ListeningReachability.debugDisableWrites = false;
      await ListeningReachability.rememberAll(<String, bool>{'ted_talks': true});
      expect(ListeningReachability.cached()['ted_talks'], isTrue);
      expect(ListeningReachability.of('ted_talks'), isTrue);

      // 手写一条 25 小时前的记录：必须被视为过期
      final Box<dynamic> box = Hive.box(AppConstants.hiveBoxSettings);
      final int old = DateTime.now()
          .subtract(const Duration(hours: 25))
          .millisecondsSinceEpoch;
      await box.put(ListeningReachability.hiveKey, <String, Object?>{
        'ted_talks': <String, Object?>{'ok': false, 'at': old},
      });
      expect(ListeningReachability.cached().containsKey('ted_talks'), isFalse);
      expect(ListeningReachability.of('ted_talks'), isNull);
      ListeningReachability.debugDisableWrites = true;
    });
  });

  group('频道页：能打开的排前面，打不开的折叠（不删）', () {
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
      await tester.pump();
      await tester.pump();
    }

    testWidgets('打不开的源收起成一节，点开还在（不是删掉）', (tester) async {
      ListeningReachability.debugProbe =
          (String url) async => url.contains('npr');
      await pumpHome(tester);
      expect(tester.takeException(), isNull);

      // 能打开的：NPR 三个正常列在「选一个源」里
      expect(find.text('NPR · Life Kit'), findsOneWidget);
      expect(find.text('NPR · Up First'), findsOneWidget);
      // 打不开的：先收起
      expect(find.text('可能打不开的源（3）'), findsOneWidget);
      expect(find.text('TED Talks Daily'), findsNothing,
          reason: '打不开的源先折叠起来，别让用户一个个点进去失望');
      expect(find.textContaining('在当前网络可能打不开'), findsWidgets);

      // 展开：三个都还在（用户网络变了还能试）
      final Finder fold = find.text('可能打不开的源（3）');
      await tester.ensureVisible(fold);
      await tester.pump();
      await tester.tap(fold);
      await tester.pump();
      expect(find.text('TED Talks Daily'), findsOneWidget);
      expect(find.text('BBC · 6 Minute'), findsOneWidget);
      expect(find.text('VOA Learning English'), findsOneWidget);
    });

    testWidgets('探测说某个源能开：它排到前面，不再收在折叠区', (tester) async {
      // 只有 TED 能开，NPR 反而打不开（模拟用户的真实网络）
      ListeningReachability.debugProbe =
          (String url) async => url.contains('TEDTalks');
      await pumpHome(tester);

      expect(find.text('TED Talks Daily'), findsOneWidget,
          reason: '实测能打开的源必须排到前面');
      expect(find.text('NPR · Life Kit'), findsNothing);
      expect(find.text('可能打不开的源（5）'), findsOneWidget);

      final Finder fold = find.text('可能打不开的源（5）');
      await tester.ensureVisible(fold);
      await tester.pump();
      await tester.tap(fold);
      await tester.pump();
      expect(find.text('NPR · Life Kit'), findsOneWidget,
          reason: '打不开的源只是收起，不能删掉');
    });
  });
}
