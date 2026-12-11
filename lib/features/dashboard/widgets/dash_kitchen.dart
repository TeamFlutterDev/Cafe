/// Kitchen tickets, two rows scrolling sideways.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../models/dashboard.dart';
import '../../../models/models.dart';
import '../dash_style.dart';

class DashKitchen extends StatefulWidget {
  const DashKitchen({
    super.key,
    required this.tickets,
    required this.colorOf,
    required this.lateMinutes,
    required this.query,
  });

  /// Tickets of the tables that are open now.
  final List<KotMaster> tickets;
  final Color Function(KotMaster) colorOf;
  final int lateMinutes;
  final String query;

  @override
  State<DashKitchen> createState() => _DashKitchenState();
}

class _DashKitchenState extends State<DashKitchen> {
  static const _widths = {'S': 190.0, 'M': 225.0, 'L': 265.0};

  String _size = 'S';
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dash;
    final now = DateTime.now().toUtc();
    int elapsed(KotMaster k) => k.createdAt == null
        ? 0
        : now.difference(k.createdAt!).inSeconds.clamp(0, 359999);
    bool late(KotMaster k) =>
        !kotReady(k) && elapsed(k) >= widget.lateMinutes * 60;

    final q = widget.query.trim().toLowerCase();
    final shown = [
      for (final k in widget.tickets)
        if (q.isEmpty ||
            '${k.kotNumber} ${k.tableName ?? ''} ${k.items.map((i) => i.itemNameSnapshot).join(' ')}'
                .toLowerCase()
                .contains(q))
          k,
    ]..sort((a, b) => elapsed(b).compareTo(elapsed(a)));

    return DashPanel(
      title: 'Kitchen',
      pills: [
        Pill('${widget.tickets.where(late).length} Late', c.late),
        Pill('${widget.tickets.where(kotReady).length} Ready', c.free),
      ],
      trailing: Segments<String>(
        options: {for (final s in _widths.keys) s: s},
        value: _size,
        onChanged: (v) => setState(() => _size = v),
      ),
      child: Container(
        color: c.floor,
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
        child: shown.isEmpty
            ? const EmptyNote('No KOTs')
            : TwoRowStrip(
                width: _widths[_size]!,
                children: [
                  for (final k in shown)
                    _Ticket(
                      ticket: k,
                      color: widget.colorOf(k),
                      seconds: elapsed(k),
                      late: late(k),
                    ),
                ],
              ),
      ),
    );
  }
}

class _Ticket extends StatelessWidget {
  const _Ticket({
    required this.ticket,
    required this.color,
    required this.seconds,
    required this.late,
  });

  final KotMaster ticket;
  final Color color;
  final int seconds;
  final bool late;

  @override
  Widget build(BuildContext context) {
    final c = context.dash;
    final ready = kotReady(ticket);
    final cooking = ticket.status == KotStatus.inProgress;
    final (label, tone) = ready
        ? ('READY', c.free)
        : late
        ? ('LATE', c.late)
        : cooking
        ? ('PREP', c.info)
        : ('QUEUE', c.warn);
    final done = ready
        ? ticket.items.length
        : ticket.items.where(kotLineDone).length;
    final timer =
        '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';

    return Raised(
      radius: 13,
      lip: 4.5,
      lipColor: ready ? c.free : (late ? c.late : null),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: ready ? c.tint(c.free) : (late ? c.tint(c.late) : c.soft),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(
              children: [
                Dot(color),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    '${ticket.tableName ?? 'KOT'} · ${ticket.kotNumber}',
                    overflow: TextOverflow.ellipsis,
                    style: sans(12, c.ink, FontWeight.w800),
                  ),
                ),
                Text(
                  timer,
                  style: mono(
                    10.5,
                    ready ? c.free : (late ? c.late : c.warn),
                    FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Column(
              spacing: 4,
              children: [
                for (final i in ticket.items)
                  Opacity(
                    opacity: ready || kotLineDone(i) ? .45 : 1,
                    child: Row(
                      children: [
                        Text('${i.qty}× ', style: mono(11.5, c.brand)),
                        Expanded(
                          child: Text(
                            i.itemNameSnapshot,
                            overflow: TextOverflow.ellipsis,
                            style: sans(11.5, c.ink, FontWeight.w600).copyWith(
                              decoration: ready || kotLineDone(i)
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                          ),
                        ),
                        Icon(
                          ready || kotLineDone(i)
                              ? Icons.check
                              : Icons.circle_outlined,
                          size: 12,
                          color: ready || kotLineDone(i) ? c.free : c.mute,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          Divider(height: 1, color: c.line),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(
              children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: ticket.items.isEmpty
                          ? 0
                          : done / ticket.items.length,
                      minHeight: 6,
                      backgroundColor: c.soft,
                      color: tone,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Pill(label, tone),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
