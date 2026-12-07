import 'package:cafe/features/reports/report_data.dart' show niceMax;
import 'package:cafe/models/sales_report.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> row(
  String id, {
  String at = '2026-12-05T13:00:00+00:00',
  String status = 'paid',
  double subtotal = 100,
  double discount = 0,
  String? session,
  String? tableId = 't1',
  String? tableName = '1',
  String? waiterId = 'w1',
  String? waiterName = 'Ravi',
  int? pax = 2,
  int? coverCount = 1,
  String? settlementNo,
}) => {
  'id': id,
  'bill_number': 'B-$id',
  'bill_date': at,
  'status': status,
  'subtotal': subtotal,
  'discount_amount': discount,
  'total_amount': (subtotal - discount) * 1.05,
  'payment_mode': 'upi',
  'table_session_id': session ?? 's-$id',
  'table_id': tableId,
  'table_name': tableName,
  'waiter_id': waiterId,
  'waiter_name': waiterName,
  'pax': pax,
  'cover_count': coverCount,
  'settlement_no': settlementNo,
};

List<ReportBill> parse(List<Map<String, dynamic>> rows) =>
    reportBillsFromRows(rows, toWall: (d) => d);

void main() {
  group('bills from rows', () {
    test('sales are after discount and before GST', () {
      final b = parse([row('1', subtotal: 200, discount: 30)]).single;
      expect(b.sales, 170);
      expect(b.discount, 30);
    });

    test('unsettled (open) bills are not sales', () {
      expect(parse([row('1', status: 'open')]), isEmpty);
    });

    test('a combined bill counts once, with its guests and covers once', () {
      final bills = parse([
        row('1', session: 's', pax: 5, coverCount: 2, settlementNo: 'B-1'),
        row(
          '2',
          session: 's',
          subtotal: 50,
          pax: 5,
          coverCount: 2,
          settlementNo: 'B-1',
        ),
      ]);
      expect(bills, hasLength(1));
      expect(bills.single.sales, 150);
      expect(bills.single.guests, 5);
      expect(bills.single.covers, 2);
      expect(bills.single.number, 'B-1');
    });

    test('a settlement number left from a pre-bill does not merge covers '
        'settled separately', () {
      final bills = parse([
        row('1', session: 's', settlementNo: 'B-1'),
        row('2', session: 's', settlementNo: 'B-1'),
      ]);
      expect(bills, hasLength(2));
    });

    test('old bills without table columns use the session table', () {
      final b = parse([
        {
          ...row('1', tableId: null, tableName: null, pax: null),
          'table_session': {
            'table_master': {'table_number': 7},
          },
        },
      ]).single;
      expect(b.tableName, '7');
      expect(b.guests, 0);
      expect(b.covers, 1);
    });
  });

  test('old bills join the table that has the same number', () {
    final linked = linkTables(
      parse([row('1', tableId: null, tableName: '7'), row('2')]),
      {'7': 't7'},
    );
    expect(linked.map((b) => b.tableKey), ['t7', 't1']);
  });

  test('chart axes end on a round number', () {
    expect(niceMax(1010), 2000);
    expect(niceMax(180), 200);
    expect(niceMax(0), 4);
  });

  group('date ranges', () {
    final now = DateTime(2026, 12, 5, 18, 30);

    test('presets are half-open whole days', () {
      expect(
        reportRange(ReportPreset.today, now),
        ReportRange(DateTime(2026, 12, 5), DateTime(2026, 12, 6)),
      );
      expect(
        reportRange(ReportPreset.yesterday, now),
        ReportRange(DateTime(2026, 12, 4), DateTime(2026, 12, 5)),
      );
      expect(
        reportRange(ReportPreset.last7Days, now),
        ReportRange(DateTime(2026, 11, 29), DateTime(2026, 12, 6)),
      );
      expect(
        reportRange(ReportPreset.thisMonth, now),
        ReportRange(DateTime(2026, 12), DateTime(2026, 12, 6)),
      );
      expect(
        reportRange(ReportPreset.lastMonth, now),
        ReportRange(DateTime(2026, 11), DateTime(2026, 12)),
      );
    });

    test('custom includes the last day and accepts reversed dates', () {
      expect(
        reportRange(
          ReportPreset.custom,
          now,
          from: DateTime(2026, 12, 3),
          to: DateTime(2026, 12, 1),
        ),
        ReportRange(DateTime(2026, 12), DateTime(2026, 12, 4)),
      );
    });
  });

  group('summaries', () {
    final bills = parse([
      row('1', session: 'a', subtotal: 300, pax: 3),
      row('2', session: 'a', subtotal: 100, pax: 1),
      row('3', subtotal: 100, waiterId: null, waiterName: null, tableId: 't2'),
      row('4', subtotal: 999, status: 'cancelled'),
    ]);

    test('totals leave cancelled bills out and count them', () {
      final t = summarise(bills);
      expect(t.sales, 500);
      expect(t.bills, 3);
      expect(t.guests, 6);
      expect(t.sittings, 2);
      expect(t.cancelled, 1);
      expect(t.perGuest, closeTo(83.33, 0.01));
    });

    test('empty input gives zeros, not NaN', () {
      final t = summarise(const []);
      expect(t.perGuest, 0);
      expect(t.avgBill, 0);
      expect(t.guestsPerSitting, 0);
    });

    test('waiter rows include "No waiter" and add up to the total', () {
      final rows = groupByWaiter(bills);
      expect(rows.map((r) => r.key), ['w1', noWaiterKey]);
      expect(rows.first.name, 'Ravi');
      expect(rows.first.total.sales, 400);
      expect(rows.last.name, 'No waiter');
      expect(rows.fold<double>(0, (s, r) => s + r.total.sales), 500);
    });

    test('table rows count sittings and covers', () {
      final t1 = groupByTable(bills).firstWhere((r) => r.key == 't1');
      expect(t1.total.sittings, 1);
      expect(t1.total.covers, 2);
      expect(t1.total.guestsPerSitting, 4);
    });
  });

  group('trend', () {
    test('a longer range has one bucket per day, including empty days', () {
      final t = buildTrend(
        parse([row('1', at: '2026-12-03T13:00:00')]),
        ReportRange(DateTime(2026, 12), DateTime(2026, 12, 4)),
      );
      expect(t.hourly, isFalse);
      expect(t.buckets, hasLength(3));
      expect(t.series.single.sales, [0, 0, 100]);
    });

    test('a single day is shown by hour', () {
      final t = buildTrend(
        parse([row('1', at: '2026-12-05T09:15:00')]),
        ReportRange(DateTime(2026, 12, 5), DateTime(2026, 12, 6)),
      );
      expect(t.hourly, isTrue);
      expect(t.buckets.first.hour, 9);
      expect(t.series.single.sales.first, 100);
      expect(t.series.single.guests.first, 2);
    });
  });

  group('fetching every bill', () {
    // The server returns the newest rows first and caps the page size.
    final all = [
      for (var i = 5; i >= 1; i--) row('$i', at: '2026-12-0${i}T10:00:00'),
    ];
    Future<List<Map<String, dynamic>>> page(DateTime end) async => all
        .where((r) => !DateTime.parse(r['bill_date'] as String).isAfter(end))
        .take(2)
        .toList();

    test('keeps asking for older rows until nothing new comes back', () async {
      final got = await fetchAllBillRows(page, DateTime(2026, 12, 31));
      expect(got.map((r) => r['id']), ['5', '4', '3', '2', '1']);
    });
  });
}
