import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../../../models/inventory_models.dart';
import '../../../../../models/models.dart';
import '../stock_style.dart';
import 'package:cafe/core/widgets/money_text.dart';

/// Slide-over right-hand inspector drawer for a single raw material, mirroring
/// `#inspector-drawer` in `docs/web-view/stock_inventory_preview.html`.
class MaterialInspectorDrawer extends StatelessWidget {
  const MaterialInspectorDrawer({
    super.key,
    required this.item,
    required this.menuItems,
    required this.recipesByVariant,
    required this.ledgerEntries,
    required this.onClose,
    required this.onLogWaste,
    required this.onReceiveStock,
    required this.onEditMaterial,
  });

  final MaterialInventoryItem item;
  final List<Item> menuItems;
  final Map<String, List<VariantRecipe>> recipesByVariant;
  final List<StockLedgerEntry> ledgerEntries;
  final VoidCallback onClose;
  final VoidCallback onLogWaste;
  final VoidCallback onReceiveStock;
  final VoidCallback onEditMaterial;

  @override
  Widget build(BuildContext context) {
    final t = StockTokens.of(context);
    final m = item.material;
    final linked = <({String variantName, double qty})>[];
    for (final group in menuItems) {
      for (final v in group.variants) {
        final lines = recipesByVariant[v.id] ?? const [];
        for (final line in lines) {
          if (line.rawMaterialId == m.id) {
            linked.add((variantName: v.variantName, qty: line.qtyPerUnit));
          }
        }
      }
    }
    final recentLogs = ledgerEntries
        .where((l) => l.rawMaterialId == m.id)
        .take(5)
        .toList();

    return Material(
      color: Colors.transparent,
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: onClose,
              child: Container(color: Colors.black.withValues(alpha: 0.42)),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Container(
              width: math.min(440, MediaQuery.sizeOf(context).width),
              height: double.infinity,
              decoration: BoxDecoration(
                color: t.surface,
                border: Border(left: BorderSide(color: t.border)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.3),
                    blurRadius: 32,
                    offset: const Offset(-8, 0),
                  ),
                ],
              ),
              child: Column(
                children: [
                  // Drawer header
                  Container(
                    padding: const EdgeInsets.fromLTRB(20, 18, 16, 16),
                    decoration: BoxDecoration(
                      border: Border(bottom: BorderSide(color: t.border)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${m.category.toUpperCase()} • ${m.storageZone.toUpperCase()}'
                                '${m.expiryDays != null ? ' • EXPIRY ~${m.expiryDays}D' : ''}',
                                style: t.body(
                                  11,
                                  weight: FontWeight.w700,
                                  color: t.muted,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  Icon(
                                    categoryIcon(m.category),
                                    size: 20,
                                    color: categoryColor(t, m.category),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      m.name,
                                      style: t.heading(20),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Edit material',
                          onPressed: onEditMaterial,
                          icon: Icon(Icons.edit_outlined, size: 18, color: t.muted),
                        ),
                        IconButton(
                          tooltip: 'Close',
                          onPressed: onClose,
                          icon: Icon(Icons.close_rounded, size: 20, color: t.muted),
                        ),
                      ],
                    ),
                  ),

                  // Scrollable body
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.all(20),
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: _metricBox(
                                t,
                                'ON HAND (BASE / PACK)',
                                '${fmtStockNum(item.currentStock)} ${m.unit}',
                                '${item.packEquivalent.toStringAsFixed(2)} × ${m.packUnit}',
                                t.ink,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _metricBox(
                                t,
                                'RUNWAY & VALUE',
                                item.dailyBurnRate > 0
                                    ? '${item.daysLeft.toStringAsFixed(1)} Days Left'
                                    : 'No Burn Yet',
                                'Value: ${fmtStockInr(item.stockValue)}',
                                item.daysLeft < 2 ? t.danger : t.success,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        _SevenDayBurnChart(item: item),
                        const SizedBox(height: 14),
                        _WaterfallBox(item: item),
                        const SizedBox(height: 16),
                        Text(
                          'USED IN MENU RECIPES (${linked.length})',
                          style: t.body(11, weight: FontWeight.w700, color: t.muted),
                        ),
                        const SizedBox(height: 8),
                        if (linked.isEmpty)
                          Text(
                            'Not linked to any recipe yet.',
                            style: t.body(12, color: t.muted),
                          )
                        else
                          for (final link in linked)
                            Container(
                              margin: const EdgeInsets.only(bottom: 6),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                color: t.elevated,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Flexible(
                                    child: Text(
                                      link.variantName,
                                      style: t.body(12.5, weight: FontWeight.w600),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  Text(
                                    '${fmtStockNum(link.qty)} ${m.unit}/serve',
                                    style: t.mono(12, weight: FontWeight.w700),
                                  ),
                                ],
                              ),
                            ),
                        const SizedBox(height: 14),
                        Text(
                          'RECENT LEDGER ACTIVITY',
                          style: t.body(11, weight: FontWeight.w700, color: t.muted),
                        ),
                        const SizedBox(height: 8),
                        if (recentLogs.isEmpty)
                          Text(
                            'No movements yet.',
                            style: t.body(12, color: t.muted),
                          )
                        else
                          for (final log in recentLogs)
                            Container(
                              margin: const EdgeInsets.only(bottom: 6),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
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
                                          log.displayTypeLabel,
                                          style: t.body(12, weight: FontWeight.w700),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${_fmtTime(log.createdAt)} • ${log.note ?? log.shiftLabel ?? 'Manual entry'}',
                                          style: t.body(11, color: t.muted),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    '${log.qty >= 0 ? '+' : ''}${fmtStockNum(log.qty)} ${m.unit}',
                                    style: t.mono(
                                      12,
                                      weight: FontWeight.w700,
                                      color: log.qty >= 0 ? t.success : t.danger,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                      ],
                    ),
                  ),

                  // Drawer footer
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                    decoration: BoxDecoration(
                      color: t.elevated,
                      border: Border(top: BorderSide(color: t.border)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 10,
                          child: StockButton(
                            label: 'Log Waste',
                            icon: Icons.delete_outline_rounded,
                            onPressed: onLogWaste,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 13,
                          child: StockButton(
                            label: 'Receive Stock',
                            icon: Icons.move_to_inbox_rounded,
                            variant: StockButtonVariant.primary,
                            onPressed: onReceiveStock,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _metricBox(
    StockTokens t,
    String label,
    String value,
    String sub,
    Color valColor,
  ) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: t.elevated,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: t.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: t.body(10.5, weight: FontWeight.w700, color: t.muted)),
        const SizedBox(height: 4),
        MoneyText(value, style: t.mono(17, weight: FontWeight.w700, color: valColor)),
        const SizedBox(height: 2),
        MoneyText(sub, style: t.body(11.5, color: t.muted)),
      ],
    ),
  );

  static String _fmtTime(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

class _SevenDayBurnChart extends StatelessWidget {
  const _SevenDayBurnChart({required this.item});
  final MaterialInventoryItem item;

  @override
  Widget build(BuildContext context) {
    final t = StockTokens.of(context);
    final series = item.sevenDayBurn.length == 7
        ? item.sevenDayBurn
        : const <double>[0, 0, 0, 0, 0, 0, 0];
    final maxVal = series.fold<double>(1, (a, b) => math.max(a, b));
    final dayLabels = _last7DayLabels();

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: t.elevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '7-DAY DAILY BURN VS REORDER PACE',
            style: t.body(11, weight: FontWeight.w700, color: t.muted),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 76,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < 7; i++) ...[
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Container(
                          height: math.max(6, (series[i] / maxVal) * 48),
                          margin: const EdgeInsets.symmetric(horizontal: 5),
                          decoration: BoxDecoration(
                            color: i == 6
                                ? t.brand
                                : t.borderStrong.withValues(alpha: 0.7),
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          dayLabels[i],
                          style: t.body(10, color: t.muted),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<String> _last7DayLabels() {
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final now = DateTime.now();
    return List.generate(7, (i) {
      if (i == 6) return 'Today';
      final day = now.subtract(Duration(days: 6 - i));
      return names[day.weekday - 1];
    });
  }
}

class _WaterfallBox extends StatelessWidget {
  const _WaterfallBox({required this.item});
  final MaterialInventoryItem item;

  @override
  Widget build(BuildContext context) {
    final t = StockTokens.of(context);
    final m = item.material;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: t.elevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'CYCLE WATERFALL BREAKDOWN',
            style: t.body(11, weight: FontWeight.w700, color: t.muted),
          ),
          const SizedBox(height: 10),
          _row(t, 'Opening Balance', '${fmtStockNum(m.openingStock)} ${m.unit}', t.ink),
          _row(t, '+ GRN Purchases', '+${fmtStockNum(item.purchasedQty)} ${m.unit}', t.success),
          _row(t, '− POS KOT Auto-Deduct', '−${fmtStockNum(item.kotConsumedQty)} ${m.unit}', t.info),
          _row(t, '− Recorded Waste', '−${fmtStockNum(item.wastedQty)} ${m.unit}', t.warning),
          _row(
            t,
            '± Shift / Audit Variance',
            '${item.adjustedQty >= 0 ? '+' : ''}${fmtStockNum(item.adjustedQty)} ${m.unit}',
            t.danger,
          ),
          Divider(color: t.border, height: 14),
          _row(
            t,
            'Current Physical / System',
            '${fmtStockNum(item.currentStock)} ${m.unit}',
            t.ink,
            bold: true,
          ),
        ],
      ),
    );
  }

  Widget _row(
    StockTokens t,
    String label,
    String value,
    Color color, {
    bool bold = false,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: t.body(
              12.5,
              weight: bold ? FontWeight.w700 : FontWeight.w500,
              color: bold ? t.ink : color,
            ),
          ),
        ),
        const SizedBox(width: 10),
        MoneyText(
          value,
          style: t.mono(
            12.5,
            weight: bold ? FontWeight.w700 : FontWeight.w600,
            color: color,
          ),
        ),
      ],
    ),
  );
}
