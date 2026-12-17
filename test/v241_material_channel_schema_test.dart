import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'package:readflow/config/constants.dart';
import 'package:readflow/services/material_channel.dart';

/// v2.41 方向快照结构版本（纯逻辑，不跑 widget）：
/// - `ChannelRunSnapshot.schema` 随 JSON 往返；无 schema 的旧 JSON → 0；
/// - `loadSnapshot(minSchema: 2)`：旧/脏快照 → null 且删旧 key（不留旧垃圾）；
///   `minSchema` 默认 0 → need/旧按需快照照常读、不删 key。
void main() {
  late Directory hiveDir;

  setUp(() async {
    hiveDir = await Directory.systemTemp.createTemp('hive_schema_241');
    Hive.init(hiveDir.path);
    await Hive.openBox(AppConstants.hiveBoxSettings);
  });

  tearDown(() async {
    try {
      await Hive.deleteFromDisk();
    } catch (_) {}
    try {
      if (hiveDir.existsSync()) hiveDir.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('toJson/fromJson 往返 schema；无 schema 旧 JSON → 0', () {
    final legacy = channelSnapshotFromJson(jsonEncode(<String, Object?>{
      'items': <Object?>[],
      'updated_at': '2026-12-16T08:00:00.000Z',
      'api_requests': 1,
      'cost_cny': 0.005,
    }));
    expect(legacy, isNotNull);
    expect(legacy!.schema, 0);
    expect(legacy.toJson()['schema'], 0);

    final v2 = ChannelRunSnapshot(
      items: const <Map<String, Object?>>[],
      updatedAt: DateTime(2026, 12, 17, 1),
      schema: 2,
      apiRequests: 3,
      costCny: 0.015,
    );
    final back = channelSnapshotFromJson(jsonEncode(v2.toJson()))!;
    expect(back.schema, 2);
    expect(back.apiRequests, 3);
    expect(back.costCny, closeTo(0.015, 1e-9));
  });

  test('loadSnapshot(minSchema:2)：旧/脏快照返回 null 并删旧 key；minSchema 0 照常读', () async {
    final box = Hive.box(AppConstants.hiveBoxSettings);
    final key = '${MaterialChannelStore.boxKeyPrefix}topic:probe';
    await box.put(
      key,
      jsonEncode(<String, Object?>{
        'items': const <Object?>[],
        'updated_at': '2026-12-16T08:00:00.000Z',
      }),
    );
    // need / 默认：旧快照可读
    expect(await MaterialChannelStore.loadSnapshot('topic:probe'), isNotNull);
    expect(box.get(key), isNotNull);
    // 方向：旧快照当无快照并删旧 key（只删发现快照 key）
    expect(
      await MaterialChannelStore.loadSnapshot('topic:probe', minSchema: 2),
      isNull,
    );
    expect(box.get(key), isNull, reason: '旧方向快照 key 被清掉');
    // 脏 JSON 同理
    await box.put(key, '{not-json');
    expect(
      await MaterialChannelStore.loadSnapshot('topic:probe', minSchema: 2),
      isNull,
    );
    expect(box.get(key), isNull, reason: '脏方向快照 key 也清掉');
    // 当前版本正常读
    await MaterialChannelStore.saveRun(
      'topic:probe',
      items: const <Map<String, Object?>>[],
      apiRequests: 0,
      costCny: 0,
      queriesUsed: const <String>[],
      schema: kDirectionSnapshotSchema,
    );
    final ok = await MaterialChannelStore.loadSnapshot(
      'topic:probe',
      minSchema: 2,
    );
    expect(ok, isNotNull);
    expect(ok!.schema, 2);
    await box.delete(key);
  });

  test('saveRun 默认 schema=0（need 兼容）；方向传 2；append 保留新 schema', () async {
    final box = Hive.box(AppConstants.hiveBoxSettings);
    await MaterialChannelStore.saveRun(
      'need:all',
      items: const <Map<String, Object?>>[],
      apiRequests: 1,
      costCny: 0.005,
      queriesUsed: const <String>['q'],
    );
    final rawNeed = jsonDecode(
      box.get('${MaterialChannelStore.boxKeyPrefix}need:all') as String,
    ) as Map<String, dynamic>;
    expect(rawNeed['schema'], 0);
    await MaterialChannelStore.saveRun(
      'topic:append',
      items: const <Map<String, Object?>>[],
      apiRequests: 0,
      costCny: 0,
      queriesUsed: const <String>[],
      schema: kDirectionSnapshotSchema,
    );
    await MaterialChannelStore.saveRun(
      'topic:append',
      items: const <Map<String, Object?>>[],
      apiRequests: 0,
      costCny: 0,
      queriesUsed: const <String>[],
      append: true,
      schema: kDirectionSnapshotSchema,
    );
    final rawDir = jsonDecode(
      box.get('${MaterialChannelStore.boxKeyPrefix}topic:append') as String,
    ) as Map<String, dynamic>;
    expect(rawDir['schema'], kDirectionSnapshotSchema);
  });
}
