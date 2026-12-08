/// A paper-independent description of a receipt. Layout code builds a
/// [ReceiptDoc]; the ESC/POS encoder (thermal printers), the PDF renderer
/// (installed printers / system dialog) and the on-screen preview all turn the
/// same document into their own output, so they can never disagree.
library;

import 'dart:typed_data';

enum ReceiptAlign { left, center, right }

sealed class ReceiptLine {
  const ReceiptLine();
}

/// Restaurant logo shown at the top of a bill.
final class LogoLine extends ReceiptLine {
  const LogoLine({this.logoUrl, this.bytes, this.heightPx = 56});

  final String? logoUrl;
  final Uint8List? bytes;
  final double heightPx;
}

/// Pre-rendered monochrome (1-bit ESC/POS `GS v 0`) + optional PNG raster row
/// used for logos and Tamil / non-Latin text on thermal printers.
final class RasterLine extends ReceiptLine {
  const RasterLine({
    required this.widthPx,
    required this.heightPx,
    required this.monoBytes,
    this.pngBytes,
    this.align = ReceiptAlign.center,
    this.label,
  });

  final int widthPx;
  final int heightPx;

  /// Packed 1-bit MSB-first rows, `ceil(widthPx / 8) * heightPx` bytes.
  final Uint8List monoBytes;

  /// Optional PNG bytes used by PDF/preview renderers.
  final Uint8List? pngBytes;
  final ReceiptAlign align;

  /// Plain-text description for diagnostics / tests.
  final String? label;
}

/// A line (or several, when long) of text.
final class TextLine extends ReceiptLine {
  const TextLine(
    this.text, {
    this.align = ReceiptAlign.left,
    this.bold = false,
    this.size = 1,
    this.invert = false,
  });

  final String text;
  final ReceiptAlign align;
  final bool bold;

  /// 1 = normal, 2 = double width and height (half as many characters fit).
  final int size;

  /// White text on black.
  final bool invert;
}

/// Text on the left and text against the right edge ("Total        10.00").
final class PairLine extends ReceiptLine {
  const PairLine(this.left, this.right, {this.bold = false, this.size = 1});

  final String left;
  final String right;
  final bool bold;
  final int size;
}

/// A dashed rule across the paper.
final class RuleLine extends ReceiptLine {
  const RuleLine([this.char = '-']);
  final String char;
}

final class QrLine extends ReceiptLine {
  const QrLine(this.data);
  final String data;
}

final class BlankLine extends ReceiptLine {
  const BlankLine([this.count = 1]);
  final int count;
}

class ReceiptDoc {
  const ReceiptDoc(this.lines);
  final List<ReceiptLine> lines;
}

/// Characters per line: 58 mm paper fits 32, 80 mm fits 48.
int paperColumns(int paperMm) => paperMm <= 58 ? 32 : 48;

/// Word-wraps [text] to [width] columns; a word longer than a line is broken.
List<String> wrapText(String text, int width) {
  if (width < 1) return [text];
  if (text.isEmpty) return [''];
  final lines = <String>[];
  var current = '';
  for (final word in text.split(' ')) {
    var w = word;
    while (w.length > width) {
      if (current.isNotEmpty) {
        lines.add(current);
        current = '';
      }
      lines.add(w.substring(0, width));
      w = w.substring(width);
    }
    if (current.isEmpty) {
      current = w;
    } else if (current.length + 1 + w.length <= width) {
      current = '$current $w';
    } else {
      lines.add(current);
      current = w;
    }
  }
  if (current.isNotEmpty || lines.isEmpty) lines.add(current);
  return lines;
}

/// [left] and [right] on one line of [width] columns, right part against the
/// edge. A [left] that is too long is shortened rather than overflowing.
String padPair(String left, String right, int width) {
  final room = width - right.length - 1;
  var l = left;
  if (room < 1) return '$left $right';
  if (l.length > room) l = l.substring(0, room);
  return l + ' ' * (width - l.length - right.length) + right;
}
