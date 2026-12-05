import 'package:cafe/features/orders/widgets/tables_floor.dart';
import 'package:cafe/features/orders/widgets/tables_style.dart';
import 'package:cafe/models/models.dart';
import 'package:flutter/material.dart';

/// One dish on a cover (repeat orders merged).
class CoverLine {
  const CoverLine(this.name, this.qty, this.rate);

  final String name;
  final int qty;
  final double rate;

  double get amount => qty * rate;
}

/// A cover that has something ordered, ready to display.
class CoverSummary {
  const CoverSummary({
    required this.cover,
    required this.lines,
    required this.total,
    required this.paid,
  });

  final TableCover cover;
  final List<CoverLine> lines;
  final double total;
  final bool paid;

  int get itemCount => lines.fold(0, (a, l) => a + l.qty);
}

/// Side panel for one table: totals, a card per cover and table actions.
class TablePanel extends StatefulWidget {
  const TablePanel({
    super.key,
    required this.table,
    required this.covers,
    required this.total,
    required this.loading,
    required this.busy,
    required this.onClose,
    required this.onAddItems,
    required this.onBillCover,
    required this.onNewCover,
    required this.onBillTable,
  });

  final CafeTable table;
  final List<CoverSummary> covers;

  /// Unpaid amount for the whole table.
  final double total;
  final bool loading;
  final bool busy;
  final VoidCallback onClose;
  final ValueChanged<CoverSummary> onAddItems;
  final ValueChanged<CoverSummary> onBillCover;
  final VoidCallback onNewCover;
  final VoidCallback onBillTable;

  @override
  State<TablePanel> createState() => _TablePanelState();
}

class _TablePanelState extends State<TablePanel> {
  String? _expandedId;

  @override
  Widget build(BuildContext context) {
    final s = TablesStyle(context);
    final table = widget.table;
    final since = table.occupiedSince;
    final covers = widget.covers;

    return Material(
      color: s.panel,
      elevation: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 14),
            child: Column(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Table ${table.tableName}',
                            style: s.text(22, weight: FontWeight.w800),
                          ),
                          Text(
                            [
                              if (table.section?.isNotEmpty ?? false)
                                table.section!,
                              tableSizeLabel(table),
                              '${table.seatingCapacity} seats',
                            ].join(' · '),
                            style: s.text(13, color: s.mute),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: widget.onClose,
                      tooltip: 'Close',
                      icon: const Icon(Icons.close_rounded),
                      style: IconButton.styleFrom(backgroundColor: s.soft),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Row(
                    children: [
                      _stat(s, rupees(widget.total), 'Total'),
                      const SizedBox(width: 8),
                      _stat(s, '${covers.length}', 'Covers'),
                      const SizedBox(width: 8),
                      _stat(
                        s,
                        since == null || !table.isOccupied
                            ? '–'
                            : seatedFor(since),
                        'Seated',
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: s.line),
          Expanded(
            child: widget.loading
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
                    children: [
                      if (covers.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 24),
                          child: Text(
                            'No orders yet.\nStart a cover to take an order.',
                            textAlign: TextAlign.center,
                            style: s.text(14, color: s.mute),
                          ),
                        ),
                      for (final c in covers) _coverCard(s, c),
                      OutlinedButton.icon(
                        onPressed: widget.busy ? null : widget.onNewCover,
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: Text(
                          covers.isEmpty
                              ? 'Start a cover'
                              : 'New cover for another guest',
                          style: s.text(
                            14,
                            weight: FontWeight.w700,
                            color: TablesStyle.brand,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: TablesStyle.brand,
                          minimumSize: const Size.fromHeight(46),
                          side: BorderSide(color: s.line, width: 1.5),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
          if (!widget.loading && widget.total > 0)
            SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: s.line)),
                ),
                child: TablesButton(
                  label: 'Bill whole table · ${rupees(widget.total)}',
                  onPressed: widget.onBillTable,
                  busy: widget.busy,
                  background: TablesStyle.brand,
                  foreground: Colors.white,
                  height: 48,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _stat(TablesStyle s, String value, String label) => Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: s.soft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, maxLines: 1, style: s.text(16, weight: FontWeight.w800)),
          Text(label, style: s.text(12, color: s.mute)),
        ],
      ),
    ),
  );

  /// Fixed-height card; the dish list opens inside it and scrolls.
  Widget _coverCard(TablesStyle s, CoverSummary c) {
    final color = c.paid
        ? const Color(0xFF16A34A)
        : TablesStyle.cover(c.cover.coverNumber);
    final open = _expandedId == c.cover.id;
    final more = c.lines.length - 2;
    final preview = c.lines
        .take(2)
        .map((l) => '${l.qty}× ${l.name}')
        .join(' · ');

    return Container(
      key: ValueKey(c.cover.id),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      decoration: BoxDecoration(
        color: s.tint(color),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.35), width: 1.5),
      ),
      child: Column(
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: color,
                child: c.paid
                    ? const Icon(Icons.check_rounded, color: Colors.white)
                    : Text(
                        '${c.cover.coverNumber}',
                        style: s.text(
                          15,
                          weight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      c.cover.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: s.text(15, weight: FontWeight.w700),
                    ),
                    Text(
                      '${c.itemCount} item${c.itemCount == 1 ? '' : 's'}'
                      ' · ${rupees(c.total)}${c.paid ? ' · Paid' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: s.text(12, color: s.mute),
                    ),
                  ],
                ),
              ),
              if (!c.paid) ...[
                TablesButton(
                  label: '+ Add',
                  height: 36,
                  onPressed: widget.busy ? null : () => widget.onAddItems(c),
                  background: color,
                  foreground: Colors.white,
                ),
                const SizedBox(width: 6),
                TablesButton(
                  label: 'Bill',
                  height: 36,
                  onPressed: widget.busy || c.total <= 0
                      ? null
                      : () => widget.onBillCover(c),
                  background: s.panel,
                  foreground: color,
                  border: color.withValues(alpha: 0.35),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          InkWell(
            onTap: () => setState(() => _expandedId = open ? null : c.cover.id),
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      preview,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: s.text(13, color: s.mute),
                    ),
                  ),
                  if (more > 0)
                    Text(
                      ' +$more more',
                      style: s.text(13, weight: FontWeight.w700, color: color),
                    ),
                  Icon(
                    open
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 20,
                    color: color,
                  ),
                ],
              ),
            ),
          ),
          if (open)
            Container(
              constraints: const BoxConstraints(maxHeight: 176),
              decoration: BoxDecoration(
                color: s.panel,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: color.withValues(alpha: 0.35)),
              ),
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                children: [
                  for (final l in c.lines)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 32,
                            child: Text(
                              '${l.qty}×',
                              style: s.text(
                                13,
                                weight: FontWeight.w800,
                                color: color,
                              ),
                            ),
                          ),
                          Expanded(child: Text(l.name, style: s.text(13))),
                          Text(
                            rupees(l.amount),
                            style: s.text(13, weight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
