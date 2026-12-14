import 'package:flutter/material.dart';

import '../../../models/company_settings.dart';
import '../../../models/counter_billing.dart';
import '../../../models/models.dart';
import '../cash_counter_models.dart';
import '../cash_counter_style.dart';

class SettlementInspectorPane extends StatefulWidget {
  const SettlementInspectorPane({
    super.key,
    required this.targets,
    required this.isMerged,
    required this.totals,
    required this.settings,
    required this.selectedSingleCoverId,
    required this.discEnabled,
    required this.discKind,
    required this.discValue,
    required this.payMode,
    required this.canDiscount,
    required this.canSettle,
    required this.canHold,
    required this.canCompVoid,
    required this.canReprint,
    required this.canPullRunning,
    required this.busy,
    required this.now,
    required this.onSelectCover,
    required this.onToggleDiscount,
    required this.onDiscKindChanged,
    required this.onDiscValueChanged,
    required this.onPayModeChanged,
    required this.onClearMerge,
    required this.onToggleHold,
    required this.onMarkComp,
    required this.onVoidBill,
    required this.onShowQr,
    required this.onPreviewPrint,
    required this.onPrintAndMoveToWaiting,
    required this.onMarkPaid,
  });

  final List<CounterTargetCover> targets;
  final bool isMerged;
  final ComputedTargetTotals totals;
  final CompanySettings settings;
  final String? selectedSingleCoverId;
  final bool discEnabled;
  final DiscountKind discKind;
  final double discValue;
  final String payMode; // CASH | UPI | CARD | SPLIT
  final bool canDiscount;
  final bool canSettle;
  final bool canHold;
  final bool canCompVoid;
  final bool canReprint;
  final bool canPullRunning;
  final bool busy;
  final DateTime now;

  final ValueChanged<String?> onSelectCover;
  final VoidCallback onToggleDiscount;
  final ValueChanged<DiscountKind> onDiscKindChanged;
  final ValueChanged<double> onDiscValueChanged;
  final ValueChanged<String> onPayModeChanged;
  final VoidCallback onClearMerge;
  final ValueChanged<CounterTableBill> onToggleHold;
  final ValueChanged<CounterTableBill> onMarkComp;
  final ValueChanged<CounterTableBill> onVoidBill;
  final void Function(double amount, String title) onShowQr;
  final VoidCallback onPreviewPrint;
  final ValueChanged<CounterTableBill> onPrintAndMoveToWaiting;
  final void Function(double? cashTendered, double? splitCash, double? splitOther)
      onMarkPaid;

  @override
  State<SettlementInspectorPane> createState() =>
      _SettlementInspectorPaneState();
}

class _SettlementInspectorPaneState extends State<SettlementInspectorPane> {
  bool _showKotsTab = false;
  final _discCtrl = TextEditingController();
  final _cashCtrl = TextEditingController();
  final _splitCashCtrl = TextEditingController();
  final _splitOtherCtrl = TextEditingController();

  @override
  void didUpdateWidget(covariant SettlementInspectorPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    final targetKey = widget.targets.map((t) => t.mergeKey).join(',');
    final oldKey = oldWidget.targets.map((t) => t.mergeKey).join(',');
    if (targetKey != oldKey) {
      _cashCtrl.clear();
      _splitCashCtrl.clear();
      _splitOtherCtrl.clear();
      _discCtrl.clear();
    } else if (!widget.discEnabled && oldWidget.discEnabled) {
      _discCtrl.clear();
    }
  }

  @override
  void dispose() {
    _discCtrl.dispose();
    _cashCtrl.dispose();
    _splitCashCtrl.dispose();
    _splitOtherCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = CashCounterStyle(context);

    if (widget.targets.isEmpty) {
      return Container(
        color: s.surface,
        padding: const EdgeInsets.all(24),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.receipt_long_rounded, size: 38, color: s.subtle),
              const SizedBox(height: 8),
              Text(
                'No unpaid bill selected',
                style: s.body(13, weight: FontWeight.w700, color: s.muted),
              ),
            ],
          ),
        ),
      );
    }

    final uniqueBills = <String, CounterTableBill>{
      for (final t in widget.targets) t.bill.key: t.bill,
    }.values.toList();
    final singleBill = uniqueBills.first;
    final isRunningBill = !widget.isMerged && singleBill.isRunning;
    final showCoverTabs = !widget.isMerged && singleBill.covers.length > 1;
    final allKots = [
      for (final b in uniqueBills)
        for (final k in b.kots) (table: b.table.tableNumber, kot: k),
    ];
    final anyUnfinished = allKots.any((e) => e.kot.status != KotStatus.done);
    final totalPrints = uniqueBills.fold<int>(
      0,
      (sum, b) => sum + b.preBillPrintCount,
    );

    final String titleText;
    final String subText;
    if (widget.isMerged) {
      final tags = [for (final t in widget.targets) t.displayTag];
      titleText = 'Merge: ${tags.join(' + ')}';
      subText =
          '${widget.targets.length} Covers across ${uniqueBills.length} Table${uniqueBills.length > 1 ? 's' : ''} · Other covers stay open';
    } else {
      titleText = ((singleBill.covers.length > 1 || singleBill.isPartialCover) &&
              (widget.selectedSingleCoverId != null ||
                  singleBill.isPartialCover))
          ? 'Table ${singleBill.table.tableNumber} · ${widget.targets.first.cover.fullLabel}'
          : 'Table ${singleBill.table.tableNumber}';
      final mins = singleBill.elapsedMinutes(widget.now);
      subText =
          '${singleBill.billNo} · ${singleBill.waiterName} · Since ${formatCounterClock(singleBill.startedAt)} (${mins}m)';
    }

    final payDue = widget.totals.total;
    final tendered = double.tryParse(_cashCtrl.text.trim()) ?? 0;
    final change = tendered > payDue ? tendered - payDue : 0.0;

    return Container(
      color: s.surface,
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 5,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(titleText, style: s.head(15)),
                        if (widget.isMerged)
                          CounterPillBadge(
                            label: 'COVER MERGE',
                            bg: s.purpleBg,
                            fg: s.purpleInk,
                            fontSize: 9.5,
                          )
                        else if (isRunningBill)
                          CounterPillBadge(
                            label: 'RUNNING · NO BILL YET',
                            bg: s.brandSoft,
                            fg: s.brandInk,
                            fontSize: 9.5,
                          )
                        else if (singleBill.isHeld)
                          CounterPillBadge(
                            label: 'ON HOLD',
                            bg: s.soft,
                            fg: s.muted,
                            fontSize: 9.5,
                          )
                        else
                          CounterPillBadge(
                            label: 'UNPAID',
                            bg: s.warningBg,
                            fg: s.warning,
                            fontSize: 9.5,
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: s.body(10.5, color: s.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              if (widget.canDiscount)
                _SmallActionBtn(
                  label: '% Disc',
                  active: widget.discEnabled,
                  onTap: widget.onToggleDiscount,
                ),
              if (widget.isMerged) ...[
                const SizedBox(width: 4),
                _SmallActionBtn(
                  label: 'Unmerge',
                  onTap: widget.onClearMerge,
                ),
              ] else if (widget.canHold || widget.canCompVoid) ...[
                const SizedBox(width: 4),
                PopupMenuButton<String>(
                  tooltip: 'More bill actions',
                  padding: EdgeInsets.zero,
                  onSelected: (v) {
                    if (v == 'hold') widget.onToggleHold(singleBill);
                    if (v == 'comp') widget.onMarkComp(singleBill);
                    if (v == 'void') widget.onVoidBill(singleBill);
                  },
                  itemBuilder: (_) => [
                    if (widget.canHold)
                      PopupMenuItem(
                        value: 'hold',
                        child: Text(
                          singleBill.isHeld
                              ? '▶ Resume Active'
                              : '⏸ Move to Hold / Credit',
                        ),
                      ),
                    if (widget.canCompVoid) ...[
                      const PopupMenuItem(
                        value: 'comp',
                        child: Text('🎁 Mark Complimentary (₹0)'),
                      ),
                      PopupMenuItem(
                        value: 'void',
                        child: Text(
                          '🚫 Void / Cancel Bill',
                          style: TextStyle(color: s.danger),
                        ),
                      ),
                    ],
                  ],
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: s.soft,
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Text('⋯', style: s.body(12, weight: FontWeight.w800)),
                  ),
                ),
              ],
            ],
          ),
          Divider(height: 12, color: s.border),

          // Multi-cover tabs
          if (showCoverTabs) ...[
            Wrap(
              spacing: 4,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Covers:',
                  style: s.body(10.5, weight: FontWeight.w800, color: s.muted),
                ),
                _SegChip(
                  label: 'All Unpaid (${singleBill.unpaidCovers.length})',
                  selected: widget.selectedSingleCoverId == null,
                  onTap: () => widget.onSelectCover(null),
                ),
                for (final c in singleBill.covers)
                  c.paid
                      ? CounterPillBadge(
                          label: '✓ ${c.shortLabel} Paid',
                          bg: s.successBg,
                          fg: s.success,
                          fontSize: 10,
                        )
                      : _SegChip(
                          label:
                              '${c.shortLabel} (${formatCounterRs(c.total)})',
                          selected: widget.selectedSingleCoverId == c.cover.id,
                          onTap: () => widget.onSelectCover(c.cover.id),
                        ),
              ],
            ),
            const SizedBox(height: 6),
          ],

          // KOT Summary Bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: s.soft,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: s.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 5,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '🔥 KOT:',
                            style: s.body(10.5, weight: FontWeight.w800),
                          ),
                          CounterPillBadge(
                            label: anyUnfinished
                                ? 'Active in Kitchen'
                                : 'All Ready',
                            bg: anyUnfinished ? s.warningBg : s.successBg,
                            fg: anyUnfinished ? s.warning : s.success,
                            fontSize: 10,
                          ),
                          CounterPillBadge(
                            label: totalPrints > 0
                                ? '🖨 Printed $totalPrints' '×'
                                : 'Not Printed',
                            bg: totalPrints > 0 ? s.infoBg : s.surface,
                            fg: totalPrints > 0 ? s.info : s.muted,
                            fontSize: 10,
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: s.surface,
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(color: s.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _MiniTab(
                            label: 'Items (${widget.totals.lines.length})',
                            selected: !_showKotsTab,
                            onTap: () => setState(() => _showKotsTab = false),
                          ),
                          _MiniTab(
                            label: 'KOTs (${allKots.length})',
                            selected: _showKotsTab,
                            onTap: () => setState(() => _showKotsTab = true),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (allKots.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (final e in allKots.take(6))
                        _KotFullStatusBadge(kot: e.kot),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 6),

          // Middle Box: only as tall as its rows, so the totals follow the last
          // item. Scrolls only when the window is too short to fit them.
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              decoration: BoxDecoration(
                color: s.card,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: s.border),
              ),
              child: SingleChildScrollView(
                child: _showKotsTab
                    ? _KotsTabBody(
                        kots: allKots,
                        multiTable: uniqueBills.length > 1,
                      )
                    : _ItemsTabBody(
                        totals: widget.totals,
                        showTag:
                            widget.isMerged || singleBill.covers.length > 1,
                      ),
              ),
            ),
          ),

          // Bottom Pay Zone
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.only(top: 6),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: s.border)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Discount Row (only shown when toggled on!)
                if (widget.discEnabled) ...[
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Disc:',
                        style: s.body(
                          10.5,
                          weight: FontWeight.w800,
                          color: s.muted,
                        ),
                      ),
                      _DiscChip(
                        label: '0',
                        selected: widget.discValue == 0,
                        onTap: () {
                          _discCtrl.clear();
                          widget.onDiscValueChanged(0);
                        },
                      ),
                      _DiscChip(
                        label: '5%',
                        selected: widget.discKind == DiscountKind.percent &&
                            widget.discValue == 5,
                        onTap: () {
                          widget.onDiscKindChanged(DiscountKind.percent);
                          _discCtrl.text = '5';
                          widget.onDiscValueChanged(5);
                        },
                      ),
                      _DiscChip(
                        label: '10%',
                        selected: widget.discKind == DiscountKind.percent &&
                            widget.discValue == 10,
                        onTap: () {
                          widget.onDiscKindChanged(DiscountKind.percent);
                          _discCtrl.text = '10';
                          widget.onDiscValueChanged(10);
                        },
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5),
                        decoration: BoxDecoration(
                          color: s.surface,
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(color: s.borderStrong),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<DiscountKind>(
                            value: widget.discKind,
                            isDense: true,
                            style: s.body(10.5, weight: FontWeight.w700),
                            items: const [
                              DropdownMenuItem(
                                value: DiscountKind.percent,
                                child: Text('%'),
                              ),
                              DropdownMenuItem(
                                value: DiscountKind.flat,
                                child: Text('₹'),
                              ),
                            ],
                            onChanged: (k) {
                              if (k != null) widget.onDiscKindChanged(k);
                            },
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 52,
                        height: 24,
                        child: TextField(
                          controller: _discCtrl,
                          keyboardType: TextInputType.number,
                          style: s.mono(11),
                          decoration: InputDecoration(
                            hintText: '0',
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 4,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                          onChanged: (v) => widget.onDiscValueChanged(
                            double.tryParse(v.trim()) ?? 0,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                ],

                // Totals summary
                _TotalLine(label: 'Subtotal', amount: widget.totals.subtotal),
                if (widget.totals.discountAmount > 0)
                  _TotalLine(
                    label: 'Discount',
                    amount: -widget.totals.discountAmount,
                  ),
                if (widget.totals.taxTotal > 0) ...[
                  _TotalLine(label: 'CGST', amount: widget.totals.cgst),
                  _TotalLine(label: 'SGST', amount: widget.totals.sgst),
                ],
                if (widget.totals.serviceCharge > 0)
                  _TotalLine(
                    label: 'Service charge',
                    amount: widget.totals.serviceCharge,
                  ),
                if (widget.totals.roundOff != 0)
                  _TotalLine(
                    label: 'Round off',
                    amount: widget.totals.roundOff,
                  ),
                const SizedBox(height: 3),
                Container(
                  padding: const EdgeInsets.only(top: 4),
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: s.borderStrong)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        widget.isMerged ? 'Merged Payable' : 'Payable Total',
                        style: s.head(15),
                      ),
                      Text(
                        formatCounterRs(payDue),
                        style: s.mono(20, color: CashCounterStyle.brand),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),

                // Payment Modes
                Row(
                  children: [
                    for (final entry in const [
                      ('CASH', '💵 Cash'),
                      ('UPI', '📱 UPI'),
                      ('CARD', '💳 Card'),
                      ('SPLIT', '⚡ Multi'),
                    ]) ...[
                      if (entry.$1 != 'CASH') const SizedBox(width: 4),
                      Expanded(
                        child: _PayModeBtn(
                          label: entry.$2,
                          selected: widget.payMode == entry.$1,
                          onTap: () => widget.onPayModeChanged(entry.$1),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 5),

                // Cash / UPI / Split bar
                if (widget.payMode == 'CASH')
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: s.soft,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Cash:',
                          style: s.body(12, weight: FontWeight.w700),
                        ),
                        SizedBox(
                          width: 80,
                          height: 34,
                          child: TextField(
                            controller: _cashCtrl,
                            keyboardType: TextInputType.number,
                            style: s.mono(14),
                            decoration: InputDecoration(
                              hintText: payDue.round().toString(),
                              isDense: true,
                              filled: true,
                              fillColor: s.surface,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 8,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(6),
                              ),
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                        _DiscChip(
                          label: 'Exact',
                          large: true,
                          selected: false,
                          onTap: () => setState(
                            () => _cashCtrl.text = payDue.round().toString(),
                          ),
                        ),
                        _DiscChip(
                          label: '₹1k',
                          large: true,
                          selected: false,
                          onTap: () => setState(() => _cashCtrl.text = '1000'),
                        ),
                        _DiscChip(
                          label: '₹2k',
                          large: true,
                          selected: false,
                          onTap: () => setState(() => _cashCtrl.text = '2000'),
                        ),
                        Text(
                          'Chg: ${formatCounterRs(change)}',
                          style: s.body(
                            12.5,
                            weight: FontWeight.w800,
                            color: s.success,
                          ),
                        ),
                      ],
                    ),
                  )
                else if (widget.payMode == 'UPI')
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: s.soft,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'UPI QR for ${formatCounterRs(payDue)}',
                          style: s.body(12.5, weight: FontWeight.w700),
                        ),
                        OutlinedButton(
                          onPressed: () =>
                              widget.onShowQr(payDue, titleText),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            minimumSize: Size.zero,
                          ),
                          child: Text(
                            '📱 Show QR',
                            style: s.body(12.5, weight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                  )
                else if (widget.payMode == 'SPLIT')
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: s.soft,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        Text(
                          'Cash:',
                          style: s.body(12, weight: FontWeight.w700),
                        ),
                        const SizedBox(width: 4),
                        SizedBox(
                          width: 80,
                          height: 34,
                          child: TextField(
                            controller: _splitCashCtrl,
                            keyboardType: TextInputType.number,
                            style: s.mono(14),
                            decoration: InputDecoration(
                              hintText: '0',
                              isDense: true,
                              filled: true,
                              fillColor: s.surface,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 8,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(6),
                              ),
                            ),
                            onChanged: (v) {
                              final c = double.tryParse(v.trim()) ?? 0;
                              final rem = (payDue - c).clamp(0, payDue);
                              _splitOtherCtrl.text = rem.round().toString();
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'UPI/Card:',
                          style: s.body(12, weight: FontWeight.w700),
                        ),
                        const SizedBox(width: 4),
                        SizedBox(
                          width: 80,
                          height: 34,
                          child: TextField(
                            controller: _splitOtherCtrl,
                            keyboardType: TextInputType.number,
                            style: s.mono(14),
                            decoration: InputDecoration(
                              hintText: payDue.round().toString(),
                              isDense: true,
                              filled: true,
                              fillColor: s.surface,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 8,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(6),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                const SizedBox(height: 6),

                // Primary Actions Row
                Row(
                  children: [
                    if (isRunningBill) ...[
                      Expanded(
                        flex: 14,
                        child: FilledButton(
                          onPressed: widget.busy || !widget.canPullRunning
                              ? null
                              : () => widget.onPrintAndMoveToWaiting(singleBill),
                          style: FilledButton.styleFrom(
                            backgroundColor: CashCounterStyle.brand,
                            padding: const EdgeInsets.symmetric(vertical: 15),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(9),
                            ),
                          ),
                          child: Text(
                            '🖨 Print Bill & Move to Waiting',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: s.body(
                              11.5,
                              weight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ] else ...[
                      Expanded(
                        flex: 10,
                        child: OutlinedButton(
                          onPressed: widget.busy || !widget.canReprint
                              ? null
                              : widget.onPreviewPrint,
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 15),
                            side: BorderSide(color: s.borderStrong, width: 1.5),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(9),
                            ),
                          ),
                          child: Text(
                            '👁 Preview / Print',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: s.body(13, weight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(width: 7),
                    Expanded(
                      flex: 14,
                      child: FilledButton(
                        onPressed: widget.busy || !widget.canSettle
                            ? null
                            : () {
                                final cashVal = widget.payMode == 'CASH'
                                    ? double.tryParse(_cashCtrl.text.trim())
                                    : null;
                                final spCash = widget.payMode == 'SPLIT'
                                    ? (double.tryParse(
                                            _splitCashCtrl.text.trim(),
                                          ) ??
                                          0)
                                    : null;
                                final spOther = widget.payMode == 'SPLIT'
                                    ? (double.tryParse(
                                            _splitOtherCtrl.text.trim(),
                                          ) ??
                                          payDue)
                                    : null;
                                widget.onMarkPaid(cashVal, spCash, spOther);
                              },
                        style: FilledButton.styleFrom(
                          backgroundColor: s.success,
                          padding: const EdgeInsets.symmetric(vertical: 15),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(9),
                          ),
                        ),
                        child: widget.busy
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : Text(
                                '✓ Mark Paid (${formatCounterRs(payDue)})',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: s.body(
                                  13.5,
                                  weight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                      ),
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
}

/// One line of the bill breakdown. Shows paise, because half of a GST amount
/// is often not a whole rupee.
class _TotalLine extends StatelessWidget {
  const _TotalLine({required this.label, required this.amount});

  final String label;
  final double amount;

  @override
  Widget build(BuildContext context) {
    final s = CashCounterStyle(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: s.body(11, color: s.muted)),
          Text(
            '${amount < 0 ? '-' : ''}₹${amount.abs().toStringAsFixed(2)}',
            style: s.mono(11.5, color: s.muted),
          ),
        ],
      ),
    );
  }
}

class _ItemsTabBody extends StatelessWidget {
  const _ItemsTabBody({required this.totals, required this.showTag});
  final ComputedTargetTotals totals;
  final bool showTag;

  @override
  Widget build(BuildContext context) {
    final s = CashCounterStyle(context);
    final shown = totals.lines.take(6).toList();
    final hidden = totals.lines.length - shown.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < shown.length; i++)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 3.5),
            decoration: BoxDecoration(
              border: i == shown.length - 1
                  ? null
                  : Border(bottom: BorderSide(color: s.border)),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 24,
                  child: Text(
                    '${shown[i].line.qty}×',
                    style: s.mono(11, color: s.muted),
                  ),
                ),
                if (showTag) ...[
                  Container(
                    margin: const EdgeInsets.only(right: 4),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: s.soft,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      shown[i].tag,
                      style: s.body(9.5, weight: FontWeight.w700, color: s.muted),
                    ),
                  ),
                ],
                Expanded(
                  child: Text(
                    shown[i].line.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: s.body(11.5, weight: FontWeight.w600),
                  ),
                ),
                Text(
                  formatCounterRs(shown[i].line.lineTotal),
                  style: s.mono(11.5),
                ),
              ],
            ),
          ),
        if (hidden > 0)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Center(
              child: Text(
                '+ $hidden more items (see Preview)',
                style: s.body(10, color: s.muted),
              ),
            ),
          ),
      ],
    );
  }
}

class _KotsTabBody extends StatelessWidget {
  const _KotsTabBody({required this.kots, required this.multiTable});

  final List<({String table, KotMaster kot})> kots;
  final bool multiTable;

  @override
  Widget build(BuildContext context) {
    final s = CashCounterStyle(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Clear color & print legend
        Container(
          padding: const EdgeInsets.only(bottom: 5),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: s.border)),
          ),
          child: Wrap(
            spacing: 8,
            runSpacing: 3,
            children: [
              _LegendDot(color: s.success, label: 'Green = Ready'),
              _LegendDot(color: s.info, label: 'Blue = Cooking'),
              _LegendDot(color: s.warning, label: 'Yellow = Pending'),
              Text(
                '🖨 = Bill Printed',
                style: s.body(10, weight: FontWeight.w700, color: s.muted),
              ),
            ],
          ),
        ),
        if (kots.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Center(
              child: Text(
                'No KOT tickets linked',
                style: s.body(11.5, color: s.muted),
              ),
            ),
          )
        else
          for (final entry in kots.take(3))
            Container(
              padding: const EdgeInsets.symmetric(vertical: 4),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: s.border)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '${multiTable ? '${entry.table} · ' : ''}${entry.kot.kotNumber}'
                        '${entry.kot.createdAt != null ? ' (${formatCounterClock(entry.kot.createdAt!)})' : ''}',
                        style: s.body(11, weight: FontWeight.w800),
                      ),
                      _KotFullStatusBadge(kot: entry.kot),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Wrap(
                    spacing: 8,
                    runSpacing: 2,
                    children: [
                      for (final it in entry.kot.items.take(4))
                        () {
                          final (Color stColor, String stTxt) =
                              switch (it.status) {
                                KotItemStatus.done => (s.success, '✓ Ready'),
                                KotItemStatus.inProgress => (
                                  s.info,
                                  '● Cooking',
                                ),
                                KotItemStatus.voided => (s.danger, '✕ Void'),
                                _ => (s.warning, '⏳ Pending'),
                              };
                          return RichText(
                            text: TextSpan(
                              style: s.body(10.5),
                              children: [
                                TextSpan(
                                  text: '${it.qty}× ${it.itemNameSnapshot} ',
                                ),
                                TextSpan(
                                  text: '($stTxt)',
                                  style: TextStyle(
                                    color: stColor,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }(),
                    ],
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final s = CashCounterStyle(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: s.body(10, weight: FontWeight.w700, color: s.muted),
        ),
      ],
    );
  }
}

class _KotFullStatusBadge extends StatelessWidget {
  const _KotFullStatusBadge({required this.kot});
  final KotMaster kot;

  @override
  Widget build(BuildContext context) {
    final s = CashCounterStyle(context);
    if (kot.status == KotStatus.done) {
      return CounterPillBadge(
        label: '✓ ${kot.kotNumber} · Ready',
        bg: s.successBg,
        fg: s.success,
        fontSize: 10,
      );
    }
    if (kot.status == KotStatus.inProgress) {
      return CounterPillBadge(
        label: '${kot.kotNumber} · Cooking',
        bg: s.infoBg,
        fg: s.info,
        dotColor: s.info,
        fontSize: 10,
      );
    }
    return CounterPillBadge(
      label: '⏳ ${kot.kotNumber} · Pending',
      bg: s.warningBg,
      fg: s.warning,
      fontSize: 10,
    );
  }
}

class _SmallActionBtn extends StatelessWidget {
  const _SmallActionBtn({
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final s = CashCounterStyle(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(7),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: active ? CashCounterStyle.brand : s.soft,
          borderRadius: BorderRadius.circular(7),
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
}

class _SegChip extends StatelessWidget {
  const _SegChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = CashCounterStyle(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: selected ? s.ink : s.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: selected ? s.ink : s.border),
        ),
        child: Text(
          label,
          style: s.body(
            10.5,
            weight: FontWeight.w700,
            color: selected ? s.surface : s.muted,
          ),
        ),
      ),
    );
  }
}

class _MiniTab extends StatelessWidget {
  const _MiniTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = CashCounterStyle(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(5),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: selected ? s.ink : Colors.transparent,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(
          label,
          style: s.body(
            10.5,
            weight: FontWeight.w700,
            color: selected ? s.surface : s.muted,
          ),
        ),
      ),
    );
  }
}

class _DiscChip extends StatelessWidget {
  const _DiscChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.large = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// Bigger tap target, for the cash quick-fill buttons.
  final bool large;

  @override
  Widget build(BuildContext context) {
    final s = CashCounterStyle(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: large
            ? const EdgeInsets.symmetric(horizontal: 9, vertical: 7)
            : const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: selected ? CashCounterStyle.brand : s.surface,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: selected ? CashCounterStyle.brand : s.borderStrong,
          ),
        ),
        child: Text(
          label,
          style: s.body(
            large ? 12 : 10.5,
            weight: FontWeight.w700,
            color: selected ? Colors.white : s.ink,
          ),
        ),
      ),
    );
  }
}

class _PayModeBtn extends StatelessWidget {
  const _PayModeBtn({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = CashCounterStyle(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? s.brandSoft : s.soft,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? CashCounterStyle.brand : s.border,
            width: 1.5,
          ),
        ),
        child: Text(
          label,
          style: s.body(
            12.5,
            weight: FontWeight.w800,
            color: selected ? s.brandInk : s.ink,
          ),
        ),
      ),
    );
  }
}
