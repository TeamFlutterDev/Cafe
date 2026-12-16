import 'package:flutter/material.dart';

import '../../../models/models.dart';
import '../../../models/waiter.dart';
import 'counter_style.dart';
import 'table_merge_widgets.dart';
import 'tables_floor.dart';
import 'tables_style.dart';
import 'package:cafe/core/widgets/money_text.dart';

/// The main-system floor from the preview. Admins also get the status filters
/// and the day's figures above it ([adminExtras]).
class CounterFloor extends StatelessWidget {
  const CounterFloor({
    super.key,
    required this.tables,
    required this.waiters,
    required this.waiterFilter,
    required this.onWaiterFilter,
    required this.selectedId,
    required this.onTap,
    required this.onJump,
    this.jumpController,
    this.jumpFocusNode,
    this.adminExtras = false,
    this.filter = TableFilter.all,
    this.onFilter,
    this.cardMinWidth = 176,
    this.onCardMinWidthChanged,
    this.canMerge = false,
    this.mergeMode = false,
    this.mergeSelectedIds = const {},
    this.onToggleMergeMode,
  });

  /// Already in table-number order.
  final List<CafeTable> tables;
  final List<UserProfile> waiters;

  /// A waiter id, '' for tables with no waiter, or null for all.
  final String? waiterFilter;
  final ValueChanged<String?> onWaiterFilter;
  final String? selectedId;
  final ValueChanged<CafeTable> onTap;
  final ValueChanged<String> onJump;
  final TextEditingController? jumpController;
  final FocusNode? jumpFocusNode;
  final bool adminExtras;
  final TableFilter filter;
  final ValueChanged<TableFilter>? onFilter;
  final double cardMinWidth;
  final ValueChanged<double>? onCardMinWidthChanged;
  final bool canMerge;
  final bool mergeMode;
  final Set<String> mergeSelectedIds;
  final VoidCallback? onToggleMergeMode;

  bool _matches(CafeTable t) {
    final waiter = resolveTableWaiter(t, waiters).id ?? '';
    final byWaiter = waiterFilter == null || waiter == waiterFilter;
    final byStatus =
        !adminExtras ||
        switch (filter) {
          TableFilter.all => true,
          TableFilter.occupied => t.isOccupied,
          TableFilter.free => t.isFree,
          TableFilter.seatsFree => t.hasFreeSeats,
          TableFilter.merged => t.isMerged,
        };
    return byWaiter && byStatus;
  }

  @override
  Widget build(BuildContext context) {
    final s = CounterStyle(context);
    final displayTables = collapseMergedFloorTables(tables);
    final sections = <String, List<CafeTable>>{};
    for (final t in displayTables.where(_matches)) {
      final name = t.section?.trim() ?? '';
      (sections[name.isEmpty ? 'Tables' : name] ??= []).add(t);
    }
    return Material(
      color: s.surface,
      child: LayoutBuilder(
        builder: (context, box) {
          final isXs = cardMinWidth <= 134;
          final isCompact = cardMinWidth <= 165;
          final spacing = isXs ? 8.0 : 12.0;
          final innerWidth = (box.maxWidth - 36).clamp(0.0, double.infinity);
          final columns = tableGridColumns(
            innerWidth,
            cardMinWidth,
            spacing: spacing,
          );
          final width = (innerWidth - spacing * (columns - 1)) / columns;
          final tileHeight = isXs
              ? 106.0
              : isCompact
              ? 116.0
              : 124.0;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _filterBar(s, columns: columns),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    18,
                    16,
                    18,
                    mergeMode ? 96 : 24,
                  ),
                  children: [
                    if (mergeMode && onToggleMergeMode != null)
                      MergeModeGuideBanner(
                        onExit: onToggleMergeMode!,
                        margin: const EdgeInsets.only(bottom: 14),
                      ),
                    if (adminExtras) ..._adminStats(s, innerWidth),
                    if (sections.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(40),
                        child: Text(
                          'No tables match this filter',
                          textAlign: TextAlign.center,
                          style: s.body(14, color: s.muted),
                        ),
                      ),
                    for (final e in sections.entries) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 6, bottom: 10),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              e.key.toUpperCase(),
                              style: s.body(
                                12,
                                weight: FontWeight.w700,
                                color: s.subtle,
                              ),
                            ),
                            CounterBadge(
                              '${e.value.length} tables · 🪑 ${e.value.fold<int>(0, (sum, t) => sum + t.effectiveSeatingCapacity)} seats',
                              background: s.soft,
                              color: s.muted,
                            ),
                            CounterBadge(
                              '${e.value.fold<int>(0, (sum, t) => sum + t.remainingSeats)} free',
                              background: s.successBg,
                              color: s.success,
                            ),
                          ],
                        ),
                      ),
                      Wrap(
                        spacing: spacing,
                        runSpacing: spacing,
                        children: [
                          for (final t in e.value)
                            SizedBox(
                              width: width,
                              child: _tile(
                                s,
                                t,
                                height: tileHeight,
                                xs: isXs,
                                compact: isCompact,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 18),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _filterBar(CounterStyle s, {required int columns}) {
    final displayTables = collapseMergedFloorTables(tables);
    int count(String id) => displayTables
        .where((t) => (resolveTableWaiter(t, waiters).id ?? '') == id)
        .length;
    final fStats = computeFloorStats(tables);
    final occupiedCount = fStats.occupiedCount;
    final waiterChips = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        CounterChip(
          label: 'All tables',
          selected: waiterFilter == null,
          onTap: () => onWaiterFilter(null),
        ),
        for (final w in waiters)
          CounterChip(
            label: w.fullName,
            leading: WaiterDot(effectiveWaiterColor(w, waiters)),
            count: count(w.id),
            selected: waiterFilter == w.id,
            onTap: () => onWaiterFilter(waiterFilter == w.id ? null : w.id),
          ),
        CounterChip(
          label: 'No waiter',
          leading: const WaiterDot(kNoWaiterColor, hollow: true),
          count: count(''),
          selected: waiterFilter == '',
          onTap: () => onWaiterFilter(waiterFilter == '' ? null : ''),
        ),
      ],
    );

    final sizeControl = onCardMinWidthChanged == null
        ? null
        : TableCardSizeControl(
            cardMinWidth: cardMinWidth,
            onChanged: onCardMinWidthChanged!,
            columns: columns,
          );

    final jumpGroup = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Table no.', style: s.body(13, color: s.muted)),
        const SizedBox(width: 8),
        SizedBox(
          width: 130,
          child: _JumpField(
            controller: jumpController,
            focusNode: jumpFocusNode,
            onSubmitted: onJump,
          ),
        ),
        const SizedBox(width: 8),
        const KeyCap('Enter'),
      ],
    );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: s.border)),
      ),
      child: adminExtras
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final (value, label, n) in [
                          (TableFilter.all, 'All', displayTables.length),
                          (TableFilter.occupied, 'Occupied', occupiedCount),
                          (
                            TableFilter.free,
                            'Available',
                            fStats.freeCount,
                          ),
                          (
                            TableFilter.seatsFree,
                            'Seats free',
                            fStats.seatsFreeFilterCount,
                          ),
                          (
                            TableFilter.merged,
                            'Merged',
                            displayTables.where((t) => t.isMerged).length,
                          ),
                        ])
                          CounterChip(
                            label: label,
                            count: n,
                            selected: filter == value,
                            onTap: () => onFilter?.call(value),
                          ),
                      ],
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (canMerge && onToggleMergeMode != null)
                          MergeModeButton(
                            active: mergeMode,
                            onTap: onToggleMergeMode!,
                          ),
                        ?sizeControl,
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [waiterChips, jumpGroup],
                ),
              ],
            )
          : Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                waiterChips,
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (canMerge && onToggleMergeMode != null)
                      MergeModeButton(
                        active: mergeMode,
                        onTap: onToggleMergeMode!,
                      ),
                    ?sizeControl,
                    jumpGroup,
                  ],
                ),
              ],
            ),
    );
  }

  List<Widget> _adminStats(CounterStyle s, double width) {
    final fStats = computeFloorStats(tables);
    final figures = [
      (
        rupees(fStats.runningTotal),
        'Running total',
      ),
      ('${fStats.coverCount}', 'Open covers'),
      ('${fStats.freeCount}', 'Tables free'),
      (
        fStats.longestSeated == null ? '—' : seatedFor(fStats.longestSeated!),
        'Longest seated',
      ),
    ];
    final columns = width >= 640 ? 4 : 2;
    final box = (width - 12 * (columns - 1)) / columns;
    return [
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (final (value, label) in figures)
            Container(
              width: box,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                border: Border.all(color: s.border, width: 1.5),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MoneyText(value, style: s.head(22)),
                  Text(label, style: s.body(12, color: s.muted)),
                ],
              ),
            ),
        ],
      ),
      const SizedBox(height: 14),
    ];
  }

  Widget _tile(
    CounterStyle s,
    CafeTable t, {
    double height = 124,
    bool xs = false,
    bool compact = false,
  }) {
    final waiter = resolveTableWaiter(t, waiters);
    final busy = t.isOccupied;
    final merged = t.isMerged;
    final printed = busy && t.hasPrintedBill;
    // Merged but nothing ordered yet: shown in red until the first order.
    final mergedPending = merged && !printed && t.activeOrderTotal <= 0;
    final since = t.occupiedSince;
    final stripe = waiter.id == null && waiter.name == null
        ? Colors.transparent
        : waiter.color;
    final selected = !mergeMode &&
        (t.id == selectedId ||
            (merged && t.mergedTableIds.contains(selectedId)));
    final mergePicked = mergeMode &&
        (mergeSelectedIds.contains(t.id) ||
            (merged && t.mergedTableIds.any(mergeSelectedIds.contains)));
    final covers = t.activeCoverCount;
    final seats = t.effectiveSeatingCapacity;
    final guests = t.effectiveActivePax;
    final freeSeats = t.remainingSeats;
    final over = busy && guests > seats;
    final dotLimit = xs ? 4 : 5;
    final shownDots = seats > dotLimit ? dotLimit : seats;
    return Material(
      key: ValueKey('tile-${t.id}'),
      color: mergePicked
          ? mergeBg(s.dark)
          : printed
          ? s.printedBg
          : mergedPending
          ? kMergePendingColor.withValues(alpha: 0.08)
          : merged
          ? mergeBg(s.dark).withValues(alpha: 0.45)
          : busy
          ? s.tint
          : s.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(xs ? 11 : 14),
        side: BorderSide(
          color: mergePicked
              ? kMergeColor
              : selected
              ? CounterStyle.brand
              : printed
              ? s.printedBorder
              : mergedPending
              ? kMergePendingColor
              : merged
              ? kMergeColor
              : busy
              ? s.busyBorder
              : s.border,
          width: (selected || mergePicked || merged) ? 2.5 : 1.5,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => onTap(t),
        child: SizedBox(
          height: height,
          child: Stack(
            children: [
              Positioned(
                left: 0,
                top: xs ? 10 : 14,
                bottom: xs ? 10 : 14,
                child: Container(
                  width: 4,
                  decoration: BoxDecoration(
                    color: stripe,
                    borderRadius: const BorderRadius.horizontal(
                      right: Radius.circular(4),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  xs ? 10 : 12,
                  xs ? 8 : 10,
                  xs ? 9 : 12,
                  xs ? 8 : 10,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            t.displayTableName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: s.head(xs ? 16 : (compact ? 18 : 21)),
                          ),
                        ),
                        const SizedBox(width: 4),
                        if (mergeMode)
                          Icon(
                            mergePicked
                                ? Icons.check_box_rounded
                                : Icons.check_box_outline_blank_rounded,
                            size: xs ? 16 : 18,
                            color: mergePicked ? kMergeColor : s.muted,
                          )
                        else
                        Text(
                          printed
                              ? (xs ? 'Bill' : '🖨 Bill printed')
                              : merged
                              ? (xs
                                    ? '🔗'
                                    : (mergedPending
                                          ? '🔗 Merged · not ordered'
                                          : '🔗 Merged'))
                              : busy
                              ? '● Busy'
                              : 'Free',
                          style: s.body(
                            xs ? 10 : 11,
                            weight: FontWeight.w700,
                            color: printed
                                ? s.warning
                                : mergedPending
                                ? kMergePendingColor
                                : merged
                                ? kMergeColor
                                : busy
                                ? CounterStyle.brand
                                : s.success,
                          ),
                        ),
                      ],
                    ),
                    if (!xs) ...[
                      const SizedBox(height: 3),
                      if (waiter.name == null)
                        Text(
                          'No waiter',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: s
                              .body(
                                compact ? 11.5 : 13,
                                weight: FontWeight.w600,
                                color: s.subtle,
                              )
                              .copyWith(fontStyle: FontStyle.italic),
                        )
                      else
                        Row(
                          children: [
                            WaiterDot(waiter.color),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                waiter.name!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: s.body(
                                  compact ? 11.5 : 13,
                                  weight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                    ],
                    SizedBox(height: xs ? 5 : 6),
                    Row(
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  for (var i = 0; i < shownDots; i++) ...[
                                    Container(
                                      width: xs ? 7 : 8,
                                      height: xs ? 7 : 8,
                                      margin: const EdgeInsets.only(right: 3),
                                      decoration: BoxDecoration(
                                        color: busy && i < guests
                                            ? (over
                                                  ? s.warning
                                                  : CounterStyle.brand)
                                            : (busy && freeSeats > 0
                                                  ? s.successBg
                                                  : s.soft),
                                        borderRadius: BorderRadius.circular(
                                          2.5,
                                        ),
                                        border: Border.all(
                                          color: busy && i < guests
                                              ? (over
                                                    ? s.warning
                                                    : CounterStyle.brand)
                                              : (busy && freeSeats > 0
                                                    ? s.success
                                                    : s.borderStrong),
                                        ),
                                      ),
                                    ),
                                  ],
                                  if (seats > dotLimit)
                                    Text(
                                      '+${seats - dotLimit}',
                                      style: s.body(
                                        10,
                                        weight: FontWeight.w700,
                                        color: s.muted,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerRight,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (freeSeats > 0 && !over) ...[
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 5,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: s.successBg,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      '$freeSeats free',
                                      style: s.body(
                                        xs ? 9.5 : 10,
                                        weight: FontWeight.w700,
                                        color: s.success,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                ],
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: over ? s.warningBg : s.soft,
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: over
                                          ? s.printedBorder
                                          : s.border,
                                    ),
                                  ),
                                  child: Text(
                                    '🪑 ${busy ? '$guests/$seats' : '$seats'}',
                                    style: s.body(
                                      xs ? 9.5 : 10.5,
                                      weight: FontWeight.w700,
                                      color: over ? s.warning : s.muted,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            !busy
                                ? 'Tap to order'
                                : [
                                    xs ? '$covers cvr' : '$covers cover${covers == 1 ? '' : 's'}',
                                    if (since != null) seatedFor(since),
                                  ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: s.body(xs ? 10.5 : 12, color: s.muted),
                          ),
                        ),
                        if (busy)
                          MoneyText(
                            rupees(t.activeOrderTotal),
                            style: s.mono(xs ? 11 : 12, color: s.muted),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _JumpField extends StatefulWidget {
  const _JumpField({
    required this.onSubmitted,
    this.controller,
    this.focusNode,
  });

  final ValueChanged<String> onSubmitted;
  final TextEditingController? controller;
  final FocusNode? focusNode;

  @override
  State<_JumpField> createState() => _JumpFieldState();
}

class _JumpFieldState extends State<_JumpField> {
  TextEditingController? _own;
  TextEditingController get _controller =>
      widget.controller ?? (_own ??= TextEditingController());

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = CounterStyle(context);
    OutlineInputBorder line(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: color, width: 1.5),
    );
    return TextField(
      controller: _controller,
      focusNode: widget.focusNode,
      textInputAction: TextInputAction.go,
      style: s.mono(14),
      decoration: InputDecoration(
        hintText: 'e.g. 5',
        hintStyle: s.mono(14, color: s.subtle),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 10,
        ),
        enabledBorder: line(s.borderStrong),
        focusedBorder: line(CounterStyle.brand),
      ),
      // Keeps the cursor here when nothing matched, ready to retype.
      onEditingComplete: () {},
      onSubmitted: (value) {
        if (value.trim().isEmpty) return;
        _controller.clear();
        widget.onSubmitted(value.trim());
      },
    );
  }
}
