import 'package:cafe/features/orders/widgets/tables_style.dart';
import 'package:cafe/models/models.dart';
import 'package:flutter/material.dart';

enum TableFilter { all, occupied, free }

/// Filters, summary row and the table cards grouped by area.
class TablesFloor extends StatelessWidget {
  const TablesFloor({
    super.key,
    required this.tables,
    required this.filter,
    required this.onFilter,
    required this.selectedId,
    required this.onTap,
  });

  /// Already sorted in display order.
  final List<CafeTable> tables;
  final TableFilter filter;
  final ValueChanged<TableFilter> onFilter;
  final String? selectedId;
  final ValueChanged<CafeTable> onTap;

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
              Wrap(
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
                  _chip(s, TableFilter.free, 'Available', freeCount, s.free),
                ],
              ),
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
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 250,
                    mainAxisExtent: 156,
                    crossAxisSpacing: 14,
                    mainAxisSpacing: 14,
                  ),
                  itemCount: zone.value.length,
                  itemBuilder: (context, i) {
                    final table = zone.value[i];
                    return _TableCard(
                      key: ValueKey(table.id),
                      table: table,
                      selected: table.id == selectedId,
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
  });

  final CafeTable table;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = TablesStyle(context);
    final busy = table.isOccupied;
    final status = busy ? s.occupied : s.free;
    final since = table.occupiedSince;
    final late =
        since != null && DateTime.now().difference(since).inMinutes >= 90;
    final used = busy ? table.activeCoverCount : 0;

    return Material(
      color: busy ? s.panel : Colors.transparent,
      elevation: busy ? 1 : 0,
      shadowColor: Colors.black26,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: selected ? TablesStyle.brand : s.line,
          width: selected ? 2 : 1,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(14),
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
                      color: status.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      busy ? '● Occupied' : '● Available',
                      style: s.text(11, weight: FontWeight.w700, color: status),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (var i = 0; i < table.seatingCapacity && i < 12; i++)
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
                      '${tableSizeLabel(table)} · ${table.seatingCapacity} seats',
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
                        weight: late ? FontWeight.w700 : FontWeight.w500,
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
    );
  }
}
