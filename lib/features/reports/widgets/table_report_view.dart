import 'package:flutter/material.dart';

import '../../../models/models.dart';
import '../../../models/sales_report.dart';
import '../report_data.dart';
import 'bills_style.dart';
import 'sales_report_parts.dart';
import 'package:cafe/core/widgets/money_text.dart';

enum FloorMeasure {
  guests('Guests'),
  covers('Covers'),
  sales('Sales'),
  perGuest('Avg / guest');

  const FloorMeasure(this.label);
  final String label;

  double of(ReportTotals t) => switch (this) {
    FloorMeasure.guests => t.guests.toDouble(),
    FloorMeasure.covers => t.covers.toDouble(),
    FloorMeasure.sales => t.sales,
    FloorMeasure.perGuest => t.perGuest,
  };
}

/// Single-hue ramp, low to high.
const List<Color> kFloorRamp = [
  Color(0xFFCCE3FD),
  Color(0xFF84B9F3),
  Color(0xFF338CED),
  Color(0xFF1B64BE),
  Color(0xFF0E3D7E),
];

/// Which of the five ramp steps [value] falls in.
int rampStep(double value, double low, double high) => high == low
    ? 2
    : (((value - low) / (high - low)) * 5).floor().clamp(0, 4);

class TableReportView extends StatefulWidget {
  const TableReportView({
    super.key,
    required this.bills,
    required this.tables,
    required this.meta,
  });

  /// Table bills only (no takeaway).
  final List<ReportBill> bills;

  /// The tables drawn on the floor map (already limited to the section).
  final List<CafeTable> tables;
  final Map<String, TableMeta> meta;

  @override
  State<TableReportView> createState() => _TableReportViewState();
}

class _TableReportViewState extends State<TableReportView> {
  FloorMeasure _measure = FloorMeasure.guests;

  void _open(String key, String name) => showReportBills(
    context,
    title: 'Table $name — bills',
    bills: widget.bills.where((b) => b.tableKey == key).toList(),
    byWaiter: false,
  );

  @override
  Widget build(BuildContext context) {
    final rows = groupByTable(widget.bills);
    final map = ReportCard(
      title: '${_measure.label} by table',
      trailing: ChipPicker<FloorMeasure>(
        options: {for (final m in FloorMeasure.values) m: m.label},
        selected: _measure,
        onSelected: (m) => setState(() => _measure = m),
      ),
      child: _floor(context, rows),
    );
    final table = ReportCard(
      title: 'Table summary',
      subtitle: 'tap a column to sort · tap a row for bills',
      child: SummaryTable(
        columns: tableColumns(widget.meta),
        rows: rows,
        total: totalRow(widget.bills),
        initialSort: 5,
        onTap: (r) => _open(r.key, r.name),
      ),
    );
    return LayoutBuilder(
      builder: (context, c) => c.maxWidth >= 1450
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 4, child: map),
                const SizedBox(width: 16),
                Expanded(flex: 5, child: table),
              ],
            )
          : Column(children: [map, const SizedBox(height: 16), table]),
    );
  }

  Widget _floor(BuildContext context, List<ReportRow> rows) {
    final t = BillsTokens.of(context);
    final byKey = {for (final r in rows) r.key: r};
    final values = rows.map((r) => _measure.of(r.total)).toList()..sort();
    final sections = <String, List<CafeTable>>{};
    for (final table in widget.tables) {
      final section = widget.meta[table.id]?.section ?? '—';
      (sections[section] ??= []).add(table);
    }

    Widget cell(CafeTable table) {
      final row = byKey[table.id];
      final step = row == null
          ? null
          : rampStep(_measure.of(row.total), values.first, values.last);
      final background = step == null ? t.soft : kFloorRamp[step];
      final ink = step == null
          ? t.muted
          : step >= 3
          ? Colors.white
          : const Color(0xFF1C1917);
      final value = row == null
          ? '—'
          : _measure == FloorMeasure.sales || _measure == FloorMeasure.perGuest
          ? money(_measure.of(row.total))
          : count(_measure.of(row.total));
      return Material(
        key: ValueKey('floor-${table.id}'),
        color: background,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: row == null ? null : () => _open(row.key, table.tableNumber),
          child: Container(
            width: 96,
            height: 90,
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  table.tableNumber,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: ink,
                  ),
                ),
                Text(
                  widget.meta[table.id]?.waiter ?? 'No waiter',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: ink),
                ),
                const Spacer(),
                MoneyText(
                  value,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final e in sections.entries) ...[
          Text(
            e.key.toUpperCase(),
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: t.subtle,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [for (final table in e.value) cell(table)],
          ),
          const SizedBox(height: 14),
        ],
        Row(
          children: [
            Text('Low ', style: TextStyle(fontSize: 11, color: t.muted)),
            for (final c in kFloorRamp)
              Container(width: 28, height: 10, color: c),
            Text(' High', style: TextStyle(fontSize: 11, color: t.muted)),
          ],
        ),
      ],
    );
  }
}
