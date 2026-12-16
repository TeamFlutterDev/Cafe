/// The 3D floor plan.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../models/dashboard.dart';
import '../../../models/models.dart';
import '../../reports/widgets/bills_style.dart' show formatInr;
import '../dash_style.dart';
import 'package:cafe/core/widgets/money_text.dart';

typedef TableWaiter = ({String name, Color color});

enum TableSize {
  s('S', 108, .68, 48),
  m('M', 130, .82, 58),
  l('L', 158, .96, 70);

  const TableSize(this.label, this.width, this.scale, this.stage);
  final String label;
  final double width;
  final double scale;
  final double stage;
}

class DashFloor extends StatefulWidget {
  const DashFloor({
    super.key,
    required this.tables,
    required this.waiterOf,
    required this.query,
    required this.onTable,
  });

  final List<CafeTable> tables;
  final TableWaiter Function(CafeTable) waiterOf;
  final String query;
  final ValueChanged<CafeTable> onTable;

  @override
  State<DashFloor> createState() => _DashFloorState();
}

class _DashFloorState extends State<DashFloor> {
  String? _section;
  FloorStatus _status = FloorStatus.all;
  TableSize _size = TableSize.s;
  bool _iso = true;

  @override
  Widget build(BuildContext context) {
    final c = context.dash;
    final sections = {for (final t in widget.tables) sectionName(t)}.toList();
    final section = sections.contains(_section) ? _section : null;
    final filter = FloorFilter(
      section: section,
      status: _status,
      query: widget.query,
    );
    final busy = widget.tables.where((t) => t.isOccupied).length;
    final freeSeats = widget.tables.fold(0, (a, t) => a + t.remainingSeats);

    final groups = <Widget>[];
    for (final name in sections) {
      final all = widget.tables.where((t) => sectionName(t) == name).toList();
      final shown = [
        for (final t in all)
          if (filter.matches(t, widget.waiterOf(t).name)) t,
      ];
      if (shown.isEmpty) continue;
      final revenue = all.fold(0.0, (a, t) => a + t.activeOrderTotal);
      groups.add(
        Column(
          key: ValueKey(name),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  Text(name.toUpperCase(), style: head(11.5, c.ink)),
                  const SizedBox(width: 7),
                  Text(
                    '${all.where((t) => t.isOccupied).length}/${all.length}',
                    style: mono(11, c.mute),
                  ),
                  const SizedBox(width: 7),
                  Pill(
                    '${all.fold(0, (a, t) => a + t.remainingSeats)} Free',
                    c.free,
                  ),
                  const Spacer(),
                  MoneyText(
                    revenue > 0 ? formatInr(revenue) : '—',
                    style: mono(12, c.ink2, FontWeight.w800),
                  ),
                ],
              ),
            ),
            _rows(shown, filter.active),
          ],
        ),
      );
    }

    return DashPanel(
      title: '3D Floor Plan',
      pills: [
        Pill('$busy Busy', c.brand),
        Pill('$freeSeats Free Chairs', c.free),
      ],
      trailing: Wrap(
        spacing: 8,
        children: [
          Segments<bool>(
            options: const {true: '3D Iso', false: 'Top'},
            value: _iso,
            onChanged: (v) => setState(() => _iso = v),
          ),
          Segments<TableSize>(
            options: {for (final s in TableSize.values) s: s.label},
            value: _size,
            onChanged: (v) => setState(() => _size = v),
          ),
        ],
      ),
      toolbar: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 8,
        runSpacing: 6,
        children: [
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (final name in [null, ...sections])
                Chip3d(
                  label: name ?? 'All',
                  brand: true,
                  selected: section == name,
                  onTap: () => setState(() => _section = name),
                ),
            ],
          ),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (final (status, label, color) in [
                (FloorStatus.all, 'All', null),
                (FloorStatus.busy, 'Busy', c.occ),
                (FloorStatus.free, 'Free', c.free),
                (FloorStatus.freeChairs, 'Free Chairs', c.free),
              ])
                Chip3d(
                  label: label,
                  swatch: color,
                  selected: _status == status,
                  onTap: () => setState(() => _status = status),
                ),
            ],
          ),
        ],
      ),
      child: Container(
        color: c.floor,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: groups.isEmpty
            ? const EmptyNote('No tables')
            : Column(spacing: 10, children: groups),
      ),
    );
  }

  Widget _rows(List<CafeTable> tables, bool wrap) {
    Widget pod(CafeTable t, double width) => SizedBox(
      width: width,
      child: _TablePod(
        table: t,
        waiter: widget.waiterOf(t),
        size: _size,
        iso: _iso,
        onTap: () => widget.onTable(t),
      ),
    );
    const gap = 8.0;
    if (!wrap) {
      return HScroll(
        child: Row(
          spacing: gap,
          children: [for (final t in tables) pod(t, _size.width)],
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        final columns = math.max(
          1,
          (box.maxWidth + gap) ~/ (_size.width + gap),
        );
        final width = (box.maxWidth - gap * (columns - 1)) / columns;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [for (final t in tables) pod(t, width)],
          ),
        );
      },
    );
  }
}

class _TablePod extends StatefulWidget {
  const _TablePod({
    required this.table,
    required this.waiter,
    required this.size,
    required this.iso,
    required this.onTap,
  });

  final CafeTable table;
  final TableWaiter waiter;
  final TableSize size;
  final bool iso;
  final VoidCallback onTap;

  @override
  State<_TablePod> createState() => _TablePodState();
}

class _TablePodState extends State<_TablePod> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.dash;
    final t = widget.table;
    final billed = t.isOccupied && t.hasPrintedBill;
    final mins = minutesSince(t.occupiedSince, DateTime.now().toUtc());
    final free = t.remainingSeats;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          transform: Matrix4.translationValues(0, _hover ? -2 : 0, 0),
          child: Raised(
            radius: 11,
            lip: 3,
            lipColor: billed ? c.warn : (t.isFree ? c.free : null),
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Dot(widget.waiter.color),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        t.tableNumber,
                        overflow: TextOverflow.ellipsis,
                        style: head(11.5, c.ink),
                      ),
                    ),
                    if (billed)
                      Pill('BILL', c.warn, size: 9.5)
                    else if (t.isOccupied)
                      Text('${mins}m', style: mono(10, c.mute))
                    else
                      Pill('FREE', c.free, size: 9.5),
                  ],
                ),
                SizedBox(
                  height: widget.size.stage,
                  child: Center(
                    child: OverflowBox(
                      maxWidth: 100,
                      maxHeight: 90,
                      child: _Furniture(
                        table: t,
                        scale: widget.size.scale * (_hover ? 1.07 : 1),
                        tilt: !widget.iso ? 22 : (_hover ? 36 : 46),
                        turn: widget.iso && !_hover ? -8 : 0,
                      ),
                    ),
                  ),
                ),
                Divider(height: 7, color: c.line),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: MoneyText(
                        t.isFree
                            ? '${t.seatingCapacity}s'
                            : formatInr(t.activeOrderTotal),
                        overflow: TextOverflow.ellipsis,
                        style: mono(
                          11.5,
                          t.isFree ? c.free : c.ink,
                          FontWeight.w800,
                        ),
                      ),
                    ),
                    if (free > 0)
                      Pill('${free}F', c.free, size: 9)
                    else
                      Text('Full', style: sans(9.5, c.mute)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Table top and chairs drawn in the preview's 86 x 54 box, then tilted.
class _Furniture extends StatelessWidget {
  const _Furniture({
    required this.table,
    required this.scale,
    required this.tilt,
    required this.turn,
  });

  final CafeTable table;
  final double scale;
  final double tilt;
  final double turn;

  static const _top = [(36.0, -3.0, 0.0)];
  static const _bottom = [(36.0, 45.0, 180.0)];
  static List<(double, double, double)> _chairs(int seats) => switch (seats) {
    <= 2 => [..._top, ..._bottom],
    <= 4 => const [(20, -3, 0), (52, -3, 0), (20, 45, 180), (52, 45, 180)],
    _ => [
      for (final y in const [(-3.0, 0.0), (45.0, 180.0)])
        for (final x in const [16.0, 36.0, 56.0]) (x, y.$1, y.$2),
      if (seats > 6) ...const [(-2, 21, -90), (74, 21, 90)],
    ],
  };

  @override
  Widget build(BuildContext context) {
    final c = context.dash;
    final t = table;
    final billed = t.isOccupied && t.hasPrintedBill;
    final chairs = _chairs(t.seatingCapacity);
    final used = t.isFree ? 0 : math.min(chairs.length, t.effectiveActivePax);

    final (a, b, side) = billed
        ? (const Color(0xFFFBBF24), c.warn, const Color(0xFF92400E))
        : t.isOccupied
        ? (
            const Color(0xFFD99272),
            const Color(0xFFB86948),
            const Color(0xFF854328),
          )
        : (
            const Color(0xFFDDB78E),
            const Color(0xFFBC8E5E),
            const Color(0xFF8C6239),
          );

    return Transform(
      alignment: Alignment.center,
      transform: Matrix4.identity()
        ..setEntry(3, 2, 1 / 380)
        ..scaleByDouble(scale, scale, scale, 1)
        ..rotateX(tilt * math.pi / 180)
        ..rotateZ(turn * math.pi / 180),
      child: SizedBox(
        width: 86,
        height: 54,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            for (final (i, chair) in chairs.indexed)
              Positioned(
                left: chair.$1,
                top: chair.$2,
                child: Transform.rotate(
                  angle: chair.$3 * math.pi / 180,
                  child: _Chair(
                    color: i < used ? (billed ? c.warn : c.occ) : c.free,
                  ),
                ),
              ),
            Positioned(
              left: 14,
              right: 14,
              top: 10,
              bottom: 10,
              child: Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [a, b],
                  ),
                  border: Border.all(color: Colors.white38),
                  boxShadow: [
                    BoxShadow(color: side, offset: const Offset(0, 5)),
                    const BoxShadow(
                      color: Colors.black26,
                      blurRadius: 10,
                      offset: Offset(0, 8),
                    ),
                  ],
                ),
                child: Text(
                  '${t.isFree ? 0 : t.effectiveActivePax}/${t.seatingCapacity}',
                  style: mono(10, Colors.white, FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Chair extends StatelessWidget {
  const _Chair({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 14,
    height: 12,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(4),
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color.lerp(color, Colors.white, .35)!, color],
      ),
      boxShadow: [
        BoxShadow(
          color: Color.lerp(color, Colors.black, .55)!,
          offset: const Offset(0, 3),
        ),
      ],
    ),
  );
}
