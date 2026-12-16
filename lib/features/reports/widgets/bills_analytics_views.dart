import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../../../providers/report_provider.dart';
import '../../orders/widgets/tables_style.dart';
import '../../pos/widgets/menu_timing_chip.dart';
import '../report_data.dart';
import 'bills_style.dart';
import 'report_widgets.dart';
import 'package:cafe/core/widgets/money_text.dart';

/// Sales Overview tab: insight banner, trend toggle chart, payment split donut,
/// hourly busy hours chart, and Tax & Audit Summary card.
class BillsOverviewTab extends StatefulWidget {
  const BillsOverviewTab({
    super.key,
    required this.state,
    required this.paymentInsight,
    required this.hourlyInsight,
  });

  final ReportState state;
  final String paymentInsight;
  final String hourlyInsight;

  @override
  State<BillsOverviewTab> createState() => _BillsOverviewTabState();
}

class _BillsOverviewTabState extends State<BillsOverviewTab> {
  String _metric = 'revenue';

  @override
  Widget build(BuildContext context) {
    final t = BillsTokens.of(context);
    final state = widget.state;
    final valid = state.validBills;

    final Map<int, double> hourlySales = {};
    for (final b in valid) {
      if (b.createdAt == null) continue;
      final h = b.createdAt!.toLocal().hour;
      hourlySales[h] = (hourlySales[h] ?? 0) + b.totalAmount;
    }

    final totalTax = valid.fold<double>(0, (s, b) => s + b.taxAmount);
    final totalDiscount = valid.fold<double>(0, (s, b) => s + b.discountAmount);
    final voidedTotal = state.bills
        .where((b) => b.isCancelled)
        .fold<double>(0, (s, b) => s + b.totalAmount);
    final aov = state.totalOrders > 0 ? state.totalRevenue / state.totalOrders : 0.0;

    final trendTitle = switch (state.filter) {
      ReportDateFilter.thisWeek => 'Payment Mode Trend',
      ReportDateFilter.weekComparison => 'Week-over-Week Comparison',
      ReportDateFilter.yearComparison => 'Year-over-Year Sales',
      _ => 'Sales Trend',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _InsightStrip(
          icon: Icons.lightbulb_outline_rounded,
          accent: t.brand,
          text: '${widget.paymentInsight} ${widget.hourlyInsight}',
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 920;

            final trendCard = _ChartCard(
              title: trendTitle,
              subtitle: 'Settled revenue & order flow across the selected period',
              trailing: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: t.soft,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: t.border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _MetricSwitchBtn(
                      label: 'Revenue (₹)',
                      active: _metric == 'revenue',
                      onTap: () => setState(() => _metric = 'revenue'),
                    ),
                    _MetricSwitchBtn(
                      label: 'Orders',
                      active: _metric == 'orders',
                      onTap: () => setState(() => _metric = 'orders'),
                    ),
                  ],
                ),
              ),
              height: 290,
              child: AnalysisChart(
                state: state,
                isDark: t.isDark,
                metric: _metric,
              ),
            );

            final paymentCard = _ChartCard(
              title: 'Payment Split',
              subtitle: 'Share of settled bills by tender',
              height: 290,
              child: PaymentSplitChart(
                cash: state.cashTotal,
                upi: state.upiTotal,
                card: state.cardTotal,
                isDark: t.isDark,
              ),
            );

            final hourlyCard = _ChartCard(
              title: 'Hourly Busy Hours',
              subtitle: 'Peak dining & takeaway throughput by hour',
              height: 260,
              child: HourlySalesChart(
                hourlySales: hourlySales,
                isDark: t.isDark,
              ),
            );

            final auditCard = _ChartCard(
              title: 'Tax & Audit Summary',
              subtitle: 'GST & reconciliation breakdown for this period',
              child: Column(
                children: [
                  _auditRow(t, 'Gross Settled Revenue', formatInr(state.totalRevenue, decimals: 2)),
                  _auditRow(t, 'Taxable Subtotal (Before GST)', formatInr(state.totalGrossAmount, decimals: 2)),
                  _auditRow(t, 'Total GST Collected (CGST + SGST)', formatInr(totalTax, decimals: 2)),
                  _auditRow(
                    t,
                    'Total Discounts Offered',
                    '-${formatInr(totalDiscount, decimals: 2)}',
                    valueColor: t.danger,
                  ),
                  _auditRow(
                    t,
                    'Voided / Cancelled Bills Value',
                    formatInr(voidedTotal, decimals: 2),
                    valueColor: t.muted,
                  ),
                  _auditRow(
                    t,
                    'Average Order Value (AOV)',
                    formatInr(aov, decimals: 2),
                    valueColor: t.brand,
                    isLast: true,
                  ),
                ],
              ),
            );

            if (!isWide) {
              return Column(
                children: [
                  trendCard,
                  const SizedBox(height: 14),
                  paymentCard,
                  const SizedBox(height: 14),
                  hourlyCard,
                  const SizedBox(height: 14),
                  auditCard,
                ],
              );
            }

            return Column(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 8, child: trendCard),
                    const SizedBox(width: 14),
                    Expanded(flex: 4, child: paymentCard),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: hourlyCard),
                    const SizedBox(width: 14),
                    Expanded(child: auditCard),
                  ],
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _auditRow(
    BillsTokens t,
    String label,
    String value, {
    Color? valueColor,
    bool isLast = false,
  }) {
    return Container(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 11, top: 2),
      margin: EdgeInsets.only(bottom: isLast ? 0 : 10),
      decoration: BoxDecoration(
        border: isLast ? null : Border(bottom: BorderSide(color: t.border)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: Text(label, style: t.body(13, color: t.muted))),
          const SizedBox(width: 12),
          MoneyText(
            value,
            style: t.body(
              13,
              weight: FontWeight.w700,
              color: valueColor ?? t.ink,
              tabular: true,
            ),
          ),
        ],
      ),
    );
  }
}

/// Item & Table Insights tab: Category breakdown, Top Selling Items, Table-wise
/// sales, and Cover-wise sales cards.
class BillsInsightsTab extends StatelessWidget {
  const BillsInsightsTab({
    super.key,
    required this.state,
    required this.categorySales,
    required this.itemQuantities,
    required this.itemRevenues,
    required this.hourlyInsight,
  });

  final ReportState state;
  final Map<String, double> categorySales;
  final Map<String, int> itemQuantities;
  final Map<String, double> itemRevenues;
  final String hourlyInsight;

  @override
  Widget build(BuildContext context) {
    final t = BillsTokens.of(context);
    final catColors = [
      t.brand,
      AppColors.accentTeal,
      t.info,
      t.warning,
      const Color(0xFFDB2777),
    ];

    final sortedCats = categorySales.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final totalCatRev = sortedCats.fold<double>(0, (s, e) => s + e.value);

    final sortedItems = itemRevenues.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final topItems = sortedItems.take(6).toList();
    final maxItemRev = topItems.isEmpty ? 1.0 : topItems.first.value;

    // Combine dine-in table sales + Takeaway so the full channel split is visible
    final tableEntries = <MapEntry<String, double>>[
      for (final e in state.tableSales.entries)
        MapEntry('Table ${e.key}', e.value),
    ];
    final takeawayTotal = state.validBills
        .where((b) => b.tableName == null || b.tableName!.isEmpty)
        .fold<double>(0, (s, b) => s + b.totalAmount);
    if (takeawayTotal > 0) {
      tableEntries.add(MapEntry('Takeaway', takeawayTotal));
    }
    tableEntries.sort((a, b) => b.value.compareTo(a.value));
    final maxTableRev = tableEntries.isEmpty ? 1.0 : tableEntries.first.value;

    final catCard = _ChartCard(
      title: 'Sales by Category',
      subtitle: 'Menu group contribution across valid bills',
      child: sortedCats.isEmpty
          ? _emptyMsg(t, 'No category sales data')
          : Column(
              children: [
                for (var i = 0; i < sortedCats.length; i++) ...[
                  _RankedBarRow(
                    dotColor: catColors[i % catColors.length],
                    label: sortedCats[i].key,
                    amount: formatInr(sortedCats[i].value),
                    meta:
                        '(${totalCatRev > 0 ? ((sortedCats[i].value / totalCatRev) * 100).round() : 0}%)',
                    fraction:
                        totalCatRev > 0 ? sortedCats[i].value / totalCatRev : 0,
                    barColor: catColors[i % catColors.length],
                  ),
                  if (i < sortedCats.length - 1) const SizedBox(height: 11),
                ],
              ],
            ),
    );

    final itemsCard = _ChartCard(
      title: 'Top Selling Items',
      subtitle: 'Ranked by item revenue & quantity sold',
      child: topItems.isEmpty
          ? _emptyMsg(t, 'No items sold in this period')
          : Column(
              children: [
                for (var i = 0; i < topItems.length; i++) ...[
                  _RankedBarRow(
                    rank: i + 1,
                    label: topItems[i].key,
                    amount: formatInr(topItems[i].value),
                    meta: '· ${itemQuantities[topItems[i].key] ?? 0} sold',
                    fraction: maxItemRev > 0 ? topItems[i].value / maxItemRev : 0,
                    barColor: t.brand,
                  ),
                  if (i < topItems.length - 1) const SizedBox(height: 11),
                ],
              ],
            ),
    );

    final tableCard = _ChartCard(
      title: 'Table-wise Sales',
      subtitle: 'Dine-in tables vs Takeaway counter',
      child: tableEntries.isEmpty
          ? _emptyMsg(t, 'No table sales data')
          : Column(
              children: [
                for (var i = 0; i < tableEntries.take(8).length; i++) ...[
                  _RankedBarRow(
                    label: tableEntries[i].key,
                    amount: formatInr(tableEntries[i].value),
                    fraction: maxTableRev > 0
                        ? tableEntries[i].value / maxTableRev
                        : 0,
                    barColor: t.info,
                  ),
                  if (i < tableEntries.take(8).length - 1)
                    const SizedBox(height: 11),
                ],
              ],
            ),
    );

    final covers = state.coverEntries;
    final coverCard = _ChartCard(
      title: 'Cover-wise Sales',
      subtitle: 'Split checks tracked per seat/cover',
      child: covers.isEmpty
          ? _emptyMsg(t, 'No cover-wise data for this period')
          : LayoutBuilder(
              builder: (context, constraints) {
                final cols = constraints.maxWidth >= 420 ? 2 : 1;
                return GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: covers.length,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: cols,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                    mainAxisExtent: 92,
                  ),
                  itemBuilder: (_, i) {
                    final entry = covers[i];
                    final coverNum = (entry['coverNumber'] as int?) ?? 1;
                    final color = TablesStyle.cover(coverNum);
                    final count = entry['billCount'] as int;
                    return Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: t.bg,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: t.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 9,
                                height: 9,
                                decoration: BoxDecoration(
                                  color: color,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  '${entry['tableLabel']} · ${entry['coverName']}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: t.body(11.5, weight: FontWeight.w700, color: color),
                                ),
                              ),
                            ],
                          ),
                          MoneyText(
                            formatInr(entry['total'] as num),
                            style: t.heading(18).copyWith(
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                          Text(
                            '$count settled ${count == 1 ? 'bill' : 'bills'}',
                            style: t.body(11, color: t.muted, tabular: true),
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
    );

    final outOfTiming = outOfTimingItemsFromBills(state.validBills);
    final maxOotRev = outOfTiming.isNotEmpty
        ? outOfTiming.map((e) => e.revenue).reduce((a, b) => a > b ? a : b)
        : 0.0;
    final ootCard = _ChartCard(
      title: 'Items Sold Outside Timing',
      subtitle: 'Dishes billed after or before their scheduled menu hours',
      trailing: const OutOfTimeBadge(compact: true),
      child: outOfTiming.isEmpty
          ? _emptyMsg(t, 'No out-of-timing sales in this period')
          : Column(
              children: [
                for (var i = 0; i < outOfTiming.length; i++) ...[
                  () {
                    final e = outOfTiming[i];
                    final q = e.qty == e.qty.roundToDouble()
                        ? e.qty.toInt().toString()
                        : e.qty.toStringAsFixed(1);
                    return _RankedBarRow(
                      rank: i + 1,
                      label: e.name,
                      amount: formatInr(e.revenue),
                      meta:
                          '· $q sold · ${e.billCount} ${e.billCount == 1 ? 'bill' : 'bills'}',
                      fraction: maxOotRev > 0 ? e.revenue / maxOotRev : 0,
                      barColor: const Color(0xFFD97706),
                    );
                  }(),
                  if (i < outOfTiming.length - 1) const SizedBox(height: 11),
                ],
              ],
            ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _InsightStrip(
          icon: Icons.query_builder_rounded,
          accent: AppColors.accentTeal,
          text: hourlyInsight,
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth < 860) {
              return Column(
                children: [
                  catCard,
                  const SizedBox(height: 14),
                  itemsCard,
                  const SizedBox(height: 14),
                  tableCard,
                  const SizedBox(height: 14),
                  coverCard,
                  const SizedBox(height: 14),
                  ootCard,
                ],
              );
            }
            return Column(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: catCard),
                    const SizedBox(width: 14),
                    Expanded(child: itemsCard),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: tableCard),
                    const SizedBox(width: 14),
                    Expanded(child: coverCard),
                  ],
                ),
                const SizedBox(height: 14),
                ootCard,
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _emptyMsg(BillsTokens t, String msg) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 24),
    child: Center(child: Text(msg, style: t.body(13, color: t.muted))),
  );
}

class _InsightStrip extends StatelessWidget {
  const _InsightStrip({
    required this.icon,
    required this.accent,
    required this.text,
  });

  final IconData icon;
  final Color accent;
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = BillsTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: t.cardDecoration(radius: 14),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: accent, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text, style: t.body(13, color: t.ink)),
          ),
        ],
      ),
    );
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({
    required this.title,
    required this.subtitle,
    required this.child,
    this.trailing,
    this.height,
  });

  final String title;
  final String subtitle;
  final Widget child;
  final Widget? trailing;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final t = BillsTokens.of(context);
    return Container(
      height: height,
      padding: const EdgeInsets.all(18),
      decoration: t.cardDecoration(radius: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: height == null ? MainAxisSize.min : MainAxisSize.max,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: t.body(15, weight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(subtitle, style: t.body(12, color: t.muted)),
                  ],
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 10), trailing!],
            ],
          ),
          const SizedBox(height: 16),
          if (height != null) Expanded(child: child) else child,
        ],
      ),
    );
  }
}

class _MetricSwitchBtn extends StatelessWidget {
  const _MetricSwitchBtn({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = BillsTokens.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: active ? t.brand : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: t.body(
            11.5,
            weight: FontWeight.w600,
            color: active ? (t.isDark ? Colors.black : Colors.white) : t.muted,
          ),
        ),
      ),
    );
  }
}

class _RankedBarRow extends StatelessWidget {
  const _RankedBarRow({
    required this.label,
    required this.amount,
    required this.fraction,
    required this.barColor,
    this.meta,
    this.dotColor,
    this.rank,
  });

  final String label;
  final String amount;
  final double fraction;
  final Color barColor;
  final String? meta;
  final Color? dotColor;
  final int? rank;

  @override
  Widget build(BuildContext context) {
    final t = BillsTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (rank != null) ...[
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: rank == 1 ? t.brandSoft : t.soft,
                  borderRadius: BorderRadius.circular(6),
                ),
                alignment: Alignment.center,
                child: Text(
                  '$rank',
                  style: t.body(
                    11,
                    weight: FontWeight.w700,
                    color: rank == 1 ? t.brand : t.muted,
                    tabular: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
            ] else if (dotColor != null) ...[
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.body(13, weight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 8),
            MoneyText(
              amount,
              style: t.body(13, weight: FontWeight.w700, tabular: true),
            ),
            if (meta != null) ...[
              const SizedBox(width: 5),
              Text(meta!, style: t.body(12, color: t.muted, tabular: true)),
            ],
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: fraction.clamp(0.0, 1.0),
            minHeight: 5,
            backgroundColor: t.soft,
            valueColor: AlwaysStoppedAnimation<Color>(barColor),
          ),
        ),
      ],
    );
  }
}
