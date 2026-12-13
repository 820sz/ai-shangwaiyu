/// 自由写 / 回译记录落 Hive(稳定 key,不动数据库 schema)。
///
/// 为什么单独一个文件:`output_freewrite.dart` 主文件已经接近 20,000 字节的
/// 提交闸门,而"记录 + 存取"是纯 I/O、和提示词/服务没有逻辑耦合 ——
/// 拆出来两边都清爽。主文件 `export` 本文件,调用方照样只 import 主文件。
library;

import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../config/constants.dart';

/// 一次自由写的记录(攒着给"接着上次那篇"和以后复盘用)。
class FreeWriteRecord {
  /// epoch 毫秒(同毫秒两条也不会覆盖:列表是 append)
  final int id;

  /// 话题 id;没选话题 = 空串
  final String topicId;

  /// 这一版原文
  final String text;

  final DateTime createdAt;

  /// 内容+语言两块反馈(存 JSON;界面暂时只读原文,留它是为了复盘时不用再调一次模型)
  final Map<String, dynamic> feedback;

  const FreeWriteRecord({
    required this.id,
    required this.topicId,
    required this.text,
    required this.createdAt,
    this.feedback = const <String, dynamic>{},
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'topic': topicId,
        'text': text,
        'created_at': createdAt.toIso8601String(),
        'feedback': feedback,
      };

  /// 容错:坏记录返回 null(跳过),不让一条脏数据毁掉整段历史
  static FreeWriteRecord? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final text = '${raw['text'] ?? ''}'.trim();
    if (text.isEmpty) return null;
    final created = DateTime.tryParse('${raw['created_at']}') ?? DateTime.now();
    final feedback = raw['feedback'];
    return FreeWriteRecord(
      id: (raw['id'] as num?)?.toInt() ?? created.millisecondsSinceEpoch,
      topicId: '${raw['topic'] ?? ''}',
      text: text,
      createdAt: created,
      feedback: feedback is Map
          ? Map<String, dynamic>.from(feedback)
          : const <String, dynamic>{},
    );
  }
}

/// 自由写记录的存取(Hive settings box;box 没打开/读写失败一律静默降级)。
///
/// key 是**稳定**的:`output_freewrite_v1`。以后换结构升 v2,老 key 留着当历史,
/// 不做"读到一半猜结构"的兼容。
class FreeWriteStore {
  FreeWriteStore._();

  static const String key = 'output_freewrite_v1';

  /// 只留最近 30 条:自由写是流水,不是档案馆(别让 Hive 里堆几千条 JSON)
  static const int maxRecords = 30;

  static Box? get _box {
    try {
      return Hive.box(AppConstants.hiveBoxSettings);
    } catch (_) {
      return null; // 未初始化(测试/极早期启动):静默降级,不抛
    }
  }

  /// 全部记录(新→旧);坏数据跳过
  static List<FreeWriteRecord> loadAll() {
    try {
      final raw = _box?.get(key);
      if (raw is! List) return const <FreeWriteRecord>[];
      final out = <FreeWriteRecord>[];
      for (final item in raw) {
        final record = FreeWriteRecord.fromJson(item);
        if (record != null) out.add(record);
      }
      out.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return out;
    } catch (e) {
      debugPrint('ReadFlow 自由写记录读取失败(当没有记录): $e');
      return const <FreeWriteRecord>[];
    }
  }

  /// 最近一条(首页/编辑区"接着上次那篇"用)
  static FreeWriteRecord? latest() {
    final all = loadAll();
    return all.isEmpty ? null : all.first;
  }

  /// 追加一条(新的在最前;超过 [maxRecords] 从尾部裁掉) —— 失败静默
  static Future<void> append(FreeWriteRecord record) async {
    try {
      final box = _box;
      if (box == null) return;
      final all = <FreeWriteRecord>[record, ...loadAll()];
      final capped =
          all.length > maxRecords ? all.sublist(0, maxRecords) : all;
      await box.put(key, <Map<String, dynamic>>[
        for (final r in capped) r.toJson(),
      ]);
    } catch (e) {
      debugPrint('ReadFlow 自由写记录保存失败(不影响这次反馈): $e');
    }
  }

  /// 清空(用户「重写」清到空时用;测试也用它兜底)
  static Future<void> clear() async {
    try {
      await _box?.delete(key);
    } catch (e) {
      debugPrint('ReadFlow 自由写记录清理失败(忽略): $e');
    }
  }
}
