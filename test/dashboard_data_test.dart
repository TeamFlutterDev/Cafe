import 'package:cafe/models/dashboard.dart';
import 'package:cafe/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime.utc(2026, 12, 11, 12);

CafeTable table(
  String id, {
  bool open = true,
  bool printed = false,
  double total = 100,
  int seats = 4,
  int pax = 2,
  String? section = 'Main',
}) => CafeTable(
  id: id,
  companyId: 'c',
  tableNumber: id,
  section: section,
  seatingCapacity: seats,
  isOccupied: open,
  activeOrderTotal: open ? total : 0,
  activeSessionId: open ? 's-$id' : null,
  activePax: open ? pax : 0,
  hasPrintedBill: printed,
  occupiedSince: open ? now.subtract(const Duration(minutes: 30)) : null,
);

KotMaster kot(
  String tableId, {
  int minutesAgo = 5,
  String status = 'pending',
  String kind = 'order',
  List<String> items = const ['pending', 'pending'],
}) => KotMaster(
  id: 'k-$tableId-$minutesAgo',
  companyId: 'c',
  billId: 'b',
  tableSessionId: 's-$tableId',
  kotNumber: '1',
  createdBy: 'u',
  status: status,
  kind: kind,
  createdAt: now.subtract(Duration(minutes: minutesAgo)),
  items: [
    for (final (i, s) in items.indexed)
      KotItem(
        id: '$i',
        kotId: 'k',
        itemNameSnapshot: 'Dish$i',
        qty: 2,
        status: s,
      ),
  ],
);

void main() {
  group('active orders', () {
    List<DashOrder> orders(List<CafeTable> t, List<KotMaster> k) =>
        buildDashOrders(t, k, now: now, lateMinutes: 15);

    test('stage follows bill, kitchen and age', () {
      final out = orders(
        [table('1'), table('2'), table('3'), table('4', printed: true)],
        [
          kot('1'),
          kot('2', minutesAgo: 20),
          kot('3', minutesAgo: 20, items: ['done', 'void']),
          kot('4', minutesAgo: 40),
        ],
      );
      expect(
        {for (final o in out) o.table.id: o.stage},
        {
          '1': OrderStage.cooking,
          '2': OrderStage.late,
          '3': OrderStage.ready,
          '4': OrderStage.billed,
        },
      );
      expect(out.map((o) => o.stage), [
        OrderStage.late,
        OrderStage.ready,
        OrderStage.cooking,
        OrderStage.billed,
      ]);
    });

    test('counts finished items and names the first dish', () {
      final o = orders(
        [table('1')],
        [
          kot('1', items: ['done', 'pending']),
        ],
      ).single;
      expect(
        (o.done, o.total, o.firstItem, o.firstQty, o.more),
        (1, 2, 'Dish0', 2, 1),
      );
    });

    test('a finished first ticket does not finish the next one', () {
      final o = orders(
        [table('1')],
        [kot('1', minutesAgo: 9, status: 'done'), kot('1', minutesAgo: 2)],
      ).single;
      expect((o.done, o.total), (2, 4));
    });

    test('free tables and seated tables with nothing ordered are left out', () {
      expect(
        orders([table('1', open: false), table('2', total: 0)], []),
        isEmpty,
      );
    });

    test('cancelled tickets and cancel slips do not count', () {
      final o = orders(
        [table('1')],
        [
          kot('1', minutesAgo: 60, status: 'cancelled'),
          kot('1', kind: 'cancel'),
        ],
      ).single;
      expect((o.stage, o.total), (OrderStage.cooking, 0));
    });
  });

  group('floor filter', () {
    final tables = [
      table('1', seats: 4, pax: 4),
      table('2', open: false),
      table('3', seats: 6, pax: 2, section: 'VIP'),
    ];
    List<String> ids(FloorFilter f) => [
      for (final t in tables)
        if (f.matches(t, 'Ravi')) t.id,
    ];

    test('by status, section and search', () {
      expect(ids(const FloorFilter()), ['1', '2', '3']);
      expect(ids(const FloorFilter(status: FloorStatus.busy)), ['1', '3']);
      expect(ids(const FloorFilter(status: FloorStatus.free)), ['2']);
      expect(ids(const FloorFilter(status: FloorStatus.freeChairs)), [
        '2',
        '3',
      ]);
      expect(ids(const FloorFilter(section: 'VIP')), ['3']);
      expect(ids(const FloorFilter(query: 'ravi')), ['1', '2', '3']);
      expect(ids(const FloorFilter(query: 'zzz')), isEmpty);
    });

    test('rows wrap only while something is filtered', () {
      expect(const FloorFilter().active, isFalse);
      expect(const FloorFilter(section: 'VIP').active, isTrue);
      expect(const FloorFilter(status: FloorStatus.free).active, isTrue);
      expect(const FloorFilter(query: '1').active, isTrue);
    });
  });

  group('summary', () {
    final summary = DashSummary.fromJson({
      'payments': [
        {'mode': 'upi', 'total': 300},
        {'mode': 'cash', 'total': 100},
      ],
      'yesterday': 200,
    });

    test('sales are the sum of the payment modes', () {
      expect(summary.sales, 400);
      expect(summary.share('upi'), 0.75);
      expect(summary.changePercent, 100);
    });

    test('is safe with nothing sold', () {
      final empty = DashSummary.fromJson(const {});
      expect(
        (empty.sales, empty.share('upi'), empty.changePercent),
        (0, 0, null),
      );
    });

    test('is built from plain bill rows for cloud backends', () {
      Map<String, dynamic> bill(String status, num total, String waiter) => {
        'status': status,
        'total_amount': total,
        'payment_mode': 'upi',
        'waiter_id': waiter,
        'bill_item': [
          {'item_name_snapshot': 'Tea', 'qty': 2, 'gross_amount': 40},
        ],
      };
      final s = DashSummary.fromJson(
        summaryFromBills(
          today: [bill('paid', 100, 'w1'), bill('cancelled', 50, 'w1')],
          yesterdayTotal: 80,
          recent: [bill('cancelled', 50, 'w1')],
        ),
      );
      expect((s.sales, s.waiterSales['w1'], s.yesterday), (100, 100, 80));
      expect((s.topItems.single.name, s.topItems.single.qty), ('Tea', 2));
      expect(s.recent.single.cancelled, isTrue);
      expect(s.recent.single.items.single.amount, 40);
    });
  });
}
