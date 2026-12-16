import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../../core/widgets/window_class.dart';
import '../../../../../models/inventory_models.dart';
import '../stock_style.dart';
import 'package:cafe/core/widgets/money_text.dart';

/// Tab 5: Station Shift Handover — multi-item station sheet that posts ONLY
/// Net Variance (`actualClosing - expectedClosing`), fixing the double-deduction bug.
class ShiftHandoverTab extends StatefulWidget {
  const ShiftHandoverTab({
    super.key,
    required this.items,
    required this.onPostHandover,
  });

  final List<MaterialInventoryItem> items;
  final Future<void> Function({
    required String station,
    required String shiftLabel,
    required List<({MaterialInventoryItem item, double actual, double expected, double variance})>
        variances,
  }) onPostHandover;

  @override
  State<ShiftHandoverTab> createState() => _ShiftHandoverTabState();
}

class _ShiftHandoverTabState extends State<ShiftHandoverTab> {
  String _station = 'Espresso Bar';
  String _shift = 'Morning → Evening (3:00 PM)';
  final Map<String, TextEditingController> _controllers = {};
  bool _submitting = false;

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  List<MaterialInventoryItem> _stationItems() {
    final filtered = widget.items.where((item) {
      final cat = item.material.category;
      if (_station == 'Espresso Bar') {
        return cat == 'Dairy' || cat == 'Coffee & Tea' || cat == 'Syrups';
      }
      if (_station == 'Hot Kitchen') {
        return cat == 'Kitchen' || cat == 'Bakery';
      }
      return true;
    }).toList();
    return filtered.isEmpty ? widget.items : filtered;
  }

  TextEditingController _ctrlFor(MaterialInventoryItem item) {
    return _controllers.putIfAbsent(item.material.id, () {
      return TextEditingController(text: fmtRawInputNum(item.currentStock));
    });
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
            'Add raw materials first to run a station shift handover.',
            style: t.body(13, color: t.muted),
          ),
        ),
      );
    }

    final stationRows = _stationItems();
    int changedCount = 0;
    double netCostImpact = 0;
    final pendingVariances = <({
      MaterialInventoryItem item,
      double actual,
      double expected,
      double variance,
    })>[];

    for (final item in stationRows) {
      final ctrl = _ctrlFor(item);
      final actual = double.tryParse(ctrl.text.trim());
      if (actual != null) {
        final variance = InventoryMath.shiftHandoverVariance(
          expectedClosing: item.currentStock,
          actualClosing: actual,
        );
        if (variance.abs() > 0.0001) {
          changedCount++;
          netCostImpact += variance * item.material.costPerUnit;
          pendingVariances.add((
            item: item,
            actual: actual,
            expected: item.currentStock,
            variance: variance,
          ));
        }
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StockBanner(
          tone: StockBannerTone.ok,
          message: Text.rich(
            TextSpan(
              style: t.body(12.5, color: t.ink),
              children: const [
                TextSpan(
                  text: 'Fixed Math — No More Double-Deduction! ',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                TextSpan(
                  text:
                      'POS KOT triggers already deducted sales. This handover computes Expected Closing and posts ONLY Net Variance (Actual − Expected).',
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
                title: 'Station Shift Handover Sheet',
                subtitle:
                    'Multi-item station check across Morning / Evening / Closing shifts',
                trailing: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    SizedBox(
                      width: 240,
                      child: DropdownButtonFormField<String>(
                        initialValue: _station,
                        isDense: true,
                        isExpanded: true,
                        items: const [
                          DropdownMenuItem(
                            value: 'Espresso Bar',
                            child: Text(
                              '☕ Espresso Bar (Milk, Beans, Syrups)',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          DropdownMenuItem(
                            value: 'Hot Kitchen',
                            child: Text(
                              '🍳 Hot Kitchen (Oils, Cheese, Buns)',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          DropdownMenuItem(
                            value: 'All',
                            child: Text(
                              '📦 All Store Materials',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                        onChanged: (v) =>
                            setState(() => _station = v ?? _station),
                        decoration: t.inputDecoration(),
                      ),
                    ),
                    SizedBox(
                      width: 220,
                      child: DropdownButtonFormField<String>(
                        initialValue: _shift,
                        isDense: true,
                        isExpanded: true,
                        items: const [
                          DropdownMenuItem(
                            value: 'Morning → Evening (3:00 PM)',
                            child: Text(
                              'Morning → Evening (3:00 PM)',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          DropdownMenuItem(
                            value: 'Evening → Night Close (11:00 PM)',
                            child: Text(
                              'Evening → Night Close (11:00 PM)',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                        onChanged: (v) => setState(() => _shift = v ?? _shift),
                        decoration: t.inputDecoration(),
                      ),
                    ),
                  ],
                ),
              ),

              // Math Guarantee Formula Strip
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                decoration: BoxDecoration(
                  color: t.tint,
                  border: Border(bottom: BorderSide(color: t.border)),
                ),
                child: Wrap(
                  spacing: 16,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    Text(
                      'Math Guarantee: Expected Closing = Start + Shift Restock − POS KOT Sales − Logged Waste',
                      style: t.body(12, weight: FontWeight.w600),
                    ),
                    Text(
                      'Ledger Adjustment Posted = Actual Count − Expected Closing',
                      style: t.body(12, weight: FontWeight.w700, color: t.success),
                    ),
                  ],
                ),
              ),

              if (isCompact)
                _buildCompactList(t, stationRows)
              else
                _buildTable(t, stationRows),

              // Footer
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
                      changedCount == 0
                          ? 'All counts match Expected Closing (0 variance).'
                          : '$changedCount item(s) have variance totaling ${netCostImpact >= 0 ? '+' : '−'}₹${netCostImpact.abs().toStringAsFixed(2)}. Only net variance will post.',
                      style: t.body(12.5, weight: FontWeight.w600),
                    ),
                    StockButton(
                      label: _submitting
                          ? 'Posting…'
                          : '✓ Confirm Handover & Post Net Variances',
                      variant: StockButtonVariant.emerald,
                      onPressed: _submitting
                          ? null
                          : () async {
                              setState(() => _submitting = true);
                              try {
                                await widget.onPostHandover(
                                  station: _station,
                                  shiftLabel: _shift,
                                  variances: pendingVariances,
                                );
                                _controllers.clear();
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

  Widget _buildTable(StockTokens t, List<MaterialInventoryItem> rows) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 820),
        child: DataTable(
          columnSpacing: 18,
          horizontalMargin: 16,
          headingRowHeight: 40,
          dataRowMinHeight: 54,
          dataRowMaxHeight: 62,
          headingRowColor: WidgetStateProperty.all(t.elevated),
          columns: [
            DataColumn(label: _th(t, 'STATION PERISHABLE')),
            DataColumn(label: _th(t, 'SHIFT START'), numeric: true),
            DataColumn(label: _th(t, '+ RESTOCK'), numeric: true),
            DataColumn(label: _th(t, '− POS KOT'), numeric: true),
            DataColumn(label: _th(t, '− WASTE'), numeric: true),
            DataColumn(label: _th(t, '= EXPECTED'), numeric: true),
            DataColumn(label: _th(t, 'ACTUAL CLOSING'), numeric: true),
            DataColumn(label: _th(t, 'NET VARIANCE'), numeric: true),
          ],
          rows: rows.map((item) {
            final m = item.material;
            final ctrl = _ctrlFor(item);
            final actual = double.tryParse(ctrl.text.trim());
            final variance = actual == null
                ? 0.0
                : InventoryMath.shiftHandoverVariance(
                    expectedClosing: item.currentStock,
                    actualClosing: actual,
                  );
            final pct = item.currentStock > 0
                ? (variance / item.currentStock) * 100
                : 0.0;
            final vColor = pct.abs() <= 2
                ? t.success
                : (pct.abs() <= 5 ? t.warning : t.danger);

            return DataRow(
              cells: [
                DataCell(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(m.name, style: t.body(13, weight: FontWeight.w700)),
                      Text(
                        '${m.unit} • ${m.storageZone}',
                        style: t.body(11, color: t.muted),
                      ),
                    ],
                  ),
                ),
                DataCell(Text(fmtStockNum(m.openingStock), style: t.mono(12.5))),
                DataCell(
                  Text(
                    '+${fmtStockNum(item.purchasedQty)}',
                    style: t.mono(12.5, color: t.success),
                  ),
                ),
                DataCell(
                  Text(
                    '−${fmtStockNum(item.kotConsumedQty)}',
                    style: t.mono(12.5, color: t.info),
                  ),
                ),
                DataCell(
                  Text(
                    '−${fmtStockNum(item.wastedQty)}',
                    style: t.mono(12.5, color: t.warning),
                  ),
                ),
                DataCell(
                  Text(
                    fmtStockNum(item.currentStock),
                    style: t.mono(13, weight: FontWeight.w700),
                  ),
                ),
                DataCell(
                  SizedBox(
                    width: 92,
                    child: TextField(
                      controller: ctrl,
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
                      decoration: t.inputDecoration(),
                    ),
                  ),
                ),
                DataCell(
                  Text(
                    '${variance > 0 ? '+' : ''}${fmtStockNum(variance)} ${m.unit}',
                    style: t.mono(13, weight: FontWeight.w700, color: vColor),
                  ),
                ),
              ],
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildCompactList(StockTokens t, List<MaterialInventoryItem> rows) {
    return Column(
      children: rows.map((item) {
        final m = item.material;
        final ctrl = _ctrlFor(item);
        final actual = double.tryParse(ctrl.text.trim());
        final variance = actual == null
            ? 0.0
            : InventoryMath.shiftHandoverVariance(
                expectedClosing: item.currentStock,
                actualClosing: actual,
              );
        final vColor = variance == 0
            ? t.success
            : (variance > 0 ? t.info : t.danger);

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
                    'Var: ${variance > 0 ? '+' : ''}${fmtStockNum(variance)} ${m.unit}',
                    style: t.mono(12.5, weight: FontWeight.w700, color: vColor),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Expected Closing: ${fmtStockNum(item.currentStock)} ${m.unit}',
                style: t.body(12, color: t.muted),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: ctrl,
                style: t.mono(13),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
                decoration: t.inputDecoration(label: 'Actual Closing (${m.unit})'),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Text _th(StockTokens t, String label) =>
      Text(label, style: t.body(10.5, weight: FontWeight.w700, color: t.muted));
}
