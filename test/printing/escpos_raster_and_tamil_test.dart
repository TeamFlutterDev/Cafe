import 'dart:typed_data';

import 'package:cafe/features/printing/escpos_encoder.dart';
import 'package:cafe/features/printing/print_models.dart';
import 'package:cafe/features/printing/print_prefs.dart';
import 'package:cafe/features/printing/receipt_doc.dart';
import 'package:cafe/features/printing/receipt_layouts.dart';
import 'package:cafe/features/printing/receipt_rasterizer.dart';
import 'package:cafe/features/printing/receipt_render.dart';
import 'package:cafe/features/printing/sample_receipts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('containsNonLatinScript', () {
    test('detects Tamil and Hindi while ignoring swapped symbols', () {
      expect(containsNonLatinScript('Masala Dosa ₹90 — 2×'), isFalse);
      expect(containsNonLatinScript('Filter Coffee · Hot'), isFalse);
      expect(containsNonLatinScript('மசாலா தோசை'), isTrue);
      expect(containsNonLatinScript('Masala Dosa · மசாலா தோசை'), isTrue);
      expect(containsNonLatinScript('मसाला डोसा'), isTrue);
    });
  });

  group('rgbaToEscPosMono and GS v 0 encoding', () {
    test('packs dark pixels MSB-first and ignores white/transparent pixels', () {
      // 8x2 RGBA image: row 0 = [black, white, white, white, white, white, white, black]
      // row 1 = all transparent (alpha 0) -> all white (0x00)
      final rgba = Uint8List(8 * 2 * 4);
      // Pixel (0,0): black, opaque
      rgba[0] = 0;
      rgba[1] = 0;
      rgba[2] = 0;
      rgba[3] = 255;
      // Pixels 1..6: white, opaque
      for (var x = 1; x <= 6; x++) {
        rgba[x * 4] = 255;
        rgba[x * 4 + 1] = 255;
        rgba[x * 4 + 2] = 255;
        rgba[x * 4 + 3] = 255;
      }
      // Pixel (7,0): dark grey, opaque
      rgba[7 * 4] = 40;
      rgba[7 * 4 + 1] = 40;
      rgba[7 * 4 + 2] = 40;
      rgba[7 * 4 + 3] = 255;

      final mono = rgbaToEscPosMono(rgba, 8, 2);
      expect(mono, Uint8List.fromList([0x81, 0x00]));
    });

    test('encodeEscPos writes GS v 0 raster command for RasterLine', () {
      final mono = Uint8List.fromList([0xFF, 0x00, 0xAA, 0x55]);
      final doc = ReceiptDoc([
        RasterLine(
          widthPx: 16,
          heightPx: 2,
          monoBytes: mono,
          align: ReceiptAlign.center,
        ),
      ]);
      final bytes = encodeEscPos(doc, paperMm: 80, cut: false);
      // Contains GS (0x1D), 'v' (0x76), '0' (0x30), m=0, xL=2, xH=0, yL=2, yH=0, mono...
      final expectedHeader = [0x1D, 0x76, 0x30, 0x00, 0x02, 0x00, 0x02, 0x00];
      var foundAt = -1;
      for (var i = 0; i <= bytes.length - expectedHeader.length; i++) {
        var match = true;
        for (var j = 0; j < expectedHeader.length; j++) {
          if (bytes[i + j] != expectedHeader[j]) {
            match = false;
            break;
          }
        }
        if (match) {
          foundAt = i;
          break;
        }
      }
      expect(foundAt, greaterThan(-1));
      expect(
        bytes.sublist(foundAt + expectedHeader.length, foundAt + expectedHeader.length + 4),
        mono,
      );
    });
  });

  group('LogoLine & PrintFlags', () {
    test('buildBillReceipt emits LogoLine only when showLogo is true', () {
      final b = sampleBill(
        company: const PrintCompany(logoUrl: 'assets/rasabhojan.png'),
      );
      final withLogo = buildBillReceipt(b, const PrintFlags(showLogo: true));
      final withoutLogo = buildBillReceipt(b, const PrintFlags(showLogo: false));

      expect(withLogo.lines.whereType<LogoLine>().length, 1);
      expect(withoutLogo.lines.whereType<LogoLine>(), isEmpty);

      final rows = layoutReceipt(withLogo, 48);
      expect(rows.any((r) => r.isLogo && r.logoUrl == 'assets/rasabhojan.png'), isTrue);
    });

    test('PrintPrefs stores showLogo and printLocalLanguage per device', () async {
      SharedPreferences.setMockInitialValues({});
      expect(await PrintPrefs.getShowLogo('c1'), isFalse);
      await PrintPrefs.setShowLogo('c1', true);
      expect(await PrintPrefs.getShowLogo('c1'), isTrue);

      expect(await PrintPrefs.getPrintLocalLanguage('p1'), isTrue);
      await PrintPrefs.setPrintLocalLanguage('p1', false);
      expect(await PrintPrefs.getPrintLocalLanguage('p1'), isFalse);
    });
  });
}
