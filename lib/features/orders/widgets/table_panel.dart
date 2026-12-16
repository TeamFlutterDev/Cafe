import 'package:cafe/features/orders/widgets/cover_kot_view.dart';
import 'package:cafe/features/orders/widgets/table_merge_widgets.dart';
import 'package:cafe/features/orders/widgets/tables_floor.dart';
import 'package:cafe/features/orders/widgets/tables_style.dart';
import 'package:cafe/features/orders/widgets/waiter_picker_dialog.dart';
import 'package:cafe/models/counter_billing.dart';
import 'package:cafe/models/cover_kot.dart';
import 'package:cafe/models/models.dart';
import 'package:cafe/models/waiter.dart';
import 'package:flutter/material.dart';
import 'package:cafe/core/widgets/money_text.dart';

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
    this.canBill = true,
    this.billPrintsOnly = false,
    this.showWaiterControls = false,
    this.waiterName,
    this.waiterColor = kNoWaiterColor,
    this.canChangeWaiter = true,
    this.onChangeWaiter,
    this.canMerge = false,
    this.mergedTables = const [],
    this.onMergeWithOther,
    this.onUnmergeTable,
    this.onSplitAll,
    this.splitLocked = false,
    this.kotsByCover = const {},
  });

  final CafeTable table;
  final List<CoverSummary> covers;

  /// KOTs per cover id; a cover without an entry shows its plain item list.
  final Map<String, List<CoverKotTicket>> kotsByCover;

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

  /// False hides every Bill button.
  final bool canBill;

  /// The user cannot settle, so the Bill buttons say Print.
  final bool billPrintsOnly;
  final bool showWaiterControls;
  final String? waiterName;
  final Color waiterColor;
  final bool canChangeWaiter;
  final VoidCallback? onChangeWaiter;
  final bool canMerge;
  final List<CafeTable> mergedTables;
  final VoidCallback? onMergeWithOther;
  final ValueChanged<String>? onUnmergeTable;
  final VoidCallback? onSplitAll;
  final bool splitLocked;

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
    final totalSeats = table.effectiveSeatingCapacity;
    final freeSeats = (totalSeats - seatedGuests).clamp(
      0,
      totalSeats,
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
                            'Table ${table.displayTableName}',
                            style: s.text(22, weight: FontWeight.w800),
                          ),
                          Text(
                            [
                              if (table.section?.isNotEmpty ?? false)
                                table.section!,
                              if (!table.isMerged) tableSizeLabel(table),
                              '🪑 $totalSeats seats',
                              if (table.isOccupied && since != null)
                                'Seated ${seatedFor(since)}',
                            ].join(' · '),
                            style: s.text(13, color: s.mute),
                          ),
                        ],
                      ),
                    ),
                    if (widget.canMerge && widget.onMergeWithOther != null) ...[
                      TextButton.icon(
                        onPressed: widget.busy ? null : widget.onMergeWithOther,
                        icon: Icon(
                          Icons.link_rounded,
                          size: 16,
                          color: mergeInk(s.dark),
                        ),
                        label: Text(
                          table.isMerged ? 'Merge +' : 'Merge',
                          style: s.text(
                            12,
                            weight: FontWeight.w700,
                            color: mergeInk(s.dark),
                          ),
                        ),
                        style: TextButton.styleFrom(
                          backgroundColor: mergeBg(s.dark),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999),
                            side: BorderSide(color: mergeBorder(s.dark)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    IconButton(
                      onPressed: widget.onClose,
                      tooltip: 'Close',
                      icon: const Icon(Icons.close_rounded),
                      style: IconButton.styleFrom(backgroundColor: s.soft),
                    ),
                  ],
                ),
                if (table.isMerged && widget.mergedTables.length > 1) ...[
                  const SizedBox(height: 10),
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: MergedMembersBanner(
                      memberTables: widget.mergedTables,
                      primaryTableId: table.primaryTableId,
                      busy: widget.busy,
                      onUnmergeTable: widget.onUnmergeTable,
                      onSplitAll: widget.onSplitAll,
                      splitLocked: widget.splitLocked,
                    ),
                  ),
                ],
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
                  child: TableSeatSummary(
                    seats: totalSeats,
                    seatedGuests: seatedGuests,
                    total: widget.total,
                    coverCount: covers.length,
                    loading: widget.loading,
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
          // A single cover is billed from its own card.
          if (widget.canBill &&
              !widget.loading &&
              covers.where((c) => c.isBillable).length > 1)
            SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: s.line)),
                ),
                child: TablesButton(
                  label: '${widget.billPrintsOnly ? 'Print' : 'Bill'} whole table · ${rupees(widget.total)}',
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

  /// Fixed-height card; the dish list opens inside it and scrolls.
  Widget _coverCard(TablesStyle s, CoverSummary c) {
    final color = c.paid
        ? const Color(0xFF16A34A)
        : TablesStyle.cover(c.cover.coverNumber);
    final open = _expandedId == c.cover.id;
    final more = c.lines.length - 2;
    final kots = widget.kotsByCover[c.cover.id] ?? const <CoverKotTicket>[];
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
                if (widget.canBill)
                  TablesButton(
                    label: widget.billPrintsOnly ? 'Print' : 'Bill',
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
                    child: kots.isNotEmpty
                        ? CoverKotSummary(tickets: kots)
                        : Text(
                            preview,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: s.text(13, color: s.mute),
                          ),
                  ),
                  if (kots.isNotEmpty)
                    Text(
                      open ? 'Hide' : 'Items',
                      style: s.text(13, weight: FontWeight.w700, color: color),
                    )
                  else if (more > 0)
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
          if (open && kots.isNotEmpty)
            CoverKotList(tickets: kots, accent: color)
          else if (open)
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
                          MoneyText(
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

/// Seat-occupancy banner showing free/full/over-capacity status and visual
/// per-seat squares, shared by [TableSeatSummary], [CounterTicket], and [CartPane].
class TableSeatBanner extends StatelessWidget {
  const TableSeatBanner({
    super.key,
    required this.seats,
    required this.seatedGuests,
    this.otherSeatedGuests = 0,
    this.subtitle,
    this.note,
  });

  final int seats;
  final int seatedGuests;
  final int otherSeatedGuests;
  final String? subtitle;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final s = TablesStyle(context);
    final safeSeats = seats < 1 ? 1 : seats;
    final safeSeated = seatedGuests < 0 ? 0 : seatedGuests;
    final safeOther = otherSeatedGuests.clamp(0, safeSeated);
    final thisCoverGuests = safeSeated - safeOther;
    final over = safeSeated > safeSeats;
    final freeSeats = (safeSeats - safeSeated).clamp(0, safeSeats);
    const otherSeatColor = Color(0xFF64748B);
    final thisCoverColor = over ? const Color(0xFFD97706) : TablesStyle.brand;

    final Color bannerBg;
    final Color bannerBorder;
    final Color titleColor;
    final String bannerTitle;

    if (over) {
      bannerBg = s.dark ? const Color(0xFF3A2D10) : const Color(0xFFFEF3C7);
      bannerBorder = s.dark ? const Color(0xFFD97706) : const Color(0xFFFCD34D);
      titleColor = s.dark ? const Color(0xFFFBBF24) : const Color(0xFFD97706);
      bannerTitle = 'Over capacity ($safeSeated of $safeSeats seats)';
    } else if (freeSeats > 0) {
      bannerBg = s.dark ? const Color(0xFF142E1E) : const Color(0xFFDCFCE7);
      bannerBorder = s.dark
          ? const Color(0xFF22C55E).withValues(alpha: 0.35)
          : const Color(0xFF86EFAC);
      titleColor = s.free;
      bannerTitle = '$freeSeats seat${freeSeats == 1 ? '' : 's'} free';
    } else {
      bannerBg = s.soft;
      bannerBorder = s.line;
      titleColor = s.ink;
      bannerTitle = 'Table full (0 seats free)';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bannerBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: bannerBorder),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  bannerTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: s.text(
                    13.5,
                    weight: FontWeight.w800,
                    color: titleColor,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle ??
                      '$safeSeated seated out of $safeSeats available seats',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: s.text(12, color: s.mute),
                ),
                if (safeOther > 0 && subtitle == null) ...[
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _SeatLegendChip(
                        color: otherSeatColor,
                        label: '$safeOther other cover',
                        textColor: s.mute,
                      ),
                      _SeatLegendChip(
                        color: thisCoverColor,
                        label: '$thisCoverGuests this cover',
                        textColor: s.mute,
                      ),
                    ],
                  ),
                ],
                if (note != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    note!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: s.text(
                      11.5,
                      weight: FontWeight.w600,
                      color: titleColor,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 105),
            child: Wrap(
              spacing: 3,
              runSpacing: 3,
              alignment: WrapAlignment.end,
              children: [
                for (var i = 0; i < safeSeats; i++)
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: i < safeOther
                          ? otherSeatColor
                          : i < safeSeated
                          ? thisCoverColor
                          : s.free.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(3),
                      border: i < safeSeated
                          ? null
                          : Border.all(color: s.free, width: 1.3),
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

class _SeatLegendChip extends StatelessWidget {
  const _SeatLegendChip({
    required this.color,
    required this.label,
    required this.textColor,
  });

  final Color color;
  final String label;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 4),
        MoneyText(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: textColor,
          ),
        ),
      ],
    );
  }
}

/// Seat-occupancy banner and 3-card summary (Total, Covers, Seats free)
/// shared by the right-side table drawers ([TablePanel] and [CounterTablePanel]).
class TableSeatSummary extends StatelessWidget {
  const TableSeatSummary({
    super.key,
    required this.seats,
    required this.seatedGuests,
    required this.total,
    required this.coverCount,
    this.loading = false,
  });

  final int seats;
  final int seatedGuests;
  final double total;
  final int coverCount;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final s = TablesStyle(context);
    final safeSeats = seats < 1 ? 1 : seats;
    final safeSeated = seatedGuests < 0 ? 0 : seatedGuests;
    final freeSeats = (safeSeats - safeSeated).clamp(0, safeSeats);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TableSeatBanner(seats: safeSeats, seatedGuests: safeSeated),
        const SizedBox(height: 10),
        Row(
          children: [
            _statCard(
              s,
              value: loading ? '–' : rupees(total),
              label: 'Total',
            ),
            const SizedBox(width: 8),
            _statCard(
              s,
              value: loading ? '–' : '$coverCount',
              label: 'Covers',
            ),
            const SizedBox(width: 8),
            _statCard(
              s,
              value: '$freeSeats',
              label: 'Seats free',
              valueColor: freeSeats > 0 ? s.free : s.ink,
            ),
          ],
        ),
      ],
    );
  }

  Widget _statCard(
    TablesStyle s, {
    required String value,
    required String label,
    Color? valueColor,
  }) => Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: s.soft,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MoneyText(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: s.mono(15.5, weight: FontWeight.w800, color: valueColor),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: s.text(11.5, color: s.mute),
          ),
        ],
      ),
    ),
  );
}
