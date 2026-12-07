/// Draws a [ReceiptDoc] as a PDF — used for printers installed on a computer
/// (USB with a driver) and the system print dialog.
library;

import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'receipt_doc.dart';
import 'receipt_render.dart';

PdfPageFormat _pageFor(String paper) {
  const mm = PdfPageFormat.mm;
  return switch (paper) {
    '58' => const PdfPageFormat(58 * mm, double.infinity, marginAll: 3 * mm),
    '80' => const PdfPageFormat(80 * mm, double.infinity, marginAll: 3 * mm),
    'A5' => PdfPageFormat.a5.copyWith(
      marginLeft: 12 * mm,
      marginRight: 12 * mm,
      marginTop: 12 * mm,
      marginBottom: 12 * mm,
    ),
    _ => PdfPageFormat.a4.copyWith(
      marginLeft: 20 * mm,
      marginRight: 20 * mm,
      marginTop: 15 * mm,
      marginBottom: 15 * mm,
    ),
  };
}

Future<Uint8List> renderReceiptPdf(ReceiptDoc doc, {String paper = '80'}) async {
  final isRoll = paper == '58' || paper == '80';
  final columns = paperColumns(paper == '58' ? 58 : 80);
  final page = _pageFor(paper);

  // Courier is 0.6 em wide: pick the size that fits `columns` characters.
  final contentWidth = isRoll
      ? page.width - page.marginLeft - page.marginRight
      : 80 * PdfPageFormat.mm;
  final fontSize = contentWidth / (columns * 0.6);

  final regular = pw.Font.courier();
  final bold = pw.Font.courierBold();
  final rows = layoutReceipt(doc, columns, asciiOnly: true);

  pw.Widget rowWidget(RenderedRow r) {
    if (r.qr != null) {
      return pw.Center(
        child: pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 4),
          child: pw.BarcodeWidget(
            barcode: pw.Barcode.qrCode(),
            data: r.qr!,
            width: 90,
            height: 90,
          ),
        ),
      );
    }
    final text = pw.Text(
      r.text,
      textAlign: switch (r.align) {
        ReceiptAlign.left => pw.TextAlign.left,
        ReceiptAlign.center => pw.TextAlign.center,
        ReceiptAlign.right => pw.TextAlign.right,
      },
      style: pw.TextStyle(
        font: r.bold ? bold : regular,
        fontSize: fontSize * (r.size >= 2 ? 2 : 1),
        color: r.invert ? PdfColors.white : PdfColors.black,
      ),
    );
    final box = pw.SizedBox(
      width: contentWidth,
      child: r.invert
          ? pw.Container(color: PdfColors.black, child: text)
          : text,
    );
    return isRoll ? box : pw.Align(alignment: pw.Alignment.topCenter, child: box);
  }

  final pdf = pw.Document();
  pdf.addPage(
    pw.Page(
      pageFormat: page,
      build: (_) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [for (final r in rows) rowWidget(r)],
      ),
    ),
  );
  return pdf.save();
}
