/// Loading, formatting and the column definitions shared by the reports screen,
/// the printed report and the Excel export.
library;

import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/backend/backend.dart';
import '../../core/local/app_mode.dart';
import '../../models/models.dart';
import '../../models/sales_report.dart';

enum ReportTab {
  waiter('Waiter-wise sales'),
  table('Table-wise covers');

  const ReportTab(this.title);
  final String title;
}

typedef ReportQuery = ({String companyId, ReportRange range});

final reportBillsProvider = FutureProvider.autoDispose
    .family<List<ReportBill>, ReportQuery>((ref, query) async {
      // Local MySQL stores true UTC; Cloud stores the device's wall clock.
      final local = await AppModeStore.loadMode() == AppMode.local;
      final rows = await fetchAllBillRows(
        (end) => Backend.getBills(
          query.companyId,
          startDate: query.range.from,
          endDate: end,
        ).timeout(const Duration(seconds: 30)),
        query.range.until.subtract(const Duration(milliseconds: 1)),
      );
      return reportBillsFromRows(
        rows,
        toWall: local ? (d) => d.toLocal() : (d) => d,
      );
    });

final _whole = NumberFormat.decimalPattern('en_IN');

String count(num v) => _whole.format(v.round());
String money(num v, {String symbol = '₹'}) => '$symbol${count(v)}';

/// Axis labels: ₹950, ₹1.5k, ₹2.0L.
String shortMoney(num v, {String symbol = '₹'}) => v >= 100000
    ? '$symbol${(v / 100000).toStringAsFixed(1)}L'
    : v >= 1000
    ? '$symbol${(v / 1000).toStringAsFixed(1)}k'
    : '$symbol${v.round()}';

/// The next round number at or above [v], used as the top of a chart axis.
double niceMax(double v) {
  if (v <= 4) return 4;
  final unit = math.pow(10, (math.log(v) / math.ln10).floor()).toDouble();
  return [1, 2, 4, 5, 10].map((m) => m * unit).firstWhere((m) => m >= v);
}

String rangeText(ReportRange r) {
  final day = DateFormat('d MMM');
  final first = r.from == r.lastDay ? '' : '${day.format(r.from)} – ';
  return '$first${day.format(r.lastDay)} ${r.lastDay.year}';
}

/// Section and current waiter of a table, shown in the table report.
typedef TableMeta = ({String section, String waiter});

class ReportColumn {
  const ReportColumn(
    this.label, {
    required this.value,
    required this.text,
    this.isText = false,
  });

  final String label;

  /// Used for sorting and written to Excel.
  final Object Function(ReportRow row) value;

  /// Shown on screen and in print.
  final String Function(ReportRow row, String symbol) text;
  final bool isText;
}

const String totalRowKey = '_total';

ReportColumn _count(String label, int Function(ReportTotals) of) =>
    ReportColumn(
      label,
      value: (r) => of(r.total),
      text: (r, _) => count(of(r.total)),
    );

ReportColumn _money(String label, double Function(ReportTotals) of) =>
    ReportColumn(
      label,
      value: (r) => (of(r.total) * 100).round() / 100,
      text: (r, s) => money(of(r.total), symbol: s),
    );

List<ReportColumn> waiterColumns(double grandSales) {
  double share(ReportRow r) =>
      grandSales == 0 ? 0 : r.total.sales / grandSales * 100;
  return [
    ReportColumn(
      'Waiter',
      value: (r) => r.name,
      text: (r, _) => r.name,
      isText: true,
    ),
    _count('Bills', (t) => t.bills),
    _count('Tables', (t) => t.tables),
    _count('Guests', (t) => t.guests),
    _money('Sales', (t) => t.sales),
    _money('Discount', (t) => t.discount),
    _money('Avg bill', (t) => t.avgBill),
    _money('Avg / guest', (t) => t.perGuest),
    ReportColumn(
      'Share %',
      value: (r) => (share(r) * 10).round() / 10,
      text: (r, _) => '${share(r).toStringAsFixed(1)}%',
    ),
  ];
}

List<ReportColumn> tableColumns(Map<String, TableMeta> meta) {
  String section(ReportRow r) =>
      r.key == totalRowKey ? '' : meta[r.key]?.section ?? '—';
  String waiter(ReportRow r) =>
      r.key == totalRowKey ? '' : meta[r.key]?.waiter ?? '—';
  return [
    ReportColumn(
      'Table',
      value: (r) => r.name,
      text: (r, _) => r.name,
      isText: true,
    ),
    ReportColumn(
      'Section',
      value: section,
      text: (r, _) => section(r),
      isText: true,
    ),
    ReportColumn(
      'Waiter now',
      value: waiter,
      text: (r, _) => waiter(r),
      isText: true,
    ),
    _count('Sittings', (t) => t.sittings),
    _count('Covers', (t) => t.covers),
    _count('Guests', (t) => t.guests),
    _money('Sales', (t) => t.sales),
    ReportColumn(
      'Guests / sitting',
      value: (r) => (r.total.guestsPerSitting * 10).round() / 10,
      text: (r, _) => r.total.guestsPerSitting.toStringAsFixed(1),
    ),
    _money('Avg / guest', (t) => t.perGuest),
  ];
}

/// The footer row. [bills] are the same bills the rows were built from.
ReportRow totalRow(List<ReportBill> bills) =>
    ReportRow(key: totalRowKey, name: 'Total', total: summarise(bills));

/// The bills a tab reports on: the table report has no takeaway bills.
List<ReportBill> billsForTab(ReportTab tab, List<ReportBill> bills) =>
    tab == ReportTab.waiter
    ? bills
    : bills.where((b) => b.tableKey != noTableKey).toList();

/// Label and value of the five summary boxes.
List<({String label, String value, String note})> summaryBoxes(
  ReportTotals t, {
  String symbol = '₹',
}) => [
  (
    label: 'Net sales',
    value: money(t.sales, symbol: symbol),
    note: 'after ${money(t.discount, symbol: symbol)} discount · excl. GST',
  ),
  (
    label: 'Bills',
    value: count(t.bills),
    note: 'avg bill ${money(t.avgBill, symbol: symbol)}',
  ),
  (
    label: 'Guests',
    value: count(t.guests),
    note: '${t.guestsPerSitting.toStringAsFixed(1)} per table sitting',
  ),
  (
    label: 'Avg per guest',
    value: money(t.perGuest, symbol: symbol),
    note: 'sales ÷ guests',
  ),
  (
    label: 'Table sittings',
    value: count(t.sittings),
    note: '${count(t.covers)} covers billed',
  ),
];

/// Aggregate for one dish that was sold outside its menu timing.
class OutOfTimingItemSummary {
  const OutOfTimingItemSummary({
    required this.name,
    required this.qty,
    required this.revenue,
    required this.billCount,
  });

  final String name;
  final double qty;
  final double revenue;
  final int billCount;
}

/// Counts items with [BillItem.outOfTime] across valid (non-cancelled) [bills],
/// sorted by quantity then revenue descending.
List<OutOfTimingItemSummary> outOfTimingItemsFromBills(
  Iterable<Bill> bills,
) {
  final qtyByKey = <String, double>{};
  final revByKey = <String, double>{};
  final nameByKey = <String, String>{};
  final billIdsByKey = <String, Set<String>>{};

  for (final bill in bills) {
    if (bill.isCancelled) continue;
    for (final item in bill.items) {
      if (!item.outOfTime) continue;
      final label = (item.itemName?.trim().isNotEmpty ?? false)
          ? item.itemName!.trim()
          : 'Unknown Item';
      final key = item.itemId.isNotEmpty
          ? '${item.itemId}::${label.toLowerCase()}'
          : label.toLowerCase();
      nameByKey[key] = label;
      qtyByKey[key] = (qtyByKey[key] ?? 0) + item.qty;
      revByKey[key] = (revByKey[key] ?? 0) + item.total;
      (billIdsByKey[key] ??= {}).add(bill.id);
    }
  }

  final out = [
    for (final key in nameByKey.keys)
      OutOfTimingItemSummary(
        name: nameByKey[key]!,
        qty: qtyByKey[key] ?? 0,
        revenue: revByKey[key] ?? 0,
        billCount: billIdsByKey[key]?.length ?? 0,
      ),
  ]..sort((a, b) {
      final byQty = b.qty.compareTo(a.qty);
      return byQty != 0 ? byQty : b.revenue.compareTo(a.revenue);
    });
  return out;
}
