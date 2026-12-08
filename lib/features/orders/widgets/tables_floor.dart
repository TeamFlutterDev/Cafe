import 'package:cafe/features/orders/widgets/tables_style.dart';
import 'package:cafe/models/models.dart';
import 'package:cafe/models/waiter.dart';
import 'package:flutter/material.dart';

enum TableFilter { all, occupied, free }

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
class TablesFloor extends StatelessWidget {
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
    this.isMainSystem = false,
    this.onJumpToTable,
    this.jumpController,
    this.jumpFocusNode,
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
  final bool isMainSystem;
  final ValueChanged<String>? onJumpToTable;
  final TextEditingController? jumpController;
  final FocusNode? jumpFocusNode;

  bool _matches(CafeTable t) => switch (filter) {
    TableFilter.all => true,
    TableFilter.occupied => t.isOccupied,
    TableFilter.free => t.isFree,
  };

  @override
  Widget build(BuildContext context) {
    final s = TablesStyle(context);
    final occupied = tables.where((t) => t.isOccupied).toList();
    final freeCount = tables.length - occupied.length;
    final running = occupied.fold<double>(0, (a, t) => a + t.activeOrderTotal);
    final covers = occupied.fold<int>(0, (a, t) => a + t.activeCoverCount);
    final longest = occupied
        .map((t) => t.occupiedSince)
        .whereType<DateTime>()
        .fold<DateTime?>(null, (a, b) => a == null || b.isBefore(a) ? b : a);

    final zones = <String, List<CafeTable>>{};
    for (final t in tables.where(_matches)) {
      final section = t.section?.trim() ?? '';
      zones.putIfAbsent(section.isEmpty ? 'Tables' : section, () => []).add(t);
    }

    final stats = [
      (rupees(running), 'Running total'),
      ('$covers', 'Open covers'),
      ('$freeCount', 'Tables free'),
      (longest == null ? '–' : seatedFor(longest), 'Longest seated'),
    ];

    return ColoredBox(
      color: s.bg,
      child: LayoutBuilder(
        builder: (context, box) {
          final pad = box.maxWidth < 600 ? 12.0 : 24.0;
          final inner = box.maxWidth - pad * 2;
          final statCols = inner < 640 ? 2 : 4;
          final statWidth = (inner - 12 * (statCols - 1)) / statCols;
          return ListView(
            padding: EdgeInsets.all(pad),
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _chip(s, TableFilter.all, 'All', tables.length, null),
                        _chip(
                          s,
                          TableFilter.occupied,
                          'Occupied',
                          occupied.length,
                          s.occupied,
                        ),
                        _chip(
                          s,
                          TableFilter.free,
                          'Available',
                          freeCount,
                          s.free,
                        ),
                      ],
                    ),
                  ),
                  if (isMainSystem && onJumpToTable != null) ...[
                    const SizedBox(width: 10),
                    _JumpToTableField(
                      s: s,
                      controller: jumpController,
                      focusNode: jumpFocusNode,
                      onSubmitted: onJumpToTable!,
                    ),
                  ],
                ],
              ),
              if (showWaiterControls) ...[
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
                          Text(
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
                  padding: const EdgeInsets.only(top: 22, bottom: 10),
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
                      const SizedBox(width: 10),
                      Expanded(child: Divider(color: s.line, height: 1)),
                    ],
                  ),
                ),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 250,
                    mainAxisExtent: showWaiterControls ? 178 : 156,
                    crossAxisSpacing: 14,
                    mainAxisSpacing: 14,
                  ),
                  itemCount: zone.value.length,
                  itemBuilder: (context, i) {
                    final table = zone.value[i];
                    final resolved = resolveTableWaiter(table, waiters);
                    final dimmed =
                        showWaiterControls &&
                        waiterFilter != null &&
                        (resolved.id ?? 'none') != waiterFilter;
                    return _TableCard(
                      key: ValueKey(table.id),
                      table: table,
                      selected: table.id == selectedId,
                      showWaiter: showWaiterControls,
                      waiterName: resolved.name,
                      waiterColor: resolved.color,
                      dimmed: dimmed,
                      onTap: () => onTap(table),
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

  Widget _waiterFilterBar(TablesStyle s) {
    final counts = <String, int>{};
    for (final t in tables) {
      final key = resolveTableWaiter(t, waiters).id ?? 'none';
      counts[key] = (counts[key] ?? 0) + 1;
    }

    Widget wChip({
      required String label,
      required String? value,
      int? count,
      Color? dotColor,
      bool dashed = false,
    }) {
      final on = waiterFilter == value;
      final fg = on ? s.bg : s.ink;
      return ChoiceChip(
        selected: on,
        showCheckmark: false,
        onSelected: (_) => onWaiterFilter?.call(on && value != null ? null : value),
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
        for (final w in waiters)
          wChip(
            label: w.fullName,
            value: w.id,
            count: counts[w.id] ?? 0,
            dotColor: effectiveWaiterColor(w, waiters),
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
    final on = filter == value;
    final fg = on ? s.bg : s.ink;
    return ChoiceChip(
      selected: on,
      showCheckmark: false,
      onSelected: (_) => onFilter(value),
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
    this.showWaiter = false,
    this.waiterName,
    this.waiterColor = kNoWaiterColor,
    this.dimmed = false,
  });

  final CafeTable table;
  final bool selected;
  final VoidCallback onTap;
  final bool showWaiter;
  final String? waiterName;
  final Color waiterColor;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final s = TablesStyle(context);
    final busy = table.isOccupied;
    final printed = busy && table.hasPrintedBill;
    final status = printed
        ? const Color(0xFFD97706)
        : (busy ? s.occupied : s.free);
    final since = table.occupiedSince;
    final late =
        since != null && DateTime.now().difference(since).inMinutes >= 90;
    final used = busy ? table.activeCoverCount : 0;
    final hasWaiter = waiterName != null && waiterName!.trim().isNotEmpty;

    final cardFill = printed
        ? (s.dark ? const Color(0xFF3A2D10) : const Color(0xFFFEF3C7))
        : (busy ? s.panel : Colors.transparent);
    final cardBorder = selected
        ? TablesStyle.brand
        : (printed ? const Color(0xFFD97706) : s.line);

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 150),
      opacity: dimmed ? 0.28 : 1.0,
      child: Material(
        color: cardFill,
        elevation: busy ? 1 : 0,
        shadowColor: Colors.black26,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: cardBorder,
            width: (selected || printed) ? 2 : 1,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showWaiter)
                Container(
                  width: 4,
                  margin: const EdgeInsets.symmetric(vertical: 14),
                  decoration: BoxDecoration(
                    color: hasWaiter ? waiterColor : Colors.transparent,
                    borderRadius: const BorderRadius.horizontal(
                      right: Radius.circular(4),
                    ),
                  ),
                ),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    showWaiter ? 10 : 14,
                    14,
                    14,
                    14,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              table.tableName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: s.text(24, weight: FontWeight.w800),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: status.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              printed
                                  ? '🖨 Bill printed'
                                  : (busy ? '● Occupied' : '● Available'),
                              style: s.text(
                                11,
                                weight: FontWeight.w700,
                                color: printed && !s.dark
                                    ? const Color(0xFF92400E)
                                    : status,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (showWaiter) ...[
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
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
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                hasWaiter ? waiterName! : 'No waiter',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: s.text(
                                  12.5,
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
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: [
                          for (
                            var i = 0;
                            i < table.seatingCapacity && i < 12;
                            i++
                          )
                            Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                color: i < used ? TablesStyle.brand : s.soft,
                                borderRadius: BorderRadius.circular(3),
                                border: Border.all(
                                  color: i < used ? TablesStyle.brand : s.line,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              '🪑 ${table.seatingCapacity} seats · ${tableSizeLabel(table)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: s.text(12, color: s.mute),
                            ),
                          ),
                          if (busy && since != null) ...[
                            const SizedBox(width: 8),
                            Text(
                              seatedFor(since),
                              style: s.text(
                                12,
                                weight: late
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: late ? s.occupied : s.mute,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const Spacer(),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              busy
                                  ? '$used cover${used == 1 ? '' : 's'}'
                                  : 'Tap to seat',
                              style: s.text(12, color: s.mute),
                            ),
                          ),
                          if (busy)
                            Text(
                              rupees(table.activeOrderTotal),
                              style: s.text(18, weight: FontWeight.w800),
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
  });

  final TablesStyle s;
  final ValueChanged<String> onSubmitted;
  final TextEditingController? controller;
  final FocusNode? focusNode;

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
      width: 172,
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
            borderSide: const BorderSide(
              color: TablesStyle.brand,
              width: 1.5,
            ),
          ),
        ),
        onSubmitted: (_) => _submit(),
      ),
    );
  }
}
