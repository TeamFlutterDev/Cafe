import 'package:flutter/material.dart';

import '../../../models/models.dart';
import '../cash_counter_models.dart';
import '../cash_counter_style.dart';
import 'package:cafe/core/widgets/money_text.dart';

class TableBillsPane extends StatelessWidget {
  const TableBillsPane({
    super.key,
    required this.waitingBills,
    required this.runningBills,
    required this.filter,
    required this.sort,
    required this.waiterFilter,
    required this.searchQuery,
    required this.selectedBillKey,
    required this.selectedSingleCoverId,
    required this.mergeKeys,
    required this.cozyCards,
    required this.canMerge,
    required this.canPullRunning,
    required this.now,
    required this.onFilterChanged,
    required this.onSortChanged,
    required this.onWaiterFilterChanged,
    required this.onSelectBill,
    required this.onSelectRunningCover,
    required this.onToggleCoverMerge,
    required this.onToggleWholeTableMerge,
    required this.onClearMerge,
    required this.onPullRunning,
    required this.onOpenRunningInPanel,
  });

  final List<CounterTableBill> waitingBills;
  final List<CounterTableBill> runningBills;
  final CounterTableFilter filter;
  final CounterTableSort sort;
  final String waiterFilter;
  final String searchQuery;
  final String? selectedBillKey;
  final String? selectedSingleCoverId;
  final Set<String> mergeKeys; // "sessionId:coverId"
  final bool cozyCards;
  final bool canMerge;
  final bool canPullRunning;
  final DateTime now;

  final ValueChanged<CounterTableFilter> onFilterChanged;
  final ValueChanged<CounterTableSort> onSortChanged;
  final ValueChanged<String> onWaiterFilterChanged;
  final ValueChanged<CounterTableBill> onSelectBill;
  final void Function(CounterTableBill bill, CounterCoverEntry cover)
  onSelectRunningCover;
  final void Function(CounterTableBill bill, CounterCoverEntry cover)
  onToggleCoverMerge;
  final ValueChanged<CounterTableBill> onToggleWholeTableMerge;
  final VoidCallback onClearMerge;
  final void Function(CounterTableBill bill, {required bool printPreBill})
  onPullRunning;
  final ValueChanged<CounterTableBill> onOpenRunningInPanel;

  @override
  Widget build(BuildContext context) {
    final s = CashCounterStyle(context);
    final isRunning = filter == CounterTableFilter.running;

    final readyCnt = waitingBills
        .where((b) => !b.isHeld && b.allKotsDone)
        .length;
    final cookCnt = waitingBills
        .where((b) => !b.isHeld && !b.allKotsDone)
        .length;
    final lateCnt = waitingBills
        .where((b) => !b.isHeld && b.elapsedMinutes(now) >= 15)
        .length;
    final heldCnt = waitingBills.where((b) => b.isHeld).length;

    final waiters = {
      for (final b in [...waitingBills, ...runningBills]) b.waiterName,
    }.toList()..sort();

    final q = searchQuery.trim().toLowerCase();
    final runningHits = (!isRunning && q.isNotEmpty)
        ? runningBills
              .where(
                (b) =>
                    b.table.displayTableName.toLowerCase().contains(q) ||
                    b.table.tableNumber.toLowerCase().contains(q) ||
                    b.waiterName.toLowerCase().contains(q) ||
                    b.billNo.toLowerCase().contains(q),
              )
              .toList()
        : const <CounterTableBill>[];

    final source = isRunning ? runningBills : waitingBills;
    final filtered =
        source.where((b) {
          if (!isRunning) {
            switch (filter) {
              case CounterTableFilter.kotReady:
                if (b.isHeld || !b.allKotsDone) return false;
              case CounterTableFilter.cooking:
                if (b.isHeld || b.allKotsDone) return false;
              case CounterTableFilter.late15:
                if (b.isHeld || b.elapsedMinutes(now) < 15) return false;
              case CounterTableFilter.held:
                if (!b.isHeld) return false;
              case CounterTableFilter.all:
              case CounterTableFilter.running:
                break;
            }
          }
          if (waiterFilter != 'all' && b.waiterName != waiterFilter)
            return false;
          if (q.isNotEmpty) {
            final hay =
                '${b.table.displayTableName} ${b.table.tableNumber} ${b.billNo} ${b.waiterName}'
                    .toLowerCase();
            if (!hay.contains(q)) return false;
          }
          return true;
        }).toList()..sort((a, b) {
          switch (sort) {
            case CounterTableSort.oldest:
              return b.elapsedMinutes(now).compareTo(a.elapsedMinutes(now));
            case CounterTableSort.newest:
              return a.elapsedMinutes(now).compareTo(b.elapsedMinutes(now));
            case CounterTableSort.tableNo:
              return compareCafeTablesByOrder(a.table, b.table);
          }
        });

    // Merging needs at least two unpaid covers waiting, on any table.
    final showMerge =
        canMerge &&
        waitingBills.fold<int>(0, (n, b) => n + b.unpaidCovers.length) >= 2;

    final mergeLabels = <String>[];
    for (final b in waitingBills) {
      for (final c in b.unpaidCovers) {
        if (mergeKeys.contains('${b.sessionId}:${c.cover.id}')) {
          mergeLabels.add(
            (b.covers.length > 1 || b.isPartialCover)
                ? '${b.table.displayTableName}·${c.shortLabel}'
                : b.table.displayTableName,
          );
        }
      }
    }

    return Container(
      decoration: BoxDecoration(
        color: s.bg,
        border: Border(right: BorderSide(color: s.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Toolbar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: s.surface,
              border: Border(bottom: BorderSide(color: s.border)),
            ),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _FilterChip(
                  label: 'All (${waitingBills.length})',
                  selected: filter == CounterTableFilter.all,
                  onTap: () => onFilterChanged(CounterTableFilter.all),
                ),
                _FilterChip(
                  label: '✓ KOT Ready ($readyCnt)',
                  selected: filter == CounterTableFilter.kotReady,
                  onTap: () => onFilterChanged(CounterTableFilter.kotReady),
                ),
                _FilterChip(
                  label: '🍳 Cooking ($cookCnt)',
                  selected: filter == CounterTableFilter.cooking,
                  onTap: () => onFilterChanged(CounterTableFilter.cooking),
                ),
                _FilterChip(
                  label: '🔥 15m+ ($lateCnt)',
                  selected: filter == CounterTableFilter.late15,
                  onTap: () => onFilterChanged(CounterTableFilter.late15),
                ),
                _FilterChip(
                  label: '⏸ Hold ($heldCnt)',
                  selected: filter == CounterTableFilter.held,
                  onTap: () => onFilterChanged(CounterTableFilter.held),
                ),
                _ToolbarDropdown<CounterTableSort>(
                  value: sort,
                  items: const [
                    DropdownMenuItem(
                      value: CounterTableSort.oldest,
                      child: Text('🕒 Oldest First'),
                    ),
                    DropdownMenuItem(
                      value: CounterTableSort.newest,
                      child: Text('🕒 Newest First'),
                    ),
                    DropdownMenuItem(
                      value: CounterTableSort.tableNo,
                      child: Text('🔢 Table #'),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) onSortChanged(v);
                  },
                ),
                _ToolbarDropdown<String>(
                  value: waiters.contains(waiterFilter) ? waiterFilter : 'all',
                  items: [
                    const DropdownMenuItem(
                      value: 'all',
                      child: Text('All Waiters'),
                    ),
                    for (final w in waiters)
                      DropdownMenuItem(value: w, child: Text(w)),
                  ],
                  onChanged: (v) {
                    if (v != null) onWaiterFilterChanged(v);
                  },
                ),
                if (showMerge && mergeKeys.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: s.purpleBg,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          mergeKeys.length >= 2
                              ? '🔗 Merging ${mergeKeys.length}: ${mergeLabels.join(' + ')}'
                              : '1 selected (${mergeLabels.isEmpty ? '' : mergeLabels.first}) — pick 1+ more',
                          style: s.body(
                            11,
                            weight: FontWeight.w800,
                            color: s.purpleInk,
                          ),
                        ),
                        const SizedBox(width: 6),
                        InkWell(
                          onTap: onClearMerge,
                          borderRadius: BorderRadius.circular(999),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: s.surface,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              'Clear',
                              style: s.body(10.5, weight: FontWeight.w700),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (canPullRunning)
                  InkWell(
                    onTap: () => onFilterChanged(
                      isRunning
                          ? CounterTableFilter.all
                          : CounterTableFilter.running,
                    ),
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: isRunning ? CashCounterStyle.brand : s.brandSoft,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: CashCounterStyle.brand,
                          width: 1.5,
                        ),
                      ),
                      child: Text(
                        '🔥 Running (${runningBills.length})',
                        style: s.body(
                          11.5,
                          weight: FontWeight.w800,
                          color: isRunning ? Colors.white : s.brandInk,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),

          // Main Content Area
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                if (isRunning)
                  _RunningHeaderBanner(
                    waitingCount: waitingBills.length,
                    onBack: () => onFilterChanged(CounterTableFilter.all),
                  )
                else
                  for (final r in runningHits) ...[
                    _RunningHitBanner(
                      bill: r,
                      onPrintQueue: () => onPullRunning(r, printPreBill: true),
                      onOpenPanel: () => onOpenRunningInPanel(r),
                    ),
                    const SizedBox(height: 8),
                  ],
                if (isRunning) const SizedBox(height: 10),
                if (filtered.isEmpty && runningHits.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 64),
                    child: Center(
                      child: Column(
                        children: [
                          Icon(
                            Icons.table_restaurant_rounded,
                            size: 36,
                            color: s.subtle,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            isRunning
                                ? 'No running tables right now'
                                : 'No matching waiting table bills',
                            style: s.body(13, color: s.muted),
                          ),
                        ],
                      ),
                    ),
                  )
                else if (filtered.isNotEmpty)
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: cozyCards ? 280 : 235,
                      mainAxisExtent: _cardHeight(filtered),
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                    ),
                    itemCount: filtered.length,
                    itemBuilder: (_, i) {
                      final b = filtered[i];
                      final unpaid = b.unpaidCovers;
                      final anyMerged =
                          !isRunning &&
                          unpaid.any(
                            (c) => mergeKeys.contains(
                              '${b.sessionId}:${c.cover.id}',
                            ),
                          );
                      final allMerged =
                          !isRunning &&
                          unpaid.isNotEmpty &&
                          unpaid.every(
                            (c) => mergeKeys.contains(
                              '${b.sessionId}:${c.cover.id}',
                            ),
                          );
                      final isSel = mergeKeys.length >= 2
                          ? anyMerged
                          : b.key == selectedBillKey;
                      return _TableBillCard(
                        bill: b,
                        isRunningView: isRunning,
                        isSelected: isSel,
                        anyMerged: anyMerged,
                        allMerged: allMerged,
                        mergeKeys: mergeKeys,
                        selectedSingleCoverId: selectedSingleCoverId,
                        canMerge: showMerge,
                        now: now,
                        onTapCard: () => onSelectBill(b),
                        onToggleWholeMerge: () => onToggleWholeTableMerge(b),
                        onToggleCoverMerge: (c) => onToggleCoverMerge(b, c),
                        onSelectRunningCover: (c) => onSelectRunningCover(b, c),
                      );
                    },
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  double _cardHeight(List<CounterTableBill> bills) {
    final hasMulti = bills.any((b) => b.covers.length > 1);
    if (cozyCards) return hasMulti ? 156 : 124;
    return hasMulti ? 142 : 114;
  }
}

class _TableBillCard extends StatelessWidget {
  const _TableBillCard({
    required this.bill,
    required this.isRunningView,
    required this.isSelected,
    required this.anyMerged,
    required this.allMerged,
    required this.mergeKeys,
    required this.selectedSingleCoverId,
    required this.canMerge,
    required this.now,
    required this.onTapCard,
    required this.onToggleWholeMerge,
    required this.onToggleCoverMerge,
    required this.onSelectRunningCover,
  });

  final CounterTableBill bill;
  final bool isRunningView;
  final bool isSelected;
  final bool anyMerged;
  final bool allMerged;
  final Set<String> mergeKeys;
  final String? selectedSingleCoverId;
  final bool canMerge;
  final DateTime now;
  final VoidCallback onTapCard;
  final VoidCallback onToggleWholeMerge;
  final ValueChanged<CounterCoverEntry> onToggleCoverMerge;
  final ValueChanged<CounterCoverEntry> onSelectRunningCover;

  @override
  Widget build(BuildContext context) {
    final s = CashCounterStyle(context);
    final isMulti = bill.covers.length > 1;
    final mins = bill.elapsedMinutes(now);

    Color bg = s.surface;
    Color border = s.border;
    double borderW = 1.5;
    if (anyMerged) {
      bg = s.purpleBg;
      border = CashCounterStyle.purple;
      borderW = 2;
    } else if (isSelected) {
      bg = s.tint;
      border = CashCounterStyle.brand;
      borderW = 2;
    } else if (isRunningView) {
      bg = s.card;
      border = CashCounterStyle.brand.withValues(alpha: 0.55);
    }

    return Opacity(
      opacity: bill.isHeld ? 0.78 : 1,
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(13),
          side: BorderSide(color: border, width: borderW),
        ),
        child: InkWell(
          onTap: onTapCard,
          borderRadius: BorderRadius.circular(13),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Row 1: Table # + Amount + Merge / RUNNING
                Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              bill.table.displayTableName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: s.head(17.5),
                            ),
                          ),
                          if (bill.table.isMerged) ...[
                            const SizedBox(width: 5),
                            CounterPillBadge(
                              label: '🔗 Merged',
                              bg: s.purpleBg,
                              fg: s.purpleInk,
                              fontSize: 9.5,
                            ),
                          ],
                          if (bill.isPartialCover &&
                              bill.covers.isNotEmpty) ...[
                            const SizedBox(width: 5),
                            CounterPillBadge(
                              label: bill.covers.first.shortLabel,
                              bg: s.purpleBg,
                              fg: s.purpleInk,
                              fontSize: 9.5,
                            ),
                          ],
                        ],
                      ),
                    ),
                    MoneyText(formatCounterRs(bill.unpaidTotal), style: s.mono(15)),
                    const SizedBox(width: 6),
                    if (isRunningView)
                      CounterPillBadge(
                        label: 'RUNNING',
                        bg: s.brandSoft,
                        fg: s.brandInk,
                        fontSize: 9.5,
                      )
                    else if (canMerge)
                      InkWell(
                        onTap: onToggleWholeMerge,
                        borderRadius: BorderRadius.circular(7),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: allMerged ? CashCounterStyle.purple : s.soft,
                            borderRadius: BorderRadius.circular(7),
                            border: Border.all(
                              color: allMerged
                                  ? CashCounterStyle.purple
                                  : s.borderStrong,
                              width: 1.2,
                            ),
                          ),
                          child: Text(
                            allMerged
                                ? '☑ Merged'
                                : (isMulti ? '☐ Merge All' : '☐ Merge'),
                            style: s.body(
                              10.5,
                              weight: FontWeight.w800,
                              color: allMerged ? Colors.white : s.ink,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),

                // Row 2: Waiter + Bill # / Clock + Print Count + Time Pill
                Row(
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: bill.waiterColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        '${bill.waiterName} · ${isRunningView ? formatCounterClock(bill.startedAt) : bill.billNo}${bill.preBillPrintCount > 0 ? ' · 🖨${bill.preBillPrintCount}×' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: s.body(11, color: s.muted),
                      ),
                    ),
                    const SizedBox(width: 4),
                    _TimeBadge(minsAgo: mins, held: bill.isHeld),
                  ],
                ),

                // Row 3 (multi-cover only): Cover chips
                if (isMulti)
                  SizedBox(
                    height: 24,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: bill.covers.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 4),
                      itemBuilder: (_, idx) {
                        final c = bill.covers[idx];
                        if (c.paid) {
                          return CounterPillBadge(
                            label: '✓ ${c.shortLabel}',
                            bg: s.successBg,
                            fg: s.success,
                            fontSize: 10,
                          );
                        }
                        final picked =
                            !isRunningView &&
                            mergeKeys.contains(
                              '${bill.sessionId}:${c.cover.id}',
                            );
                        final runSel =
                            isRunningView &&
                            isSelected &&
                            selectedSingleCoverId == c.cover.id;
                        final active = picked || runSel;
                        return InkWell(
                          onTap: () {
                            if (isRunningView) {
                              onSelectRunningCover(c);
                            } else if (canMerge) {
                              onToggleCoverMerge(c);
                            }
                          },
                          borderRadius: BorderRadius.circular(7),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: active ? CashCounterStyle.purple : s.soft,
                              borderRadius: BorderRadius.circular(7),
                              border: Border.all(
                                color: active
                                    ? CashCounterStyle.purple
                                    : s.borderStrong,
                              ),
                            ),
                            child: MoneyText(
                              '${isRunningView || !canMerge ? '' : (picked ? '☑ ' : '☐ ')}${c.shortLabel} · ${formatCounterRs(c.total)}',
                              style: s.body(
                                10.5,
                                weight: FontWeight.w700,
                                color: active ? Colors.white : s.ink,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),

                // Row 4: KOT status pills
                SizedBox(
                  height: 20,
                  child: bill.kots.isEmpty
                      ? Text(
                          'No KOT tickets',
                          style: s.body(10, color: s.subtle),
                        )
                      : ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: bill.kots.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 4),
                          itemBuilder: (_, idx) =>
                              _KotMiniPill(kot: bill.kots[idx]),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TimeBadge extends StatelessWidget {
  const _TimeBadge({required this.minsAgo, required this.held});
  final int minsAgo;
  final bool held;

  @override
  Widget build(BuildContext context) {
    final s = CashCounterStyle(context);
    if (held) {
      return CounterPillBadge(
        label: '⏸ Hold · ${minsAgo}m',
        bg: s.soft,
        fg: s.muted,
        fontSize: 10,
      );
    }
    final isLate = minsAgo >= 15;
    final isWarn = minsAgo >= 10 && !isLate;
    return CounterPillBadge(
      label: '${isLate ? '🔥' : '🕒'} ${minsAgo}m',
      bg: isLate ? s.dangerBg : (isWarn ? s.warningBg : s.soft),
      fg: isLate ? s.danger : (isWarn ? s.warning : s.muted),
      fontSize: 10,
    );
  }
}

class _KotMiniPill extends StatelessWidget {
  const _KotMiniPill({required this.kot});
  final KotMaster kot;

  @override
  Widget build(BuildContext context) {
    final s = CashCounterStyle(context);
    if (kot.status == KotStatus.done) {
      return CounterPillBadge(
        label: '✓ ${kot.kotNumber}',
        bg: s.successBg,
        fg: s.success,
        fontSize: 9.5,
      );
    }
    if (kot.status == KotStatus.inProgress) {
      return CounterPillBadge(
        label: kot.kotNumber,
        bg: s.infoBg,
        fg: s.info,
        dotColor: s.info,
        fontSize: 9.5,
      );
    }
    return CounterPillBadge(
      label: '⏳ ${kot.kotNumber}',
      bg: s.warningBg,
      fg: s.warning,
      fontSize: 9.5,
    );
  }
}

class _RunningHeaderBanner extends StatelessWidget {
  const _RunningHeaderBanner({
    required this.waitingCount,
    required this.onBack,
  });

  final int waitingCount;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final s = CashCounterStyle(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: s.brandSoft,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: CashCounterStyle.brand, width: 1.5),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '🔥 Running Tables (No Bill Requested Yet): Click any table or cover card to preview, print Pre-Bill for waiter, or settle right here.',
              style: s.body(12, weight: FontWeight.w700, color: s.brandInk),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            onPressed: onBack,
            style: OutlinedButton.styleFrom(
              backgroundColor: s.surface,
              foregroundColor: s.ink,
              side: BorderSide(color: s.borderStrong),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: Size.zero,
            ),
            child: Text(
              '← Back to Waiting ($waitingCount)',
              style: s.body(11.5, weight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _RunningHitBanner extends StatelessWidget {
  const _RunningHitBanner({
    required this.bill,
    required this.onPrintQueue,
    required this.onOpenPanel,
  });

  final CounterTableBill bill;
  final VoidCallback onPrintQueue;
  final VoidCallback onOpenPanel;

  @override
  Widget build(BuildContext context) {
    final s = CashCounterStyle(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: s.brandSoft,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: CashCounterStyle.brand, width: 1.5),
      ),
      child: Row(
        children: [
          Expanded(
            child: MoneyText(
              '🔥 Running Table ${bill.table.displayTableName} · ${bill.waiterName} · ${formatCounterRs(bill.unpaidTotal)} · Waiter has not sent bill yet',
              style: s.body(12, weight: FontWeight.w700, color: s.brandInk),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: onPrintQueue,
            style: FilledButton.styleFrom(
              backgroundColor: CashCounterStyle.brand,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: Size.zero,
            ),
            child: Text(
              '🖨 Print Bill & Queue',
              style: s.body(11.5, weight: FontWeight.w700, color: Colors.white),
            ),
          ),
          const SizedBox(width: 6),
          FilledButton(
            onPressed: onOpenPanel,
            style: FilledButton.styleFrom(
              backgroundColor: s.success,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: Size.zero,
            ),
            child: Text(
              'Open in Panel ➜',
              style: s.body(11.5, weight: FontWeight.w700, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = CashCounterStyle(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? s.ink : s.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: selected ? s.ink : s.border),
        ),
        child: Text(
          label,
          style: s.body(
            11.5,
            weight: FontWeight.w700,
            color: selected ? s.surface : s.muted,
          ),
        ),
      ),
    );
  }
}

class _ToolbarDropdown<T> extends StatelessWidget {
  const _ToolbarDropdown({
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) {
    final s = CashCounterStyle(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9),
      decoration: BoxDecoration(
        color: s.surface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: s.borderStrong),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          items: items,
          onChanged: onChanged,
          isDense: true,
          style: s.body(11.5, weight: FontWeight.w700),
          dropdownColor: s.surface,
        ),
      ),
    );
  }
}
