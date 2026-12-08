import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../models/cash_register.dart';
import '../../reports/widgets/report_file.dart';
import '../../reports/xlsx_writer.dart';

String _pdfMoney(num v) {
  final sign = v < 0 ? '-' : '';
  return '${sign}Rs ${v.abs().toStringAsFixed(2)}';
}

/// Builds an 80mm thermal-style Z-Report PDF for a [CashRegisterSession].
Future<Uint8List> buildZReportPdf({
  required CashRegisterSession session,
  required String companyName,
  double? overrideActual,
  double? overrideRetain,
}) async {
  final doc = pw.Document();
  final dt = DateFormat('dd MMM yyyy, hh:mm a');
  final actual = overrideActual ?? session.actualClosing ?? session.expectedDrawerCash;
  final retain = overrideRetain ?? session.retainedNext ?? 0;
  final variance = actual - session.expectedDrawerCash;
  final handover = (actual - retain).clamp(0.0, double.infinity);

  pw.Widget row(String left, String right, {bool bold = false}) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
    child: pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Expanded(
          child: pw.Text(
            left,
            style: pw.TextStyle(
              fontSize: 8.5,
              fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
            ),
          ),
        ),
        pw.Text(
          right,
          style: pw.TextStyle(
            fontSize: 8.5,
            fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
          ),
        ),
      ],
    ),
  );

  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.roll80,
      margin: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 14),
      build: (_) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Center(
            child: pw.Text(
              companyName.toUpperCase(),
              style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
            ),
          ),
          pw.Center(
            child: pw.Text(
              'DAY CLOSE / Z-REPORT #${session.registerNo}',
              style: const pw.TextStyle(fontSize: 8.5),
            ),
          ),
          pw.Center(
            child: pw.Text(
              '${DateFormat('dd MMM yyyy').format(session.openedAt.toLocal())} - ${session.shiftLabel}',
              style: const pw.TextStyle(fontSize: 8),
            ),
          ),
          pw.Divider(borderStyle: pw.BorderStyle.dashed),
          row('Opened By', '${session.openedBy} (${DateFormat('hh:mm a').format(session.openedAt.toLocal())})'),
          row(
            'Closed By',
            session.closedAt != null
                ? '${session.closedBy ?? 'Staff'} (${DateFormat('hh:mm a').format(session.closedAt!.toLocal())})'
                : 'Live / In Progress',
          ),
          pw.Divider(borderStyle: pw.BorderStyle.dashed),
          pw.Text(
            'SALES SUMMARY (${session.billCount} BILLS)',
            style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 2),
          row('Cash Sales', _pdfMoney(session.cashSales)),
          row('UPI Sales', _pdfMoney(session.upiSales)),
          row('Card / Other', _pdfMoney(session.cardSales)),
          row('TOTAL SALES', _pdfMoney(session.totalSales), bold: true),
          pw.Divider(borderStyle: pw.BorderStyle.dashed),
          pw.Text(
            'CASH DRAWER RECONCILIATION',
            style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 2),
          row('Opening Float', _pdfMoney(session.openingFloat)),
          row('+ Cash Sales', _pdfMoney(session.cashSales)),
          row('+ Cash In', _pdfMoney(session.totalCashIn)),
          row('- Petty Out', _pdfMoney(session.totalPettyOut)),
          row('- Safe Drops', _pdfMoney(session.totalSafeDrop)),
          row('Expected Cash', _pdfMoney(session.expectedDrawerCash), bold: true),
          row('Actual Counted', _pdfMoney(actual), bold: true),
          row('Variance', _pdfMoney(variance), bold: true),
          pw.Divider(borderStyle: pw.BorderStyle.dashed),
          row('Retained (Next Open)', _pdfMoney(retain)),
          row('Handover / Deposit', _pdfMoney(handover), bold: true),
          if (session.closingNote != null && session.closingNote!.isNotEmpty) ...[
            pw.Divider(borderStyle: pw.BorderStyle.dashed),
            pw.Text('Note: ${session.closingNote}', style: const pw.TextStyle(fontSize: 8)),
          ],
          pw.SizedBox(height: 12),
          pw.Center(
            child: pw.Text(
              'Generated ${dt.format(DateTime.now())}',
              style: const pw.TextStyle(fontSize: 7.5),
            ),
          ),
        ],
      ),
    ),
  );

  return doc.save();
}

Future<void> printOrShareZReport({
  required CashRegisterSession session,
  required String companyName,
  double? overrideActual,
  double? overrideRetain,
}) async {
  final bytes = await buildZReportPdf(
    session: session,
    companyName: companyName,
    overrideActual: overrideActual,
    overrideRetain: overrideRetain,
  );
  await Printing.layoutPdf(
    name: 'ZReport_${session.registerNo}.pdf',
    onLayout: (_) async => bytes,
  );
}

/// Builds an A4 executive summary PDF of the Opening, Closing & Balance ledger.
Future<Uint8List> buildRegisterLedgerPdf({
  required List<CashRegisterSession> sessions,
  required String companyName,
  required String rangeLabel,
}) async {
  final doc = pw.Document();
  final dFmt = DateFormat('dd MMM yy');
  final totalSales = sessions.fold(0.0, (s, r) => s + r.totalSales);
  final totalCash = sessions.fold(0.0, (s, r) => s + r.cashSales);
  final totalDigital = sessions.fold(0.0, (s, r) => s + r.digitalSales);
  final netVar = sessions.where((r) => r.isClosed).fold(0.0, (s, r) => s + r.variance);

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.all(24),
      build: (_) => [
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  '$companyName - Opening, Closing & Balance Report',
                  style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold),
                ),
                pw.SizedBox(height: 2),
                pw.Text('Period: $rangeLabel', style: const pw.TextStyle(fontSize: 10)),
              ],
            ),
            pw.Text(
              'Total Sales: ${_pdfMoney(totalSales)} | Cash: ${_pdfMoney(totalCash)} | Digital: ${_pdfMoney(totalDigital)} | Net Var: ${_pdfMoney(netVar)}',
              style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold),
            ),
          ],
        ),
        pw.SizedBox(height: 14),
        pw.TableHelper.fromTextArray(
          headerStyle: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold),
          cellStyle: const pw.TextStyle(fontSize: 8),
          headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
          headers: [
            'Register',
            'Date',
            'Opened By',
            'Closed By',
            'Opening',
            'Cash Sales',
            'UPI+Card',
            'Net In/Out',
            'Expected',
            'Actual',
            'Variance',
            'Retained',
            'Status',
          ],
          data: [
            for (final r in sessions)
              [
                r.registerNo,
                dFmt.format(r.openedAt.toLocal()),
                r.openedBy,
                r.closedBy ?? 'Live',
                r.openingFloat.toStringAsFixed(0),
                r.cashSales.toStringAsFixed(0),
                r.digitalSales.toStringAsFixed(0),
                r.netMovements.toStringAsFixed(0),
                r.expectedDrawerCash.toStringAsFixed(0),
                r.actualClosing?.toStringAsFixed(0) ?? 'Live',
                r.isClosed ? r.variance.toStringAsFixed(0) : '-',
                r.retainedNext?.toStringAsFixed(0) ?? '-',
                r.isOpen
                    ? 'Open'
                    : r.isVarianceZero
                        ? 'Matched'
                        : 'Variance',
              ],
          ],
        ),
      ],
    ),
  );
  return doc.save();
}

/// Exports the Opening, Closing & Balance ledger as a `.xlsx` spreadsheet.
Future<String> exportRegisterLedgerExcel({
  required List<CashRegisterSession> sessions,
  required String rangeSlug,
}) async {
  final dFmt = DateFormat('yyyy-MM-dd HH:mm');
  final bytes = buildXlsx('Opening & Closing', [
    [
      'Register No',
      'Shift',
      'Opened At',
      'Opened By',
      'Closed At',
      'Closed By',
      'Opening Bal',
      'Cash Sales',
      'UPI Sales',
      'Card Sales',
      'Cash In',
      'Petty Out',
      'Safe Drops',
      'Expected Closing',
      'Actual Closing',
      'Variance',
      'Retained Next',
      'Handover',
      'Status',
      'Note',
    ],
    for (final s in sessions)
      [
        s.registerNo,
        s.shiftLabel,
        dFmt.format(s.openedAt.toLocal()),
        s.openedBy,
        s.closedAt != null ? dFmt.format(s.closedAt!.toLocal()) : '',
        s.closedBy ?? '',
        s.openingFloat,
        s.cashSales,
        s.upiSales,
        s.cardSales,
        s.totalCashIn,
        s.totalPettyOut,
        s.totalSafeDrop,
        s.expectedDrawerCash,
        s.actualClosing ?? '',
        s.isClosed ? s.variance : '',
        s.retainedNext ?? '',
        s.isClosed ? s.handoverAmount : '',
        s.isOpen
            ? 'Open'
            : s.isVarianceZero
                ? 'Matched'
                : 'Variance',
        s.closingNote ?? s.openingNote ?? '',
      ],
  ]);

  final stamp = DateFormat('yyyy-MM-dd').format(DateTime.now());
  return saveReportFile('opening-closing-$rangeSlug-$stamp.xlsx', bytes);
}
