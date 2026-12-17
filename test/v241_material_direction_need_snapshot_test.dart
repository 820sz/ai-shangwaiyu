import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/services/material_channel.dart';
import 'package:readflow/services/material_discovery.dart';
import 'package:readflow/services/material_hide_ledger.dart';
import 'package:readflow/services/material_taxonomy.dart';

import 'channel_hide_harness.dart';

/// v2.41：快照 schema 只约束方向找；**按需求（need）旧快照（schema 0、DeepSeek
/// 搜索来源）照常可读**：不失效、不自动搜、不删 key。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await setUpChannelTestEnv();
  });

  tearDownAll(() async {
    await tearDownChannelTestEnv(tmp);
  });

  testWidgets('need 旧快照（schema 0、DeepSeek 来源）照常读：不失效、不自动搜、不删 key', (tester) async {
    await tester.runAsync(() async {
      await MaterialHideLedger.clearAllForTest();
      await MaterialChannelStore.clearAllForTest();
      // 旧按需快照：无 schema（= schema 0）
      await MaterialChannelStore.saveRun(
        'need:all',
        items: <Map<String, Object?>>[
          <String, Object?>{
            'title': 'Alpha climate report',
            'url': 'https://example.com/alpha',
            'sourceLabel': 'DeepSeek 搜索 · NPR',
            'kind': 'article',
            'snippet': '按需搜索旧摘要',
            'date': '2026-12-16T08:00:00.000Z',
            'fromSearchApi': true,
          },
        ],
        apiRequests: 2,
        costCny: 0.01,
        queriesUsed: const <String>['climate'],
      );
    });

    var searchCalls = 0;
    await pumpChannel(
      tester,
      direction: MaterialDirection.need,
      swap: (Set<String> exclude) async {
        searchCalls++;
        return const <DiscoveredCandidate>[];
      },
    );
    await settleChannel(tester, rounds: 3, ms: 250);

    expect(find.text('Alpha climate report'), findsOneWidget, reason: '按需旧快照仍可显示');
    expect(searchCalls, 0, reason: '新鲜旧按需快照不自动再搜');
    final raw = Hive.box(AppConstants.hiveBoxSettings)
        .get('${MaterialChannelStore.boxKeyPrefix}need:all');
    expect(raw, isNotNull);
    expect((jsonDecode(raw as String) as Map<String, dynamic>)['items'], hasLength(1));
    expect((jsonDecode(raw as String) as Map<String, dynamic>)['schema'] ?? 0, 0);

    await finishChannel(tester);
  });
}
