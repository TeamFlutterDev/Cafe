import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../../core/utils/first_letter_caps_formatter.dart';
import '../../../../../core/widgets/window_class.dart';
import '../../../../../models/inventory_models.dart';
import '../stock_style.dart';
import 'package:cafe/core/widgets/money_text.dart';

/// Tab 6: Day-End Blind Audit — toggleable Blind Mode (hides system theoretical
/// until staff enters physical counts) and clean resettable reconciliation summary.
class DayEndAuditTab extends StatefulWidget {
  const DayEndAuditTab({
    super.key,
    required this.items,
    required this.onReconcile,
  });

  final List<MaterialInventoryItem> items;
  final Future<void> Function(
    List<({MaterialInventoryItem item, double actual, double theoretical, double variance, String reason})>
        variances,
  ) onReconcile;

  @override
  State<DayEndAuditTab> createState() => _DayEndAuditTabState();
}

class _DayEndAuditTabState extends State<DayEndAuditTab> {
  bool _blindMode = true;
  bool _submitting = false;
  final Map<String, TextEditingController> _countCtrls = {};
  final Map<String, TextEditingController> _reasonCtrls = {};
  List<({MaterialInventoryItem item, double actual, double theoretical, double variance, String reason})>?
      _submittedSummary;

  @override
  void dispose() {
    for (final c in _countCtrls.values) {
      c.dispose();
    }
    for (final c in _reasonCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _countCtrl(String id) =>
      _countCtrls.putIfAbsent(id, TextEditingController.new);

  TextEditingController _reasonCtrl(String id) =>
      _reasonCtrls.putIfAbsent(id, TextEditingController.new);

  void _demoFillRealistic() {
    for (var i = 0; i < widget.items.length; i++) {
      final item = widget.items[i];
      final theo = item.currentStock;
      final val = i == 0
          ? (theo - 320).clamp(0.0, double.infinity)
          : (i == 2 ? (theo - 65).clamp(0.0, double.infinity) : theo);
      _countCtrl(item.material.id).text = fmtRawInputNum(val);
      if (i == 0) {
        _reasonCtrl(item.material.id).text = 'Heavy rush free-pour variance';
      } else if (i == 2) {
        _reasonCtrl(item.material.id).text = 'Grinder calibration waste';
      }
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final t = StockTokens.of(context);
    final isCompact = context.windowClass == WindowClass.compact;

    if (widget.items.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(32),
        decoration: t.cardDecoration(),
        child: Center(
          child: Text(
            'Add raw materials first to run a day-end physical audit.',
            style: t.body(13, color: t.muted),
          ),
        ),
      );
    }

    if (_submittedSummary != null) {
      return _buildSummaryCard(t, _submittedSummary!);
    }

    final pending = <({
      MaterialInventoryItem item,
      double actual,
      double theoretical,
      double variance,
      String reason,
    })>[];
    double netCost = 0;

    for (final item in widget.items) {
      final raw = _countCtrl(item.material.id).text.trim();
      final actual = raw.isEmpty ? null : double.tryParse(raw);
      if (actual != null) {
        final variance = actual - item.currentStock;
        if (variance.abs() > 0.0001) {
          final reason = _reasonCtrl(item.material.id).text.trim();
          netCost += variance * item.material.costPerUnit;
          pending.add((
            item: item,
            actual: actual,
            theoretical: item.currentStock,
            variance: variance,
            reason: reason.isEmpty ? 'Day-end physical count' : reason,
          ));
        }
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StockBanner(
          tone: StockBannerTone.info,
          message: Text.rich(
            TextSpan(
              style: t.body(12.5, color: t.ink),
              children: const [
                TextSpan(
                  text: 'Real-World Flow — Blind Physical Count: ',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                TextSpan(
                  text:
                      'Pre-filling Actual with Theoretical encourages rubber-stamping. Keep Blind Mode ON to hide theoretical until staff count shelves.',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Container(
          decoration: t.cardDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StockCardHeader(
                title: 'End-of-Day Physical Stock Audit',
                subtitle:
                    'Count shelves in base units · Mandatory note on >5% variance',
                trailing: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    StockButton(
                      label: _blindMode
                          ? '🙈 Blind Mode: ON (Hidden)'
                          : '👁️ Blind Mode: OFF (Shown)',
                      compact: true,
                      onPressed: () => setState(() => _blindMode = !_blindMode),
                    ),
                    StockButton(
                      label: 'Demo Realistic Counts',
                      compact: true,
                      onPressed: _demoFillRealistic,
                    ),
                  ],
                ),
              ),
              if (isCompact)
                _buildCompactList(t)
              else
                _buildTable(t),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                decoration: BoxDecoration(
                  color: t.elevated,
                  border: Border(top: BorderSide(color: t.border)),
                  borderRadius:
                      const BorderRadius.vertical(bottom: Radius.circular(18)),
                ),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    MoneyText(
                      pending.isEmpty
                          ? 'Enter physical counts to reconcile day-end variances.'
                          : '${pending.length} variance(s) ready • Net Audit Impact: ${netCost >= 0 ? '+' : '−'}₹${netCost.abs().toStringAsFixed(2)}',
                      style: t.body(12.5, weight: FontWeight.w600),
                    ),
                    StockButton(
                      label: _submitting
                          ? 'Reconciling…'
                          : '✓ Reconcile & Close Day Audit',
                      variant: StockButtonVariant.primary,
                      onPressed: _submitting || pending.isEmpty
                          ? null
                          : () async {
                              setState(() => _submitting = true);
                              try {
                                await widget.onReconcile(pending);
                                if (mounted) {
                                  setState(() => _submittedSummary = pending);
                                }
                              } finally {
                                if (mounted) setState(() => _submitting = false);
                              }
                            },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTable(StockTokens t) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 820),
        child: DataTable(
          columnSpacing: 20,
          horizontalMargin: 16,
          headingRowHeight: 40,
          dataRowMinHeight: 54,
          dataRowMaxHeight: 62,
          headingRowColor: WidgetStateProperty.all(t.elevated),
          columns: [
            DataColumn(label: _th(t, 'MATERIAL & ZONE')),
            DataColumn(label: _th(t, 'SYSTEM THEORETICAL'), numeric: true),
            DataColumn(label: _th(t, 'PHYSICAL ACTUAL COUNT'), numeric: true),
            DataColumn(label: _th(t, 'VARIANCE & %'), numeric: true),
            DataColumn(label: _th(t, '₹ IMPACT'), numeric: true),
            DataColumn(label: _th(t, 'VARIANCE REASON')),
          ],
          rows: widget.items.map((item) {
            final m = item.material;
            final cCtrl = _countCtrl(m.id);
            final rCtrl = _reasonCtrl(m.id);
            final actual = double.tryParse(cCtrl.text.trim());
            final hasVal = actual != null;
            final variance = hasVal ? actual - item.currentStock : 0.0;
            final pct = (hasVal && item.currentStock > 0)
                ? (variance / item.currentStock) * 100
                : 0.0;
            final costImp = hasVal ? variance * m.costPerUnit : 0.0;
            final vColor = !hasVal
                ? t.muted
                : (pct.abs() <= 2
                    ? t.success
                    : (pct.abs() <= 5 ? t.warning : t.danger));

            return DataRow(
              cells: [
                DataCell(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(m.name, style: t.body(13, weight: FontWeight.w700)),
                      Text(
                        '${m.storageZone} • ${m.unit}',
                        style: t.body(11, color: t.muted),
                      ),
                    ],
                  ),
                ),
                DataCell(
                  (_blindMode && !hasVal)
                      ? StockPill(
                          label: '🙈 Hidden until counted',
                          color: t.muted,
                          bgColor: t.soft,
                        )
                      : Text(
                          '${fmtStockNum(item.currentStock)} ${m.unit}',
                          style: t.mono(12.5),
                        ),
                ),
                DataCell(
                  SizedBox(
                    width: 96,
                    child: TextField(
                      controller: cCtrl,
                      textAlign: TextAlign.right,
                      style: t.mono(13, weight: FontWeight.w700),
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                          RegExp(r'^\d*\.?\d{0,2}'),
                        ),
                      ],
                      onChanged: (_) => setState(() {}),
                      decoration: t.inputDecoration(hint: 'Count…'),
                    ),
                  ),
                ),
                DataCell(
                  Text(
                    !hasVal
                        ? '—'
                        : '${variance > 0 ? '+' : ''}${fmtStockNum(variance)} (${pct.toStringAsFixed(1)}%)',
                    style: t.mono(12.5, weight: FontWeight.w700, color: vColor),
                  ),
                ),
                DataCell(
                  MoneyText(
                    !hasVal
                        ? '—'
                        : '${costImp >= 0 ? '+' : '−'}₹${costImp.abs().toStringAsFixed(2)}',
                    style: t.mono(12.5, color: vColor),
                  ),
                ),
                DataCell(
                  SizedBox(
                    width: 190,
                    child: TextField(
                      controller: rCtrl,
                      textCapitalization: TextCapitalization.sentences,
                      inputFormatters: const [FirstLetterCapsFormatter()],
                      style: t.body(12),
                      decoration: t.inputDecoration(hint: 'Reason if variance…'),
                    ),
                  ),
                ),
              ],
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildCompactList(StockTokens t) {
    return Column(
      children: widget.items.map((item) {
        final m = item.material;
        final cCtrl = _countCtrl(m.id);
        final rCtrl = _reasonCtrl(m.id);
        final actual = double.tryParse(cCtrl.text.trim());
        final hasVal = actual != null;
        final variance = hasVal ? actual - item.currentStock : 0.0;
        final vColor = !hasVal
            ? t.muted
            : (variance >= 0 ? t.success : t.danger);

        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: t.border)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(m.name, style: t.body(13.5, weight: FontWeight.w700)),
                  Text(
                    hasVal
                        ? '${variance > 0 ? '+' : ''}${fmtStockNum(variance)} ${m.unit}'
                        : 'Uncounted',
                    style: t.mono(12.5, weight: FontWeight.w700, color: vColor),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                _blindMode && !hasVal
                    ? 'Theoretical hidden until count entered'
                    : 'Theoretical: ${fmtStockNum(item.currentStock)} ${m.unit}',
                style: t.body(11.5, color: t.muted),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: cCtrl,
                      style: t.mono(13),
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setState(() {}),
                      decoration: t.inputDecoration(label: 'Actual (${m.unit})'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: rCtrl,
                      textCapitalization: TextCapitalization.sentences,
                      inputFormatters: const [FirstLetterCapsFormatter()],
                      style: t.body(12.5),
                      decoration: t.inputDecoration(label: 'Reason'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _buildSummaryCard(
    StockTokens t,
    List<({MaterialInventoryItem item, double actual, double theoretical, double variance, String reason})>
        results,
  ) {
    return Container(
      decoration: t.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StockCardHeader(
            title:
                '✓ Day-End Audit Reconciled (${results.length} Variances Posted)',
            subtitle:
                'All variances written cleanly to Stock Ledger — ready for next cycle',
            trailing: StockButton(
              label: 'Start New Audit / Back',
              variant: StockButtonVariant.primary,
              onPressed: () {
                for (final c in _countCtrls.values) {
                  c.clear();
                }
                for (final c in _reasonCtrls.values) {
                  c.clear();
                }
                setState(() => _submittedSummary = null);
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: results.map((r) {
                final cost = r.variance * r.item.material.costPerUnit;
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: t.elevated,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: t.border),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              r.item.material.name,
                              style: t.body(13.5, weight: FontWeight.w700),
                            ),
                            Text(
                              'Theoretical ${fmtStockNum(r.theoretical)} → Actual ${fmtStockNum(r.actual)} ${r.item.material.unit} • ${r.reason}',
                              style: t.body(12, color: t.muted),
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '${r.variance > 0 ? '+' : ''}${fmtStockNum(r.variance)} ${r.item.material.unit}',
                            style: t.mono(
                              13,
                              weight: FontWeight.w700,
                              color: r.variance >= 0 ? t.success : t.danger,
                            ),
                          ),
                          MoneyText(
                            '${cost >= 0 ? '+' : '−'}₹${cost.abs().toStringAsFixed(2)}',
                            style: t.mono(11.5, color: t.muted),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  Text _th(StockTokens t, String label) =>
      Text(label, style: t.body(10.5, weight: FontWeight.w700, color: t.muted));
}
