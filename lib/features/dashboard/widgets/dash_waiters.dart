/// Waiter cards, two rows scrolling sideways.
library;

import 'package:flutter/material.dart';

import '../../../models/models.dart';
import '../../../models/waiter.dart';
import '../dash_style.dart';

class DashWaiters extends StatelessWidget {
  const DashWaiters({
    super.key,
    required this.waiters,
    required this.tables,
    required this.waiterIdOf,
    required this.sales,
    required this.onTable,
  });

  final List<UserProfile> waiters;
  final List<CafeTable> tables;
  final String? Function(CafeTable) waiterIdOf;

  /// Today's sales per waiter id; null hides the money.
  final Map<String, double>? sales;
  final ValueChanged<CafeTable> onTable;

  @override
  Widget build(BuildContext context) {
    final c = context.dash;
    final on = waiters.where((w) => w.isLogin).length;

    return DashPanel(
      title: 'Waiters',
      pills: [
        Pill('$on Floor', c.free),
        Pill('${waiters.length - on} Off', c.warn),
      ],
      trailing: Wrap(
        spacing: 10,
        children: [
          Text('■ Ongoing', style: sans(11, c.occ)),
          Text('■ Free', style: sans(11, c.free)),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 11, 16, 2),
        child: waiters.isEmpty
            ? const EmptyNote('No waiters. Add them in User Master.')
            : TwoRowStrip(
                width: 252,
                children: [for (final w in waiters) _card(context, w)],
              ),
      ),
    );
  }

  Widget _card(BuildContext context, UserProfile w) {
    final c = context.dash;
    final mine = tables.where((t) => waiterIdOf(t) == w.id).toList();
    final busy = mine.where((t) => t.isOccupied).toList();
    final free = mine.where((t) => t.isFree).toList();
    final seats = mine.fold(0, (a, t) => a + t.remainingSeats);
    final amount = sales == null ? null : (sales![w.id] ?? 0);
    final initials = w.fullName.trim().isEmpty
        ? '?'
        : w.fullName.trim().characters.take(2).toString().toUpperCase();

    Widget metric(String value, String label, Color color) => Expanded(
      child: Column(
        children: [
          Text(value, style: mono(13, color, FontWeight.w800)),
          Text(label, style: sans(9, c.mute, FontWeight.w800)),
        ],
      ),
    );
    Widget chip(CafeTable t, Color color, String label) => InkWell(
      onTap: () => onTable(t),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: c.tint(color),
          border: Border.all(color: color.withValues(alpha: .4)),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(label, style: mono(10.5, color)),
      ),
    );

    return Raised(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 9,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: effectiveWaiterColor(w, waiters),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  initials,
                  style: sans(11.5, Colors.white, FontWeight.w800),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  w.fullName,
                  overflow: TextOverflow.ellipsis,
                  style: sans(13.5, c.ink, FontWeight.w800),
                ),
              ),
              Pill(
                w.isLogin ? '● Floor' : '◌ Off',
                w.isLogin ? c.free : c.warn,
              ),
            ],
          ),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
            decoration: BoxDecoration(
              color: c.soft,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Row(
              children: [
                metric('${busy.length}', 'BUSY', c.occ),
                metric('${free.length}', 'FREE', c.free),
                metric('$seats', 'CHAIRS', c.free),
                metric(
                  amount == null
                      ? '—'
                      : '${(amount / 1000).toStringAsFixed(1)}k',
                  'SALES',
                  c.ink,
                ),
              ],
            ),
          ),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (final t in busy) chip(t, c.occ, t.tableNumber),
              for (final t in free)
                chip(t, c.free, '${t.tableNumber}·${t.seatingCapacity}'),
            ],
          ),
        ],
      ),
    );
  }
}
