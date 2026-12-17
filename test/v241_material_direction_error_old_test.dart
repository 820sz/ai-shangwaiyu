import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/services/material_channel.dart';
import 'package:readflow/services/material_direction_catalog.dart';
import 'package:readflow/services/material_hide_ledger.dart';
import 'package:readflow/services/material_taxonomy.dart';

import 'channel_hide_harness.dart';

/// v2.41：旧 v2.39 快照无效 + 首次重拉时全部源失败 → **错误态**（可重试），
/// 不退回显示旧垃圾 `Nature News & Comment/DeepSeek 搜索`，也不把旧快照当空结果。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;

  setUpAll(() async {
    tmp = await setUpChannelTestEnv();
  });

  tearDownAll(() async {
    await tearDownChannelTestEnv(tmp);
  });

  Map<String, Object?> oldNature(String url) => <String, Object?>{
        'title': 'Nature News & Comment',
        'url': url,
        'sourceLabel': 'DeepSeek 搜索 · 自然',
        'kind': 'article',
        'snippet': '旧摘要',
        'date': '2026-12-09T08:00:00.000Z',
      };

  testWidgets('旧快照无效 + 全源失败：走错误态，不显示旧垃圾', (tester) async {
    await tester.runAsync(() async {
      await MaterialHideLedger.clearAllForTest();
      await MaterialChannelStore.clearAllForTest();
      await Hive.box(AppConstants.hiveBoxSettings).put(
        '${MaterialChannelStore.boxKeyPrefix}topic:all',
        jsonEncode(<String, Object?>{
          'items': <Map<String, Object?>>[
            oldNature('https://www.nature.com/news/comment'),
            oldNature('https://www.nature.com/news/comment-two'),
          ],
          'updated_at': DateTime.now().toIso8601String(),
        }),
      );
    });
    final sourceIds = resolveDirectionSelection(
      direction: MaterialDirection.topic,
    ).feedSources.map((s) => s.id).toSet();
    await pumpChannel(
      tester,
      direction: MaterialDirection.topic,
      pool: fakeDirectionPool(failing: sourceIds),
      translation: fakeTitleTranslation(),
    );
    await settleChannel(tester, rounds: 3, ms: 250);

    expect(find.text('公开源这次都没连上'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    expect(find.textContaining('Nature News'), findsNothing);
    expect(find.textContaining('DeepSeek'), findsNothing);
    expect(find.textContaining('共 0 篇'), findsNothing);

    await finishChannel(tester);
  });
}
