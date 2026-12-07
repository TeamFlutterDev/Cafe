/// Lays a [ReceiptDoc] out as fixed-width rows. The PDF renderer and the
/// on-screen preview both draw these rows, so what you see on screen is what
/// the PDF fallback prints (the thermal encoder follows the same rules).
library;

import 'escpos_encoder.dart';
import 'receipt_doc.dart';

class RenderedRow {
  const RenderedRow.text(
    this.text, {
    this.align = ReceiptAlign.left,
    this.bold = false,
    this.size = 1,
    this.invert = false,
  }) : qr = null;

  const RenderedRow.qr(this.qr)
    : text = '',
      align = ReceiptAlign.center,
      bold = false,
      size = 1,
      invert = false;

  final String text;
  final ReceiptAlign align;
  final bool bold;
  final int size;
  final bool invert;

  /// QR payload when this row is a QR code.
  final String? qr;
}

/// [asciiOnly] swaps symbols the way a thermal printer would (₹ → Rs);
/// leave it false for the on-screen preview.
List<RenderedRow> layoutReceipt(
  ReceiptDoc doc,
  int columns, {
  bool asciiOnly = false,
}) {
  String t(String s) => asciiOnly ? printableAscii(s) : s;
  final rows = <RenderedRow>[];
  for (final l in doc.lines) {
    switch (l) {
      case TextLine():
        final width = l.size >= 2 ? columns ~/ 2 : columns;
        for (final part in wrapText(t(l.text), width)) {
          rows.add(
            RenderedRow.text(
              part,
              align: l.align,
              bold: l.bold,
              size: l.size,
              invert: l.invert,
            ),
          );
        }
      case PairLine():
        final width = l.size >= 2 ? columns ~/ 2 : columns;
        rows.add(
          RenderedRow.text(
            padPair(t(l.left), t(l.right), width),
            bold: l.bold,
            size: l.size,
          ),
        );
      case RuleLine():
        rows.add(RenderedRow.text(l.char * columns));
      case BlankLine():
        for (var i = 0; i < l.count; i++) {
          rows.add(const RenderedRow.text(' '));
        }
      case QrLine():
        rows.add(RenderedRow.qr(l.data));
    }
  }
  return rows;
}
