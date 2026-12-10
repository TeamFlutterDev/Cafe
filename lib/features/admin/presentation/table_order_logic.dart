import '../../../models/models.dart';

typedef TableOrderShift = ({CafeTable table, int newOrder});

String normalizeTableSection(String? section) {
  final trimmed = section?.trim() ?? '';
  return trimmed.isEmpty ? 'Main' : trimmed;
}

/// Computes `sortOrder` shifts needed for peer tables in [section] when
/// creating or updating a table with [targetOrder].
///
/// - When [targetOrder] <= 0 (Auto), no peer table is shifted.
/// - When inserting at an occupied [targetOrder] (new table, cross-section
///   move, or moving upward e.g. `3 -> 1`), colliding peers cascade upward
///   (`1 -> 2`, `2 -> 3`, ...).
/// - When moving downward within the same section into a contiguous block
///   (e.g. `1 -> 3` while `2` and `3` exist), intermediate peers pull down by 1
///   so the edited table actually moves into slot [targetOrder].
List<TableOrderShift> computeTableOrderUpdates({
  required List<CafeTable> allTables,
  required String section,
  required int targetOrder,
  CafeTable? existing,
}) {
  if (targetOrder <= 0) return const [];
  final secKey = normalizeTableSection(section).toLowerCase();
  final peers = [
    for (final t in allTables)
      if (t.id != existing?.id &&
          normalizeTableSection(t.section).toLowerCase() == secKey)
        t,
  ]..sort(compareCafeTablesByOrder);

  final sameSection =
      existing != null &&
      normalizeTableSection(existing.section).toLowerCase() == secKey;
  final oldOrder = sameSection ? existing.sortOrder : 0;

  if (sameSection && oldOrder > 0 && targetOrder > oldOrder) {
    final hasTarget = peers.any((p) => p.sortOrder == targetOrder);
    final hasContiguousNext = peers.any((p) => p.sortOrder == oldOrder + 1);
    if (hasTarget && hasContiguousNext) {
      return [
        for (final p in peers)
          if (p.sortOrder > oldOrder && p.sortOrder <= targetOrder)
            (table: p, newOrder: p.sortOrder - 1),
      ];
    }
  }

  final updates = <TableOrderShift>[];
  var nextPos = targetOrder;
  for (final p in peers) {
    if (p.sortOrder <= 0) continue;
    if (p.sortOrder >= targetOrder && p.sortOrder <= nextPos) {
      updates.add((table: p, newOrder: nextPos + 1));
      nextPos++;
    } else if (p.sortOrder > nextPos) {
      break;
    }
  }
  return updates;
}

/// Computes `sortOrder = 1..N` updates after dragging a table at [fromIndex]
/// to [toIndex] within a single section's sorted list.
List<TableOrderShift> computeSectionDragUpdates({
  required List<CafeTable> sectionTables,
  required int fromIndex,
  required int toIndex,
}) {
  if (fromIndex == toIndex ||
      fromIndex < 0 ||
      toIndex < 0 ||
      fromIndex >= sectionTables.length ||
      toIndex >= sectionTables.length) {
    return const [];
  }
  final reordered = [...sectionTables];
  final moved = reordered.removeAt(fromIndex);
  reordered.insert(toIndex, moved);
  return [
    for (var i = 0; i < reordered.length; i++)
      if (reordered[i].sortOrder != i + 1)
        (table: reordered[i], newOrder: i + 1),
  ];
}
