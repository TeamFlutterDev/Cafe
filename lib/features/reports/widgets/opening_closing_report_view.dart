import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';

import '../../../core/access/access_guard.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/api_helper.dart';
import '../../../models/cash_register.dart';
import '../../../providers/cash_register_provider.dart';
import '../../../providers/providers.dart';
import '../../register/widgets/register_print_helper.dart';
import '../../register/widgets/z_report_slip_card.dart';
import 'bills_style.dart';
import 'package:cafe/core/widgets/money_text.dart';

enum RegisterReportRange {
  today('Today'),
  last7Days('Last 7 Days'),
  thisMonth('This Month'),
  all('All Sessions');

  const RegisterReportRange(this.label);
  final String label;
}

enum RegisterStatusFilter {
  all('Status: All'),
  matched('Matched (₹0)'),
  variance('Has Variance'),
  open('Currently Open');

  const RegisterStatusFilter(this.label);
  final String label;
}

/// Opening, Closing & Balance Reports view — shared by Cash Register and
/// Reports screens.
class OpeningClosingReportView extends ConsumerStatefulWidget {
  const OpeningClosingReportView({
    super.key,
    required this.companyId,
    this.onOpenRegisterTap,
  });

  final String companyId;
  final VoidCallback? onOpenRegisterTap;

  @override
  ConsumerState<OpeningClosingReportView> createState() =>
      _OpeningClosingReportViewState();
}

class _OpeningClosingReportViewState
    extends ConsumerState<OpeningClosingReportView> {
  RegisterReportRange _range = RegisterReportRange.last7Days;
  RegisterStatusFilter _status = RegisterStatusFilter.all;
  String? _selectedSessionId;
  bool _exportingExcel = false;
  bool _exportingPdf = false;

  List<CashRegisterSession> _filtered(List<CashRegisterSession> all) {
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    return all.where((s) {
      final d = s.openedAt.toLocal();
      final inRange = switch (_range) {
        RegisterReportRange.today => isSameCalendarDay(d, now),
        RegisterReportRange.last7Days => !d.isBefore(
          todayStart.subtract(const Duration(days: 6)),
        ),
        RegisterReportRange.thisMonth =>
          d.year == now.year && d.month == now.month,
        RegisterReportRange.all => true,
      };
      if (!inRange) return false;

      return switch (_status) {
        RegisterStatusFilter.all => true,
        RegisterStatusFilter.open => s.isOpen,
        RegisterStatusFilter.matched => s.isClosed && s.isVarianceZero,
        RegisterStatusFilter.variance => s.isClosed && !s.isVarianceZero,
      };
    }).toList();
  }

  Future<void> _exportExcel(List<CashRegisterSession> rows) async {
    if (_exportingExcel) return;
    setState(() => _exportingExcel = true);
    try {
      if (!await ensureAccess(context, 'rep.export') || !mounted) return;
      final msg = await exportRegisterLedgerExcel(
        sessions: rows,
        rangeSlug: _range.name,
      ).timeout(const Duration(seconds: 25));
      if (mounted) AppFeedback.success(context, msg);
    } catch (e) {
      if (mounted) {
        AppFeedback.toast(
          context,
          'Export failed: ${friendlyApiError(e)}',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _exportingExcel = false);
    }
  }

  Future<void> _exportPdf(
    List<CashRegisterSession> rows,
    String companyName,
  ) async {
    if (_exportingPdf) return;
    setState(() => _exportingPdf = true);
    try {
      if (!await ensureAccess(context, 'rep.export') || !mounted) return;
      final bytes = await buildRegisterLedgerPdf(
        sessions: rows,
        companyName: companyName,
        rangeLabel: _range.label,
      ).timeout(const Duration(seconds: 25));
      await Printing.layoutPdf(
        name: 'Opening_Closing_Report.pdf',
        onLayout: (_) async => bytes,
      ).timeout(const Duration(seconds: 30));
    } catch (e) {
      if (mounted) {
        AppFeedback.toast(
          context,
          'Export failed: ${friendlyApiError(e)}',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _exportingPdf = false);
    }
  }

  void _openInspector(CashRegisterSession session, String companyName) {
    setState(() => _selectedSessionId = session.id);
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close inspector',
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (ctx, _, _) {
        final wide = MediaQuery.sizeOf(ctx).width >= 600;
        final sheet = _RegisterInspectorSheet(
          session: session,
          companyName: companyName,
        );
        if (!wide) {
          return Align(
            alignment: Alignment.bottomCenter,
            child: Material(
              color: Colors.transparent,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(ctx).height * 0.88,
                ),
                child: sheet,
              ),
            ),
          );
        }
        return Align(
          alignment: Alignment.centerRight,
          child: Material(
            color: Colors.transparent,
            child: SizedBox(width: 440, height: double.infinity, child: sheet),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = BillsTokens.of(context);
    final regState = ref.watch(cashRegisterProvider(widget.companyId));
    final company = ref.watch(companyProvider(widget.companyId)).value;
    final companyName = company?.companyName ?? 'RasaBhojan Cafe';

    final allSessions = regState.reportSessions;
    final rows = _filtered(allSessions);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildFilterBar(t, rows, companyName),
        const SizedBox(height: 16),
        if (regState.isLoading)
          const Padding(
            padding: EdgeInsets.all(48),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (rows.isEmpty)
          _buildEmptyState(t, hasAny: allSessions.isNotEmpty)
        else ...[
          _buildKpiStrip(t, rows),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, c) {
              final bridge = _buildBalanceBridge(t, rows);
              final split = _buildCollectionSplit(t, rows);
              if (c.maxWidth >= 900) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: bridge),
                    const SizedBox(width: 16),
                    Expanded(child: split),
                  ],
                );
              }
              return Column(
                children: [bridge, const SizedBox(height: 16), split],
              );
            },
          ),
          const SizedBox(height: 16),
          _buildLedgerCard(t, rows, companyName),
        ],
      ],
    );
  }

  Widget _buildFilterBar(
    BillsTokens t,
    List<CashRegisterSession> rows,
    String companyName,
  ) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: WrapAlignment.spaceBetween,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final r in RegisterReportRange.values)
              ChoiceChip(
                label: Text(r.label),
                selected: _range == r,
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
                selectedColor: t.ink,
                labelStyle: t.body(
                  12,
                  weight: FontWeight.w700,
                  color: _range == r ? t.bg : t.muted,
                ),
                backgroundColor: t.soft,
                side: BorderSide(color: _range == r ? t.ink : t.border),
                onSelected: (_) => setState(() => _range = r),
              ),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: t.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: t.borderStrong),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<RegisterStatusFilter>(
                  value: _status,
                  isDense: true,
                  dropdownColor: t.surface,
                  style: t.body(12.5, weight: FontWeight.w600),
                  items: [
                    for (final s in RegisterStatusFilter.values)
                      DropdownMenuItem(value: s, child: Text(s.label)),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _status = v);
                  },
                ),
              ),
            ),
            OutlinedButton.icon(
              onPressed: (rows.isEmpty || _exportingExcel)
                  ? null
                  : () => _exportExcel(rows),
              icon: _exportingExcel
                  ? SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2, color: t.ink),
                    )
                  : const Icon(Icons.download_rounded, size: 16),
              label: const Text('Excel'),
              style: OutlinedButton.styleFrom(
                foregroundColor: t.ink,
                side: BorderSide(color: t.borderStrong),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                visualDensity: VisualDensity.compact,
              ),
            ),
            OutlinedButton.icon(
              onPressed: (rows.isEmpty || _exportingPdf)
                  ? null
                  : () => _exportPdf(rows, companyName),
              icon: _exportingPdf
                  ? SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2, color: t.ink),
                    )
                  : const Icon(Icons.picture_as_pdf_rounded, size: 16),
              label: const Text('PDF'),
              style: OutlinedButton.styleFrom(
                foregroundColor: t.ink,
                side: BorderSide(color: t.borderStrong),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                visualDensity: VisualDensity.compact,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildEmptyState(BillsTokens t, {required bool hasAny}) {
    return Container(
      padding: const EdgeInsets.all(36),
      decoration: t.cardDecoration(),
      child: Column(
        children: [
          Icon(Icons.point_of_sale_rounded, size: 42, color: t.subtle),
          const SizedBox(height: 10),
          Text(
            hasAny
                ? 'No register sessions match this filter.'
                : 'No Opening or Closing records yet.',
            style: t.heading(16),
          ),
          const SizedBox(height: 4),
          Text(
            hasAny
                ? 'Try switching to "All Sessions" or clearing the status filter.'
                : 'Open your first register shift to track opening float, petty cash, handover, and variance.',
            textAlign: TextAlign.center,
            style: t.body(13, color: t.muted),
          ),
          if (!hasAny && widget.onOpenRegisterTap != null) ...[
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: widget.onOpenRegisterTap,
              icon: const Icon(Icons.lock_open_rounded, size: 18),
              label: const Text('Open First Register'),
              style: ElevatedButton.styleFrom(
                backgroundColor: t.brand,
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildKpiStrip(BillsTokens t, List<CashRegisterSession> rows) {
    final totalSales = rows.fold(0.0, (s, r) => s + r.totalSales);
    final totalCash = rows.fold(0.0, (s, r) => s + r.cashSales);
    final totalUpi = rows.fold(0.0, (s, r) => s + r.upiSales);
    final totalCard = rows.fold(0.0, (s, r) => s + r.cardSales);
    final avgOpen = rows.isEmpty
        ? 0.0
        : rows.fold(0.0, (s, r) => s + r.openingFloat) / rows.length;
    final totalPetty = rows.fold(0.0, (s, r) => s + r.totalPettyOut);
    final totalTopUps = rows.fold(0.0, (s, r) => s + r.totalCashIn);
    final totalHandover = rows.fold(
      0.0,
      (s, r) => s + r.totalSafeDrop + r.handoverAmount,
    );
    final closed = rows.where((r) => r.isClosed).toList();
    final netVar = closed.fold(0.0, (s, r) => s + r.variance);
    final matchedCount = closed.where((r) => r.isVarianceZero).length;
    final varCount = closed.length - matchedCount;

    final hero = Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: t.isDark ? const Color(0xFF2B1F1A) : const Color(0xFF1C1917),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: t.isDark ? t.brand : const Color(0xFF1C1917),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'TOTAL PERIOD SALES',
            style: t.body(11, weight: FontWeight.w700, color: const Color(0xFFD6D3D1)),
          ),
          const SizedBox(height: 6),
          MoneyText(
            formatInr(totalSales),
            style: t.heading(26, weight: FontWeight.w800, color: Colors.white),
          ),
          const SizedBox(height: 4),
          MoneyText(
            'Cash ${formatInr(totalCash)} · UPI ${formatInr(totalUpi)} · Card ${formatInr(totalCard)}',
            style: t.body(11.5, color: const Color(0xFFA8A29E)),
          ),
        ],
      ),
    );

    final smallCards = [
      _KpiTile(
        t: t,
        label: 'OPENING FLOAT AVG',
        value: formatInr(avgOpen),
        sub: '${rows.length} register session${rows.length == 1 ? '' : 's'}',
      ),
      _KpiTile(
        t: t,
        label: 'NET PETTY CASH OUT',
        value: '-${formatInr(totalPetty)}',
        valueColor: t.danger,
        sub: '${formatInr(totalTopUps)} cash top-ups added',
      ),
      _KpiTile(
        t: t,
        label: 'TOTAL CASH HANDOVER',
        value: formatInr(totalHandover),
        valueColor: AppColors.accentTeal,
        sub: 'Safe drops + end-of-day deposits',
      ),
      _KpiTile(
        t: t,
        label: 'NET DRAWER VARIANCE',
        value: '${netVar > 0 ? '+' : ''}${formatInr(netVar)}',
        valueColor: netVar.abs() < 0.01 ? t.success : t.warning,
        sub: '$matchedCount matched · $varCount variance',
      ),
    ];

    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth >= 1060) {
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 13, child: hero),
                for (final card in smallCards) ...[
                  const SizedBox(width: 12),
                  Expanded(flex: 10, child: card),
                ],
              ],
            ),
          );
        }
        final cols = c.maxWidth >= 600 ? 2 : 1;
        final tileW = (c.maxWidth - 12 * (cols - 1)) / cols;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            hero,
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final card in smallCards)
                  SizedBox(width: tileW, child: card),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _buildBalanceBridge(BillsTokens t, List<CashRegisterSession> rows) {
    final totalOpen = rows.fold(0.0, (s, r) => s + r.openingFloat);
    final totalCash = rows.fold(0.0, (s, r) => s + r.cashSales);
    final totalIn = rows.fold(0.0, (s, r) => s + r.totalCashIn);
    final totalPetty = rows.fold(0.0, (s, r) => s + r.totalPettyOut);
    final totalDrops = rows.fold(0.0, (s, r) => s + r.totalSafeDrop);
    final totalClosing = rows.fold(
      0.0,
      (s, r) => s + (r.actualClosing ?? r.expectedDrawerCash),
    );
    final maxVal = [
      totalOpen,
      totalCash,
      totalIn,
      totalPetty,
      totalDrops,
      totalClosing,
      1.0,
    ].reduce(math.max);

    Widget bridgeRow(String label, double val, Color color, {String prefix = '', bool bold = false}) {
      final pct = (val / maxVal).clamp(0.04, 1.0);
      return Padding(
        padding: const EdgeInsets.only(bottom: 9),
        child: Row(
          children: [
            SizedBox(
              width: 130,
              child: Text(
                label,
                style: t.body(12.5, weight: bold ? FontWeight.w800 : FontWeight.w600),
              ),
            ),
            Expanded(
              child: Container(
                height: 20,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: t.soft,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: pct,
                  child: Container(
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(5),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 90,
              child: MoneyText(
                '$prefix${formatInr(val)}',
                textAlign: TextAlign.right,
                style: t.mono(
                  12.5,
                  weight: FontWeight.w700,
                  color: bold ? t.brand : (prefix.isEmpty ? t.ink : color),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: t.cardDecoration(radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Opening → Closing Cash Balance Bridge',
                  style: t.heading(15, weight: FontWeight.w800),
                ),
              ),
              _PillBadge(label: _range.label, bg: t.infoBg, fg: t.info, t: t),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            'Visual reconciliation of physical drawer cash from opening float to closing balance.',
            style: t.body(12, color: t.muted),
          ),
          const SizedBox(height: 14),
          bridgeRow('Opening Float', totalOpen, const Color(0xFF6366F1)),
          bridgeRow('+ Cash Sales', totalCash, t.success, prefix: '+'),
          bridgeRow('+ Cash Top-ups', totalIn, AppColors.accentTeal, prefix: '+'),
          bridgeRow('− Petty Cash Out', totalPetty, t.danger, prefix: '−'),
          bridgeRow('− Safe Drops', totalDrops, t.warning, prefix: '−'),
          Divider(color: t.borderStrong, height: 14),
          bridgeRow('Closing / Live Bal', totalClosing, t.brand, bold: true),
        ],
      ),
    );
  }

  Widget _buildCollectionSplit(BillsTokens t, List<CashRegisterSession> rows) {
    final total = rows.fold(0.0, (s, r) => s + r.totalSales);
    final upi = rows.fold(0.0, (s, r) => s + r.upiSales);
    final card = rows.fold(0.0, (s, r) => s + r.cardSales);
    final cash = rows.fold(0.0, (s, r) => s + r.cashSales);
    String pct(double v) => total <= 0 ? '0%' : '${(v / total * 100).toStringAsFixed(1)}%';

    final latestRetained = rows
        .where((r) => r.isClosed && r.retainedNext != null)
        .firstOrNull
        ?.retainedNext;

    Widget item(String title, String sub, String val, {Color? valColor, Color? bg}) =>
        Container(
          margin: const EdgeInsets.only(bottom: 9),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: bg ?? t.surface,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: t.border),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: t.body(12.5, weight: FontWeight.w700)),
                    MoneyText(sub, style: t.body(11.5, color: t.muted)),
                  ],
                ),
              ),
              MoneyText(
                val,
                style: t.mono(13.5, weight: FontWeight.w700, color: valColor ?? t.ink),
              ),
            ],
          ),
        );

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: t.cardDecoration(radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Collection Mode & Retained Balance',
                  style: t.heading(15, weight: FontWeight.w800),
                ),
              ),
              _PillBadge(label: 'Drawer vs. Bank', bg: t.successBg, fg: t.success, t: t),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            'Separates non-cash digital receipts (UPI/Card) from physical drawer cash.',
            style: t.body(12, color: t.muted),
          ),
          const SizedBox(height: 14),
          item(
            'UPI / QR Settlements',
            'Direct to Bank • Not in Cash Drawer',
            '${formatInr(upi)} (${pct(upi)})',
          ),
          item(
            'Card / Split Receipts',
            'Merchant Terminal',
            '${formatInr(card)} (${pct(card)})',
          ),
          item(
            'Physical Cash Sales',
            'Tracked in Opening → Closing Ledger',
            '${formatInr(cash)} (${pct(cash)})',
            valColor: t.success,
          ),
          item(
            'Latest Retained Drawer Bal',
            'Auto-carries into next Opening Float',
            latestRetained == null ? 'Pending' : formatInr(latestRetained),
            valColor: t.brand,
            bg: t.tint,
          ),
        ],
      ),
    );
  }

  Widget _buildLedgerCard(
    BillsTokens t,
    List<CashRegisterSession> rows,
    String companyName,
  ) {
    final dFmt = DateFormat('dd MMM yyyy');
    final tFmt = DateFormat('hh:mm a');

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: t.cardDecoration(radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            runSpacing: 6,
            children: [
              Text(
                'Opening, Closing & Balance Ledger',
                style: t.heading(15, weight: FontWeight.w800),
              ),
              Text(
                'Tap any row to inspect Z-Report, denominations & petty cash logs',
                style: t.body(12, color: t.muted),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              showCheckboxColumn: false,
              columnSpacing: 18,
              horizontalMargin: 8,
              headingTextStyle: t.body(11, weight: FontWeight.w700, color: t.muted),
              columns: const [
                DataColumn(label: Text('DATE / REGISTER')),
                DataColumn(label: Text('STAFF (OPEN → CLOSE)')),
                DataColumn(label: Text('OPENING BAL'), numeric: true),
                DataColumn(label: Text('CASH SALES'), numeric: true),
                DataColumn(label: Text('UPI + CARD'), numeric: true),
                DataColumn(label: Text('CASH IN / OUT'), numeric: true),
                DataColumn(label: Text('EXPECTED BAL'), numeric: true),
                DataColumn(label: Text('ACTUAL CLOSING'), numeric: true),
                DataColumn(label: Text('VARIANCE'), numeric: true),
                DataColumn(label: Text('RETAINED NEXT'), numeric: true),
                DataColumn(label: Text('STATUS')),
              ],
              rows: [
                for (final r in rows)
                  DataRow(
                    selected: _selectedSessionId == r.id,
                    color: _selectedSessionId == r.id
                        ? WidgetStatePropertyAll(t.brandSoft)
                        : null,
                    onSelectChanged: (_) => _openInspector(r, companyName),
                    cells: [
                      DataCell(
                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              dFmt.format(r.openedAt.toLocal()),
                              style: t.body(12.5, weight: FontWeight.w700),
                            ),
                            Text(
                              '${r.registerNo} · ${r.shiftLabel.split('•').first.trim()}',
                              style: t.body(11, color: t.muted),
                            ),
                          ],
                        ),
                      ),
                      DataCell(
                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${r.openedBy} (${tFmt.format(r.openedAt.toLocal())})',
                              style: t.body(12),
                            ),
                            Text(
                              r.closedAt != null
                                  ? '→ ${r.closedBy ?? 'Staff'} (${tFmt.format(r.closedAt!.toLocal())})'
                                  : '→ Live',
                              style: t.body(11, color: t.muted),
                            ),
                          ],
                        ),
                      ),
                      DataCell(MoneyText(formatInr(r.openingFloat), style: t.mono(12.5))),
                      DataCell(
                        MoneyText(
                          '+${formatInr(r.cashSales)}',
                          style: t.mono(12.5, color: t.success),
                        ),
                      ),
                      DataCell(MoneyText(formatInr(r.digitalSales), style: t.mono(12.5))),
                      DataCell(
                        MoneyText(
                          '${r.netMovements >= 0 ? '+' : '−'}${formatInr(r.netMovements.abs())}',
                          style: t.mono(
                            12.5,
                            color: r.netMovements < 0
                                ? t.danger
                                : AppColors.accentTeal,
                          ),
                        ),
                      ),
                      DataCell(
                        MoneyText(formatInr(r.expectedDrawerCash), style: t.mono(12.5)),
                      ),
                      DataCell(
                        MoneyText(
                          r.actualClosing == null
                              ? 'Live'
                              : formatInr(r.actualClosing!),
                          style: t.mono(12.5, weight: FontWeight.w700),
                        ),
                      ),
                      DataCell(
                        r.isOpen
                            ? Text('—', style: t.mono(12, color: t.muted))
                            : _PillBadge(
                                label: r.isVarianceZero
                                    ? '₹0'
                                    : '${r.variance > 0 ? '+' : ''}${formatInr(r.variance)}',
                                bg: r.isVarianceZero
                                    ? t.successBg
                                    : (r.variance < 0 ? t.dangerBg : t.warningBg),
                                fg: r.isVarianceZero
                                    ? t.success
                                    : (r.variance < 0 ? t.danger : t.warning),
                                t: t,
                              ),
                      ),
                      DataCell(
                        MoneyText(
                          r.retainedNext == null
                              ? '—'
                              : formatInr(r.retainedNext!),
                          style: t.mono(12.5),
                        ),
                      ),
                      DataCell(
                        _PillBadge(
                          label: r.isOpen
                              ? 'Open Now'
                              : (r.isVarianceZero ? 'Matched' : 'Variance'),
                          bg: r.isOpen
                              ? t.infoBg
                              : (r.isVarianceZero ? t.successBg : t.warningBg),
                          fg: r.isOpen
                              ? t.info
                              : (r.isVarianceZero ? t.success : t.warning),
                          t: t,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _KpiTile extends StatelessWidget {
  const _KpiTile({
    required this.t,
    required this.label,
    required this.value,
    required this.sub,
    this.valueColor,
  });

  final BillsTokens t;
  final String label;
  final String value;
  final String sub;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: t.cardDecoration(radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: t.body(11, weight: FontWeight.w700, color: t.muted),
          ),
          const SizedBox(height: 6),
          MoneyText(
            value,
            style: t.heading(22, weight: FontWeight.w800, color: valueColor ?? t.ink),
          ),
          const SizedBox(height: 4),
          MoneyText(sub, style: t.body(11.5, color: t.muted)),
        ],
      ),
    );
  }
}

class _PillBadge extends StatelessWidget {
  const _PillBadge({
    required this.label,
    required this.bg,
    required this.fg,
    required this.t,
  });

  final String label;
  final Color bg;
  final Color fg;
  final BillsTokens t;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: t.body(11, weight: FontWeight.w700, color: fg),
      ),
    );
  }
}

class _RegisterInspectorSheet extends StatelessWidget {
  const _RegisterInspectorSheet({
    required this.session,
    required this.companyName,
  });

  final CashRegisterSession session;
  final String companyName;

  @override
  Widget build(BuildContext context) {
    final t = BillsTokens.of(context);
    final dFmt = DateFormat('dd MMM yyyy');

    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        border: Border(left: BorderSide(color: t.border)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 14),
            decoration: BoxDecoration(
              color: t.soft,
              border: Border(bottom: BorderSide(color: t.border)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${session.registerNo} · ${dFmt.format(session.openedAt.toLocal())}',
                        style: t.heading(16, weight: FontWeight.w800),
                      ),
                      Text(
                        '${session.shiftLabel} · ${session.openedBy}',
                        style: t.body(12, color: t.muted),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ZReportSlipCard(session: session, companyName: companyName),
                  if (session.movements.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text(
                      'CASH MOVEMENTS (${session.movements.length})',
                      style: t.body(11.5, weight: FontWeight.w800, color: t.muted),
                    ),
                    const SizedBox(height: 8),
                    for (final m in session.movements)
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: t.soft,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: t.border),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${m.kind.label} · ${m.note}',
                                    style: t.body(12.5, weight: FontWeight.w700),
                                  ),
                                  Text(
                                    '${DateFormat('hh:mm a').format(m.createdAt.toLocal())} · ${m.createdBy}',
                                    style: t.body(11, color: t.muted),
                                  ),
                                ],
                              ),
                            ),
                            MoneyText(
                              '${m.kind.isInflow ? '+' : '−'}${formatInr(m.amount)}',
                              style: t.mono(
                                13,
                                weight: FontWeight.w700,
                                color: m.kind.isInflow ? t.success : t.danger,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
            decoration: BoxDecoration(
              color: t.soft,
              border: Border(top: BorderSide(color: t.border)),
            ),
            child: Builder(
              builder: (_) {
                var printing = false;
                return StatefulBuilder(
                  builder: (sheetCtx, setLocal) {
                    return Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    ElevatedButton.icon(
                      onPressed: printing
                          ? null
                          : () async {
                              setLocal(() => printing = true);
                              try {
                                await printOrShareZReport(
                                  session: session,
                                  companyName: companyName,
                                ).timeout(const Duration(seconds: 30));
                              } catch (e) {
                                if (sheetCtx.mounted) {
                                  AppFeedback.toast(
                                    sheetCtx,
                                    'Could not print Z-Report: ${friendlyApiError(e)}',
                                    isError: true,
                                  );
                                }
                              } finally {
                                if (sheetCtx.mounted) setLocal(() => printing = false);
                              }
                            },
                      icon: printing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.print_rounded, size: 17),
                      label: Text(
                        printing ? 'Preparing...' : 'Print / Save Z-Report',
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: t.brand,
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ],
                );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
