import 'package:flutter/material.dart';

import '../../../models/models.dart';
import '../cash_counter_models.dart';
import '../cash_counter_style.dart';
import 'package:cafe/core/widgets/money_text.dart';

class TakeawayBoardPane extends StatelessWidget {
  const TakeawayBoardPane({
    super.key,
    required this.tickets,
    required this.kotsByNumber,
    required this.viewMode,
    required this.sort,
    required this.searchQuery,
    required this.canCreate,
    required this.canPackHandover,
    required this.canReprint,
    required this.now,
    required this.onViewModeChanged,
    required this.onSortChanged,
    required this.onNewTakeaway,
    required this.onAdvanceStage,
    required this.onViewSlip,
  });

  final List<TakeawayOrderTicket> tickets;
  final Map<String, KotMaster> kotsByNumber;
  final TakeawayViewMode viewMode;
  final TakeawaySort sort;
  final String searchQuery;
  final bool canCreate;
  final bool canPackHandover;
  final bool canReprint;
  final DateTime now;

  final ValueChanged<TakeawayViewMode> onViewModeChanged;
  final ValueChanged<TakeawaySort> onSortChanged;
  final VoidCallback onNewTakeaway;
  final void Function(TakeawayOrderTicket ticket, TakeawayPackStage nextStage)
  onAdvanceStage;
  final ValueChanged<TakeawayOrderTicket> onViewSlip;

  TakeawayPackStage _effectiveStage(TakeawayOrderTicket t) {
    if (t.stage == TakeawayPackStage.packed ||
        t.stage == TakeawayPackStage.handedOver) {
      return t.stage;
    }
    final kot = kotsByNumber[t.kotNumber];
    if (kot != null && kot.status == KotStatus.done) {
      return TakeawayPackStage.readyToPack;
    }
    return t.stage;
  }

  List<TakeawayOrderTicket> _filteredAndSorted() {
    final q = searchQuery.trim().toLowerCase();
    final out = tickets.where((t) {
      if (q.isEmpty) return true;
      final hay = [
        t.token,
        t.billNumber,
        t.customerName,
        t.customerPhone,
        t.kotNumber,
        ...t.items.map((i) => i.name),
      ].join(' ').toLowerCase();
      return hay.contains(q);
    }).toList();

    out.sort(
      (a, b) => sort == TakeawaySort.oldest
          ? a.createdAt.compareTo(b.createdAt)
          : b.createdAt.compareTo(a.createdAt),
    );
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final s = CashCounterStyle(context);
    final list = _filteredAndSorted();

    final pending = <TakeawayOrderTicket>[];
    final readyToPack = <TakeawayOrderTicket>[];
    final packed = <TakeawayOrderTicket>[];
    final handedOver = <TakeawayOrderTicket>[];

    for (final t in list) {
      switch (_effectiveStage(t)) {
        case TakeawayPackStage.pending:
          pending.add(t);
        case TakeawayPackStage.readyToPack:
          readyToPack.add(t);
        case TakeawayPackStage.packed:
          packed.add(t);
        case TakeawayPackStage.handedOver:
          handedOver.add(t);
      }
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        children: [
          _buildToolbar(
            s,
            pendingCount: pending.length,
            readyCount: readyToPack.length,
            packedCount: packed.length,
            handedCount: handedOver.length,
          ),
          const SizedBox(height: 10),
          Expanded(
            child: switch (viewMode) {
              TakeawayViewMode.grouped => _buildGroupedBoard(
                s,
                pending: pending,
                readyToPack: readyToPack,
                packed: packed,
                handedOver: handedOver,
              ),
              TakeawayViewMode.cards => _buildAllCardsGrid(s, list),
              TakeawayViewMode.dense => _buildDenseTable(s, list),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildToolbar(
    CashCounterStyle s, {
    required int pendingCount,
    required int readyCount,
    required int packedCount,
    required int handedCount,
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
          FilledButton.icon(
            onPressed: canCreate ? onNewTakeaway : null,
            style: FilledButton.styleFrom(
              backgroundColor: CashCounterStyle.brand,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(9),
              ),
              textStyle: s.body(12, weight: FontWeight.w700),
            ),
            icon: const Icon(Icons.local_mall_rounded, size: 15),
            label: const Text('New Takeaway (F2)'),
          ),
          _ViewSeg(s: s, viewMode: viewMode, onChanged: onViewModeChanged),
          _SortDropdown(s: s, sort: sort, onChanged: onSortChanged),
          CounterPillBadge(
            label: 'Cooking: $pendingCount',
            bg: s.infoBg,
            fg: s.info,
          ),
          CounterPillBadge(
            label: 'To Pack: $readyCount',
            bg: s.warningBg,
            fg: s.warning,
          ),
          CounterPillBadge(
            label: 'Pickup: $packedCount',
            bg: s.successBg,
            fg: s.success,
          ),
          if (handedCount > 0)
            CounterPillBadge(
              label: 'Handed: $handedCount',
              bg: s.soft,
              fg: s.muted,
            ),
        ],
      ),
    );
  }

  Widget _buildGroupedBoard(
    CashCounterStyle s, {
    required List<TakeawayOrderTicket> pending,
    required List<TakeawayOrderTicket> readyToPack,
    required List<TakeawayOrderTicket> packed,
    required List<TakeawayOrderTicket> handedOver,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 820) {
          return ListView(
            children: [
              _StageSectionList(
                s: s,
                title: '1. Cooking (Paid ✓)',
                accent: s.info,
                bg: s.infoBg,
                tickets: pending,
                childBuilder: (t) => _TakeawayTokenCard(
                  s: s,
                  ticket: t,
                  effectiveStage: _effectiveStage(t),
                  kot: kotsByNumber[t.kotNumber],
                  now: now,
                  canPackHandover: canPackHandover,
                  canReprint: canReprint,
                  onAdvanceStage: onAdvanceStage,
                  onViewSlip: onViewSlip,
                ),
              ),
              const SizedBox(height: 10),
              _StageSectionList(
                s: s,
                title: '2. Ready to Pack',
                accent: s.warning,
                bg: s.warningBg,
                tickets: readyToPack,
                childBuilder: (t) => _TakeawayTokenCard(
                  s: s,
                  ticket: t,
                  effectiveStage: _effectiveStage(t),
                  kot: kotsByNumber[t.kotNumber],
                  now: now,
                  canPackHandover: canPackHandover,
                  canReprint: canReprint,
                  onAdvanceStage: onAdvanceStage,
                  onViewSlip: onViewSlip,
                ),
              ),
              const SizedBox(height: 10),
              _StageSectionList(
                s: s,
                title: '3. Packed · Pickup Ready',
                accent: s.success,
                bg: s.successBg,
                tickets: packed,
                childBuilder: (t) => _TakeawayTokenCard(
                  s: s,
                  ticket: t,
                  effectiveStage: _effectiveStage(t),
                  kot: kotsByNumber[t.kotNumber],
                  now: now,
                  canPackHandover: canPackHandover,
                  canReprint: canReprint,
                  onAdvanceStage: onAdvanceStage,
                  onViewSlip: onViewSlip,
                ),
              ),
            ],
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: _StageColumn(
                s: s,
                icon: '🔥',
                title: '1. Cooking (Paid ✓)',
                accent: s.info,
                bg: s.infoBg,
                emptyLabel: 'No takeaways in kitchen',
                tickets: pending,
                cardBuilder: (t) => _TakeawayTokenCard(
                  s: s,
                  ticket: t,
                  effectiveStage: _effectiveStage(t),
                  kot: kotsByNumber[t.kotNumber],
                  now: now,
                  canPackHandover: canPackHandover,
                  canReprint: canReprint,
                  onAdvanceStage: onAdvanceStage,
                  onViewSlip: onViewSlip,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _StageColumn(
                s: s,
                icon: '📦',
                title: '2. Ready to Pack',
                accent: s.warning,
                bg: s.warningBg,
                emptyLabel: 'Nothing waiting to pack',
                tickets: readyToPack,
                cardBuilder: (t) => _TakeawayTokenCard(
                  s: s,
                  ticket: t,
                  effectiveStage: _effectiveStage(t),
                  kot: kotsByNumber[t.kotNumber],
                  now: now,
                  canPackHandover: canPackHandover,
                  canReprint: canReprint,
                  onAdvanceStage: onAdvanceStage,
                  onViewSlip: onViewSlip,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _StageColumn(
                s: s,
                icon: '🛍️',
                title: '3. Packed · Pickup Ready',
                accent: s.success,
                bg: s.successBg,
                emptyLabel: 'No parcels waiting pickup',
                tickets: packed,
                footerExtra: handedOver.isEmpty
                    ? null
                    : Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          '${handedOver.length} handed over today (switch to All Cards or List to view)',
                          style: s.body(11, color: s.muted),
                          textAlign: TextAlign.center,
                        ),
                      ),
                cardBuilder: (t) => _TakeawayTokenCard(
                  s: s,
                  ticket: t,
                  effectiveStage: _effectiveStage(t),
                  kot: kotsByNumber[t.kotNumber],
                  now: now,
                  canPackHandover: canPackHandover,
                  canReprint: canReprint,
                  onAdvanceStage: onAdvanceStage,
                  onViewSlip: onViewSlip,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildAllCardsGrid(
    CashCounterStyle s,
    List<TakeawayOrderTicket> list,
  ) {
    if (list.isEmpty) {
      return _EmptyTakeaway(
        s: s,
        canCreate: canCreate,
        onNewTakeaway: onNewTakeaway,
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 1220
            ? 4
            : constraints.maxWidth >= 860
            ? 3
            : constraints.maxWidth >= 520
            ? 2
            : 1;
        final width = (constraints.maxWidth - (cols - 1) * 10) / cols;
        return SingleChildScrollView(
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final t in list)
                SizedBox(
                  width: width,
                  child: _TakeawayTokenCard(
                    s: s,
                    ticket: t,
                    effectiveStage: _effectiveStage(t),
                    kot: kotsByNumber[t.kotNumber],
                    now: now,
                    canPackHandover: canPackHandover,
                    canReprint: canReprint,
                    onAdvanceStage: onAdvanceStage,
                    onViewSlip: onViewSlip,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildDenseTable(CashCounterStyle s, List<TakeawayOrderTicket> list) {
    if (list.isEmpty) {
      return _EmptyTakeaway(
        s: s,
        canCreate: canCreate,
        onNewTakeaway: onNewTakeaway,
      );
    }
    return Container(
      decoration: BoxDecoration(
        color: s.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: s.border),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: s.soft,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(11),
              ),
              border: Border(bottom: BorderSide(color: s.border)),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 82,
                  child: Text(
                    'TOKEN',
                    style: s.body(
                      10.5,
                      weight: FontWeight.w800,
                      color: s.muted,
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'CUSTOMER',
                    style: s.body(
                      10.5,
                      weight: FontWeight.w800,
                      color: s.muted,
                    ),
                  ),
                ),
                Expanded(
                  flex: 4,
                  child: Text(
                    'ITEMS',
                    style: s.body(
                      10.5,
                      weight: FontWeight.w800,
                      color: s.muted,
                    ),
                  ),
                ),
                SizedBox(
                  width: 78,
                  child: Text(
                    'MODE',
                    style: s.body(
                      10.5,
                      weight: FontWeight.w800,
                      color: s.muted,
                    ),
                  ),
                ),
                SizedBox(
                  width: 96,
                  child: Text(
                    'TIME',
                    style: s.body(
                      10.5,
                      weight: FontWeight.w800,
                      color: s.muted,
                    ),
                  ),
                ),
                SizedBox(
                  width: 96,
                  child: Text(
                    'STAGE',
                    style: s.body(
                      10.5,
                      weight: FontWeight.w800,
                      color: s.muted,
                    ),
                  ),
                ),
                SizedBox(
                  width: 76,
                  child: Text(
                    'AMOUNT',
                    textAlign: TextAlign.right,
                    style: s.body(
                      10.5,
                      weight: FontWeight.w800,
                      color: s.muted,
                    ),
                  ),
                ),
                const SizedBox(width: 170),
              ],
            ),
          ),
          Expanded(
            child: ListView.separated(
              itemCount: list.length,
              separatorBuilder: (_, _) => Divider(height: 1, color: s.border),
              itemBuilder: (_, i) {
                final t = list[i];
                final stage = _effectiveStage(t);
                final mins = t.elapsedMinutes(now);
                final itemsSummary = t.items
                    .map((x) => '${x.qty}× ${x.name}')
                    .join(', ');
                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 82,
                        child: Text(
                          t.token,
                          style: s.mono(12, weight: FontWeight.w800),
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text(
                          t.customerName.isEmpty ? 'Walk-in' : t.customerName,
                          style: s.body(12, weight: FontWeight.w700),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Expanded(
                        flex: 4,
                        child: Text(
                          itemsSummary,
                          style: s.body(11.5, color: s.muted),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      SizedBox(
                        width: 78,
                        child: Text(
                          t.paymentMode.toUpperCase(),
                          style: s.body(
                            10.5,
                            weight: FontWeight.w700,
                            color: s.muted,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 96,
                        child: _ElapsedPill(s: s, mins: mins),
                      ),
                      SizedBox(
                        width: 96,
                        child: CounterPillBadge(
                          label: stage.label,
                          bg: _stageBg(s, stage),
                          fg: _stageFg(s, stage),
                        ),
                      ),
                      SizedBox(
                        width: 76,
                        child: MoneyText(
                          formatCounterRs(t.total),
                          textAlign: TextAlign.right,
                          style: s.mono(12, weight: FontWeight.w800),
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 160,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (canReprint)
                              OutlinedButton(
                                onPressed: () => onViewSlip(t),
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 28),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  side: BorderSide(color: s.border),
                                ),
                                child: Text('👁', style: s.body(11)),
                              ),
                            const SizedBox(width: 6),
                            _StageActionButton(
                              s: s,
                              stage: stage,
                              enabled: canPackHandover,
                              onPressed: () =>
                                  onAdvanceStage(t, _nextStageFor(stage)),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _ViewSeg extends StatelessWidget {
  const _ViewSeg({
    required this.s,
    required this.viewMode,
    required this.onChanged,
  });

  final CashCounterStyle s;
  final TakeawayViewMode viewMode;
  final ValueChanged<TakeawayViewMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: s.soft,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: s.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _segBtn(TakeawayViewMode.grouped, 'Grouped Board'),
          _segBtn(TakeawayViewMode.cards, 'All Cards'),
          _segBtn(TakeawayViewMode.dense, 'List (40+)'),
        ],
      ),
    );
  }

  Widget _segBtn(TakeawayViewMode mode, String label) {
    final active = viewMode == mode;
    return InkWell(
      onTap: () => onChanged(mode),
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: active ? s.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: s.body(
            11,
            weight: FontWeight.w700,
            color: active ? s.ink : s.muted,
          ),
        ),
      ),
    );
  }
}

class _SortDropdown extends StatelessWidget {
  const _SortDropdown({
    required this.s,
    required this.sort,
    required this.onChanged,
  });

  final CashCounterStyle s;
  final TakeawaySort sort;
  final ValueChanged<TakeawaySort> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: s.soft,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: s.border),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<TakeawaySort>(
          value: sort,
          isDense: true,
          dropdownColor: s.surface,
          style: s.body(11, weight: FontWeight.w700),
          items: const [
            DropdownMenuItem(
              value: TakeawaySort.oldest,
              child: Text('🕒 Oldest First'),
            ),
            DropdownMenuItem(
              value: TakeawaySort.newest,
              child: Text('🕒 Newest First'),
            ),
          ],
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ),
    );
  }
}

class _StageColumn extends StatelessWidget {
  const _StageColumn({
    required this.s,
    required this.icon,
    required this.title,
    required this.accent,
    required this.bg,
    required this.emptyLabel,
    required this.tickets,
    required this.cardBuilder,
    this.footerExtra,
  });

  final CashCounterStyle s;
  final String icon;
  final String title;
  final Color accent;
  final Color bg;
  final String emptyLabel;
  final List<TakeawayOrderTicket> tickets;
  final Widget Function(TakeawayOrderTicket) cardBuilder;
  final Widget? footerExtra;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: s.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: s.border),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(11),
              ),
              border: Border(bottom: BorderSide(color: s.border)),
            ),
            child: Row(
              children: [
                Text(icon, style: const TextStyle(fontSize: 13)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    title,
                    style: s.head(12, weight: FontWeight.w800, color: accent),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: s.surface,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${tickets.length}',
                    style: s.mono(11, weight: FontWeight.w800, color: accent),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: tickets.isEmpty
                ? Center(
                    child: Text(
                      emptyLabel,
                      style: s.body(11.5, color: s.muted),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(8),
                    itemCount: tickets.length + (footerExtra != null ? 1 : 0),
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      if (idx >= tickets.length) return footerExtra!;
                      return cardBuilder(tickets[idx]);
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _StageSectionList extends StatelessWidget {
  const _StageSectionList({
    required this.s,
    required this.title,
    required this.accent,
    required this.bg,
    required this.tickets,
    required this.childBuilder,
  });

  final CashCounterStyle s;
  final String title;
  final Color accent;
  final Color bg;
  final List<TakeawayOrderTicket> tickets;
  final Widget Function(TakeawayOrderTicket) childBuilder;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: s.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: s.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              '$title (${tickets.length})',
              style: s.head(12, weight: FontWeight.w800, color: accent),
            ),
          ),
          const SizedBox(height: 8),
          if (tickets.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text('None', style: s.body(11, color: s.muted)),
            )
          else
            for (final t in tickets) ...[
              childBuilder(t),
              const SizedBox(height: 8),
            ],
        ],
      ),
    );
  }
}

/// Small Token-Pillar takeaway card showing visible wrapped items (`tw-items-box`),
/// paid mode, elapsed time color pill, KOT status, slip button, and stage advance.
class _TakeawayTokenCard extends StatelessWidget {
  const _TakeawayTokenCard({
    required this.s,
    required this.ticket,
    required this.effectiveStage,
    required this.kot,
    required this.now,
    required this.canPackHandover,
    required this.canReprint,
    required this.onAdvanceStage,
    required this.onViewSlip,
  });

  final CashCounterStyle s;
  final TakeawayOrderTicket ticket;
  final TakeawayPackStage effectiveStage;
  final KotMaster? kot;
  final DateTime now;
  final bool canPackHandover;
  final bool canReprint;
  final void Function(TakeawayOrderTicket ticket, TakeawayPackStage nextStage)
  onAdvanceStage;
  final ValueChanged<TakeawayOrderTicket> onViewSlip;

  @override
  Widget build(BuildContext context) {
    final pillarColor = _stageFg(s, effectiveStage);
    final mins = ticket.elapsedMinutes(now);

    return Container(
      decoration: BoxDecoration(
        color: s.card,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: s.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: 58,
              color: pillarColor,
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    ticket.token,
                    textAlign: TextAlign.center,
                    style: s.mono(
                      11,
                      weight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      ticket.paymentMode.toUpperCase(),
                      style: s.body(
                        8.5,
                        weight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    effectiveStage.label,
                    textAlign: TextAlign.center,
                    style: s.body(
                      8,
                      weight: FontWeight.w800,
                      color: Colors.white,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(9, 7, 9, 7),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            ticket.customerName.isEmpty
                                ? 'Walk-in Customer'
                                : ticket.customerName,
                            style: s.head(12, weight: FontWeight.w800),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 6),
                        MoneyText(
                          formatCounterRs(ticket.total),
                          style: s.mono(12.5, weight: FontWeight.w800),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Text(
                          '${formatCounterClock(ticket.createdAt)} · ${ticket.billNumber}',
                          style: s.body(10, color: s.muted),
                        ),
                        if (ticket.customerPhone.isNotEmpty) ...[
                          const SizedBox(width: 4),
                          Text(
                            '· ${ticket.customerPhone}',
                            style: s.body(10, color: s.muted),
                          ),
                        ],
                        const Spacer(),
                        _ElapsedPill(s: s, mins: mins),
                      ],
                    ),
                    const SizedBox(height: 5),
                    // tw-items-box: wrapped, scannable item list inside each compact card
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: s.soft,
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(color: s.border),
                      ),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 3,
                        children: [
                          for (final item in ticket.items)
                            Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: '${item.qty}× ',
                                    style: s.mono(
                                      10.5,
                                      weight: FontWeight.w800,
                                      color: CashCounterStyle.brand,
                                    ),
                                  ),
                                  TextSpan(
                                    text: item.name,
                                    style: s.body(
                                      10.5,
                                      weight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 5,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      alignment: WrapAlignment.spaceBetween,
                      children: [
                        CounterPillBadge(
                          label: _kotSummary(kot, ticket.kotNumber),
                          bg: _kotBg(s, kot),
                          fg: _kotFg(s, kot),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (canReprint)
                              InkWell(
                                onTap: () => onViewSlip(ticket),
                                borderRadius: BorderRadius.circular(6),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: s.surface,
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: s.border),
                                  ),
                                  child: Text(
                                    '👁 Slip',
                                    style: s.body(10, weight: FontWeight.w700),
                                  ),
                                ),
                              ),
                            if (effectiveStage !=
                                TakeawayPackStage.handedOver) ...[
                              if (canReprint) const SizedBox(width: 6),
                              _StageActionButton(
                                s: s,
                                stage: effectiveStage,
                                enabled: canPackHandover,
                                onPressed: () => onAdvanceStage(
                                  ticket,
                                  _nextStageFor(effectiveStage),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _kotSummary(KotMaster? kot, String kotNumber) {
    if (kot == null) return '$kotNumber · Sent';
    return switch (kot.status) {
      KotStatus.done => '$kotNumber · Ready ✓',
      KotStatus.inProgress => '$kotNumber · Cooking',
      KotStatus.cancelled => '$kotNumber · Void',
      _ => '$kotNumber · Pending',
    };
  }

  Color _kotBg(CashCounterStyle s, KotMaster? kot) {
    if (kot == null) return s.infoBg;
    return switch (kot.status) {
      KotStatus.done => s.successBg,
      KotStatus.inProgress => s.infoBg,
      KotStatus.cancelled => s.dangerBg,
      _ => s.warningBg,
    };
  }

  Color _kotFg(CashCounterStyle s, KotMaster? kot) {
    if (kot == null) return s.info;
    return switch (kot.status) {
      KotStatus.done => s.success,
      KotStatus.inProgress => s.info,
      KotStatus.cancelled => s.danger,
      _ => s.warning,
    };
  }
}

class _StageActionButton extends StatelessWidget {
  const _StageActionButton({
    required this.s,
    required this.stage,
    required this.enabled,
    required this.onPressed,
  });

  final CashCounterStyle s;
  final TakeawayPackStage stage;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (stage) {
      TakeawayPackStage.pending => ('📦 Mark Packed', s.info),
      TakeawayPackStage.readyToPack => ('📦 Pack Parcel', s.warning),
      TakeawayPackStage.packed => ('🛍️ Hand Over', s.success),
      TakeawayPackStage.handedOver => ('Done', s.muted),
    };
    if (stage == TakeawayPackStage.handedOver) {
      return Text('Picked Up', style: s.body(10, color: s.muted));
    }
    return InkWell(
      onTap: enabled ? onPressed : null,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: enabled ? color : s.soft,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: s.body(
            10,
            weight: FontWeight.w800,
            color: enabled ? Colors.white : s.muted,
          ),
        ),
      ),
    );
  }
}

class _ElapsedPill extends StatelessWidget {
  const _ElapsedPill({required this.s, required this.mins});

  final CashCounterStyle s;
  final int mins;

  @override
  Widget build(BuildContext context) {
    final isLate = mins >= 15;
    final isWarn = mins >= 10 && mins < 15;
    final bg = isLate
        ? s.dangerBg
        : isWarn
        ? s.warningBg
        : s.soft;
    final fg = isLate
        ? s.danger
        : isWarn
        ? s.warning
        : s.muted;
    return CounterPillBadge(
      label: isLate ? '🔥 ${mins}m' : '🕒 ${mins}m',
      bg: bg,
      fg: fg,
    );
  }
}

class _EmptyTakeaway extends StatelessWidget {
  const _EmptyTakeaway({
    required this.s,
    required this.canCreate,
    required this.onNewTakeaway,
  });

  final CashCounterStyle s;
  final bool canCreate;
  final VoidCallback onNewTakeaway;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.shopping_bag_outlined, size: 36, color: s.subtle),
          const SizedBox(height: 8),
          Text('No Takeaway Orders Yet', style: s.head(14)),
          const SizedBox(height: 4),
          Text(
            'Collect payment first, print the token slip, and fire KOT to kitchen.',
            style: s.body(12, color: s.muted),
          ),
          if (canCreate) ...[
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: onNewTakeaway,
              style: FilledButton.styleFrom(
                backgroundColor: CashCounterStyle.brand,
              ),
              icon: const Icon(Icons.add_rounded, size: 16),
              label: const Text('New Takeaway'),
            ),
          ],
        ],
      ),
    );
  }
}

TakeawayPackStage _nextStageFor(TakeawayPackStage current) => switch (current) {
  TakeawayPackStage.pending => TakeawayPackStage.packed,
  TakeawayPackStage.readyToPack => TakeawayPackStage.packed,
  TakeawayPackStage.packed => TakeawayPackStage.handedOver,
  TakeawayPackStage.handedOver => TakeawayPackStage.handedOver,
};

Color _stageFg(CashCounterStyle s, TakeawayPackStage st) => switch (st) {
  TakeawayPackStage.pending => s.info,
  TakeawayPackStage.readyToPack => s.warning,
  TakeawayPackStage.packed => s.success,
  TakeawayPackStage.handedOver => s.muted,
};

Color _stageBg(CashCounterStyle s, TakeawayPackStage st) => switch (st) {
  TakeawayPackStage.pending => s.infoBg,
  TakeawayPackStage.readyToPack => s.warningBg,
  TakeawayPackStage.packed => s.successBg,
  TakeawayPackStage.handedOver => s.soft,
};
