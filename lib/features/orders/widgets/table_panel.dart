import 'package:cafe/features/orders/widgets/tables_floor.dart';
import 'package:cafe/features/orders/widgets/tables_style.dart';
import 'package:cafe/features/orders/widgets/waiter_picker_dialog.dart';
import 'package:cafe/models/counter_billing.dart';
import 'package:cafe/models/models.dart';
import 'package:cafe/models/waiter.dart';
import 'package:flutter/material.dart';

export 'package:cafe/models/counter_billing.dart' show CoverLine, CoverSummary;

/// Side panel for one table: totals, a card per cover and table actions.
class TablePanel extends StatefulWidget {
  const TablePanel({
    super.key,
    required this.table,
    required this.covers,
    required this.total,
    required this.loading,
    required this.busy,
    required this.onClose,
    required this.onAddItems,
    required this.onBillCover,
    required this.onNewCover,
    required this.onBillTable,
    this.onEditSent,
    this.onReprintCover,
    this.canEditSent = true,
    this.canReprint = true,
    this.showWaiterControls = false,
    this.waiterName,
    this.waiterColor = kNoWaiterColor,
    this.canChangeWaiter = true,
    this.onChangeWaiter,
  });

  final CafeTable table;
  final List<CoverSummary> covers;

  /// Unpaid amount for the whole table.
  final double total;
  final bool loading;
  final bool busy;
  final VoidCallback onClose;
  final ValueChanged<CoverSummary> onAddItems;
  final ValueChanged<CoverSummary> onBillCover;
  final VoidCallback onNewCover;
  final VoidCallback onBillTable;
  final ValueChanged<CoverSummary>? onEditSent;
  final ValueChanged<CoverSummary>? onReprintCover;
  final bool canEditSent;
  final bool canReprint;
  final bool showWaiterControls;
  final String? waiterName;
  final Color waiterColor;
  final bool canChangeWaiter;
  final VoidCallback? onChangeWaiter;

  @override
  State<TablePanel> createState() => _TablePanelState();
}

class _TablePanelState extends State<TablePanel> {
  String? _expandedId;

  @override
  Widget build(BuildContext context) {
    final s = TablesStyle(context);
    final table = widget.table;
    final since = table.occupiedSince;
    final covers = widget.covers;
    final openCovers = covers.where((c) => !c.paid).toList();
    final seatedGuests = !widget.loading && covers.isNotEmpty
        ? openCovers.fold<int>(
            0,
            (a, c) => a + (c.cover.pax < 1 ? 1 : c.cover.pax),
          )
        : (table.isOccupied ? table.effectiveActivePax : 0);
    final freeSeats = (table.seatingCapacity - seatedGuests).clamp(
      0,
      table.seatingCapacity,
    );

    return Material(
      color: s.panel,
      elevation: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 14),
            child: Column(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Table ${table.tableName}',
                            style: s.text(22, weight: FontWeight.w800),
                          ),
                          Text(
                            [
                              if (table.section?.isNotEmpty ?? false)
                                table.section!,
                              tableSizeLabel(table),
                              '🪑 ${table.seatingCapacity} seats',
                            ].join(' · '),
                            style: s.text(13, color: s.mute),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: widget.onClose,
                      tooltip: 'Close',
                      icon: const Icon(Icons.close_rounded),
                      style: IconButton.styleFrom(backgroundColor: s.soft),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (widget.showWaiterControls) ...[
                  WaiterBannerRow(
                    waiterName: widget.waiterName,
                    waiterColor: widget.waiterColor,
                    canChange: widget.canChangeWaiter && !widget.busy,
                    onChange: widget.onChangeWaiter,
                  ),
                  const SizedBox(height: 10),
                ],
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Row(
                    children: [
                      _stat(s, rupees(widget.total), 'Total'),
                      const SizedBox(width: 8),
                      _stat(s, '${covers.length}', 'Covers'),
                      const SizedBox(width: 8),
                      _stat(
                        s,
                        '$freeSeats',
                        'Seats free',
                        valueColor: freeSeats > 0 ? s.free : null,
                      ),
                      const SizedBox(width: 8),
                      _stat(
                        s,
                        since == null || !table.isOccupied
                            ? '–'
                            : seatedFor(since),
                        'Seated',
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: s.line),
          Expanded(
            child: widget.loading
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
                    children: [
                      if (covers.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 24),
                          child: Text(
                            'No orders yet.\nStart a cover to take an order.',
                            textAlign: TextAlign.center,
                            style: s.text(14, color: s.mute),
                          ),
                        ),
                      for (final c in covers) _coverCard(s, c),
                      OutlinedButton.icon(
                        onPressed: widget.busy ? null : widget.onNewCover,
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: Text(
                          covers.isEmpty
                              ? 'Start a cover'
                              : freeSeats > 0
                              ? 'New cover for another guest ($freeSeats free)'
                              : 'New cover for another guest',
                          style: s.text(
                            14,
                            weight: FontWeight.w700,
                            color: TablesStyle.brand,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: TablesStyle.brand,
                          minimumSize: const Size.fromHeight(46),
                          side: BorderSide(color: s.line, width: 1.5),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
          if (!widget.loading && widget.total > 0)
            SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: s.line)),
                ),
                child: TablesButton(
                  label: 'Bill whole table · ${rupees(widget.total)}',
                  onPressed: widget.onBillTable,
                  busy: widget.busy,
                  background: TablesStyle.brand,
                  foreground: Colors.white,
                  height: 48,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _stat(
    TablesStyle s,
    String value,
    String label, {
    Color? valueColor,
  }) => Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: s.soft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: s.text(16, weight: FontWeight.w800, color: valueColor),
          ),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: s.text(12, color: s.mute)),
        ],
      ),
    ),
  );

  /// Fixed-height card; the dish list opens inside it and scrolls.
  Widget _coverCard(TablesStyle s, CoverSummary c) {
    final color = c.paid
        ? const Color(0xFF16A34A)
        : TablesStyle.cover(c.cover.coverNumber);
    final open = _expandedId == c.cover.id;
    final more = c.lines.length - 2;
    final preview = c.lines
        .take(2)
        .map((l) => '${l.qty}× ${l.name}')
        .join(' · ');

    final subtitleParts = <String>[
      '${c.itemCount} item${c.itemCount == 1 ? '' : 's'}',
      rupees(c.total),
      if (!c.paid && c.cover.pax > 1) '${c.cover.pax} pax',
      if (c.paid)
        'Paid${c.paymentMode != null && c.paymentMode!.isNotEmpty ? ' · ${c.paymentMode!.toUpperCase()}' : ''}',
    ];

    return Container(
      key: ValueKey(c.cover.id),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      decoration: BoxDecoration(
        color: c.paid ? s.soft : s.tint(color),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: c.paid ? s.line : color.withValues(alpha: 0.35),
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: c.paid ? color.withValues(alpha: 0.78) : color,
                child: c.paid
                    ? const Icon(Icons.check_rounded, color: Colors.white)
                    : Text(
                        '${c.cover.coverNumber}',
                        style: s.text(
                          15,
                          weight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            c.cover.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: s.text(
                              15,
                              weight: FontWeight.w700,
                              color: c.paid ? s.mute : s.ink,
                            ),
                          ),
                        ),
                        if (!c.paid && c.isPrinted) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF3C7),
                              borderRadius: BorderRadius.circular(99),
                              border: Border.all(
                                color: const Color(0xFFD97706),
                              ),
                            ),
                            child: Text(
                              'Bill printed',
                              style: s.text(
                                10.5,
                                weight: FontWeight.w700,
                                color: const Color(0xFF92400E),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    Text(
                      subtitleParts.join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: s.text(12, color: s.mute),
                    ),
                  ],
                ),
              ),
              if (c.paid && widget.onReprintCover != null && widget.canReprint)
                TablesButton(
                  label: 'Reprint',
                  height: 34,
                  onPressed: widget.busy
                      ? null
                      : () => widget.onReprintCover!(c),
                  background: s.panel,
                  foreground: s.ink,
                  border: s.line,
                ),
            ],
          ),
          if (!c.paid) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                TablesButton(
                  label: '+ Add',
                  height: 36,
                  onPressed: widget.busy ? null : () => widget.onAddItems(c),
                  background: color,
                  foreground: Colors.white,
                ),
                if (widget.onEditSent != null && c.lines.isNotEmpty)
                  TablesButton(
                    label: '✎ Edit',
                    height: 36,
                    onPressed: widget.busy || !widget.canEditSent
                        ? null
                        : () => widget.onEditSent!(c),
                    background: s.panel,
                    foreground: s.ink,
                    border: s.line,
                  ),
                TablesButton(
                  label: 'Bill',
                  height: 36,
                  onPressed: widget.busy || c.total <= 0
                      ? null
                      : () => widget.onBillCover(c),
                  background: s.panel,
                  foreground: color,
                  border: color.withValues(alpha: 0.35),
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          InkWell(
            onTap: () => setState(() => _expandedId = open ? null : c.cover.id),
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      preview,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: s.text(13, color: s.mute),
                    ),
                  ),
                  if (more > 0)
                    Text(
                      ' +$more more',
                      style: s.text(13, weight: FontWeight.w700, color: color),
                    ),
                  Icon(
                    open
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 20,
                    color: color,
                  ),
                ],
              ),
            ),
          ),
          if (open)
            Container(
              constraints: const BoxConstraints(maxHeight: 176),
              decoration: BoxDecoration(
                color: s.panel,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: color.withValues(alpha: 0.35)),
              ),
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                children: [
                  for (final l in c.lines)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 32,
                            child: Text(
                              '${l.qty}×',
                              style: s.text(
                                13,
                                weight: FontWeight.w800,
                                color: color,
                              ),
                            ),
                          ),
                          Expanded(child: Text(l.name, style: s.text(13))),
                          Text(
                            rupees(l.amount),
                            style: s.text(13, weight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
