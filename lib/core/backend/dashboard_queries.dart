/// Dashboard totals, grouped in the database. Plain SQL that runs on both the
/// restaurant's MySQL and the on-device offline store.
library;

typedef SqlRows =
    Future<List<Map<String, dynamic>>> Function(
      String sql, [
      Map<String, dynamic>? params,
    ]);

/// [since] is when the current business day started.
Future<Map<String, dynamic>> dashboardSummaryFromSql(
  SqlRows rows,
  String companyId, {
  required DateTime since,
  DateTime? now,
}) async {
  const day = Duration(days: 1);
  final today = {'c': companyId, 's': since};
  const paidToday =
      "b.company_id = :c AND b.status = 'paid' AND b.bill_date >= :s";

  final results = await Future.wait([
    rows(
      'SELECT b.payment_mode AS mode, b.payment_ref AS ref, COUNT(*) AS bills, '
      'SUM(b.total_amount) AS total FROM bill_master b '
      'WHERE $paidToday GROUP BY b.payment_mode, b.payment_ref',
      today,
    ),
    rows(
      'SELECT b.waiter_id, SUM(b.total_amount) AS total FROM bill_master b '
      'WHERE $paidToday AND b.waiter_id IS NOT NULL GROUP BY b.waiter_id',
      today,
    ),
    rows(
      'SELECT bi.item_name_snapshot AS name, SUM(bi.qty) AS qty '
      'FROM bill_master b JOIN bill_item bi ON bi.bill_id = b.id '
      'WHERE $paidToday GROUP BY bi.item_name_snapshot ORDER BY qty DESC LIMIT 3',
      today,
    ),
    rows(
      'SELECT SUM(total_amount) AS total FROM bill_master '
      "WHERE company_id = :c AND status = 'paid' AND bill_date >= :a AND bill_date < :b",
      {
        'c': companyId,
        'a': since.subtract(day),
        'b': (now ?? DateTime.now()).toUtc().subtract(day),
      },
    ),
    rows(
      'SELECT b.id, b.bill_number, b.bill_date, b.total_amount, b.payment_mode, '
      'b.status, b.waiter_name, COALESCE(b.table_name, t.table_number) AS table_name '
      'FROM bill_master b '
      'LEFT JOIN table_session s ON s.id = b.table_session_id '
      'LEFT JOIN table_master t ON t.id = s.table_id '
      "WHERE b.company_id = :c AND b.status IN ('paid', 'cancelled') "
      'ORDER BY b.bill_date DESC LIMIT 10',
      {'c': companyId},
    ),
  ]);

  final recent = results[4];
  final lines = <String, List<Map<String, dynamic>>>{};
  if (recent.isNotEmpty) {
    for (final i in await rows(
      'SELECT bill_id, item_name_snapshot, qty, gross_amount FROM bill_item '
      'WHERE bill_id IN (${[for (var n = 0; n < recent.length; n++) ':b$n'].join(', ')})',
      {for (var n = 0; n < recent.length; n++) 'b$n': recent[n]['id']},
    )) {
      (lines['${i['bill_id']}'] ??= []).add(i);
    }
  }

  return {
    'payments': results[0],
    'waiters': results[1],
    'top': results[2],
    'yesterday': results[3].firstOrNull?['total'] ?? 0,
    'recent': [
      for (final b in recent)
        {...b, 'bill_item': lines['${b['id']}'] ?? const []},
    ],
  };
}
