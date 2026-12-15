/// The KOTs of one cover with the kitchen status of every item, worked out
/// from the kitchen tickets and the cover's current bill lines.
library;

import 'counter_billing.dart';
import 'models.dart';

/// One item row inside a [CoverKotTicket].
class CoverKotItem {
  const CoverKotItem({
    required this.name,
    required this.qty,
    this.status,
    this.note,
    this.amount,
  });

  final String name;
  final int qty;

  /// A [KotItemStatus] value; null when no kitchen ticket was found.
  final String? status;
  final String? note;

  /// Null for cancelled items, which are no longer on the bill.
  final double? amount;
}

/// One KOT (or CANCEL slip) of a cover. [kotNumber] is null for billed items
/// whose ticket is not in the loaded list, e.g. sent before today.
class CoverKotTicket {
  const CoverKotTicket({
    required this.items,
    this.kotNumber,
    this.sentAt,
    this.isCancel = false,
  });

  final String? kotNumber;
  final DateTime? sentAt;
  final bool isCancel;
  final List<CoverKotItem> items;
}

/// Units per kitchen stage, for the one-line summary on a cover card.
typedef CoverKotCounts = ({int waiting, int cooking, int ready, int untracked});

CoverKotCounts countCoverKots(List<CoverKotTicket> tickets) {
  int units(String? status) => tickets
      .expand((t) => t.items)
      .where((i) => i.status == status)
      .fold(0, (a, i) => a + i.qty);
  return (
    waiting: units(KotItemStatus.pending),
    cooking: units(KotItemStatus.inProgress),
    ready: units(KotItemStatus.done),
    untracked: units(null),
  );
}

/// Builds the tickets of [coverId], newest first.
///
/// [lines] (one per `bill_item` row) decide how many units are still ordered:
/// the kitchen keeps the original quantity on a KOT after an item is
/// cancelled, so cancelled units are taken off here. Returns an empty list when
/// no KOT of the cover is loaded.
List<CoverKotTicket> buildCoverKots({
  required String coverId,
  required List<KotMaster> kots,
  required List<CoverLine> lines,
}) {
  final tickets =
      kots
          .where((k) => k.coverId == coverId && k.status != KotStatus.cancelled)
          .toList()
        ..sort(
          (a, b) => (a.createdAt ?? DateTime(0)).compareTo(
            b.createdAt ?? DateTime(0),
          ),
        );
  if (tickets.isEmpty) return const [];

  final lineById = {
    for (final l in lines)
      if (l.billItemId != null) l.billItemId!: l,
  };
  final liveQty = _liveQuantities(tickets, lineById);

  final result = <CoverKotTicket>[];
  for (final kot in tickets.reversed) {
    final items = [
      for (final i in kot.items)
        if (kot.isCancel)
          CoverKotItem(
            name: i.itemNameSnapshot,
            qty: i.qty,
            status: KotItemStatus.voided,
            note: kot.cancelReason ?? i.notes,
          )
        else if ((liveQty[i.id] ?? 0) > 0)
          CoverKotItem(
            name: i.itemNameSnapshot,
            qty: liveQty[i.id]!,
            status: i.status,
            note: i.notes,
            amount: liveQty[i.id]! * lineById[i.billItemId]!.rate,
          ),
    ];
    if (items.isEmpty) continue;
    result.add(
      CoverKotTicket(
        kotNumber: kot.kotNumber,
        sentAt: kot.createdAt,
        isCancel: kot.isCancel,
        items: items,
      ),
    );
  }

  final untracked = _untrackedItems(tickets, liveQty, lines);
  return [
    ...result,
    if (untracked.isNotEmpty) CoverKotTicket(items: untracked),
  ];
}

/// Units still ordered per `kot_item` id. Items whose bill row is gone were
/// cancelled completely and are left out.
Map<String, int> _liveQuantities(
  List<KotMaster> oldestFirst,
  Map<String, CoverLine> lineById,
) {
  final live = <String, int>{};
  final sent = <KotItem>[];
  final excess = {for (final e in lineById.entries) e.key: -e.value.qty};
  for (final i in oldestFirst.where((k) => !k.isCancel).expand((k) => k.items)) {
    final id = i.billItemId;
    if (id != null && excess.containsKey(id)) excess[id] = excess[id]! + i.qty;
  }

  // Takes up to [limit] cancelled units off the newest matching items.
  void cancel(bool Function(KotItem) matches, int limit) {
    var left = limit;
    for (final i in sent.reversed.where(matches)) {
      final over = excess[i.billItemId]!;
      final take = [left, over, live[i.id]!].reduce((a, b) => a < b ? a : b);
      if (take <= 0) continue;
      live[i.id] = live[i.id]! - take;
      excess[i.billItemId!] = over - take;
      left -= take;
    }
  }

  for (final kot in oldestFirst) {
    for (final i in kot.items) {
      if (kot.isCancel) {
        cancel((s) => s.itemNameSnapshot == i.itemNameSnapshot, i.qty);
      } else if (lineById.containsKey(i.billItemId)) {
        sent.add(i);
        live[i.id] = i.qty;
      }
    }
  }
  // Reductions without a CANCEL slip in the list.
  for (final id in lineById.keys) {
    cancel((s) => s.billItemId == id, excess[id]!);
  }
  return live;
}

List<CoverKotItem> _untrackedItems(
  List<KotMaster> tickets,
  Map<String, int> liveQty,
  List<CoverLine> lines,
) {
  final covered = <String, int>{};
  for (final i in tickets.expand((k) => k.items)) {
    final id = i.billItemId;
    if (id != null) covered[id] = (covered[id] ?? 0) + (liveQty[i.id] ?? 0);
  }
  return [
    for (final l in lines)
      if (l.qty - (covered[l.billItemId] ?? 0) case final left when left > 0)
        CoverKotItem(name: l.name, qty: left, amount: left * l.rate),
  ];
}
