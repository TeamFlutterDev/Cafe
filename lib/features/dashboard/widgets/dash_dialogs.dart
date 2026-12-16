/// Table side panel and Assign / Transfer Waiter.
library;

import 'package:flutter/material.dart';

import '../../../models/models.dart';
import '../../reports/widgets/bills_style.dart' show formatInr;
import '../dash_style.dart';
import 'package:cafe/core/widgets/money_text.dart';

/// Returns true when "Waiter" was pressed.
Future<bool> showDashTable(
  BuildContext context,
  DashColors c, {
  required CafeTable table,
  required String section,
  required String waiterName,
  required List<String> lines,
  required int minutes,
}) async {
  final box = BoxDecoration(
    color: c.soft,
    borderRadius: BorderRadius.circular(8),
  );
  final pressed = await showDialog<bool>(
    context: context,
    barrierColor: const Color(0x590F0D0B),
    builder: (context) => Align(
      alignment: Alignment.topRight,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 64, 18, 18),
        child: Material(
          color: c.panel,
          borderRadius: BorderRadius.circular(15),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 280, maxHeight: 460),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${table.tableNumber} · $section',
                        style: head(14, c.ink),
                      ),
                      Text(
                        '$waiterName · ${table.remainingSeats}/${table.seatingCapacity} free chairs',
                        style: sans(10.5, c.mute, FontWeight.w500),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: table.isFree
                        ? Container(
                            padding: const EdgeInsets.all(12),
                            alignment: Alignment.center,
                            color: c.tint(c.free),
                            child: Text(
                              'FREE · ${table.seatingCapacity} CHAIRS',
                              style: sans(12.5, c.free, FontWeight.w800),
                            ),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: 4,
                            children: [
                              Row(
                                spacing: 6,
                                children: [
                                  for (final (label, value) in [
                                    (
                                      'TOTAL',
                                      formatInr(table.activeOrderTotal),
                                    ),
                                    ('TIME', '${minutes}m'),
                                  ])
                                    Expanded(
                                      child: Container(
                                        padding: const EdgeInsets.all(8),
                                        decoration: box,
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              label,
                                              style: sans(9.5, c.mute),
                                            ),
                                            MoneyText(
                                              value,
                                              style: mono(
                                                15,
                                                c.ink,
                                                FontWeight.w800,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              for (final l in lines)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    border: Border.all(color: c.line),
                                    borderRadius: BorderRadius.circular(7),
                                  ),
                                  child: Text(
                                    l,
                                    style: sans(11.5, c.ink, FontWeight.w600),
                                  ),
                                ),
                            ],
                          ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(9),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: Text('Close', style: sans(11, c.ink)),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: c.brand),
                        onPressed: () => Navigator.pop(context, true),
                        child: Text('⇄ Waiter', style: sans(11, Colors.white)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  return pressed ?? false;
}

/// One waiter change to save.
typedef WaiterChange = ({CafeTable table, UserProfile? waiter});

/// Returns the changes to make, or null when cancelled.
Future<List<WaiterChange>?> showDashAssign(
  BuildContext context,
  DashColors c, {
  required List<CafeTable> tables,
  required List<UserProfile> waiters,
  required UserProfile? Function(CafeTable) waiterOf,
  String? tableId,
}) {
  var transfer = false;
  var from = tables.where((t) => t.id == tableId).firstOrNull ?? tables.first;
  var to = tables.length > 1 ? tables.firstWhere((t) => t.id != from.id) : from;
  var waiter = waiters.first;
  var swap = false;

  return showDialog<List<WaiterChange>>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        Widget field<T>(
          String label,
          T value,
          List<T> options,
          String Function(T) text,
          ValueChanged<T> onChanged,
        ) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 4,
          children: [
            Text(label, style: sans(11, c.mute)),
            DropdownButtonFormField<T>(
              initialValue: value,
              isExpanded: true,
              dropdownColor: c.card,
              decoration: const InputDecoration(
                isDense: true,
                border: OutlineInputBorder(),
              ),
              items: [
                for (final o in options)
                  DropdownMenuItem(
                    value: o,
                    child: Text(
                      text(o),
                      style: sans(13, c.ink, FontWeight.w500),
                    ),
                  ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => onChanged(v));
              },
            ),
          ],
        );
        String tableText(CafeTable t) =>
            '${t.tableNumber} — ${waiterOf(t)?.fullName ?? 'None'}';
        final sameTable = transfer && from.id == to.id;

        return Dialog(
          backgroundColor: c.panel,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [
                  Text('⇄ Assign / Transfer Waiter', style: head(15.5, c.ink)),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Segments<bool>(
                      options: const {
                        false: 'Assign Waiter',
                        true: 'Table → Table',
                      },
                      value: transfer,
                      onChanged: (v) => setState(() => transfer = v),
                    ),
                  ),
                  if (!transfer) ...[
                    field('Table', from, tables, tableText, (v) => from = v),
                    field(
                      'Waiter',
                      waiter,
                      waiters,
                      (w) => w.fullName,
                      (v) => waiter = v,
                    ),
                  ] else ...[
                    field(
                      'From Table',
                      from,
                      tables,
                      tableText,
                      (v) => from = v,
                    ),
                    field('To Table', to, tables, tableText, (v) => to = v),
                    field(
                      'Mode',
                      swap,
                      const [false, true],
                      (v) => v
                          ? 'Swap waiters between tables'
                          : 'Assign same waiter to target table',
                      (v) => swap = v,
                    ),
                  ],
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    spacing: 8,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: Text('Cancel', style: sans(12, c.ink)),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: c.brand),
                        onPressed: sameTable
                            ? null
                            : () => Navigator.pop(context, [
                                if (!transfer)
                                  (table: from, waiter: waiter)
                                else ...[
                                  (table: to, waiter: waiterOf(from)),
                                  if (swap) (table: from, waiter: waiterOf(to)),
                                ],
                              ]),
                        child: Text('Apply', style: sans(12, Colors.white)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}
