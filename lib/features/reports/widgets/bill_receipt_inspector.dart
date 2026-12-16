import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../../../core/backend/backend.dart';
import '../../../core/utils/api_helper.dart';
import '../../../models/models.dart';
import 'bills_style.dart';
import '../../../core/access/access_guard.dart';
import '../../printing/receipt_rasterizer.dart';
import 'package:cafe/core/widgets/money_text.dart';

/// Right-hand sticky receipt inspector (or modal sheet on narrow screens).
class BillReceiptInspector extends StatefulWidget {
  const BillReceiptInspector({
    super.key,
    required this.bill,
    required this.companyName,
    required this.canEdit,
    required this.canCancel,
    required this.onEdit,
    required this.onCancel,
    this.showCloseButton = false,
  });

  final Bill? bill;
  final String companyName;
  final bool canEdit;
  final bool canCancel;
  final VoidCallback onEdit;
  final VoidCallback onCancel;
  final bool showCloseButton;

  @override
  State<BillReceiptInspector> createState() => _BillReceiptInspectorState();
}

class _BillReceiptInspectorState extends State<BillReceiptInspector> {
  String? _busyAction;

  Future<void> _runAction(String action, Future<void> Function() task) async {
    if (_busyAction != null) return;
    setState(() => _busyAction = action);
    try {
      await task();
    } finally {
      if (mounted) setState(() => _busyAction = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = BillsTokens.of(context);
    final b = widget.bill;
    if (b == null) {
      return Container(
        padding: const EdgeInsets.all(28),
        decoration: t.cardDecoration(radius: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.receipt_outlined, size: 42, color: t.subtle),
            const SizedBox(height: 10),
            Text(
              'Select a bill to inspect receipt details',
              textAlign: TextAlign.center,
              style: t.body(13, color: t.muted),
            ),
          ],
        ),
      );
    }

    final isVoid = b.isCancelled;
    final dateText = b.createdAt != null
        ? DateFormat('dd MMM, hh:mm a').format(b.createdAt!.toLocal())
        : '—';
    final (cgst, sgst) = _gstSplit(b);
    final billLabel = b.billNumber ?? b.id.substring(0, 8);

    return Container(
      decoration: t.cardDecoration(radius: 20),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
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
                        'RECEIPT INSPECTOR',
                        style: t.body(10, weight: FontWeight.w700, color: t.muted)
                            .copyWith(letterSpacing: 0.8),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Flexible(
                            child: SelectionArea(
                              child: Text(
                                '#$billLabel',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: t.mono(18, weight: FontWeight.w700),
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          IconButton(
                            icon: Icon(Icons.copy_rounded, size: 15, color: t.muted),
                            tooltip: 'Copy Bill #',
                            visualDensity: VisualDensity.compact,
                            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                            padding: EdgeInsets.zero,
                            onPressed: () {
                              Clipboard.setData(ClipboardData(text: billLabel));
                              AppFeedback.success(context, 'Copied #$billLabel');
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                BillStatusPill(bill: b),
                if (widget.showCloseButton) ...[
                  const SizedBox(width: 6),
                  IconButton(
                    icon: Icon(Icons.close_rounded, size: 18, color: t.muted),
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: t.receiptPaper,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: t.receiptEdge),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (isVoid) ...[
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                      decoration: BoxDecoration(
                        color: t.dangerBg,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.cancel_rounded, size: 16, color: t.danger),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              'This bill has been voided and excluded from revenue totals.',
                              style: t.body(11.5, weight: FontWeight.w700, color: t.danger),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  Row(
                    children: [
                      Expanded(child: _metaCell(t, 'DATE & TIME', Text(dateText, style: t.body(12, weight: FontWeight.w600, tabular: true)))),
                      const SizedBox(width: 10),
                      Expanded(child: _metaCell(t, 'PAYMENT MODE', Align(alignment: Alignment.centerLeft, child: PaymentModePill(mode: b.paymentMode)))),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _metaCell(
                          t,
                          'ORDER SOURCE',
                          Text(billSourceLabel(b, verbose: true), style: t.body(12, weight: FontWeight.w600)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _metaCell(
                          t,
                          'LINE ITEMS',
                          Text(
                            '${b.items.fold<int>(0, (s, i) => s + i.qty.round())} items',
                            style: t.body(12, weight: FontWeight.w600, tabular: true),
                          ),
                        ),
                      ),
                    ],
                  ),
                  _dashedDivider(t),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 240),
                    child: b.items.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Text(
                              'No line items recorded.',
                              style: t.body(12.5, color: t.muted),
                              textAlign: TextAlign.center,
                            ),
                          )
                        : ListView.separated(
                            shrinkWrap: true,
                            itemCount: b.items.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 9),
                            itemBuilder: (_, idx) => _itemLine(t, b.items[idx]),
                          ),
                  ),
                  _dashedDivider(t),
                  _totalRow(t, 'Subtotal', formatInr(b.subtotal, decimals: 2)),
                  if (b.taxAmount > 0) ...[
                    const SizedBox(height: 5),
                    _totalRow(t, 'CGST', formatInr(cgst, decimals: 2)),
                    const SizedBox(height: 5),
                    _totalRow(t, 'SGST', formatInr(sgst, decimals: 2)),
                  ],
                  if (b.discountAmount > 0) ...[
                    const SizedBox(height: 5),
                    _totalRow(
                      t,
                      'Discount',
                      '-${formatInr(b.discountAmount, decimals: 2)}',
                      valueColor: t.danger,
                    ),
                  ],
                  const SizedBox(height: 10),
                  _HighlightedTotalBox(
                    t: t,
                    label: isVoid ? 'Voided Amount' : 'Total Paid',
                    amountText: formatInr(b.totalAmount, decimals: 2),
                    amountFontSize: 22,
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _actionButton(
                        t,
                        icon: Icons.print_outlined,
                        label: 'Print Receipt',
                        loading: _busyAction == 'print',
                        onTap: _busyAction != null
                            ? null
                            : () => _runAction(
                                  'print',
                                  () => showThermalReceiptPreview(
                                    context,
                                    b,
                                    widget.companyName,
                                  ),
                                ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _actionButton(
                        t,
                        icon: Icons.download_rounded,
                        label: 'Download PDF',
                        loading: _busyAction == 'pdf',
                        onTap: _busyAction != null
                            ? null
                            : () => _runAction(
                                  'pdf',
                                  () => shareSingleBillPdf(
                                    context,
                                    b,
                                    widget.companyName,
                                  ),
                                ),
                      ),
                    ),
                  ],
                ),
                if (!isVoid && (widget.canEdit || widget.canCancel)) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      if (widget.canEdit)
                        Expanded(
                          child: _actionButton(
                            t,
                            icon: Icons.edit_outlined,
                            label: 'Edit Bill',
                            foreground: t.brand,
                            borderColor: t.brand.withValues(alpha: 0.4),
                            onTap: _busyAction != null ? null : widget.onEdit,
                          ),
                        ),
                      if (widget.canEdit && widget.canCancel) const SizedBox(width: 8),
                      if (widget.canCancel)
                        Expanded(
                          child: _actionButton(
                            t,
                            icon: Icons.cancel_outlined,
                            label: 'Cancel Bill',
                            foreground: t.danger,
                            background: t.dangerBg,
                            borderColor: t.danger.withValues(alpha: 0.3),
                            onTap: _busyAction != null ? null : widget.onCancel,
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  (double, double) _gstSplit(Bill b) {
    final cgstSum = b.items.fold<double>(0, (s, i) => s + i.cgstAmount);
    final sgstSum = b.items.fold<double>(0, (s, i) => s + i.sgstAmount);
    if (cgstSum + sgstSum > 0) return (cgstSum, sgstSum);
    return (b.taxAmount / 2, b.taxAmount / 2);
  }

  Widget _metaCell(BillsTokens t, String label, Widget value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: t.body(10, weight: FontWeight.w700, color: t.muted)
              .copyWith(letterSpacing: 0.4),
        ),
        const SizedBox(height: 3),
        value,
      ],
    );
  }

  Widget _dashedDivider(BillsTokens t) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: LayoutBuilder(
        builder: (_, constraints) {
          final count = (constraints.maxWidth / 7).floor().clamp(10, 80);
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: List.generate(
              count,
              (_) => Container(width: 4, height: 1, color: t.receiptEdge),
            ),
          );
        },
      ),
    );
  }

  Widget _itemLine(BillsTokens t, BillItem item) {
    final qtyStr = item.qty == item.qty.roundToDouble()
        ? '${item.qty.toInt()}×'
        : '${item.qty}×';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          constraints: const BoxConstraints(minWidth: 28),
          height: 24,
          padding: const EdgeInsets.symmetric(horizontal: 5),
          decoration: BoxDecoration(
            color: t.soft,
            borderRadius: BorderRadius.circular(7),
          ),
          alignment: Alignment.center,
          child: Text(qtyStr, style: t.body(11.5, weight: FontWeight.w700, tabular: true)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.itemName ?? 'Item',
                style: t.body(13, weight: FontWeight.w600),
              ),
              MoneyText(
                '${formatInr(item.rate)} each${item.taxPercentage > 0 ? ' · ${item.taxPercentage.toStringAsFixed(item.taxPercentage % 1 == 0 ? 0 : 1)}% GST' : ''}',
                style: t.body(11, color: t.muted, tabular: true),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        MoneyText(
          formatInr(item.total, decimals: 2),
          style: t.body(13, weight: FontWeight.w700, tabular: true),
        ),
      ],
    );
  }

  Widget _totalRow(
    BillsTokens t,
    String label,
    String value, {
    Color? valueColor,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: t.body(12.5, color: t.muted)),
        MoneyText(
          value,
          style: t.body(12.5, weight: FontWeight.w600, color: valueColor ?? t.ink, tabular: true),
        ),
      ],
    );
  }

  Widget _actionButton(
    BillsTokens t, {
    required IconData icon,
    required String label,
    required VoidCallback? onTap,
    bool loading = false,
    Color? foreground,
    Color? background,
    Color? borderColor,
  }) {
    return OutlinedButton.icon(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 38),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        backgroundColor: background ?? t.surface,
        foregroundColor: foreground ?? t.ink,
        side: BorderSide(color: borderColor ?? t.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
      ),
      icon: loading
          ? SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: foreground ?? t.ink,
              ),
            )
          : Icon(icon, size: 16),
      label: MoneyText(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: t.body(12.5, weight: FontWeight.w600, color: foreground ?? t.ink),
      ),
    );
  }
}

/// Opens the Receipt Inspector inside a centered dialog (tablet) or bottom sheet
/// (compact mobile) when there is not enough width for the sticky side pane.
Future<void> showBillInspectorModal(
  BuildContext context, {
  required Bill bill,
  required String companyName,
  required bool canEdit,
  required bool canCancel,
  required VoidCallback onEdit,
  required VoidCallback onCancel,
}) {
  final width = MediaQuery.sizeOf(context).width;
  if (width >= 600) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: SingleChildScrollView(
            child: BillReceiptInspector(
              bill: bill,
              companyName: companyName,
              canEdit: canEdit,
              canCancel: canCancel,
              showCloseButton: true,
              onEdit: () {
                Navigator.pop(ctx);
                onEdit();
              },
              onCancel: () {
                Navigator.pop(ctx);
                onCancel();
              },
            ),
          ),
        ),
      ),
    );
  }

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => Padding(
      padding: const EdgeInsets.only(top: 40),
      child: SingleChildScrollView(
        child: BillReceiptInspector(
          bill: bill,
          companyName: companyName,
          canEdit: canEdit,
          canCancel: canCancel,
          showCloseButton: true,
          onEdit: () {
            Navigator.pop(ctx);
            onEdit();
          },
          onCancel: () {
            Navigator.pop(ctx);
            onCancel();
          },
        ),
      ),
    ),
  );
}

/// Builds 80mm thermal PDF bytes for a single [bill].
Future<Uint8List> _buildSingleBillPdf(Bill bill, String companyName) async {
  final theme = await PdfTextHelper.tryLoadUnicodeTheme();
  final itemLabels = [
    for (final item in bill.items)
      '${item.qty.toStringAsFixed(item.qty % 1 == 0 ? 0 : 1)}x ${item.itemName ?? 'Item'}',
  ];
  final cache = await PdfTextHelper.cacheNonLatin([
    (companyName.toUpperCase(), true, PdfColors.black.toInt()),
    for (final label in itemLabels) (label, false, PdfColors.black.toInt()),
  ]);

  String money(num v) =>
      theme == null ? 'Rs ${v.toStringAsFixed(2)}' : '₹${v.toStringAsFixed(2)}';
  final billNo = bill.billNumber ?? bill.id.substring(0, 8);
  final dateStr = bill.createdAt != null
      ? DateFormat('dd MMM yyyy, hh:mm a').format(bill.createdAt!.toLocal())
      : '—';

  pw.Widget row(String a, String b, {pw.TextStyle? style}) => pw.Row(
    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
    children: [
      pw.Expanded(
        child: PdfTextHelper.cachedWidget(a, cache, style: style),
      ),
      pw.SizedBox(width: 8),
      pw.Text(b, style: style),
    ],
  );

  final doc = pw.Document();
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.roll80,
      theme: theme,
      build: (_) => pw.Column(
        mainAxisSize: pw.MainAxisSize.min,
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          PdfTextHelper.cachedWidget(
            companyName.toUpperCase(),
            cache,
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 2),
          pw.Text(
            'Tax Invoice / Receipt',
            textAlign: pw.TextAlign.center,
            style: const pw.TextStyle(fontSize: 9),
          ),
          pw.Divider(borderStyle: pw.BorderStyle.dashed),
          row('Bill: #$billNo', bill.paymentMode.toUpperCase(),
              style: const pw.TextStyle(fontSize: 9)),
          row(dateStr, billSourceLabel(bill),
              style: const pw.TextStyle(fontSize: 8.5)),
          pw.Divider(borderStyle: pw.BorderStyle.dashed),
          for (final item in bill.items)
            row(
              '${item.qty.toStringAsFixed(item.qty % 1 == 0 ? 0 : 1)}x ${item.itemName ?? 'Item'}',
              money(item.total),
              style: const pw.TextStyle(fontSize: 9),
            ),
          pw.Divider(borderStyle: pw.BorderStyle.dashed),
          row('Subtotal', money(bill.subtotal),
              style: const pw.TextStyle(fontSize: 9)),
          if (bill.taxAmount > 0)
            row('GST', money(bill.taxAmount),
                style: const pw.TextStyle(fontSize: 9)),
          if (bill.discountAmount > 0)
            row('Discount', '-${money(bill.discountAmount)}',
                style: const pw.TextStyle(fontSize: 9)),
          pw.SizedBox(height: 4),
          row(
            'TOTAL',
            money(bill.totalAmount),
            style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
          ),
          pw.Divider(borderStyle: pw.BorderStyle.dashed),
          pw.Text(
            bill.isCancelled ? '*** VOIDED BILL ***' : 'Thank you! Visit again.',
            textAlign: pw.TextAlign.center,
            style: const pw.TextStyle(fontSize: 9),
          ),
        ],
      ),
    ),
  );
  return doc.save();
}

/// Shares/downloads a single bill PDF.
Future<void> shareSingleBillPdf(
  BuildContext context,
  Bill bill,
  String companyName,
) async {
  if (!await ensureAccess(context, 'bill.print') || !context.mounted) return;
  try {
    final bytes = await _buildSingleBillPdf(
      bill,
      companyName,
    ).timeout(const Duration(seconds: 25));
    final label = (bill.billNumber ?? bill.id.substring(0, 8))
        .replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    await Printing.sharePdf(
      bytes: bytes,
      filename: 'Invoice_$label.pdf',
    ).timeout(const Duration(seconds: 30));
  } catch (e) {
    if (context.mounted) {
      AppFeedback.toast(
        context,
        'Failed to export invoice PDF: ${friendlyApiError(e)}',
        isError: true,
      );
    }
  }
}

/// Shows an 80mm thermal receipt preview dialog with a Print button.
Future<void> showThermalReceiptPreview(
  BuildContext context,
  Bill bill,
  String companyName,
) async {
  if (!await ensureAccess(context, 'bill.print') || !context.mounted) return;
  final t = BillsTokens.of(context);
  final billNo = bill.billNumber ?? bill.id.substring(0, 8);
  final dateStr = bill.createdAt != null
      ? DateFormat('dd MMM, hh:mm a').format(bill.createdAt!.toLocal())
      : '—';

  return showDialog<void>(
    context: context,
    builder: (ctx) {
      var printing = false;
      return StatefulBuilder(
        builder: (ctx, setLocal) => Dialog(
          backgroundColor: t.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 12, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '80mm Thermal Receipt',
                          style: t.body(16, weight: FontWeight.w700),
                        ),
                      ),
                      IconButton(
                        icon: Icon(Icons.close_rounded, color: t.muted, size: 18),
                        onPressed: printing ? null : () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: t.border),
                Padding(
                  padding: const EdgeInsets.all(18),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFDF8),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFE5E7EB)),
                    ),
                    child: DefaultTextStyle(
                      style: t.mono(11.5, weight: FontWeight.w500, color: const Color(0xFF111827)),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            companyName.toUpperCase(),
                            textAlign: TextAlign.center,
                            style: t.mono(13.5, weight: FontWeight.w700, color: const Color(0xFF111827)),
                          ),
                          const Text('Tax Invoice / Receipt', textAlign: TextAlign.center),
                          const Divider(height: 16, color: Color(0xFF9CA3AF)),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('Bill: #$billNo'),
                              Text(bill.paymentMode.toUpperCase()),
                            ],
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(dateStr),
                              Text(billSourceLabel(bill)),
                            ],
                          ),
                          const Divider(height: 16, color: Color(0xFF9CA3AF)),
                          for (final it in bill.items)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 1.5),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${it.qty.toStringAsFixed(it.qty % 1 == 0 ? 0 : 1)}x ${it.itemName ?? 'Item'}',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(it.total.toStringAsFixed(2)),
                                ],
                              ),
                            ),
                          const Divider(height: 16, color: Color(0xFF9CA3AF)),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Subtotal'),
                              Text(bill.subtotal.toStringAsFixed(2)),
                            ],
                          ),
                          if (bill.taxAmount > 0)
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text('CGST + SGST'),
                                Text(bill.taxAmount.toStringAsFixed(2)),
                              ],
                            ),
                          if (bill.discountAmount > 0)
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text('Discount'),
                                Text('-${bill.discountAmount.toStringAsFixed(2)}'),
                              ],
                            ),
                          const SizedBox(height: 4),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'TOTAL',
                                style: t.mono(13, weight: FontWeight.w700, color: const Color(0xFF111827)),
                              ),
                              MoneyText(
                                formatInr(bill.totalAmount, decimals: 2),
                                style: t.mono(13, weight: FontWeight.w700, color: const Color(0xFF111827)),
                              ),
                            ],
                          ),
                          const Divider(height: 16, color: Color(0xFF9CA3AF)),
                          Text(
                            bill.isCancelled ? '*** VOIDED BILL ***' : 'Thank you! Visit again.',
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
                  decoration: BoxDecoration(
                    color: t.soft,
                    borderRadius: const BorderRadius.vertical(bottom: Radius.circular(20)),
                    border: Border(top: BorderSide(color: t.border)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      OutlinedButton(
                        onPressed: printing ? null : () => Navigator.pop(ctx),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 38),
                          side: BorderSide(color: t.border),
                          foregroundColor: t.ink,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        child: const Text('Close'),
                      ),
                      const SizedBox(width: 10),
                      ElevatedButton.icon(
                        onPressed: printing
                            ? null
                            : () async {
                                setLocal(() => printing = true);
                                try {
                                  await Printing.layoutPdf(
                                    name: 'Bill_$billNo',
                                    format: PdfPageFormat.roll80,
                                    onLayout: (_) => _buildSingleBillPdf(bill, companyName),
                                  ).timeout(const Duration(seconds: 30));
                                } catch (e) {
                                  if (context.mounted) {
                                    AppFeedback.toast(
                                      context,
                                      'Print failed: ${friendlyApiError(e)}',
                                      isError: true,
                                    );
                                  }
                                } finally {
                                  if (ctx.mounted) setLocal(() => printing = false);
                                }
                              },
                        style: ElevatedButton.styleFrom(
                          minimumSize: const Size(0, 38),
                          backgroundColor: t.brand,
                          foregroundColor: t.isDark ? Colors.black : Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        icon: printing
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.print_rounded, size: 16),
                        label: const Text('Print Now'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// Confirms and voids a bill via [Backend.cancelBill], then invokes [onSuccess].
Future<void> confirmAndCancelBill(
  BuildContext context, {
  required Bill bill,
  required Future<void> Function() onSuccess,
}) async {
  final t = BillsTokens.of(context);
  final billNo = bill.billNumber ?? bill.id.substring(0, 8);
  final cancelled = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      var cancelling = false;
      String? dialogError;
      return StatefulBuilder(
        builder: (ctx, setLocal) => PopScope(
          canPop: !cancelling,
          child: AlertDialog(
            backgroundColor: t.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: t.dangerBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.cancel_rounded, color: t.danger, size: 20),
                ),
                const SizedBox(width: 10),
                Text('Cancel Bill?', style: t.body(17, weight: FontWeight.w800)),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                MoneyText(
                  'Bill #$billNo (${formatInr(bill.totalAmount, decimals: 2)}) will be marked CANCELLED and excluded from revenue totals. It stays visible in the audit ledger.',
                  style: t.body(13, color: t.muted),
                ),
                if (dialogError != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    dialogError!,
                    style: t.body(12.5, weight: FontWeight.w600, color: t.danger),
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: cancelling ? null : () => Navigator.pop(ctx, false),
                child: Text(
                  'Keep Bill',
                  style: t.body(13, weight: FontWeight.w600, color: t.muted),
                ),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: t.danger,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: cancelling
                    ? null
                    : () async {
                        setLocal(() {
                          cancelling = true;
                          dialogError = null;
                        });
                        try {
                          await safeApiCall(
                            () => Backend.cancelBill(billId: bill.id),
                            timeout: const Duration(seconds: 20),
                          );
                          await onSuccess().timeout(const Duration(seconds: 20));
                          if (ctx.mounted) Navigator.pop(ctx, true);
                        } catch (e) {
                          if (ctx.mounted) {
                            setLocal(() => dialogError = friendlyApiError(e));
                          }
                        } finally {
                          if (ctx.mounted) setLocal(() => cancelling = false);
                        }
                      },
                child: cancelling
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(
                        'Cancel Bill',
                        style: t.body(13, weight: FontWeight.w700, color: Colors.white),
                      ),
              ),
            ],
          ),
        ),
      );
    },
  );

  if (cancelled == true && context.mounted) {
    AppFeedback.success(context, 'Bill #$billNo cancelled');
  }
}

/// Opens the live quantity/item editor for [bill] and persists via [Backend.updateBill].
Future<void> showBillEditModal(
  BuildContext context, {
  required Bill bill,
  required Future<void> Function() onSaved,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(18),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: _BillEditDialogBody(bill: bill, onSaved: onSaved),
      ),
    ),
  );
}

class _BillEditDialogBody extends StatefulWidget {
  const _BillEditDialogBody({required this.bill, required this.onSaved});

  final Bill bill;
  final Future<void> Function() onSaved;

  @override
  State<_BillEditDialogBody> createState() => _BillEditDialogBodyState();
}

class _BillEditDialogBodyState extends State<_BillEditDialogBody> {
  late final Map<String, double> _qty;
  final Set<String> _removed = {};
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _qty = {for (final it in widget.bill.items) it.id: it.qty};
  }

  List<BillItem> get _remaining =>
      widget.bill.items.where((it) => !_removed.contains(it.id)).toList();

  double get _subtotal => _remaining.fold(
    0.0,
    (sum, it) => sum + (_qty[it.id] ?? it.qty) * it.rate,
  );

  double get _tax => _remaining.fold(
    0.0,
    (sum, it) => sum + (_qty[it.id] ?? it.qty) * it.rate * (it.taxPercentage / 100),
  );

  double get _total {
    final t = _subtotal + _tax - widget.bill.discountAmount;
    return t < 0 ? 0 : t;
  }

  Future<void> _save() async {
    if (_saving || _remaining.isEmpty) return;
    setState(() => _saving = true);
    try {
      final items = _remaining
          .map(
            (it) => {
              'id': it.id,
              'qty': _qty[it.id] ?? it.qty,
              'rate': it.rate,
              'gst_rate': it.taxPercentage,
            },
          )
          .toList();
      await safeApiCall(
        () => Backend.updateBill(
          billId: widget.bill.id,
          items: items,
          removedItemIds: _removed.toList(),
          discountAmount: widget.bill.discountAmount,
        ),
        timeout: const Duration(seconds: 20),
      );
      await widget.onSaved().timeout(const Duration(seconds: 20));
      if (mounted) {
        Navigator.pop(context);
        AppFeedback.success(
          context,
          'Bill #${widget.bill.billNumber ?? '-'} updated',
        );
      }
    } catch (e) {
      if (mounted) {
        AppFeedback.toast(
          context,
          'Failed to update bill: ${friendlyApiError(e)}',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = BillsTokens.of(context);
    final billNo = widget.bill.billNumber ?? '-';

    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: t.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 12, 14),
            child: Row(
              children: [
                Icon(Icons.edit_outlined, color: t.brand, size: 19),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Edit Bill #$billNo',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.body(17, weight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.close_rounded, color: t.muted, size: 18),
                  onPressed: _saving ? null : () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: t.border),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_remaining.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Text(
                        'All items removed — cancel the bill instead.',
                        style: t.body(13, color: t.danger),
                      ),
                    )
                  else
                    for (var i = 0; i < _remaining.length; i++) ...[
                      _editLine(t, _remaining[i]),
                      if (i < _remaining.length - 1)
                        Divider(height: 18, color: t.border),
                    ],
                  const SizedBox(height: 14),
                  Divider(height: 1, color: t.border),
                  const SizedBox(height: 12),
                  _summaryLine(t, 'Subtotal', formatInr(_subtotal, decimals: 2)),
                  if (_tax > 0) ...[
                    const SizedBox(height: 4),
                    _summaryLine(t, 'Tax', formatInr(_tax, decimals: 2)),
                  ],
                  if (widget.bill.discountAmount > 0) ...[
                    const SizedBox(height: 4),
                    _summaryLine(
                      t,
                      'Discount',
                      '-${formatInr(widget.bill.discountAmount, decimals: 2)}',
                      color: t.danger,
                    ),
                  ],
                  const SizedBox(height: 10),
                  _HighlightedTotalBox(
                    t: t,
                    label: 'New Total',
                    amountText: formatInr(_total, decimals: 2),
                    amountFontSize: 20,
                  ),
                ],
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
            decoration: BoxDecoration(
              color: t.soft,
              border: Border(top: BorderSide(color: t.border)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton(
                  onPressed: _saving ? null : () => Navigator.pop(context),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 38),
                    side: BorderSide(color: t.border),
                    foregroundColor: t.ink,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: const Text('Discard'),
                ),
                const SizedBox(width: 10),
                ElevatedButton(
                  onPressed: (_saving || _remaining.isEmpty) ? null : _save,
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size(0, 38),
                    backgroundColor: t.brand,
                    foregroundColor: t.isDark ? Colors.black : Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: _saving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(
                          'Save Changes',
                          style: t.body(
                            13,
                            weight: FontWeight.w700,
                            color: t.isDark ? Colors.black : Colors.white,
                          ),
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _editLine(BillsTokens t, BillItem it) {
    final qty = _qty[it.id] ?? it.qty;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(it.itemName ?? 'Item', style: t.body(13.5, weight: FontWeight.w600)),
              MoneyText('${formatInr(it.rate)} each', style: t.body(11.5, color: t.muted, tabular: true)),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: t.soft,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _qtyBtn(t, Icons.remove_rounded, () {
                final next = qty - 1;
                setState(() {
                  if (next <= 0) {
                    _removed.add(it.id);
                  } else {
                    _qty[it.id] = next;
                  }
                });
              }),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text(
                  qty.toStringAsFixed(0),
                  style: t.body(13.5, weight: FontWeight.w700, tabular: true),
                ),
              ),
              _qtyBtn(t, Icons.add_rounded, () => setState(() => _qty[it.id] = qty + 1)),
            ],
          ),
        ),
        IconButton(
          icon: Icon(Icons.close_rounded, size: 17, color: t.danger),
          tooltip: 'Remove item',
          onPressed: () => setState(() => _removed.add(it.id)),
        ),
      ],
    );
  }

  Widget _qtyBtn(BillsTokens t, IconData icon, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(7),
      child: Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: t.border),
        ),
        child: Icon(icon, size: 15, color: t.ink),
      ),
    );
  }

  Widget _summaryLine(BillsTokens t, String label, String val, {Color? color}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: t.body(12.5, color: t.muted)),
        MoneyText(val, style: t.body(12.5, weight: FontWeight.w600, color: color ?? t.ink, tabular: true)),
      ],
    );
  }
}

class _HighlightedTotalBox extends StatelessWidget {
  const _HighlightedTotalBox({
    required this.t,
    required this.label,
    required this.amountText,
    required this.amountFontSize,
  });

  final BillsTokens t;
  final String label;
  final String amountText;
  final double amountFontSize;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: t.brandSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.body(13, weight: FontWeight.w700, color: t.brandInk),
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: MoneyText(
                amountText,
                style: t.heading(amountFontSize, color: t.brand).copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
