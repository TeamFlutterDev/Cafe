import 'package:flutter/material.dart';
import '../../../../../core/widgets/window_class.dart';
import '../../../../../models/inventory_models.dart';
import '../stock_style.dart';
import 'package:cafe/core/widgets/money_text.dart';

/// Tab 7: Immutable Stock Ledger — every Purchase (GRN), POS KOT Auto-Deduction,
/// Void Reversal, Waste, Shift Handover, and Day-End Audit entry.
class StockLedgerTab extends StatefulWidget {
  const StockLedgerTab({
    super.key,
    required this.items,
    required this.ledgerEntries,
  });

  final List<MaterialInventoryItem> items;
  final List<StockLedgerEntry> ledgerEntries;

  @override
  State<StockLedgerTab> createState() => _StockLedgerTabState();
}

class _StockLedgerTabState extends State<StockLedgerTab> {
  String _typeFilter = 'all';

  static const _filters = <(String, String)>[
    ('all', 'All Movements'),
    (StockMovementType.purchase, '📥 GRN Stock-In'),
    (StockMovementType.consumed, '☕ POS KOT'),
    (StockMovementType.voidReversal, '↩ Void Reversal'),
    (StockMovementType.wastage, '🗑️ Waste'),
    (StockMovementType.handoverVariance, '🔄 Handover'),
    (StockMovementType.dayEndAudit, '👁️ Day Audit'),
  ];

  @override
  Widget build(BuildContext context) {
    final t = StockTokens.of(context);
    final isCompact = context.windowClass == WindowClass.compact;
    final byMatId = {for (final i in widget.items) i.material.id: i.material};

    final filtered = widget.ledgerEntries.where((l) {
      if (_typeFilter == 'all') return true;
      return l.movementType == _typeFilter;
    }).toList();

    return Container(
      decoration: t.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StockCardHeader(
            title: 'Immutable Stock Ledger (Every Movement)',
            subtitle:
                'Complete traceability across Purchases, KOT Deductions, Void Reversals, Waste & Audits',
            trailing: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _filters.map((f) {
                final active = _typeFilter == f.$1;
                return ChoiceChip(
                  label: Text(f.$2),
                  selected: active,
                  showCheckmark: false,
                  selectedColor: t.brand,
                  backgroundColor: t.surface,
                  labelStyle: t.body(
                    11.5,
                    weight: FontWeight.w600,
                    color: active ? t.onBrand : t.muted,
                  ),
                  side: BorderSide(color: active ? t.brand : t.border),
                  shape: const StadiumBorder(),
                  onSelected: (_) => setState(() => _typeFilter = f.$1),
                );
              }).toList(),
            ),
          ),
          if (filtered.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Center(
                child: Text(
                  'No ledger movements found for this filter.',
                  style: t.body(13, color: t.muted),
                ),
              ),
            )
          else if (isCompact)
            _buildCompactList(t, filtered, byMatId)
          else
            _buildTable(t, filtered, byMatId),
        ],
      ),
    );
  }

  Widget _buildTable(
    StockTokens t,
    List<StockLedgerEntry> rows,
    Map<String, RawMaterial> byMatId,
  ) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 820),
        child: DataTable(
          columnSpacing: 20,
          horizontalMargin: 16,
          headingRowHeight: 40,
          dataRowMinHeight: 50,
          dataRowMaxHeight: 58,
          headingRowColor: WidgetStateProperty.all(t.elevated),
          columns: [
            DataColumn(label: _th(t, 'TIMESTAMP')),
            DataColumn(label: _th(t, 'MOVEMENT TYPE')),
            DataColumn(label: _th(t, 'MATERIAL')),
            DataColumn(label: _th(t, 'DELTA QTY'), numeric: true),
            DataColumn(label: _th(t, 'COST VALUE'), numeric: true),
            DataColumn(label: _th(t, 'SHIFT / ACTOR')),
            DataColumn(label: _th(t, 'NOTE')),
          ],
          rows: rows.map((l) {
            final mat = byMatId[l.rawMaterialId];
            final (pillColor, pillBg) = _pillStyle(t, l.movementType);
            final unitCost = l.unitCost ?? mat?.costPerUnit ?? 0;
            final cost = l.qty * unitCost;
            final ts =
                '${l.createdAt.day.toString().padLeft(2, '0')}/${l.createdAt.month.toString().padLeft(2, '0')} '
                '${l.createdAt.hour.toString().padLeft(2, '0')}:${l.createdAt.minute.toString().padLeft(2, '0')}';

            return DataRow(
              cells: [
                DataCell(Text(ts, style: t.mono(12, color: t.muted))),
                DataCell(
                  StockPill(
                    label: l.displayTypeLabel,
                    color: pillColor,
                    bgColor: pillBg,
                  ),
                ),
                DataCell(
                  Text(
                    mat?.name ?? l.rawMaterialId,
                    style: t.body(13, weight: FontWeight.w700),
                  ),
                ),
                DataCell(
                  Text(
                    '${l.qty >= 0 ? '+' : ''}${fmtStockNum(l.qty)} ${mat?.unit ?? ''}',
                    style: t.mono(
                      12.5,
                      weight: FontWeight.w700,
                      color: l.qty >= 0 ? t.success : t.danger,
                    ),
                  ),
                ),
                DataCell(
                  MoneyText(
                    '${cost >= 0 ? '+' : '−'}₹${cost.abs().toStringAsFixed(2)}',
                    style: t.mono(12.5),
                  ),
                ),
                DataCell(
                  Text(l.shiftLabel ?? 'System', style: t.body(12.5)),
                ),
                DataCell(
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 260),
                    child: Text(
                      l.note ?? '—',
                      style: t.body(12, color: t.muted),
                      overflow: TextOverflow.ellipsis,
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

  Widget _buildCompactList(
    StockTokens t,
    List<StockLedgerEntry> rows,
    Map<String, RawMaterial> byMatId,
  ) {
    return Column(
      children: rows.map((l) {
        final mat = byMatId[l.rawMaterialId];
        final (pillColor, pillBg) = _pillStyle(t, l.movementType);
        final ts =
            '${l.createdAt.hour.toString().padLeft(2, '0')}:${l.createdAt.minute.toString().padLeft(2, '0')}';

        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: t.border)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          mat?.name ?? 'Material',
                          style: t.body(13, weight: FontWeight.w700),
                        ),
                        StockPill(
                          label: l.displayTypeLabel,
                          color: pillColor,
                          bgColor: pillBg,
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '$ts • ${l.note ?? l.shiftLabel ?? ''}',
                      style: t.body(11.5, color: t.muted),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${l.qty >= 0 ? '+' : ''}${fmtStockNum(l.qty)} ${mat?.unit ?? ''}',
                style: t.mono(
                  13,
                  weight: FontWeight.w700,
                  color: l.qty >= 0 ? t.success : t.danger,
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  (Color, Color) _pillStyle(StockTokens t, String type) => switch (type) {
    StockMovementType.purchase => (t.success, t.successBg),
    StockMovementType.consumed => (t.info, t.infoBg),
    StockMovementType.voidReversal => (t.purple, t.purpleBg),
    StockMovementType.wastage => (t.warning, t.warningBg),
    StockMovementType.handoverVariance ||
    StockMovementType.dayEndAudit => (t.danger, t.dangerBg),
    _ => (t.muted, t.soft),
  };

  Text _th(StockTokens t, String label) =>
      Text(label, style: t.body(10.5, weight: FontWeight.w700, color: t.muted));
}
