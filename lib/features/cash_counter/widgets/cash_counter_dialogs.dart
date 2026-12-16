import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';

import '../../../models/cash_register.dart';
import '../../../models/company_settings.dart';
import '../../../models/models.dart';
import '../../../providers/cash_register_provider.dart';
import '../../../providers/providers.dart';
import '../../printing/print_models.dart';
import '../../printing/receipt_doc.dart';
import '../../printing/receipt_layouts.dart';
import '../../printing/receipt_pdf.dart';
import '../../printing/ui/receipt_preview.dart';
import '../cash_counter_style.dart';
import 'package:cafe/core/widgets/money_text.dart';

class TakeawayCartDraftLine {
  const TakeawayCartDraftLine({
    required this.item,
    this.variant,
    required this.qty,
  });

  final Item item;
  final ItemVariant? variant;
  final int qty;

  String get key => '${item.id}:${variant?.id ?? ''}';

  String get displayName => variant == null
      ? item.itemName
      : '${item.itemName} (${variant!.variantName})';

  double get rate => variant?.baseRate ?? item.baseRate;
  double get gstRate => variant?.gstRate ?? item.gstRate;

  TakeawayCartDraftLine copyWith({int? qty}) =>
      TakeawayCartDraftLine(item: item, variant: variant, qty: qty ?? this.qty);
}

class TakeawayCollectResult {
  const TakeawayCollectResult({
    required this.lines,
    required this.customerName,
    required this.customerPhone,
    required this.note,
    required this.paymentMode,
    required this.packingCharge,
    required this.subtotal,
    required this.taxAmount,
    required this.total,
    this.cashReceived,
  });

  final List<TakeawayCartDraftLine> lines;
  final String customerName;
  final String customerPhone;
  final String note;
  final String paymentMode; // cash | upi | card | split
  final double packingCharge;
  final double subtotal;
  final double taxAmount;
  final double total;
  final double? cashReceived;
}

class TakeawayCollectDialog extends ConsumerStatefulWidget {
  const TakeawayCollectDialog({
    super.key,
    required this.companyId,
    required this.settings,
    required this.nextToken,
  });

  final String companyId;
  final CompanySettings settings;
  final String nextToken;

  @override
  ConsumerState<TakeawayCollectDialog> createState() =>
      _TakeawayCollectDialogState();
}

class _TakeawayCollectDialogState extends ConsumerState<TakeawayCollectDialog> {
  final _searchCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  final _cashCtrl = TextEditingController();

  final Map<String, TakeawayCartDraftLine> _cart = {};
  String _selectedCatId = 'all';
  String? _paymentMode; // picked by the cashier, never preselected
  bool _includePacking = false;
  double _packingRate = 20;

  @override
  void dispose() {
    _searchCtrl.dispose();
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _noteCtrl.dispose();
    _cashCtrl.dispose();
    super.dispose();
  }

  void _addItem(Item item, [ItemVariant? variant]) {
    final key = '${item.id}:${variant?.id ?? ''}';
    setState(() {
      final cur = _cart[key];
      if (cur == null) {
        _cart[key] = TakeawayCartDraftLine(
          item: item,
          variant: variant,
          qty: 1,
        );
      } else {
        _cart[key] = cur.copyWith(qty: cur.qty + 1);
      }
    });
  }

  void _stepQty(String key, int delta) {
    setState(() {
      final cur = _cart[key];
      if (cur == null) return;
      final next = cur.qty + delta;
      if (next <= 0) {
        _cart.remove(key);
      } else {
        _cart[key] = cur.copyWith(qty: next);
      }
    });
  }

  ({double subtotal, double tax, double packing, double total}) _calcTotals() {
    var sub = 0.0;
    var tax = 0.0;
    for (final line in _cart.values) {
      final lineSub = line.rate * line.qty;
      sub += lineSub;
      if (widget.settings.gstType != GstType.none &&
          line.item.isTaxable &&
          line.gstRate > 0) {
        tax += lineSub * (line.gstRate / 100.0);
      }
    }
    final packing = _includePacking && _cart.isNotEmpty ? _packingRate : 0.0;
    final rawTotal = sub + tax + packing;
    return (
      subtotal: sub,
      tax: tax,
      packing: packing,
      total: rawTotal.roundToDouble(),
    );
  }

  Future<void> _pickVariantAndAdd(Item item) async {
    final active = item.variants.where((v) => v.isActive).toList();
    if (active.isEmpty) {
      _addItem(item);
      return;
    }
    if (active.length == 1) {
      _addItem(item, active.first);
      return;
    }
    final picked = await showDialog<ItemVariant>(
      context: context,
      builder: (ctx) {
        final s = CashCounterStyle(ctx);
        return AlertDialog(
          title: Text('Select Variant · ${item.itemName}', style: s.head(15)),
          content: SizedBox(
            width: 320,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final v in active)
                  ListTile(
                    dense: true,
                    title: Text(
                      v.variantName,
                      style: s.body(13, weight: FontWeight.w700),
                    ),
                    trailing: MoneyText(
                      formatCounterRs(v.baseRate),
                      style: s.mono(13),
                    ),
                    onTap: () => Navigator.of(ctx).pop(v),
                  ),
              ],
            ),
          ),
        );
      },
    );
    if (picked != null && mounted) _addItem(item, picked);
  }

  @override
  Widget build(BuildContext context) {
    final s = CashCounterStyle(context);
    final itemsAsync = ref.watch(allItemsProvider(widget.companyId));
    final catsAsync = ref.watch(itemCategoriesProvider(widget.companyId));
    final totals = _calcTotals();
    final paymentMode = _paymentMode;
    final tendered = double.tryParse(_cashCtrl.text.trim()) ?? totals.total;
    final change = (_paymentMode == 'cash' && tendered > totals.total)
        ? tendered - totals.total
        : 0.0;

    return Dialog(
      backgroundColor: s.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 960, maxHeight: 680),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(18, 12, 12, 12),
              decoration: BoxDecoration(
                color: s.tint,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(16),
                ),
                border: Border(bottom: BorderSide(color: s.border)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.shopping_bag_rounded,
                    color: CashCounterStyle.brand,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Text('New Takeaway · Collect First', style: s.head(16)),
                  const SizedBox(width: 10),
                  CounterPillBadge(
                    label: 'Next ${widget.nextToken}',
                    bg: s.brandSoft,
                    fg: s.brandInk,
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Row(
                children: [
                  Expanded(
                    flex: 6,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        children: [
                          TextField(
                            controller: _searchCtrl,
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              hintText: 'Search menu items by name or code...',
                              prefixIcon: const Icon(
                                Icons.search_rounded,
                                size: 18,
                              ),
                              isDense: true,
                              filled: true,
                              fillColor: s.soft,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                                borderSide: BorderSide(color: s.border),
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          catsAsync.when(
                            data: (cats) => SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  _catChip(s, 'all', 'All Items'),
                                  for (final c in cats.where((x) => x.isActive))
                                    Padding(
                                      padding: const EdgeInsets.only(left: 6),
                                      child: _catChip(s, c.id, c.name),
                                    ),
                                ],
                              ),
                            ),
                            loading: () => const SizedBox(height: 28),
                            error: (_, _) => const SizedBox.shrink(),
                          ),
                          const SizedBox(height: 10),
                          Expanded(
                            child: itemsAsync.when(
                              data: (items) {
                                final q = _searchCtrl.text.trim().toLowerCase();
                                final filtered = items.where((it) {
                                  if (!it.isActive || !it.takeawayAvailable) {
                                    return false;
                                  }
                                  if (_selectedCatId != 'all' &&
                                      it.categoryId != _selectedCatId) {
                                    return false;
                                  }
                                  if (q.isEmpty) return true;
                                  return it.itemName.toLowerCase().contains(
                                        q,
                                      ) ||
                                      it.itemCode.toLowerCase().contains(q);
                                }).toList();

                                if (filtered.isEmpty) {
                                  return Center(
                                    child: Text(
                                      'No matching items',
                                      style: s.body(13, color: s.muted),
                                    ),
                                  );
                                }

                                return GridView.builder(
                                  gridDelegate:
                                      const SliverGridDelegateWithMaxCrossAxisExtent(
                                        maxCrossAxisExtent: 195,
                                        mainAxisExtent: 74,
                                        crossAxisSpacing: 8,
                                        mainAxisSpacing: 8,
                                      ),
                                  itemCount: filtered.length,
                                  itemBuilder: (_, i) {
                                    final item = filtered[i];
                                    return InkWell(
                                      onTap: () => item.hasVariants
                                          ? _pickVariantAndAdd(item)
                                          : _addItem(item),
                                      borderRadius: BorderRadius.circular(10),
                                      child: Container(
                                        padding: const EdgeInsets.all(9),
                                        decoration: BoxDecoration(
                                          color: s.card,
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                          border: Border.all(color: s.border),
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Text(
                                              item.itemName,
                                              style: s.body(
                                                12,
                                                weight: FontWeight.w700,
                                              ),
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            Row(
                                              children: [
                                                MoneyText(
                                                  formatCounterRs(
                                                    item.baseRate,
                                                  ),
                                                  style: s.mono(
                                                    12,
                                                    weight: FontWeight.w800,
                                                    color:
                                                        CashCounterStyle.brand,
                                                  ),
                                                ),
                                                const Spacer(),
                                                if (item.hasVariants)
                                                  Text(
                                                    'Variants',
                                                    style: s.body(
                                                      9.5,
                                                      color: s.muted,
                                                    ),
                                                  )
                                                else
                                                  Icon(
                                                    Icons
                                                        .add_circle_outline_rounded,
                                                    size: 16,
                                                    color: s.muted,
                                                  ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                );
                              },
                              loading: () => const Center(
                                child: CircularProgressIndicator(),
                              ),
                              error: (e, _) => Center(child: Text('Error: $e')),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Container(width: 1, color: s.border),
                  Expanded(
                    flex: 5,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _nameCtrl,
                                  decoration: InputDecoration(
                                    labelText: 'Customer Name',
                                    hintText: 'Walk-in / Name',
                                    isDense: true,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              SizedBox(
                                width: 132,
                                child: TextField(
                                  controller: _phoneCtrl,
                                  keyboardType: TextInputType.phone,
                                  decoration: InputDecoration(
                                    labelText: 'Phone',
                                    isDense: true,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: s.soft,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: s.border),
                              ),
                              child: _cart.isEmpty
                                  ? Center(
                                      child: Text(
                                        'Tap items on the left to add',
                                        style: s.body(12, color: s.muted),
                                      ),
                                    )
                                  : ListView.separated(
                                      itemCount: _cart.length,
                                      separatorBuilder: (_, _) =>
                                          Divider(height: 10, color: s.border),
                                      itemBuilder: (_, idx) {
                                        final line = _cart.values.elementAt(
                                          idx,
                                        );
                                        return Row(
                                          children: [
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    line.displayName,
                                                    style: s.body(
                                                      12,
                                                      weight: FontWeight.w700,
                                                    ),
                                                  ),
                                                  MoneyText(
                                                    '${formatCounterRs(line.rate)} each',
                                                    style: s.body(
                                                      10.5,
                                                      color: s.muted,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            IconButton(
                                              icon: const Icon(
                                                Icons.remove_circle_outline,
                                                size: 18,
                                              ),
                                              onPressed: () =>
                                                  _stepQty(line.key, -1),
                                              visualDensity:
                                                  VisualDensity.compact,
                                            ),
                                            Text(
                                              '${line.qty}',
                                              style: s.mono(
                                                12.5,
                                                weight: FontWeight.w800,
                                              ),
                                            ),
                                            IconButton(
                                              icon: const Icon(
                                                Icons.add_circle_outline,
                                                size: 18,
                                              ),
                                              onPressed: () =>
                                                  _stepQty(line.key, 1),
                                              visualDensity:
                                                  VisualDensity.compact,
                                            ),
                                            SizedBox(
                                              width: 60,
                                              child: MoneyText(
                                                formatCounterRs(
                                                  line.rate * line.qty,
                                                ),
                                                textAlign: TextAlign.right,
                                                style: s.mono(12),
                                              ),
                                            ),
                                          ],
                                        );
                                      },
                                    ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Checkbox(
                                value: _includePacking,
                                visualDensity: VisualDensity.compact,
                                onChanged: (v) => setState(
                                  () => _includePacking = v ?? false,
                                ),
                              ),
                              MoneyText(
                                'Parcel Packing Charge (+₹${_packingRate.round()})',
                                style: s.body(11.5, weight: FontWeight.w600),
                              ),
                              const Spacer(),
                              if (_includePacking)
                                SizedBox(
                                  width: 68,
                                  child: TextFormField(
                                    initialValue: _packingRate
                                        .round()
                                        .toString(),
                                    keyboardType: TextInputType.number,
                                    style: s.mono(11.5),
                                    decoration: const InputDecoration(
                                      isDense: true,
                                      contentPadding: EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 6,
                                      ),
                                      border: OutlineInputBorder(),
                                    ),
                                    onChanged: (v) => setState(
                                      () => _packingRate =
                                          double.tryParse(v) ?? 0,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              _modeBtn(s, 'cash', '💵 Cash'),
                              const SizedBox(width: 6),
                              _modeBtn(s, 'upi', '📱 UPI'),
                              const SizedBox(width: 6),
                              _modeBtn(s, 'card', '💳 Card'),
                            ],
                          ),
                          if (_paymentMode == 'cash') ...[
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _cashCtrl,
                                    keyboardType: TextInputType.number,
                                    onChanged: (_) => setState(() {}),
                                    decoration: InputDecoration(
                                      hintText: 'Cash received',
                                      isDense: true,
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                MoneyText(
                                  'Change: ${formatCounterRs(change)}',
                                  style: s.mono(
                                    11.5,
                                    weight: FontWeight.w800,
                                    color: change > 0 ? s.success : s.muted,
                                  ),
                                ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: s.tint,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: s.border),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                MoneyText(
                                  'Sub ${formatCounterRs(totals.subtotal)} · Tax ${formatCounterRs(totals.tax)}',
                                  style: s.body(11, color: s.muted),
                                ),
                                MoneyText(
                                  'Total ${formatCounterRs(totals.total)}',
                                  style: s.head(
                                    15,
                                    color: CashCounterStyle.brand,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                          FilledButton.icon(
                            onPressed: _cart.isEmpty || paymentMode == null
                                ? null
                                : () {
                                    Navigator.of(context).pop(
                                      TakeawayCollectResult(
                                        lines: _cart.values.toList(),
                                        customerName: _nameCtrl.text.trim(),
                                        customerPhone: _phoneCtrl.text.trim(),
                                        note: _noteCtrl.text.trim(),
                                        paymentMode: paymentMode,
                                        packingCharge: totals.packing,
                                        subtotal: totals.subtotal,
                                        taxAmount: totals.tax,
                                        total: totals.total,
                                        cashReceived: _paymentMode == 'cash'
                                            ? tendered
                                            : null,
                                      ),
                                    );
                                  },
                            style: FilledButton.styleFrom(
                              backgroundColor: s.success,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            icon: const Icon(
                              Icons.check_circle_rounded,
                              size: 18,
                            ),
                            label: MoneyText(
                              paymentMode == null
                                  ? 'Select payment mode'
                                  : 'Collect ${formatCounterRs(totals.total)}, Print Bill & Fire KOT',
                              style: s.body(
                                13,
                                weight: FontWeight.w800,
                                color: _cart.isEmpty || paymentMode == null
                                    ? s.muted
                                    : Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _catChip(CashCounterStyle s, String id, String label) {
    final active = _selectedCatId == id;
    return InkWell(
      onTap: () => setState(() => _selectedCatId = id),
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: active ? CashCounterStyle.brand : s.soft,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: s.body(
            11,
            weight: FontWeight.w700,
            color: active ? Colors.white : s.ink,
          ),
        ),
      ),
    );
  }

  Widget _modeBtn(CashCounterStyle s, String id, String label) {
    final active = _paymentMode == id;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _paymentMode = id),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: active ? s.brandSoft : s.soft,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: active ? CashCounterStyle.brand : s.border,
            ),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: s.body(
              11.5,
              weight: FontWeight.w800,
              color: active ? s.brandInk : s.ink,
            ),
          ),
        ),
      ),
    );
  }
}

class CounterReceiptPreviewDialog extends StatelessWidget {
  const CounterReceiptPreviewDialog({
    super.key,
    required this.title,
    required this.billData,
    required this.flags,
    this.onSendToPrinter,
  });

  final String title;
  final BillPrintData billData;
  final PrintFlags flags;
  final Future<void> Function()? onSendToPrinter;

  @override
  Widget build(BuildContext context) {
    final s = CashCounterStyle(context);
    final doc = buildBillReceipt(billData, flags);

    return Dialog(
      backgroundColor: s.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440, maxHeight: 680),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
              decoration: BoxDecoration(
                color: s.tint,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(14),
                ),
                border: Border(bottom: BorderSide(color: s.border)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.receipt_long_rounded, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      style: s.head(14.5),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Container(
                color: s.soft,
                padding: const EdgeInsets.all(14),
                child: SingleChildScrollView(
                  child: Center(child: ReceiptPreview(doc: doc, paperMm: 80)),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Close'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      onPressed: () async {
                        if (onSendToPrinter != null) {
                          await onSendToPrinter!();
                        }
                        await Printing.layoutPdf(
                          name: billData.billNo,
                          onLayout: (_) => renderReceiptPdf(doc, paper: '80'),
                        );
                        if (context.mounted) Navigator.of(context).pop();
                      },
                      style: FilledButton.styleFrom(
                        backgroundColor: CashCounterStyle.brand,
                      ),
                      icon: const Icon(Icons.print_rounded, size: 17),
                      label: const Text('Print Bill'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class CounterUpiQrDialog extends StatelessWidget {
  const CounterUpiQrDialog({
    super.key,
    required this.title,
    required this.amount,
    required this.companyName,
    required this.upiId,
  });

  final String title;
  final double amount;
  final String companyName;
  final String? upiId;

  @override
  Widget build(BuildContext context) {
    final s = CashCounterStyle(context);
    final cleanUpi = upiId?.trim() ?? '';
    final hasUpi = cleanUpi.isNotEmpty;
    final doc = hasUpi
        ? ReceiptDoc([QrLine(upiPayUrl(cleanUpi, companyName, amount))])
        : null;

    return AlertDialog(
      backgroundColor: s.surface,
      title: Text('UPI Payment · $title', style: s.head(15)),
      content: SizedBox(
        width: 300,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            MoneyText(
              formatCounterRs(amount),
              style: s.mono(
                26,
                weight: FontWeight.w800,
                color: CashCounterStyle.brand,
              ),
            ),
            const SizedBox(height: 10),
            if (doc != null)
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: s.border),
                ),
                child: ReceiptPreview(doc: doc, paperMm: 58),
              )
            else
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: s.warningBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'Configure your UPI ID in Settings -> Printing & Taxes to display a scannable dynamic QR code.',
                  style: s.body(12, color: s.warning),
                  textAlign: TextAlign.center,
                ),
              ),
            if (hasUpi) ...[
              const SizedBox(height: 8),
              Text('UPI ID: $cleanUpi', style: s.mono(11.5, color: s.muted)),
            ],
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Done'),
        ),
      ],
    );
  }
}

class CounterCashMovementDialog extends ConsumerStatefulWidget {
  const CounterCashMovementDialog({
    super.key,
    required this.companyId,
    required this.staffName,
  });

  final String companyId;
  final String staffName;

  @override
  ConsumerState<CounterCashMovementDialog> createState() =>
      _CounterCashMovementDialogState();
}

class _CounterCashMovementDialogState
    extends ConsumerState<CounterCashMovementDialog> {
  CashMovementKind _kind = CashMovementKind.cashIn;
  final _amtCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();

  @override
  void dispose() {
    _amtCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = CashCounterStyle(context);
    final regState = ref.watch(cashRegisterProvider(widget.companyId));
    final openSession = regState.openSession;

    return AlertDialog(
      backgroundColor: s.surface,
      title: Text('Cash In / Out Movement', style: s.head(15.5)),
      content: SizedBox(
        width: 360,
        child: openSession == null
            ? Text(
                'No Cash Register shift is currently open. Open a shift from the Cash Register screen first.',
                style: s.body(12.5, color: s.muted),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      _kindChip(s, CashMovementKind.cashIn, '+ Cash In'),
                      const SizedBox(width: 6),
                      _kindChip(s, CashMovementKind.pettyOut, '− Petty Out'),
                      const SizedBox(width: 6),
                      _kindChip(s, CashMovementKind.safeDrop, '⬇ Safe Drop'),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _amtCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Amount (₹)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _noteCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Reason / Note',
                      hintText: 'e.g. Change top-up / Milk / Ice',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        if (openSession != null)
          FilledButton(
            onPressed: () async {
              final amt = double.tryParse(_amtCtrl.text.trim()) ?? 0;
              if (amt <= 0) return;
              await ref
                  .read(cashRegisterProvider(widget.companyId).notifier)
                  .addMovement(
                    kind: _kind,
                    amount: amt,
                    note: _noteCtrl.text,
                    staffName: widget.staffName,
                  );
              if (context.mounted) Navigator.of(context).pop(true);
            },
            style: FilledButton.styleFrom(
              backgroundColor: CashCounterStyle.brand,
            ),
            child: const Text('Record'),
          ),
      ],
    );
  }

  Widget _kindChip(CashCounterStyle s, CashMovementKind kind, String label) {
    final active = _kind == kind;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _kind = kind),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: active ? s.brandSoft : s.soft,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: active ? CashCounterStyle.brand : s.border,
            ),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: s.body(
              11,
              weight: FontWeight.w800,
              color: active ? s.brandInk : s.ink,
            ),
          ),
        ),
      ),
    );
  }
}

class CounterShiftSummaryDialog extends ConsumerWidget {
  const CounterShiftSummaryDialog({
    super.key,
    required this.companyId,
    required this.todayBills,
  });

  final String companyId;
  final List<Bill> todayBills;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = CashCounterStyle(context);
    final reg = ref.watch(cashRegisterProvider(companyId));
    final live = reg.liveOpenSession;
    final paidBills = todayBills.where((b) => b.status == 'paid').toList();

    final cashSum =
        live?.cashSales ??
        paidBills.fold<double>(0, (sum, b) => sum + b.paidBy('cash'));
    final upiSum =
        live?.upiSales ??
        paidBills.fold<double>(0, (sum, b) => sum + b.paidBy('upi'));
    final cardSum =
        live?.cardSales ??
        paidBills.fold<double>(
          0,
          (sum, b) => sum + b.paidBy('card') + b.paidBy('split'),
        );
    final expectedDrawer = live?.expectedDrawerCash ?? cashSum;

    return AlertDialog(
      backgroundColor: s.surface,
      title: Row(
        children: [
          const Icon(Icons.summarize_rounded, size: 20),
          const SizedBox(width: 8),
          Text('Shift & Z-Report Summary', style: s.head(15.5)),
        ],
      ),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (live != null)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: s.successBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${live.registerNo} · ${live.shiftLabel} · Opened by ${live.openedBy}',
                  style: s.body(
                    11.5,
                    weight: FontWeight.w700,
                    color: s.success,
                  ),
                ),
              )
            else
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: s.warningBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'No open Cash Register shift — showing today\'s settled totals.',
                  style: s.body(
                    11.5,
                    weight: FontWeight.w700,
                    color: s.warning,
                  ),
                ),
              ),
            _row(s, 'Opening Float', formatCounterRs(live?.openingFloat ?? 0)),
            _row(s, 'Cash Sales', formatCounterRs(cashSum)),
            _row(s, 'UPI Sales', formatCounterRs(upiSum)),
            _row(s, 'Card / Multi Sales', formatCounterRs(cardSum)),
            if (live != null) ...[
              _row(s, '+ Cash In', formatCounterRs(live.totalCashIn)),
              _row(
                s,
                '− Cash Out / Drop',
                formatCounterRs(live.totalPettyOut + live.totalSafeDrop),
              ),
            ],
            Divider(color: s.border),
            _row(
              s,
              'Expected Cash in Drawer',
              formatCounterRs(expectedDrawer),
              bold: true,
            ),
            _row(
              s,
              'Total Gross Sales (${paidBills.length} bills)',
              formatCounterRs(cashSum + upiSum + cardSum),
              bold: true,
            ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }

  Widget _row(
    CashCounterStyle s,
    String label,
    String value, {
    bool bold = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: s.body(
              bold ? 12.5 : 12,
              weight: bold ? FontWeight.w800 : FontWeight.w500,
              color: bold ? s.ink : s.muted,
            ),
          ),
          MoneyText(value, style: s.mono(bold ? 13 : 12, weight: FontWeight.w800)),
        ],
      ),
    );
  }
}
