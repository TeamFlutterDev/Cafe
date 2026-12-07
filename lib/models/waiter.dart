import 'package:flutter/material.dart';

import 'models.dart';

/// Fixed, colourblind-checked waiter palette (matches `local_mode_setup_preview`
/// and `waiter_table_reports_preview`). Slots are 1-indexed (1..8).
const List<Color> kWaiterPalette = [
  Color(0xFF257DE0), // slot 1: blue
  Color(0xFFF47230), // slot 2: orange
  Color(0xFF00B894), // slot 3: green
  Color(0xFFF2A600), // slot 4: amber/yellow
  Color(0xFFEE7FAC), // slot 5: pink
  Color(0xFF008A17), // slot 6: forest green
  Color(0xFF6A4CE2), // slot 7: purple
  Color(0xFFEC4647), // slot 8: red
];

/// Neutral grey for unallocated tables ("No waiter").
const Color kNoWaiterColor = Color(0xFF9E948A);

/// Color for 1-based [slot] (falls back via [fallbackIndex] when unset).
Color waiterColorForSlot(int? slot, {int fallbackIndex = 0}) {
  if (slot != null && slot >= 1) {
    return kWaiterPalette[(slot - 1) % kWaiterPalette.length];
  }
  final safe = fallbackIndex < 0 ? 0 : fallbackIndex;
  return kWaiterPalette[safe % kWaiterPalette.length];
}

/// Active users eligible to act as waiters, ordered deterministically by
/// `sortOrder`, `createdAt`, then name.
List<UserProfile> activeWaitersFrom(Iterable<UserProfile> users) {
  final list = users
      .where((u) => u.isActive && u.canBeAllocatedAsWaiter)
      .toList();
  list.sort((a, b) {
    final bySort = a.sortOrder.compareTo(b.sortOrder);
    if (bySort != 0) return bySort;
    final ca = a.createdAt;
    final cb = b.createdAt;
    if (ca != null && cb != null) {
      final byCreated = ca.compareTo(cb);
      if (byCreated != 0) return byCreated;
    }
    return a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase());
  });
  return List.unmodifiable(list);
}

/// Returns the fixed colour for [waiter] given the ordered [waiters] list.
Color effectiveWaiterColor(
  UserProfile waiter,
  List<UserProfile> orderedWaiters,
) {
  final idx = orderedWaiters.indexWhere((w) => w.id == waiter.id);
  return waiterColorForSlot(waiter.colorSlot, fallbackIndex: idx >= 0 ? idx : 0);
}

/// Picks the lowest unused slot in `1..8` across existing waiters (or the
/// least-used slot once all 8 are taken).
int nextWaiterColorSlot(
  Iterable<UserProfile> users, {
  String? excludeUserId,
}) {
  final counts = List<int>.filled(kWaiterPalette.length, 0);
  for (final u in users) {
    if (u.id == excludeUserId || !u.canBeAllocatedAsWaiter) continue;
    final s = u.colorSlot;
    if (s != null && s >= 1) {
      counts[(s - 1) % kWaiterPalette.length]++;
    }
  }
  var bestIdx = 0;
  for (var i = 1; i < counts.length; i++) {
    if (counts[i] < counts[bestIdx]) bestIdx = i;
  }
  return bestIdx + 1;
}

/// Resolved waiter info for a [CafeTable], using the running session's waiter
/// when occupied (if set) or the table's permanent allocation otherwise.
({String? id, String? name, Color color, UserProfile? waiter})
resolveTableWaiter(CafeTable table, List<UserProfile> orderedWaiters) {
  final id = (table.isOccupied ? table.activeSessionWaiterId : null) ??
      table.allocatedWaiterId;
  if (id == null || id.isEmpty) {
    final snapName =
        table.isOccupied ? table.activeSessionWaiterName?.trim() : null;
    if (snapName != null && snapName.isNotEmpty) {
      return (id: null, name: snapName, color: kNoWaiterColor, waiter: null);
    }
    return (id: null, name: null, color: kNoWaiterColor, waiter: null);
  }
  for (final w in orderedWaiters) {
    if (w.id == id) {
      return (
        id: w.id,
        name: w.fullName,
        color: effectiveWaiterColor(w, orderedWaiters),
        waiter: w,
      );
    }
  }
  final fallbackName =
      table.isOccupied ? table.activeSessionWaiterName?.trim() : null;
  return (
    id: id,
    name: (fallbackName != null && fallbackName.isNotEmpty)
        ? fallbackName
        : null,
    color: kNoWaiterColor,
    waiter: null,
  );
}
