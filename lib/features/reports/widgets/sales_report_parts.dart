import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../models/sales_report.dart';
import '../report_data.dart';
import 'bills_style.dart';
import 'package:cafe/core/widgets/money_text.dart';

class ReportCard extends StatelessWidget {
  const ReportCard({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = BillsTokens.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      decoration: t.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Text(
                title,
                style: t.heading(17),
              ),
              ?trailing,
            ],
          ),
          if (subtitle != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                subtitle!,
                style: t.body(12.5, color: t.muted),
              ),
            ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

/// A one-of-N segmented pill selector (chart measure, view toggles).
class ChipPicker<T> extends StatelessWidget {
  const ChipPicker({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
  });

  final Map<T, String> options;
  final T selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final t = BillsTokens.of(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: t.soft,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: t.border),
      ),
      child: Wrap(
        spacing: 2,
        runSpacing: 2,
        children: [
          for (final e in options.entries)
            _SegmentedOption(
              label: e.value,
              selected: e.key == selected,
              tokens: t,
              onTap: () => onSelected(e.key),
            ),
        ],
      ),
    );
  }
}

class _SegmentedOption extends StatelessWidget {
  const _SegmentedOption({
    required this.label,
    required this.selected,
    required this.tokens,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final BillsTokens tokens;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = tokens;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? t.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: t.isDark ? 0.25 : 0.06,
                      ),
                      blurRadius: 4,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          child: Text(
            label,
            style: t.body(
              12,
              weight: selected ? FontWeight.w700 : FontWeight.w600,
              color: selected ? t.ink : t.muted,
            ),
          ),
        ),
      ),
    );
  }
}

class SummaryBoxes extends StatelessWidget {
  const SummaryBoxes({super.key, required this.totals});

  final ReportTotals totals;

  @override
  Widget build(BuildContext context) {
    final t = BillsTokens.of(context);
    final boxes = summaryBoxes(totals);
    return LayoutBuilder(
      builder: (context, c) {
        Widget cardFor(int i, double width) => Container(
          width: width,
          padding: const EdgeInsets.all(14),
          decoration: t.cardDecoration(color: i == 0 ? t.brandSoft : null),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                boxes[i].label.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: t.muted,
                ),
              ),
              const SizedBox(height: 6),
              FittedBox(
                child: MoneyText(
                  boxes[i].value,
                  style: TextStyle(
                    fontSize: i == 0 ? 26 : 22,
                    fontWeight: FontWeight.w800,
                    color: i == 0 ? t.brandInk : t.ink,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              MoneyText(
                boxes[i].note,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: t.muted),
              ),
            ],
          ),
        );

        if (c.maxWidth < 560) {
          return SizedBox(
            height: 118,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: boxes.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (_, i) => cardFor(i, 166),
            ),
          );
        }

        final columns = c.maxWidth >= 1000
            ? 5
            : c.maxWidth >= 600
            ? 3
            : 2;
        final width = (c.maxWidth - 12 * (columns - 1)) / columns;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (var i = 0; i < boxes.length; i++) cardFor(i, width),
          ],
        );
      },
    );
  }
}

/// Sortable summary table with a total row. "No waiter" stays last.
class SummaryTable extends StatefulWidget {
  const SummaryTable({
    super.key,
    required this.columns,
    required this.rows,
    required this.total,
    required this.initialSort,
    required this.onTap,
    this.leading,
  });

  final List<ReportColumn> columns;
  final List<ReportRow> rows;
  final ReportRow total;
  final int initialSort;
  final ValueChanged<ReportRow> onTap;

  /// Optional marker (waiter colour) before the first column.
  final Widget Function(ReportRow row)? leading;

  @override
  State<SummaryTable> createState() => _SummaryTableState();
}

class _SummaryTableState extends State<SummaryTable> {
  late int _sort = widget.initialSort;
  bool _ascending = false;

  List<ReportRow> get _sorted {
    final value = widget.columns[_sort].value;
    return [...widget.rows]..sort((a, b) {
      final aNone = a.key == noWaiterKey, bNone = b.key == noWaiterKey;
      if (aNone != bNone) return aNone ? 1 : -1;
      final cmp = Comparable.compare(
        value(a) as Comparable,
        value(b) as Comparable,
      );
      return _ascending ? cmp : -cmp;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = BillsTokens.of(context);
    DataRow row(ReportRow r, {bool total = false}) => DataRow(
      onSelectChanged: total ? null : (_) => widget.onTap(r),
      color: total ? WidgetStatePropertyAll(t.soft) : null,
      cells: [
        for (var i = 0; i < widget.columns.length; i++)
          DataCell(
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (i == 0 && !total && widget.leading != null) ...[
                  widget.leading!(r),
                  const SizedBox(width: 8),
                ],
                MoneyText(
                  widget.columns[i].text(r, '₹'),
                  style: TextStyle(
                    color: t.ink,
                    fontWeight: total || i == 0
                        ? FontWeight.w700
                        : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        showCheckboxColumn: false,
        columnSpacing: 18,
        horizontalMargin: 8,
        headingTextStyle: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: t.muted,
        ),
        sortColumnIndex: _sort,
        sortAscending: _ascending,
        columns: [
          for (final c in widget.columns)
            DataColumn(
              label: Text(c.label),
              numeric: !c.isText,
              onSort: (i, _) => setState(() {
                _ascending = i == _sort ? !_ascending : widget.columns[i].isText;
                _sort = i;
              }),
            ),
        ],
        rows: [
          for (final r in _sorted) row(r),
          row(widget.total, total: true),
        ],
      ),
    );
  }
}

/// The bills behind one waiter or table, cancelled ones included.
Future<void> showReportBills(
  BuildContext context, {
  required String title,
  required List<ReportBill> bills,
  required bool byWaiter,
}) {
  final sorted = [...bills]..sort((a, b) => b.at.compareTo(a.at));
  final totals = summarise(sorted);
  final when = DateFormat('d MMM, h:mm a');
  return showDialog<void>(
    context: context,
    builder: (context) {
      final t = BillsTokens.of(context);
      Widget figure(String label, String value) => Expanded(
        child: Column(
          children: [
            Text(label, style: TextStyle(fontSize: 11, color: t.muted)),
            FittedBox(
              child: MoneyText(
                value,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: t.ink,
                ),
              ),
            ),
          ],
        ),
      );
      return Dialog(
        alignment: Alignment.centerRight,
        insetPadding: const EdgeInsets.all(12),
        backgroundColor: t.surface,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 660),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: t.ink,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                Row(
                  children: [
                    figure('Sales', money(totals.sales)),
                    figure(
                      byWaiter ? 'Bills' : 'Covers',
                      count(byWaiter ? totals.bills : totals.covers),
                    ),
                    figure('Guests', count(totals.guests)),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: SingleChildScrollView(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        columnSpacing: 18,
                        horizontalMargin: 4,
                        columns: [
                          const DataColumn(label: Text('Bill')),
                          const DataColumn(label: Text('Date')),
                          DataColumn(
                            label: Text(byWaiter ? 'Table' : 'Waiter'),
                          ),
                          const DataColumn(label: Text('Cover')),
                          const DataColumn(label: Text('Guests'), numeric: true),
                          const DataColumn(label: Text('Amount'), numeric: true),
                          const DataColumn(label: Text('Paid')),
                        ],
                        rows: [
                          for (final b in sorted)
                            DataRow(
                              cells: [
                                DataCell(Text(b.number)),
                                DataCell(Text(when.format(b.at))),
                                DataCell(
                                  Text(
                                    byWaiter
                                        ? b.tableName ?? 'Takeaway'
                                        : b.waiterName ?? 'No waiter',
                                  ),
                                ),
                                DataCell(
                                  Text(
                                    b.covers > 1
                                        ? '${b.covers} covers'
                                        : b.coverNumber == null
                                        ? '—'
                                        : 'C${b.coverNumber}',
                                  ),
                                ),
                                DataCell(Text(count(b.guests))),
                                DataCell(MoneyText(money(b.sales))),
                                DataCell(
                                  b.cancelled
                                      ? const Text(
                                          'Cancelled',
                                          style: TextStyle(
                                            color: Color(0xFFDC2626),
                                            fontWeight: FontWeight.w700,
                                          ),
                                        )
                                      : Text(b.paymentMode.toUpperCase()),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
