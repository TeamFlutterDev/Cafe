/// On-device SQLite mirror of the restaurant's local MySQL database, plus the
/// offline outbox (`sync_outbox`) and pull cursors (`sync_meta`).
///
/// Uses `sqflite` on phones and `sqflite_common_ffi` on Windows/macOS/Linux.
/// Rows come back in the same Dart shapes as `LocalDb`: booleans are `bool`,
/// JSON columns are decoded, and timestamps are UTC ISO-8601 strings.
library;

import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import 'sqlite_factory.dart';

/// Boolean columns across the local schema (stored as 0/1 in SQLite).
const Set<String> kOfflineBoolColumns = {
  'has_gst',
  'has_table_management',
  'has_item_variants',
  'is_active',
  'is_verified',
  'show_item_images',
  'has_buffet_master',
  'kids_under_5_free',
  'bill_include_fy',
  'takeaway_separate_series',
  'ask_pax',
  'allow_custom_discount',
  'item_timings_enabled',
  'prices_include_gst',
  'cut_paper',
  'open_drawer',
  'beep',
  'print_gstin',
  'print_hsn',
  'print_qr_code',
  'auto_print_kot',
  'auto_print_bill',
  'show_fssai',
  'show_table',
  'show_waiter',
  'show_pax',
  'show_tax_breakup',
  'kot_big_table',
  'kot_show_waiter',
  'kot_notes_bold',
  'kot_use_kitchen_name',
  'print_cancel_slip',
  'mark_duplicate_reprint',
  'user_active',
  'is_login',
  'is_waiter',
  'can_view_dashboard',
  'can_create_bill',
  'can_edit_bill',
  'can_cancel_bill',
  'can_apply_discount',
  'can_manage_items',
  'can_manage_tables',
  'can_view_reports',
  'can_manage_users',
  'can_manage_settings',
  'can_void_items',
  'can_manage_stock',
  'can_change_waiter',
  'can_give_discount',
  'can_cancel_items',
  'can_reprint',
  'dark_mode',
  'has_variants',
  'is_taxable',
  'is_rate_inclusive',
  'is_featured',
  'is_recommended',
  'stock_enabled',
  'unlimited_stock',
  'online_visible',
  'qr_visible',
  'self_order_visible',
  'dine_in_available',
  'takeaway_available',
  'delivery_available',
  'is_available',
  'is_default',
  'is_printed',
  'out_of_time',
  'is_occupied',
  'has_printed_bill',
  'is_low_stock',
};

/// JSON columns across the local schema (stored as JSON text in SQLite).
const Set<String> kOfflineJsonColumns = {
  'discount_presets',
  'cancel_reasons',
  'payment_modes',
  'manager_approval',
  'permissions',
  'overrides',
};

abstract interface class OfflineSqlRunner {
  Future<List<Map<String, dynamic>>> rows(
    String sql, [
    Map<String, dynamic>? params,
  ]);
  Future<Map<String, dynamic>?> one(
    String sql, [
    Map<String, dynamic>? params,
  ]);
  Future<int> exec(String sql, [Map<String, dynamic>? params]);
}

class _SqliteExecutor implements OfflineSqlRunner {
  _SqliteExecutor(this._db);
  final DatabaseExecutor _db;

  @override
  Future<List<Map<String, dynamic>>> rows(
    String sql, [
    Map<String, dynamic>? params,
  ]) async {
    final compiled = compileNamedSql(sql, params);
    final raw = await _db.rawQuery(compiled.sql, compiled.args);
    return [for (final r in raw) decodeOfflineRow(r)];
  }

  @override
  Future<Map<String, dynamic>?> one(
    String sql, [
    Map<String, dynamic>? params,
  ]) async {
    final list = await rows(sql, params);
    return list.isEmpty ? null : list.first;
  }

  @override
  Future<int> exec(String sql, [Map<String, dynamic>? params]) async {
    final compiled = compileNamedSql(sql, params);
    final upper = compiled.sql.trimLeft().toUpperCase();
    if (upper.startsWith('INSERT') || upper.startsWith('REPLACE')) {
      await _db.rawInsert(compiled.sql, compiled.args);
      return 1;
    }
    if (upper.startsWith('UPDATE')) {
      return _db.rawUpdate(compiled.sql, compiled.args);
    }
    if (upper.startsWith('DELETE')) {
      return _db.rawDelete(compiled.sql, compiled.args);
    }
    await _db.execute(compiled.sql, compiled.args);
    return 0;
  }
}

/// Converts `:name` named parameters (outside `'...'` literals) to `?` args.
({String sql, List<Object?> args}) compileNamedSql(
  String sql,
  Map<String, dynamic>? params,
) {
  if (params == null || !sql.contains(':')) {
    return (sql: sql, args: const []);
  }
  final out = StringBuffer();
  final args = <Object?>[];
  var i = 0;
  while (i < sql.length) {
    final ch = sql[i];
    if (ch == "'") {
      out.write(ch);
      i++;
      while (i < sql.length) {
        final c = sql[i];
        out.write(c);
        i++;
        if (c == "'" && i < sql.length && sql[i] == "'") {
          out.write("'");
          i++;
        } else if (c == "'") {
          break;
        }
      }
      continue;
    }
    if (ch == ':' && i + 1 < sql.length && _isIdentStart(sql.codeUnitAt(i + 1))) {
      var end = i + 2;
      while (end < sql.length && _isIdentChar(sql.codeUnitAt(end))) {
        end++;
      }
      final name = sql.substring(i + 1, end);
      if (params.containsKey(name)) {
        out.write('?');
        args.add(encodeOfflineParam(params[name]));
        i = end;
        continue;
      }
    }
    out.write(ch);
    i++;
  }
  return (sql: out.toString(), args: args);
}

bool _isIdentStart(int c) =>
    (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95;

bool _isIdentChar(int c) => _isIdentStart(c) || (c >= 48 && c <= 57);

Object? encodeOfflineParam(dynamic v) {
  if (v == null) return null;
  if (v is bool) return v ? 1 : 0;
  if (v is DateTime) return v.toUtc().toIso8601String();
  if (v is Map || v is List) return jsonEncode(v);
  return v;
}

Map<String, dynamic> decodeOfflineRow(Map<String, Object?> row) {
  final out = <String, dynamic>{};
  for (final e in row.entries) {
    final k = e.key;
    final v = e.value;
    if (v == null) {
      out[k] = null;
    } else if (kOfflineBoolColumns.contains(k) && v is num) {
      out[k] = v != 0;
    } else if (kOfflineJsonColumns.contains(k) && v is String) {
      try {
        out[k] = jsonDecode(v);
      } on FormatException {
        out[k] = v;
      }
    } else {
      out[k] = v;
    }
  }
  return out;
}

class OfflineDb implements OfflineSqlRunner {
  OfflineDb._(this._db);

  final Database _db;
  final Map<String, Set<String>> _columns = {};
  final Map<String, List<String>> _primaryKeys = {};

  static const int _schemaVersion = 1;

  /// Opens (and initializes if needed) the persistent offline SQLite mirror.
  static Future<OfflineDb> open({String fileName = 'rasabhojan_offline.db'}) async {
    final factory = await resolveSqliteFactory();
    final path = await defaultOfflineDbPath(fileName);
    await deleteDbDirectoryIfNeeded(path);
    final db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: _schemaVersion,
        onConfigure: (d) async {
          await d.execute('PRAGMA foreign_keys = OFF');
        },
        onCreate: (d, _) => _createTables(d),
        onOpen: (d) => _createTables(d),
      ),
    );
    return OfflineDb._(db);
  }

  /// Opens an isolated in-memory SQLite mirror (used in tests).
  static Future<OfflineDb> openInMemory() async {
    final factory = await resolveSqliteFactory();
    final db = await factory.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: _schemaVersion,
        singleInstance: false,
        onConfigure: (d) async {
          await d.execute('PRAGMA foreign_keys = OFF');
        },
        onCreate: (d, _) => _createTables(d),
      ),
    );
    return OfflineDb._(db);
  }

  Future<void> close() => _db.close();

  @override
  Future<List<Map<String, dynamic>>> rows(
    String sql, [
    Map<String, dynamic>? params,
  ]) => _SqliteExecutor(_db).rows(sql, params);

  @override
  Future<Map<String, dynamic>?> one(
    String sql, [
    Map<String, dynamic>? params,
  ]) => _SqliteExecutor(_db).one(sql, params);

  @override
  Future<int> exec(String sql, [Map<String, dynamic>? params]) =>
      _SqliteExecutor(_db).exec(sql, params);

  Future<T> transaction<T>(
    Future<T> Function(OfflineSqlRunner tx) action,
  ) => _db.transaction((txn) => action(_SqliteExecutor(txn)));

  static final _ident = RegExp(r'^[a-z][a-z0-9_]*$');

  Future<Set<String>> writableColumns(
    String table, {
    OfflineSqlRunner? via,
  }) async {
    final cached = _columns[table];
    if (cached != null) return cached;
    final info = await (via ?? this).rows('PRAGMA table_info("$table")');
    final cols = {for (final r in info) r['name'] as String};
    return _columns[table] = cols;
  }

  Future<List<String>> primaryKey(
    String table, {
    OfflineSqlRunner? via,
  }) async {
    final cached = _primaryKeys[table];
    if (cached != null) return cached;
    final info = await (via ?? this).rows('PRAGMA table_info("$table")');
    final pk = [
      for (final r in info)
        if ((r['pk'] as int? ?? 0) > 0) r,
    ]..sort((a, b) => (a['pk'] as int).compareTo(b['pk'] as int));
    return _primaryKeys[table] = [for (final r in pk) r['name'] as String];
  }

  Future<void> save(
    String table,
    Map<String, dynamic> data, {
    OfflineSqlRunner? via,
    bool upsert = false,
  }) async {
    assert(_ident.hasMatch(table), 'bad table name $table');
    final runner = via ?? this;
    final cols = await writableColumns(table, via: runner);
    final known = <String, dynamic>{};
    for (final e in data.entries) {
      if (cols.contains(e.key)) known[e.key] = e.value;
    }
    if (known.isEmpty) return;

    final keys = known.keys.toList();
    final colsSql = keys.map((k) => '"$k"').join(', ');
    final valsSql = keys.map((k) => ':$k').join(', ');

    if (upsert) {
      final pk = await primaryKey(table, via: runner);
      if (pk.isNotEmpty && pk.every(known.containsKey)) {
        final conflictTarget = pk.map((k) => '"$k"').join(', ');
        final changing = keys.where((k) => !pk.contains(k)).toList();
        if (changing.isEmpty) {
          await runner.exec(
            'INSERT INTO "$table" ($colsSql) VALUES ($valsSql) '
            'ON CONFLICT ($conflictTarget) DO NOTHING',
            known,
          );
          return;
        }
        final updates = changing.map((k) => '"$k" = excluded."$k"').join(', ');
        await runner.exec(
          'INSERT INTO "$table" ($colsSql) VALUES ($valsSql) '
          'ON CONFLICT ($conflictTarget) DO UPDATE SET $updates',
          known,
        );
        return;
      }
    }
    await runner.exec(
      'INSERT INTO "$table" ($colsSql) VALUES ($valsSql)',
      known,
    );
  }

  Future<int> updateWhere(
    String table,
    Map<String, dynamic> data,
    String where,
    Map<String, dynamic> whereParams, {
    OfflineSqlRunner? via,
  }) async {
    assert(_ident.hasMatch(table), 'bad table name $table');
    final runner = via ?? this;
    final cols = await writableColumns(table, via: runner);
    final known = <String, dynamic>{};
    for (final e in data.entries) {
      if (cols.contains(e.key)) known[e.key] = e.value;
    }
    if (known.isEmpty) return 0;
    final sets = known.keys.map((k) => '"$k" = :set_$k').join(', ');
    return runner.exec(
      'UPDATE "$table" SET $sets WHERE $where',
      {for (final e in known.entries) 'set_${e.key}': e.value, ...whereParams},
    );
  }

  /// Removes synced transaction records older than [age] from the device mirror.
  /// Any row referenced by a `pending` or `failed` outbox item is NEVER deleted.
  Future<int> purgeSyncedOlderThan(
    Duration age, {
    DateTime? now,
  }) async {
    final cutoff = (now ?? DateTime.now().toUtc()).subtract(age).toUtc().toIso8601String();
    return transaction((tx) async {
      final lockedOutbox = await tx.rows(
        "SELECT payload_json FROM sync_outbox WHERE status IN ('pending', 'failed')",
      );
      final protectedIds = <String>{};
      for (final row in lockedOutbox) {
        final raw = row['payload_json'] as String?;
        if (raw == null || raw.isEmpty) continue;
        try {
          final ops = jsonDecode(raw) as List<dynamic>;
          for (final op in ops) {
            if (op is Map<String, dynamic>) {
              final data = op['data'];
              if (data is Map<String, dynamic> && data['id'] is String) {
                protectedIds.add(data['id'] as String);
              }
              if (op['id'] is String) {
                protectedIds.add(op['id'] as String);
              }
            }
          }
        } on Object {
          // keep safe
        }
      }

      // Identify closed/paid/cancelled sessions & bills older than cutoff.
      final oldBills = await tx.rows(
        "SELECT id, table_session_id FROM bill_master "
        "WHERE status IN ('paid', 'cancelled') AND bill_date < :c",
        {'c': cutoff},
      );
      var removed = 0;
      for (final b in oldBills) {
        final bid = b['id'] as String;
        if (protectedIds.contains(bid)) continue;
        final children = await tx.rows(
          'SELECT id FROM bill_item WHERE bill_id = :b',
          {'b': bid},
        );
        if (children.any((c) => protectedIds.contains(c['id']))) continue;
        final kots = await tx.rows(
          'SELECT id FROM kot_master WHERE bill_id = :b',
          {'b': bid},
        );
        if (kots.any((k) => protectedIds.contains(k['id']))) continue;

        final kotIds = [for (final k in kots) k['id'] as String];
        for (final kid in kotIds) {
          final kItems = await tx.rows('SELECT id FROM kot_item WHERE kot_id = :k', {'k': kid});
          if (kItems.any((ki) => protectedIds.contains(ki['id']))) continue;
          await tx.exec('DELETE FROM kot_item WHERE kot_id = :k', {'k': kid});
          await tx.exec('DELETE FROM kot_master WHERE id = :k', {'k': kid});
        }
        await tx.exec('DELETE FROM bill_cover WHERE bill_id = :b', {'b': bid});
        await tx.exec('DELETE FROM bill_item WHERE bill_id = :b', {'b': bid});
        removed += await tx.exec('DELETE FROM bill_master WHERE id = :b', {'b': bid});
      }

      // Closed sessions with no remaining bills.
      final oldSessions = await tx.rows(
        "SELECT id FROM table_session WHERE status IN ('billed', 'closed') "
        "AND COALESCE(closed_at, opened_at) < :c",
        {'c': cutoff},
      );
      for (final s in oldSessions) {
        final sid = s['id'] as String;
        if (protectedIds.contains(sid)) continue;
        final remainingBills = await tx.one(
          'SELECT 1 AS x FROM bill_master WHERE table_session_id = :s LIMIT 1',
          {'s': sid},
        );
        if (remainingBills != null) continue;
        await tx.exec('DELETE FROM table_cover WHERE table_session_id = :s', {'s': sid});
        removed += await tx.exec('DELETE FROM table_session WHERE id = :s', {'s': sid});
      }

      // Old stock ledger entries (unless protected).
      final oldLedger = await tx.rows(
        'SELECT id FROM stock_ledger WHERE created_at < :c',
        {'c': cutoff},
      );
      for (final l in oldLedger) {
        final lid = l['id'] as String;
        if (protectedIds.contains(lid)) continue;
        removed += await tx.exec('DELETE FROM stock_ledger WHERE id = :id', {'id': lid});
      }
      return removed;
    });
  }

  static Future<void> _createTables(Database db) async {
    for (final stmt in _mirrorStatements) {
      await db.execute(stmt);
    }
    final cols = await db.rawQuery('PRAGMA table_info("kot_item")');
    final names = {for (final r in cols) r['name'] as String};
    if (!names.contains('item_name_snapshot')) {
      await db.execute('ALTER TABLE kot_item ADD COLUMN item_name_snapshot TEXT');
    }
    final compCols = await db.rawQuery('PRAGMA table_info("company_master")');
    final compNames = {for (final r in compCols) r['name'] as String};
    if (!compNames.contains('has_buffet_master')) {
      await db.execute(
        'ALTER TABLE company_master ADD COLUMN has_buffet_master INTEGER NOT NULL DEFAULT 0',
      );
    }
    final outboxCols = await db.rawQuery('PRAGMA table_info("sync_outbox")');
    final outboxNames = {for (final r in outboxCols) r['name'] as String};
    if (!outboxNames.contains('synced_at')) {
      await db.execute('ALTER TABLE sync_outbox ADD COLUMN synced_at TEXT');
    }
    final sessCols = await db.rawQuery('PRAGMA table_info("table_session")');
    final sessNames = {for (final r in sessCols) r['name'] as String};
    if (!sessNames.contains('merged_table_ids')) {
      await db.execute('ALTER TABLE table_session ADD COLUMN merged_table_ids TEXT');
    }
    final buffetCols = await db.rawQuery('PRAGMA table_info("buffet_session")');
    final buffetNames = {for (final r in buffetCols) r['name'] as String};
    const buffetAdd = [
      ('diet_mode', "TEXT NOT NULL DEFAULT 'both'"),
      ('weekend_adult_rate', 'REAL NOT NULL DEFAULT 0'),
      ('child_rate', 'REAL NOT NULL DEFAULT 0'),
      ('weekend_child_rate', 'REAL NOT NULL DEFAULT 0'),
      ('non_veg_adult_rate', 'REAL NOT NULL DEFAULT 0'),
      ('weekend_non_veg_adult_rate', 'REAL NOT NULL DEFAULT 0'),
      ('non_veg_child_rate', 'REAL NOT NULL DEFAULT 0'),
      ('weekend_non_veg_child_rate', 'REAL NOT NULL DEFAULT 0'),
      ('kids_under_5_free', 'INTEGER NOT NULL DEFAULT 1'),
      ('group_buy_paid', 'INTEGER NOT NULL DEFAULT 0'),
      ('group_free_count', 'INTEGER NOT NULL DEFAULT 0'),
    ];
    for (final (col, ddl) in buffetAdd) {
      if (!buffetNames.contains(col)) {
        await db.execute('ALTER TABLE buffet_session ADD COLUMN $col $ddl');
      }
    }
    final iscCols = await db.rawQuery('PRAGMA table_info("item_session_closure")');
    final iscNames = {for (final r in iscCols) r['name'] as String};
    if (!iscNames.contains('variant_id')) {
      await db.execute('ALTER TABLE item_session_closure ADD COLUMN variant_id TEXT');
      await db.execute('DROP INDEX IF EXISTS uq_isc_day');
      await db.execute(
        'CREATE UNIQUE INDEX IF NOT EXISTS uq_isc_group_day '
        'ON item_session_closure (company_id, item_id, menu_session_id, business_date) '
        'WHERE variant_id IS NULL',
      );
      await db.execute(
        'CREATE UNIQUE INDEX IF NOT EXISTS uq_isc_variant_day '
        'ON item_session_closure (company_id, item_id, variant_id, menu_session_id, business_date) '
        'WHERE variant_id IS NOT NULL',
      );
    }
  }
}

const List<String> _mirrorStatements = [
  '''
  CREATE TABLE IF NOT EXISTS schema_version (
    version INTEGER PRIMARY KEY,
    applied_at TEXT,
    note TEXT
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS company_master (
    id TEXT PRIMARY KEY,
    company_code TEXT NOT NULL,
    company_name TEXT NOT NULL,
    address TEXT,
    city TEXT,
    state TEXT,
    country TEXT,
    phone TEXT,
    email TEXT,
    has_gst INTEGER NOT NULL DEFAULT 0,
    gstin TEXT,
    pan_number TEXT,
    has_table_management INTEGER NOT NULL DEFAULT 1,
    has_item_variants INTEGER NOT NULL DEFAULT 0,
    currency_code TEXT DEFAULT 'INR',
    timezone TEXT DEFAULT 'Asia/Kolkata',
    logo_url TEXT,
    is_active INTEGER NOT NULL DEFAULT 1,
    is_verified INTEGER NOT NULL DEFAULT 1,
    show_item_images INTEGER NOT NULL DEFAULT 1,
    has_buffet_master INTEGER NOT NULL DEFAULT 0,
    created_at TEXT,
    updated_at TEXT
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS company_hsn (
    id TEXT PRIMARY KEY,
    company_id TEXT NOT NULL,
    hsn_code TEXT NOT NULL,
    description TEXT,
    gst_rate REAL NOT NULL DEFAULT 0,
    cgst_rate REAL NOT NULL DEFAULT 0,
    sgst_rate REAL NOT NULL DEFAULT 0,
    igst_rate REAL NOT NULL DEFAULT 0,
    is_active INTEGER NOT NULL DEFAULT 1,
    updated_at TEXT
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS company_settings (
    id TEXT PRIMARY KEY,
    company_id TEXT NOT NULL,
    bill_number_mode TEXT NOT NULL DEFAULT 'common',
    bill_prefix TEXT,
    bill_digits INTEGER NOT NULL DEFAULT 6,
    bill_separator TEXT NOT NULL DEFAULT '/',
    bill_include_fy INTEGER NOT NULL DEFAULT 1,
    takeaway_separate_series INTEGER NOT NULL DEFAULT 0,
    takeaway_prefix TEXT NOT NULL DEFAULT 'TA',
    kot_number_mode TEXT NOT NULL DEFAULT 'common',
    kot_prefix TEXT NOT NULL DEFAULT 'K',
    kot_digits INTEGER NOT NULL DEFAULT 4,
    kot_separator TEXT NOT NULL DEFAULT '-',
    kot_reset TEXT NOT NULL DEFAULT 'daily',
    waiter_mode TEXT NOT NULL DEFAULT 'own_device',
    ask_pax INTEGER NOT NULL DEFAULT 1,
    discount_presets TEXT NOT NULL DEFAULT '[5,10,15]',
    allow_custom_discount INTEGER NOT NULL DEFAULT 1,
    max_discount_percent REAL NOT NULL DEFAULT 15,
    cancel_reasons TEXT NOT NULL DEFAULT '[]',
    paid_table_visible_minutes INTEGER NOT NULL DEFAULT 3,
    item_timings_enabled INTEGER NOT NULL DEFAULT 1,
    gst_type TEXT NOT NULL DEFAULT 'regular',
    prices_include_gst INTEGER NOT NULL DEFAULT 0,
    round_off TEXT NOT NULL DEFAULT 'nearest_1',
    service_charge_percent REAL NOT NULL DEFAULT 0,
    packing_charge REAL NOT NULL DEFAULT 0,
    fssai_no TEXT,
    payment_modes TEXT NOT NULL DEFAULT '["cash","upi","card"]',
    default_payment_mode TEXT NOT NULL DEFAULT 'cash',
    upi_id TEXT,
    kot_late_minutes INTEGER NOT NULL DEFAULT 15,
    business_day_cutoff TEXT NOT NULL DEFAULT '04:00:00',
    timezone TEXT NOT NULL DEFAULT 'Asia/Kolkata',
    report_paper TEXT NOT NULL DEFAULT 'A4',
    auto_lock_minutes INTEGER NOT NULL DEFAULT 10,
    manager_approval TEXT NOT NULL DEFAULT '{}',
    offline_login_days INTEGER NOT NULL DEFAULT 7,
    created_at TEXT,
    updated_at TEXT
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS number_series (
    company_id TEXT NOT NULL,
    series_key TEXT NOT NULL,
    device_code TEXT NOT NULL DEFAULT '',
    period_key TEXT NOT NULL DEFAULT 'all',
    next_value INTEGER NOT NULL DEFAULT 1,
    created_at TEXT,
    updated_at TEXT,
    PRIMARY KEY (company_id, series_key, device_code, period_key)
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS printer (
    id TEXT PRIMARY KEY,
    company_id TEXT NOT NULL,
    name TEXT NOT NULL,
    connection TEXT NOT NULL DEFAULT 'lan',
    address TEXT NOT NULL DEFAULT '',
    port INTEGER NOT NULL DEFAULT 9100,
    paper TEXT NOT NULL DEFAULT '80',
    cut_paper INTEGER NOT NULL DEFAULT 1,
    open_drawer INTEGER NOT NULL DEFAULT 0,
    beep INTEGER NOT NULL DEFAULT 0,
    is_active INTEGER NOT NULL DEFAULT 1,
    sort_order INTEGER NOT NULL DEFAULT 0,
    created_at TEXT,
    updated_at TEXT
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS company_print_config (
    id TEXT PRIMARY KEY,
    company_id TEXT NOT NULL,
    print_gstin INTEGER NOT NULL DEFAULT 1,
    print_hsn INTEGER NOT NULL DEFAULT 0,
    print_qr_code INTEGER NOT NULL DEFAULT 1,
    footer_text TEXT,
    copies_bill INTEGER NOT NULL DEFAULT 1,
    copies_kot INTEGER NOT NULL DEFAULT 1,
    auto_print_kot INTEGER NOT NULL DEFAULT 1,
    auto_print_bill INTEGER NOT NULL DEFAULT 0,
    show_fssai INTEGER NOT NULL DEFAULT 1,
    show_table INTEGER NOT NULL DEFAULT 1,
    show_waiter INTEGER NOT NULL DEFAULT 1,
    show_pax INTEGER NOT NULL DEFAULT 1,
    show_tax_breakup INTEGER NOT NULL DEFAULT 1,
    kot_big_table INTEGER NOT NULL DEFAULT 1,
    kot_show_waiter INTEGER NOT NULL DEFAULT 1,
    kot_notes_bold INTEGER NOT NULL DEFAULT 1,
    kot_use_kitchen_name INTEGER NOT NULL DEFAULT 1,
    print_cancel_slip INTEGER NOT NULL DEFAULT 1,
    mark_duplicate_reprint INTEGER NOT NULL DEFAULT 1,
    kot_route_mode TEXT NOT NULL DEFAULT 'one',
    default_kot_printer_id TEXT,
    updated_at TEXT
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS printer_route (
    company_id TEXT NOT NULL,
    category_key TEXT NOT NULL,
    printer_id TEXT NOT NULL,
    updated_at TEXT,
    PRIMARY KEY (company_id, category_key)
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS user_profiles (
    id TEXT PRIMARY KEY,
    company_id TEXT,
    employee_code TEXT NOT NULL,
    user_name TEXT NOT NULL,
    username TEXT NOT NULL,
    password_hash TEXT NOT NULL,
    user_role TEXT NOT NULL,
    mob_number TEXT,
    user_email TEXT,
    user_active INTEGER NOT NULL DEFAULT 1,
    is_login INTEGER NOT NULL DEFAULT 0,
    last_login TEXT,
    avatar_url TEXT,
    pan_no TEXT,
    aadhaar_no TEXT,
    address TEXT,
    dob TEXT,
    date_of_join TEXT,
    is_waiter INTEGER NOT NULL DEFAULT 0,
    color_slot INTEGER,
    sort_order INTEGER NOT NULL DEFAULT 0,
    created_at TEXT,
    updated_at TEXT
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS user_permission (
    id TEXT PRIMARY KEY,
    user_id TEXT NOT NULL,
    can_view_dashboard INTEGER NOT NULL DEFAULT 0,
    can_create_bill INTEGER NOT NULL DEFAULT 1,
    can_edit_bill INTEGER NOT NULL DEFAULT 0,
    can_cancel_bill INTEGER NOT NULL DEFAULT 0,
    can_apply_discount INTEGER NOT NULL DEFAULT 0,
    can_manage_items INTEGER NOT NULL DEFAULT 0,
    can_manage_tables INTEGER NOT NULL DEFAULT 0,
    can_view_reports INTEGER NOT NULL DEFAULT 0,
    can_manage_users INTEGER NOT NULL DEFAULT 0,
    can_manage_settings INTEGER NOT NULL DEFAULT 0,
    can_void_items INTEGER NOT NULL DEFAULT 0,
    can_manage_stock INTEGER NOT NULL DEFAULT 0,
    can_change_waiter INTEGER NOT NULL DEFAULT 1,
    can_give_discount INTEGER NOT NULL DEFAULT 1,
    can_cancel_items INTEGER NOT NULL DEFAULT 1,
    can_reprint INTEGER NOT NULL DEFAULT 1,
    updated_at TEXT
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS user_preference (
    id TEXT PRIMARY KEY,
    user_id TEXT NOT NULL,
    ui_theme_type TEXT NOT NULL DEFAULT 'system',
    primary_color TEXT,
    accent_color TEXT,
    font_size TEXT,
    layout_mode TEXT,
    dark_mode INTEGER NOT NULL DEFAULT 0,
    chosen_at TEXT,
    updated_at TEXT
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS access_role (
    company_id TEXT NOT NULL,
    role_key TEXT NOT NULL,
    role_name TEXT NOT NULL,
    note TEXT,
    base_role TEXT NOT NULL,
    permissions TEXT NOT NULL DEFAULT '{}',
    updated_at TEXT,
    PRIMARY KEY (company_id, role_key)
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS user_access (
    user_id TEXT PRIMARY KEY,
    role_key TEXT,
    overrides TEXT NOT NULL DEFAULT '{}',
    updated_at TEXT
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS item_category (
    id TEXT PRIMARY KEY,
    company_id TEXT NOT NULL,
    name TEXT NOT NULL,
    color TEXT,
    sort_order INTEGER NOT NULL DEFAULT 0,
    is_active INTEGER NOT NULL DEFAULT 1,
    created_at TEXT,
    updated_at TEXT
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS table_section (
    id TEXT PRIMARY KEY,
    company_id TEXT NOT NULL,
    name TEXT NOT NULL,
    sort_order INTEGER NOT NULL DEFAULT 0,
    is_active INTEGER NOT NULL DEFAULT 1,
    created_at TEXT,
    updated_at TEXT
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS menu_session (
    id TEXT PRIMARY KEY,
    company_id TEXT NOT NULL,
    name TEXT NOT NULL,
    start_time TEXT NOT NULL,
    end_time TEXT NOT NULL,
    days_mask INTEGER NOT NULL DEFAULT 127,
    color TEXT,
    sort_order INTEGER NOT NULL DEFAULT 0,
    is_active INTEGER NOT NULL DEFAULT 1,
    created_at TEXT,
    updated_at TEXT
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS buffet_session (
    id TEXT PRIMARY KEY,
    company_id TEXT NOT NULL,
    name TEXT NOT NULL,
    diet_mode TEXT NOT NULL DEFAULT 'both',
    start_time TEXT NOT NULL,
    end_time TEXT NOT NULL,
    rate_per_person REAL NOT NULL DEFAULT 0,
    weekend_adult_rate REAL NOT NULL DEFAULT 0,
    child_rate REAL NOT NULL DEFAULT 0,
    weekend_child_rate REAL NOT NULL DEFAULT 0,
    non_veg_adult_rate REAL NOT NULL DEFAULT 0,
    weekend_non_veg_adult_rate REAL NOT NULL DEFAULT 0,
    non_veg_child_rate REAL NOT NULL DEFAULT 0,
    weekend_non_veg_child_rate REAL NOT NULL DEFAULT 0,
    kids_under_5_free INTEGER NOT NULL DEFAULT 1,
    group_buy_paid INTEGER NOT NULL DEFAULT 0,
    group_free_count INTEGER NOT NULL DEFAULT 0,
    gst_rate REAL NOT NULL DEFAULT 5,
    days_mask INTEGER NOT NULL DEFAULT 127,
    color TEXT,
    sort_order INTEGER NOT NULL DEFAULT 0,
    is_active INTEGER NOT NULL DEFAULT 1,
    created_at TEXT,
    updated_at TEXT
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS table_master (
    id TEXT PRIMARY KEY,
    company_id TEXT NOT NULL,
    table_number TEXT NOT NULL,
    section TEXT,
    section_id TEXT,
    allocated_waiter_id TEXT,
    sort_order INTEGER NOT NULL DEFAULT 0,
    seating_capacity INTEGER NOT NULL DEFAULT 4,
    qr_code TEXT,
    is_active INTEGER NOT NULL DEFAULT 1,
    updated_at TEXT
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS table_session (
    id TEXT PRIMARY KEY,
    table_id TEXT NOT NULL,
    opened_by TEXT NOT NULL,
    company_id TEXT NOT NULL,
    waiter_id TEXT,
    waiter_name TEXT,
    opened_at TEXT,
    closed_at TEXT,
    status TEXT NOT NULL DEFAULT 'open',
    total_pax INTEGER NOT NULL DEFAULT 1,
    merged_table_ids TEXT,
    updated_at TEXT
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS table_cover (
    id TEXT PRIMARY KEY,
    table_session_id TEXT NOT NULL,
    company_id TEXT NOT NULL,
    cover_number INTEGER NOT NULL,
    label TEXT,
    pax INTEGER DEFAULT 1,
    status TEXT NOT NULL DEFAULT 'active',
    created_at TEXT,
    updated_at TEXT
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS item_master (
    id TEXT PRIMARY KEY,
    company_id TEXT NOT NULL,
    category_id TEXT,
    hsn_id TEXT,
    item_code TEXT NOT NULL,
    item_name TEXT NOT NULL,
    description TEXT,
    unit_of_measure TEXT NOT NULL DEFAULT 'PCS',
    base_rate REAL NOT NULL DEFAULT 0,
    has_variants INTEGER NOT NULL DEFAULT 0,
    is_taxable INTEGER NOT NULL DEFAULT 1,
    is_active INTEGER NOT NULL DEFAULT 1,
    image_url TEXT,
    display_order INTEGER NOT NULL DEFAULT 0,
    inclusive_rate REAL NOT NULL DEFAULT 0,
    is_rate_inclusive INTEGER NOT NULL DEFAULT 0,
    section_label TEXT,
    color_tag TEXT,
    food_type TEXT NOT NULL DEFAULT 'veg',
    default_variant_id TEXT,
    short_name TEXT,
    local_name TEXT,
    search_keywords TEXT,
    print_name TEXT,
    kitchen_name TEXT,
    badge TEXT,
    is_featured INTEGER NOT NULL DEFAULT 0,
    is_recommended INTEGER NOT NULL DEFAULT 0,
    preparation_time INTEGER,
    barcode TEXT,
    sku TEXT,
    stock_enabled INTEGER NOT NULL DEFAULT 0,
    unlimited_stock INTEGER NOT NULL DEFAULT 1,
    packing_charge REAL NOT NULL DEFAULT 0,
    service_charge REAL NOT NULL DEFAULT 0,
    online_visible INTEGER NOT NULL DEFAULT 1,
    qr_visible INTEGER NOT NULL DEFAULT 1,
    self_order_visible INTEGER NOT NULL DEFAULT 1,
    dine_in_available INTEGER NOT NULL DEFAULT 1,
    takeaway_available INTEGER NOT NULL DEFAULT 1,
    delivery_available INTEGER NOT NULL DEFAULT 1,
    created_at TEXT,
    updated_at TEXT,
    updated_by TEXT,
    sync_version INTEGER NOT NULL DEFAULT 0
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS item_variant (
    id TEXT PRIMARY KEY,
    item_id TEXT NOT NULL,
    variant_name TEXT NOT NULL,
    base_rate REAL NOT NULL DEFAULT 0,
    is_active INTEGER NOT NULL DEFAULT 1,
    image_url TEXT,
    hsn_id TEXT,
    inclusive_rate REAL NOT NULL DEFAULT 0,
    is_rate_inclusive INTEGER NOT NULL DEFAULT 0,
    description TEXT,
    display_order INTEGER NOT NULL DEFAULT 0,
    is_available INTEGER NOT NULL DEFAULT 1,
    is_default INTEGER NOT NULL DEFAULT 0,
    food_type TEXT NOT NULL DEFAULT 'veg',
    short_name TEXT,
    local_name TEXT,
    search_keywords TEXT,
    print_name TEXT,
    kitchen_name TEXT,
    badge TEXT,
    is_featured INTEGER NOT NULL DEFAULT 0,
    is_recommended INTEGER NOT NULL DEFAULT 0,
    preparation_time INTEGER,
    barcode TEXT,
    sku TEXT,
    stock_enabled INTEGER NOT NULL DEFAULT 0,
    unlimited_stock INTEGER NOT NULL DEFAULT 1,
    packing_charge REAL NOT NULL DEFAULT 0,
    service_charge REAL NOT NULL DEFAULT 0,
    online_visible INTEGER NOT NULL DEFAULT 1,
    qr_visible INTEGER NOT NULL DEFAULT 1,
    self_order_visible INTEGER NOT NULL DEFAULT 1,
    dine_in_available INTEGER NOT NULL DEFAULT 1,
    takeaway_available INTEGER NOT NULL DEFAULT 1,
    delivery_available INTEGER NOT NULL DEFAULT 1,
    updated_at TEXT,
    updated_by TEXT,
    sync_version INTEGER NOT NULL DEFAULT 0
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS item_menu_session (
    item_id TEXT NOT NULL,
    menu_session_id TEXT NOT NULL,
    company_id TEXT NOT NULL,
    updated_at TEXT,
    PRIMARY KEY (item_id, menu_session_id)
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS item_session_closure (
    id TEXT PRIMARY KEY,
    company_id TEXT NOT NULL,
    item_id TEXT NOT NULL,
    variant_id TEXT,
    menu_session_id TEXT NOT NULL,
    business_date TEXT NOT NULL,
    is_closed INTEGER NOT NULL DEFAULT 1,
    reason TEXT,
    closed_by TEXT,
    closed_by_name TEXT,
    closed_at TEXT NOT NULL,
    reopened_at TEXT,
    reopened_by_name TEXT,
    updated_at TEXT
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS bill_master (
    id TEXT PRIMARY KEY,
    company_id TEXT NOT NULL,
    table_session_id TEXT,
    cover_id TEXT,
    billed_by TEXT NOT NULL,
    bill_number TEXT NOT NULL,
    bill_type TEXT NOT NULL DEFAULT 'dine_in',
    bill_date TEXT,
    subtotal REAL NOT NULL DEFAULT 0,
    discount_amount REAL NOT NULL DEFAULT 0,
    discount_type TEXT,
    discount_value REAL,
    taxable_amount REAL NOT NULL DEFAULT 0,
    cgst_amount REAL NOT NULL DEFAULT 0,
    sgst_amount REAL NOT NULL DEFAULT 0,
    igst_amount REAL NOT NULL DEFAULT 0,
    round_off REAL NOT NULL DEFAULT 0,
    total_amount REAL NOT NULL DEFAULT 0,
    net_sales REAL,
    amount_paid REAL NOT NULL DEFAULT 0,
    change_amount REAL NOT NULL DEFAULT 0,
    payment_mode TEXT NOT NULL DEFAULT 'cash',
    payment_ref TEXT,
    status TEXT NOT NULL DEFAULT 'open',
    notes TEXT,
    is_printed INTEGER NOT NULL DEFAULT 0,
    printed_at TEXT,
    print_count INTEGER NOT NULL DEFAULT 0,
    table_id TEXT,
    table_name TEXT,
    pax INTEGER,
    cover_count INTEGER,
    settlement_no TEXT,
    waiter_id TEXT,
    waiter_name TEXT,
    fy TEXT,
    business_date TEXT,
    created_at TEXT,
    updated_at TEXT
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS bill_item (
    id TEXT PRIMARY KEY,
    bill_id TEXT NOT NULL,
    item_id TEXT,
    variant_id TEXT,
    item_name_snapshot TEXT NOT NULL,
    rate_snapshot REAL NOT NULL,
    qty REAL NOT NULL DEFAULT 1,
    gross_amount REAL NOT NULL DEFAULT 0,
    discount_amount REAL NOT NULL DEFAULT 0,
    hsn_code_snapshot TEXT,
    gst_rate_snapshot REAL NOT NULL DEFAULT 0,
    cgst_amount REAL NOT NULL DEFAULT 0,
    sgst_amount REAL NOT NULL DEFAULT 0,
    igst_amount REAL NOT NULL DEFAULT 0,
    net_amount REAL NOT NULL DEFAULT 0,
    notes TEXT,
    kot_status TEXT NOT NULL DEFAULT 'pending',
    kot_printed_at TEXT,
    menu_session_id TEXT,
    out_of_time INTEGER NOT NULL DEFAULT 0,
    updated_at TEXT
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS bill_cover (
    id TEXT PRIMARY KEY,
    bill_id TEXT NOT NULL,
    cover_id TEXT NOT NULL,
    cover_number INTEGER NOT NULL,
    pax INTEGER NOT NULL DEFAULT 1,
    cover_subtotal REAL NOT NULL DEFAULT 0,
    created_at TEXT,
    updated_at TEXT
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS kot_master (
    id TEXT PRIMARY KEY,
    bill_id TEXT NOT NULL,
    company_id TEXT NOT NULL,
    table_session_id TEXT,
    cover_id TEXT,
    kot_number TEXT NOT NULL,
    kind TEXT NOT NULL DEFAULT 'order',
    cancel_reason TEXT,
    status TEXT NOT NULL DEFAULT 'pending',
    is_printed INTEGER NOT NULL DEFAULT 0,
    seen_at TEXT,
    waiter_id TEXT,
    entered_by TEXT,
    created_by TEXT NOT NULL,
    created_at TEXT,
    updated_at TEXT
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS kot_item (
    id TEXT PRIMARY KEY,
    kot_id TEXT NOT NULL,
    bill_item_id TEXT,
    item_name_snapshot TEXT,
    qty REAL NOT NULL DEFAULT 1,
    notes TEXT,
    status TEXT NOT NULL DEFAULT 'pending',
    updated_at TEXT
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS raw_material (
    id TEXT PRIMARY KEY,
    company_id TEXT NOT NULL,
    name TEXT NOT NULL,
    unit TEXT NOT NULL DEFAULT 'unit',
    opening_stock REAL NOT NULL DEFAULT 0,
    reorder_level REAL NOT NULL DEFAULT 0,
    cost_per_unit REAL NOT NULL DEFAULT 0,
    category TEXT NOT NULL DEFAULT 'General',
    storage_zone TEXT NOT NULL DEFAULT 'Main Store',
    pack_unit TEXT NOT NULL DEFAULT 'unit',
    pack_size REAL NOT NULL DEFAULT 1,
    par_level REAL NOT NULL DEFAULT 0,
    supplier_name TEXT,
    expiry_days INTEGER,
    is_active INTEGER NOT NULL DEFAULT 1,
    created_at TEXT,
    updated_at TEXT
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS variant_recipe (
    id TEXT PRIMARY KEY,
    item_variant_id TEXT NOT NULL,
    raw_material_id TEXT NOT NULL,
    qty_per_unit REAL NOT NULL DEFAULT 0,
    updated_at TEXT
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS stock_ledger (
    id TEXT PRIMARY KEY,
    company_id TEXT NOT NULL,
    raw_material_id TEXT NOT NULL,
    movement_type TEXT NOT NULL DEFAULT 'adjustment',
    qty REAL NOT NULL,
    unit_cost REAL,
    kot_item_id TEXT,
    staff_id TEXT,
    note TEXT,
    shift_label TEXT,
    created_at TEXT
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS devices (
    id TEXT PRIMARY KEY,
    company_id TEXT NOT NULL,
    name TEXT NOT NULL,
    platform TEXT NOT NULL DEFAULT 'unknown',
    device_code TEXT NOT NULL,
    app_version TEXT,
    last_seen_at TEXT,
    created_at TEXT,
    updated_at TEXT
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS device_sync_status (
    device_id TEXT PRIMARY KEY,
    company_id TEXT NOT NULL,
    waiting_count INTEGER NOT NULL DEFAULT 0,
    failed_count INTEGER NOT NULL DEFAULT 0,
    last_push_at TEXT,
    last_pull_at TEXT,
    updated_at TEXT
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS media (
    id TEXT PRIMARY KEY,
    company_id TEXT,
    owner_type TEXT NOT NULL,
    owner_id TEXT NOT NULL,
    hash TEXT NOT NULL,
    mime TEXT NOT NULL,
    bytes_len INTEGER NOT NULL,
    data_b64 TEXT NOT NULL,
    updated_at TEXT
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS sync_outbox (
    id TEXT PRIMARY KEY,
    company_id TEXT NOT NULL,
    entity_type TEXT NOT NULL,
    display_number TEXT NOT NULL,
    details TEXT NOT NULL,
    payload_json TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'pending',
    attempts INTEGER NOT NULL DEFAULT 0,
    last_error TEXT,
    created_at TEXT NOT NULL,
    synced_at TEXT
  )
  ''',
  '''
  CREATE TABLE IF NOT EXISTS sync_meta (
    key TEXT PRIMARY KEY,
    value TEXT
  )
  ''',
  // Secondary indexes for fast local queries across 400+ items & billing history.
  'CREATE INDEX IF NOT EXISTS ix_hsn_company ON company_hsn (company_id)',
  'CREATE INDEX IF NOT EXISTS ix_settings_company ON company_settings (company_id)',
  'CREATE INDEX IF NOT EXISTS ix_printer_company ON printer (company_id, is_active, sort_order)',
  'CREATE INDEX IF NOT EXISTS ix_user_company ON user_profiles (company_id, user_name)',
  'CREATE INDEX IF NOT EXISTS ix_user_username ON user_profiles (username)',
  'CREATE INDEX IF NOT EXISTS ix_user_email ON user_profiles (user_email)',
  'CREATE INDEX IF NOT EXISTS ix_perm_user ON user_permission (user_id)',
  'CREATE INDEX IF NOT EXISTS ix_item_cat_company ON item_category (company_id, is_active, sort_order)',
  'CREATE INDEX IF NOT EXISTS ix_table_sec_company ON table_section (company_id, is_active, sort_order)',
  'CREATE INDEX IF NOT EXISTS ix_menu_sess_company ON menu_session (company_id, is_active, sort_order)',
  'CREATE INDEX IF NOT EXISTS ix_buffet_sess_company ON buffet_session (company_id, is_active, sort_order)',
  'CREATE INDEX IF NOT EXISTS ix_ims_company ON item_menu_session (company_id, item_id)',
  'CREATE UNIQUE INDEX IF NOT EXISTS uq_isc_group_day ON item_session_closure (company_id, item_id, menu_session_id, business_date) WHERE variant_id IS NULL',
  'CREATE UNIQUE INDEX IF NOT EXISTS uq_isc_variant_day ON item_session_closure (company_id, item_id, variant_id, menu_session_id, business_date) WHERE variant_id IS NOT NULL',
  'CREATE INDEX IF NOT EXISTS ix_isc_company_date ON item_session_closure (company_id, business_date, is_closed)',
  'CREATE INDEX IF NOT EXISTS ix_table_company ON table_master (company_id, table_number)',
  'CREATE INDEX IF NOT EXISTS ix_ts_company_status ON table_session (company_id, status)',
  'CREATE INDEX IF NOT EXISTS ix_ts_table_status ON table_session (table_id, status)',
  'CREATE INDEX IF NOT EXISTS ix_tc_session_num ON table_cover (table_session_id, cover_number)',
  'CREATE INDEX IF NOT EXISTS ix_tc_session_status ON table_cover (table_session_id, status)',
  'CREATE INDEX IF NOT EXISTS ix_item_company_order ON item_master (company_id, display_order)',
  'CREATE INDEX IF NOT EXISTS ix_item_company_name ON item_master (company_id, item_name)',
  'CREATE INDEX IF NOT EXISTS ix_variant_item_order ON item_variant (item_id, display_order, variant_name)',
  'CREATE INDEX IF NOT EXISTS ix_variant_item_avail ON item_variant (item_id, is_active, is_available)',
  'CREATE INDEX IF NOT EXISTS ix_bill_company_date ON bill_master (company_id, bill_date)',
  'CREATE INDEX IF NOT EXISTS ix_bill_company_status ON bill_master (company_id, status, bill_date)',
  'CREATE INDEX IF NOT EXISTS ix_bill_session_status ON bill_master (table_session_id, status)',
  'CREATE INDEX IF NOT EXISTS ix_bill_cover_status ON bill_master (cover_id, status)',
  'CREATE INDEX IF NOT EXISTS ix_bi_bill ON bill_item (bill_id)',
  'CREATE INDEX IF NOT EXISTS ix_bi_item ON bill_item (item_id)',
  'CREATE INDEX IF NOT EXISTS ix_bi_variant ON bill_item (variant_id)',
  'CREATE INDEX IF NOT EXISTS ix_bc_bill ON bill_cover (bill_id)',
  'CREATE INDEX IF NOT EXISTS ix_bc_cover ON bill_cover (cover_id)',
  'CREATE INDEX IF NOT EXISTS ix_kot_company_created ON kot_master (company_id, status, created_at)',
  'CREATE INDEX IF NOT EXISTS ix_kot_bill ON kot_master (bill_id)',
  'CREATE INDEX IF NOT EXISTS ix_kot_session ON kot_master (table_session_id)',
  'CREATE INDEX IF NOT EXISTS ix_kot_cover ON kot_master (cover_id)',
  'CREATE INDEX IF NOT EXISTS ix_ki_kot ON kot_item (kot_id)',
  'CREATE INDEX IF NOT EXISTS ix_ki_bill_item ON kot_item (bill_item_id)',
  'CREATE INDEX IF NOT EXISTS ix_rm_company ON raw_material (company_id, is_active, name)',
  'CREATE INDEX IF NOT EXISTS ix_vr_variant ON variant_recipe (item_variant_id)',
  'CREATE INDEX IF NOT EXISTS ix_vr_material ON variant_recipe (raw_material_id)',
  'CREATE INDEX IF NOT EXISTS ix_sl_company_type_time ON stock_ledger (company_id, movement_type, created_at)',
  'CREATE INDEX IF NOT EXISTS ix_sl_material ON stock_ledger (raw_material_id)',
  'CREATE INDEX IF NOT EXISTS ix_media_company_updated ON media (company_id, updated_at)',
  'CREATE INDEX IF NOT EXISTS ix_media_owner ON media (owner_type, owner_id)',
  'CREATE INDEX IF NOT EXISTS ix_outbox_status_created ON sync_outbox (status, created_at)',
];
