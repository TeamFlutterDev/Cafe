import 'package:cafe/features/orders/widgets/tables_style.dart';
import 'package:cafe/models/models.dart';
import 'package:flutter/material.dart';
import 'package:cafe/core/widgets/money_text.dart';

const Color kMergeColor = Color(0xFF7C3AED);

/// Merged table with no order yet.
const Color kMergePendingColor = Color(0xFFDC2626);
const Color kMergeBgLight = Color(0xFFF3E8FF);
const Color kMergeBgDark = Color(0xFF2B1D47);
const Color kMergeBorderLight = Color(0xFFC4B5FD);
const Color kMergeBorderDark = Color(0xFF6D28D9);
const Color kMergeInkLight = Color(0xFF5B21B6);
const Color kMergeInkDark = Color(0xFFDDD6FE);

Color mergeBg(bool dark) => dark ? kMergeBgDark : kMergeBgLight;
Color mergeBorder(bool dark) => dark ? kMergeBorderDark : kMergeBorderLight;
Color mergeInk(bool dark) => dark ? kMergeInkDark : kMergeInkLight;

/// Deduplicates [tables] so each merged active session appears once (on its
/// primary table) while keeping all unmerged tables.
List<CafeTable> collapseMergedFloorTables(List<CafeTable> tables) {
  final seenSessions = <String>{};
  final out = <CafeTable>[];
  for (final t in tables) {
    final sid = t.activeSessionId;
    if (t.isMerged && sid != null) {
      if (!t.isPrimaryInMerge) continue;
      if (!seenSessions.add(sid)) continue;
    }
    out.add(t);
  }
  // Edge case: if primary wasn't in filtered list (e.g. filter/search), ensure
  // any remaining merged table for an unseen session still appears once.
  for (final t in tables) {
    final sid = t.activeSessionId;
    if (t.isMerged && sid != null && seenSessions.add(sid)) {
      out.add(t);
    }
  }
  return out;
}

/// Counts occupied/free/seats stats across [tables] without double-counting
/// merged tables that share the same open session.
({
  int occupiedCount,
  int freeCount,
  int seatsFreeFilterCount,
  int totalSeatsFree,
  int busySeatsFree,
  double runningTotal,
  int coverCount,
  DateTime? longestSeated,
})
computeFloorStats(List<CafeTable> tables) {
  final seenSessions = <String>{};
  var occupiedCount = 0;
  var freeCount = 0;
  var seatsFreeFilterCount = 0;
  var totalSeatsFree = 0;
  var busySeatsFree = 0;
  var runningTotal = 0.0;
  var coverCount = 0;
  DateTime? longestSeated;

  for (final t in tables) {
    if (!t.isOccupied) {
      freeCount++;
      seatsFreeFilterCount++;
      totalSeatsFree += t.seatingCapacity;
      continue;
    }
    final sid = t.activeSessionId;
    if (sid != null && !seenSessions.add(sid)) continue;
    occupiedCount++;
    if (t.hasFreeSeats) seatsFreeFilterCount++;
    totalSeatsFree += t.remainingSeats;
    busySeatsFree += t.remainingSeats;
    runningTotal += t.activeOrderTotal;
    coverCount += t.activeCoverCount;
    final since = t.occupiedSince;
    if (since != null &&
        (longestSeated == null || since.isBefore(longestSeated))) {
      longestSeated = since;
    }
  }
  return (
    occupiedCount: occupiedCount,
    freeCount: freeCount,
    seatsFreeFilterCount: seatsFreeFilterCount,
    totalSeatsFree: totalSeatsFree,
    busySeatsFree: busySeatsFree,
    runningTotal: runningTotal,
    coverCount: coverCount,
    longestSeated: longestSeated,
  );
}

/// Toolbar button that toggles table-wise merge selection mode.
class MergeModeButton extends StatelessWidget {
  const MergeModeButton({
    super.key,
    required this.active,
    required this.onTap,
    this.compact = false,
  });

  final bool active;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final s = TablesStyle(context);
    return Material(
      color: active ? kMergeColor : mergeBg(s.dark),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(color: active ? kMergeColor : mergeBorder(s.dark)),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 10 : 13,
            vertical: compact ? 6 : 8,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                active ? Icons.check_circle_outline_rounded : Icons.link_rounded,
                size: compact ? 15 : 16,
                color: active ? Colors.white : mergeInk(s.dark),
              ),
              const SizedBox(width: 5),
              Text(
                active
                    ? (compact ? 'Merging' : 'Merging Tables…')
                    : (compact ? 'Merge' : 'Merge Tables'),
                style: s.text(
                  compact ? 12 : 13,
                  weight: FontWeight.w700,
                  color: active ? Colors.white : mergeInk(s.dark),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Top banner shown when Merge Mode is active on the floor.
class MergeModeGuideBanner extends StatelessWidget {
  const MergeModeGuideBanner({
    super.key,
    required this.onExit,
    this.margin = EdgeInsets.zero,
  });

  final VoidCallback onExit;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    final s = TablesStyle(context);
    return Container(
      margin: margin,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: mergeBg(s.dark),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: mergeBorder(s.dark), width: 1.5),
      ),
      child: Row(
        children: [
          Icon(Icons.link_rounded, color: mergeInk(s.dark), size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Merge Mode — Tap 2 or more tables to combine into 1 bill',
                  style: s.text(
                    13,
                    weight: FontWeight.w700,
                    color: mergeInk(s.dark),
                  ),
                ),
                Text(
                  'Works for Free + Free (e.g. two 5-seat tables for 10 guests), Occupied + Free, or Occupied + Occupied.',
                  style: s.text(11.5, color: mergeInk(s.dark)),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: onExit,
            style: TextButton.styleFrom(
              foregroundColor: mergeInk(s.dark),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            ),
            child: const Text('Exit'),
          ),
        ],
      ),
    );
  }
}

/// Floating bottom bar while picking tables in Merge Mode.
class MergeFloorActionBar extends StatelessWidget {
  const MergeFloorActionBar({
    super.key,
    required this.selectedTables,
    required this.pax,
    required this.busy,
    required this.onPaxChanged,
    required this.onMergeOnly,
    required this.onMergeAndOrder,
    required this.onCancel,
  });

  final List<CafeTable> selectedTables;
  final int pax;
  final bool busy;
  final ValueChanged<int> onPaxChanged;
  final VoidCallback onMergeOnly;
  final VoidCallback onMergeAndOrder;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final s = TablesStyle(context);
    final canConfirm = selectedTables.length >= 2 && !busy;
    final totalSeats = selectedTables.fold<int>(
      0,
      (sum, t) => sum + t.effectiveSeatingCapacity,
    );
    final label = selectedTables.isEmpty
        ? 'Tap 2+ tables on the floor'
        : '${selectedTables.map((t) => t.displayTableName).join(' + ')} · $totalSeats seats';
    final hasOccupied = selectedTables.any((t) => t.isOccupied);

    return Material(
      color: s.dark ? const Color(0xFF27221E) : const Color(0xFF1C1917),
      elevation: 16,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 180, maxWidth: 340),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: s.text(
                      13.5,
                      weight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                  Text(
                    selectedTables.length < 2
                        ? 'Select at least 1 more table'
                        : (hasOccupied
                              ? 'Combines seats & existing orders into 1 bill'
                              : 'Seats $pax guests in 1 combined table & 1 bill'),
                    style: s.text(11.5, color: Colors.white70),
                  ),
                ],
              ),
            ),
            if (!hasOccupied)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.white12,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Guests',
                      style: s.text(12, color: Colors.white70),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints.tightFor(
                        width: 28,
                        height: 28,
                      ),
                      padding: EdgeInsets.zero,
                      icon: const Icon(
                        Icons.remove_rounded,
                        size: 16,
                        color: Colors.white,
                      ),
                      onPressed: pax > 1 ? () => onPaxChanged(pax - 1) : null,
                    ),
                    Text(
                      '$pax',
                      style: s.mono(13, color: Colors.white),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints.tightFor(
                        width: 28,
                        height: 28,
                      ),
                      padding: EdgeInsets.zero,
                      icon: const Icon(
                        Icons.add_rounded,
                        size: 16,
                        color: Colors.white,
                      ),
                      onPressed: () => onPaxChanged(pax + 1),
                    ),
                  ],
                ),
              ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(
                  onPressed: busy ? null : onCancel,
                  style: TextButton.styleFrom(foregroundColor: Colors.white70),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 4),
                OutlinedButton(
                  onPressed: canConfirm ? onMergeOnly : null,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white30),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: const Text('Merge Only'),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: canConfirm ? onMergeAndOrder : null,
                  icon: const Icon(Icons.restaurant_menu_rounded, size: 16),
                  label: const Text('Merge & Order'),
                  style: FilledButton.styleFrom(
                    backgroundColor: kMergeColor,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Compact banner inside TablePanel / CounterTablePanel showing merged member
/// tables with per-table unmerge (`✕`) and `Split all`.
class MergedMembersBanner extends StatelessWidget {
  const MergedMembersBanner({
    super.key,
    required this.memberTables,
    required this.primaryTableId,
    required this.busy,
    this.onUnmergeTable,
    this.onSplitAll,
    this.splitLocked = false,
  });

  final List<CafeTable> memberTables;
  final String? primaryTableId;
  final bool busy;
  final ValueChanged<String>? onUnmergeTable;
  final VoidCallback? onSplitAll;

  /// A KOT was already sent: members can no longer be removed or split.
  final bool splitLocked;

  @override
  Widget build(BuildContext context) {
    final s = TablesStyle(context);
    if (memberTables.length <= 1) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 9),
      decoration: BoxDecoration(
        color: mergeBg(s.dark),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: mergeBorder(s.dark)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.link_rounded, size: 15, color: mergeInk(s.dark)),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  'Merged (${memberTables.length} tables → 1 bill)',
                  style: s.text(
                    12,
                    weight: FontWeight.w700,
                    color: mergeInk(s.dark),
                  ),
                ),
              ),
              if (onSplitAll != null && !splitLocked)
                InkWell(
                  onTap: busy ? null : onSplitAll,
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    child: Text(
                      'Split all',
                      style: s.text(
                        11.5,
                        weight: FontWeight.w700,
                        color: mergeInk(s.dark),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final m in memberTables)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: s.panel,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: mergeBorder(s.dark)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${m.tableNumber} · ${m.seatingCapacity}s',
                        style: s.text(11.5, weight: FontWeight.w700),
                      ),
                      if (m.id == primaryTableId) ...[
                        const SizedBox(width: 4),
                        Text(
                          'Host',
                          style: s.text(10.5, color: s.mute),
                        ),
                      ] else if (onUnmergeTable != null) ...[
                        const SizedBox(width: 4),
                        InkWell(
                          onTap: busy ? null : () => onUnmergeTable!(m.id),
                          borderRadius: BorderRadius.circular(4),
                          child: Icon(
                            Icons.close_rounded,
                            size: 14,
                            color: s.occupied,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
          if (splitLocked) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(Icons.lock_rounded, size: 13, color: s.mute),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    "KOT sent — tables can't be split. Settle the bill first.",
                    style: s.text(11, color: s.mute),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Dialog opened from inside TablePanel / CounterTablePanel to pick 1+ other
/// tables on the floor to merge with [hostTable].
Future<List<String>?> showTableMergePickerDialog(
  BuildContext context, {
  required CafeTable hostTable,
  required List<CafeTable> allTables,
}) {
  final alreadyIn = hostTable.isMerged
      ? hostTable.mergedTableIds.toSet()
      : {hostTable.id};
  final candidates = [
    for (final t in allTables)
      if (!alreadyIn.contains(t.id) &&
          (!t.isMerged || t.isPrimaryInMerge) &&
          t.isActive)
        t,
  ]..sort((a, b) {
      if (a.isOccupied != b.isOccupied) return a.isOccupied ? 1 : -1;
      return compareCafeTablesByOrder(a, b);
    });

  return showDialog<List<String>>(
    context: context,
    builder: (ctx) {
      final picked = <String>{};
      return StatefulBuilder(
        builder: (ctx, setLocal) {
          final s = TablesStyle(ctx);
          final extraSeats = candidates
              .where((t) => picked.contains(t.id))
              .fold<int>(0, (sum, t) => sum + t.effectiveSeatingCapacity);
          final combinedSeats = hostTable.effectiveSeatingCapacity + extraSeats;
          return AlertDialog(
            title: Row(
              children: [
                const Icon(Icons.link_rounded, color: kMergeColor),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Merge with ${hostTable.displayTableName}',
                    style: s.head(18),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 420,
              child: candidates.isEmpty
                  ? Text(
                      'No other tables available on the floor to merge.',
                      style: s.text(13.5, color: s.mute),
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Pick one or more tables. Seats combine (${hostTable.effectiveSeatingCapacity} → $combinedSeats seats) into one order & one bill.',
                          style: s.text(12.5, color: s.mute),
                        ),
                        const SizedBox(height: 10),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 340),
                          child: ListView.separated(
                            shrinkWrap: true,
                            itemCount: candidates.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 6),
                            itemBuilder: (_, i) {
                              final t = candidates[i];
                              final on = picked.contains(t.id);
                              return InkWell(
                                onTap: () => setLocal(
                                  () => on
                                      ? picked.remove(t.id)
                                      : picked.add(t.id),
                                ),
                                borderRadius: BorderRadius.circular(12),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: on ? mergeBg(s.dark) : s.panel,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: on ? kMergeColor : s.line,
                                      width: on ? 1.8 : 1,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        on
                                            ? Icons.check_box_rounded
                                            : Icons
                                                  .check_box_outline_blank_rounded,
                                        color: on ? kMergeColor : s.mute,
                                        size: 20,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              t.displayTableName,
                                              style: s.text(
                                                14,
                                                weight: FontWeight.w700,
                                              ),
                                            ),
                                            MoneyText(
                                              [
                                                if (t.section?.isNotEmpty ??
                                                    false)
                                                  t.section!,
                                                '🪑 ${t.effectiveSeatingCapacity} seats',
                                                if (t.isOccupied)
                                                  '${t.effectiveActivePax} guests · ${rupees(t.activeOrderTotal)}',
                                              ].join(' · '),
                                              style: s.text(12, color: s.mute),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: t.isOccupied
                                              ? s.occupied.withValues(
                                                  alpha: 0.14,
                                                )
                                              : s.free.withValues(alpha: 0.14),
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
                                        ),
                                        child: Text(
                                          t.isOccupied ? 'Occupied' : 'Free',
                                          style: s.text(
                                            11,
                                            weight: FontWeight.w700,
                                            color: t.isOccupied
                                                ? s.occupied
                                                : s.free,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton.icon(
                onPressed: picked.isEmpty
                    ? null
                    : () => Navigator.of(ctx).pop(picked.toList()),
                icon: const Icon(Icons.link_rounded, size: 16),
                label: Text(
                  picked.isEmpty
                      ? 'Merge'
                      : 'Merge ($combinedSeats seats)',
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: kMergeColor,
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          );
        },
      );
    },
  );
}
