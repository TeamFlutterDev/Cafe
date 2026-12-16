import 'package:flutter/material.dart';
import '../../../providers/report_provider.dart';
import 'bills_style.dart';
import 'package:cafe/core/widgets/money_text.dart';

/// Four-card executive KPI strip for Bills & History.
class BillsKpiStrip extends StatelessWidget {
  const BillsKpiStrip({
    super.key,
    required this.state,
    required this.isWide,
  });

  final ReportState state;
  final bool isWide;

  @override
  Widget build(BuildContext context) {
    final t = BillsTokens.of(context);
    final valid = state.validBills;
    final cancelledCount = state.bills.length - valid.length;
    final totalRevenue = state.totalRevenue;
    final totalOrders = state.totalOrders;
    final aov = totalOrders > 0 ? totalRevenue / totalOrders : 0.0;
    final totalTax = valid.fold<double>(0, (s, b) => s + b.taxAmount);
    final totalDiscount = valid.fold<double>(0, (s, b) => s + b.discountAmount);

    final cashTotal = state.cashTotal;
    final upiTotal = state.upiTotal;
    final cardTotal = state.cardTotal;
    final digitalTotal = upiTotal + cardTotal;

    final cashPct = totalRevenue > 0 ? (cashTotal / totalRevenue) : 0.0;
    final upiPct = totalRevenue > 0 ? (upiTotal / totalRevenue) : 0.0;
    final cardPct = totalRevenue > 0 ? (cardTotal / totalRevenue) : 0.0;
    final digitalPct = totalRevenue > 0 ? (digitalTotal / totalRevenue) : 0.0;

    String? revenueTrend;
    bool revenueUp = true;
    if (state.comparisonBills.isNotEmpty) {
      final prevRevenue = state.comparisonBills
          .where((b) => !b.isCancelled)
          .fold<double>(0, (s, b) => s + b.totalAmount);
      if (prevRevenue > 0) {
        final pct = ((totalRevenue - prevRevenue) / prevRevenue) * 100;
        revenueUp = pct >= 0;
        revenueTrend = '${pct >= 0 ? '↑ +' : '↓ '}${pct.toStringAsFixed(1)}%';
      }
    }

    final cards = [
      _KpiCard(
        label: 'Net Revenue',
        value: formatInr(totalRevenue),
        icon: Icons.currency_rupee_rounded,
        iconBg: t.brandSoft,
        iconColor: t.brand,
        chipText: revenueTrend,
        chipBg: revenueUp ? t.successBg : t.dangerBg,
        chipColor: revenueUp ? t.success : t.danger,
        footer:
            'Tax ${formatInr(totalTax)} · Discount -${formatInr(totalDiscount)}',
      ),
      _KpiCard(
        label: 'Processed Bills',
        value: '$totalOrders',
        icon: Icons.receipt_long_rounded,
        iconBg: t.infoBg,
        iconColor: t.info,
        chipText: '$cancelledCount cancelled',
        chipBg: t.soft,
        chipColor: t.muted,
        footer: 'Avg. Ticket Value: ${formatInr(aov)}',
      ),
      _KpiCard(
        label: 'Cash Drawer',
        value: formatInr(cashTotal),
        icon: Icons.payments_outlined,
        iconBg: t.successBg,
        iconColor: t.success,
        chipText: '${(cashPct * 100).round()}%',
        chipBg: t.soft,
        chipColor: t.muted,
        segments: [(cashPct, t.success)],
      ),
      _KpiCard(
        label: 'Digital (UPI + Card)',
        value: formatInr(digitalTotal),
        icon: Icons.qr_code_2_rounded,
        iconBg: t.warningBg,
        iconColor: t.warning,
        chipText: '${(digitalPct * 100).round()}%',
        chipBg: t.soft,
        chipColor: t.muted,
        segments: [(upiPct, t.info), (cardPct, t.warning)],
        footer: 'UPI ${formatInr(upiTotal)} · Card ${formatInr(cardTotal)}',
      ),
    ];

    if (isWide) {
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < cards.length; i++) ...[
              Expanded(child: cards[i]),
              if (i < cards.length - 1) const SizedBox(width: 12),
            ],
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 560) {
          return SizedBox(
            height: 140,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: cards.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (_, i) => SizedBox(
                width: 222,
                child: cards[i],
              ),
            ),
          );
        }

        return Column(
          children: [
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: cards[0]),
                  const SizedBox(width: 10),
                  Expanded(child: cards[1]),
                ],
              ),
            ),
            const SizedBox(height: 10),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: cards[2]),
                  const SizedBox(width: 10),
                  Expanded(child: cards[3]),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    this.chipText,
    this.chipBg,
    this.chipColor,
    this.segments = const [],
    this.footer,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final String? chipText;
  final Color? chipBg;
  final Color? chipColor;
  final List<(double, Color)> segments;
  final String? footer;

  @override
  Widget build(BuildContext context) {
    final t = BillsTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      decoration: t.cardDecoration(radius: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.body(12, weight: FontWeight.w600, color: t.muted),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 17, color: iconColor),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              MoneyText(
                value,
                fit: true,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.heading(24).copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (chipText != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: chipBg ?? t.soft,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    chipText!,
                    style: t.body(
                      11,
                      weight: FontWeight.w700,
                      color: chipColor ?? t.muted,
                      tabular: true,
                    ),
                  ),
                ),
            ],
          ),
          if (segments.isNotEmpty) ...[
            const SizedBox(height: 10),
            _SegmentedBar(segments: segments, trackColor: t.soft),
          ],
          if (footer != null) ...[
            const SizedBox(height: 8),
            MoneyText(
              footer!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.body(11.5, color: t.muted, tabular: true),
            ),
          ],
        ],
      ),
    );
  }
}

class _SegmentedBar extends StatelessWidget {
  const _SegmentedBar({required this.segments, required this.trackColor});

  final List<(double, Color)> segments;
  final Color trackColor;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: Container(
        height: 5,
        color: trackColor,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final maxW = constraints.maxWidth;
            return Row(
              children: [
                for (final (fraction, color) in segments)
                  if (fraction > 0)
                    Container(
                      width: (maxW * fraction.clamp(0.0, 1.0)),
                      color: color,
                    ),
              ],
            );
          },
        ),
      ),
    );
  }
}
