/// Last 10 bills and the receipt popup.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../models/dashboard.dart';
import '../../reports/widgets/bills_style.dart' show formatInr;
import '../dash_style.dart';
import 'package:cafe/core/widgets/money_text.dart';

String billTime(DashBill b) =>
    b.date == null ? '' : DateFormat('HH:mm').format(b.date!.toLocal());

class DashBills extends StatefulWidget {
  const DashBills({
    super.key,
    required this.bills,
    required this.query,
    required this.onBill,
  });

  final List<DashBill> bills;
  final String query;
  final ValueChanged<DashBill> onBill;

  @override
  State<DashBills> createState() => _DashBillsState();
}

class _DashBillsState extends State<DashBills> {
  static const _modes = {
    'all': 'All',
    'upi': 'UPI',
    'cash': 'Cash',
    'card': 'Card',
  };
  String _mode = 'all';

  @override
  Widget build(BuildContext context) {
    final c = context.dash;
    final q = widget.query.trim().toLowerCase();
    final shown = [
      for (final b in widget.bills)
        if ((_mode == 'all' || b.mode == _mode) &&
            (q.isEmpty ||
                '${b.number} ${b.table} ${b.waiter}'.toLowerCase().contains(q)))
          b,
    ];
    final sum = shown
        .where((b) => !b.cancelled)
        .fold(0.0, (a, b) => a + b.total);

    return DashPanel(
      fill: true,
      title: 'Last 10 Bills',
      pills: [Pill(formatInr(sum), c.free)],
      trailing: Wrap(
        spacing: 5,
        children: [
          for (final m in _modes.entries)
            Chip3d(
              label: m.value,
              selected: _mode == m.key,
              onTap: () => setState(() => _mode = m.key),
            ),
        ],
      ),
      child: shown.isEmpty
          ? const EmptyNote('No bills')
          : ListView.separated(
              padding: EdgeInsets.zero,
              itemCount: shown.length,
              separatorBuilder: (_, _) => Divider(height: 1, color: c.line),
              itemBuilder: (_, i) {
                final b = shown[i];
                final tone = b.cancelled
                    ? c.late
                    : switch (b.mode) {
                        'upi' => c.info,
                        'cash' => c.free,
                        _ => c.purple,
                      };
                return InkWell(
                  onTap: () => widget.onBill(b),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 15,
                      vertical: 9,
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 22,
                          child: Text('${i + 1}', style: mono(11, c.mute)),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              text: b.table.isEmpty ? b.number : b.table,
                              style: mono(12, c.ink, FontWeight.w800),
                              children: [
                                TextSpan(
                                  text: '  ${billTime(b)}',
                                  style: mono(11, c.mute),
                                ),
                              ],
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Pill(b.cancelled ? 'VOID' : b.mode.toUpperCase(), tone),
                        const SizedBox(width: 8),
                        MoneyText(
                          formatInr(b.total),
                          style:
                              mono(
                                12.5,
                                b.cancelled ? c.mute : c.ink,
                                FontWeight.w800,
                              ).copyWith(
                                decoration: b.cancelled
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}

Future<void> showDashReceipt(
  BuildContext context,
  DashColors c,
  DashBill b,
  String companyName,
) {
  const ink = Color(0xFF1C1917);
  Widget line(String left, String right, [FontWeight w = FontWeight.w500]) =>
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(child: MoneyText(left, style: mono(11.5, ink, w))),
          MoneyText(right, style: mono(11.5, ink, w)),
        ],
      );
  return showDialog<void>(
    context: context,
    builder: (context) => Dialog(
      backgroundColor: c.panel,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${b.number} · ${b.table}',
                      style: head(15, c.ink),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(Icons.close, size: 18, color: c.ink),
                  ),
                ],
              ),
              Container(
                color: const Color(0xFFFFFDF9),
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    Text(companyName.toUpperCase(), style: mono(11.5, ink)),
                    const Divider(),
                    line('${b.number} · ${b.table}', billTime(b)),
                    const Divider(),
                    for (final i in b.items)
                      line(
                        '${i.qty.toStringAsFixed(i.qty == i.qty.roundToDouble() ? 0 : 2)}× ${i.name}',
                        formatInr(i.amount),
                      ),
                    const Divider(),
                    line(
                      b.cancelled ? 'VOID' : b.mode.toUpperCase(),
                      formatInr(b.total),
                      FontWeight.w700,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
