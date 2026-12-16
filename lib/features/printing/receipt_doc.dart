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
  const LogoLine({
    this.logoUrl,
    this.bytes,
    this.heightPx = 56,
    this.align = ReceiptAlign.center,
  });

  final String? logoUrl;
  final Uint8List? bytes;
  final double heightPx;
  final ReceiptAlign align;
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
  const PairLine(
    this.left,
    this.right, {
    this.bold = false,
    this.size = 1,
    this.invert = false,
  });

  final String left;
  final String right;
  final bool bold;
  final int size;
  final bool invert;
}

/// A dashed rule across the paper.
final class RuleLine extends ReceiptLine {
  const RuleLine([this.char = '-']);
  final String char;
}

final class QrLine extends ReceiptLine {
  const QrLine(this.data, {this.align = ReceiptAlign.center});
  final String data;
  final ReceiptAlign align;
}

/// One cell in a [ColumnsLine] row.
class ReceiptCol {
  const ReceiptCol(
    this.text, {
    this.align = ReceiptAlign.left,
    this.width80,
    this.width58,
    this.flex = false,
  });

  final String text;
  final ReceiptAlign align;

  /// Fixed width in 1x character columns for 80 mm / 58 mm rolls when [flex] is false.
  final int? width80;
  final int? width58;

  /// Expands to fill remaining width and word-wraps long text across lines.
  final bool flex;
}

/// Multi-column table row (header or item values) aligned to paper columns.
final class ColumnsLine extends ReceiptLine {
  const ColumnsLine(
    this.cols, {
    this.bold = false,
    this.size = 1,
    this.invert = false,
    this.matchDoubleWidth = false,
  });

  final List<ReceiptCol> cols;
  final bool bold;
  final int size;
  final bool invert;

  /// When true on a `size == 1` header row, aligns column widths to match a
  /// `size == 2` data row below it.
  final bool matchDoubleWidth;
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

/// Pads/truncates [text] to exactly [width] columns according to [align].
String alignText(String text, int width, ReceiptAlign align) {
  if (width < 1) return '';
  final s = text.length > width ? text.substring(0, width) : text;
  final pad = width - s.length;
  return switch (align) {
    ReceiptAlign.left => s + ' ' * pad,
    ReceiptAlign.right => ' ' * pad + s,
    ReceiptAlign.center => ' ' * (pad ~/ 2) + s + ' ' * (pad - pad ~/ 2),
  };
}

/// Formats [line] into one or more fixed-width strings for [columns] (32 or 48).
List<String> formatColumnsLine(
  ColumnsLine line,
  int columns, {
  String Function(String)? transform,
}) {
  if (line.cols.isEmpty) return const [''];
  final t = transform ?? (String s) => s;
  final doubleHeader = line.size == 1 && line.matchDoubleWidth;
  final effCols = (line.size >= 2 || doubleHeader) ? columns ~/ 2 : columns;
  final gap = doubleHeader ? 2 : 1;

  // Compute widths in `effCols` units first (halving fixed widths when 2x).
  final unitWidths = <int>[];
  var fixedSum = 0;
  var flexIdx = -1;
  for (var i = 0; i < line.cols.length; i++) {
    final c = line.cols[i];
    if (c.flex && flexIdx == -1) {
      flexIdx = i;
      unitWidths.add(0);
    } else {
      final rawW = columns <= 32 ? (c.width58 ?? c.width80 ?? 4) : (c.width80 ?? 6);
      final w = (line.size >= 2 || doubleHeader) ? (rawW ~/ 2).clamp(2, effCols) : rawW;
      unitWidths.add(w);
      fixedSum += w;
    }
  }

  final gaps = line.cols.length - 1;
  if (flexIdx >= 0) {
    final rem = effCols - fixedSum - gaps;
    unitWidths[flexIdx] = rem < 4 ? 4 : rem;
  }

  final finalWidths = doubleHeader
      ? [for (final w in unitWidths) w * 2]
      : unitWidths;
  if (doubleHeader && flexIdx >= 0) {
    final used = finalWidths.fold<int>(0, (a, b) => a + b) + gaps * gap;
    finalWidths[flexIdx] = (finalWidths[flexIdx] + (columns - used)).clamp(4, columns);
  }

  final wrappedFlex = flexIdx >= 0
      ? wrapText(t(line.cols[flexIdx].text), finalWidths[flexIdx])
      : const <String>[];
  final rowCount = wrappedFlex.isEmpty ? 1 : wrappedFlex.length;
  final sep = ' ' * gap;

  final out = <String>[];
  for (var r = 0; r < rowCount; r++) {
    final parts = <String>[];
    for (var i = 0; i < line.cols.length; i++) {
      final c = line.cols[i];
      final cellText = i == flexIdx
          ? wrappedFlex[r]
          : (r == 0 ? t(c.text) : '');
      parts.add(alignText(cellText, finalWidths[i], c.align));
    }
    out.add(parts.join(sep));
  }
  return out;
}
