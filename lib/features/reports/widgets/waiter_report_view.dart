import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../models/sales_report.dart';
import '../report_data.dart';
import 'bills_style.dart';
import 'sales_report_parts.dart';
import 'package:cafe/core/widgets/money_text.dart';

enum _Measure { sales, guests, perGuest }

class WaiterReportView extends StatefulWidget {
  const WaiterReportView({
    super.key,
    required this.bills,
    required this.range,
    required this.colorOf,
    required this.hidden,
    required this.onToggleSeries,
  });

  final List<ReportBill> bills;
  final ReportRange range;
  final Color Function(String waiterKey) colorOf;

  /// Waiters hidden on the trend chart (also left out of the printout).
  final Set<String> hidden;
  final ValueChanged<String> onToggleSeries;

  @override
  State<WaiterReportView> createState() => _WaiterReportViewState();
}

class _WaiterReportViewState extends State<WaiterReportView> {
  _Measure _bar = _Measure.sales;
  bool _trendGuests = false;

  void _open(ReportRow row) => showReportBills(
    context,
    title: '${row.name} — bills',
    bills: widget.bills.where((b) => b.waiterKey == row.key).toList(),
    byWaiter: true,
  );

  Widget _dot(String key) => Container(
    width: 9,
    height: 9,
    decoration: BoxDecoration(
      color: widget.colorOf(key),
      shape: BoxShape.circle,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final rows = groupByWaiter(widget.bills);
    final grand = summarise(widget.bills).sales;
    final chart = ReportCard(
      title: 'By waiter',
      trailing: ChipPicker<_Measure>(
        options: const {
          _Measure.sales: 'Sales',
          _Measure.guests: 'Guests',
          _Measure.perGuest: 'Avg / guest',
        },
        selected: _bar,
        onSelected: (m) => setState(() => _bar = m),
      ),
      child: _bars(context, rows),
    );
    final table = ReportCard(
      title: 'Waiter summary',
      subtitle: 'tap a column to sort · tap a row for bills',
      child: SummaryTable(
        columns: waiterColumns(grand),
        rows: rows,
        total: totalRow(widget.bills),
        initialSort: 4,
        onTap: _open,
        leading: (r) => _dot(r.key),
      ),
    );
    return LayoutBuilder(
      builder: (context, c) => Column(
        children: [
          if (c.maxWidth >= 1450)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 4, child: chart),
                const SizedBox(width: 16),
                Expanded(flex: 5, child: table),
              ],
            )
          else ...[
            chart,
            const SizedBox(height: 16),
            table,
          ],
          const SizedBox(height: 16),
          _trend(context),
        ],
      ),
    );
  }

  Widget _bars(BuildContext context, List<ReportRow> rows) {
    final t = BillsTokens.of(context);
    double value(ReportRow r) => switch (_bar) {
      _Measure.sales => r.total.sales,
      _Measure.guests => r.total.guests.toDouble(),
      _Measure.perGuest => r.total.perGuest,
    };
    final sorted = [...rows]
      ..sort((a, b) {
        final aNone = a.key == noWaiterKey, bNone = b.key == noWaiterKey;
        if (aNone != bNone) return aNone ? 1 : -1;
        return value(b).compareTo(value(a));
      });
    final max = rows.fold<double>(0, (m, r) => math.max(m, value(r)));
    return Column(
      children: [
        for (final r in sorted)
          Tooltip(
            message:
                '${r.name}\nSales ${money(r.total.sales)} · Bills ${r.total.bills}'
                ' · Guests ${r.total.guests}',
            child: InkWell(
              onTap: () => _open(r),
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    SizedBox(
                      width: 92,
                      child: Text(
                        r.name,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: r.key == noWaiterKey ? t.muted : t.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: max == 0
                              ? 0
                              : math.max(0.01, value(r) / max),
                          child: Container(
                            height: 18,
                            decoration: BoxDecoration(
                              color: widget.colorOf(r.key),
                              borderRadius: const BorderRadius.horizontal(
                                right: Radius.circular(4),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 76,
                      child: MoneyText(
                        _bar == _Measure.guests
                            ? count(value(r))
                            : money(value(r)),
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: t.ink,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _trend(BuildContext context) {
    final t = BillsTokens.of(context);
    final data = buildTrend(widget.bills, widget.range);
    final visible = data.series
        .where((s) => !widget.hidden.contains(s.key))
        .toList();
    List<double> values(TrendSeries s) => _trendGuests ? s.guests : s.sales;
    String label(int i) {
      final b = data.buckets[i];
      return data.hourly
          ? DateFormat('h a').format(DateTime(2000, 1, 1, b.hour!))
          : DateFormat('d MMM').format(b.day);
    }

    String format(double v) => _trendGuests ? count(v) : shortMoney(v);
    final top = niceMax(
      visible.expand(values).fold<double>(0, (m, v) => math.max(m, v)),
    );
    final axis = TextStyle(fontSize: 10, color: t.subtle);

    return ReportCard(
      title:
          '${data.hourly ? 'Hour-by-hour' : 'Day-by-day'} '
          '${_trendGuests ? 'guests' : 'sales'} by waiter',
      subtitle: 'tap a name to hide / show it',
      trailing: ChipPicker<bool>(
        options: const {false: 'Sales', true: 'Guests'},
        selected: _trendGuests,
        onSelected: (v) => setState(() => _trendGuests = v),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final s in data.series)
                FilterChip(
                  label: Text(s.name),
                  avatar: _dot(s.key),
                  showCheckmark: false,
                  visualDensity: VisualDensity.compact,
                  selected: !widget.hidden.contains(s.key),
                  onSelected: (_) => widget.onToggleSeries(s.key),
                ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 260,
            child: visible.isEmpty || data.buckets.isEmpty
                ? Center(
                    child: Text(
                      'Nothing to show.',
                      style: TextStyle(color: t.muted),
                    ),
                  )
                : LineChart(
                    LineChartData(
                      minY: 0,
                      maxY: top,
                      lineBarsData: [
                        for (final s in visible)
                          LineChartBarData(
                            spots: [
                              for (var i = 0; i < data.buckets.length; i++)
                                FlSpot(i.toDouble(), values(s)[i]),
                            ],
                            color: widget.colorOf(s.key),
                            barWidth: 2,
                            dashArray: s.key == noWaiterKey ? [5, 4] : null,
                            // One bucket has no line to draw, so show a point.
                            dotData: FlDotData(show: data.buckets.length == 1),
                          ),
                      ],
                      borderData: FlBorderData(show: false),
                      gridData: FlGridData(
                        drawVerticalLine: false,
                        horizontalInterval: top / 4,
                      ),
                      titlesData: FlTitlesData(
                        topTitles: const AxisTitles(),
                        rightTitles: const AxisTitles(),
                        leftTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 52,
                            interval: top / 4,
                            getTitlesWidget: (v, meta) => SideTitleWidget(
                              meta: meta,
                              child: MoneyText(format(v), style: axis),
                            ),
                          ),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 26,
                            interval: math.max(
                              1,
                              (data.buckets.length / 6).ceilToDouble(),
                            ),
                            getTitlesWidget: (v, meta) {
                              final i = v.round();
                              if (i != v || i < 0 || i >= data.buckets.length) {
                                return const SizedBox.shrink();
                              }
                              return SideTitleWidget(
                                meta: meta,
                                child: MoneyText(label(i), style: axis),
                              );
                            },
                          ),
                        ),
                      ),
                      lineTouchData: LineTouchData(
                        touchTooltipData: LineTouchTooltipData(
                          fitInsideHorizontally: true,
                          fitInsideVertically: true,
                          getTooltipColor: (_) => const Color(0xFF1C1917),
                          getTooltipItems: (spots) => [
                            for (var i = 0; i < spots.length; i++)
                              LineTooltipItem(
                                '${i == 0 ? '${label(spots[i].x.round())}\n' : ''}'
                                '${visible[spots[i].barIndex].name}: '
                                '${_trendGuests ? count(spots[i].y) : money(spots[i].y)}',
                                const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
