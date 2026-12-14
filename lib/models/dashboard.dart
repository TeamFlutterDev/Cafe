/// Data behind the Dashboard screen. Pure logic: no widgets, no database.
library;

import 'models.dart';
import 'split_payment.dart';

enum OrderStage { late, ready, cooking, billed }

class DashOrder {
  const DashOrder({
    required this.table,
    required this.stage,
    required this.done,
    required this.total,
    this.firstItem,
    this.firstQty = 0,
    this.more = 0,
  });

  final CafeTable table;
  final OrderStage stage;
  final int done;
  final int total;
  final String? firstItem;
  final int firstQty;
  final int more;
}

bool kotLineDone(KotItem i) =>
    i.status == KotItemStatus.done || i.status == KotItemStatus.voided;

bool kotReady(KotMaster k) => k.status == KotStatus.done || k.allDone;

/// Tickets the kitchen still cares about.
bool kotCounts(KotMaster k) => !k.isCancel && k.status != KotStatus.cancelled;

int minutesSince(DateTime? from, DateTime now) =>
    from == null ? 0 : now.difference(from).inMinutes.clamp(0, 100000);

/// One entry per open table that has something ordered, most urgent first.
List<DashOrder> buildDashOrders(
  List<CafeTable> tables,
  List<KotMaster> kots, {
  required DateTime now,
  required int lateMinutes,
}) {
  final bySession = <String, List<KotMaster>>{};
  for (final k in kots.where(kotCounts)) {
    final s = k.tableSessionId;
    if (s != null) (bySession[s] ??= []).add(k);
  }

  final out = <DashOrder>[];
  for (final t in tables.where((t) => t.isOccupied)) {
    final tickets = bySession[t.activeSessionId] ?? const <KotMaster>[];
    if (tickets.isEmpty && t.activeOrderTotal <= 0) continue;

    final lines = [for (final k in tickets) ...k.items];
    final waiting = tickets.where((k) => !kotReady(k));
    final stage = t.hasPrintedBill
        ? OrderStage.billed
        : tickets.isNotEmpty && waiting.isEmpty
        ? OrderStage.ready
        : waiting.any((k) => minutesSince(k.createdAt, now) >= lateMinutes)
        ? OrderStage.late
        : OrderStage.cooking;

    out.add(
      DashOrder(
        table: t,
        stage: stage,
        done: [
          for (final k in tickets)
            ...k.items.where((i) => kotReady(k) || kotLineDone(i)),
        ].length,
        total: lines.length,
        firstItem: lines.isEmpty ? null : lines.first.itemNameSnapshot,
        firstQty: lines.isEmpty ? 0 : lines.first.qty,
        more: lines.length > 1 ? lines.length - 1 : 0,
      ),
    );
  }

  out.sort((a, b) {
    final byStage = a.stage.index.compareTo(b.stage.index);
    if (byStage != 0) return byStage;
    final since = a.table.occupiedSince ?? now;
    return since.compareTo(b.table.occupiedSince ?? now);
  });
  return out;
}

enum FloorStatus { all, busy, free, freeChairs }

class FloorFilter {
  const FloorFilter({
    this.section,
    this.status = FloorStatus.all,
    this.query = '',
  });

  final String? section;
  final FloorStatus status;
  final String query;

  /// Filtered floors wrap downwards instead of scrolling sideways.
  bool get active =>
      section != null || status != FloorStatus.all || query.trim().isNotEmpty;

  bool matches(CafeTable t, String waiterName) {
    if (section != null && sectionName(t) != section) return false;
    final ok = switch (status) {
      FloorStatus.all => true,
      FloorStatus.busy => t.isOccupied,
      FloorStatus.free => t.isFree,
      FloorStatus.freeChairs => t.remainingSeats > 0,
    };
    final q = query.trim().toLowerCase();
    return ok &&
        (q.isEmpty ||
            '${t.tableNumber} ${sectionName(t)} $waiterName'
                .toLowerCase()
                .contains(q));
  }
}

String sectionName(CafeTable t) {
  final s = t.section?.trim() ?? '';
  return s.isEmpty ? 'Tables' : s;
}

double _num(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;

class DashBillLine {
  const DashBillLine(this.name, this.qty, this.amount);
  final String name;
  final double qty;
  final double amount;
}

class DashBill {
  const DashBill({
    required this.number,
    required this.date,
    required this.total,
    required this.mode,
    required this.cancelled,
    required this.table,
    required this.waiter,
    required this.items,
  });

  final String number;
  final DateTime? date;
  final double total;
  final String mode;
  final bool cancelled;
  final String table;
  final String waiter;
  final List<DashBillLine> items;

  factory DashBill.fromJson(Map<String, dynamic> j) {
    final date = j['bill_date'];
    return DashBill(
      number: '${j['bill_number'] ?? ''}',
      date: date is DateTime ? date : DateTime.tryParse('${date ?? ''}'),
      total: _num(j['total_amount']),
      mode: '${j['payment_mode'] ?? 'cash'}'.toLowerCase(),
      cancelled: j['status'] == 'cancelled',
      table: '${j['table_name'] ?? ''}',
      waiter: '${j['waiter_name'] ?? ''}',
      items: [
        for (final i in (j['bill_item'] as List? ?? const []))
          DashBillLine(
            '${i['item_name_snapshot'] ?? ''}',
            _num(i['qty']),
            _num(i['gross_amount']),
          ),
      ],
    );
  }
}

class DashTopItem {
  const DashTopItem(this.name, this.qty);
  final String name;
  final double qty;
}

/// Money figures for the business day.
class DashSummary {
  const DashSummary({
    this.payments = const {},
    this.waiterSales = const {},
    this.topItems = const [],
    this.recent = const [],
    this.yesterday = 0,
  });

  /// Paid amount per payment mode (`upi`, `cash`, `card`, …).
  final Map<String, double> payments;
  final Map<String, double> waiterSales;
  final List<DashTopItem> topItems;
  final List<DashBill> recent;

  /// Sales up to this time yesterday.
  final double yesterday;

  double get sales => payments.values.fold(0, (a, b) => a + b);
  double share(String mode) => sales == 0 ? 0 : (payments[mode] ?? 0) / sales;
  int? get changePercent =>
      yesterday <= 0 ? null : ((sales - yesterday) / yesterday * 100).round();

  factory DashSummary.fromJson(Map<String, dynamic> j) {
    List<dynamic> list(String key) => j[key] as List? ?? const [];
    final payments = <String, double>{};
    for (final p in list('payments')) {
      final amounts = SplitPayment.amountsByMode(
        mode: '${p['mode'] ?? 'cash'}',
        ref: p['ref'] as String?,
        total: _num(p['total']),
        bills: _num(p['bills'] ?? 1).toInt(),
      );
      for (final e in amounts.entries) {
        payments[e.key] = (payments[e.key] ?? 0) + e.value;
      }
    }
    return DashSummary(
      payments: payments,
      waiterSales: {
        for (final w in list('waiters')) '${w['waiter_id']}': _num(w['total']),
      },
      topItems: [
        for (final t in list('top'))
          DashTopItem('${t['name']}', _num(t['qty'])),
      ],
      recent: [
        for (final b in list('recent'))
          DashBill.fromJson(Map<String, dynamic>.from(b as Map)),
      ],
      yesterday: _num(j['yesterday']),
    );
  }
}

/// The same shape the SQL backends return, worked out from bill rows for the
/// backends that cannot group in the database.
Map<String, dynamic> summaryFromBills({
  required List<Map<String, dynamic>> today,
  required double yesterdayTotal,
  required List<Map<String, dynamic>> recent,
}) {
  final payments = <String, double>{};
  final waiters = <String, double>{};
  final items = <String, double>{};
  for (final b in today.where((b) => b['status'] == 'paid')) {
    final amounts = SplitPayment.amountsByMode(
      mode: '${b['payment_mode'] ?? 'cash'}',
      ref: b['payment_ref'] as String?,
      total: _num(b['total_amount']),
    );
    for (final e in amounts.entries) {
      payments[e.key] = (payments[e.key] ?? 0) + e.value;
    }
    final w = b['waiter_id'];
    if (w != null) {
      waiters['$w'] = (waiters['$w'] ?? 0) + _num(b['total_amount']);
    }
    for (final i in (b['bill_item'] as List? ?? const [])) {
      final name = '${i['item_name_snapshot']}';
      items[name] = (items[name] ?? 0) + _num(i['qty']);
    }
  }
  final top = items.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  return {
    'payments': [
      for (final e in payments.entries) {'mode': e.key, 'total': e.value},
    ],
    'waiters': [
      for (final e in waiters.entries) {'waiter_id': e.key, 'total': e.value},
    ],
    'top': [
      for (final e in top.take(3)) {'name': e.key, 'qty': e.value},
    ],
    'recent': recent,
    'yesterday': yesterdayTotal,
  };
}
