import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../../../core/utils/api_helper.dart';
import '../../printing/bill_printing.dart';
import '../../printing/receipt_rasterizer.dart';
import '../../../models/company_settings.dart';
import '../../../models/counter_billing.dart';
import '../../../models/models.dart';
import '../../../core/access/access_guard.dart';
import '../../../models/access.dart';
import 'counter_style.dart';
import 'package:cafe/core/widgets/money_text.dart';

/// Payload returned by [CounterBillDialog] to persist settlement or pre-bill.
class CounterBillSubmission {
  const CounterBillSubmission({
    required this.selectedCovers,
    required this.splitMode,
    required this.discountKind,
    required this.discountValue,
    required this.paymentMode,
    required this.printOnly,
    required this.groups,
    this.cashReceived,
  });

  final List<CoverSummary> selectedCovers;
  final BillSplitMode splitMode;
  final DiscountKind discountKind;
  final double discountValue;
  final String paymentMode;
  final bool printOnly;
  final double? cashReceived;
  final List<ComputedBillGroup> groups;
}

/// Prints one or more computed 80mm thermal receipts using the `printing` plugin.
/// Safely no-ops or toasts cleanly if the host platform has no print service.
Future<void> printCounterBillsPdf(
  BuildContext context, {
  required String companyName,
  required String tableName,
  required List<ComputedBillGroup> groups,
  required String billNumber,
  required CompanySettings settings,
  required bool printOnly,
  required String paymentMode,
  String? waiterName,
  DiscountKind discountKind = DiscountKind.flat,
  double? discountValue,
  double? cashReceived,
  bool isReprint = false,
}) async {
  if (groups.isEmpty) return;

  // A bill printer set for this device prints directly (thermal / installed
  // printer). With none set, fall through to the print dialog exactly as before.
  final thermal = await printCounterBillsThermal(
    context,
    companyId: settings.companyId,
    groups: groups,
    billNumber: billNumber,
    settings: settings,
    printOnly: printOnly,
    paymentMode: paymentMode,
    tableName: tableName,
    discountKind: discountKind,
    discountValue:
        discountValue ?? groups.fold<double>(0, (s, g) => s + g.discountAmount),
    waiterName: waiterName,
    cashReceived: cashReceived,
    isDuplicate: isReprint,
  );
  if (!thermal.skipped) {
    if (context.mounted) {
      final message = thermal.message('Bill $billNumber');
      if (thermal.allSent) {
        AppFeedback.success(context, message);
      } else {
        AppFeedback.warn(context, message);
      }
    }
    return;
  }

  try {
    final theme = await PdfTextHelper.tryLoadUnicodeTheme();

    String money(num v) => theme == null
        ? 'Rs ${v.toStringAsFixed(2)}'
        : '₹${v.toStringAsFixed(2)}';

    final nowStr = DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.now());
    final doc = pw.Document();

    for (var i = 0; i < groups.length; i++) {
      final g = groups[i];
      final receiptNo = groups.length == 1
          ? (billNumber.isNotEmpty ? billNumber : 'BILL')
          : (g.covers.first.billNumber ?? '$billNumber-${i + 1}');
      final coverLabel = g.covers.map((c) => c.displayName).join(', ');

      pw.Widget row(String a, String b, {pw.TextStyle? style}) => pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Expanded(child: pw.Text(a, style: style)),
          pw.SizedBox(width: 8),
          pw.Text(b, style: style),
        ],
      );

      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.roll80,
          theme: theme,
          build: (_) => pw.Column(
            mainAxisSize: pw.MainAxisSize.min,
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.Text(
                companyName.toUpperCase(),
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(
                  fontSize: 12,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              if (settings.fssaiNo != null && settings.fssaiNo!.isNotEmpty)
                pw.Text(
                  'FSSAI: ${settings.fssaiNo}',
                  textAlign: pw.TextAlign.center,
                  style: const pw.TextStyle(fontSize: 8),
                ),
              pw.Text(
                printOnly ? 'PROVISIONAL BILL' : 'TAX INVOICE / RECEIPT',
                textAlign: pw.TextAlign.center,
                style: const pw.TextStyle(fontSize: 9),
              ),
              pw.Divider(borderStyle: pw.BorderStyle.dashed),
              row(
                'Bill: #$receiptNo',
                printOnly ? 'UNPAID' : paymentMode.toUpperCase(),
                style: const pw.TextStyle(fontSize: 9),
              ),
              row(
                'Table $tableName · $coverLabel',
                'Pax ${g.pax}',
                style: const pw.TextStyle(fontSize: 8.5),
              ),
              if (waiterName != null && waiterName.isNotEmpty)
                row('Server', waiterName,
                    style: const pw.TextStyle(fontSize: 8.5)),
              pw.Text(nowStr, style: const pw.TextStyle(fontSize: 8)),
              pw.Divider(borderStyle: pw.BorderStyle.dashed),
              for (final item in g.lines)
                row(
                  '${item.qty}x ${item.name}',
                  money(item.lineTotal),
                  style: const pw.TextStyle(fontSize: 9),
                ),
              pw.Divider(borderStyle: pw.BorderStyle.dashed),
              row('Subtotal', money(g.subtotal),
                  style: const pw.TextStyle(fontSize: 9)),
              if (g.discountAmount > 0)
                row('Discount', '-${money(g.discountAmount)}',
                    style: const pw.TextStyle(fontSize: 9)),
              if (settings.gstType == GstType.regular && g.taxTotal > 0) ...[
                row(g.taxIncluded ? 'CGST (incl.)' : 'CGST', money(g.cgst),
                    style: const pw.TextStyle(fontSize: 8.5)),
                row(g.taxIncluded ? 'SGST (incl.)' : 'SGST', money(g.sgst),
                    style: const pw.TextStyle(fontSize: 8.5)),
              ],
              if (g.serviceCharge > 0)
                row('Service Charge', money(g.serviceCharge),
                    style: const pw.TextStyle(fontSize: 8.5)),
              if (g.roundOff.abs() > 0.001)
                row(
                  'Round off',
                  '${g.roundOff >= 0 ? '+' : ''}${money(g.roundOff)}',
                  style: const pw.TextStyle(fontSize: 8.5),
                ),
              pw.SizedBox(height: 3),
              row(
                'TOTAL',
                money(g.total),
                style: pw.TextStyle(
                  fontSize: 11,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              if (settings.gstType == GstType.composition) ...[
                pw.SizedBox(height: 3),
                pw.Text(
                  'Composition dealer · not eligible to collect tax',
                  textAlign: pw.TextAlign.center,
                  style: const pw.TextStyle(fontSize: 7.5),
                ),
              ],
              if (!printOnly &&
                  paymentMode.toLowerCase() == 'upi' &&
                  settings.upiId != null &&
                  settings.upiId!.isNotEmpty) ...[
                pw.SizedBox(height: 3),
                pw.Text(
                  'UPI: ${settings.upiId}',
                  textAlign: pw.TextAlign.center,
                  style: const pw.TextStyle(fontSize: 8),
                ),
              ],
              pw.Divider(borderStyle: pw.BorderStyle.dashed),
              pw.Text(
                'Thank you! Visit again.',
                textAlign: pw.TextAlign.center,
                style: const pw.TextStyle(fontSize: 9),
              ),
            ],
          ),
        ),
      );
    }

    final bytes = await doc.save();
    await Printing.layoutPdf(
      name: 'Bill_Table_$tableName',
      format: PdfPageFormat.roll80,
      onLayout: (_) => bytes,
    );
  } catch (e) {
    if (context.mounted) {
      AppFeedback.toast(
        context,
        'Bill saved, printer unavailable: $e',
        isError: false,
      );
    }
  }
}

/// Counter billing modal with live thermal receipt preview, combined vs
/// separate cover split, `%`/`₹` discounts, Cash change calculator, and
/// "Print bill only" vs "Settle & Print".
class CounterBillDialog extends StatefulWidget {
  const CounterBillDialog({
    super.key,
    required this.table,
    required this.openCovers,
    required this.initialSelectedCovers,
    required this.settings,
    required this.access,
    required this.companyName,
    required this.onSubmit,
    this.waiterName,
    this.onPrintPreview,
  });

  final CafeTable table;
  final List<CoverSummary> openCovers;
  final List<CoverSummary> initialSelectedCovers;
  final CompanySettings settings;
  final Access access;
  final String companyName;
  final String? waiterName;
  final Future<({String billNumber, List<String> billIds})> Function(
    CounterBillSubmission data,
  ) onSubmit;

  /// Optional override hook after persistence succeeds; defaults to
  /// [printCounterBillsPdf].
  final Future<void> Function(
    CounterBillSubmission data,
    String billNumber,
  )? onPrintPreview;

  static Future<CounterBillSubmission?> show(
    BuildContext context, {
    required CafeTable table,
    required List<CoverSummary> openCovers,
    required List<CoverSummary> initialSelectedCovers,
    required CompanySettings settings,
    required Access access,
    required String companyName,
    required Future<({String billNumber, List<String> billIds})> Function(
      CounterBillSubmission data,
    ) onSubmit,
    String? waiterName,
    Future<void> Function(CounterBillSubmission data, String billNumber)?
        onPrintPreview,
  }) => showDialog<CounterBillSubmission>(
    context: context,
    barrierDismissible: false,
    builder: (_) => CounterBillDialog(
      table: table,
      openCovers: openCovers,
      initialSelectedCovers: initialSelectedCovers,
      settings: settings,
      access: access,
      companyName: companyName,
      onSubmit: onSubmit,
      waiterName: waiterName,
      onPrintPreview: onPrintPreview,
    ),
  );

  @override
  State<CounterBillDialog> createState() => _CounterBillDialogState();
}

class _CounterBillDialogState extends State<CounterBillDialog> {
  late Set<String> _selectedCoverIds;
  late BillSplitMode _splitMode;
  DiscountKind _discountKind = DiscountKind.percent;
  double _discountValue = 0;
  int? _activePreset;
  bool _customDiscountOpen = false;
  late String _paymentMode;
  bool _showMobilePreview = false;
  bool _busy = false;
  bool _checkingAccess = false;
  bool _submittingPrintOnly = false;
  String? _errorText;

  final _discountCtrl = TextEditingController();
  final _cashCtrl = TextEditingController();
  final _discountFocus = FocusNode();
  final _cashFocus = FocusNode();
  final _rootFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    final billableIds = widget.openCovers
        .where((c) => c.lines.isNotEmpty)
        .map((c) => c.cover.id)
        .toSet();
    final initial = widget.initialSelectedCovers
        .map((c) => c.cover.id)
        .where(billableIds.contains)
        .toSet();
    _selectedCoverIds = initial.isNotEmpty
        ? initial
        : (billableIds.isNotEmpty ? {billableIds.first} : <String>{});
    _splitMode = BillSplitMode.combined;

    final modes = _enabledPaymentModes;
    final def = widget.settings.defaultPaymentMode.toLowerCase();
    _paymentMode = modes.contains(def)
        ? def
        : (modes.isNotEmpty ? modes.first : 'cash');
  }

  @override
  void dispose() {
    _discountCtrl.dispose();
    _cashCtrl.dispose();
    _discountFocus.dispose();
    _cashFocus.dispose();
    _rootFocus.dispose();
    super.dispose();
  }

  List<String> get _enabledPaymentModes {
    final configured = widget.settings.paymentModes
        .map((e) => e.trim().toLowerCase())
        .where((e) => e.isNotEmpty)
        .toList();
    return configured.isNotEmpty ? configured : const ['cash', 'upi', 'card'];
  }

  List<CoverSummary> get _billableCovers =>
      widget.openCovers.where((c) => c.lines.isNotEmpty).toList();

  List<CoverSummary> get _selectedCovers => _billableCovers
      .where((c) => _selectedCoverIds.contains(c.cover.id))
      .toList();

  List<ComputedBillGroup> get _groups => computeBillGroups(
    selectedCovers: _selectedCovers,
    splitMode: _selectedCovers.length > 1
        ? _splitMode
        : BillSplitMode.combined,
    discountKind: _discountKind,
    discountValue: _discountValue,
    gstType: widget.settings.gstType,
    roundOffMode: widget.settings.roundOff,
    serviceChargePercent: widget.settings.serviceChargePercent,
    pricesIncludeGst: widget.settings.pricesIncludeGst,
  );

  double get _selectedSubtotal =>
      _selectedCovers.fold<double>(0, (s, c) => s + c.effectiveSubtotal);

  double get _grandTotal => _groups.fold<double>(0, (s, g) => s + g.total);

  bool get _canPrint => widget.access.can('tab.prebill');

  bool get _canSettle => widget.access.can('tab.settle');

  /// Nothing to choose on this bill, so only the bill itself is shown.
  bool get _receiptOnly =>
      !_canSettle && !_canDiscount && _billableCovers.length <= 1;

  bool get _canDiscount =>
      widget.access.can('tab.discount') &&
      (widget.settings.allowCustomDiscount ||
          widget.settings.discountPresets.isNotEmpty);

  double get _effectiveDiscountPercent => computeDiscountPercentEquivalent(
    subtotal: _selectedSubtotal,
    discountKind: _discountKind,
    discountValue: _discountValue,
  );

  bool get _discountOverLimit =>
      _discountValue > 0 &&
      widget.settings.managerApproval.discountOverMax &&
      _effectiveDiscountPercent > widget.settings.maxDiscountPercent + 0.01;

  /// Over the limit with no way to get it approved.
  bool get _discountBlockedByLimit =>
      _discountOverLimit && !widget.access.can('tab.discountMax');

  double? get _cashEntered {
    final t = _cashCtrl.text.trim();
    if (t.isEmpty) return null;
    return double.tryParse(t);
  }

  double get _cashChange {
    final tendered = _cashEntered;
    if (tendered == null) return 0;
    return tendered - _grandTotal;
  }

  void _toggleCover(CoverSummary c) {
    setState(() {
      _errorText = null;
      if (_selectedCoverIds.contains(c.cover.id)) {
        if (_selectedCoverIds.length > 1) {
          _selectedCoverIds.remove(c.cover.id);
        }
      } else {
        _selectedCoverIds.add(c.cover.id);
      }
    });
  }

  void _selectPresetDiscount(int? pct) {
    setState(() {
      _errorText = null;
      _customDiscountOpen = false;
      _activePreset = pct;
      _discountKind = DiscountKind.percent;
      _discountValue = (pct ?? 0).toDouble();
      _discountCtrl.text = pct == null ? '' : '$pct';
    });
  }

  void _applyCustomDiscountText(String raw) {
    final parsed = double.tryParse(raw.trim()) ?? 0;
    setState(() {
      _errorText = null;
      _activePreset = null;
      _discountValue = parsed < 0 ? 0 : parsed;
    });
  }

  KeyEventResult _handleKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.escape && !_busy) {
      Navigator.of(context).pop();
      return KeyEventResult.handled;
    }
    if (_discountFocus.hasFocus || _cashFocus.hasFocus) {
      if ((event.logicalKey == LogicalKeyboardKey.enter ||
              event.logicalKey == LogicalKeyboardKey.numpadEnter) &&
          _cashFocus.hasFocus &&
          !_busy &&
          !_discountBlockedByLimit) {
        _submit(printOnly: false);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    // The remaining keys choose a payment or settle.
    if (!_canSettle) return KeyEventResult.ignored;

    if ((event.logicalKey == LogicalKeyboardKey.enter ||
            event.logicalKey == LogicalKeyboardKey.numpadEnter) &&
        !_busy &&
        !_discountBlockedByLimit) {
      _submit(printOnly: false);
      return KeyEventResult.handled;
    }

    final modes = _enabledPaymentModes;
    if (event.logicalKey == LogicalKeyboardKey.keyC && modes.contains('cash')) {
      setState(() => _paymentMode = 'cash');
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.keyU && modes.contains('upi')) {
      setState(() => _paymentMode = 'upi');
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.keyK && modes.contains('card')) {
      setState(() => _paymentMode = 'card');
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Future<void> _submit({required bool printOnly}) async {
    if (_busy ||
        _checkingAccess ||
        _selectedCovers.isEmpty ||
        _discountBlockedByLimit) {
      return;
    }
    _checkingAccess = true;
    try {
      final action = printOnly ? 'tab.prebill' : 'tab.settle';
      if (!widget.access.allows(action)) {
        if (!await ensureAccess(context, action) || !mounted) return;
      }
      if (_discountOverLimit && !widget.access.allows('tab.discountMax')) {
        if (!await ensureAccess(context, 'tab.discountMax') || !mounted) return;
      }
    } finally {
      _checkingAccess = false;
    }
    if (!printOnly &&
        _paymentMode == 'cash' &&
        _cashEntered != null &&
        _cashEntered! + 0.001 < _grandTotal) {
      setState(() {
        _errorText =
            'Cash received is short by ₹${(_grandTotal - _cashEntered!).toStringAsFixed(0)}';
      });
      return;
    }

    setState(() {
      _busy = true;
      _submittingPrintOnly = printOnly;
      _errorText = null;
    });

    final submission = CounterBillSubmission(
      selectedCovers: _selectedCovers,
      splitMode: _selectedCovers.length > 1
          ? _splitMode
          : BillSplitMode.combined,
      discountKind: _discountKind,
      discountValue: _discountValue,
      paymentMode: _paymentMode,
      printOnly: printOnly,
      cashReceived: _paymentMode == 'cash' ? _cashEntered : null,
      groups: _groups,
    );

    var popped = false;
    try {
      final res = await widget.onSubmit(submission);
      if (mounted) {
        if (widget.onPrintPreview != null) {
          await widget.onPrintPreview!(submission, res.billNumber);
        } else {
          await printCounterBillsPdf(
            context,
            companyName: widget.companyName,
            tableName: widget.table.displayTableName,
            groups: submission.groups,
            billNumber: res.billNumber,
            settings: widget.settings,
            printOnly: printOnly,
            paymentMode: _paymentMode,
            waiterName: widget.waiterName,
            discountKind: _discountKind,
            discountValue: _discountValue,
            cashReceived: submission.cashReceived,
          );
        }
      }
      if (mounted) {
        popped = true;
        Navigator.of(context).pop(submission);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorText = e is ApiException
              ? e.userMessage
              : friendlyApiError(e);
        });
      }
    } finally {
      if (mounted && !popped) {
        setState(() {
          _busy = false;
          _submittingPrintOnly = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = CounterStyle(context);
    final groups = _groups;

    return Focus(
      focusNode: _rootFocus,
      autofocus: true,
      onKeyEvent: _handleKey,
      child: Dialog(
        backgroundColor: s.surface,
        clipBehavior: Clip.antiAlias,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = !_receiptOnly && constraints.maxWidth >= 780;
            return ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: wide ? 880 : 480,
                maxHeight: constraints.maxHeight * 0.92,
              ),
              child: wide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          flex: 5,
                          child: Container(
                            color: s.soft,
                            padding: const EdgeInsets.all(22),
                            child: _ReceiptPreviewPane(
                              companyName: widget.companyName,
                              table: widget.table,
                              groups: groups,
                              settings: widget.settings,
                              paymentMode: _canSettle ? _paymentMode : 'unpaid',
                              cashReceived: _paymentMode == 'cash'
                                  ? _cashEntered
                                  : null,
                              waiterName: widget.waiterName,
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 7,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _header(s, wide),
                              Expanded(child: _controlsScroll(s, wide, groups)),
                              _footer(s),
                            ],
                          ),
                        ),
                      ],
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _header(s, wide),
                        Divider(height: 1, color: s.border),
                        Flexible(child: _controlsScroll(s, wide, groups)),
                        _footer(s),
                      ],
                    ),
            );
          },
        ),
      ),
    );
  }

  Widget _header(CounterStyle s, bool wide) {
    final selected = _selectedCovers;
    final allPrinted =
        selected.isNotEmpty && selected.every((c) => c.isPrinted);
    final pax = selected.fold<int>(0, (sum, c) => sum + c.cover.pax);

    return Padding(
      padding: EdgeInsets.fromLTRB(wide ? 24 : 18, 18, 14, wide ? 6 : 12),
      child: Row(
        children: [
          Expanded(
            child: Wrap(
              spacing: 10,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Bill — Table ${widget.table.displayTableName}',
                  style: s.head(20),
                ),
                CounterBadge(
                  allPrinted
                      ? 'Bill already printed'
                      : '$pax guest${pax == 1 ? '' : 's'}',
                  background: allPrinted ? s.warningBg : s.infoBg,
                  color: allPrinted ? s.warning : s.info,
                ),
              ],
            ),
          ),
          if (!wide && !_receiptOnly)
            TextButton.icon(
              onPressed: () =>
                  setState(() => _showMobilePreview = !_showMobilePreview),
              icon: Icon(
                _showMobilePreview
                    ? Icons.visibility_off_outlined
                    : Icons.receipt_long_outlined,
                size: 17,
              ),
              label: Text(_showMobilePreview ? 'Hide preview' : 'Preview'),
            ),
          IconButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            icon: Icon(Icons.close_rounded, color: s.muted),
            tooltip: 'Close (Esc)',
          ),
        ],
      ),
    );
  }

  Widget _controlsScroll(
    CounterStyle s,
    bool wide,
    List<ComputedBillGroup> groups,
  ) => SingleChildScrollView(
    padding: EdgeInsets.fromLTRB(wide ? 24 : 18, 12, wide ? 24 : 18, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_receiptOnly || (!wide && _showMobilePreview)) ...[
          Container(
            padding: const EdgeInsets.all(14),
            margin: EdgeInsets.only(bottom: _receiptOnly ? 0 : 16),
            decoration: BoxDecoration(
              color: s.soft,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: s.border),
            ),
            child: _ReceiptPreviewPane(
              companyName: widget.companyName,
              table: widget.table,
              groups: groups,
              settings: widget.settings,
              paymentMode: _canSettle ? _paymentMode : 'unpaid',
              cashReceived: _paymentMode == 'cash' ? _cashEntered : null,
              waiterName: widget.waiterName,
            ),
          ),
        ],

        // 1) Covers & Split Mode
        if (_billableCovers.length > 1) ...[
          _sectionLabel(s, 'COVERS ON THIS BILL'),
          const SizedBox(height: 8),
          if (_selectedCovers.length > 1) ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                CounterChip(
                  label: 'One combined bill',
                  selected: _splitMode == BillSplitMode.combined,
                  onTap: () =>
                      setState(() => _splitMode = BillSplitMode.combined),
                ),
                CounterChip(
                  label: 'Separate bill per cover',
                  selected: _splitMode == BillSplitMode.separate,
                  onTap: () =>
                      setState(() => _splitMode = BillSplitMode.separate),
                ),
              ],
            ),
            const SizedBox(height: 10),
          ],
          for (final c in _billableCovers) ...[
            _coverCheckCard(s, c),
            const SizedBox(height: 6),
          ],
          const SizedBox(height: 10),
        ],

        // 2) Discount
        if (_canDiscount) ...[
          Row(
            children: [
              _sectionLabel(s, 'DISCOUNT'),
              const Spacer(),
              if (widget.settings.maxDiscountPercent > 0)
                Text(
                  'Limit: ${widget.settings.maxDiscountPercent.toStringAsFixed(0)}%',
                  style: s.body(11, color: s.muted, weight: FontWeight.w600),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              CounterChip(
                label: 'None',
                selected: !_customDiscountOpen && _discountValue == 0,
                onTap: () => _selectPresetDiscount(null),
              ),
              for (final pct in widget.settings.discountPresets)
                CounterChip(
                  label: '$pct%',
                  selected: !_customDiscountOpen && _activePreset == pct,
                  onTap: () => _selectPresetDiscount(pct),
                ),
              if (widget.settings.allowCustomDiscount)
                CounterChip(
                  label: '✎ Custom',
                  selected: _customDiscountOpen,
                  onTap: () {
                    setState(() {
                      _customDiscountOpen = true;
                      _activePreset = null;
                      _errorText = null;
                    });
                    Future.microtask(() {
                      if (mounted) _discountFocus.requestFocus();
                    });
                  },
                ),
            ],
          ),
          if (_customDiscountOpen) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 140,
                  child: TextField(
                    controller: _discountCtrl,
                    focusNode: _discountFocus,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    style: s.mono(14, weight: FontWeight.w700),
                    decoration: InputDecoration(
                      hintText: _discountKind == DiscountKind.percent
                          ? 'Discount % (e.g. 12)'
                          : 'Amount ₹ (e.g. 100)',
                      hintStyle: s.body(12, color: s.subtle),
                      isDense: true,
                      filled: true,
                      fillColor: s.surface,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(
                          color: s.borderStrong,
                          width: 1.5,
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(
                          color: CounterStyle.brand,
                          width: 1.5,
                        ),
                      ),
                    ),
                    onChanged: _applyCustomDiscountText,
                  ),
                ),
                CounterChip(
                  label: '%',
                  selected: _discountKind == DiscountKind.percent,
                  onTap: () => setState(() {
                    _discountKind = DiscountKind.percent;
                    _errorText = null;
                  }),
                ),
                CounterChip(
                  label: '₹ amount',
                  selected: _discountKind == DiscountKind.flat,
                  onTap: () => setState(() {
                    _discountKind = DiscountKind.flat;
                    _errorText = null;
                  }),
                ),
                Text(
                  _discountKind == DiscountKind.percent
                      ? 'percent off'
                      : 'rupees off',
                  style: s.body(12, color: s.muted),
                ),
              ],
            ),
          ],
          if (_discountOverLimit &&
              !widget.access.allows('tab.discountMax')) ...[
            const SizedBox(height: 8),
            Text(
              'Discount (${_effectiveDiscountPercent.toStringAsFixed(1)}%) exceeds '
              '${widget.settings.maxDiscountPercent.toStringAsFixed(0)}% limit — manager permission required.',
              style: s.body(12, color: s.danger, weight: FontWeight.w600),
            ),
          ],
          const SizedBox(height: 18),
        ],

        if (_canSettle) ...[
          // 3) Payment Mode
          _sectionLabel(s, 'PAYMENT'),
          const SizedBox(height: 8),
          if (_enabledPaymentModes.length <= 3)
            Row(
              children: [
                for (var i = 0; i < _enabledPaymentModes.length; i++) ...[
                  if (i > 0) const SizedBox(width: 10),
                  Expanded(
                    child: _paymentCard(s, _enabledPaymentModes[i]),
                  ),
                ],
              ],
            )
          else
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final mode in _enabledPaymentModes)
                  SizedBox(width: 120, child: _paymentCard(s, mode)),
              ],
            ),

          // 4) Mode specifics: Cash change OR UPI handle
          if (_paymentMode == 'cash') ...[
            const SizedBox(height: 18),
            _sectionLabel(s, 'CASH RECEIVED'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                CounterChip(
                  label: 'Exact',
                  selected: _cashEntered == null,
                  onTap: () => setState(() {
                    _cashCtrl.clear();
                    _errorText = null;
                  }),
                ),
                for (final amt in quickCashSuggestions(_grandTotal))
                  CounterChip(
                    label: '₹$amt',
                    selected: _cashEntered == amt.toDouble(),
                    onTap: () => setState(() {
                      _cashCtrl.text = '$amt';
                      _errorText = null;
                    }),
                  ),
                SizedBox(
                  width: 130,
                  child: TextField(
                    controller: _cashCtrl,
                    focusNode: _cashFocus,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    style: s.mono(14, weight: FontWeight.w700),
                    decoration: InputDecoration(
                      prefixText: '₹ ',
                      hintText: _grandTotal.toStringAsFixed(0),
                      hintStyle: s.mono(13, color: s.subtle),
                      isDense: true,
                      filled: true,
                      fillColor: s.surface,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(
                          color: s.borderStrong,
                          width: 1.5,
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(
                          color: CounterStyle.brand,
                          width: 1.5,
                        ),
                      ),
                    ),
                    onChanged: (_) => setState(() => _errorText = null),
                  ),
                ),
              ],
            ),
            if (_cashEntered != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: _cashChange >= 0
                      ? s.successBg
                      : s.danger.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      _cashChange >= 0 ? 'CHANGE RETURN' : 'SHORT BY',
                      style: s.body(
                        12.5,
                        color: _cashChange >= 0 ? s.success : s.danger,
                        weight: FontWeight.w800,
                      ),
                    ),
                    MoneyText(
                      '₹${_cashChange.abs().toStringAsFixed(0)}',
                      style: s.mono(
                        16,
                        color: _cashChange >= 0 ? s.success : s.danger,
                        weight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ] else if (_paymentMode == 'upi' &&
              widget.settings.upiId != null &&
              widget.settings.upiId!.isNotEmpty) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: s.soft,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: s.border),
              ),
              child: Row(
                children: [
                  Icon(Icons.qr_code_2_rounded, size: 18, color: s.ink),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'UPI ID: ${widget.settings.upiId}',
                      style: s.body(13, weight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ],
    ),
  );

  Widget _coverCheckCard(CounterStyle s, CoverSummary c) {
    final checked = _selectedCoverIds.contains(c.cover.id);
    final bg = checked
        ? (s.dark ? const Color(0xFF102A1A) : const Color(0xFFF0FDF4))
        : s.surface;
    final subtitle = [
      '${c.cover.pax} guest${c.cover.pax == 1 ? '' : 's'}',
      '${c.lines.length} item${c.lines.length == 1 ? '' : 's'}',
      if (c.isPrinted) 'bill printed',
    ].join(' · ');

    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: checked ? s.success : s.border,
          width: 1.5,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _toggleCover(c),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 20,
                height: 20,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: checked ? s.success : Colors.transparent,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: checked ? s.success : s.borderStrong,
                    width: 2,
                  ),
                ),
                child: checked
                    ? const Text(
                        '✓',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          height: 1,
                        ),
                      )
                    : null,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      c.displayName,
                      style: s.body(14, weight: FontWeight.w600),
                    ),
                    Text(subtitle, style: s.body(12, color: s.muted)),
                  ],
                ),
              ),
              MoneyText(
                '₹${c.effectiveSubtotal.toStringAsFixed(0)}',
                style: s.mono(14, weight: FontWeight.w700),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _paymentCard(CounterStyle s, String mode) {
    final selected = _paymentMode == mode;
    final keyHint = switch (mode.toLowerCase()) {
      'cash' => 'key C',
      'upi' => 'key U',
      'card' => 'key K',
      _ => null,
    };

    return Material(
      color: selected ? s.brandSoft : s.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: selected ? CounterStyle.brand : s.border,
          width: 2,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => setState(() {
          _paymentMode = mode;
          _errorText = null;
        }),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 13),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _iconForMode(mode),
                    size: 17,
                    color: selected ? s.brandInk : s.ink,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _labelForMode(mode),
                    style: s.body(
                      14.5,
                      weight: FontWeight.w800,
                      color: selected ? s.brandInk : s.ink,
                    ),
                  ),
                ],
              ),
              if (keyHint != null) ...[
                const SizedBox(height: 3),
                Text(
                  keyHint,
                  style: s.mono(10.5, color: selected ? s.brandInk : s.subtle),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _footer(CounterStyle s) {
    final totalText =
        '₹${_grandTotal.toStringAsFixed(widget.settings.roundOff == RoundOffMode.nearest1 ? 0 : 2)}';
    final disabled = _busy || _selectedCovers.isEmpty || _discountBlockedByLimit;

    return Container(
      padding: const EdgeInsets.fromLTRB(22, 14, 22, 18),
      decoration: BoxDecoration(
        color: s.surface,
        border: Border(top: BorderSide(color: s.border)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_errorText != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                color: s.danger.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: s.danger.withValues(alpha: 0.35)),
              ),
              child: Text(
                _errorText!,
                style: s.body(12.5, color: s.danger, weight: FontWeight.w600),
              ),
            ),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                'Total to pay',
                style: s.body(14, color: s.muted, weight: FontWeight.w700),
              ),
              const Spacer(),
              MoneyText(totalText, style: s.head(28)),
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, box) {
              final compact = box.maxWidth < 360;
              final prebillBtn = OutlinedButton.icon(
                onPressed: disabled ? null : () => _submit(printOnly: true),
                icon: _busy && _submittingPrintOnly
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: s.ink,
                        ),
                      )
                    : const Icon(Icons.print_outlined, size: 17),
                label: Text(_canSettle ? 'Print bill only' : 'Print'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: s.ink,
                  backgroundColor: s.surface,
                  side: BorderSide(color: s.borderStrong, width: 1.5),
                  minimumSize: const Size(0, 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  textStyle: s.body(13.5, weight: FontWeight.w700),
                ),
              );
              final settleBtn = FilledButton(
                onPressed: disabled ? null : () => _submit(printOnly: false),
                style: FilledButton.styleFrom(
                  backgroundColor: s.success,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  textStyle: s.body(14.5, weight: FontWeight.w800),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_busy && !_submittingPrintOnly) ...[
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Flexible(
                      child: MoneyText(
                        'Settle & Print · $totalText',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    const KeyCap('Enter', onColor: true),
                  ],
                ),
              );

              if (compact) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_canSettle) settleBtn,
                    if (_canSettle && _canPrint) const SizedBox(height: 8),
                    if (_canPrint) prebillBtn,
                  ],
                );
              }
              return Row(
                children: [
                  if (_canPrint) Expanded(flex: 10, child: prebillBtn),
                  if (_canSettle && _canPrint) const SizedBox(width: 10),
                  if (_canSettle) Expanded(flex: 16, child: settleBtn),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _sectionLabel(CounterStyle s, String text) => MoneyText(
    text,
    style: s.body(11.5, color: s.muted, weight: FontWeight.w700),
  );

  String _labelForMode(String mode) => switch (mode.toLowerCase()) {
    'cash' => 'Cash',
    'upi' => 'UPI',
    'card' => 'Card',
    _ => mode.toUpperCase(),
  };

  IconData _iconForMode(String mode) => switch (mode.toLowerCase()) {
    'cash' => Icons.payments_outlined,
    'upi' => Icons.qr_code_rounded,
    'card' => Icons.credit_card_rounded,
    _ => Icons.account_balance_wallet_outlined,
  };
}

class _ReceiptPreviewPane extends StatelessWidget {
  const _ReceiptPreviewPane({
    required this.companyName,
    required this.table,
    required this.groups,
    required this.settings,
    required this.paymentMode,
    this.cashReceived,
    this.waiterName,
  });

  final String companyName;
  final CafeTable table;
  final List<ComputedBillGroup> groups;
  final CompanySettings settings;
  final String paymentMode;
  final double? cashReceived;
  final String? waiterName;

  @override
  Widget build(BuildContext context) {
    final s = CounterStyle(context);
    if (groups.isEmpty) {
      return Center(
        child: Text(
          'Select at least one cover',
          style: s.body(13, color: s.muted),
        ),
      );
    }

    return SingleChildScrollView(
      child: Center(
        child: Column(
          children: [
            for (var i = 0; i < groups.length; i++) ...[
              if (i > 0) const SizedBox(height: 18),
              _singlePaper(s, groups[i], i + 1, groups.length),
            ],
          ],
        ),
      ),
    );
  }

  Widget _singlePaper(
    CounterStyle s,
    ComputedBillGroup g,
    int index,
    int count,
  ) {
    final coverTitle = g.covers.map((c) => c.displayName).join(', ');
    final billNo = g.covers.first.billNumber;
    final multiCover = g.covers.length > 1;
    final paperInk = s.dark ? s.ink : const Color(0xFF292524);

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 296),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 20),
        decoration: BoxDecoration(
          color: s.paper,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: s.paperEdge),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.08),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (count > 1)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    'Bill $index of $count',
                    style: s.mono(
                      10.5,
                      color: CounterStyle.brand,
                      weight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            Text(
              companyName.toUpperCase(),
              textAlign: TextAlign.center,
              style: s.mono(15, color: paperInk, weight: FontWeight.w700),
            ),
            if (settings.fssaiNo != null && settings.fssaiNo!.isNotEmpty)
              Text(
                'FSSAI: ${settings.fssaiNo}',
                textAlign: TextAlign.center,
                style: s.mono(10.5, color: s.muted, weight: FontWeight.w500),
              ),
            _dashedRule(s),
            _kv(s, 'Bill', billNo != null ? '#$billNo' : 'Preview', paperInk),
            _kv(s, 'Table', '${table.displayTableName} · $coverTitle', paperInk),
            if (waiterName != null && waiterName!.isNotEmpty)
              _kv(s, 'Waiter', waiterName!, paperInk),
            _kv(s, 'Guests', '${g.pax}', paperInk),
            _dashedRule(s),
            if (multiCover)
              for (final cov in g.covers) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 2),
                  child: Text(
                    '— ${cov.displayName} · ${cov.cover.pax} guest${cov.cover.pax == 1 ? '' : 's'} —',
                    style: s.mono(10.5, color: s.muted, weight: FontWeight.w500),
                  ),
                ),
                for (final l in cov.lines)
                  _kv(
                    s,
                    '${l.qty} × ${l.name}',
                    '₹${l.lineTotal.toStringAsFixed(0)}',
                    paperInk,
                  ),
                _kv(
                  s,
                  '${cov.displayName} total',
                  '₹${cov.effectiveSubtotal.toStringAsFixed(0)}',
                  paperInk,
                  bold: true,
                ),
              ]
            else
              for (final l in g.lines)
                _kv(
                  s,
                  '${l.qty} × ${l.name}',
                  '₹${l.lineTotal.toStringAsFixed(0)}',
                  paperInk,
                ),
            _dashedRule(s),
            _kv(s, 'Subtotal', '₹${g.subtotal.toStringAsFixed(2)}', paperInk),
            if (g.discountAmount > 0)
              _kv(
                s,
                'Discount',
                '−₹${g.discountAmount.toStringAsFixed(2)}',
                s.success,
              ),
            if (settings.gstType == GstType.regular && g.taxTotal > 0) ...[
              _kv(
                s,
                g.taxIncluded ? 'CGST (incl.)' : 'CGST',
                '₹${g.cgst.toStringAsFixed(2)}',
                paperInk,
              ),
              _kv(
                s,
                g.taxIncluded ? 'SGST (incl.)' : 'SGST',
                '₹${g.sgst.toStringAsFixed(2)}',
                paperInk,
              ),
            ],
            if (g.serviceCharge > 0)
              _kv(
                s,
                'Service charge',
                '₹${g.serviceCharge.toStringAsFixed(2)}',
                paperInk,
              ),
            if (g.roundOff.abs() > 0.001)
              _kv(
                s,
                'Round off',
                '${g.roundOff >= 0 ? '+' : ''}₹${g.roundOff.toStringAsFixed(2)}',
                paperInk,
              ),
            _dashedRule(s),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Text(
                    'TOTAL',
                    style: s.mono(15, color: paperInk, weight: FontWeight.w700),
                  ),
                  const Spacer(),
                  MoneyText(
                    '₹${g.total.toStringAsFixed(settings.roundOff == RoundOffMode.nearest1 ? 0 : 2)}',
                    style: s.mono(15, color: paperInk, weight: FontWeight.w700),
                  ),
                ],
              ),
            ),
            _kv(
              s,
              'Paid by',
              count == 1 && cashReceived != null && cashReceived! >= g.total
                  ? '${paymentMode.toUpperCase()} · Change ₹${(cashReceived! - g.total).toStringAsFixed(0)}'
                  : paymentMode.toUpperCase(),
              paperInk,
            ),
            if (settings.gstType == GstType.composition)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Composition dealer · not eligible to collect tax',
                  textAlign: TextAlign.center,
                  style: s.mono(10, color: s.muted, weight: FontWeight.w500),
                ),
              ),
            _dashedRule(s),
            Text(
              'Thank you! Visit again',
              textAlign: TextAlign.center,
              style: s.mono(11, color: s.muted, weight: FontWeight.w500),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dashedRule(CounterStyle s) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: LayoutBuilder(
      builder: (_, box) {
        final count = (box.maxWidth / 7).floor().clamp(10, 60);
        return Text(
          List.filled(count, '-').join(' '),
          maxLines: 1,
          overflow: TextOverflow.clip,
          style: s.mono(9, color: s.subtle, weight: FontWeight.w500),
        );
      },
    ),
  );

  Widget _kv(
    CounterStyle s,
    String k,
    String v,
    Color color, {
    bool bold = false,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 1.5),
    child: LayoutBuilder(
      builder: (_, box) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: MoneyText(
              k,
              style: s.mono(
                11.5,
                color: color,
                weight: bold ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: box.maxWidth * 0.62),
            child: MoneyText(
              v,
              textAlign: TextAlign.right,
              style: s.mono(
                11.5,
                color: color,
                weight: bold ? FontWeight.w700 : FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
