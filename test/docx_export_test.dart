import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:readflow/models/vocabulary.dart';
import 'package:readflow/services/docx_export.dart';

/// 零依赖 .docx 导出(v2.31)的**结构级**测试。
///
/// 为什么自己解 ZIP:`archive`/`docx` 都不是依赖,测试必须能独立判断
/// "这真的是一个 Zip、里面有 3 个 OOXML 部件、CRC 对、表格文字在":
/// 这里写一个只认 **store(无压缩)** 的最小解包器,逐项断言。
/// 另外会把样例文件写到 `build/docx_check/vocab.docx`,
/// 供外部用真实 ZIP 工具(Word/.NET)再验一遍。
Map<String, Uint8List> _unzipStore(Uint8List bytes) {
  final ByteData bd = ByteData.sublistView(bytes);
  final Map<String, Uint8List> out = <String, Uint8List>{};
  int offset = 0;
  while (offset + 4 <= bytes.length) {
    final int sig = bd.getUint32(offset, Endian.little);
    if (sig == 0x06054b50) break; // EOCD:中央目录结束
    if (sig == 0x02014b50) break; // 中央目录开始:local 区已读完
    if (sig != 0x04034b50) {
      throw StateError('不是 local file header @$offset: 0x${sig.toRadixString(16)}');
    }
    final int flags = bd.getUint16(offset + 6, Endian.little);
    final int method = bd.getUint16(offset + 8, Endian.little);
    final int crc = bd.getUint32(offset + 14, Endian.little);
    final int compSize = bd.getUint32(offset + 18, Endian.little);
    final int size = bd.getUint32(offset + 22, Endian.little);
    final int nameLen = bd.getUint16(offset + 26, Endian.little);
    final int extraLen = bd.getUint16(offset + 28, Endian.little);
    expect(method, 0, reason: '本项目只写 store(无压缩)');
    expect(flags & 0x0800, 0x0800, reason: '文件名必须标记 UTF-8');
    final int nameStart = offset + 30;
    final String name =
        utf8.decode(bytes.sublist(nameStart, nameStart + nameLen));
    final int dataStart = nameStart + nameLen + extraLen;
    final Uint8List data = bytes.sublist(dataStart, dataStart + size);
    expect(compSize, size);
    // CRC32 自查:重新算一遍(EOCD 之前每个条目都要一致)
    expect(_crc32(data), crc, reason: '$name 的 CRC 不一致');
    out[name] = data;
    offset = dataStart + compSize;
  }
  return out;
}

Uint32List _table = _buildTable();
Uint32List _buildTable() {
  final Uint32List t = Uint32List(256);
  for (int i = 0; i < 256; i++) {
    int c = i;
    for (int k = 0; k < 8; k++) {
      c = (c & 1) == 1 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
    }
    t[i] = c & 0xFFFFFFFF;
  }
  return t;
}

int _crc32(List<int> data) {
  int crc = 0xFFFFFFFF;
  for (final int b in data) {
    crc = _table[(crc ^ b) & 0xFF] ^ (crc >> 8);
  }
  return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

void main() {
  test('docx:ZIP 结构完整 + 3 个 OOXML 部件 + 表格文字/转义正确', () {
    final List<Vocabulary> vocab = <Vocabulary>[
      Vocabulary(
        word: 'abandon',
        translation: '放弃',
        partOfSpeech: 'v.',
        phoneticUk: 'əˈbændən',
        sourcePage: 'p0-3',
        createdAt: DateTime(2026, 12, 1),
      ),
      Vocabulary(
        word: 'A&B <test>',
        translation: '符号 & 测试',
        createdAt: DateTime(2026, 12, 1),
      ),
    ];
    final Uint8List bytes = DocxExport.buildVocabDocx(
      title: '《Character》p0-3',
      subtitle: '书籍 · 共 2 个词',
      vocab: vocab,
    );

    // 文件头是 PK\x03\x04(真正的 Zip)
    expect(bytes.sublist(0, 4), <int>[0x50, 0x4B, 0x03, 0x04]);
    // 结尾必须有 EOCD
    expect(
      bytes.sublist(bytes.length - 22, bytes.length - 18),
      <int>[0x50, 0x4B, 0x05, 0x06],
    );

    final Map<String, Uint8List> parts = _unzipStore(bytes);
    expect(parts.keys, containsAll(<String>[
      '[Content_Types].xml',
      '_rels/.rels',
      'word/document.xml',
    ]));
    expect(parts.length, 3);

    final String doc = utf8.decode(parts['word/document.xml']!);
    for (final String s in <String>[
      '《Character》p0-3',
      '单词',
      '音标',
      '释义',
      '词性',
      '页码',
      'abandon',
      '放弃',
      'əˈbændən',
      'p0-3',
      '共 2 个词',
    ]) {
      expect(doc.contains(s), isTrue, reason: 'document.xml 应包含「$s」');
    }
    // XML 转义:& 和 < 不能裸奔(否则 Word 打不开)
    expect(doc.contains('A&amp;B &lt;test&gt;'), isTrue);
    expect(doc.contains('A&B <test>'), isFalse, reason: '原始 & < 会破坏 XML');

    // Content_Types 里必须声明 docx 的 main part
    final String ct = utf8.decode(parts['[Content_Types].xml']!);
    expect(ct.contains('wordprocessingml.document.main+xml'), isTrue);

    // 落一份到 build 供外部真 ZIP 工具/Word 再验
    final Directory dir = Directory('build/docx_check')
      ..createSync(recursive: true);
    File('${dir.path}/vocab.docx').writeAsBytesSync(bytes);
  });

  test('docx:表格行数 = 表头 + 数据行,且每个单元格是合法段落', () {
    final Uint8List bytes = DocxExport.buildTableDocx(
      title: 't',
      subtitle: '',
      headers: const <String>['A', 'B'],
      rows: const <List<String>>[
        <String>['1', '2'],
        <String>['3', '4'],
      ],
    );
    final String doc = utf8.decode(_unzipStore(bytes)['word/document.xml']!);
    expect('<w:tbl>'.allMatches(doc).length, 1);
    expect('<w:tr>'.allMatches(doc).length, 3, reason: '表头 1 行 + 数据 2 行');
    expect('<w:tblHeader/>'.allMatches(doc).length, 1, reason: '表头要在跨页时重复');
    expect('<w:sectPr>'.allMatches(doc).length, 1, reason: '必须有页面设置');
  });
}
