/// 回译对照记录落 Hive(稳定 key,不改数据库 schema)。
///
/// 为什么单独一个文件:`output_backtranslate.dart` 主文件接近 20,000 字节的
/// 提交闸门,而"记录 + 存取"是纯 I/O、和提示词/解析没有逻辑耦合 ——
/// 拆出来两边都清爽。主文件 export 本文件,调用方照样只 import 主文件。
library;

import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../config/constants.dart';

/// 一次回译对照的记录。
class BackTranslateRecord {
  final int id;
  final String reference;
  final String mine;
  final DateTime createdAt;
  final Map<String, dynamic> result;

  const BackTranslateRecord({
    required this.id,
    required this.reference,
    required this.mine,
    required this.createdAt,
    this.result = const <String, dynamic>{},
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'reference': reference,
        'mine': mine,
        'created_at': createdAt.toIso8601String(),
        'result': result,
      };

  static BackTranslateRecord? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final String reference = '${raw['reference'] ?? ''}'.trim();
    final String mine = '${raw['mine'] ?? ''}'.trim();
    if (reference.isEmpty || mine.isEmpty) return null;
    final created = DateTime.tryParse('${raw['created_at']}') ?? DateTime.now();
    final result = raw['result'];
    return BackTranslateRecord(
      id: (raw['id'] as num?)?.toInt() ?? created.millisecondsSinceEpoch,
      reference: reference,
      mine: mine,
      createdAt: created,
      result: result is Map
          ? Map<String, dynamic>.from(result)
          : const <String, dynamic>{},
    );
  }
}

/// 回译对照记录的存取(Hive settings box;失败静默)。
class BackTranslateStore {
  BackTranslateStore._();

  /// 稳定 key:以后升 v2 就新开一个,老 key 当历史留着
  static const String key = 'output_backtranslate_v1';

  static const int maxRecords = 20;

  static Box? get _box {
    try {
      return Hive.box(AppConstants.hiveBoxSettings);
    } catch (_) {
      return null;
    }
  }

  static List<BackTranslateRecord> loadAll() {
    try {
      final raw = _box?.get(key);
      if (raw is! List) return const <BackTranslateRecord>[];
      final out = <BackTranslateRecord>[];
      for (final item in raw) {
        final record = BackTranslateRecord.fromJson(item);
        if (record != null) out.add(record);
      }
      out.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return out;
    } catch (e) {
      debugPrint('ReadFlow 回译记录读取失败(当没有记录): $e');
      return const <BackTranslateRecord>[];
    }
  }

  /// 最近一条(页面顶部"上次对照过"用)
  static BackTranslateRecord? latest() {
    final all = loadAll();
    return all.isEmpty ? null : all.first;
  }

  static Future<void> append(BackTranslateRecord record) async {
    try {
      final box = _box;
      if (box == null) return;
      final all = <BackTranslateRecord>[record, ...loadAll()];
      final capped =
          all.length > maxRecords ? all.sublist(0, maxRecords) : all;
      await box.put(key, <Map<String, dynamic>>[
        for (final r in capped) r.toJson(),
      ]);
    } catch (e) {
      debugPrint('ReadFlow 回译记录保存失败(不影响这次对照): $e');
    }
  }

  static Future<void> clear() async {
    try {
      await _box?.delete(key);
    } catch (e) {
      debugPrint('ReadFlow 回译记录清理失败(忽略): $e');
    }
  }
}
