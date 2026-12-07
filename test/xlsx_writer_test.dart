import 'dart:convert';
import 'dart:io';

import 'package:cafe/features/reports/xlsx_writer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('crc32 matches the standard check value', () {
    expect(crc32(utf8.encode('123456789')), 0xCBF43926);
  });

  test('cell names run past Z', () {
    expect(columnName(0), 'A');
    expect(columnName(25), 'Z');
    expect(columnName(26), 'AA');
  });

  test('numbers stay numbers and text is escaped', () {
    final xml = sheetXml([
      ['Waiter', 'Sales'],
      ['A & <B>', 125.5],
    ]);
    expect(xml, contains('<c r="B2"><v>125.5</v></c>'));
    expect(xml, contains('A &amp; &lt;B&gt;'));
  });

  test('the workbook is a zip that unzip accepts', () async {
    final dir = Directory.systemTemp.createTempSync('xlsx');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/r.xlsx')
      ..writeAsBytesSync(
        buildXlsx('Waiter sales', [
          ['Waiter', 'Sales'],
          ['ரவி', 10],
        ]),
      );
    final check = await Process.run('unzip', ['-t', file.path]);
    expect(check.exitCode, 0, reason: '${check.stdout}${check.stderr}');
    final sheet = await Process.run('unzip', [
      '-p',
      file.path,
      'xl/worksheets/sheet1.xml',
    ], stdoutEncoding: utf8);
    expect(sheet.stdout, contains('ரவி'));
  }, skip: Platform.isWindows);
}
