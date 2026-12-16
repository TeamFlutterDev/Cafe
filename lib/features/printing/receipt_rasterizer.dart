/// Rasterizes logos and Tamil / non-Latin text for ESC/POS thermal printers
/// (`GS v 0`) and complex-script PNG embeds for PDFs.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../core/local/app_bootstrap.dart';
import '../../core/local/local_media_store.dart';
import '../../core/widgets/app_image.dart';
import 'escpos_encoder.dart';
import 'print_models.dart';
import 'receipt_doc.dart';

const String kDefaultLogoAsset = 'assets/rasabhojan.png';
const Duration _kFontLoadTimeout = Duration(seconds: 2);

/// Waits briefly for pending Google Fonts (e.g. Noto Sans Tamil), falling
/// back cleanly if offline on a LAN so printing never stalls.
Future<void> tryLoadPendingGoogleFonts() async {
  try {
    await GoogleFonts.pendingFonts().timeout(_kFontLoadTimeout);
  } catch (_) {
    // Offline fallback uses system/bundled script fonts cleanly.
  }
}

/// Characters swapped natively by [encodeEscPos] without needing bitmap mode.
const Set<int> _escposReplacedRunes = {
  0x20B9, // ₹
  0x00D7, // ×
  0x2013, // –
  0x2014, // —
  0x2212, // −
  0x00B7, // ·
  0x2022, // •
  0x2716, // ✖
  0x2713, // ✓
  0x2019, // ’
  0x2018, // ‘
  0x201C, // “
  0x201D, // ”
  0x2026, // …
};

/// Dot width per standard ESC/POS roll width at 203 DPI (divisible by 8).
int escPosDotWidth(int paperMm) => paperMm <= 58 ? 384 : 576;

/// True when [text] contains non-ASCII script (e.g. Tamil or Hindi) that a
/// thermal printer's ASCII codepage or the `pdf` package's basic shaper cannot
/// render directly.
bool containsNonLatinScript(String text) {
  for (final rune in text.runes) {
    if (rune < 0x20) continue;
    if (rune < 0x7F) continue;
    if (_escposReplacedRunes.contains(rune)) continue;
    return true;
  }
  return false;
}

TextStyle _scriptStyle({
  required double fontSize,
  required bool bold,
  required Color color,
}) {
  return GoogleFonts.notoSansTamil(
    fontSize: fontSize,
    fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
    color: color,
    height: 1.25,
    fontStyle: FontStyle.normal,
  );
}

/// Renders a shaped PNG of [text] using Flutter's text engine so complex scripts
/// (Tamil, Devanagari, Malayalam, etc.) preserve ligatures and vowel signs in
/// PDFs and receipts.
Future<Uint8List> rasterizeTextPng(
  String text, {
  double fontSize = 24,
  bool bold = false,
  Color color = Colors.black,
  double? maxWidth,
}) async {
  await tryLoadPendingGoogleFonts();
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: _scriptStyle(fontSize: fontSize, bold: bold, color: color),
    ),
    textDirection: ui.TextDirection.ltr,
  )..layout(maxWidth: maxWidth ?? double.infinity);

  final w = painter.width.ceil().clamp(1, 2048);
  final h = painter.height.ceil().clamp(1, 2048);
  final recorder = ui.PictureRecorder();
  painter.paint(Canvas(recorder), Offset.zero);
  final image = await recorder.endRecording().toImage(w, h);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  painter.dispose();
  return data!.buffer.asUint8List();
}

/// Loads raw logo bytes from [logoUrl] (`local-media://`, asset, file, or HTTP),
/// falling back to the bundled RasaBhojan mark when [logoUrl] is empty.
Future<Uint8List?> loadLogoBytes(String? logoUrl) async {
  final raw = logoUrl?.trim();
  if (raw == null || raw.isEmpty) {
    try {
      final bd = await rootBundle.load(kDefaultLogoAsset);
      return bd.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }
  if (isAssetImagePath(raw)) {
    try {
      final bd = await rootBundle.load(normalizeAssetImagePath(raw));
      return bd.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }
  if (LocalMediaStore.isLocalMediaUrl(raw)) {
    return LocalMediaStore.loadBytes(
      raw,
      localDb: activeLocalDb,
      offlineDb: activeOfflineDb,
    );
  }
  if (raw.startsWith('http://') || raw.startsWith('https://')) {
    if (kIsWeb) return null;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    try {
      final req = await client.getUrl(Uri.parse(raw)).timeout(const Duration(seconds: 3));
      final res = await req.close().timeout(const Duration(seconds: 3));
      if (res.statusCode != 200) return null;
      final builder = BytesBuilder(copy: false);
      await (() async {
        await for (final chunk in res) {
          builder.add(chunk);
        }
      })().timeout(const Duration(seconds: 3));
      return builder.takeBytes();
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }
  if (!kIsWeb) {
    try {
      final f = File(raw);
      if (await f.exists()) return await f.readAsBytes();
    } catch (_) {}
  }
  return null;
}

/// Rasterizes decoded image bytes into a white-backed monochrome [RasterLine]
/// scaled to fit neatly centered on [paperMm].
Future<RasterLine?> rasterizeLogoBytes(
  Uint8List imageBytes, {
  int paperMm = 80,
  double maxHeightPx = 96,
}) async {
  try {
    final codec = await ui.instantiateImageCodec(imageBytes);
    final frame = await codec.getNextFrame();
    final src = frame.image;
    try {
      final dotWidth = escPosDotWidth(paperMm);
      final maxW = (dotWidth * 0.65).floorToDouble();
      final scale = (maxW / src.width).clamp(0.0, maxHeightPx / src.height);
      final drawW = (src.width * scale).round().clamp(8, dotWidth);
      final drawH = (src.height * scale).round().clamp(8, 256);
      final paddedW = ((drawW + 7) ~/ 8) * 8;

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawRect(
        Rect.fromLTWH(0, 0, paddedW.toDouble(), drawH.toDouble()),
        Paint()..color = Colors.white,
      );
      canvas.drawImageRect(
        src,
        Rect.fromLTWH(0, 0, src.width.toDouble(), src.height.toDouble()),
        Rect.fromLTWH(
          (paddedW - drawW) / 2,
          0,
          drawW.toDouble(),
          drawH.toDouble(),
        ),
        Paint()..filterQuality = FilterQuality.medium,
      );
      final img = await recorder.endRecording().toImage(paddedW, drawH);
      final rgba = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      if (rgba == null) return null;
      return RasterLine(
        widthPx: paddedW,
        heightPx: drawH,
        monoBytes: rgbaToEscPosMono(rgba.buffer.asUint8List(), paddedW, drawH),
        pngBytes: png?.buffer.asUint8List(),
        align: ReceiptAlign.center,
        label: '[Logo]',
      );
    } finally {
      src.dispose();
      codec.dispose();
    }
  } catch (_) {
    return null;
  }
}

/// Rasterizes a [TextLine] containing Tamil / non-Latin text for 203-DPI
/// thermal printing.
Future<RasterLine> rasterizeTextLine(TextLine line, {int paperMm = 80}) async {
  final dotWidth = escPosDotWidth(paperMm);
  final fontSize = line.size >= 2 ? 34.0 : 24.0;
  await tryLoadPendingGoogleFonts();
  final painter = TextPainter(
    text: TextSpan(
      text: line.text,
      style: _scriptStyle(
        fontSize: fontSize,
        bold: line.bold,
        color: line.invert ? Colors.white : Colors.black,
      ),
    ),
    textAlign: switch (line.align) {
      ReceiptAlign.left => TextAlign.left,
      ReceiptAlign.center => TextAlign.center,
      ReceiptAlign.right => TextAlign.right,
    },
    textDirection: ui.TextDirection.ltr,
  )..layout(minWidth: dotWidth.toDouble(), maxWidth: dotWidth.toDouble());

  final h = (painter.height.ceil() + 6).clamp(16, 1024);
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, dotWidth.toDouble(), h.toDouble()),
    Paint()..color = line.invert ? Colors.black : Colors.white,
  );
  painter.paint(canvas, const Offset(0, 2));
  final img = await recorder.endRecording().toImage(dotWidth, h);
  final rgba = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
  final png = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  painter.dispose();
  return RasterLine(
    widthPx: dotWidth,
    heightPx: h,
    monoBytes: rgbaToEscPosMono(rgba!.buffer.asUint8List(), dotWidth, h),
    pngBytes: png?.buffer.asUint8List(),
    align: line.align,
    label: line.text,
  );
}

/// Rasterizes a [PairLine] ("Masala Dosa ... 180.00") containing Tamil /
/// non-Latin text at full [escPosDotWidth].
Future<RasterLine> rasterizePairLine(PairLine line, {int paperMm = 80}) async {
  final dotWidth = escPosDotWidth(paperMm);
  final fontSize = line.size >= 2 ? 32.0 : 24.0;
  await tryLoadPendingGoogleFonts();

  final rightPainter = TextPainter(
    text: TextSpan(
      text: line.right,
      style: _scriptStyle(
        fontSize: fontSize,
        bold: line.bold,
        color: Colors.black,
      ),
    ),
    textDirection: ui.TextDirection.ltr,
  )..layout(maxWidth: dotWidth * 0.45);

  final leftMax = (dotWidth - rightPainter.width - 12).clamp(80.0, dotWidth.toDouble());
  final leftPainter = TextPainter(
    text: TextSpan(
      text: line.left,
      style: _scriptStyle(
        fontSize: fontSize,
        bold: line.bold,
        color: Colors.black,
      ),
    ),
    textDirection: ui.TextDirection.ltr,
  )..layout(maxWidth: leftMax);

  final h = ((leftPainter.height > rightPainter.height
              ? leftPainter.height
              : rightPainter.height)
          .ceil() +
      6)
      .clamp(16, 1024);

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, dotWidth.toDouble(), h.toDouble()),
    Paint()..color = Colors.white,
  );
  leftPainter.paint(canvas, const Offset(0, 2));
  rightPainter.paint(
    canvas,
    Offset(dotWidth - rightPainter.width, 2),
  );
  final img = await recorder.endRecording().toImage(dotWidth, h);
  final rgba = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
  final png = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  leftPainter.dispose();
  rightPainter.dispose();

  return RasterLine(
    widthPx: dotWidth,
    heightPx: h,
    monoBytes: rgbaToEscPosMono(rgba!.buffer.asUint8List(), dotWidth, h),
    pngBytes: png?.buffer.asUint8List(),
    align: ReceiptAlign.left,
    label: '${line.left} ${line.right}',
  );
}

/// Prepares [doc] for printing on [printer] by resolving any [LogoLine] and
/// rasterizing any non-Latin/Tamil text lines when enabled.
Future<ReceiptDoc> prepareReceiptDoc(
  PrinterConfig printer,
  ReceiptDoc doc,
) async {
  final out = <ReceiptLine>[];
  final paperMm = printer.paperMm;
  final rasterizeLocal =
      printer.connection.isRaw && printer.printLocalLanguage;

  for (final line in doc.lines) {
    switch (line) {
      case LogoLine():
        final rawBytes = line.bytes ?? await loadLogoBytes(line.logoUrl);
        if (rawBytes != null) {
          final raster = await rasterizeLogoBytes(
            rawBytes,
            paperMm: paperMm,
            maxHeightPx: line.heightPx * 1.6,
          );
          if (raster != null) {
            out.add(
              RasterLine(
                widthPx: raster.widthPx,
                heightPx: raster.heightPx,
                monoBytes: raster.monoBytes,
                pngBytes: raster.pngBytes,
                align: line.align,
                label: raster.label,
              ),
            );
          } else {
            out.add(
              LogoLine(
                logoUrl: line.logoUrl,
                bytes: rawBytes,
                heightPx: line.heightPx,
                align: line.align,
              ),
            );
          }
        }
      case TextLine():
        if (rasterizeLocal && containsNonLatinScript(line.text)) {
          out.add(await rasterizeTextLine(line, paperMm: paperMm));
        } else {
          out.add(line);
        }
      case PairLine():
        if (rasterizeLocal &&
            (containsNonLatinScript(line.left) ||
                containsNonLatinScript(line.right))) {
          out.add(await rasterizePairLine(line, paperMm: paperMm));
        } else {
          out.add(line);
        }
      case ColumnsLine():
        if (rasterizeLocal &&
            line.cols.any((c) => containsNonLatinScript(c.text))) {
          final cols = paperColumns(paperMm);
          for (final part in formatColumnsLine(line, cols)) {
            out.add(
              await rasterizeTextLine(
                TextLine(
                  part,
                  bold: line.bold,
                  size: line.size,
                  invert: line.invert,
                ),
                paperMm: paperMm,
              ),
            );
          }
        } else {
          out.add(line);
        }
      default:
        out.add(line);
    }
  }
  return ReceiptDoc(out);
}

/// Shared PDF theme + Tamil/logo helper for Report and Receipt PDFs.
class PdfTextHelper {
  PdfTextHelper({this.theme});
  final pw.ThemeData? theme;

  static Future<pw.ThemeData?> tryLoadUnicodeTheme() async {
    try {
      final fonts = await Future.wait([
        PdfGoogleFonts.notoSansRegular(),
        PdfGoogleFonts.notoSansBold(),
      ]).timeout(_kFontLoadTimeout);
      return pw.ThemeData.withFont(base: fonts[0], bold: fonts[1]);
    } catch (_) {
      return null;
    }
  }

  /// Replaces characters missing in Helvetica only when [theme] failed to load.
  String clean(String text) {
    var out = text.replaceAll(RegExp('[–—]'), '-');
    if (theme == null) {
      out = out.replaceAll('₹', 'Rs ').replaceAll('×', 'x').replaceAll('·', '-');
    }
    return out;
  }

  /// Renders [text] as a native `pw.Text`, or as an embedded high-DPI PNG image
  /// when it contains Tamil / non-Latin script so complex ligatures shape cleanly.
  static Future<pw.Widget> textWidget(
    String text, {
    pw.TextStyle? style,
    pw.TextAlign? textAlign,
    bool bold = false,
    double fontSize = 10,
    PdfColor color = PdfColors.black,
    String? Function(String)? cleanFallback,
  }) async {
    if (!containsNonLatinScript(text)) {
      final rendered = cleanFallback != null ? cleanFallback(text) ?? text : text;
      return pw.Text(rendered, style: style, textAlign: textAlign);
    }
    final png = await rasterizeTextPng(
      text,
      fontSize: fontSize * 2.4,
      bold: bold,
      color: Color(color.toInt()),
    );
    return pw.Image(
      pw.MemoryImage(png),
      height: fontSize * 1.35,
      fit: pw.BoxFit.contain,
    );
  }

  /// Pre-renders every unique string containing Tamil / non-Latin script into a
  /// reusable [pw.MemoryImage] cache keyed by `'$bold|$colorInt|$text'`, so
  /// synchronous `pw.Document.addPage` builders stay completely sync.
  static Future<Map<String, pw.MemoryImage>> cacheNonLatin(
    Iterable<(String text, bool bold, int colorInt)> entries, {
    double fontSize = 22,
  }) async {
    final cache = <String, pw.MemoryImage>{};
    for (final (text, bold, colorInt) in entries) {
      if (text.isEmpty || !containsNonLatinScript(text)) continue;
      final key = '$bold|$colorInt|$text';
      if (cache.containsKey(key)) continue;
      try {
        final png = await rasterizeTextPng(
          text,
          fontSize: fontSize,
          bold: bold,
          color: Color(colorInt),
        );
        cache[key] = pw.MemoryImage(png);
      } catch (_) {
        // Ignore raster errors in headless pure-Dart environments cleanly.
      }
    }
    return cache;
  }

  static pw.Widget cachedWidget(
    String text,
    Map<String, pw.MemoryImage> cache, {
    pw.TextStyle? style,
    pw.TextAlign? textAlign,
    double? imageHeight,
    String? fallbackClean,
  }) {
    final bold = style?.fontWeight == pw.FontWeight.bold;
    final colorInt = style?.color?.toInt() ?? 0xFF000000;
    final img = cache['$bold|$colorInt|$text'];
    if (img != null) {
      final h = imageHeight ?? ((style?.fontSize ?? 10) * 1.35);
      final w = pw.Image(img, height: h, fit: pw.BoxFit.contain);
      return switch (textAlign) {
        pw.TextAlign.center => pw.Center(child: w),
        pw.TextAlign.right => pw.Align(alignment: pw.Alignment.centerRight, child: w),
        _ => w,
      };
    }
    return pw.Text(
      fallbackClean ?? text,
      style: style,
      textAlign: textAlign,
    );
  }
}
