/// 错误档案的「可跳转上下文」编码（v2.37）。
///
/// ## 为什么要它
/// `error_tags` 是**聚合表**（source+tag 唯一，一行一个 tag 的累计次数），
/// 只有一个 `evidence` 文本列。以前各写入口随手塞一句人话（有时是词、有时是
/// "一集播客 5 题里错 2 题"），聚合之后**详情里就再也找不到那次出错的原文** ——
/// 用户原话："点进去也没法跳转对应错误的内容"。
///
/// ## 做法（不建新表、不迁移）
/// evidence 改成**带前缀的结构化文本**：
/// ```
/// rfref1:{"kind":"word","id":"glimpsed","text":"glimpsed","at":"2026-12-10T21:04:00"}
/// ```
/// - 前缀 `rfref1:` 一旦出现就按 JSON 解；解不出（旧数据/别人写的人话）就当普通文本；
/// - 前缀里不含 `|`、`;`、换行 —— 老的 `_parseEvidence` 按这些字符切分，
///   所以新格式不会被切坏（向后兼容，不用改历史数据）。
library;

import 'dart:convert';

/// 出错现场的引用：能定位到"那一次的原文/那个词/那一集"
class ErrorEvidence {
  const ErrorEvidence({
    required this.kind,
    this.id = '',
    this.text = '',
    this.at,
  });

  /// word / material / practice / listening / writing
  final String kind;

  /// 目标 id（词=词本身；材料=材料 id；练习=setId；听力=episode id；写译=log id）
  final String id;

  /// 出错时的原文片段（给用户看的那一句）
  final String text;

  final DateTime? at;

  static const String prefix = 'rfref1:';

  String encode() {
    final Map<String, Object?> map = <String, Object?>{
      'kind': kind,
      if (id.isNotEmpty) 'id': id,
      if (text.isNotEmpty) 'text': text,
      if (at != null) 'at': at!.toIso8601String(),
    };
    return '$prefix${jsonEncode(map)}';
  }

  /// 解析一条 evidence：新格式解成引用，旧格式整条当文本。
  static ErrorEvidence decode(String raw) {
    final String s = raw.trim();
    if (!s.startsWith(prefix)) {
      return ErrorEvidence(kind: '', text: s);
    }
    try {
      final Object? decoded = jsonDecode(s.substring(prefix.length));
      if (decoded is! Map) return ErrorEvidence(kind: '', text: s);
      return ErrorEvidence(
        kind: (decoded['kind'] ?? '').toString(),
        id: (decoded['id'] ?? '').toString(),
        text: (decoded['text'] ?? '').toString(),
        at: DateTime.tryParse((decoded['at'] ?? '').toString()),
      );
    } catch (_) {
      return ErrorEvidence(kind: '', text: s);
    }
  }

  /// 界面上要显示的那句话（引用优先，其次什么也不显示）
  String get display => text.isNotEmpty ? text : (id.isNotEmpty ? id : '');

  /// 这个引用能不能"去原处"（至少要有个目标）
  bool get canOpen => kind.isNotEmpty && (id.isNotEmpty || text.isNotEmpty);

  /// 「去原处」按钮文案（按类型说人话）
  String get openLabel {
    switch (kind) {
      case 'word':
        return '去复习这个词';
      case 'material':
        return '去读那篇材料';
      case 'writing':
        return '去看那篇写译';
      case 'practice':
        return '去看那次练习';
      case 'listening':
        return '去听那一集';
      default:
        return '去原处';
    }
  }
}
