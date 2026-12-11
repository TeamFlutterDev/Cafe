import 'package:cafe/core/backend/dashboard_queries.dart';
import 'package:cafe/core/local/offline_db.dart';
import 'package:cafe/models/dashboard.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late OfflineDb db;
  final since = DateTime.utc(2026, 12, 11, 4);
  final now = DateTime.utc(2026, 12, 11, 12);

  setUp(() async {
    db = await OfflineDb.openInMemory();
    Future<void> bill(
      String id,
      DateTime at,
      num total, {
      String status = 'paid',
      String mode = 'cash',
      String company = 'c1',
    }) async {
      await db.exec(
        'INSERT INTO bill_master (id, company_id, billed_by, bill_number, bill_date, '
        'total_amount, payment_mode, status, table_name, waiter_id) VALUES '
        "(:id, :c, 'u', :id, :d, :t, :m, :s, 'T1', 'w1')",
        {'id': id, 'c': company, 'd': at, 't': total, 'm': mode, 's': status},
      );
      await db.exec(
        'INSERT INTO bill_item (id, bill_id, item_name_snapshot, rate_snapshot, qty, '
        "gross_amount) VALUES (:id, :b, 'Tea', 10, 2, 20)",
        {'id': 'i$id', 'b': id},
      );
    }

    await bill('b1', now.subtract(const Duration(hours: 1)), 100, mode: 'upi');
    await bill('b2', now.subtract(const Duration(hours: 2)), 50);
    await bill(
      'b3',
      now.subtract(const Duration(hours: 3)),
      70,
      status: 'cancelled',
    );
    await bill('y1', now.subtract(const Duration(days: 1, hours: 1)), 60);
    await bill('x1', now, 999, company: 'other');
  });
  tearDown(() => db.close());

  test('totals only this company, today, paid bills', () async {
    final s = DashSummary.fromJson(
      await dashboardSummaryFromSql(db.rows, 'c1', since: since, now: now),
    );
    expect((s.sales, s.payments['upi'], s.payments['cash']), (150, 100, 50));
    expect((s.yesterday, s.waiterSales['w1']), (60, 150));
    expect((s.topItems.single.name, s.topItems.single.qty), ('Tea', 4));
  });

  test('lists recent bills newest first with their lines', () async {
    final s = DashSummary.fromJson(
      await dashboardSummaryFromSql(db.rows, 'c1', since: since, now: now),
    );
    expect(s.recent.map((b) => b.number), ['b1', 'b2', 'b3', 'y1']);
    expect(s.recent[2].cancelled, isTrue);
    expect(s.recent.first.table, 'T1');
    expect(s.recent.first.items.single.amount, 20);
  });
}
