/// A minimal one-sheet .xlsx writer for report export. An .xlsx file is a zip
/// of XML parts; the parts are stored uncompressed, so no zip package is needed.
library;

import 'dart:convert';
import 'dart:typed_data';

/// Builds a workbook with one sheet. The first row is the heading row.
/// Numbers become number cells, everything else text.
Uint8List buildXlsx(String sheetName, List<List<Object?>> rows) {
  const head = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';
  const rel =
      'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
  const types = 'application/vnd.openxmlformats-officedocument.spreadsheetml';
  return _zip({
    '[Content_Types].xml':
        '$head<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="$types.sheet.main+xml"/>'
        '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="$types.worksheet+xml"/>'
        '</Types>',
    '_rels/.rels':
        '$head<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="$rel/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>',
    'xl/workbook.xml':
        '$head<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="$rel">'
        '<sheets><sheet name="${_escape(sheetName)}" sheetId="1" r:id="rId1"/></sheets>'
        '</workbook>',
    'xl/_rels/workbook.xml.rels':
        '$head<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="$rel/worksheet" Target="worksheets/sheet1.xml"/>'
        '</Relationships>',
    'xl/worksheets/sheet1.xml': sheetXml(rows),
  });
}

String sheetXml(List<List<Object?>> rows) {
  final out = StringBuffer(
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
    '<sheetData>',
  );
  for (var r = 0; r < rows.length; r++) {
    out.write('<row r="${r + 1}">');
    for (var c = 0; c < rows[r].length; c++) {
      final v = rows[r][c];
      final ref = '${columnName(c)}${r + 1}';
      if (v is num && v.isFinite) {
        out.write('<c r="$ref"><v>$v</v></c>');
      } else if (v != null) {
        out.write(
          '<c r="$ref" t="inlineStr"><is><t>${_escape('$v')}</t></is></c>',
        );
      }
    }
    out.write('</row>');
  }
  out.write('</sheetData></worksheet>');
  return out.toString();
}

String columnName(int index) {
  var n = index + 1;
  var name = '';
  while (n > 0) {
    n--;
    name = String.fromCharCode(65 + n % 26) + name;
    n ~/= 26;
  }
  return name;
}

String _escape(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

int crc32(List<int> data) {
  var crc = 0xFFFFFFFF;
  for (final byte in data) {
    crc ^= byte;
    for (var i = 0; i < 8; i++) {
      crc = (crc & 1) == 1 ? (crc >> 1) ^ 0xEDB88320 : crc >> 1;
    }
  }
  return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

/// A zip archive with stored (uncompressed) entries.
Uint8List _zip(Map<String, String> files) {
  final body = BytesBuilder();
  final directory = BytesBuilder();
  List<int> u16(int v) => [v & 0xFF, (v >> 8) & 0xFF];
  List<int> u32(int v) => [...u16(v & 0xFFFF), ...u16((v >> 16) & 0xFFFF)];
  // 1 January 1980, the earliest date a zip can hold.
  final stamp = [...u16(0), ...u16(0x21)];

  for (final entry in files.entries) {
    final name = utf8.encode(entry.key);
    final data = utf8.encode(entry.value);
    final sizes = [
      ...u32(crc32(data)),
      ...u32(data.length),
      ...u32(data.length),
    ];
    final offset = body.length;
    body
      ..add(u32(0x04034B50))
      ..add([...u16(20), ...u16(0), ...u16(0), ...stamp, ...sizes])
      ..add([...u16(name.length), ...u16(0)])
      ..add(name)
      ..add(data);
    directory
      ..add(u32(0x02014B50))
      ..add([...u16(20), ...u16(20), ...u16(0), ...u16(0), ...stamp, ...sizes])
      ..add([...u16(name.length), ...u16(0), ...u16(0), ...u16(0), ...u16(0)])
      ..add([...u32(0), ...u32(offset)])
      ..add(name);
  }
  final start = body.length;
  final dir = directory.takeBytes();
  body
    ..add(dir)
    ..add(u32(0x06054B50))
    ..add([...u16(0), ...u16(0), ...u16(files.length), ...u16(files.length)])
    ..add([...u32(dir.length), ...u32(start), ...u16(0)]);
  return body.takeBytes();
}
