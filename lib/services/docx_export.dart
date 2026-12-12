import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import '../models/vocabulary.dart';

/// 零依赖的 **.docx 导出**(v2.31,用户 12/10 第 4 条:"词汇本支持导出 Word")。
///
/// 为什么不加 `docx`/`archive` 依赖:
/// - 项目纪律是"加插件依赖必须真跑一次 `flutter build apk`"(pubspec 里的血泪注释),
///   而 `docx` 类包多数把模板/zip 一起带进来,只为导一张表不值当;
/// - .docx 的本质是 **ZIP(store 无压缩)+ 3 个 XML**:
///   `[Content_Types].xml`、`_rels/.rels`、`word/document.xml`。
///   本文件自己写 ZIP(local header + central directory + EOCD)和 XML,约 300 行,
///   不引入任何依赖、不进 APK 体积。
///
/// 兼容性:输出的是标准 OOXML;Word / WPS / Google Docs 均可打开。
/// 单文件放在 `exports/` 下(与 CSV/备份同一目录),UI 仍按"显示路径"交付。
class DocxExport {
  DocxExport._();

  static const String _mimeDocxMain =
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml';

  // ───────────────────────────── 对外 API ─────────────────────────────

  /// 生成一份"词汇表" docx 字节(不落盘;便于单测直接校验 zip 结构)。
  static Uint8List buildVocabDocx({
    required String title,
    required String subtitle,
    required List<Vocabulary> vocab,
  }) {
    final List<List<String>> rows = <List<String>>[
      for (final Vocabulary v in vocab)
        <String>[
          v.word,
          _phonetic(v),
          v.translation ?? '',
          v.partOfSpeech ?? '',
          v.sourcePage ?? '',
        ],
    ];
    return buildTableDocx(
      title: title,
      subtitle: subtitle,
      headers: const <String>['单词', '音标', '释义', '词性', '页码'],
      rows: rows,
      footer: '由 ReadFlow 导出 · 共 ${vocab.length} 个词',
    );
  }

  /// 通用"标题 + 副标题 + 表格 + 页脚"docx。表格列宽按内容给固定比例,
  /// 长释义自动换行(Word 的表格本来就换行,不需要额外参数)。
  static Uint8List buildTableDocx({
    required String title,
    required String subtitle,
    required List<String> headers,
    required List<List<String>> rows,
    String? footer,
  }) {
    final String body = _documentXml(
      title: title,
      subtitle: subtitle,
      headers: headers,
      rows: rows,
      footer: footer,
    );
    return _zip(<String, List<int>>{
      '[Content_Types].xml': utf8.encode(_contentTypesXml),
      '_rels/.rels': utf8.encode(_relsXml),
      'word/document.xml': utf8.encode(body),
    });
  }

  /// 词汇表 → 真 .docx 文件;返回落盘路径(失败返回 null 并打印原因)。
  ///
  /// 目录与 `BackupService.write` 一致(`<external>/exports/`),
  /// 这样"最近导出:路径"的 UI 不用为 docx 再编一套。
  static Future<String?> exportVocabDocx({
    required String title,
    required String subtitle,
    required List<Vocabulary> vocab,
  }) async {
    if (vocab.isEmpty) return null;
    try {
      final Uint8List bytes = buildVocabDocx(
        title: title,
        subtitle: subtitle,
        vocab: vocab,
      );
      Directory dir;
      try {
        dir = (await getExternalStorageDirectory()) ??
            await getApplicationDocumentsDirectory();
      } catch (_) {
        dir = await getApplicationDocumentsDirectory();
      }
      final Directory exportDir = Directory('${dir.path}/exports');
      if (!exportDir.existsSync()) {
        await exportDir.create(recursive: true);
      }
      final String dirPath = exportDir.path;
      final String fileName =
          'readflow-${_safeFileName(title)}-${_stamp()}.docx';
      final File file = File('$dirPath/$fileName');
      await file.writeAsBytes(bytes, flush: true);
      return file.path;
    } catch (e) {
      stderr.writeln('ReadFlow docx 导出失败: $e');
      return null;
    }
  }

  // ───────────────────────────── OOXML ─────────────────────────────

  static const String _contentTypesXml =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" '
      'ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/word/document.xml" ContentType="$_mimeDocxMain"/>'
      '</Types>';

  static const String _relsXml =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" '
      'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" '
      'Target="word/document.xml"/>'
      '</Relationships>';

  static String _documentXml({
    required String title,
    required String subtitle,
    required List<String> headers,
    required List<List<String>> rows,
    String? footer,
  }) {
    final StringBuffer b = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n')
      ..write('<w:document '
          'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
          'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">')
      ..write('<w:body>');
    b.write(_paragraph(title, sizeHalfPoints: 36, bold: true));
    if (subtitle.trim().isNotEmpty) {
      b.write(_paragraph(subtitle, sizeHalfPoints: 20, color: '666666'));
    }
    b.write(_table(headers, rows));
    if (footer != null && footer.trim().isNotEmpty) {
      b.write(_paragraph(footer, sizeHalfPoints: 18, color: '888888'));
    }
    // A4 纵向 + 2cm 页边距(单位 twips:1cm≈567)
    b
      ..write('<w:sectPr><w:pgSz w:w="11906" w:h="16838"/>'
          '<w:pgMar w:top="1134" w:right="1134" w:bottom="1134" w:left="1134" '
          'w:header="567" w:footer="567" w:gutter="0"/></w:sectPr>')
      ..write('</w:body></w:document>');
    return b.toString();
  }

  static String _paragraph(
    String text, {
    required int sizeHalfPoints,
    bool bold = false,
    String? color,
  }) {
    return '<w:p><w:pPr><w:spacing w:after="80"/></w:pPr>'
        '<w:r><w:rPr><w:rFonts w:eastAsia="宋体" w:ascii="Calibri" w:hAnsi="Calibri"/>'
        '${bold ? '<w:b/>' : ''}'
        '<w:sz w:val="$sizeHalfPoints"/><w:szCs w:val="$sizeHalfPoints"/>'
        '${color != null ? '<w:color w:val="$color"/>' : ''}</w:rPr>'
        '<w:t xml:space="preserve">${_esc(text)}</w:t></w:r></w:p>';
  }

  static String _table(List<String> headers, List<List<String>> rows) {
    // 列宽比例(五列:词汇/音标/释义/词性/页码)——合计 16 个单位
    const List<int> flex = <int>[26, 22, 34, 10, 8];
    final StringBuffer b = StringBuffer()
      ..write('<w:tbl><w:tblPr>'
          '<w:tblW w:w="5000" w:type="pct"/>'
          '<w:tblBorders>'
          '${_border('top')}${_border('left')}${_border('bottom')}'
          '${_border('right')}${_border('insideH')}${_border('insideV')}'
          '</w:tblBorders>'
          '<w:tblLayout w:type="fixed"/>'
          '</w:tblPr>')
      ..write('<w:tr><w:trPr><w:tblHeader/></w:trPr>');
    for (var i = 0; i < headers.length; i++) {
      b.write(_cell(headers[i],
          width: flex[i % flex.length], bold: true, shade: 'F2F2F2'));
    }
    b.write('</w:tr>');
    for (final List<String> row in rows) {
      b.write('<w:tr>');
      for (var i = 0; i < row.length; i++) {
        b.write(_cell(row[i], width: flex[i % flex.length]));
      }
      b.write('</w:tr>');
    }
    b.write('</w:tbl>');
    // 表后空一行:Word 里表格紧贴页脚会很难看
    b.write('<w:p/>');
    return b.toString();
  }

  static String _cell(
    String text, {
    required int width,
    bool bold = false,
    String? shade,
  }) {
    final StringBuffer b = StringBuffer()
      ..write('<w:tc><w:tcPr><w:tcW w:w="${width * 60}" w:type="dxa"/>')
      ..write(shade != null ? '<w:shd w:val="clear" w:color="auto" w:fill="$shade"/>' : '')
      ..write('</w:tcPr>');
    // 单元格内按换行拆成多个段落(例句里可能有换行)
    final List<String> parts = text.split('\n');
    for (final String part in parts) {
      b
        ..write('<w:p><w:pPr><w:spacing w:after="0"/></w:pPr><w:r><w:rPr>')
        ..write(bold ? '<w:b/>' : '')
        ..write('<w:sz w:val="20"/><w:szCs w:val="20"/></w:rPr>')
        ..write('<w:t xml:space="preserve">${_esc(part)}</w:t></w:r></w:p>');
    }
    b.write('</w:tc>');
    return b.toString();
  }

  static String _border(String side) =>
      '<w:$side w:val="single" w:sz="4" w:space="0" w:color="D9D9D9"/>';

  static String _esc(String raw) => raw
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  static String _phonetic(Vocabulary v) {
    final String uk = (v.phoneticUk ?? v.phonetic ?? '').trim();
    final String us = (v.phoneticUs ?? '').trim();
    if (uk.isEmpty && us.isEmpty) return '';
    final StringBuffer b = StringBuffer();
    if (uk.isNotEmpty) b.write('英 /$uk/');
    if (us.isNotEmpty) {
      if (b.isNotEmpty) b.write(' ');
      b.write('美 /$us/');
    }
    return b.toString();
  }

  static String _safeFileName(String raw) {
    final String s = raw
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .replaceAll(RegExp(r'\s+'), '-')
        .trim();
    if (s.isEmpty) return '生词';
    return s.length <= 24 ? s : s.substring(0, 24);
  }

  static String _stamp([DateTime? now]) {
    final DateTime t = now ?? DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year}${two(t.month)}${two(t.day)}-${two(t.hour)}${two(t.minute)}';
  }

  // ───────────────────────────── ZIP(store) ─────────────────────────────

  /// 最小 ZIP 写入器:只支持 **store(无压缩)** —— Word 完全接受,
  /// 而且省掉 deflate 实现(压缩率对几 KB 的 XML 没有意义)。
  ///
  /// 结构:
  /// - 每个文件:local file header(30B + 名字) + 数据
  /// - 中央目录:central directory header(46B + 名字) × n
  /// - 结尾:EOCD(22B)
  /// 通用位标记 bit 11 置 1 = 文件名是 UTF-8(中文文件名必需)。
  static Uint8List _zip(Map<String, List<int>> files) {
    final BytesBuilder out = BytesBuilder(copy: false);
    final List<_ZipEntry> entries = <_ZipEntry>[];
    int offset = 0;
    final List<int> nameBytes = <int>[];

    for (final MapEntry<String, List<int>> f in files.entries) {
      final List<int> name = utf8.encode(f.key);
      final List<int> data = f.value;
      final int crc = _crc32(data);
      final _ZipEntry e = _ZipEntry(
        name: name,
        data: data,
        crc: crc,
        offset: offset,
      );
      entries.add(e);
      nameBytes
        ..clear()
        ..addAll(name);
      final List<int> header = <int>[
        ..._u32(0x04034b50), // local file header signature
        ..._u16(20), // version needed
        ..._u16(0x0800), // flags: UTF-8
        ..._u16(0), // method: store
        ..._u16(_dosTime()),
        ..._u16(_dosDate()),
        ..._u32(crc),
        ..._u32(data.length),
        ..._u32(data.length),
        ..._u16(name.length),
        ..._u16(0), // extra len
      ];
      out.add(header);
      out.add(nameBytes);
      out.add(data);
      offset += header.length + nameBytes.length + data.length;
    }

    final int cdOffset = offset;
    for (final _ZipEntry e in entries) {
      final List<int> header = <int>[
        ..._u32(0x02014b50), // central directory signature
        ..._u16(20), // version made by
        ..._u16(20), // version needed
        ..._u16(0x0800), // flags: UTF-8
        ..._u16(0), // method: store
        ..._u16(_dosTime()),
        ..._u16(_dosDate()),
        ..._u32(e.crc),
        ..._u32(e.data.length),
        ..._u32(e.data.length),
        ..._u16(e.name.length),
        ..._u16(0), // extra
        ..._u16(0), // comment
        ..._u16(0), // disk number start
        ..._u16(0), // internal attrs
        ..._u32(0), // external attrs
        ..._u32(e.offset),
      ];
      out.add(header);
      out.add(e.name);
      offset += header.length + e.name.length;
    }
    final int cdSize = offset - cdOffset;
    out.add(<int>[
      ..._u32(0x06054b50), // EOCD
      ..._u16(0), // disk
      ..._u16(0), // cd disk
      ..._u16(entries.length),
      ..._u16(entries.length),
      ..._u32(cdSize),
      ..._u32(cdOffset),
      ..._u16(0), // comment len
    ]);
    return out.toBytes();
  }

  static List<int> _u16(int v) => <int>[v & 0xFF, (v >> 8) & 0xFF];

  static List<int> _u32(int v) => <int>[
        v & 0xFF,
        (v >> 8) & 0xFF,
        (v >> 16) & 0xFF,
        (v >> 24) & 0xFF,
      ];

  static int _dosTime() => (12 << 11) | (0 << 5) | (0 ~/ 2); // 12:00:00
  static int _dosDate() => ((2026 - 1980) << 9) | (1 << 5) | 1; // 2026-01-01

  static final Uint32List _crcTable = _buildCrcTable();

  static Uint32List _buildCrcTable() {
    final Uint32List table = Uint32List(256);
    for (int i = 0; i < 256; i++) {
      int c = i;
      for (int k = 0; k < 8; k++) {
        c = (c & 1) == 1 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
      }
      table[i] = c & 0xFFFFFFFF;
    }
    return table;
  }

  static int _crc32(List<int> data) {
    int crc = 0xFFFFFFFF;
    for (final int b in data) {
      crc = _crcTable[(crc ^ b) & 0xFF] ^ (crc >> 8);
    }
    return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  }
}

class _ZipEntry {
  final List<int> name;
  final List<int> data;
  final int crc;
  final int offset;

  const _ZipEntry({
    required this.name,
    required this.data,
    required this.crc,
    required this.offset,
  });
}
