import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../../../core/utils/api_helper.dart';
import '../../../providers/report_provider.dart';
import '../../printing/receipt_rasterizer.dart';
import '../report_data.dart';

/// Exports the full A4 sales & audit report PDF for the active [reportState].
Future<void> exportSalesReportPdf(
  BuildContext context, {
  required ReportState reportState,
  required String companyName,
  required Map<String, String> itemToCategory,
  String? logoUrl,
}) async {
  const slate = PdfColor.fromInt(0xFF0F172A);
  const orange = PdfColor.fromInt(0xFFEA580C);
  const dark = PdfColor.fromInt(0xFF1F2937);
  const muted = PdfColor.fromInt(0xFF6B7280);
  const line = PdfColor.fromInt(0xFFE5E7EB);
  const stripe = PdfColor.fromInt(0xFFF8FAFC);
  const green = PdfColor.fromInt(0xFF059669);
  const blue = PdfColor.fromInt(0xFF2563EB);
  const amber = PdfColor.fromInt(0xFFD97706);
  const red = PdfColor.fromInt(0xFFDC2626);

  final validBills = reportState.validBills;
  final totalRevenue = reportState.totalRevenue;
  final totalOrders = reportState.totalOrders;
  final cashTotal = reportState.cashTotal;
  final upiTotal = reportState.upiTotal;
  final cardTotal = reportState.cardTotal;
  final totalTax = validBills.fold<double>(0.0, (s, b) => s + b.taxAmount);
  final totalDiscount = validBills.fold<double>(0.0, (s, b) => s + b.discountAmount);
  final aov = totalOrders > 0 ? totalRevenue / totalOrders : 0.0;

  String money(num v) => 'Rs ${v.toStringAsFixed(2)}';
  String moneyShort(num v) => 'Rs ${v.toStringAsFixed(0)}';
  String pct(num part) =>
      totalRevenue > 0 ? '${(part / totalRevenue * 100).toStringAsFixed(1)}%' : '0%';

  final Map<String, double> categorySales = {};
  for (final bill in validBills) {
    for (final item in bill.items) {
      final c = itemToCategory[item.itemId] ?? 'Uncategorized';
      categorySales[c] = (categorySales[c] ?? 0.0) + item.total;
    }
  }
  final sortedCategories = categorySales.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));

  final Map<String, int> itemQty = {};
  final Map<String, double> itemRev = {};
  for (final bill in validBills) {
    for (final item in bill.items) {
      final name = item.itemName ?? 'Unknown Item';
      itemQty[name] = (itemQty[name] ?? 0) + item.qty.toInt();
      itemRev[name] = (itemRev[name] ?? 0) + item.total;
    }
  }
  final topItems = itemQty.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  final outOfTimingItems = outOfTimingItemsFromBills(validBills);

  final dateRangeStr =
      reportState.filter == ReportDateFilter.custom &&
              reportState.startDate != null &&
              reportState.endDate != null
          ? '${DateFormat('dd MMM yyyy').format(reportState.startDate!)} - ${DateFormat('dd MMM yyyy').format(reportState.endDate!)}'
          : reportState.filter
              .toString()
              .split('.')
              .last
              .replaceAllMapped(RegExp('[A-Z]'), (m) => ' ${m[0]}')
              .trim()
              .toUpperCase();

  pw.Widget kpiCard(String label, String value, PdfColor accent) {
    return pw.Expanded(
      child: pw.Container(
        margin: const pw.EdgeInsets.symmetric(horizontal: 4),
        padding: const pw.EdgeInsets.fromLTRB(12, 11, 12, 12),
        decoration: pw.BoxDecoration(
          color: PdfColors.white,
          borderRadius: pw.BorderRadius.circular(8),
          border: pw.Border.all(color: line, width: 0.8),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Row(
              children: [
                pw.Container(
                  width: 7,
                  height: 7,
                  decoration: pw.BoxDecoration(
                    color: accent,
                    borderRadius: pw.BorderRadius.circular(2),
                  ),
                ),
                pw.SizedBox(width: 6),
                pw.Expanded(
                  child: pw.Text(
                    label.toUpperCase(),
                    maxLines: 1,
                    overflow: pw.TextOverflow.clip,
                    style: pw.TextStyle(
                      fontSize: 7,
                      color: muted,
                      fontWeight: pw.FontWeight.bold,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 8),
            pw.Text(
              value,
              style: pw.TextStyle(
                fontSize: 14,
                color: dark,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }

  pw.Widget sectionTitle(String t) => pw.Container(
    margin: const pw.EdgeInsets.only(bottom: 10),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Row(
          children: [
            pw.Container(width: 3, height: 13, color: orange),
            pw.SizedBox(width: 8),
            pw.Text(
              t.toUpperCase(),
              style: pw.TextStyle(
                fontSize: 11,
                fontWeight: pw.FontWeight.bold,
                color: slate,
                letterSpacing: 0.6,
              ),
            ),
          ],
        ),
        pw.SizedBox(height: 7),
        pw.Container(height: 0.8, color: line),
      ],
    ),
  );

  final theme = await PdfTextHelper.tryLoadUnicodeTheme();
  pw.MemoryImage? logoImg;
  final rawLogoBytes = (logoUrl != null && logoUrl.trim().isNotEmpty)
      ? await loadLogoBytes(logoUrl)
      : null;
  if (rawLogoBytes != null) {
    logoImg = pw.MemoryImage(rawLogoBytes);
  }

  final cache = await PdfTextHelper.cacheNonLatin([
    (companyName, true, PdfColors.white.toInt()),
    for (final e in sortedCategories) (e.key, false, dark.toInt()),
    for (final e in topItems.take(10)) (e.key, false, dark.toInt()),
    for (final e in outOfTimingItems) (e.name, false, dark.toInt()),
  ]);

  dynamic cellVal(String s) {
    final key = 'false|${dark.toInt()}|$s';
    final img = cache[key];
    if (img != null) {
      return pw.Image(img, height: 11, fit: pw.BoxFit.contain);
    }
    return s;
  }

  pw.Widget styledTable({
    required List<String> headers,
    required List<List<String>> data,
    Map<int, pw.Alignment>? alignments,
  }) {
    final rows = data.isEmpty
        ? [List<dynamic>.filled(headers.length, '-')]
        : [
            for (final r in data)
              [for (final c in r) cellVal(c)],
          ];
    return pw.TableHelper.fromTextArray(
      headers: headers,
      data: rows,
      headerStyle: pw.TextStyle(
        fontWeight: pw.FontWeight.bold,
        color: PdfColors.white,
        fontSize: 8.5,
        letterSpacing: 0.3,
      ),
      headerDecoration: const pw.BoxDecoration(color: slate),
      headerHeight: 26,
      cellHeight: 22,
      cellStyle: const pw.TextStyle(fontSize: 9, color: dark),
      oddRowDecoration: const pw.BoxDecoration(color: stripe),
      cellAlignments: alignments,
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      border: pw.TableBorder(
        horizontalInside: pw.BorderSide(color: line, width: 0.5),
        bottom: pw.BorderSide(color: line, width: 0.5),
      ),
      headerAlignment: pw.Alignment.centerLeft,
    );
  }

  final pdf = pw.Document();
  pdf.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      theme: theme,
      margin: const pw.EdgeInsets.fromLTRB(28, 28, 28, 36),
      footer: (ctx) => pw.Column(
        children: [
          pw.Container(height: 0.5, color: line),
          pw.SizedBox(height: 6),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                companyName,
                style: pw.TextStyle(
                  fontSize: 8,
                  color: muted,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.Text(
                'Page ${ctx.pageNumber} of ${ctx.pagesCount}',
                style: const pw.TextStyle(fontSize: 8, color: muted),
              ),
            ],
          ),
        ],
      ),
      build: (_) => [
        pw.Container(
          padding: const pw.EdgeInsets.all(20),
          decoration: pw.BoxDecoration(
            color: slate,
            borderRadius: pw.BorderRadius.circular(12),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.center,
                children: [
                  if (logoImg != null)
                    pw.Container(
                      width: 36,
                      height: 36,
                      padding: const pw.EdgeInsets.all(3),
                      decoration: pw.BoxDecoration(
                        color: PdfColors.white,
                        borderRadius: pw.BorderRadius.circular(9),
                      ),
                      child: pw.Image(logoImg, fit: pw.BoxFit.contain),
                    )
                  else
                    pw.Container(
                      width: 36,
                      height: 36,
                      alignment: pw.Alignment.center,
                      decoration: pw.BoxDecoration(
                        color: orange,
                        borderRadius: pw.BorderRadius.circular(9),
                      ),
                      child: pw.Text(
                        companyName.isNotEmpty ? companyName[0].toUpperCase() : 'R',
                        style: pw.TextStyle(
                          fontSize: 18,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColors.white,
                        ),
                      ),
                    ),
                  pw.SizedBox(width: 12),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      PdfTextHelper.cachedWidget(
                        companyName,
                        cache,
                        style: pw.TextStyle(
                          fontSize: 20,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColors.white,
                        ),
                      ),
                      pw.SizedBox(height: 3),
                      pw.Row(
                        children: [
                          pw.Text(
                            'SALES REPORT',
                            style: pw.TextStyle(
                              fontSize: 8,
                              color: orange,
                              fontWeight: pw.FontWeight.bold,
                              letterSpacing: 1,
                            ),
                          ),
                          pw.Text(
                            '   ·   $dateRangeStr',
                            style: const pw.TextStyle(
                              fontSize: 8,
                              color: PdfColor.fromInt(0xFFCBD5E1),
                              letterSpacing: 0.3,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text(
                    'GENERATED',
                    style: const pw.TextStyle(
                      fontSize: 7,
                      color: PdfColor.fromInt(0xFF94A3B8),
                      letterSpacing: 0.5,
                    ),
                  ),
                  pw.SizedBox(height: 3),
                  pw.Text(
                    DateFormat('dd MMM yyyy').format(DateTime.now()),
                    style: pw.TextStyle(
                      fontSize: 10,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.white,
                    ),
                  ),
                  pw.Text(
                    DateFormat('hh:mm a').format(DateTime.now()),
                    style: const pw.TextStyle(
                      fontSize: 8,
                      color: PdfColor.fromInt(0xFFCBD5E1),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 22),
        pw.Row(
          children: [
            kpiCard('Total Revenue', moneyShort(totalRevenue), green),
            kpiCard('Total Orders', '$totalOrders', blue),
            kpiCard('Avg Ticket', moneyShort(aov), orange),
          ],
        ),
        pw.SizedBox(height: 8),
        pw.Row(
          children: [
            kpiCard('Tax Collected', moneyShort(totalTax), amber),
            kpiCard('Discounts', moneyShort(totalDiscount), red),
            kpiCard('Net Subtotal', moneyShort(reportState.totalGrossAmount), blue),
          ],
        ),
        pw.SizedBox(height: 24),
        sectionTitle('Payment Mode Breakdown'),
        styledTable(
          headers: ['Payment Mode', 'Amount', 'Share'],
          data: [
            ['Cash', money(cashTotal), pct(cashTotal)],
            ['UPI', money(upiTotal), pct(upiTotal)],
            ['Card', money(cardTotal), pct(cardTotal)],
            ['Total', money(totalRevenue), '100%'],
          ],
          alignments: {1: pw.Alignment.centerRight, 2: pw.Alignment.centerRight},
        ),
        pw.SizedBox(height: 24),
        sectionTitle('Category Sales Breakdown'),
        styledTable(
          headers: ['Category / Section', 'Revenue', 'Share'],
          data: sortedCategories
              .map((e) => [e.key, money(e.value), pct(e.value)])
              .toList(),
          alignments: {1: pw.Alignment.centerRight, 2: pw.Alignment.centerRight},
        ),
        pw.SizedBox(height: 24),
        sectionTitle('Top Selling Items'),
        styledTable(
          headers: ['#', 'Item Name', 'Qty Sold', 'Revenue'],
          data: [
            for (var i = 0; i < topItems.take(10).length; i++)
              [
                '${i + 1}',
                topItems[i].key,
                '${topItems[i].value}',
                money(itemRev[topItems[i].key] ?? 0),
              ],
          ],
          alignments: {
            0: pw.Alignment.center,
            2: pw.Alignment.centerRight,
            3: pw.Alignment.centerRight,
          },
        ),
        pw.SizedBox(height: 24),
        sectionTitle('Bill Ledger (${reportState.bills.length})'),
        styledTable(
          headers: ['Bill #', 'Date', 'Mode', 'Amount', 'Status'],
          data: reportState.bills
              .map(
                (b) => [
                  b.billNumber ?? '-',
                  b.createdAt != null
                      ? DateFormat('dd/MM hh:mm a').format(b.createdAt!.toLocal())
                      : '-',
                  b.paymentMode.toUpperCase(),
                  money(b.totalAmount),
                  b.isCancelled ? 'CANCELLED' : 'PAID',
                ],
              )
              .toList(),
          alignments: {3: pw.Alignment.centerRight, 4: pw.Alignment.center},
        ),
        if (outOfTimingItems.isNotEmpty) ...[
          pw.SizedBox(height: 24),
          sectionTitle('Items Sold Outside Timing'),
          styledTable(
            headers: ['Item Name', 'Qty', 'Bills', 'Revenue'],
            data: [
              for (final e in outOfTimingItems)
                [
                  e.name,
                  e.qty == e.qty.roundToDouble()
                      ? '${e.qty.toInt()}'
                      : e.qty.toStringAsFixed(1),
                  '${e.billCount}',
                  money(e.revenue),
                ],
            ],
            alignments: {
              1: pw.Alignment.centerRight,
              2: pw.Alignment.centerRight,
              3: pw.Alignment.centerRight,
            },
          ),
        ],
      ],
    ),
  );

  try {
    final bytes = await pdf.save();
    final filename =
        'Sales_Report_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.pdf';
    await Printing.sharePdf(bytes: bytes, filename: filename);
  } catch (e) {
    if (context.mounted) {
      AppFeedback.toast(
        context,
        'Failed to generate report PDF: $e',
        isError: true,
      );
    }
  }
}
