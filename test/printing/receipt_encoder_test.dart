import 'dart:typed_data';

import 'package:cafe/features/printing/escpos_encoder.dart';
import 'package:cafe/features/printing/receipt_doc.dart';
import 'package:flutter_test/flutter_test.dart';

/// True when [needle] appears in [bytes].
bool containsBytes(Uint8List bytes, List<int> needle) {
  for (var i = 0; i <= bytes.length - needle.length; i++) {
    var ok = true;
    for (var j = 0; j < needle.length; j++) {
      if (bytes[i + j] != needle[j]) {
        ok = false;
        break;
      }
    }
    if (ok) return true;
  }
  return false;
}

String asText(Uint8List bytes) =>
    String.fromCharCodes(bytes.where((b) => b >= 32 && b < 127));

/// Printable characters of each printed line (split at line feeds).
List<String> printedLines(Uint8List bytes) => String.fromCharCodes(
  bytes.where((b) => b == 0x0A || (b >= 32 && b < 127)),
).split('\n');

void main() {
  group('paper widths and wrapping', () {
    test('80 mm is 48 columns, 58 mm is 32', () {
      expect(paperColumns(80), 48);
      expect(paperColumns(58), 32);
    });

    test('wrapText breaks on words and hard-breaks long words', () {
      expect(wrapText('one two three', 7), ['one two', 'three']);
      expect(wrapText('abcdefghij', 4), ['abcd', 'efgh', 'ij']);
      expect(wrapText('', 10), ['']);
    });

    test('padPair puts the right part against the edge', () {
      expect(padPair('Total', '10.00', 20), 'Total${' ' * 10}10.00');
      expect(padPair('Total', '10.00', 20).length, 20);
    });

    test('padPair shortens a long left part instead of overflowing', () {
      final s = padPair('A very long item name here', '99.00', 20);
      expect(s.length, 20);
      expect(s.endsWith('99.00'), isTrue);
    });
  });

  group('encodeEscPos', () {
    test('starts with the initialise command', () {
      final b = encodeEscPos(const ReceiptDoc([TextLine('Hi')]), cut: false);
      expect(b.sublist(0, 2), [0x1B, 0x40]);
    });

    test('prints the text and a line feed', () {
      final b = encodeEscPos(const ReceiptDoc([TextLine('Hello')]), cut: false);
      expect(asText(b), contains('Hello'));
      expect(containsBytes(b, [0x0A]), isTrue);
    });

    test('centre and bold commands wrap the text', () {
      final b = encodeEscPos(
        const ReceiptDoc([
          TextLine('X', align: ReceiptAlign.center, bold: true),
        ]),
        cut: false,
      );
      expect(containsBytes(b, [0x1B, 0x61, 0x01]), isTrue); // centre
      expect(containsBytes(b, [0x1B, 0x45, 0x01]), isTrue); // bold on
      expect(containsBytes(b, [0x1B, 0x45, 0x00]), isTrue); // bold off
      expect(containsBytes(b, [0x1B, 0x61, 0x00]), isTrue); // back to left
    });

    test('double size uses GS !', () {
      final b = encodeEscPos(const ReceiptDoc([TextLine('T5', size: 2)]),
          cut: false);
      expect(containsBytes(b, [0x1D, 0x21, 0x11]), isTrue);
      expect(containsBytes(b, [0x1D, 0x21, 0x00]), isTrue);
    });

    test('inverted text uses GS B', () {
      final b = encodeEscPos(const ReceiptDoc([TextLine('X', invert: true)]),
          cut: false);
      expect(containsBytes(b, [0x1D, 0x42, 0x01]), isTrue);
      expect(containsBytes(b, [0x1D, 0x42, 0x00]), isTrue);
    });

    test('the rupee sign and other symbols become safe ASCII', () {
      final b = encodeEscPos(
        const ReceiptDoc([TextLine('₹90 × 2 – ok · done ✖')]),
        cut: false,
      );
      expect(b.every((x) => x < 128), isTrue);
      expect(asText(b), contains('Rs90 x 2 - ok - done x'));
    });

    test('text outside the printer code page prints as ?', () {
      final b = encodeEscPos(const ReceiptDoc([TextLine('தோசை')]), cut: false);
      expect(b.every((x) => x < 128), isTrue);
      expect(asText(b), contains('?'));
    });

    test('a pair line fills the paper width', () {
      final b = encodeEscPos(
        const ReceiptDoc([PairLine('Total', '10.00')]),
        paperMm: 58,
        cut: false,
      );
      final line = asText(b).replaceFirst(RegExp(r'^@'), '');
      expect(line.contains('Total'), isTrue);
      expect(line.length, greaterThanOrEqualTo(32));
    });

    test('a rule line is as wide as the paper', () {
      final b = encodeEscPos(const ReceiptDoc([RuleLine()]),
          paperMm: 80, cut: false);
      expect(asText(b), contains('-' * 48));
    });

    test('double-size text wraps at half the columns', () {
      final b = encodeEscPos(
        ReceiptDoc([TextLine('a' * 30, size: 2)]),
        paperMm: 58,
        cut: false,
      );
      // 32 columns / 2 = 16 per line -> 30 chars need two lines.
      final lines = printedLines(b);
      expect(lines.where((l) => l.contains('a' * 16)), hasLength(1));
      expect(lines.where((l) => l.contains('a' * 14)), hasLength(2));
      expect(lines.any((l) => l.contains('a' * 17)), isFalse);
    });

    test('a QR code uses the GS ( k sequence', () {
      final b = encodeEscPos(const ReceiptDoc([QrLine('upi://pay?pa=a@b')]),
          cut: false);
      expect(containsBytes(b, [0x1D, 0x28, 0x6B]), isTrue);
      expect(asText(b), contains('upi://pay?pa=a@b'));
      // Print command: GS ( k 03 00 31 51 30
      expect(containsBytes(b, [0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x51, 0x30]),
          isTrue);
    });

    test('cuts the paper at the end', () {
      final b = encodeEscPos(const ReceiptDoc([TextLine('x')]), cut: true);
      expect(b.sublist(b.length - 3), [0x1D, 0x56, 0x01]);
    });

    test('no cut when switched off', () {
      final b = encodeEscPos(const ReceiptDoc([TextLine('x')]), cut: false);
      expect(containsBytes(b, [0x1D, 0x56]), isFalse);
    });

    test('opens the cash drawer and beeps when asked', () {
      final b = encodeEscPos(
        const ReceiptDoc([TextLine('x')]),
        cut: false,
        openDrawer: true,
        beep: true,
      );
      expect(containsBytes(b, [0x1B, 0x70, 0x00]), isTrue);
      expect(containsBytes(b, [0x1B, 0x42]), isTrue);
    });

    test('blank lines add line feeds', () {
      final one = encodeEscPos(const ReceiptDoc([TextLine('x')]), cut: false);
      final more = encodeEscPos(
        const ReceiptDoc([TextLine('x'), BlankLine(3)]),
        cut: false,
      );
      expect(more.length - one.length, 3);
    });
  });
}
