import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../../core/utils/first_letter_caps_formatter.dart';
import '../../../../../core/widgets/window_class.dart';
import '../../../../../models/inventory_models.dart';
import '../stock_style.dart';
import 'package:cafe/core/widgets/money_text.dart';

/// Tab 2: Stock-In (GRN) & Smart Reorder Queue — dual-unit pack receiving
/// with moving weighted-average cost preview.
class GrnReorderTab extends StatefulWidget {
  const GrnReorderTab({
    super.key,
    required this.items,
    this.initialMaterialId,
    required this.onPostGrn,
  });

  final List<MaterialInventoryItem> items;
  final String? initialMaterialId;
  final Future<void> Function({
    required MaterialInventoryItem item,
    required double packs,
    required double pricePerPack,
    required String supplier,
    required String invoiceNo,
    required String zone,
  }) onPostGrn;

  @override
  State<GrnReorderTab> createState() => _GrnReorderTabState();
}

class _GrnReorderTabState extends State<GrnReorderTab> {
  String? _selectedMatId;
  final _supplierCtrl = TextEditingController(text: 'Nandini Dairy Distributors');
  final _invoiceCtrl = TextEditingController(text: 'INV-ND-8842');
  final _packsCtrl = TextEditingController(text: '12');
  final _packCostCtrl = TextEditingController(text: '66');
  String _zone = kStorageZones.first;
  DateTime _expiryDate = DateTime.now().add(const Duration(days: 6));
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _syncSelectedMaterial(widget.initialMaterialId);
  }

  @override
  void didUpdateWidget(covariant GrnReorderTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialMaterialId != null &&
        widget.initialMaterialId != oldWidget.initialMaterialId) {
      _syncSelectedMaterial(widget.initialMaterialId);
    } else if (_selectedMatId == null && widget.items.isNotEmpty) {
      _syncSelectedMaterial(widget.items.first.material.id);
    }
  }

  void _syncSelectedMaterial(String? matId, {int? overridePacks}) {
    if (widget.items.isEmpty) return;
    final target = widget.items.firstWhere(
      (i) => i.material.id == matId,
      orElse: () => widget.items.first,
    );
    _selectedMatId = target.material.id;
    _supplierCtrl.text =
        target.material.supplierName ?? 'Direct Local Supplier';
    _packsCtrl.text = '${overridePacks ?? target.suggestedOrderPacks}';
    final packPrice =
        target.material.costPerUnit * target.material.effectivePackSize;
    _packCostCtrl.text = packPrice.toStringAsFixed(
      packPrice.truncateToDouble() == packPrice ? 0 : 2,
    );
    _zone = kStorageZones.contains(target.material.storageZone)
        ? target.material.storageZone
        : kStorageZones.first;
    _expiryDate = DateTime.now().add(
      Duration(days: target.material.expiryDays ?? 14),
    );
  }

  @override
  void dispose() {
    _supplierCtrl.dispose();
    _invoiceCtrl.dispose();
    _packsCtrl.dispose();
    _packCostCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit(MaterialInventoryItem item) async {
    if (_submitting) return;
    final packs = double.tryParse(_packsCtrl.text.trim()) ?? 0;
    final packCost = double.tryParse(_packCostCtrl.text.trim()) ?? 0;
    if (packs <= 0) return;
    setState(() => _submitting = true);
    try {
      await widget.onPostGrn(
        item: item,
        packs: packs,
        pricePerPack: packCost,
        supplier: _supplierCtrl.text.trim(),
        invoiceNo: _invoiceCtrl.text.trim(),
        zone: _zone,
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = StockTokens.of(context);
    final isWide = context.isWideWindow;

    if (widget.items.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(32),
        decoration: t.cardDecoration(),
        child: Center(
          child: Text(
            'Add raw materials first to receive vendor stock (GRN).',
            style: t.body(13, color: t.muted),
          ),
        ),
      );
    }

    final selected = widget.items.firstWhere(
      (i) => i.material.id == _selectedMatId,
      orElse: () => widget.items.first,
    );

    final sortedReorder = [...widget.items]
      ..sort((a, b) => a.daysLeft.compareTo(b.daysLeft));

    final reorderCard = _buildReorderCard(t, sortedReorder);
    final grnFormCard = _buildGrnFormCard(t, selected);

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
                  text: 'Real-World Flow — Dual-Unit Stock Receiving (GRN): ',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                TextSpan(
                  text:
                      'Buy in Packs/Bags/Trays (e.g. 12 × 1 L Pack) while recipes deduct in Base Units (ml / g / pcs), updating Moving Weighted Average Cost automatically.',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        if (isWide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 11, child: reorderCard),
              const SizedBox(width: 16),
              Expanded(flex: 13, child: grnFormCard),
            ],
          )
        else ...[
          reorderCard,
          const SizedBox(height: 14),
          grnFormCard,
        ],
      ],
    );
  }

  Widget _buildReorderCard(
    StockTokens t,
    List<MaterialInventoryItem> sorted,
  ) {
    return Container(
      decoration: t.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StockCardHeader(
            title: 'Smart Reorder Queue (Par-Level Driven)',
            subtitle: 'Calculated from burn rate & Par Level targets',
            trailing: StockButton(
              label: 'Load Critical →',
              compact: true,
              onPressed: () {
                final crit = sorted.firstWhere(
                  (i) => i.health != StockHealth.healthy,
                  orElse: () => sorted.first,
                );
                setState(() => _syncSelectedMaterial(crit.material.id));
              },
            ),
          ),
          for (final item in sorted)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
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
                            Icon(
                              categoryIcon(item.material.category),
                              size: 15,
                              color: categoryColor(t, item.material.category),
                            ),
                            Text(
                              item.material.name,
                              style: t.body(13, weight: FontWeight.w700),
                            ),
                            StockPill(
                              label: item.dailyBurnRate > 0
                                  ? '${item.daysLeft.toStringAsFixed(1)}d runway'
                                  : (item.health == StockHealth.healthy
                                      ? 'Healthy'
                                      : 'Low'),
                              color: item.health == StockHealth.critical
                                  ? t.danger
                                  : (item.health == StockHealth.low
                                      ? t.warning
                                      : t.success),
                              bgColor: item.health == StockHealth.critical
                                  ? t.dangerBg
                                  : (item.health == StockHealth.low
                                      ? t.warningBg
                                      : t.successBg),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Stock: ${fmtStockNum(item.currentStock)} / Par ${fmtStockNum(item.material.effectiveParLevel)} ${item.material.unit}'
                          '${item.material.supplierName != null ? ' • ${item.material.supplierName}' : ''}',
                          style: t.body(11.5, color: t.muted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  StockButton(
                    label:
                        'Order ${item.suggestedOrderPacks} × ${item.material.packUnit.split(' ').first} →',
                    compact: true,
                    variant: item.health != StockHealth.healthy
                        ? StockButtonVariant.primary
                        : StockButtonVariant.neutral,
                    onPressed: () => setState(() {
                      _syncSelectedMaterial(
                        item.material.id,
                        overridePacks: item.suggestedOrderPacks,
                      );
                    }),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildGrnFormCard(StockTokens t, MaterialInventoryItem selected) {
    final m = selected.material;
    final packs = double.tryParse(_packsCtrl.text.trim()) ?? 0;
    final packCost = double.tryParse(_packCostCtrl.text.trim()) ?? 0;
    final addBase = packs * m.effectivePackSize;
    final totalInvoice = packs * packCost;
    final newStock = selected.currentStock + addBase;
    final newAvgCost = InventoryMath.weightedAverageCost(
      existingQty: selected.currentStock,
      existingUnitCost: m.costPerUnit,
      addedQty: addBase,
      addedTotalCost: totalInvoice,
    );

    return Container(
      decoration: t.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StockCardHeader(
            title: 'Receive Purchase / GRN Entry',
            subtitle: 'Adds +qty to immutable stock ledger & updates avg cost',
            trailing: StockPill(
              label: 'GRN #${DateTime.now().month}${DateTime.now().day}',
              color: t.success,
              bgColor: t.successBg,
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _supplierCtrl,
                        textCapitalization: TextCapitalization.sentences,
                        inputFormatters: const [FirstLetterCapsFormatter()],
                        style: t.body(13),
                        decoration: t.inputDecoration(label: 'Supplier / Vendor'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _invoiceCtrl,
                        style: t.mono(13),
                        decoration: t.inputDecoration(
                          label: 'Vendor Invoice / Bill No.',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: selected.material.id,
                  isExpanded: true,
                  items: widget.items
                      .map(
                        (item) => DropdownMenuItem(
                          value: item.material.id,
                          child: Text(
                            '${item.material.name} (${item.material.packUnit} = ${fmtStockNum(item.material.effectivePackSize)} ${item.material.unit})',
                            style: t.body(13),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _syncSelectedMaterial(v));
                  },
                  decoration: t.inputDecoration(label: 'Raw Material'),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _packsCtrl,
                        style: t.mono(13),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(
                            RegExp(r'^\d*\.?\d{0,2}'),
                          ),
                        ],
                        onChanged: (_) => setState(() {}),
                        decoration: t.inputDecoration(
                          label: 'Qty in ${m.packUnit}',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _packCostCtrl,
                        style: t.mono(13),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(
                            RegExp(r'^\d*\.?\d{0,2}'),
                          ),
                        ],
                        onChanged: (_) => setState(() {}),
                        decoration: t.inputDecoration(
                          label: 'Price Paid per Pack (₹)',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: () async {
                          final picked = await showDatePicker(
                            context: context,
                            firstDate: DateTime.now(),
                            lastDate: DateTime.now().add(
                              const Duration(days: 730),
                            ),
                            initialDate: _expiryDate,
                          );
                          if (picked != null) {
                            setState(() => _expiryDate = picked);
                          }
                        },
                        child: InputDecorator(
                          decoration: t.inputDecoration(
                            label: 'Expiry Date (Perishables)',
                          ),
                          child: Text(
                            '${_expiryDate.year}-${_expiryDate.month.toString().padLeft(2, '0')}-${_expiryDate.day.toString().padLeft(2, '0')}',
                            style: t.mono(13),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _zone,
                        isExpanded: true,
                        items: kStorageZones
                            .map(
                              (z) => DropdownMenuItem(
                                value: z,
                                child: Text(z, style: t.body(13)),
                              ),
                            )
                            .toList(),
                        onChanged: (v) => setState(() => _zone = v ?? _zone),
                        decoration: t.inputDecoration(label: 'Destination Zone'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Live Conversion & Weighted Cost Preview
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: t.tint,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: t.brand.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'LIVE LEDGER IMPACT PREVIEW',
                        style: t.body(
                          11,
                          weight: FontWeight.w700,
                          color: t.brandInk,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: _previewStat(
                              t,
                              'Base Qty Added',
                              '+${fmtStockNum(addBase)} ${m.unit}',
                              t.success,
                            ),
                          ),
                          Expanded(
                            child: _previewStat(
                              t,
                              'Stock After GRN',
                              '${fmtStockNum(selected.currentStock)} → ${fmtStockNum(newStock)} ${m.unit}',
                              t.ink,
                            ),
                          ),
                          Expanded(
                            child: _previewStat(
                              t,
                              'Weighted Avg Cost',
                              '₹${newAvgCost.toStringAsFixed(3)}/${m.unit}',
                              t.ink,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Align(
                  alignment: Alignment.centerRight,
                  child: StockButton(
                    label: _submitting
                        ? 'Posting…'
                        : '✓ Post Stock-In to Ledger (${fmtStockInr(totalInvoice)})',
                    variant: StockButtonVariant.primary,
                    onPressed: _submitting ? null : () => _submit(selected),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _previewStat(
    StockTokens t,
    String label,
    String value,
    Color color,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      MoneyText(label, style: t.body(11, color: t.muted)),
      const SizedBox(height: 2),
      MoneyText(value, style: t.mono(13.5, weight: FontWeight.w700, color: color)),
    ],
  );
}
