/// Pure calculations behind the Waiter-wise sales and Table-wise covers
/// reports (locked preview `waiter_table_reports_preview.html`).
///
/// Sales = after discount, before GST. Cancelled bills are left out and
/// counted. The waiter is the one saved on the bill.
library;

const String noWaiterKey = 'none';
const String noTableKey = 'none';

/// One bill as a report sees it. A combined bill is stored as one row per
/// cover; those rows are merged here into a single bill.
class ReportBill {
  const ReportBill({
    required this.id,
    required this.number,
    required this.at,
    required this.sales,
    required this.discount,
    required this.guests,
    required this.covers,
    required this.paymentMode,
    required this.cancelled,
    this.sittingId,
    this.tableId,
    this.tableName,
    this.waiterId,
    this.waiterName,
    this.coverNumber,
  });

  final String id;
  final String number;
  final DateTime at;
  final double sales;
  final double discount;
  final int guests;
  final int covers;
  final String paymentMode;
  final bool cancelled;
  final String? sittingId;
  final String? tableId;
  final String? tableName;
  final String? waiterId;
  final String? waiterName;
  final int? coverNumber;

  ReportBill withTableId(String id) => ReportBill(
    id: this.id,
    number: number,
    at: at,
    sales: sales,
    discount: discount,
    guests: guests,
    covers: covers,
    paymentMode: paymentMode,
    cancelled: cancelled,
    sittingId: sittingId,
    tableId: id,
    tableName: tableName,
    waiterId: waiterId,
    waiterName: waiterName,
    coverNumber: coverNumber,
  );

  String get waiterKey => waiterId ?? noWaiterKey;
  String get tableKey => tableId ?? tableName ?? noTableKey;
}

/// Turns `getBills` rows into report bills. [toWall] converts the stored
/// timestamp to the restaurant's clock (it differs between Cloud and Local).
/// Open (unsettled) bills are not sales yet and are skipped.
List<ReportBill> reportBillsFromRows(
  Iterable<Map<String, dynamic>> rows, {
  required DateTime Function(DateTime) toWall,
}) {
  final groups = <String, List<Map<String, dynamic>>>{};
  for (final r in rows) {
    final status = _text(r['status'])?.toLowerCase();
    if (status == 'open' || _text(r['bill_date']) == null) continue;
    // A pre-bill can leave `settlement_no` behind on covers that were later
    // settled separately, so only rows marked as covering several covers merge.
    final combined =
        _int(r['cover_count']) > 1 && _text(r['settlement_no']) != null;
    final key = combined
        ? '${r['table_session_id']}|${r['settlement_no']}'
        : '${r['id']}';
    (groups[key] ??= []).add(r);
  }
  return [for (final g in groups.values) _merge(g, toWall)];
}

ReportBill _merge(
  List<Map<String, dynamic>> rows,
  DateTime Function(DateTime) toWall,
) {
  final live = rows.where((r) => !_isCancelled(r)).toList();
  final used = live.isEmpty ? rows : live;
  final first = used.first;
  final session = first['table_session'];
  final master = session is Map ? session['table_master'] : null;
  final cover = first['table_cover'];
  final coverCount = _int(first['cover_count']);
  return ReportBill(
    id: '${first['id']}',
    number:
        _text(first['settlement_no']) != null && coverCount > 1
        ? _text(first['settlement_no'])!
        : _text(first['bill_number']) ?? '',
    at: toWall(DateTime.parse(_text(first['bill_date'])!)),
    sales: used.fold(0, (s, r) {
      final net = _num(r['subtotal']) - _num(r['discount_amount']);
      return s + (net < 0 ? 0 : net);
    }),
    discount: used.fold(0, (s, r) => s + _num(r['discount_amount'])),
    // Every row of a combined bill carries the whole group's pax.
    guests: _int(first['pax']),
    covers: coverCount < 1 ? 1 : coverCount,
    paymentMode: _text(first['payment_mode']) ?? '',
    cancelled: live.isEmpty,
    sittingId: _text(first['table_session_id']),
    tableId: _text(first['table_id']),
    tableName:
        _text(first['table_name']) ??
        (master is Map ? _text(master['table_number']) : null),
    waiterId: _text(first['waiter_id']),
    waiterName: _text(first['waiter_name']),
    coverNumber: coverCount > 1 || cover is! Map
        ? null
        : _int(cover['cover_number']),
  );
}

bool _isCancelled(Map<String, dynamic> r) {
  final s = _text(r['status'])?.toLowerCase();
  return r['is_voided'] == true ||
      s == 'cancelled' ||
      s == 'void' ||
      s == 'cancel';
}

String? _text(Object? v) {
  final s = v?.toString().trim();
  return s == null || s.isEmpty ? null : s;
}

double _num(Object? v) => v is num ? v.toDouble() : 0;
int _int(Object? v) => v is num ? v.toInt() : 0;

/// Bills saved before the table id was recorded only know the table number;
/// give them the id so they land in the same row as newer bills.
List<ReportBill> linkTables(
  List<ReportBill> bills,
  Map<String, String> idByNumber,
) => [
  for (final b in bills)
    b.tableId == null && idByNumber[b.tableName] != null
        ? b.withTableId(idByNumber[b.tableName]!)
        : b,
];

// ─── Date ranges ─────────────────────────────────────────

enum ReportPreset {
  today('Today'),
  yesterday('Yesterday'),
  last7Days('Last 7 days'),
  thisMonth('This month'),
  lastMonth('Last month'),
  custom('Custom…');

  const ReportPreset(this.label);
  final String label;
}

/// Whole days: [from] is included, [until] is not.
class ReportRange {
  const ReportRange(this.from, this.until);
  final DateTime from;
  final DateTime until;

  DateTime get lastDay => DateTime(until.year, until.month, until.day - 1);

  @override
  bool operator ==(Object other) =>
      other is ReportRange && other.from == from && other.until == until;

  @override
  int get hashCode => Object.hash(from, until);

  @override
  String toString() => 'ReportRange($from, $until)';
}

ReportRange reportRange(
  ReportPreset preset,
  DateTime now, {
  DateTime? from,
  DateTime? to,
}) {
  // Built from calendar fields so a daylight-saving day can't shift it.
  DateTime day(int offset) => DateTime(now.year, now.month, now.day + offset);
  switch (preset) {
    case ReportPreset.today:
      return ReportRange(day(0), day(1));
    case ReportPreset.yesterday:
      return ReportRange(day(-1), day(0));
    case ReportPreset.last7Days:
      return ReportRange(day(-6), day(1));
    case ReportPreset.thisMonth:
      return ReportRange(DateTime(now.year, now.month), day(1));
    case ReportPreset.lastMonth:
      return ReportRange(
        DateTime(now.year, now.month - 1),
        DateTime(now.year, now.month),
      );
    case ReportPreset.custom:
      var a = from ?? day(-6);
      var b = to ?? day(0);
      if (b.isBefore(a)) (a, b) = (b, a);
      return ReportRange(
        DateTime(a.year, a.month, a.day),
        DateTime(b.year, b.month, b.day + 1),
      );
  }
}

// ─── Summaries ───────────────────────────────────────────

class ReportTotals {
  const ReportTotals({
    this.sales = 0,
    this.discount = 0,
    this.bills = 0,
    this.covers = 0,
    this.guests = 0,
    this.sittings = 0,
    this.tables = 0,
    this.cancelled = 0,
  });

  final double sales;
  final double discount;
  final int bills;
  final int covers;
  final int guests;
  final int sittings;
  final int tables;
  final int cancelled;

  double get avgBill => bills == 0 ? 0 : sales / bills;
  double get perGuest => guests == 0 ? 0 : sales / guests;
  double get guestsPerSitting => sittings == 0 ? 0 : guests / sittings;
}

ReportTotals summarise(Iterable<ReportBill> bills) {
  var sales = 0.0, discount = 0.0;
  var count = 0, covers = 0, guests = 0, cancelled = 0;
  final sittings = <String>{};
  final tables = <String>{};
  for (final b in bills) {
    if (b.cancelled) {
      cancelled++;
      continue;
    }
    count++;
    sales += b.sales;
    discount += b.discount;
    covers += b.covers;
    guests += b.guests;
    if (b.tableKey != noTableKey) {
      tables.add(b.tableKey);
      sittings.add(b.sittingId ?? b.id);
    }
  }
  return ReportTotals(
    sales: sales,
    discount: discount,
    bills: count,
    covers: covers,
    guests: guests,
    sittings: sittings.length,
    tables: tables.length,
    cancelled: cancelled,
  );
}

class ReportRow {
  const ReportRow({
    required this.key,
    required this.name,
    required this.total,
  });

  final String key;
  final String name;
  final ReportTotals total;
}

/// Highest sales first, "No waiter" always last.
List<ReportRow> groupByWaiter(Iterable<ReportBill> bills) {
  final rows = _group(
    bills,
    (b) => b.waiterKey,
    (b) => b.waiterId == null ? 'No waiter' : b.waiterName ?? 'Waiter',
  );
  rows.sort((a, b) {
    final aNone = a.key == noWaiterKey, bNone = b.key == noWaiterKey;
    if (aNone != bNone) return aNone ? 1 : -1;
    return b.total.sales.compareTo(a.total.sales);
  });
  return rows;
}

/// Takeaway bills (no table) are not part of the table report.
List<ReportRow> groupByTable(Iterable<ReportBill> bills) {
  final rows = _group(
    bills.where((b) => b.tableKey != noTableKey),
    (b) => b.tableKey,
    (b) => b.tableName ?? '—',
  );
  rows.sort((a, b) => b.total.guests.compareTo(a.total.guests));
  return rows;
}

List<ReportRow> _group(
  Iterable<ReportBill> bills,
  String Function(ReportBill) keyOf,
  String Function(ReportBill) nameOf,
) {
  final groups = <String, List<ReportBill>>{};
  for (final b in bills.where((b) => !b.cancelled)) {
    (groups[keyOf(b)] ??= []).add(b);
  }
  return [
    for (final e in groups.entries)
      ReportRow(
        key: e.key,
        name: nameOf(e.value.first),
        total: summarise(e.value),
      ),
  ];
}

// ─── Trend ───────────────────────────────────────────────

class TrendBucket {
  const TrendBucket({required this.day, this.hour});
  final DateTime day;
  final int? hour;
}

class TrendSeries {
  const TrendSeries({
    required this.key,
    required this.name,
    required this.sales,
    required this.guests,
  });

  final String key;
  final String name;
  final List<double> sales;
  final List<double> guests;
}

class TrendData {
  const TrendData({
    required this.hourly,
    required this.buckets,
    required this.series,
  });

  final bool hourly;
  final List<TrendBucket> buckets;
  final List<TrendSeries> series;
}

/// One line per waiter: by day, or by hour when the range is a single day.
TrendData buildTrend(List<ReportBill> bills, ReportRange range) {
  final live = bills.where((b) => !b.cancelled).toList();
  final hourly = !range.lastDay.isAfter(range.from);
  final buckets = <TrendBucket>[];
  if (hourly) {
    if (live.isNotEmpty) {
      final hours = live.map((b) => b.at.hour).toList()..sort();
      for (var h = hours.first; h <= hours.last; h++) {
        buckets.add(TrendBucket(day: range.from, hour: h));
      }
    }
  } else {
    for (
      var d = range.from;
      d.isBefore(range.until);
      d = DateTime(d.year, d.month, d.day + 1)
    ) {
      buckets.add(TrendBucket(day: d));
    }
  }
  int indexOf(ReportBill b) => buckets.indexWhere(
    (k) => hourly
        ? k.hour == b.at.hour
        : k.day == DateTime(b.at.year, b.at.month, b.at.day),
  );

  return TrendData(
    hourly: hourly,
    buckets: buckets,
    series: [
      for (final row in groupByWaiter(live))
        () {
          final sales = List<double>.filled(buckets.length, 0);
          final guests = List<double>.filled(buckets.length, 0);
          for (final b in live.where((b) => b.waiterKey == row.key)) {
            final i = indexOf(b);
            if (i < 0) continue;
            sales[i] += b.sales;
            guests[i] += b.guests;
          }
          return TrendSeries(
            key: row.key,
            name: row.name,
            sales: sales,
            guests: guests,
          );
        }(),
    ],
  );
}

// ─── Loading ─────────────────────────────────────────────

/// Reads every bill row up to [end]. The server returns the newest rows first
/// and limits how many come back at once (1000 on Supabase), so keep asking for
/// rows up to the oldest one received until nothing new arrives.
Future<List<Map<String, dynamic>>> fetchAllBillRows(
  Future<List<Map<String, dynamic>>> Function(DateTime end) fetch,
  DateTime end,
) async {
  final seen = <Object?>{};
  final all = <Map<String, dynamic>>[];
  var cursor = end;
  while (true) {
    final page = await fetch(cursor);
    final fresh = page.where((r) => seen.add(r['id'])).toList();
    if (fresh.isEmpty) return all;
    all.addAll(fresh);
    cursor = DateTime.parse(page.last['bill_date'] as String);
  }
}
