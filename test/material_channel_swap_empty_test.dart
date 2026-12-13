import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/material_discovery.dart';

import 'channel_hide_harness.dart';

/// B4-1 · 「换一批」真的没有新材料时：如实报数，不假装刷新。
///
/// 用户最反感的是"点了没反应/假装刷新"——所以这条测试守的是**诚实**
/// （"暂时没有更多新推荐（已经看完全部 N 条）"）以及"别把手上这批毁掉"。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await setUpChannelTestEnv();
  });

  tearDownAll(() async {
    await tearDownChannelTestEnv(tmp);
  });

  testWidgets('换一批没有新材料:保留原结果 + 明确说已经看完全部 N 条', (tester) async {
    await seedChannel(tester);

    var askedExclude = <String>{};
    await pumpChannel(
      tester,
      swap: (exclude) async {
        askedExclude = exclude;
        // 检索方老老实实"没有新的"（真实链路排除后为空也是这样）
        return const <DiscoveredCandidate>[];
      },
    );

    await tester.tap(find.text('换一批'));
    await settleChannel(tester);

    // 1. 原来的结果不被清空（没换到就别毁掉手头这批）
    expect(find.text('Alpha climate report'), findsOneWidget);
    expect(find.text('Beta language study'), findsOneWidget);
    // 2. 明确说"已经看完全部 N 条",而不是装作换过了
    expect(find.textContaining('暂时没有更多新推荐'), findsOneWidget);
    expect(find.textContaining('已经看完全部'), findsOneWidget);
    // 3. 排除集里确实带着这次会话看过的条目（所以"没有新的"才有依据）
    expect(askedExclude.length, greaterThanOrEqualTo(2));

    await finishChannel(tester);
  });
}
