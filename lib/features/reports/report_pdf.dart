/// The printed report: A4 (default) or A5, portrait or landscape, with or
/// without charts. Amounts use "Rs" because the PDF font has no ₹ sign.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../core/utils/api_helper.dart';
import '../../models/sales_report.dart';
import '../printing/receipt_rasterizer.dart';
import 'report_data.dart';
import 'widgets/table_report_view.dart' show kFloorRamp, rampStep;

export 'report_data.dart' show ReportTab;

const _symbol = 'Rs ';

/// The built-in PDF font has no en or em dash.
String pdfSafe(String s) => s.replaceAll(RegExp('[–—]'), '-');

class ReportPrintData {
  const ReportPrintData({
    required this.tab,
    required this.companyName,
    required this.rangeNote,
    required this.range,
    required this.bills,
    this.logoUrl,
    this.meta = const {},
    this.colors = const {},
    this.hidden = const {},
  });

  final ReportTab tab;
  final String companyName;
  final String rangeNote;
  final ReportRange range;
  final List<ReportBill> bills;
  final String? logoUrl;
  final Map<String, TableMeta> meta;

  /// Waiter colours (ARGB), matching the screen.
  final Map<String, int> colors;
  final Set<String> hidden;
}

Future<Uint8List> buildReportPdf(
  ReportPrintData data, {
  required PdfPageFormat format,
  required bool charts,
}) async {
  final small = math.min(format.width, format.height) < PdfPageFormat.a4.width;
  final size = small ? 7.0 : 9.0;
  final bills = billsForTab(data.tab, data.bills);
  final rows = data.tab == ReportTab.waiter
      ? groupByWaiter(bills)
      : groupByTable(bills);
  final columns = data.tab == ReportTab.waiter
      ? waiterColumns(summarise(bills).sales)
      : tableColumns(data.meta);
  const muted = PdfColor.fromInt(0xFF57534E);
  const line = PdfColor.fromInt(0xFFD9CFC2);

  final theme = await PdfTextHelper.tryLoadUnicodeTheme();
  final sym = theme == null ? _symbol : '₹';
  final titleStr = '${data.companyName} - ${data.tab.title}';
  final tableRows = [for (final r in [...rows, totalRow(bills)]) r];
  final cache = await PdfTextHelper.cacheNonLatin([
    (titleStr, true, PdfColors.black.toInt()),
    for (final r in rows) (r.name, false, PdfColors.black.toInt()),
    for (final r in rows) (r.name, false, PdfColors.white.toInt()),
    for (final r in tableRows)
      for (final c in columns) (c.text(r, sym), false, PdfColors.black.toInt()),
  ]);
  pw.MemoryImage? logoImg;
  if (data.logoUrl != null && data.logoUrl!.trim().isNotEmpty) {
    final bytes = await loadLogoBytes(data.logoUrl);
    if (bytes != null) logoImg = pw.MemoryImage(bytes);
  }

  pw.Widget textOrRaster(String s, pw.TextStyle style, {double? h}) =>
      PdfTextHelper.cachedWidget(
        s,
        cache,
        style: style,
        imageHeight: h,
        fallbackClean: pdfSafe(s),
      );

  dynamic cellValue(String s, pw.TextStyle style) {
    final key = '${style.fontWeight == pw.FontWeight.bold}|${style.color?.toInt() ?? 0xFF000000}|$s';
    final img = cache[key];
    if (img != null) {
      return pw.Image(img, height: (style.fontSize ?? size) * 1.35, fit: pw.BoxFit.contain);
    }
    return pdfSafe(s);
  }

  final doc = pw.Document();
  doc.addPage(
    pw.MultiPage(
      pageFormat: format,
      theme: theme,
      margin: pw.EdgeInsets.all((small ? 8 : 12) * PdfPageFormat.mm),
      maxPages: 200,
      build: (context) => [
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            if (logoImg != null) ...[
              pw.Image(logoImg, width: 32, height: 32, fit: pw.BoxFit.contain),
              pw.SizedBox(width: 8),
            ],
            pw.Expanded(
              child: textOrRaster(
                titleStr,
                pw.TextStyle(fontSize: size + 6, fontWeight: pw.FontWeight.bold),
              ),
            ),
          ],
        ),
        pw.Text(
          pdfSafe(
            '${data.rangeNote}  ·  printed '
            '${DateFormat('d MMM, h:mm a').format(DateTime.now())}',
          ),
          style: pw.TextStyle(fontSize: size, color: muted),
        ),
        pw.Divider(thickness: 1.5),
        pw.Row(
          children: [
            for (final box in summaryBoxes(summarise(bills), symbol: sym))
              pw.Expanded(
                child: pw.Container(
                  margin: const pw.EdgeInsets.only(right: 3),
                  padding: const pw.EdgeInsets.all(5),
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: line),
                  ),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        box.label,
                        style: pw.TextStyle(fontSize: size - 2, color: muted),
                      ),
                      pw.Text(
                        box.value,
                        style: pw.TextStyle(
                          fontSize: size + 2,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        pw.SizedBox(height: 10),
        if (rows.isEmpty)
          pw.Text(
            'No bills in this range.',
            style: pw.TextStyle(fontSize: size),
          )
        else ...[
          if (charts && data.tab == ReportTab.waiter) ...[
            ..._bars(rows, data.colors, size, sym: sym, cache: cache),
            pw.SizedBox(height: 10),
            ..._trend(data, bills, size, small ? 100 : 160, cache: cache),
            pw.SizedBox(height: 10),
          ],
          if (charts && data.tab == ReportTab.table) ...[
            _floor(rows, size, cache: cache),
            pw.SizedBox(height: 10),
          ],
          pw.TableHelper.fromTextArray(
            headers: [for (final c in columns) c.label],
            data: [
              for (final r in tableRows)
                [
                  for (final c in columns)
                    cellValue(
                      c.text(r, sym),
                      pw.TextStyle(fontSize: size - 1),
                    ),
                ],
            ],
            headerStyle: pw.TextStyle(
              fontSize: size - 1,
              fontWeight: pw.FontWeight.bold,
            ),
            cellStyle: pw.TextStyle(fontSize: size - 1),
            cellPadding: const pw.EdgeInsets.all(3),
            border: pw.TableBorder.all(color: line, width: 0.5),
            cellAlignments: {
              for (var i = 0; i < columns.length; i++)
                i: columns[i].isText
                    ? pw.Alignment.centerLeft
                    : pw.Alignment.centerRight,
            },
          ),
        ],
      ],
    ),
  );
  return doc.save();
}

PdfColor _colorOf(Map<String, int> colors, String key) =>
    PdfColor.fromInt(colors[key] ?? 0xFF9E948A);

List<pw.Widget> _bars(
  List<ReportRow> rows,
  Map<String, int> colors,
  double size, {
  String sym = _symbol,
  Map<String, pw.MemoryImage> cache = const {},
}) {
  final max = rows.fold<double>(0, (m, r) => math.max(m, r.total.sales));
  final style = pw.TextStyle(fontSize: size - 1);
  return [
    pw.Text('Sales by waiter', style: pw.TextStyle(fontSize: size + 1)),
    pw.SizedBox(height: 4),
    for (final r in rows)
      pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 2),
        child: pw.Row(
          children: [
            pw.SizedBox(
              width: 70,
              child: PdfTextHelper.cachedWidget(
                r.name,
                cache,
                style: style,
                fallbackClean: pdfSafe(r.name),
              ),
            ),
            pw.Expanded(
              child: pw.Row(
                children: [
                  // Flex values share the width between the bar and the gap.
                  pw.Expanded(
                    flex: math.max(
                      1,
                      max == 0 ? 1 : (r.total.sales / max * 1000).round(),
                    ),
                    child: pw.Container(
                      height: 8,
                      color: _colorOf(colors, r.key),
                    ),
                  ),
                  pw.Spacer(
                    flex: math.max(
                      1,
                      max == 0
                          ? 1000
                          : 1000 - (r.total.sales / max * 1000).round(),
                    ),
                  ),
                ],
              ),
            ),
            pw.SizedBox(
              width: 60,
              child: pw.Text(
                money(r.total.sales, symbol: sym),
                style: style,
                textAlign: pw.TextAlign.right,
              ),
            ),
          ],
        ),
      ),
  ];
}

List<pw.Widget> _trend(
  ReportPrintData data,
  List<ReportBill> bills,
  double size,
  double height, {
  Map<String, pw.MemoryImage> cache = const {},
}) {
  final trend = buildTrend(bills, data.range);
  final series = trend.series
      .where((s) => !data.hidden.contains(s.key))
      .toList();
  // A line needs two points.
  if (series.isEmpty || trend.buckets.length < 2) return const [];
  final max = series
      .expand((s) => s.sales)
      .fold<double>(1, (m, v) => math.max(m, v));
  final last = trend.buckets.length - 1;
  final step = math.max(1, (last / 6).ceil());
  String label(num i) {
    final b = trend.buckets[i.toInt()];
    return trend.hourly
        ? DateFormat('h a').format(DateTime(2000, 1, 1, b.hour!))
        : DateFormat('d MMM').format(b.day);
  }

  final style = pw.TextStyle(fontSize: size - 2);
  return [
    pw.Text(
      '${trend.hourly ? 'Hour-by-hour' : 'Day-by-day'} sales by waiter',
      style: pw.TextStyle(fontSize: size + 1),
    ),
    pw.Wrap(
      spacing: 8,
      children: [
        for (final s in series)
          PdfTextHelper.cachedWidget(
            s.name,
            cache,
            style: style.copyWith(color: _colorOf(data.colors, s.key)),
            fallbackClean: pdfSafe(s.name),
          ),
      ],
    ),
    pw.SizedBox(
      height: height,
      child: pw.Chart(
        grid: pw.CartesianGrid(
          xAxis: pw.FixedAxis(
            [for (var i = 0; i <= last; i += step) i],
            format: label,
            textStyle: style,
          ),
          yAxis: pw.FixedAxis(
            [for (var i = 0; i <= 4; i++) max * i / 4],
            format: (v) => shortMoney(v, symbol: ''),
            textStyle: style,
            divisions: true,
          ),
        ),
        datasets: [
          for (final s in series)
            pw.LineDataSet(
              color: _colorOf(data.colors, s.key),
              drawPoints: false,
              lineWidth: 1.2,
              data: [
                for (var i = 0; i <= last; i++)
                  pw.PointChartValue(i.toDouble(), s.sales[i]),
              ],
            ),
        ],
      ),
    ),
  ];
}

/// Table tiles shaded by number of guests, like the on-screen floor map.
pw.Widget _floor(
  List<ReportRow> rows,
  double size, {
  Map<String, pw.MemoryImage> cache = const {},
}) {
  final values = rows.map((r) => r.total.guests.toDouble()).toList()..sort();
  return pw.Wrap(
    spacing: 3,
    runSpacing: 3,
    children: [
      for (final r in rows)
        () {
          final step = rampStep(
            r.total.guests.toDouble(),
            values.first,
            values.last,
          );
          final style = pw.TextStyle(
            fontSize: size - 1,
            color: step >= 3 ? PdfColors.white : PdfColors.black,
          );
          return pw.Container(
            width: 52,
            padding: const pw.EdgeInsets.all(4),
            color: PdfColor.fromInt(kFloorRamp[step].toARGB32()),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                PdfTextHelper.cachedWidget(
                  r.name,
                  cache,
                  style: style,
                  fallbackClean: pdfSafe(r.name),
                ),
                pw.Text('${r.total.guests} guests', style: style),
              ],
            ),
          );
        }(),
    ],
  );
}

/// Asks for paper, orientation and contents, then opens the print dialog.
Future<void> showReportPrintDialog(
  BuildContext context,
  ReportPrintData data,
) async {
  var paper = PdfPageFormat.a4;
  var landscape = false;
  var charts = true;
  final go = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        Widget options<T>(
          String title,
          Map<T, String> values,
          T selected,
          ValueChanged<T> onSelected,
        ) => Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final e in values.entries)
                    ChoiceChip(
                      label: Text(e.value),
                      selected: e.key == selected,
                      onSelected: (_) => setState(() => onSelected(e.key)),
                    ),
                ],
              ),
            ],
          ),
        );
        return AlertDialog(
          title: const Text('Print report'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                options<PdfPageFormat>(
                  'Paper size',
                  {
                    PdfPageFormat.a4: 'A4 (default)',
                    PdfPageFormat.a5: 'A5 (small)',
                  },
                  paper,
                  (v) => paper = v,
                ),
                options<bool>(
                  'Orientation',
                  const {false: 'Portrait', true: 'Landscape'},
                  landscape,
                  (v) => landscape = v,
                ),
                options<bool>(
                  'Include',
                  const {
                    true: 'Summary + charts + table',
                    false: 'Summary + table only',
                  },
                  charts,
                  (v) => charts = v,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Print'),
            ),
          ],
        );
      },
    ),
  );
  if (go != true || !context.mounted) return;
  final format = landscape ? paper.landscape : paper;
  try {
    await Printing.layoutPdf(
      name: data.tab.title,
      format: format,
      onLayout: (_) => buildReportPdf(data, format: format, charts: charts),
    );
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not print: ${friendlyApiError(e)}')),
      );
    }
  }
}
