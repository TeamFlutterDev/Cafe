import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../models/cash_register.dart';
import '../../reports/widgets/bills_style.dart';
import 'package:cafe/core/widgets/money_text.dart';

/// 80mm thermal paper preview of a register's Z-Report / Day-End Slip.
class ZReportSlipCard extends StatelessWidget {
  const ZReportSlipCard({
    super.key,
    required this.session,
    required this.companyName,
    this.liveActualCounted,
    this.liveRetainedNext,
  });

  final CashRegisterSession session;
  final String companyName;
  final double? liveActualCounted;
  final double? liveRetainedNext;

  @override
  Widget build(BuildContext context) {
    final t = BillsTokens.of(context);
    final actual =
        liveActualCounted ?? session.actualClosing ?? session.expectedDrawerCash;
    final retain = liveRetainedNext ?? session.retainedNext ?? 0.0;
    final variance = actual - session.expectedDrawerCash;
    final handover = (actual - retain).clamp(0.0, double.infinity);

    final openTime = DateFormat('hh:mm a').format(session.openedAt.toLocal());
    final closeLabel = session.closedAt != null
        ? '${session.closedBy ?? 'Staff'} (${DateFormat('hh:mm a').format(session.closedAt!.toLocal())})'
        : '${session.openedBy} (Live)';

    Widget row(String left, String right, {bool bold = false, Color? color}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: MoneyText(
                  left,
                  style: t.mono(
                    11.5,
                    weight: bold ? FontWeight.w700 : FontWeight.w500,
                    color: color ?? t.ink,
                  ),
                ),
              ),
              MoneyText(
                right,
                style: t.mono(
                  11.5,
                  weight: bold ? FontWeight.w700 : FontWeight.w500,
                  color: color ?? t.ink,
                ),
              ),
            ],
          ),
        );

    Widget dash() => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: LayoutBuilder(
        builder: (_, c) {
          final count = (c.maxWidth / 7).floor().clamp(10, 80);
          return Text(
            List.filled(count, '-').join(),
            maxLines: 1,
            overflow: TextOverflow.clip,
            style: t.mono(10, color: t.subtle),
          );
        },
      ),
    );

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
          decoration: BoxDecoration(
            color: t.receiptPaper,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: t.receiptEdge),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: t.isDark ? 0.32 : 0.06),
                blurRadius: 14,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                companyName.toUpperCase(),
                textAlign: TextAlign.center,
                style: t.mono(13.5, weight: FontWeight.w700),
              ),
              const SizedBox(height: 2),
              Text(
                'DAY CLOSE / Z-REPORT #${session.registerNo}',
                textAlign: TextAlign.center,
                style: t.mono(11, color: t.muted),
              ),
              Text(
                '${DateFormat('dd MMM yyyy').format(session.openedAt.toLocal())} • ${session.shiftLabel}',
                textAlign: TextAlign.center,
                style: t.mono(10.5, color: t.muted),
              ),
              dash(),
              row('Opened By', '${session.openedBy} ($openTime)'),
              row('Closed By', closeLabel),
              dash(),
              Text(
                'SALES SUMMARY (${session.billCount} BILLS)',
                style: t.mono(11, weight: FontWeight.w700),
              ),
              const SizedBox(height: 3),
              row('Cash Sales', formatInr(session.cashSales, decimals: 2)),
              row('UPI Sales', formatInr(session.upiSales, decimals: 2)),
              row('Card / Other', formatInr(session.cardSales, decimals: 2)),
              row(
                'TOTAL SALES',
                formatInr(session.totalSales, decimals: 2),
                bold: true,
              ),
              dash(),
              Text(
                'CASH DRAWER RECONCILIATION',
                style: t.mono(11, weight: FontWeight.w700),
              ),
              const SizedBox(height: 3),
              row('Opening Float', formatInr(session.openingFloat, decimals: 2)),
              row('+ Cash Sales', formatInr(session.cashSales, decimals: 2)),
              row('+ Cash In', formatInr(session.totalCashIn, decimals: 2)),
              row('− Petty Out', formatInr(session.totalPettyOut, decimals: 2)),
              row('− Safe Drops', formatInr(session.totalSafeDrop, decimals: 2)),
              row(
                'Expected Cash',
                formatInr(session.expectedDrawerCash, decimals: 2),
                bold: true,
              ),
              row(
                'Actual Counted',
                formatInr(actual, decimals: 2),
                bold: true,
              ),
              row(
                'Variance',
                '${variance > 0 ? '+' : ''}${formatInr(variance, decimals: 2)}',
                bold: true,
                color: variance.abs() < 0.01
                    ? t.success
                    : variance < 0
                        ? t.danger
                        : t.warning,
              ),
              dash(),
              row('Retained (Next Open)', formatInr(retain, decimals: 2)),
              row(
                'Handover / Deposit',
                formatInr(handover, decimals: 2),
                bold: true,
                color: t.brand,
              ),
              dash(),
              Text(
                'Manager Sign: ________________',
                textAlign: TextAlign.center,
                style: t.mono(10.5, color: t.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
