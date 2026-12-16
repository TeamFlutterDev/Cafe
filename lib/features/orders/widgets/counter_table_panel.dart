import 'package:flutter/material.dart';

import '../../../models/counter_billing.dart';
import '../../../models/cover_kot.dart';
import '../../../models/models.dart';
import 'counter_style.dart';
import 'cover_kot_view.dart';
import 'table_merge_widgets.dart';
import 'table_panel.dart' show TableSeatSummary;
import 'tables_floor.dart' show seatedFor;
import 'tables_style.dart';
import 'waiter_picker_dialog.dart';
import 'package:cafe/core/widgets/money_text.dart';

/// The busy-table side panel from the preview: expandable cover cards, then
/// "Bill whole table" (two or more covers to bill) and "New cover". New cover
/// has the focus, so Enter starts one.
class CounterTablePanel extends StatefulWidget {
  const CounterTablePanel({
    super.key,
    required this.table,
    required this.covers,
    required this.total,
    required this.loading,
    required this.busy,
    required this.onClose,
    required this.onAddItems,
    required this.onEditSent,
    required this.onBillCover,
    required this.onNewCover,
    required this.onBillTable,
    required this.onReprintCover,
    this.canEditSent = true,
    this.canReprint = true,
    this.canBill = true,
    this.billPrintsOnly = false,
    this.waiterName,
    required this.waiterColor,
    this.canChangeWaiter = true,
    this.onChangeWaiter,
    this.focusTrigger = 0,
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
  final ValueChanged<CoverSummary> onEditSent;
  final ValueChanged<CoverSummary> onBillCover;
  final VoidCallback onNewCover;
  final VoidCallback onBillTable;
  final ValueChanged<CoverSummary> onReprintCover;
  final bool canEditSent;
  final bool canReprint;

  /// False hides every Bill button.
  final bool canBill;

  /// The user cannot settle, so the Bill buttons say Print.
  final bool billPrintsOnly;
  final String? waiterName;
  final Color waiterColor;
  final bool canChangeWaiter;
  final VoidCallback? onChangeWaiter;
  final int focusTrigger;
  final bool canMerge;
  final List<CafeTable> mergedTables;
  final VoidCallback? onMergeWithOther;
  final ValueChanged<String>? onUnmergeTable;
  final VoidCallback? onSplitAll;
  final bool splitLocked;

  @override
  State<CounterTablePanel> createState() => _CounterTablePanelState();
}

class _CounterTablePanelState extends State<CounterTablePanel> {
  final _newCoverFocus = FocusNode();
  Set<String>? _expanded;
  bool _needsFocus = true;

  @override
  void didUpdateWidget(covariant CounterTablePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusTrigger != oldWidget.focusTrigger) {
      _needsFocus = true;
    }
    // The last cover to bill opens, so its Bill button is in view.
    final billable = widget.covers.where((c) => c.isBillable).toList();
    if (billable.length == 1 &&
        oldWidget.covers.where((c) => c.isBillable).length != 1) {
      _expanded = {...?_expanded, billable.first.cover.id};
    }
  }

  @override
  void dispose() {
    _newCoverFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = CounterStyle(context);
    final open = widget.covers.where((c) => !c.paid).toList();
    final billable = open.where((c) => c.isBillable).toList();
    final ordered = [...open, ...widget.covers.where((c) => c.paid)];
    if (!widget.loading) {
      // A single cover to bill starts opened.
      _expanded ??= {
        if (open.length == 1) open.first.cover.id,
        if (billable.length == 1) billable.first.cover.id,
      };
      if (_needsFocus && !widget.busy) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || widget.loading || widget.busy || !_needsFocus) return;
          _needsFocus = false;
          _newCoverFocus.requestFocus();
        });
      }
    }
    final next =
        widget.covers.fold<int>(
          0,
          (a, c) => c.cover.coverNumber > a ? c.cover.coverNumber : a,
        ) +
        1;
    final openGuests = open.fold<int>(
      0,
      (a, c) => a + (c.cover.pax < 1 ? 1 : c.cover.pax),
    );
    final seats = widget.table.effectiveSeatingCapacity;
    final seatedGuests = !widget.loading && widget.covers.isNotEmpty
        ? openGuests
        : (widget.table.isOccupied ? widget.table.effectiveActivePax : 0);
    final overSeats = seatedGuests > seats && (open.isNotEmpty || widget.table.isOccupied);
    final section = widget.table.section?.trim() ?? '';
    return Material(
      color: s.surface,
      elevation: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: s.border)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(widget.table.displayTableName, style: s.head(20)),
                          CounterBadge(
                            '🪑 $seats seat${seats == 1 ? '' : 's'} allowed',
                            background: overSeats ? s.warningBg : s.soft,
                            color: overSeats ? s.warning : s.muted,
                          ),
                          if (!widget.loading)
                            CounterBadge(
                              open.isEmpty ? 'All paid' : '${open.length} running',
                              background: s.brandSoft,
                              color: s.brandInk,
                            ),
                        ],
                      ),
                    ),
                    if (widget.canMerge && widget.onMergeWithOther != null) ...[
                      const SizedBox(width: 6),
                      TextButton.icon(
                        onPressed: widget.busy ? null : widget.onMergeWithOther,
                        icon: Icon(
                          Icons.link_rounded,
                          size: 15,
                          color: mergeInk(s.dark),
                        ),
                        label: Text(
                          widget.table.isMerged ? 'Merge +' : 'Merge',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: mergeInk(s.dark),
                          ),
                        ),
                        style: TextButton.styleFrom(
                          backgroundColor: mergeBg(s.dark),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999),
                            side: BorderSide(color: mergeBorder(s.dark)),
                          ),
                        ),
                      ),
                    ],
                    IconButton(
                      onPressed: widget.onClose,
                      tooltip: 'Close (Esc)',
                      icon: const Icon(Icons.close_rounded, size: 18),
                    ),
                  ],
                ),
                if (widget.table.isMerged && widget.mergedTables.length > 1) ...[
                  const SizedBox(height: 10),
                  MergedMembersBanner(
                    memberTables: widget.mergedTables,
                    primaryTableId: widget.table.primaryTableId,
                    busy: widget.busy,
                    onUnmergeTable: widget.onUnmergeTable,
                    onSplitAll: widget.onSplitAll,
                      splitLocked: widget.splitLocked,
                  ),
                ],
                if (section.isNotEmpty || open.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    [
                      if (section.isNotEmpty) section,
                      if (open.isNotEmpty)
                        '$openGuests of $seats seats occupied',
                    ].join(' · '),
                    style: s.body(
                      12,
                      weight: overSeats ? FontWeight.w600 : FontWeight.w500,
                      color: overSeats ? s.warning : s.muted,
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                WaiterBannerRow(
                  waiterName: widget.waiterName,
                  waiterColor: widget.waiterColor,
                  canChange: widget.canChangeWaiter && !widget.busy,
                  onChange: widget.onChangeWaiter,
                ),
                const SizedBox(height: 10),
                TableSeatSummary(
                  seats: seats,
                  seatedGuests: seatedGuests,
                  total: widget.total,
                  coverCount: widget.covers.length,
                  loading: widget.loading,
                ),
              ],
            ),
          ),
          Expanded(
            child: ColoredBox(
              color: s.bg,
              child: widget.loading
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 14,
                      ),
                      children: [for (final c in ordered) _card(s, c)],
                    ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: s.border)),
            ),
            child: Row(
              children: [
                // A single cover is billed from its own card.
                if (widget.canBill && billable.length > 1) ...[
                  Expanded(
                    child: _button(
                      s,
                      '${widget.billPrintsOnly ? 'Print' : 'Bill'} whole table · ${rupees(widget.total)}',
                      widget.busy ? null : widget.onBillTable,
                      busy: widget.busy,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: _button(
                    s,
                    '＋ New cover $next',
                    widget.busy || widget.loading ? null : widget.onNewCover,
                    background: CounterStyle.brand,
                    focusNode: _newCoverFocus,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _button(
    CounterStyle s,
    String label,
    VoidCallback? onTap, {
    Color? background,
    FocusNode? focusNode,
    bool busy = false,
  }) => OutlinedButton(
    focusNode: focusNode,
    onPressed: onTap,
    style:
        OutlinedButton.styleFrom(
          backgroundColor: background ?? s.surface,
          foregroundColor: background == null ? s.ink : Colors.white,
          disabledForegroundColor: s.subtle,
          disabledBackgroundColor: background?.withValues(alpha: 0.45),
          minimumSize: const Size.fromHeight(44),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ).copyWith(
          // The focused button is ringed, so Enter is not a surprise.
          side: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.focused)
                ? BorderSide(color: s.ink, width: 2)
                : BorderSide(color: background ?? s.borderStrong, width: 1.5),
          ),
        ),
    child: busy
        ? SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: background == null ? s.ink : Colors.white,
            ),
          )
        : MoneyText(
            label,
            maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: s.body(
        13.5,
        weight: FontWeight.w700,
        color: background != null
            ? Colors.white
            : onTap == null
            ? s.subtle
            : s.ink,
      ),
    ),
  );

  Widget _card(CounterStyle s, CoverSummary c) {
    final id = c.cover.id;
    final expanded = _expanded?.contains(id) ?? false;
    final since = c.cover.createdAt;
    final kots = widget.kotsByCover[id] ?? const <CoverKotTicket>[];
    final subtitle = c.paid
        ? 'Bill ${c.settlementNo ?? c.billNumber ?? ''}'
        : [
            '${c.cover.pax} guest${c.cover.pax == 1 ? '' : 's'}',
            '${c.lines.length} item${c.lines.length == 1 ? '' : 's'}',
            if (since != null) seatedFor(since),
          ].join(' · ');
    return Container(
      key: ValueKey(id),
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: c.paid ? s.soft : s.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: expanded ? CounterStyle.brand : s.border,
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => setState(() {
              final next = {...?_expanded};
              expanded ? next.remove(id) : next.add(id);
              _expanded = next;
            }),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: c.paid ? s.successBg : s.brandSoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      c.paid ? '✓' : '${c.cover.coverNumber}',
                      style: s.head(
                        14,
                        color: c.paid ? s.success : s.brandInk,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              c.cover.displayName,
                              style: s.body(14, weight: FontWeight.w700),
                            ),
                            if (c.paid)
                              CounterBadge(
                                'Paid · ${(c.paymentMode ?? '').toUpperCase()}',
                                background: s.successBg,
                                color: s.success,
                              )
                            else if (c.isPrinted)
                              CounterBadge(
                                '🖨 Bill printed',
                                background: s.warningBg,
                                color: s.warning,
                              ),
                          ],
                        ),
                        Text(subtitle, style: s.body(12, color: s.muted)),
                        if (kots.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          CoverKotSummary(tickets: kots),
                        ],
                      ],
                    ),
                  ),
                  MoneyText(rupees(c.total), style: s.mono(15)),
                  const SizedBox(width: 8),
                  Icon(
                    expanded
                        ? Icons.arrow_drop_up_rounded
                        : Icons.arrow_drop_down_rounded,
                    color: s.subtle,
                  ),
                ],
              ),
            ),
          ),
          if (expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Divider(height: 12, color: s.borderStrong),
                  if (kots.isNotEmpty)
                    CoverKotList(tickets: kots, accent: CounterStyle.brand)
                  else
                    for (final l in c.lines)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 36,
                            child: Text(
                              '${l.qty}×',
                              style: s.mono(13, color: s.muted),
                            ),
                          ),
                          Expanded(child: Text(l.name, style: s.body(13))),
                          MoneyText(rupees(l.lineTotal), style: s.mono(13)),
                        ],
                      ),
                    ),
                  const SizedBox(height: 10),
                  if (c.paid)
                    if (widget.canReprint)
                      _button(
                        s,
                        '🖨 Reprint bill',
                        widget.busy ? null : () => widget.onReprintCover(c),
                      )
                    else
                      const SizedBox.shrink()
                  else
                    Row(
                      children: [
                        Expanded(
                          flex: 10,
                          child: _button(
                            s,
                            '＋ Add',
                            widget.busy ? null : () => widget.onAddItems(c),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          flex: 10,
                          child: _button(
                            s,
                            '✎ Edit',
                            widget.busy ||
                                    !widget.canEditSent ||
                                    c.lines.isEmpty
                                ? null
                                : () => widget.onEditSent(c),
                          ),
                        ),
                        if (widget.canBill) ...[
                          const SizedBox(width: 6),
                          Expanded(
                            flex: 13,
                            child: _button(
                              s,
                              '${widget.billPrintsOnly ? 'Print' : 'Bill'} ${rupees(c.total)}',
                              widget.busy || c.total <= 0
                                  ? null
                                  : () => widget.onBillCover(c),
                              background: const Color(0xFF15803D),
                            ),
                          ),
                        ],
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
