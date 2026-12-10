import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../core/utils/first_letter_caps_formatter.dart';
import '../../../models/models.dart';
import 'bills_style.dart';

enum BillSortColumn { billNo, time, amount }

/// Searchable, filterable, sortable, and paginated Bills ledger pane.
///
/// Renders a full data table on tablet/desktop (`>= 720px`) and compact touch
/// cards on narrow mobile viewports.
class BillsLedgerPane extends StatelessWidget {
  const BillsLedgerPane({
    super.key,
    required this.bills,
    required this.selectedBillId,
    required this.searchController,
    required this.searchFocusNode,
    required this.statusFilter,
    required this.paymentFilter,
    required this.orderTypeFilter,
    required this.sortColumn,
    required this.sortAsc,
    required this.page,
    required this.pageSize,
    required this.canEdit,
    required this.canCancel,
    required this.onSearchChanged,
    required this.onStatusChanged,
    required this.onPaymentChanged,
    required this.onOrderTypeChanged,
    required this.onSort,
    required this.onSelectBill,
    required this.onPrintBill,
    required this.onEditBill,
    required this.onCancelBill,
    required this.onPageChanged,
    required this.onPageSizeChanged,
  });

  final List<Bill> bills;
  final String? selectedBillId;
  final TextEditingController searchController;
  final FocusNode searchFocusNode;
  final String statusFilter; // ALL, PAID, CANCELLED
  final String paymentFilter; // ALL, CASH, UPI, CARD
  final String orderTypeFilter; // ALL, DINE_IN, TAKEAWAY
  final BillSortColumn sortColumn;
  final bool sortAsc;
  final int page;
  final int pageSize;
  final bool canEdit;
  final bool canCancel;

  final ValueChanged<String> onSearchChanged;
  final ValueChanged<String> onStatusChanged;
  final ValueChanged<String> onPaymentChanged;
  final ValueChanged<String> onOrderTypeChanged;
  final ValueChanged<BillSortColumn> onSort;
  final ValueChanged<Bill> onSelectBill;
  final ValueChanged<Bill> onPrintBill;
  final ValueChanged<Bill> onEditBill;
  final ValueChanged<Bill> onCancelBill;
  final ValueChanged<int> onPageChanged;
  final ValueChanged<int> onPageSizeChanged;

  @override
  Widget build(BuildContext context) {
    final t = BillsTokens.of(context);
    final total = bills.length;
    final totalPages = total == 0 ? 1 : (total / pageSize).ceil();
    final safePage = page.clamp(1, totalPages);
    final start = (safePage - 1) * pageSize;
    final end = (start + pageSize).clamp(0, total);
    final slice = bills.sublist(start, end);
    final dateFmt = DateFormat('dd MMM, hh:mm a');

    return Container(
      decoration: t.cardDecoration(radius: 18),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildToolbar(t),
          Divider(height: 1, color: t.border),
          LayoutBuilder(
            builder: (context, constraints) {
              if (slice.isEmpty) {
                return _buildEmpty(t);
              }
              if (constraints.maxWidth < 680) {
                return _buildMobileCards(t, slice, dateFmt);
              }
              return _buildTable(t, slice, dateFmt, constraints.maxWidth);
            },
          ),
          Divider(height: 1, color: t.border),
          _buildPaginationFooter(t, total, start, end, safePage, totalPages),
        ],
      ),
    );
  }

  Widget _buildToolbar(BillsTokens t) {
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 220, maxWidth: 420),
                child: TextField(
                  controller: searchController,
                  focusNode: searchFocusNode,
                  textCapitalization: TextCapitalization.sentences,
                  inputFormatters: const [FirstLetterCapsFormatter()],
                  onChanged: onSearchChanged,
                  style: t.body(13),
                  decoration: InputDecoration(
                    hintText: 'Search bill #, table, cover, or item...',
                    hintStyle: t.body(13, color: t.muted),
                    prefixIcon: Icon(Icons.search_rounded, size: 18, color: t.muted),
                    suffixIcon: searchController.text.isNotEmpty
                        ? IconButton(
                            icon: Icon(Icons.close_rounded, size: 16, color: t.muted),
                            tooltip: 'Clear search',
                            onPressed: () {
                              searchController.clear();
                              onSearchChanged('');
                            },
                          )
                        : Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child: Center(
                              widthFactor: 1,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: t.surface,
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(color: t.border),
                                ),
                                child: Text('/', style: t.body(10.5, color: t.subtle)),
                              ),
                            ),
                          ),
                    isDense: true,
                    filled: true,
                    fillColor: t.bg,
                    contentPadding: const EdgeInsets.symmetric(vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(11),
                      borderSide: BorderSide(color: t.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(11),
                      borderSide: BorderSide(color: t.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(11),
                      borderSide: BorderSide(color: t.brand, width: 1.5),
                    ),
                  ),
                ),
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final (key, label) in const [
                    ('ALL', 'All Status'),
                    ('PAID', 'Paid'),
                    ('CANCELLED', 'Cancelled'),
                  ])
                    _FilterChip(
                      label: label,
                      selected: statusFilter == key,
                      onTap: () => onStatusChanged(key),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _FilterChip(
                    label: 'All Modes',
                    selected: paymentFilter == 'ALL',
                    onTap: () => onPaymentChanged('ALL'),
                  ),
                  _FilterChip(
                    label: 'Cash',
                    dotColor: t.success,
                    selected: paymentFilter == 'CASH',
                    onTap: () => onPaymentChanged('CASH'),
                  ),
                  _FilterChip(
                    label: 'UPI',
                    dotColor: t.info,
                    selected: paymentFilter == 'UPI',
                    onTap: () => onPaymentChanged('UPI'),
                  ),
                  _FilterChip(
                    label: 'Card',
                    dotColor: t.warning,
                    selected: paymentFilter == 'CARD',
                    onTap: () => onPaymentChanged('CARD'),
                  ),
                ],
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final (key, label) in const [
                    ('ALL', 'All Orders'),
                    ('DINE_IN', 'Dine-In'),
                    ('TAKEAWAY', 'Takeaway'),
                  ])
                    _FilterChip(
                      label: label,
                      selected: orderTypeFilter == key,
                      onTap: () => onOrderTypeChanged(key),
                    ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTable(
    BillsTokens t,
    List<Bill> slice,
    DateFormat dateFmt,
    double availableWidth,
  ) {
    String sortArrow(BillSortColumn col) =>
        sortColumn == col ? (sortAsc ? ' ↑' : ' ↓') : '';
    final tableWidth = math.max(700.0, availableWidth);

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SizedBox(
        width: tableWidth,
        child: Table(
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          columnWidths: const {
            0: IntrinsicColumnWidth(),
            1: IntrinsicColumnWidth(),
            2: FlexColumnWidth(1.2),
            3: IntrinsicColumnWidth(),
            4: IntrinsicColumnWidth(),
            5: IntrinsicColumnWidth(),
            6: IntrinsicColumnWidth(),
            7: IntrinsicColumnWidth(),
          },
          children: [
            TableRow(
              decoration: BoxDecoration(
                color: t.soft,
                border: Border(bottom: BorderSide(color: t.border)),
              ),
              children: [
                _thSort(t, 'BILL #${sortArrow(BillSortColumn.billNo)}', () => onSort(BillSortColumn.billNo)),
                _thSort(t, 'DATE & TIME${sortArrow(BillSortColumn.time)}', () => onSort(BillSortColumn.time)),
                _thLabel(t, 'TABLE / COVER'),
                _thLabel(t, 'ITEMS'),
                _thLabel(t, 'PAYMENT'),
                _thLabel(t, 'STATUS'),
                _thSort(
                  t,
                  'TOTAL (₹)${sortArrow(BillSortColumn.amount)}',
                  () => onSort(BillSortColumn.amount),
                  alignRight: true,
                ),
                _thLabel(t, 'ACTIONS', alignRight: true),
              ],
            ),
            for (var i = 0; i < slice.length; i++)
              _buildTableRow(t, slice[i], dateFmt, isLast: i == slice.length - 1),
          ],
        ),
      ),
    );
  }

  TableRow _buildTableRow(
    BillsTokens t,
    Bill bill,
    DateFormat dateFmt, {
    required bool isLast,
  }) {
    final selected = bill.id == selectedBillId;
    final isVoid = bill.isCancelled;
    final itemCount = bill.items.fold<int>(0, (s, it) => s + it.qty.round());
    final hasTable = bill.tableName != null && bill.tableName!.isNotEmpty;

    Widget cell(Widget child, {Alignment alignment = Alignment.centerLeft}) {
      return TableRowInkWell(
        onTap: () => onSelectBill(bill),
        child: Container(
          alignment: alignment,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: child,
        ),
      );
    }

    return TableRow(
      decoration: BoxDecoration(
        color: selected ? t.tint : t.surface,
        border: Border(
          left: selected
              ? BorderSide(color: t.brand, width: 3)
              : BorderSide.none,
          bottom: isLast ? BorderSide.none : BorderSide(color: t.border),
        ),
      ),
      children: [
        cell(
          Opacity(
            opacity: isVoid ? 0.68 : 1,
            child: Text(
              '#${bill.billNumber ?? bill.id.substring(0, 8)}',
              style: t.mono(
                13,
                weight: FontWeight.w700,
                color: isVoid ? t.muted : t.ink,
              ).copyWith(
                decoration: isVoid ? TextDecoration.lineThrough : null,
              ),
            ),
          ),
        ),
        cell(
          Text(
            bill.createdAt != null ? dateFmt.format(bill.createdAt!.toLocal()) : '—',
            style: t.body(12.5, color: t.muted, tabular: true),
          ),
        ),
        cell(
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: hasTable ? t.soft : t.brandSoft,
              borderRadius: BorderRadius.circular(7),
            ),
            child: Text(
              billSourceLabel(bill),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.body(
                11.5,
                weight: FontWeight.w600,
                color: hasTable ? t.ink : t.brandInk,
              ),
            ),
          ),
        ),
        cell(
          Text(
            '$itemCount ${itemCount == 1 ? 'item' : 'items'}',
            style: t.body(12.5, color: t.muted, tabular: true),
          ),
        ),
        cell(PaymentModePill(mode: bill.paymentMode)),
        cell(BillStatusPill(bill: bill)),
        cell(
          Text(
            formatInr(bill.totalAmount, decimals: 2),
            style: t.body(
              13,
              weight: FontWeight.w700,
              color: isVoid ? t.muted : t.ink,
              tabular: true,
            ),
          ),
          alignment: Alignment.centerRight,
        ),
        Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _RowIconAction(
                icon: Icons.print_outlined,
                tooltip: 'Print Receipt',
                onTap: () => onPrintBill(bill),
              ),
              if (!isVoid && canEdit)
                _RowIconAction(
                  icon: Icons.edit_outlined,
                  tooltip: 'Edit Bill',
                  onTap: () => onEditBill(bill),
                ),
              if (!isVoid && canCancel)
                _RowIconAction(
                  icon: Icons.cancel_outlined,
                  tooltip: 'Cancel Bill',
                  isDanger: true,
                  onTap: () => onCancelBill(bill),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _thLabel(BillsTokens t, String label, {bool alignRight = false}) {
    return Container(
      alignment: alignRight ? Alignment.centerRight : Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Text(
        label,
        style: t.body(11, weight: FontWeight.w700, color: t.muted).copyWith(
          letterSpacing: 0.6,
        ),
      ),
    );
  }

  Widget _thSort(
    BillsTokens t,
    String label,
    VoidCallback onTap, {
    bool alignRight = false,
  }) {
    return InkWell(
      onTap: onTap,
      child: _thLabel(t, label, alignRight: alignRight),
    );
  }

  Widget _buildMobileCards(BillsTokens t, List<Bill> slice, DateFormat dateFmt) {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          for (var i = 0; i < slice.length; i++) ...[
            _MobileBillCard(
              bill: slice[i],
              selected: slice[i].id == selectedBillId,
              dateFmt: dateFmt,
              onTap: () => onSelectBill(slice[i]),
            ),
            if (i < slice.length - 1) const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }

  Widget _buildEmpty(BillsTokens t) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 20),
      child: Column(
        children: [
          Icon(Icons.receipt_long_outlined, size: 48, color: t.subtle),
          const SizedBox(height: 12),
          Text(
            'No matching bills found for the active filters.',
            textAlign: TextAlign.center,
            style: t.body(13.5, color: t.muted),
          ),
        ],
      ),
    );
  }

  Widget _buildPaginationFooter(
    BillsTokens t,
    int total,
    int start,
    int end,
    int safePage,
    int totalPages,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            total == 0 ? '0 bills' : 'Showing ${start + 1}–$end of $total bills',
            style: t.body(12, color: t.muted, tabular: true),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                height: 32,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: t.surface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: t.border),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<int>(
                    value: pageSize,
                    isDense: true,
                    style: t.body(12),
                    items: const [
                      DropdownMenuItem(value: 8, child: Text('8 / page')),
                      DropdownMenuItem(value: 12, child: Text('12 / page')),
                      DropdownMenuItem(value: 25, child: Text('25 / page')),
                    ],
                    onChanged: (v) {
                      if (v != null) onPageSizeChanged(v);
                    },
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: safePage > 1 ? () => onPageChanged(safePage - 1) : null,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 32),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  side: BorderSide(color: t.border),
                  foregroundColor: t.ink,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                ),
                child: Text('Prev', style: t.body(12, weight: FontWeight.w600)),
              ),
              const SizedBox(width: 6),
              OutlinedButton(
                onPressed:
                    safePage < totalPages ? () => onPageChanged(safePage + 1) : null,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 32),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  side: BorderSide(color: t.border),
                  foregroundColor: t.ink,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                ),
                child: Text('Next', style: t.body(12, weight: FontWeight.w600)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MobileBillCard extends StatelessWidget {
  const _MobileBillCard({
    required this.bill,
    required this.selected,
    required this.dateFmt,
    required this.onTap,
  });

  final Bill bill;
  final bool selected;
  final DateFormat dateFmt;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = BillsTokens.of(context);
    final isVoid = bill.isCancelled;
    final dateText =
        bill.createdAt != null ? dateFmt.format(bill.createdAt!.toLocal()) : '—';

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(15),
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: selected ? t.tint : t.surface,
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: selected ? t.brand : t.border),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          '#${bill.billNumber ?? bill.id.substring(0, 8)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.mono(
                            13.5,
                            weight: FontWeight.w700,
                            color: isVoid ? t.muted : t.ink,
                          ).copyWith(
                            decoration: isVoid ? TextDecoration.lineThrough : null,
                          ),
                        ),
                      ),
                      const SizedBox(width: 7),
                      BillStatusPill(bill: bill),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '$dateText · ${billSourceLabel(bill)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.body(12, color: t.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  formatInr(bill.totalAmount),
                  style: t.body(
                    15,
                    weight: FontWeight.w800,
                    color: isVoid ? t.muted : t.brand,
                    tabular: true,
                  ),
                ),
                const SizedBox(height: 4),
                PaymentModePill(mode: bill.paymentMode),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.dotColor,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color? dotColor;

  @override
  Widget build(BuildContext context) {
    final t = BillsTokens.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? t.ink : t.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: selected ? t.ink : t.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (dotColor != null) ...[
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
              ),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              style: t.body(
                12,
                weight: FontWeight.w600,
                color: selected ? t.surface : t.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RowIconAction extends StatelessWidget {
  const _RowIconAction({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.isDanger = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool isDanger;

  @override
  Widget build(BuildContext context) {
    final t = BillsTokens.of(context);
    return IconButton(
      icon: Icon(icon, size: 17, color: isDanger ? t.danger : t.muted),
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.all(6),
      constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
      onPressed: onTap,
    );
  }
}
