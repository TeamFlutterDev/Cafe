import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/widgets/app_image.dart';
import '../receipt_doc.dart';
import '../receipt_rasterizer.dart';
import '../receipt_render.dart';

/// Draws a [ReceiptDoc] like a strip of thermal paper, using the same row
/// layout as the PDF fallback.
class ReceiptPreview extends StatelessWidget {
  const ReceiptPreview({super.key, required this.doc, this.paperMm = 80});

  final ReceiptDoc doc;
  final int paperMm;

  static const double _fontSize = 11.5;
  static const double _charWidth = _fontSize * 0.6;

  @override
  Widget build(BuildContext context) {
    final columns = paperColumns(paperMm);
    final rows = layoutReceipt(doc, columns);
    return Container(
      width: columns * _charWidth + 28,
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(2),
        boxShadow: const [
          BoxShadow(
            color: Color(0x40000000),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [for (final r in rows) _row(r)],
      ),
    );
  }

  Widget _row(RenderedRow r) {
    final rowAlignment = switch (r.align) {
      ReceiptAlign.left => Alignment.centerLeft,
      ReceiptAlign.center => Alignment.center,
      ReceiptAlign.right => Alignment.centerRight,
    };
    if (r.isLogo) {
      final url = (r.logoUrl == null || r.logoUrl!.trim().isEmpty)
          ? kDefaultLogoAsset
          : r.logoUrl!;
      return Align(
        alignment: rowAlignment,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: r.imageBytes != null
                ? Image.memory(r.imageBytes!, height: 48, fit: BoxFit.contain)
                : AppImage(
                    url: url,
                    height: 48,
                    fit: BoxFit.contain,
                    fallback: const SizedBox.shrink(),
                  ),
          ),
        ),
      );
    }
    if (r.imageBytes != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Image.memory(r.imageBytes!, fit: BoxFit.contain),
      );
    }
    if (r.qr != null) {
      return Align(
        alignment: rowAlignment,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          width: 92,
          height: 92,
          decoration: BoxDecoration(
            border: Border.all(color: Colors.black, width: 5),
          ),
          alignment: Alignment.center,
          child: Text(
            'QR',
            style: GoogleFonts.jetBrainsMono(
              fontWeight: FontWeight.w800,
              fontSize: 18,
            ),
          ),
        ),
      );
    }
    final text = Text(
      r.text.isEmpty ? ' ' : r.text,
      softWrap: false,
      overflow: TextOverflow.clip,
      textAlign: switch (r.align) {
        ReceiptAlign.left => TextAlign.left,
        ReceiptAlign.center => TextAlign.center,
        ReceiptAlign.right => TextAlign.right,
      },
      style: GoogleFonts.jetBrainsMono(
        fontSize: _fontSize * (r.size >= 2 ? 2 : 1),
        fontWeight: r.bold ? FontWeight.w800 : FontWeight.w500,
        color: r.invert ? Colors.white : const Color(0xFF111111),
        height: 1.35,
      ),
    );
    return r.invert
        ? Container(color: Colors.black, child: text)
        : text;
  }
}
