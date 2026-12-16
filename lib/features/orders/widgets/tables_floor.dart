import 'package:cafe/features/orders/widgets/table_merge_widgets.dart';
import 'package:cafe/features/orders/widgets/tables_style.dart';
import 'package:cafe/models/models.dart';
import 'package:cafe/models/waiter.dart';
import 'package:flutter/material.dart';
import 'package:cafe/core/widgets/money_text.dart';

enum TableFilter { all, occupied, free, seatsFree, merged }

/// Computes responsive grid columns for a given [cardMinWidth].
int tableGridColumns(
  double availableWidth,
  double cardMinWidth, {
  double spacing = 12,
  int minColumns = 2,
  int maxColumns = 12,
}) {
  if (availableWidth <= 0) return minColumns;
  return ((availableWidth + spacing) / (cardMinWidth + spacing)).floor().clamp(
    minColumns,
    maxColumns,
  );
}

/// Manual card-width adjuster shared by [TablesFloor] and [CounterFloor] so
/// floors with 40+ tables can be scaled to fit on a single screen.
class TableCardSizeControl extends StatelessWidget {
  const TableCardSizeControl({
    super.key,
    required this.cardMinWidth,
    required this.onChanged,
    this.columns,
  });

  final double cardMinWidth;
  final ValueChanged<double> onChanged;
  final int? columns;

  static const double minWidth = 116;
  static const double maxWidth = 252;
  static const List<(String, double)> _presets = [
    ('XS', 120),
    ('Compact', 148),
    ('Std', 184),
    ('Lg', 228),
  ];

  @override
  Widget build(BuildContext context) {
    final s = TablesStyle(context);
    final current = cardMinWidth.clamp(minWidth, maxWidth);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: s.panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: s.line),
      ),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            'CARD SIZE',
            style: s.text(10.5, weight: FontWeight.w700, color: s.mute),
          ),
          _stepBtn(
            s,
            icon: Icons.remove_rounded,
            tooltip: 'Smaller cards (fit more tables)',
            enabled: current > minWidth,
            onTap: () => onChanged((current - 16).clamp(minWidth, maxWidth)),
          ),
          SizedBox(
            width: 96,
            height: 24,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 3,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                activeTrackColor: TablesStyle.brand,
                inactiveTrackColor: s.line,
                thumbColor: TablesStyle.brand,
              ),
              child: Slider(
                value: current,
                min: minWidth,
                max: maxWidth,
                divisions: 17,
                onChanged: (v) => onChanged(v.roundToDouble()),
              ),
            ),
          ),
          _stepBtn(
            s,
            icon: Icons.add_rounded,
            tooltip: 'Larger cards',
            enabled: current < maxWidth,
            onTap: () => onChanged((current + 16).clamp(minWidth, maxWidth)),
          ),
          Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: s.soft,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (label, target) in _presets)
                  InkWell(
                    canRequestFocus: false,
                    onTap: () => onChanged(target),
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: (current - target).abs() <= 10
                            ? s.panel
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        label,
                        style: s.text(
                          11,
                          weight: FontWeight.w700,
                          color: (current - target).abs() <= 10
                              ? s.ink
                              : s.mute,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (columns != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: s.brandSoft,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '${current.round()}px · $columns cols',
                style: s.mono(
                  10.5,
                  color: s.dark
                      ? const Color(0xFFFDBA74)
                      : const Color(0xFF9A3412),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _stepBtn(
    TablesStyle s, {
    required IconData icon,
    required String tooltip,
    required bool enabled,
    required VoidCallback onTap,
  }) => Tooltip(
    message: tooltip,
    child: InkWell(
      canRequestFocus: false,
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(7),
      child: Opacity(
        opacity: enabled ? 1 : 0.35,
        child: Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: s.soft,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: s.line),
          ),
          child: Icon(icon, size: 15, color: s.ink),
        ),
      ),
    ),
  );
}

/// The table the typed number means: an exact name, else the only table with
/// that number ("t2" and "2" both open table 2). Null when unsure.
CafeTable? matchTable(String query, List<CafeTable> tables) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return null;
  for (final t in tables) {
    if (t.tableNumber.trim().toLowerCase() == q) return t;
  }
  // Only a bare number, or one written as "t2" / "table 2".
  final typed = RegExp(r'^(?:table|t)?\s*(\d+)$').firstMatch(q)?.group(1);
  if (typed == null) return null;
  final matches = [
    for (final t in tables)
      if (t.tableNumber.replaceAll(RegExp(r'\D'), '') == typed) t,
  ];
  return matches.length == 1 ? matches.first : null;
}

/// Filters, summary row and the table cards grouped by area.
class TablesFloor extends StatefulWidget {
  const TablesFloor({
    super.key,
    required this.tables,
    required this.filter,
    required this.onFilter,
    required this.selectedId,
    required this.onTap,
    this.showWaiterControls = false,
    this.waiters = const [],
    this.waiterFilter,
    this.onWaiterFilter,
    this.showRunningTotal = false,
    this.cardMinWidth = 176,
    this.onCardMinWidthChanged,
    this.onJumpToTable,
    this.jumpController,
    this.jumpFocusNode,
    this.canMerge = false,
    this.mergeMode = false,
    this.mergeSelectedIds = const {},
    this.onToggleMergeMode,
  });

  /// Already sorted in display order.
  final List<CafeTable> tables;
  final TableFilter filter;
  final ValueChanged<TableFilter> onFilter;
  final String? selectedId;
  final ValueChanged<CafeTable> onTap;
  final bool showWaiterControls;
  final List<UserProfile> waiters;
  final String? waiterFilter;
  final ValueChanged<String?>? onWaiterFilter;
  final bool showRunningTotal;
  final double cardMinWidth;
  final ValueChanged<double>? onCardMinWidthChanged;
  final ValueChanged<String>? onJumpToTable;
  final TextEditingController? jumpController;
  final FocusNode? jumpFocusNode;
  final bool canMerge;
  final bool mergeMode;
  final Set<String> mergeSelectedIds;
  final VoidCallback? onToggleMergeMode;

  @override
  State<TablesFloor> createState() => _TablesFloorState();
}

class _TablesFloorState extends State<TablesFloor> {
  bool _mobileJumpOpen = false;

  bool _matches(CafeTable t) {
    final byStatus = switch (widget.filter) {
      TableFilter.all => true,
      TableFilter.occupied => t.isOccupied,
      TableFilter.free => t.isFree,
      TableFilter.seatsFree => t.hasFreeSeats,
      TableFilter.merged => t.isMerged,
    };
    if (!byStatus) return false;
    if (widget.showWaiterControls && widget.waiterFilter != null) {
      final key = resolveTableWaiter(t, widget.waiters).id ?? 'none';
      if (key != widget.waiterFilter) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final s = TablesStyle(context);
    final tables = widget.tables;
    final displayTables = collapseMergedFloorTables(tables);
    final fStats = computeFloorStats(tables);
    final mergedCount = displayTables.where((t) => t.isMerged).length;
    final occupiedCount = fStats.occupiedCount;
    final freeCount = fStats.freeCount;
    final seatsFreeFilterCount = fStats.seatsFreeFilterCount;
    final totalSeatsFree = fStats.totalSeatsFree;
    final busySeatsFree = fStats.busySeatsFree;
    final running = fStats.runningTotal;
    final covers = fStats.coverCount;
    final longest = fStats.longestSeated;

    final zones = <String, List<CafeTable>>{};
    for (final t in displayTables.where(_matches)) {
      final section = t.section?.trim() ?? '';
      zones.putIfAbsent(section.isEmpty ? 'Tables' : section, () => []).add(t);
    }

    final stats = <(String, String)>[
      if (widget.showRunningTotal) (rupees(running), 'Running total'),
      ('$covers', 'Open covers'),
      ('$freeCount', 'Tables free'),
      (
        '$totalSeatsFree',
        busySeatsFree > 0
            ? 'Seats free ($busySeatsFree on busy)'
            : 'Seats free',
      ),
      if (!widget.showRunningTotal)
        (longest == null ? '–' : seatedFor(longest), 'Longest seated'),
    ];

    return ColoredBox(
      color: s.bg,
      child: LayoutBuilder(
        builder: (context, box) {
          final isMobile = box.maxWidth < 600;
          final pad = isMobile ? 12.0 : 20.0;
          final inner = box.maxWidth - pad * 2;
          final statCols = inner < 640 ? 2 : stats.length;
          final statWidth = (inner - 12 * (statCols - 1)) / statCols;
          final gridSpacing = widget.cardMinWidth <= 134 ? 8.0 : 12.0;
          final gridCols = tableGridColumns(
            inner,
            widget.cardMinWidth,
            spacing: gridSpacing,
          );
          final isXs = widget.cardMinWidth <= 134;
          final isCompact = widget.cardMinWidth <= 165;
          final cardHeight = isXs
              ? 104.0
              : isCompact
              ? (widget.showWaiterControls ? 132.0 : 116.0)
              : (widget.showWaiterControls ? 164.0 : 144.0);

          if (isMobile) {
            return _buildMobileBody(
              context,
              s,
              stats: stats,
              totalCount: displayTables.length,
              occupiedCount: occupiedCount,
              freeCount: freeCount,
              seatsFreeFilterCount: seatsFreeFilterCount,
              mergedCount: mergedCount,
              zones: zones,
              gridCols: gridCols,
              gridSpacing: gridSpacing,
              cardHeight: cardHeight,
              isXs: isXs,
              isCompact: isCompact,
            );
          }

          return ListView(
            padding: EdgeInsets.fromLTRB(
              pad,
              pad,
              pad,
              widget.mergeMode ? 96 : pad,
            ),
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
                      _chip(
                        s,
                        TableFilter.all,
                        'All',
                        displayTables.length,
                        null,
                      ),
                      _chip(
                        s,
                        TableFilter.occupied,
                        'Occupied',
                        occupiedCount,
                        s.occupied,
                      ),
                      _chip(
                        s,
                        TableFilter.free,
                        'Available',
                        freeCount,
                        s.free,
                      ),
                      _chip(
                        s,
                        TableFilter.seatsFree,
                        'Seats free',
                        seatsFreeFilterCount,
                        s.free,
                      ),
                      _chip(
                        s,
                        TableFilter.merged,
                        'Merged',
                        mergedCount,
                        mergeInk(s.dark),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (widget.canMerge && widget.onToggleMergeMode != null)
                        MergeModeButton(
                          active: widget.mergeMode,
                          onTap: widget.onToggleMergeMode!,
                        ),
                      if (widget.onCardMinWidthChanged != null)
                        TableCardSizeControl(
                          cardMinWidth: widget.cardMinWidth,
                          onChanged: widget.onCardMinWidthChanged!,
                          columns: gridCols,
                        ),
                      if (widget.onJumpToTable != null)
                        _JumpToTableField(
                          s: s,
                          controller: widget.jumpController,
                          focusNode: widget.jumpFocusNode,
                          onSubmitted: widget.onJumpToTable!,
                        ),
                    ],
                  ),
                ],
              ),
              if (widget.mergeMode && widget.onToggleMergeMode != null) ...[
                const SizedBox(height: 12),
                MergeModeGuideBanner(onExit: widget.onToggleMergeMode!),
              ],
              if (widget.showWaiterControls) ...[
                const SizedBox(height: 10),
                _waiterFilterBar(s),
              ],
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final (value, label) in stats)
                    Container(
                      width: statWidth,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: s.panel,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: s.line),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          MoneyText(
                            value,
                            maxLines: 1,
                            style: s.text(22, weight: FontWeight.w800),
                          ),
                          Text(label, style: s.text(13, color: s.mute)),
                        ],
                      ),
                    ),
                ],
              ),
              if (zones.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(40),
                  child: Text(
                    'No tables match this filter',
                    textAlign: TextAlign.center,
                    style: s.text(14, color: s.mute),
                  ),
                ),
              for (final zone in zones.entries) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 18, bottom: 10),
                  child: Row(
                    children: [
                      Text(
                        zone.key,
                        style: s.text(
                          14,
                          weight: FontWeight.w700,
                          color: s.mute,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: s.soft,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '${zone.value.length} tables · '
                          '${zone.value.fold<int>(0, (sum, t) => sum + t.remainingSeats)} seats free',
                          style: s.text(
                            11.5,
                            weight: FontWeight.w600,
                            color: s.mute,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: Divider(color: s.line, height: 1)),
                    ],
                  ),
                ),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: gridCols,
                    mainAxisExtent: cardHeight,
                    crossAxisSpacing: gridSpacing,
                    mainAxisSpacing: gridSpacing,
                  ),
                  itemCount: zone.value.length,
                  itemBuilder: (context, i) {
                    final table = zone.value[i];
                    final resolved = resolveTableWaiter(table, widget.waiters);
                    final isSel =
                        !widget.mergeMode &&
                        (table.id == widget.selectedId ||
                            (table.isMerged &&
                                table.mergedTableIds.contains(
                                  widget.selectedId,
                                )));
                    final mergePicked =
                        widget.mergeMode &&
                        (widget.mergeSelectedIds.contains(table.id) ||
                            (table.isMerged &&
                                table.mergedTableIds.any(
                                  widget.mergeSelectedIds.contains,
                                )));
                    return _TableCard(
                      key: ValueKey(table.id),
                      table: table,
                      selected: isSel,
                      mergeMode: widget.mergeMode,
                      mergePicked: mergePicked,
                      showWaiter: widget.showWaiterControls,
                      waiterName: resolved.name,
                      waiterColor: resolved.color,
                      compact: isCompact,
                      xs: isXs,
                      onTap: () => widget.onTap(table),
                    );
                  },
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _buildMobileBody(
    BuildContext context,
    TablesStyle s, {
    required List<(String, String)> stats,
    required int totalCount,
    required int occupiedCount,
    required int freeCount,
    required int seatsFreeFilterCount,
    required int mergedCount,
    required Map<String, List<CafeTable>> zones,
    required int gridCols,
    required double gridSpacing,
    required double cardHeight,
    required bool isXs,
    required bool isCompact,
  }) {
    final activeWaiterLabel = widget.waiterFilter == null
        ? 'Waiter'
        : widget.waiterFilter == 'none'
        ? 'No waiter'
        : (widget.waiters
                  .where((w) => w.id == widget.waiterFilter)
                  .firstOrNull
                  ?.fullName ??
              'Waiter');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          decoration: BoxDecoration(
            color: s.panel,
            border: Border(bottom: BorderSide(color: s.line)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1-line scrollable KPI strip (replaces tall 2x2 KPI block)
              SizedBox(
                height: 30,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: stats.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: (_, i) {
                    final (val, lbl) = stats[i];
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: s.soft,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: s.line),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          MoneyText(
                            val,
                            style: s.mono(12.5, weight: FontWeight.w800),
                          ),
                          const SizedBox(width: 5),
                          Text(lbl, style: s.text(11, color: s.mute)),
                        ],
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 7),
              // 1-line scrollable status pills + pinned waiter/density/jump triggers
              SizedBox(
                height: 34,
                child: Row(
                  children: [
                    Expanded(
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          _mobilePill(
                            s,
                            label: 'All',
                            count: totalCount,
                            selected: widget.filter == TableFilter.all,
                            onTap: () => widget.onFilter(TableFilter.all),
                          ),
                          const SizedBox(width: 6),
                          _mobilePill(
                            s,
                            label: 'Occupied',
                            count: occupiedCount,
                            dot: s.occupied,
                            selected: widget.filter == TableFilter.occupied,
                            onTap: () => widget.onFilter(TableFilter.occupied),
                          ),
                          const SizedBox(width: 6),
                          _mobilePill(
                            s,
                            label: 'Free',
                            count: freeCount,
                            dot: s.free,
                            selected: widget.filter == TableFilter.free,
                            onTap: () => widget.onFilter(TableFilter.free),
                          ),
                          const SizedBox(width: 6),
                          _mobilePill(
                            s,
                            label: 'Seats',
                            count: seatsFreeFilterCount,
                            dot: s.free,
                            selected: widget.filter == TableFilter.seatsFree,
                            onTap: () => widget.onFilter(TableFilter.seatsFree),
                          ),
                          const SizedBox(width: 6),
                          _mobilePill(
                            s,
                            label: 'Merged',
                            count: mergedCount,
                            dot: mergeInk(s.dark),
                            selected: widget.filter == TableFilter.merged,
                            onTap: () => widget.onFilter(TableFilter.merged),
                          ),
                        ],
                      ),
                    ),
                    if (widget.canMerge &&
                        widget.onToggleMergeMode != null) ...[
                      const SizedBox(width: 5),
                      MergeModeButton(
                        active: widget.mergeMode,
                        compact: true,
                        onTap: widget.onToggleMergeMode!,
                      ),
                    ],
                    if (widget.showWaiterControls) ...[
                      const SizedBox(width: 6),
                      _mobileActionPill(
                        s,
                        icon: Icons.person_outline_rounded,
                        label: '$activeWaiterLabel ▾',
                        active: widget.waiterFilter != null,
                        onTap: () => _openMobileWaiterSheet(context, s),
                      ),
                    ],
                    if (widget.onCardMinWidthChanged != null) ...[
                      const SizedBox(width: 5),
                      _mobileActionPill(
                        s,
                        icon: Icons.grid_view_rounded,
                        label: '$gridCols',
                        active: false,
                        onTap: () =>
                            _openMobileDensitySheet(context, s, gridCols),
                      ),
                    ],
                    if (widget.onJumpToTable != null) ...[
                      const SizedBox(width: 5),
                      _mobileIconPill(
                        s,
                        icon: Icons.search_rounded,
                        active: _mobileJumpOpen,
                        tooltip: 'Jump to table',
                        onTap: () =>
                            setState(() => _mobileJumpOpen = !_mobileJumpOpen),
                      ),
                    ],
                  ],
                ),
              ),
              if (_mobileJumpOpen && widget.onJumpToTable != null) ...[
                const SizedBox(height: 7),
                _JumpToTableField(
                  s: s,
                  controller: widget.jumpController,
                  focusNode: widget.jumpFocusNode,
                  onSubmitted: widget.onJumpToTable!,
                  fullWidth: true,
                ),
              ],
              if (widget.mergeMode && widget.onToggleMergeMode != null) ...[
                const SizedBox(height: 7),
                MergeModeGuideBanner(onExit: widget.onToggleMergeMode!),
              ],
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: EdgeInsets.fromLTRB(12, 8, 12, widget.mergeMode ? 96 : 20),
            children: [
              if (zones.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(40),
                  child: Text(
                    'No tables match this filter',
                    textAlign: TextAlign.center,
                    style: s.text(14, color: s.mute),
                  ),
                ),
              for (final zone in zones.entries) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 10, bottom: 8),
                  child: Row(
                    children: [
                      Text(
                        zone.key,
                        style: s.text(
                          13,
                          weight: FontWeight.w700,
                          color: s.mute,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: s.soft,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '${zone.value.length} · '
                          '${zone.value.fold<int>(0, (sum, t) => sum + t.remainingSeats)} free',
                          style: s.text(
                            11,
                            weight: FontWeight.w600,
                            color: s.mute,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: Divider(color: s.line, height: 1)),
                    ],
                  ),
                ),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: gridCols,
                    mainAxisExtent: cardHeight,
                    crossAxisSpacing: gridSpacing,
                    mainAxisSpacing: gridSpacing,
                  ),
                  itemCount: zone.value.length,
                  itemBuilder: (context, i) {
                    final table = zone.value[i];
                    final resolved = resolveTableWaiter(table, widget.waiters);
                    final isSel =
                        !widget.mergeMode &&
                        (table.id == widget.selectedId ||
                            (table.isMerged &&
                                table.mergedTableIds.contains(
                                  widget.selectedId,
                                )));
                    final mergePicked =
                        widget.mergeMode &&
                        (widget.mergeSelectedIds.contains(table.id) ||
                            (table.isMerged &&
                                table.mergedTableIds.any(
                                  widget.mergeSelectedIds.contains,
                                )));
                    return _TableCard(
                      key: ValueKey(table.id),
                      table: table,
                      selected: isSel,
                      mergeMode: widget.mergeMode,
                      mergePicked: mergePicked,
                      showWaiter: widget.showWaiterControls,
                      waiterName: resolved.name,
                      waiterColor: resolved.color,
                      compact: isCompact,
                      xs: isXs,
                      onTap: () => widget.onTap(table),
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _mobilePill(
    TablesStyle s, {
    required String label,
    required int count,
    required bool selected,
    required VoidCallback onTap,
    Color? dot,
  }) {
    final fg = selected ? s.bg : s.ink;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? s.ink : s.soft,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: selected ? s.ink : s.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (dot != null) ...[
              Icon(Icons.circle, size: 7, color: dot),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              style: s.text(12, weight: FontWeight.w700, color: fg),
            ),
            const SizedBox(width: 5),
            Text(
              '$count',
              style: s.mono(
                11,
                weight: FontWeight.w700,
                color: selected ? fg : s.mute,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _mobileActionPill(
    TablesStyle s, {
    required IconData icon,
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? s.brandSoft : s.soft,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: active ? TablesStyle.brand : s.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: active ? TablesStyle.brand : s.ink),
            const SizedBox(width: 4),
            Text(
              label,
              style: s.text(
                12,
                weight: FontWeight.w700,
                color: active ? TablesStyle.brand : s.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _mobileIconPill(
    TablesStyle s, {
    required IconData icon,
    required bool active,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          width: 34,
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? s.brandSoft : s.soft,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: active ? TablesStyle.brand : s.line),
          ),
          child: Icon(
            icon,
            size: 16,
            color: active ? TablesStyle.brand : s.ink,
          ),
        ),
      ),
    );
  }

  void _openMobileWaiterSheet(BuildContext context, TablesStyle s) {
    var picked = widget.waiterFilter;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: s.panel,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          final counts = <String, int>{};
          for (final t in widget.tables) {
            final key = resolveTableWaiter(t, widget.waiters).id ?? 'none';
            counts[key] = (counts[key] ?? 0) + 1;
          }
          Widget chip({
            required String label,
            required String? value,
            int? count,
            Color? dotColor,
            bool dashed = false,
          }) {
            final on = picked == value;
            final fg = on ? s.bg : s.ink;
            return ChoiceChip(
              selected: on,
              showCheckmark: false,
              onSelected: (_) {
                final next = on && value != null ? null : value;
                setSheetState(() => picked = next);
                widget.onWaiterFilter?.call(next);
                Navigator.of(sheetCtx).pop();
              },
              selectedColor: s.ink,
              backgroundColor: s.panel,
              shape: StadiumBorder(
                side: BorderSide(color: on ? s.ink : s.line),
              ),
              label: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (dotColor != null || dashed) ...[
                    Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        color: dashed ? Colors.transparent : dotColor,
                        shape: BoxShape.circle,
                        border: dashed
                            ? Border.all(color: on ? fg : s.mute, width: 1.5)
                            : null,
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Text(
                    label,
                    style: s.text(13, weight: FontWeight.w600, color: fg),
                  ),
                  if (count != null) ...[
                    const SizedBox(width: 6),
                    Text('$count', style: s.text(12, color: on ? fg : s.mute)),
                  ],
                ],
              ),
            );
          }

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Filter by Waiter', style: s.head(17)),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      chip(label: 'All waiters', value: null),
                      for (final w in widget.waiters)
                        chip(
                          label: w.fullName,
                          value: w.id,
                          count: counts[w.id] ?? 0,
                          dotColor: effectiveWaiterColor(w, widget.waiters),
                        ),
                      chip(
                        label: 'No waiter',
                        value: 'none',
                        count: counts['none'] ?? 0,
                        dashed: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _openMobileDensitySheet(
    BuildContext context,
    TablesStyle s,
    int currentCols,
  ) {
    var localWidth = widget.cardMinWidth;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: s.panel,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          final avail = MediaQuery.sizeOf(context).width - 24;
          final liveSpacing = localWidth <= 134 ? 8.0 : 12.0;
          final liveCols = tableGridColumns(
            avail,
            localWidth,
            spacing: liveSpacing,
          );
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Table Card Density', style: s.head(17)),
                  const SizedBox(height: 12),
                  TableCardSizeControl(
                    cardMinWidth: localWidth,
                    onChanged: (v) {
                      setSheetState(() => localWidth = v);
                      widget.onCardMinWidthChanged?.call(v);
                    },
                    columns: liveCols,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _waiterFilterBar(TablesStyle s) {
    final counts = <String, int>{};
    for (final t in widget.tables) {
      final key = resolveTableWaiter(t, widget.waiters).id ?? 'none';
      counts[key] = (counts[key] ?? 0) + 1;
    }

    Widget wChip({
      required String label,
      required String? value,
      int? count,
      Color? dotColor,
      bool dashed = false,
    }) {
      final on = widget.waiterFilter == value;
      final fg = on ? s.bg : s.ink;
      return ChoiceChip(
        selected: on,
        showCheckmark: false,
        onSelected: (_) =>
            widget.onWaiterFilter?.call(on && value != null ? null : value),
        selectedColor: s.ink,
        backgroundColor: s.panel,
        shape: StadiumBorder(side: BorderSide(color: on ? s.ink : s.line)),
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (dotColor != null || dashed) ...[
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: dashed ? Colors.transparent : dotColor,
                  shape: BoxShape.circle,
                  border: dashed
                      ? Border.all(color: on ? fg : s.mute, width: 1.5)
                      : null,
                ),
              ),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: s.text(13, weight: FontWeight.w600, color: fg),
            ),
            if (count != null) ...[
              const SizedBox(width: 6),
              Text('$count', style: s.text(12, color: on ? fg : s.mute)),
            ],
          ],
        ),
      );
    }

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        wChip(label: 'All waiters', value: null),
        for (final w in widget.waiters)
          wChip(
            label: w.fullName,
            value: w.id,
            count: counts[w.id] ?? 0,
            dotColor: effectiveWaiterColor(w, widget.waiters),
          ),
        wChip(
          label: 'No waiter',
          value: 'none',
          count: counts['none'] ?? 0,
          dashed: true,
        ),
      ],
    );
  }

  Widget _chip(
    TablesStyle s,
    TableFilter value,
    String label,
    int count,
    Color? dot,
  ) {
    final on = widget.filter == value;
    final fg = on ? s.bg : s.ink;
    return ChoiceChip(
      selected: on,
      showCheckmark: false,
      onSelected: (_) => widget.onFilter(value),
      selectedColor: s.ink,
      backgroundColor: s.panel,
      shape: StadiumBorder(side: BorderSide(color: on ? s.ink : s.line)),
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot != null) ...[
            Icon(Icons.circle, size: 8, color: dot),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: s.text(13, weight: FontWeight.w600, color: fg),
          ),
          const SizedBox(width: 6),
          Text('$count', style: s.text(12, color: on ? fg : s.mute)),
        ],
      ),
    );
  }
}

String tableSizeLabel(CafeTable t) => t.seatingCapacity <= 4
    ? 'Small'
    : t.seatingCapacity <= 6
    ? 'Medium'
    : 'Large';

String seatedFor(DateTime since) {
  final minutes = DateTime.now().difference(since).inMinutes;
  if (minutes < 0) return '0m';
  return minutes < 60 ? '${minutes}m' : '${minutes ~/ 60}h ${minutes % 60}m';
}

class _TableCard extends StatelessWidget {
  const _TableCard({
    super.key,
    required this.table,
    required this.selected,
    required this.onTap,
    this.mergeMode = false,
    this.mergePicked = false,
    this.showWaiter = false,
    this.waiterName,
    this.waiterColor = kNoWaiterColor,
    this.compact = false,
    this.xs = false,
  });

  final CafeTable table;
  final bool selected;
  final bool mergeMode;
  final bool mergePicked;
  final VoidCallback onTap;
  final bool showWaiter;
  final String? waiterName;
  final Color waiterColor;
  final bool compact;
  final bool xs;

  @override
  Widget build(BuildContext context) {
    final s = TablesStyle(context);
    final busy = table.isOccupied;
    final merged = table.isMerged;
    final printed = busy && table.hasPrintedBill;
    // Merged but nothing ordered yet: shown in red until the first order.
    final mergedPending = merged && !printed && table.activeOrderTotal <= 0;
    final status = printed
        ? const Color(0xFFD97706)
        : (mergedPending
              ? kMergePendingColor
              : (merged ? kMergeColor : (busy ? s.occupied : s.free)));
    final since = table.occupiedSince;
    final late =
        since != null && DateTime.now().difference(since).inMinutes >= 90;
    final guests = busy ? table.effectiveActivePax : 0;
    final seats = table.effectiveSeatingCapacity;
    final freeSeats = table.remainingSeats;
    final over = table.overCapacityGuests;
    final hasWaiter = waiterName != null && waiterName!.trim().isNotEmpty;

    final cardFill = mergePicked
        ? mergeBg(s.dark)
        : printed
        ? (s.dark ? const Color(0xFF3A2D10) : const Color(0xFFFEF3C7))
        : mergedPending
        ? kMergePendingColor.withValues(alpha: 0.08)
        : merged
        ? mergeBg(s.dark).withValues(alpha: 0.45)
        : (busy ? s.panel : Colors.transparent);
    final cardBorder = mergePicked
        ? kMergeColor
        : selected
        ? TablesStyle.brand
        : (printed
              ? const Color(0xFFD97706)
              : (mergedPending
                    ? kMergePendingColor
                    : (merged ? kMergeColor : s.line)));

    final padV = xs ? 8.0 : (compact ? 10.0 : 12.0);
    final padR = xs ? 8.0 : (compact ? 10.0 : 14.0);
    final padL = showWaiter ? (xs ? 7.0 : 10.0) : padR;
    final dotLimit = xs ? 6 : 10;
    final dotSize = xs ? 7.5 : (compact ? 8.5 : 10.0);

    final freeBg = over > 0
        ? (s.dark ? const Color(0xFF3A2C0A) : const Color(0xFFFEF3C7))
        : (freeSeats > 0
              ? (s.dark ? const Color(0xFF12351F) : const Color(0xFFDCFCE7))
              : s.soft);
    final freeFg = over > 0
        ? const Color(0xFFD97706)
        : (freeSeats > 0 ? s.free : s.mute);
    final freeLabel = over > 0
        ? '$guests/$seats (+$over)'
        : !busy
        ? '$seats free'
        : freeSeats > 0
        ? (xs ? '$freeSeats free' : '$freeSeats free · $guests/$seats')
        : (xs ? 'Full' : 'Full · $seats/$seats');

    return Material(
      color: cardFill,
      elevation: busy ? 1 : 0,
      shadowColor: Colors.black26,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(xs ? 12 : (compact ? 14 : 18)),
        side: BorderSide(
          color: cardBorder,
          width: (selected || printed || merged || mergePicked) ? 2 : 1,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(xs ? 12 : (compact ? 14 : 18)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showWaiter)
              Container(
                width: 4,
                margin: EdgeInsets.symmetric(vertical: xs ? 9 : 12),
                decoration: BoxDecoration(
                  color: hasWaiter ? waiterColor : Colors.transparent,
                  borderRadius: const BorderRadius.horizontal(
                    right: Radius.circular(4),
                  ),
                ),
              ),
            Expanded(
              child: Padding(
                padding: EdgeInsets.fromLTRB(padL, padV, padR, padV),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          flex: 2,
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  table.displayTableName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: s.text(
                                    xs ? 16 : (compact ? 18 : 20),
                                    weight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              if (busy && table.isBuffet) ...[
                                const SizedBox(width: 5),
                                BuffetTag(size: xs ? 15 : 18),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 4),
                        if (mergeMode)
                          Icon(
                            mergePicked
                                ? Icons.check_box_rounded
                                : Icons.check_box_outline_blank_rounded,
                            size: xs ? 18 : 20,
                            color: mergePicked ? kMergeColor : s.mute,
                          )
                        else
                          Flexible(
                            flex: 3,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerRight,
                              child: Container(
                                padding: EdgeInsets.symmetric(
                                  horizontal: compact ? 6 : 8,
                                  vertical: compact ? 2 : 4,
                                ),
                                decoration: BoxDecoration(
                                  color: status.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: Text(
                                  printed
                                      ? (compact ? 'Bill' : '🖨 Bill printed')
                                      : merged
                                      ? (mergedPending
                                            ? (compact
                                                  ? '🔗 No order'
                                                  : '🔗 Merged · not ordered')
                                            : (compact
                                                  ? '🔗 Merged'
                                                  : '🔗 Merged (${table.mergedTableIds.length})'))
                                      : (busy
                                            ? (compact ? 'Busy' : '● Occupied')
                                            : (compact
                                                  ? 'Free'
                                                  : '● Available')),
                                  style: s.text(
                                    xs ? 9.5 : 10.5,
                                    weight: FontWeight.w700,
                                    color: printed && !s.dark
                                        ? const Color(0xFF92400E)
                                        : status,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (showWaiter && !xs) ...[
                      SizedBox(height: compact ? 3 : 5),
                      Row(
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: hasWaiter
                                  ? waiterColor
                                  : Colors.transparent,
                              shape: BoxShape.circle,
                              border: hasWaiter
                                  ? null
                                  : Border.all(color: s.mute, width: 1.2),
                            ),
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              hasWaiter ? waiterName! : 'No waiter',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: s.text(
                                compact ? 11.5 : 12.5,
                                weight: hasWaiter
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: hasWaiter ? s.ink : s.mute,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    SizedBox(height: xs ? 4 : (compact ? 5 : 7)),
                    Row(
                      children: [
                        if (!xs)
                          Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  for (
                                    var i = 0;
                                    i < seats && i < dotLimit;
                                    i++
                                  )
                                    Container(
                                      width: dotSize,
                                      height: dotSize,
                                      margin: const EdgeInsets.only(right: 3),
                                      decoration: BoxDecoration(
                                        color: i < guests
                                            ? (over > 0
                                                  ? const Color(0xFFD97706)
                                                  : TablesStyle.brand)
                                            : (busy && freeSeats > 0
                                                  ? s.free.withValues(
                                                      alpha: 0.16,
                                                    )
                                                  : s.soft),
                                        borderRadius: BorderRadius.circular(
                                          2.5,
                                        ),
                                        border: Border.all(
                                          color: i < guests
                                              ? (over > 0
                                                    ? const Color(0xFFD97706)
                                                    : TablesStyle.brand)
                                              : (busy && freeSeats > 0
                                                    ? s.free
                                                    : s.line),
                                        ),
                                      ),
                                    ),
                                  if (seats > dotLimit)
                                    Text(
                                      '+${seats - dotLimit}',
                                      style: s.text(
                                        10,
                                        weight: FontWeight.w700,
                                        color: s.mute,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        if (!xs) const SizedBox(width: 6),
                        Flexible(
                          fit: xs ? FlexFit.loose : FlexFit.tight,
                          child: Align(
                            alignment: xs
                                ? Alignment.centerLeft
                                : Alignment.centerRight,
                            child: Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: xs ? 6 : 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: freeBg,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                freeLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: s.text(
                                  xs ? 10 : 11,
                                  weight: FontWeight.w700,
                                  color: freeFg,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (!xs && !compact) ...[
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              merged
                                  ? '🪑 $seats seats · ${table.mergedTableNames.join(' + ')}'
                                  : '🪑 $seats seats · ${tableSizeLabel(table)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: s.text(11.5, color: s.mute),
                            ),
                          ),
                          if (busy && since != null) ...[
                            const SizedBox(width: 8),
                            Text(
                              seatedFor(since),
                              style: s.text(
                                11.5,
                                weight: late
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: late ? s.occupied : s.mute,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                    const Spacer(),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            busy
                                ? [
                                    if (xs || compact)
                                      '${table.activeCoverCount} cvr'
                                    else
                                      '${table.activeCoverCount} cover${table.activeCoverCount == 1 ? '' : 's'}',
                                    if ((xs || compact) && since != null)
                                      seatedFor(since),
                                  ].join(' · ')
                                : (xs ? '$seats seats' : 'Tap to seat'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: s.text(
                              xs ? 10.5 : 12,
                              weight: late && (xs || compact)
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: late && (xs || compact)
                                  ? s.occupied
                                  : s.mute,
                            ),
                          ),
                        ),
                        if (busy)
                          MoneyText(
                            rupees(table.activeOrderTotal),
                            style: s.text(
                              xs ? 13 : (compact ? 15 : 18),
                              weight: FontWeight.w800,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _JumpToTableField extends StatefulWidget {
  const _JumpToTableField({
    required this.s,
    required this.onSubmitted,
    this.controller,
    this.focusNode,
    this.fullWidth = false,
  });

  final TablesStyle s;
  final ValueChanged<String> onSubmitted;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final bool fullWidth;

  @override
  State<_JumpToTableField> createState() => _JumpToTableFieldState();
}

class _JumpToTableFieldState extends State<_JumpToTableField> {
  TextEditingController? _ownCtrl;
  TextEditingController get _ctrl =>
      widget.controller ?? (_ownCtrl ??= TextEditingController());

  @override
  void dispose() {
    _ownCtrl?.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _ctrl.text.trim();
    if (text.isEmpty) return;
    widget.onSubmitted(text);
    _ctrl.clear();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    return SizedBox(
      width: widget.fullWidth ? double.infinity : 172,
      child: TextField(
        controller: _ctrl,
        focusNode: widget.focusNode,
        textInputAction: TextInputAction.go,
        // Keeps the cursor here when nothing matched, ready to retype.
        onEditingComplete: () {},
        style: s.text(13, weight: FontWeight.w700),
        decoration: InputDecoration(
          hintText: 'Table no. [/]',
          hintStyle: s.text(12, color: s.mute),
          isDense: true,
          filled: true,
          fillColor: s.panel,
          prefixIcon: Icon(Icons.tag_rounded, size: 16, color: s.mute),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 32,
            minHeight: 32,
          ),
          suffixIcon: IconButton(
            onPressed: _submit,
            icon: const Icon(Icons.arrow_forward_rounded, size: 16),
            tooltip: 'Open table (Enter)',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 8,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: s.line),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: s.line),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: TablesStyle.brand, width: 1.5),
          ),
        ),
        onSubmitted: (_) => _submit(),
      ),
    );
  }
}
