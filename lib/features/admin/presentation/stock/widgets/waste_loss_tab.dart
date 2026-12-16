import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../../core/utils/first_letter_caps_formatter.dart';
import '../../../../../core/widgets/window_class.dart';
import '../../../../../models/inventory_models.dart';
import '../stock_style.dart';
import 'package:cafe/core/widgets/money_text.dart';

/// Tab 4: Waste & Prep Loss — 10-second wastage logger + live operational loss feed.
class WasteLossTab extends StatefulWidget {
  const WasteLossTab({
    super.key,
    required this.items,
    required this.ledgerEntries,
    this.initialMaterialId,
    required this.onLogWaste,
  });

  final List<MaterialInventoryItem> items;
  final List<StockLedgerEntry> ledgerEntries;
  final String? initialMaterialId;
  final Future<void> Function({
    required MaterialInventoryItem item,
    required double qty,
    required String reason,
    required String station,
    required String note,
  }) onLogWaste;

  @override
  State<WasteLossTab> createState() => _WasteLossTabState();
}

class _WasteLossTabState extends State<WasteLossTab> {
  static const List<String> _reasons = [
    'Spoiled / Curdled',
    'Spilled / Dropped',
    'Wrong Drink / Remake',
    'Expired',
    'Staff Meal',
  ];

  static const List<String> _stations = [
    'Espresso Bar • Morning',
    'Espresso Bar • Evening',
    'Hot Kitchen • Morning',
    'Bakery Display • Closing',
  ];

  String? _selectedMatId;
  final _qtyCtrl = TextEditingController(text: '250');
  final _noteCtrl = TextEditingController();
  String _reason = _reasons.first;
  String _station = _stations.first;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _selectedMatId = widget.initialMaterialId ??
        (widget.items.isNotEmpty ? widget.items.first.material.id : null);
  }

  @override
  void didUpdateWidget(covariant WasteLossTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialMaterialId != null &&
        widget.initialMaterialId != oldWidget.initialMaterialId) {
      _selectedMatId = widget.initialMaterialId;
    } else if (_selectedMatId == null && widget.items.isNotEmpty) {
      _selectedMatId = widget.items.first.material.id;
    }
  }

  @override
  void dispose() {
    _qtyCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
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
            'Add raw materials first to log wastage or staff meals.',
            style: t.body(13, color: t.muted),
          ),
        ),
      );
    }

    final selected = widget.items.firstWhere(
      (i) => i.material.id == _selectedMatId,
      orElse: () => widget.items.first,
    );
    final byMatId = {for (final item in widget.items) item.material.id: item};
    final wasteEntries = widget.ledgerEntries
        .where((l) => l.movementType == StockMovementType.wastage)
        .toList();

    final formCard = _buildLoggerCard(t, selected);
    final feedCard = _buildFeedCard(t, wasteEntries, byMatId);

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
                  text: 'Real-World Flow — Separate Recorded Waste from Shrinkage: ',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                TextSpan(
                  text:
                      'Log curdled milk, spills, remakes, or staff meals in 10 seconds so spoilage never hides inside unexplained shrinkage.',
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
              Expanded(flex: 11, child: formCard),
              const SizedBox(width: 16),
              Expanded(flex: 11, child: feedCard),
            ],
          )
        else ...[
          formCard,
          const SizedBox(height: 14),
          feedCard,
        ],
      ],
    );
  }

  Widget _buildLoggerCard(StockTokens t, MaterialInventoryItem selected) {
    final m = selected.material;
    final qty = double.tryParse(_qtyCtrl.text.trim()) ?? 0;
    final estCost = qty * m.costPerUnit;

    return Container(
      decoration: t.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const StockCardHeader(
            title: 'Quick Waste / Staff Meal Logger',
            subtitle: 'Writes -qty tagged with reason & ₹ cost impact',
          ),
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: m.id,
                  isExpanded: true,
                  items: widget.items
                      .map(
                        (item) => DropdownMenuItem(
                          value: item.material.id,
                          child: Text(
                            '${item.material.name} (${item.material.unit})',
                            style: t.body(13),
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setState(() => _selectedMatId = v),
                  decoration: t.inputDecoration(label: 'Raw Material'),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _qtyCtrl,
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
                          label: 'Qty Lost (${m.unit})',
                          suffixText: m.unit,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _station,
                        isExpanded: true,
                        items: _stations
                            .map(
                              (s) => DropdownMenuItem(
                                value: s,
                                child: Text(
                                  s,
                                  style: t.body(12.5),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (v) =>
                            setState(() => _station = v ?? _station),
                        decoration:
                            t.inputDecoration(label: 'Station / Shift'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  'REASON CODE',
                  style: t.body(11, weight: FontWeight.w700, color: t.muted),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _reasons.map((r) {
                    final active = _reason == r;
                    return ChoiceChip(
                      label: Text(r),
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
                      onSelected: (_) => setState(() => _reason = r),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _noteCtrl,
                  textCapitalization: TextCapitalization.sentences,
                  inputFormatters: const [FirstLetterCapsFormatter()],
                  style: t.body(13),
                  decoration: t.inputDecoration(
                    label: 'Note (Optional)',
                    hint: 'e.g. Milk curdled during steam wand purge',
                  ),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text.rich(
                      TextSpan(
                        style: t.body(13, color: t.ink),
                        children: [
                          const TextSpan(text: 'Estimated Loss Cost: '),
                          TextSpan(
                            children: moneySpans(
                              '₹${estCost.toStringAsFixed(2)}',
                              t.mono(
                              13.5,
                              weight: FontWeight.w700,
                              color: t.danger,
                            ),
                            ),
                            style: t.mono(
                              13.5,
                              weight: FontWeight.w700,
                              color: t.danger,
                            ),
                          ),
                        ],
                      ),
                    ),
                    StockButton(
                      label: _submitting ? 'Saving…' : 'Record Waste Entry',
                      variant: StockButtonVariant.dangerSoft,
                      onPressed: _submitting || qty <= 0
                          ? null
                          : () async {
                              setState(() => _submitting = true);
                              try {
                                await widget.onLogWaste(
                                  item: selected,
                                  qty: qty,
                                  reason: _reason,
                                  station: _station,
                                  note: _noteCtrl.text.trim(),
                                );
                                _noteCtrl.clear();
                              } finally {
                                if (mounted) {
                                  setState(() => _submitting = false);
                                }
                              }
                            },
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

  Widget _buildFeedCard(
    StockTokens t,
    List<StockLedgerEntry> wasteEntries,
    Map<String, MaterialInventoryItem> byMatId,
  ) {
    double totalCost = 0;
    for (final w in wasteEntries) {
      final mat = byMatId[w.rawMaterialId]?.material;
      final unitCost = w.unitCost ?? mat?.costPerUnit ?? 0;
      totalCost += (-w.qty) * unitCost;
    }

    return Container(
      decoration: t.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StockCardHeader(
            title: 'Waste & Spoilage Breakdown',
            subtitle: 'Recorded operational loss by reason',
            trailing: StockPill(
              label: '−₹${totalCost.toStringAsFixed(2)}',
              color: t.danger,
              bgColor: t.dangerBg,
              mono: true,
            ),
          ),
          if (wasteEntries.isEmpty)
            Padding(
              padding: const EdgeInsets.all(28),
              child: Center(
                child: Text(
                  'No recorded waste entries yet.',
                  style: t.body(12.5, color: t.muted),
                ),
              ),
            )
          else
            for (final w in wasteEntries.take(12))
              _buildWasteRow(t, w, byMatId[w.rawMaterialId]?.material),
        ],
      ),
    );
  }

  Widget _buildWasteRow(StockTokens t, StockLedgerEntry w, RawMaterial? mat) {
    final unitCost = w.unitCost ?? mat?.costPerUnit ?? 0;
    final cost = (-w.qty) * unitCost;
    final ts =
        '${w.createdAt.hour.toString().padLeft(2, '0')}:${w.createdAt.minute.toString().padLeft(2, '0')}';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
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
                      mat?.name ?? 'Unknown Material',
                      style: t.body(13, weight: FontWeight.w700),
                    ),
                    StockPill(
                      label: w.shiftLabel ?? 'Waste',
                      color: t.warning,
                      bgColor: t.warningBg,
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  '$ts • ${w.note ?? 'Logged operational loss'}',
                  style: t.body(11.5, color: t.muted),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '−${fmtStockNum(-w.qty)} ${mat?.unit ?? ''}',
                style: t.mono(13, weight: FontWeight.w700, color: t.danger),
              ),
              MoneyText(
                '−₹${cost.toStringAsFixed(2)}',
                style: t.mono(11, color: t.muted),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
