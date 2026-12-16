/// Active Orders: small cards with an Ordered → Cooking → Ready → Billed stepper.
library;

import 'package:flutter/material.dart';

import '../../../models/dashboard.dart';
import '../../reports/widgets/bills_style.dart' show formatInr;
import '../dash_style.dart';
import 'dash_floor.dart' show TableWaiter;
import 'package:cafe/core/widgets/money_text.dart';

enum _OrderFilter {
  all('All'),
  cooking('Cooking'),
  ready('Ready'),
  billed('Billed'),
  takeaway('Takeaway');

  const _OrderFilter(this.label);
  final String label;

  bool matches(OrderStage s) => switch (this) {
    all => true,
    cooking => s == OrderStage.cooking || s == OrderStage.late,
    ready => s == OrderStage.ready,
    billed => s == OrderStage.billed,
    // Open takeaway orders do not exist in the app yet.
    takeaway => false,
  };
}

class DashOrders extends StatefulWidget {
  const DashOrders({
    super.key,
    required this.orders,
    required this.waiterOf,
    required this.query,
    required this.onOrder,
  });

  final List<DashOrder> orders;
  final TableWaiter Function(DashOrder) waiterOf;
  final String query;
  final ValueChanged<DashOrder> onOrder;

  @override
  State<DashOrders> createState() => _DashOrdersState();
}

class _DashOrdersState extends State<DashOrders> {
  _OrderFilter _filter = _OrderFilter.all;

  @override
  Widget build(BuildContext context) {
    final c = context.dash;
    final q = widget.query.trim().toLowerCase();
    final shown = [
      for (final o in widget.orders)
        if (_filter.matches(o.stage) &&
            (q.isEmpty ||
                '${o.table.tableNumber} ${o.firstItem ?? ''} ${widget.waiterOf(o).name}'
                    .toLowerCase()
                    .contains(q)))
          o,
    ];
    final sum = widget.orders.fold(0.0, (a, o) => a + o.table.activeOrderTotal);

    return DashPanel(
      fill: true,
      title: 'Active Orders',
      pills: [Pill('${widget.orders.length}', c.brand)],
      trailing: MoneyText(formatInr(sum), style: mono(14, c.brand, FontWeight.w800)),
      toolbar: Wrap(
        spacing: 5,
        runSpacing: 5,
        children: [
          for (final f in _OrderFilter.values)
            Chip3d(
              label: f.label,
              selected: _filter == f,
              onTap: () => setState(() => _filter = f),
            ),
        ],
      ),
      child: ColoredBox(
        color: c.floor,
        child: shown.isEmpty
            ? const EmptyNote('No active orders')
            : ListView.separated(
                padding: const EdgeInsets.all(6),
                itemCount: shown.length,
                separatorBuilder: (_, _) => const SizedBox(height: 4),
                itemBuilder: (_, i) => _OrderCard(
                  order: shown[i],
                  waiter: widget.waiterOf(shown[i]),
                  onTap: () => widget.onOrder(shown[i]),
                ),
              ),
      ),
    );
  }
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({
    required this.order,
    required this.waiter,
    required this.onTap,
  });

  final DashOrder order;
  final TableWaiter waiter;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.dash;
    final o = order;
    final color = switch (o.stage) {
      OrderStage.late => c.late,
      OrderStage.ready => c.free,
      OrderStage.billed => c.warn,
      OrderStage.cooking => c.info,
    };
    final mins = minutesSince(o.table.occupiedSince, DateTime.now().toUtc());

    return Material(
      color: c.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(
          color: o.stage == OrderStage.late
              ? color.withValues(alpha: .4)
              : c.line,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        hoverColor: color.withValues(alpha: .04),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 8, 3),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.tint(color),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(o.table.tableNumber, style: head(11, color)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                flex: 3,
                                child: Text(
                                  o.firstItem == null
                                      ? 'Order'
                                      : '${o.firstQty}× ${o.firstItem}',
                                  overflow: TextOverflow.ellipsis,
                                  style: sans(11.5, c.ink),
                                ),
                              ),
                              if (o.more > 0)
                                Text(
                                  ' +${o.more}',
                                  style: sans(9.5, c.mute, FontWeight.w800),
                                ),
                              const SizedBox(width: 6),
                              Dot(waiter.color, size: 5),
                              const SizedBox(width: 4),
                              Flexible(
                                flex: 2,
                                child: Text(
                                  '${waiter.name} · ${mins}m',
                                  overflow: TextOverflow.ellipsis,
                                  style: sans(10, c.mute, FontWeight.w600),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        MoneyText(
                          formatInr(o.table.activeOrderTotal),
                          style: mono(11.5, c.ink),
                        ),
                      ],
                    ),
                    _Stepper(order: o, color: color),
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

class _Stepper extends StatelessWidget {
  const _Stepper({required this.order, required this.color});

  final DashOrder order;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = context.dash;
    final o = order;
    final current = switch (o.stage) {
      OrderStage.late || OrderStage.cooking => 1,
      OrderStage.ready => 2,
      OrderStage.billed => 3,
    };
    var cooking = 'Cooking';
    if (current == 1) {
      if (o.stage == OrderStage.late) cooking = 'Late';
      if (o.done < o.total) cooking += ' ${o.done}/${o.total}';
    }
    final names = ['Ordered', cooking, 'Ready', 'Billed'];
    bool reached(int i) => i <= current;
    bool done(int i) =>
        i < current || (o.stage == OrderStage.billed && i == current);
    Widget line(bool visible, bool filled) => Expanded(
      child: Container(
        height: 2,
        color: !visible ? Colors.transparent : (filled ? color : c.line),
      ),
    );

    return Row(
      children: [
        for (var i = 0; i < names.length; i++)
          Expanded(
            child: Column(
              children: [
                SizedBox(
                  height: 11,
                  child: Row(
                    children: [
                      line(i > 0, reached(i)),
                      Container(
                        width: 10,
                        height: 10,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: reached(i) ? color : c.card,
                          border: Border.all(
                            color: reached(i) ? color : c.line,
                            width: 2,
                          ),
                        ),
                        child: done(i)
                            ? const Icon(
                                Icons.check,
                                size: 7,
                                color: Colors.white,
                              )
                            : (i == current ? Dot(c.card, size: 3) : null),
                      ),
                      line(i < names.length - 1, reached(i + 1)),
                    ],
                  ),
                ),
                Text(
                  names[i],
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: sans(
                    8.5,
                    i == current ? color : c.mute,
                    i == current ? FontWeight.w800 : FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
