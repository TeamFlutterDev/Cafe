import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../../../core/utils/api_helper.dart';
import '../../printing/bill_printing.dart';
import '../../../models/company_settings.dart';
import '../../../models/counter_billing.dart';
import '../../../models/models.dart';
import 'tables_style.dart';
import '../../../core/access/access_guard.dart';
import '../../../models/access.dart';
import 'counter_style.dart';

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
    pw.ThemeData? theme;
    try {
      theme = pw.ThemeData.withFont(
        base: await PdfGoogleFonts.notoSansRegular(),
        bold: await PdfGoogleFonts.notoSansBold(),
      );
    } catch (_) {
      theme = null;
    }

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
                row('CGST', money(g.cgst),
                    style: const pw.TextStyle(fontSize: 8.5)),
                row('SGST', money(g.sgst),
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
  );

  double get _selectedSubtotal =>
      _selectedCovers.fold<double>(0, (s, c) => s + c.effectiveSubtotal);

  double get _grandTotal => _groups.fold<double>(0, (s, g) => s + g.total);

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
    if (_busy || _selectedCovers.isEmpty || _discountBlockedByLimit) return;
    final action = printOnly ? 'tab.prebill' : 'tab.settle';
    if (!widget.access.allows(action)) {
      if (!await ensureAccess(context, action) || !mounted) return;
    }
    if (_discountOverLimit && !widget.access.allows('tab.discountMax')) {
      if (!await ensureAccess(context, 'tab.discountMax') || !mounted) return;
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

    try {
      final res = await widget.onSubmit(submission);
      if (mounted) {
        if (widget.onPrintPreview != null) {
          await widget.onPrintPreview!(submission, res.billNumber);
        } else {
          await printCounterBillsPdf(
            context,
            companyName: widget.companyName,
            tableName: widget.table.tableNumber,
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
        Navigator.of(context).pop(submission);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _errorText = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = TablesStyle(context);
    final groups = _groups;

    return Focus(
      focusNode: _rootFocus,
      autofocus: true,
      onKeyEvent: _handleKey,
      child: Dialog(
        backgroundColor: s.panel,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 780;
            return ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: wide ? 900 : 480,
                maxHeight: constraints.maxHeight * 0.94,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _header(s, wide),
                  const Divider(height: 1),
                  Flexible(
                    child: wide
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                flex: 5,
                                child: Container(
                                  color: s.bg,
                                  padding: const EdgeInsets.all(16),
                                  child: _ReceiptPreviewPane(
                                    companyName: widget.companyName,
                                    table: widget.table,
                                    groups: groups,
                                    settings: widget.settings,
                                    paymentMode: _paymentMode,
                                    cashReceived: _paymentMode == 'cash'
                                        ? _cashEntered
                                        : null,
                                    waiterName: widget.waiterName,
                                  ),
                                ),
                              ),
                              VerticalDivider(width: 1, color: s.line),
                              Expanded(
                                flex: 6,
                                child: _controlsScroll(s, wide, groups),
                              ),
                            ],
                          )
                        : _controlsScroll(s, wide, groups),
                  ),
                  const Divider(height: 1),
                  _footer(s),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _header(TablesStyle s, bool wide) => Padding(
    padding: const EdgeInsets.fromLTRB(18, 14, 10, 12),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Bill — Table ${widget.table.tableNumber}',
                style: s.text(17, weight: FontWeight.w800),
              ),
              Text(
                '${_selectedCovers.length} cover(s) · ₹${_grandTotal.toStringAsFixed(0)} payable',
                style: s.text(12, color: s.mute, weight: FontWeight.w600),
              ),
            ],
          ),
        ),
        if (!wide)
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
          icon: Icon(Icons.close, color: s.mute),
          tooltip: 'Close (Esc)',
        ),
      ],
    ),
  );

  Widget _controlsScroll(
    TablesStyle s,
    bool wide,
    List<ComputedBillGroup> groups,
  ) => SingleChildScrollView(
    padding: const EdgeInsets.all(18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!wide && _showMobilePreview) ...[
          Container(
            padding: const EdgeInsets.all(12),
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              color: s.bg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: s.line),
            ),
            child: _ReceiptPreviewPane(
              companyName: widget.companyName,
              table: widget.table,
              groups: groups,
              settings: widget.settings,
              paymentMode: _paymentMode,
              cashReceived: _paymentMode == 'cash' ? _cashEntered : null,
              waiterName: widget.waiterName,
            ),
          ),
        ],

        // 1) Covers & Split Mode
        if (_billableCovers.length > 1) ...[
          _sectionLabel(s, 'COVERS TO BILL'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final c in _billableCovers)
                FilterChip(
                  selected: _selectedCoverIds.contains(c.cover.id),
                  onSelected: (_) => _toggleCover(c),
                  label: Text(
                    '${c.displayName} · ₹${c.effectiveSubtotal.toStringAsFixed(0)}',
                    style: s.text(12.5, weight: FontWeight.w600),
                  ),
                  selectedColor: TablesStyle.brand.withValues(alpha: 0.14),
                  checkmarkColor: TablesStyle.brand,
                  side: BorderSide(
                    color: _selectedCoverIds.contains(c.cover.id)
                        ? TablesStyle.brand
                        : s.line,
                  ),
                ),
            ],
          ),
          if (_selectedCovers.length > 1) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: s.soft,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: s.line),
              ),
              child: Row(
                children: [
                  _splitModeTab(
                    s,
                    mode: BillSplitMode.combined,
                    label: 'One combined bill',
                  ),
                  _splitModeTab(
                    s,
                    mode: BillSplitMode.separate,
                    label: 'Separate bill per cover',
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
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
                  style: s.text(11, color: s.mute, weight: FontWeight.w600),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: const Text('None'),
                selected: !_customDiscountOpen && _discountValue == 0,
                onSelected: (_) => _selectPresetDiscount(null),
              ),
              for (final pct in widget.settings.discountPresets)
                ChoiceChip(
                  label: Text('$pct%'),
                  selected: !_customDiscountOpen && _activePreset == pct,
                  onSelected: (_) => _selectPresetDiscount(pct),
                ),
              if (widget.settings.allowCustomDiscount)
                ChoiceChip(
                  label: const Text('✎ Custom'),
                  selected: _customDiscountOpen,
                  onSelected: (_) {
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
            Row(
              children: [
                SegmentedButton<DiscountKind>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: DiscountKind.percent, label: Text('%')),
                    ButtonSegment(value: DiscountKind.flat, label: Text('₹')),
                  ],
                  selected: {_discountKind},
                  onSelectionChanged: (sel) {
                    setState(() {
                      _discountKind = sel.first;
                      _errorText = null;
                    });
                  },
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _discountCtrl,
                    focusNode: _discountFocus,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    style: s.text(14, weight: FontWeight.w700),
                    decoration: InputDecoration(
                      hintText: _discountKind == DiscountKind.percent
                          ? 'Discount % (e.g. 12)'
                          : 'Amount ₹ (e.g. 100)',
                      isDense: true,
                      filled: true,
                      fillColor: s.bg,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: s.line),
                      ),
                    ),
                    onChanged: _applyCustomDiscountText,
                  ),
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
              style: s.text(12, color: s.occupied, weight: FontWeight.w600),
            ),
          ],
          const SizedBox(height: 16),
        ],

        // 3) Payment Mode
        _sectionLabel(s, 'PAYMENT MODE'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final mode in _enabledPaymentModes)
              ChoiceChip(
                selected: _paymentMode == mode,
                onSelected: (_) => setState(() {
                  _paymentMode = mode;
                  _errorText = null;
                }),
                label: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(_iconForMode(mode), size: 16),
                    const SizedBox(width: 6),
                    Text(
                      _labelForMode(mode),
                      style: s.text(13, weight: FontWeight.w700),
                    ),
                  ],
                ),
                selectedColor: TablesStyle.brand.withValues(alpha: 0.14),
                side: BorderSide(
                  color: _paymentMode == mode ? TablesStyle.brand : s.line,
                ),
              ),
          ],
        ),

        // 4) Mode specifics: Cash change OR UPI handle
        if (_paymentMode == 'cash') ...[
          const SizedBox(height: 14),
          _sectionLabel(s, 'CASH RECEIVED & CHANGE'),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _cashCtrl,
                  focusNode: _cashFocus,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  style: s.text(15, weight: FontWeight.w700),
                  decoration: InputDecoration(
                    prefixText: '₹ ',
                    hintText: 'Exact (₹${_grandTotal.toStringAsFixed(0)})',
                    isDense: true,
                    filled: true,
                    fillColor: s.bg,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 11,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: s.line),
                    ),
                  ),
                  onChanged: (_) => setState(() => _errorText = null),
                ),
              ),
              if (_cashEntered != null) ...[
                const SizedBox(width: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: (_cashChange >= 0 ? s.free : s.occupied)
                        .withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        _cashChange >= 0 ? 'CHANGE RETURN' : 'SHORT BY',
                        style: s.text(10,
                          color: _cashChange >= 0 ? s.free : s.occupied,
                          weight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '₹${_cashChange.abs().toStringAsFixed(0)}',
                        style: s.text(15,
                          color: _cashChange >= 0 ? s.free : s.occupied,
                          weight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final amt in quickCashSuggestions(_grandTotal))
                ActionChip(
                  label: Text('₹$amt'),
                  onPressed: () {
                    setState(() {
                      _cashCtrl.text = '$amt';
                      _errorText = null;
                    });
                  },
                ),
            ],
          ),
        ] else if (_paymentMode == 'upi' &&
            widget.settings.upiId != null &&
            widget.settings.upiId!.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: s.soft,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: s.line),
            ),
            child: Row(
              children: [
                Icon(Icons.qr_code_2_rounded, size: 18, color: s.ink),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'UPI ID: ${widget.settings.upiId}',
                    style: s.text(12.5, weight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ],

        if (_errorText != null) ...[
          const SizedBox(height: 12),
          Text(
            _errorText!,
            style: s.text(12.5, color: s.occupied, weight: FontWeight.w600),
          ),
        ],
      ],
    ),
  );

  Widget _splitModeTab(
    TablesStyle s, {
    required BillSplitMode mode,
    required String label,
  }) {
    final selected = _splitMode == mode;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _splitMode = mode),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? s.panel : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.05),
                      blurRadius: 3,
                    ),
                  ]
                : null,
          ),
          child: Text(
            label,
            style: s.text(12.5,
              weight: selected ? FontWeight.w700 : FontWeight.w600,
              color: selected ? s.ink : s.mute,
            ),
          ),
        ),
      ),
    );
  }

  Widget _footer(TablesStyle s) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
    child: SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: [
          OutlinedButton.icon(
            onPressed: (_busy || _discountBlockedByLimit)
                ? null
                : () => _submit(printOnly: true),
            icon: const Icon(Icons.print_outlined, size: 17),
            label: const Text('Print bill only'),
            style: OutlinedButton.styleFrom(
              foregroundColor: s.ink,
              side: BorderSide(color: s.line),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(11),
              ),
            ),
          ),
          FilledButton.icon(
            onPressed: (_busy || _discountBlockedByLimit)
                ? null
                : () => _submit(printOnly: false),
            icon: _busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.check_circle_outline, size: 18),
            label: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    'Settle & Print · ₹${_grandTotal.toStringAsFixed(0)}',
                  ),
                ),
                const SizedBox(width: 8),
                const KeyCap('Enter', onColor: true),
              ],
            ),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF16A34A),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(11),
              ),
              textStyle: s.text(13.5, weight: FontWeight.w800),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _sectionLabel(TablesStyle s, String text) => Text(
    text,
    style: s.text(11, color: s.mute, weight: FontWeight.w800),
  );

  String _labelForMode(String mode) => switch (mode.toLowerCase()) {
    'cash' => 'Cash [C]',
    'upi' => 'UPI [U]',
    'card' => 'Card [K]',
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
    final s = TablesStyle(context);
    if (groups.isEmpty) {
      return Center(
        child: Text(
          'Select at least one cover',
          style: s.text(13, color: s.mute),
        ),
      );
    }

    return SingleChildScrollView(
      child: Column(
        children: [
          for (var i = 0; i < groups.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            _singlePaper(s, groups[i], i + 1, groups.length),
          ],
        ],
      ),
    );
  }

  Widget _singlePaper(
    TablesStyle s,
    ComputedBillGroup g,
    int index,
    int count,
  ) {
    final coverTitle = g.covers.map((c) => c.displayName).join(', ');
    final billNo = g.covers.first.billNumber;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: s.panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: s.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (count > 1)
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                'Bill $index of $count',
                style: s.text(10.5, color: TablesStyle.brand, weight: FontWeight.w700),
              ),
            ),
          Text(
            companyName.toUpperCase(),
            textAlign: TextAlign.center,
            style: s.text(12.5, weight: FontWeight.w800),
          ),
          if (settings.fssaiNo != null && settings.fssaiNo!.isNotEmpty)
            Text(
              'FSSAI: ${settings.fssaiNo}',
              textAlign: TextAlign.center,
              style: s.text(10, color: s.mute),
            ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Table ${table.tableNumber} · $coverTitle',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: s.text(11, color: s.mute, weight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                billNo != null ? '#$billNo' : 'Preview',
                style: s.text(11, color: s.mute, weight: FontWeight.w600),
              ),
            ],
          ),
          if (waiterName != null && waiterName!.isNotEmpty)
            Text(
              'Server: $waiterName · Pax ${g.pax}',
              style: s.text(10.5, color: s.mute),
            ),
          const Divider(height: 16),
          for (final l in g.lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${l.qty}× ${l.name}',
                      style: s.text(12),
                    ),
                  ),
                  Text(
                    '₹${l.lineTotal.toStringAsFixed(0)}',
                    style: s.text(12, weight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          const Divider(height: 16),
          _kv(s, 'Subtotal', '₹${g.subtotal.toStringAsFixed(2)}'),
          if (g.discountAmount > 0)
            _kv(
              s,
              'Discount',
              '−₹${g.discountAmount.toStringAsFixed(2)}',
              color: const Color(0xFF16A34A),
            ),
          if (settings.gstType == GstType.regular && g.taxTotal > 0) ...[
            _kv(s, 'CGST', '₹${g.cgst.toStringAsFixed(2)}'),
            _kv(s, 'SGST', '₹${g.sgst.toStringAsFixed(2)}'),
          ],
          if (g.serviceCharge > 0)
            _kv(s, 'Service charge', '₹${g.serviceCharge.toStringAsFixed(2)}'),
          if (g.roundOff.abs() > 0.001)
            _kv(
              s,
              'Round off',
              '${g.roundOff >= 0 ? '+' : ''}₹${g.roundOff.toStringAsFixed(2)}',
            ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text('TOTAL', style: s.text(13.5, weight: FontWeight.w800)),
              const Spacer(),
              Text(
                '₹${g.total.toStringAsFixed(settings.roundOff == RoundOffMode.nearest1 ? 0 : 2)}',
                style: s.text(14.5, weight: FontWeight.w800),
              ),
            ],
          ),
          if (settings.gstType == GstType.composition)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Composition dealer · not eligible to collect tax',
                textAlign: TextAlign.center,
                style: s.text(10, color: s.mute),
              ),
            ),
          const SizedBox(height: 6),
          Text(
            count == 1 && cashReceived != null && cashReceived! >= g.total
                ? 'PAID ${paymentMode.toUpperCase()} · Change ₹${(cashReceived! - g.total).toStringAsFixed(0)}'
                : 'Mode: ${paymentMode.toUpperCase()}',
            textAlign: TextAlign.center,
            style: s.text(10.5, color: s.mute, weight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  Widget _kv(TablesStyle s, String k, String v, {Color? color}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 1.5),
    child: Row(
      children: [
        Text(k, style: s.text(11.5, color: color ?? s.mute)),
        const Spacer(),
        Text(
          v,
          style: s.text(11.5,
            color: color ?? s.ink,
            weight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}
