import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../theme/app_colors.dart';
import '../utils/api_helper.dart';
import '../../features/admin/presentation/widgets/admin_ui.dart';
import '../../features/printing/receipt_rasterizer.dart';
import 'package:cafe/core/widgets/money_text.dart';

/// "Congratulations" flash + printable slip, shown after something is saved.
///
/// The slip reads: optional [headerDetails] at the top, the [table] (first row
/// is its header; the first column is the item name), [summary], the bold
/// [total] row, then [details].
Future<void> showSavedDialog(
  BuildContext context, {
  required String message,
  required String slipTitle,
  required (String, String) total,
  List<(String, String)> headerDetails = const [],
  List<List<String>> table = const [],
  List<(String, String)> summary = const [],
  List<(String, String)> details = const [],
}) {
  return showGeneralDialog(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black45,
    transitionDuration: const Duration(milliseconds: 320),
    pageBuilder: (_, _, _) => _SavedDialog(
      message: message,
      slipTitle: slipTitle,
      total: total,
      headerDetails: headerDetails,
      table: table,
      summary: summary,
      details: details,
    ),
    transitionBuilder: (_, anim, _, child) {
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween(begin: 0.92, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// Customer thank-you printed at the foot of bills.
const _thanks = 'நன்றி! மீண்டும் வருக';

/// The pdf package cannot shape Tamil script, so Flutter draws the line and
/// the PDF embeds it as an image.
Future<Uint8List> _thanksImage() async {
  final style = GoogleFonts.notoSansTamil(
    fontSize: 36,
    fontWeight: FontWeight.w700,
    color: Colors.black,
  );
  await tryLoadPendingGoogleFonts();
  final painter = TextPainter(
    text: TextSpan(text: _thanks, style: style),
    textDirection: ui.TextDirection.ltr,
  )..layout();
  final recorder = ui.PictureRecorder();
  painter.paint(Canvas(recorder), Offset.zero);
  final image = await recorder.endRecording().toImage(
    painter.width.ceil(),
    painter.height.ceil(),
  );
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  painter.dispose();
  return data!.buffer.asUint8List();
}

class _SavedDialog extends StatefulWidget {
  const _SavedDialog({
    required this.message,
    required this.slipTitle,
    required this.total,
    required this.headerDetails,
    required this.table,
    required this.summary,
    required this.details,
  });

  final String message;
  final String slipTitle;
  final (String, String) total;
  final List<(String, String)> headerDetails;
  final List<List<String>> table;
  final List<(String, String)> summary;
  final List<(String, String)> details;

  @override
  State<_SavedDialog> createState() => _SavedDialogState();
}

class _SavedDialogState extends State<_SavedDialog>
    with SingleTickerProviderStateMixin {
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );
  late final Animation<double> _tick = CurvedAnimation(
    parent: _intro,
    curve: const Interval(0.05, 0.4, curve: Curves.easeOutBack),
  );
  late final Animation<double> _feed = CurvedAnimation(
    parent: _intro,
    curve: const Interval(0.15, 0.75, curve: Curves.easeInOutCubic),
  );
  final String _savedAt = DateFormat(
    'dd MMM yyyy, hh:mm a',
  ).format(DateTime.now());
  bool _started = false;
  bool _printing = false;

  bool get _isBill => widget.slipTitle == 'Bill';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _intro.value = 1;
    } else {
      _intro.forward();
    }
  }

  @override
  void dispose() {
    _intro.dispose();
    super.dispose();
  }

  Future<void> _print() async {
    setState(() => _printing = true);
    try {
      await Printing.layoutPdf(
        name: widget.slipTitle,
        format: PdfPageFormat.roll80,
        onLayout: _buildPdf,
      );
    } catch (e) {
      if (mounted) {
        AppFeedback.toast(context, 'Print failed: $e', isError: true);
      }
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  Future<Uint8List> _buildPdf(PdfPageFormat _) async {
    // NotoSans carries the ₹ glyph; the built-in PDF font does not.
    final theme = await PdfTextHelper.tryLoadUnicodeTheme();
    String safe(String v) =>
        theme == null ? v.replaceAll('₹', 'Rs ').replaceAll('×', 'x') : v;
    pw.Widget row(String a, String b, {pw.TextStyle? style}) => pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Expanded(child: pw.Text(safe(a), style: style)),
        pw.SizedBox(width: 8),
        pw.Text(safe(b), style: style),
      ],
    );
    pw.TextStyle? head(int row) =>
        row == 0 ? pw.TextStyle(fontWeight: pw.FontWeight.bold) : null;
    final thanks = _isBill ? pw.MemoryImage(await _thanksImage()) : null;
    final doc = pw.Document();
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.roll80,
        theme: theme,
        build: (_) => pw.Column(
          mainAxisSize: pw.MainAxisSize.min,
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Text(
              'RASABHOJAN',
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            ),
            pw.Text(widget.slipTitle, textAlign: pw.TextAlign.center),
            pw.Divider(borderStyle: pw.BorderStyle.dashed),
            if (widget.headerDetails.isNotEmpty) ...[
              for (final (label, value) in widget.headerDetails)
                row(label, value),
              pw.Divider(borderStyle: pw.BorderStyle.dashed),
            ],
            for (final (i, cells) in widget.table.indexed) ...[
              pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Expanded(
                    child: pw.Text(safe(cells.first), style: head(i)),
                  ),
                  for (var c = 1; c < cells.length; c++)
                    pw.SizedBox(
                      width: c == 1 ? 24 : 46,
                      child: pw.Text(
                        safe(cells[c]),
                        textAlign: pw.TextAlign.right,
                        style: head(i),
                      ),
                    ),
                ],
              ),
              if (i == 0) pw.Divider(borderStyle: pw.BorderStyle.dashed),
            ],
            if (widget.table.isNotEmpty)
              pw.Divider(borderStyle: pw.BorderStyle.dashed),
            for (final (label, value) in widget.summary) row(label, value),
            row(
              widget.total.$1,
              widget.total.$2,
              style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
            ),
            pw.Divider(borderStyle: pw.BorderStyle.dashed),
            for (final (label, value) in widget.details) row(label, value),
            pw.Divider(borderStyle: pw.BorderStyle.dashed),
            pw.Text(_savedAt, textAlign: pw.TextAlign.center),
            if (thanks != null) ...[
              pw.SizedBox(height: 8),
              pw.Center(child: pw.Image(thanks, height: 16)),
            ],
          ],
        ),
      ),
    );
    return doc.save();
  }

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return Stack(
      children: [
        Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Material(
              color: t.surface,
              borderRadius: BorderRadius.circular(26),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 380),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: _content(t),
                ),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(painter: _ConfettiPainter(_intro)),
            ),
          ),
        ),
      ],
    );
  }

  Widget _content(AdminTokens t) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: ScaleTransition(
            scale: _tick,
            child: const CircleAvatar(
              radius: 34,
              backgroundColor: Color(0xFF2E7D32),
              child: Icon(Icons.check_rounded, color: Colors.white, size: 40),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Congratulations!',
          textAlign: TextAlign.center,
          style: adminHeadingStyle(t, size: 22),
        ),
        const SizedBox(height: 4),
        Text(
          widget.message,
          textAlign: TextAlign.center,
          style: GoogleFonts.inter(fontSize: 13.5, color: t.muted),
        ),
        const SizedBox(height: 18),
        // Printer slot the slip slides out of.
        Container(height: 6, color: const Color(0xFF3B332D)),
        ClipRect(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: SlideTransition(
              position: Tween(
                begin: const Offset(0, -1),
                end: Offset.zero,
              ).animate(_feed),
              child: RepaintBoundary(child: _slip()),
            ),
          ),
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            AdminButton(label: 'Done', onPressed: () => Navigator.pop(context)),
            const SizedBox(width: 10),
            Expanded(
              child: AdminButton(
                label: 'Print',
                primary: true,
                loading: _printing,
                onPressed: _print,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _tableRow(List<String> cells, TextStyle style) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Text(cells.first, style: style)),
        for (var c = 1; c < cells.length; c++)
          SizedBox(
            width: c == 1 ? 32 : 64,
            child: MoneyText(cells[c], textAlign: TextAlign.right, style: style),
          ),
      ],
    );
  }

  Widget _slip() {
    // Paper stays white with dark ink in both themes.
    final ink = GoogleFonts.jetBrainsMono(
      fontSize: 12.5,
      height: 1.7,
      color: const Color(0xFF1D1B19),
    );
    final bold = ink.copyWith(fontSize: 15, fontWeight: FontWeight.w700);
    const rule = Padding(
      padding: EdgeInsets.symmetric(vertical: 6),
      child: Divider(height: 1, color: Color(0xFFBDB6AE)),
    );
    Widget row(String a, String b, TextStyle style) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Text(a, style: style)),
        const SizedBox(width: 12),
        MoneyText(b, style: style),
      ],
    );
    return ColoredBox(
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('RASABHOJAN', textAlign: TextAlign.center, style: bold),
            Text(widget.slipTitle, textAlign: TextAlign.center, style: ink),
            rule,
            if (widget.headerDetails.isNotEmpty) ...[
              for (final (label, value) in widget.headerDetails)
                row(label, value, ink),
              rule,
            ],
            for (final (i, cells) in widget.table.indexed) ...[
              _tableRow(
                cells,
                i == 0 ? ink.copyWith(fontWeight: FontWeight.w700) : ink,
              ),
              if (i == 0) rule,
            ],
            if (widget.table.isNotEmpty) rule,
            for (final (label, value) in widget.summary) row(label, value, ink),
            row(widget.total.$1, widget.total.$2, bold),
            rule,
            for (final (label, value) in widget.details) row(label, value, ink),
            rule,
            Text(_savedAt, textAlign: TextAlign.center, style: ink),
            if (_isBill) ...[
              const SizedBox(height: 8),
              Text(
                _thanks,
                textAlign: TextAlign.center,
                style: GoogleFonts.notoSansTamil(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF1D1B19),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.progress) : super(repaint: progress);

  final Animation<double> progress;

  static const _colors = [
    AppColors.primaryOrange,
    Color(0xFFE65100),
    Color(0xFFFFC107),
    Color(0xFF2E7D32),
    Color(0xFFD81B60),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final p = progress.value;
    if (p == 0 || p == 1) return;
    final random = math.Random(7); // same pieces on every frame
    final fade = (1 - (p - 0.7) / 0.3).clamp(0.0, 1.0);
    final paint = Paint();
    for (var i = 0; i < 90; i++) {
      final vx = (random.nextDouble() - 0.5) * size.shortestSide * 1.1;
      final vy = -(0.15 + random.nextDouble() * 0.55) * size.height;
      final spin = random.nextDouble() * 12;
      paint.color = _colors[i % _colors.length].withValues(alpha: fade);
      canvas.save();
      canvas.translate(
        size.width / 2 + vx * Curves.easeOutCubic.transform(p),
        size.height * 0.35 + vy * p + size.height * 0.85 * p * p,
      );
      canvas.rotate(spin * p);
      canvas.drawRect(const Rect.fromLTWH(-4, -2.5, 8, 5), paint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter oldDelegate) => false;
}
