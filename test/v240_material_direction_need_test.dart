import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/services/material_discovery.dart';
import 'package:readflow/services/material_taxonomy.dart';

import 'channel_hide_harness.dart';

/// v2.40：**按需求（need）方向不回归** —— 仍走原官方搜索链路：
/// 引导卡「开始找真实材料」→ 官方搜索（替身）→ 旧结果卡（开始读/保存到我的/打开原文）；
/// 换一批仍带排除集合再搜；不出现方向页的"公开源/正在更新公开源"那一套。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await setUpChannelTestEnv();
  });

  tearDownAll(() async {
    await tearDownChannelTestEnv(tmp);
  });

  testWidgets('按需求：引导卡→开始找→旧结果卡；换一批再搜并排除已见', (tester) async {
    var round = 0;
    final excludes = <Set<String>>[];
    final swap = (Set<String> exclude) async {
      excludes.add(Set<String>.from(exclude));
      round++;
      if (round == 1) {
        return <DiscoveredCandidate>[
          const DiscoveredCandidate(
            title: 'Alpha climate report',
            url: 'https://example.com/alpha',
            sourceLabel: 'NPR',
            kind: 'news',
            snippet: '气候报道摘要',
          ),
          const DiscoveredCandidate(
            title: 'Beta language study',
            url: 'https://example.com/beta',
            sourceLabel: 'NPR',
            kind: 'news',
            snippet: '语言学习摘要',
          ),
        ];
      }
      return <DiscoveredCandidate>[
        const DiscoveredCandidate(
          title: 'Gamma deep sea essay',
          url: 'https://example.com/gamma',
          sourceLabel: 'DeepSeek 搜索',
          kind: 'news',
          snippet: '新的一批',
        ),
      ];
    };

    await pumpChannel(
      tester,
      direction: MaterialDirection.need,
      swap: swap,
    );
    await settleChannel(tester, rounds: 2, ms: 150);

    // 1. 按需求仍保留"开始找真实材料"引导卡（方向页是直接拉公开源、没有引导卡）
    expect(find.text('开始找真实材料'), findsOneWidget);
    expect(find.textContaining('公开源：'), findsNothing);
    expect(find.text('全部'), findsNothing, reason: '按需求没有子分类胶囊');
    expect(excludes, isEmpty, reason: '进页面不自动花钱搜索');

    // 2. 点「开始找真实材料」→ 官方搜索（替身）→ 旧结果卡（三动作在）
    await tester.tap(find.text('开始找真实材料'));
    await settleChannel(tester, rounds: 4, ms: 300);
    expect(excludes, hasLength(1));
    expect(find.text('Alpha climate report'), findsOneWidget);
    expect(find.text('Beta language study'), findsOneWidget);
    expect(find.text('开始读'), findsNWidgets(2));
    expect(find.text('保存到我的'), findsNWidgets(2));
    expect(find.text('打开原文'), findsNWidgets(2));
    expect(find.textContaining('本次结果'), findsOneWidget);
    expect(find.textContaining('正在更新公开源'), findsNothing);

    // 3. 换一批：仍走官方搜索，排除当前列表的 URL → 替换为新的一批
    await tester.tap(find.text('换一批'));
    await settleChannel(tester, rounds: 4, ms: 300);
    expect(excludes, hasLength(2));
    expect(excludes[1], containsAll(<String>[
      'https://example.com/alpha',
      'https://example.com/beta',
    ]));
    expect(find.text('Alpha climate report'), findsNothing);
    expect(find.text('Gamma deep sea essay'), findsOneWidget);
    expect(find.text('开始读'), findsOneWidget);

    await finishChannel(tester);
  });
}
