/// 错误档案「可跳转上下文」编码（v2.37）。
///
/// 守的是用户那句"点进去也没法跳转对应错误的内容"：
/// 新写入必须带能解析的引用；旧数据（纯人话）不能解析成引用、也就不会出现假按钮。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:readflow/services/error_evidence.dart';

void main() {
  test('编码 → 解码：词/写译 都能还原出 kind 与原文', () {
    final String raw = ErrorEvidence(
      kind: 'word',
      id: 'glimpsed',
      text: 'glimpsed',
    ).encode();
    expect(raw.startsWith(ErrorEvidence.prefix), isTrue);
    final ErrorEvidence ref = ErrorEvidence.decode(raw);
    expect(ref.kind, 'word');
    expect(ref.id, 'glimpsed');
    expect(ref.display, 'glimpsed');
    expect(ref.canOpen, isTrue);
    expect(ref.openLabel, '去复习这个词');
  });

  test('旧数据（纯人话）不冒充引用：kind 为空、不给按钮', () {
    final ErrorEvidence ref =
        ErrorEvidence.decode('一集播客 5 题里错 2 题');
    expect(ref.kind, isEmpty);
    expect(ref.display, contains('错 2 题'));
    expect(ref.canOpen, isFalse);
  });

  test('损坏的 rfref 前缀不崩：退回当纯文本', () {
    final ErrorEvidence ref = ErrorEvidence.decode('${ErrorEvidence.prefix}{坏JSON');
    expect(ref.kind, isEmpty);
    expect(ref.text, isNotEmpty);
  });

  test('前缀里不含 | ; 换行 —— 老的第板按这些字符切分也不会切坏', () {
    final String raw = ErrorEvidence(
      kind: 'writing',
      text: 'I am very tired.',
      id: '12',
    ).encode();
    expect(raw.contains('|'), isFalse);
    expect(raw.contains(';'), isFalse);
    expect(raw.contains('\n'), isFalse);
    final ErrorEvidence ref = ErrorEvidence.decode(raw);
    expect(ref.kind, 'writing');
    expect(ref.id, '12');
    expect(ref.openLabel, '去看那篇写译');
  });
}
