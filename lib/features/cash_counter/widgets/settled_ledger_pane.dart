import 'package:flutter/material.dart';

import '../../../models/models.dart';
import '../cash_counter_models.dart';
import '../cash_counter_style.dart';
import 'package:cafe/core/widgets/money_text.dart';

class SettledLedgerPane extends StatelessWidget {
  const SettledLedgerPane({
    super.key,
    required this.bills,
    required this.mergedTags,
    required this.compVoidTags,
    required this.takeawaysByBillId,
    required this.filterKind,
    required this.timeFilter,
    required this.searchQuery,
    required this.canReprint,
    required this.now,
    required this.onFilterKindChanged,
    required this.onTimeFilterChanged,
    required this.onReprintBill,
  });

  final List<Bill> bills;
  final Map<String, String> mergedTags;
  final Map<String, String> compVoidTags;
  final Map<String, TakeawayOrderTicket> takeawaysByBillId;
  final SettledFilterKind filterKind;
  final SettledTimeFilter timeFilter;
  final String searchQuery;
  final bool canReprint;
  final DateTime now;

  final ValueChanged<SettledFilterKind> onFilterKindChanged;
  final ValueChanged<SettledTimeFilter> onTimeFilterChanged;
  final ValueChanged<Bill> onReprintBill;

  List<Bill> _filtered() {
    final q = searchQuery.trim().toLowerCase();
    final cutoff = switch (timeFilter) {
      SettledTimeFilter.today => null,
      SettledTimeFilter.last30m => now.subtract(const Duration(minutes: 30)),
      SettledTimeFilter.last2h => now.subtract(const Duration(hours: 2)),
    };

    final list = bills.where((b) {
      final isPaidOrCancelled = b.status == 'paid' || b.status == 'cancelled';
      if (!isPaidOrCancelled) return false;
      final billedAt = b.createdAt ?? now;
      if (cutoff != null && billedAt.isBefore(cutoff)) return false;

      final isTakeaway =
          takeawaysByBillId.containsKey(b.id) ||
          b.tableName == null ||
          b.tableName!.isEmpty;
      final matchesKind = switch (filterKind) {
        SettledFilterKind.all => true,
        SettledFilterKind.dinein => !isTakeaway,
        SettledFilterKind.takeaway => isTakeaway,
        SettledFilterKind.cash => b.amountsByMode.containsKey('cash'),
        SettledFilterKind.upi => b.amountsByMode.containsKey('upi'),
        SettledFilterKind.card => b.amountsByMode.containsKey('card'),
      };
      if (!matchesKind) return false;

      if (q.isEmpty) return true;
      final tw = takeawaysByBillId[b.id];
      final mergeTag = mergedTags[b.id] ?? '';
      final hay = [
        b.billNumber ?? '',
        b.tableName ?? '',
        b.paymentMode,
        mergeTag,
        tw?.token ?? '',
        tw?.customerName ?? '',
        ...b.items.map((i) => i.itemName),
      ].join(' ').toLowerCase();
      return hay.contains(q);
    }).toList();

    list.sort((a, b) => (b.createdAt ?? now).compareTo(a.createdAt ?? now));
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final s = CashCounterStyle(context);
    final rows = _filtered();
    final totalCollected = rows
        .where((b) => b.status == 'paid')
        .fold<double>(0, (sum, b) => sum + b.totalAmount);

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        children: [
          _buildFiltersBar(s, count: rows.length, total: totalCollected),
          const SizedBox(height: 10),
          Expanded(
            child: rows.isEmpty
                ? Center(
                    child: Text(
                      'No settled bills match the current filter.',
                      style: s.body(13, color: s.muted),
                    ),
                  )
                : Container(
                    decoration: BoxDecoration(
                      color: s.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: s.border),
                    ),
                    child: Column(
                      children: [
                        _tableHeader(s),
                        Expanded(
                          child: ListView.separated(
                            itemCount: rows.length,
                            separatorBuilder: (_, _) =>
                                Divider(height: 1, color: s.border),
                            itemBuilder: (_, i) => _buildRow(s, rows[i]),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildFiltersBar(
    CashCounterStyle s, {
    required int count,
    required double total,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: s.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: s.border),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          _kindChip(s, SettledFilterKind.all, 'All'),
          _kindChip(s, SettledFilterKind.dinein, '🍽️ Tables'),
          _kindChip(s, SettledFilterKind.takeaway, '🛍️ Takeaway'),
          _kindChip(s, SettledFilterKind.cash, '💵 Cash'),
          _kindChip(s, SettledFilterKind.upi, '📱 UPI'),
          _kindChip(s, SettledFilterKind.card, '💳 Card'),
          Container(width: 1, height: 20, color: s.border),
          _timeChip(s, SettledTimeFilter.today, 'Today'),
          _timeChip(s, SettledTimeFilter.last30m, 'Last 30m'),
          _timeChip(s, SettledTimeFilter.last2h, 'Last 2h'),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: s.successBg,
              borderRadius: BorderRadius.circular(8),
            ),
            child: MoneyText(
              '$count bills · ${formatCounterRs(total)}',
              style: s.mono(11.5, weight: FontWeight.w800, color: s.success),
            ),
          ),
        ],
      ),
    );
  }

  Widget _kindChip(CashCounterStyle s, SettledFilterKind kind, String label) {
    final active = filterKind == kind;
    return InkWell(
      onTap: () => onFilterKindChanged(kind),
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: active ? s.ink : s.soft,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: s.body(
            11,
            weight: FontWeight.w700,
            color: active ? s.surface : s.ink,
          ),
        ),
      ),
    );
  }

  Widget _timeChip(CashCounterStyle s, SettledTimeFilter tf, String label) {
    final active = timeFilter == tf;
    return InkWell(
      onTap: () => onTimeFilterChanged(tf),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: active ? s.brandSoft : s.soft,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: active ? CashCounterStyle.brand : s.border),
        ),
        child: Text(
          label,
          style: s.body(
            11,
            weight: FontWeight.w700,
            color: active ? s.brandInk : s.muted,
          ),
        ),
      ),
    );
  }

  Widget _tableHeader(CashCounterStyle s) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: s.soft,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(11)),
        border: Border(bottom: BorderSide(color: s.border)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 140,
            child: Text(
              'BILL #',
              style: s.body(10.5, weight: FontWeight.w800, color: s.muted),
            ),
          ),
          SizedBox(
            width: 108,
            child: Text(
              'TYPE',
              style: s.body(10.5, weight: FontWeight.w800, color: s.muted),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              'TABLE / COVER / TOKEN',
              style: s.body(10.5, weight: FontWeight.w800, color: s.muted),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              'ITEMS',
              style: s.body(10.5, weight: FontWeight.w800, color: s.muted),
            ),
          ),
          SizedBox(
            width: 72,
            child: Text(
              'MODE',
              style: s.body(10.5, weight: FontWeight.w800, color: s.muted),
            ),
          ),
          SizedBox(
            width: 80,
            child: Text(
              'TIME',
              style: s.body(10.5, weight: FontWeight.w800, color: s.muted),
            ),
          ),
          SizedBox(
            width: 82,
            child: Text(
              'AMOUNT',
              textAlign: TextAlign.right,
              style: s.body(10.5, weight: FontWeight.w800, color: s.muted),
            ),
          ),
          const SizedBox(width: 82),
        ],
      ),
    );
  }

  Widget _buildRow(CashCounterStyle s, Bill bill) {
    final isTakeaway =
        takeawaysByBillId.containsKey(bill.id) ||
        bill.tableName == null ||
        bill.tableName!.isEmpty;
    final isVoid =
        bill.status == 'cancelled' || compVoidTags[bill.id] == 'VOID';
    final isComp = compVoidTags[bill.id] == 'COMP';
    final mergeLabel = mergedTags[bill.id];
    final tw = takeawaysByBillId[bill.id];

    final targetLabel = isTakeaway
        ? '${tw?.token ?? 'TW'} · ${tw?.customerName.isNotEmpty == true ? tw!.customerName : 'Walk-in'}'
        : mergeLabel ??
              (bill.tableName?.isNotEmpty == true ? bill.tableName! : 'Table');

    final itemsText = bill.items.isNotEmpty
        ? bill.items.map((i) => '${i.qty}× ${i.itemName}').join(', ')
        : tw != null
        ? tw.items.map((i) => '${i.qty}× ${i.name}').join(', ')
        : '—';

    return Opacity(
      opacity: isVoid ? 0.65 : 1.0,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            SizedBox(
              width: 140,
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      bill.billNumber ?? bill.id.substring(0, 6),
                      style: s.mono(11.5, weight: FontWeight.w800),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (mergeLabel != null) ...[
                    const SizedBox(width: 4),
                    CounterPillBadge(
                      label: 'MERGED',
                      bg: s.purpleBg,
                      fg: s.purpleInk,
                      fontSize: 9,
                    ),
                  ] else if (isVoid) ...[
                    const SizedBox(width: 4),
                    CounterPillBadge(
                      label: 'VOID',
                      bg: s.dangerBg,
                      fg: s.danger,
                      fontSize: 9,
                    ),
                  ] else if (isComp) ...[
                    const SizedBox(width: 4),
                    CounterPillBadge(
                      label: 'COMP',
                      bg: s.tealBg,
                      fg: s.tealInk,
                      fontSize: 9,
                    ),
                  ],
                ],
              ),
            ),
            SizedBox(
              width: 108,
              child: Align(
                alignment: Alignment.centerLeft,
                child: CounterPillBadge(
                  label: isTakeaway ? '🛍 Takeaway' : '🍽 Dine-In',
                  bg: isTakeaway ? s.tealBg : s.brandSoft,
                  fg: isTakeaway ? s.tealInk : s.brandInk,
                  fontSize: 10,
                ),
              ),
            ),
            Expanded(
              flex: 2,
              child: Text(
                targetLabel,
                style: s.body(11.5, weight: FontWeight.w700),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Expanded(
              flex: 3,
              child: Text(
                itemsText,
                style: s.body(11, color: s.muted),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            SizedBox(
              width: 72,
              child: Text(
                bill.paymentMode.toUpperCase(),
                style: s.body(10.5, weight: FontWeight.w700, color: s.muted),
              ),
            ),
            SizedBox(
              width: 80,
              child: Text(
                formatCounterClock(bill.createdAt ?? now),
                style: s.body(11, color: s.muted),
              ),
            ),
            SizedBox(
              width: 82,
              child: MoneyText(
                isVoid || isComp ? '₹0' : formatCounterRs(bill.totalAmount),
                textAlign: TextAlign.right,
                style: s.mono(
                  12,
                  weight: FontWeight.w800,
                  color: isVoid ? s.danger : s.ink,
                ),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 72,
              child: canReprint && !isVoid
                  ? OutlinedButton(
                      onPressed: () => onReprintBill(bill),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 28),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        side: BorderSide(color: s.border),
                      ),
                      child: Text(
                        '👁 Print',
                        style: s.body(10.5, weight: FontWeight.w700),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }
}
