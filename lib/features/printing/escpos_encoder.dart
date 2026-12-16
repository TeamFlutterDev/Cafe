/// Turns a [ReceiptDoc] into ESC/POS bytes for thermal receipt printers.
///
/// Text is sent as plain ASCII: a thermal printer's default code page can't
/// print ₹ or Indian scripts, so common symbols are replaced and anything
/// else prints as `?`. (Printing local-language names needs image mode, which
/// is not built yet.)
library;

import 'dart:typed_data';

import 'receipt_doc.dart';

const _esc = 0x1B;
const _gs = 0x1D;

const _replacements = {
  '₹': 'Rs',
  '×': 'x',
  '–': '-',
  '—': '-',
  '−': '-',
  '·': '-',
  '•': '*',
  '✖': 'x',
  '✓': 'v',
  '’': "'",
  '‘': "'",
  '“': '"',
  '”': '"',
  '…': '...',
};

/// Printable ASCII for [text]; symbols are swapped, the rest becomes `?`.
List<int> _ascii(String text) {
  final out = <int>[];
  for (final rune in text.runes) {
    final ch = String.fromCharCode(rune);
    final sub = _replacements[ch];
    if (sub != null) {
      out.addAll(sub.codeUnits);
    } else if (rune >= 32 && rune < 127) {
      out.add(rune);
    } else {
      out.add(0x3F); // ?
    }
  }
  return out;
}

/// Text a thermal printer (or the PDF fallback) can print: symbols swapped,
/// everything outside ASCII shown as `?`.
String printableAscii(String text) => String.fromCharCodes(_ascii(text));

/// Converts an RGBA8888 pixel buffer ([width] × [height]) into packed 1-bit
/// MSB-first rows (`1` = dark dot, `0` = paper) ready for ESC/POS `GS v 0`.
Uint8List rgbaToEscPosMono(
  Uint8List rgba,
  int width,
  int height, {
  int threshold = 165,
}) {
  final widthBytes = (width + 7) ~/ 8;
  final mono = Uint8List(widthBytes * height);
  for (var y = 0; y < height; y++) {
    final rowOffset = y * widthBytes;
    for (var x = 0; x < width; x++) {
      final p = (y * width + x) * 4;
      if (p + 3 >= rgba.length) continue;
      final a = rgba[p + 3];
      if (a < 96) continue;
      // Blend over white background before thresholding luminance.
      final alpha = a / 255.0;
      final r = rgba[p] * alpha + 255 * (1 - alpha);
      final g = rgba[p + 1] * alpha + 255 * (1 - alpha);
      final b = rgba[p + 2] * alpha + 255 * (1 - alpha);
      final lum = 0.299 * r + 0.587 * g + 0.114 * b;
      if (lum < threshold) {
        mono[rowOffset + (x >> 3)] |= 0x80 >> (x & 7);
      }
    }
  }
  return mono;
}

Uint8List encodeEscPos(
  ReceiptDoc doc, {
  int paperMm = 80,
  bool cut = true,
  bool openDrawer = false,
  bool beep = false,
}) {
  final columns = paperColumns(paperMm);
  final out = <int>[_esc, 0x40]; // initialise

  void line(List<int> bytes) {
    out
      ..addAll(bytes)
      ..add(0x0A);
  }

  void style({
    required ReceiptAlign align,
    required bool bold,
    required int size,
    required bool invert,
  }) {
    out
      ..addAll([
        _esc,
        0x61,
        switch (align) {
          ReceiptAlign.left => 0,
          ReceiptAlign.center => 1,
          ReceiptAlign.right => 2,
        },
      ])
      ..addAll([_esc, 0x45, bold ? 1 : 0])
      ..addAll([_gs, 0x21, size >= 2 ? 0x11 : 0x00])
      ..addAll([_gs, 0x42, invert ? 1 : 0]);
  }

  void resetStyle() => style(
    align: ReceiptAlign.left,
    bold: false,
    size: 1,
    invert: false,
  );

  for (final l in doc.lines) {
    switch (l) {
      case TextLine():
        final width = l.size >= 2 ? columns ~/ 2 : columns;
        style(align: l.align, bold: l.bold, size: l.size, invert: l.invert);
        for (final part in wrapText(printableAscii(l.text), width)) {
          line(part.codeUnits);
        }
        resetStyle();
      case PairLine():
        final width = l.size >= 2 ? columns ~/ 2 : columns;
        style(
          align: ReceiptAlign.left,
          bold: l.bold,
          size: l.size,
          invert: l.invert,
        );
        line(
          padPair(printableAscii(l.left), printableAscii(l.right), width).codeUnits,
        );
        resetStyle();
      case ColumnsLine():
        style(
          align: ReceiptAlign.left,
          bold: l.bold,
          size: l.size,
          invert: l.invert,
        );
        for (final part in formatColumnsLine(
          l,
          columns,
          transform: printableAscii,
        )) {
          line(part.codeUnits);
        }
        resetStyle();
      case RuleLine():
        line((l.char * columns).codeUnits);
      case BlankLine():
        for (var i = 0; i < l.count; i++) {
          out.add(0x0A);
        }
      case LogoLine():
        // Logo bytes are rasterized beforehand by PrintService; skip if raw.
        break;
      case RasterLine():
        final widthBytes = (l.widthPx + 7) ~/ 8;
        if (widthBytes <= 0 || l.heightPx <= 0 || l.monoBytes.isEmpty) break;
        final expected = widthBytes * l.heightPx;
        final data = l.monoBytes.length >= expected
            ? l.monoBytes.sublist(0, expected)
            : Uint8List(expected)
          ..setRange(0, l.monoBytes.length < expected ? l.monoBytes.length : expected, l.monoBytes);
        style(align: l.align, bold: false, size: 1, invert: false);
        out
          // GS v 0 m xL xH yL yH d1..dk (m = 0 normal density)
          ..addAll([
            _gs,
            0x76,
            0x30,
            0x00,
            widthBytes & 0xFF,
            (widthBytes >> 8) & 0xFF,
            l.heightPx & 0xFF,
            (l.heightPx >> 8) & 0xFF,
            ...data,
          ])
          ..add(0x0A);
        resetStyle();
      case QrLine():
        style(
          align: l.align,
          bold: false,
          size: 1,
          invert: false,
        );
        final data = _ascii(l.data);
        final len = data.length + 3;
        out
          // model 2
          ..addAll([_gs, 0x28, 0x6B, 0x04, 0x00, 0x31, 0x41, 0x32, 0x00])
          // module size 6
          ..addAll([_gs, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x43, 0x06])
          // error correction level M
          ..addAll([_gs, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x45, 0x31])
          // store the data
          ..addAll([
            _gs,
            0x28,
            0x6B,
            len & 0xFF,
            (len >> 8) & 0xFF,
            0x31,
            0x50,
            0x30,
            ...data,
          ])
          // print it
          ..addAll([_gs, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x51, 0x30])
          ..add(0x0A);
        resetStyle();
    }
  }

  if (openDrawer) out.addAll([_esc, 0x70, 0x00, 0x19, 0xFA]);
  if (beep) out.addAll([_esc, 0x42, 0x02, 0x02]);
  if (cut) {
    out
      ..addAll([0x0A, 0x0A, 0x0A]) // feed past the cutter
      ..addAll([_gs, 0x56, 0x01]); // partial cut
  }
  return Uint8List.fromList(out);
}
