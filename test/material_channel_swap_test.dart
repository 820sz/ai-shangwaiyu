import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/material_discovery.dart';

import 'channel_hide_harness.dart';

/// B4-1 · 「换一批」真的换了一批（整体替换），且把本次会话看过的 URL 全部排除。
///
/// 检索实现由 `debugSwapDiscover` 注入固定假候选（不联网），但走的是生产
/// 同一条 `_applySwappedBatch` 路径，所以验收的就是线上逻辑。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await setUpChannelTestEnv();
  });

  tearDownAll(() async {
    await tearDownChannelTestEnv(tmp);
  });

  testWidgets('换一批:换成新的一批，上一批不再显示，且看过的 URL 被排除', (tester) async {
    await seedChannel(tester);

    Set<String>? seenExclude;
    // 假检索:只返回一条全新的;同时把"排除集"记下来给断言用
    Future<List<DiscoveredCandidate>> fakeSwap(Set<String> exclude) async {
      seenExclude = exclude;
      return <DiscoveredCandidate>[
        const DiscoveredCandidate(
          title: 'Gamma deep sea essay',
          url: 'https://example.com/gamma',
          sourceLabel: 'DeepSeek 搜索',
          kind: 'news',
          snippet: '新的一批里的一篇',
          authority: 3,
        ),
      ];
    }

    await pumpChannel(tester, swap: fakeSwap);
    expect(find.text('Alpha climate report'), findsOneWidget);

    final swapButton = find.text('换一批');
    expect(swapButton, findsOneWidget, reason: '发现页顶部要能一次点到「换一批」');
    await tester.tap(swapButton);
    await settleChannel(tester);

    // 1. 新旧替换:上一批不再显示，新那批出现
    expect(find.text('Alpha climate report'), findsNothing);
    expect(find.text('Beta language study'), findsNothing);
    expect(find.text('Gamma deep sea essay'), findsOneWidget);

    // 2. 排除集包含"刚刚看过的两条"—— 这才是"不再天天同几篇"的机制
    expect(seenExclude, isNotNull);
    expect(seenExclude!, contains('https://example.com/alpha'));
    expect(seenExclude!, contains('https://example.com/beta'));

    // 3. 换过的这一批进了快照:重进频道看到的是新那批（不是旧的回来）
    await pumpChannel(tester, key: const ValueKey('reenter'));
    expect(find.text('Gamma deep sea essay'), findsOneWidget);
    expect(find.text('Alpha climate report'), findsNothing);

    await finishChannel(tester);
  });
}
