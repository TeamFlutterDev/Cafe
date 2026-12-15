/// Creates / upgrades the restaurant's local database from
/// `assets/sql/local_schema.sql`. Run by our team at installation with an
/// administrator account; the app itself then connects with a limited user.
library;

import 'package:flutter/services.dart';

import 'local_db.dart';

/// Bump when `local_schema.sql` gains a change older databases need.
const int kLocalSchemaVersion = 4;

class LocalSchema {
  LocalSchema._();

  static Future<String> loadScript() =>
      rootBundle.loadString('assets/sql/local_schema.sql');

  /// Splits a script into statements (`;` at the end of a line); comment
  /// lines are dropped. Handles both LF and Windows CRLF line endings.
  static List<String> split(String script) {
    final cleaned = script
        .replaceAll('\r\n', '\n')
        .split('\n')
        .where((l) => !l.trimLeft().startsWith('--'))
        .join('\n');
    return [
      for (final part in cleaned.split(RegExp(r';\s*(?:\n|$)')))
        if (part.trim().isNotEmpty) part.trim(),
    ];
  }

  /// The installed schema version, 0 when the database has none yet.
  static Future<int> installedVersion(LocalDb db) async {
    try {
      final row = await db.one('SELECT MAX(version) AS v FROM schema_version');
      return (row?['v'] as int?) ?? 0;
    } on LocalDbException {
      return 0; // table not created yet
    }
  }

  static final _createTable = RegExp(
    r'^CREATE TABLE IF NOT EXISTS (\w+)\s*\(',
  );

  /// Columns start with a lower-case name; keys and constraints are written
  /// in capitals.
  static final _columnLine = RegExp(
    r'^\s+([a-z_][a-z0-9_]*)\s',
    multiLine: true,
  );

  /// Every table in [script] with its columns.
  static Map<String, Set<String>> tablesIn(String script) => {
    for (final statement in split(script))
      if (_createTable.firstMatch(statement)?[1] case final String table)
        table: {
          for (final m in _columnLine.allMatches(statement))
            if (m[1] case final String column) column,
        },
  };

  /// What this app needs but the connected database does not have: `table`
  /// for a whole missing table, `table.column` for a missing column.
  ///
  /// This compares the real tables, so it needs no [kLocalSchemaVersion]
  /// change (raising that pauses syncing on devices with an older app).
  static Future<Set<String>> missingIn(LocalDb db, {String? script}) async {
    final rows = await db.rows(
      'SELECT TABLE_NAME AS tbl, COLUMN_NAME AS col '
      'FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE()',
    );
    final installed = <String, Set<String>>{};
    for (final r in rows) {
      installed.putIfAbsent('${r['tbl']}', () => {}).add('${r['col']}');
    }
    final needed = tablesIn(script ?? await loadScript());
    return {
      for (final MapEntry(key: table, value: columns) in needed.entries)
        if (installed[table] case final existing?)
          for (final column in columns.difference(existing)) '$table.$column'
        else
          table,
    };
  }

  /// Applies the script. Every statement is `IF NOT EXISTS` / `INSERT
  /// IGNORE`, so it is safe to run again. Also upgrades older `kot_item`
  /// tables idempotently.
  static Future<int> apply(LocalDb db, {String? script}) async {
    final statements = split(script ?? await loadScript());
    for (final s in statements) {
      await db.exec(s);
    }
    if (script == null) {
      await _migrateExisting(db);
    }
    return statements.length;
  }

  static Future<void> _migrateExisting(LocalDb db) async {
    final col = await db.one(
      "SELECT IS_NULLABLE FROM information_schema.COLUMNS "
      "WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'kot_item' AND COLUMN_NAME = 'bill_item_id'",
    );
    if (col != null && col['IS_NULLABLE'] == 'NO') {
      final fk = await db.one(
        "SELECT CONSTRAINT_NAME FROM information_schema.KEY_COLUMN_USAGE "
        "WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'kot_item' "
        "AND COLUMN_NAME = 'bill_item_id' AND REFERENCED_TABLE_NAME = 'bill_item'",
      );
      if (fk != null) {
        final name = fk['CONSTRAINT_NAME'] as String;
        await db.exec('ALTER TABLE kot_item DROP FOREIGN KEY `$name`');
      }
      await db.exec(
        'ALTER TABLE kot_item MODIFY COLUMN bill_item_id CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NULL',
      );
      await db.exec(
        'ALTER TABLE kot_item ADD CONSTRAINT fk_ki_bill_item '
        'FOREIGN KEY (bill_item_id) REFERENCES bill_item (id) ON DELETE SET NULL',
      );
    }
    final snap = await db.one(
      "SELECT COLUMN_NAME FROM information_schema.COLUMNS "
      "WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'kot_item' AND COLUMN_NAME = 'item_name_snapshot'",
    );
    if (snap == null) {
      await db.exec(
        'ALTER TABLE kot_item ADD COLUMN item_name_snapshot VARCHAR(255) NULL AFTER bill_item_id',
      );
    }
    final uqKot = await db.one(
      "SELECT INDEX_NAME FROM information_schema.STATISTICS "
      "WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'kot_master' "
      "AND INDEX_NAME = 'uq_kot_company_number' AND NON_UNIQUE = 0 LIMIT 1",
    );
    if (uqKot != null) {
      await db.exec('ALTER TABLE kot_master DROP INDEX uq_kot_company_number');
    }
    final ixKot = await db.one(
      "SELECT INDEX_NAME FROM information_schema.STATISTICS "
      "WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'kot_master' "
      "AND INDEX_NAME = 'ix_kot_company_number' LIMIT 1",
    );
    if (ixKot == null) {
      await db.exec(
        'ALTER TABLE kot_master ADD KEY ix_kot_company_number (company_id, kot_number)',
      );
    }
    final buffetCol = await db.one(
      "SELECT COLUMN_NAME FROM information_schema.COLUMNS "
      "WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'company_master' AND COLUMN_NAME = 'has_buffet_master'",
    );
    if (buffetCol == null) {
      await db.exec(
        'ALTER TABLE company_master ADD COLUMN has_buffet_master TINYINT(1) NOT NULL DEFAULT 0 AFTER show_item_images',
      );
    }
    const buffetTierCols = [
      ('diet_mode', "VARCHAR(16) NOT NULL DEFAULT 'both'"),
      ('weekend_adult_rate', 'DECIMAL(10,2) NOT NULL DEFAULT 0'),
      ('child_rate', 'DECIMAL(10,2) NOT NULL DEFAULT 0'),
      ('weekend_child_rate', 'DECIMAL(10,2) NOT NULL DEFAULT 0'),
      ('non_veg_adult_rate', 'DECIMAL(10,2) NOT NULL DEFAULT 0'),
      ('weekend_non_veg_adult_rate', 'DECIMAL(10,2) NOT NULL DEFAULT 0'),
      ('non_veg_child_rate', 'DECIMAL(10,2) NOT NULL DEFAULT 0'),
      ('weekend_non_veg_child_rate', 'DECIMAL(10,2) NOT NULL DEFAULT 0'),
      ('kids_under_5_free', 'TINYINT(1) NOT NULL DEFAULT 1'),
      ('group_buy_paid', 'INT NOT NULL DEFAULT 0'),
      ('group_free_count', 'INT NOT NULL DEFAULT 0'),
    ];
    for (final (colName, ddl) in buffetTierCols) {
      final exists = await db.one(
        "SELECT COLUMN_NAME FROM information_schema.COLUMNS "
        "WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'buffet_session' AND COLUMN_NAME = :col",
        {'col': colName},
      );
      if (exists == null) {
        await db.exec('ALTER TABLE buffet_session ADD COLUMN `$colName` $ddl');
      }
    }
    await db.exec('''
      CREATE TABLE IF NOT EXISTS item_session_closure (
        id                CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
        company_id        CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
        item_id           CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
        variant_id        CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NULL,
        menu_session_id   CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
        business_date     VARCHAR(10)  NOT NULL,
        is_closed         TINYINT(1)   NOT NULL DEFAULT 1,
        reason            VARCHAR(200) NULL,
        closed_by         CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NULL,
        closed_by_name    VARCHAR(100) NULL,
        closed_at         DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
        reopened_at       DATETIME(3)  NULL,
        reopened_by_name  VARCHAR(100) NULL,
        updated_at        DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
        PRIMARY KEY (id),
        KEY ix_isc_day (company_id, item_id, variant_id, menu_session_id, business_date),
        KEY ix_isc_company_date (company_id, business_date, is_closed),
        CONSTRAINT fk_isc_company FOREIGN KEY (company_id)      REFERENCES company_master (id) ON DELETE CASCADE,
        CONSTRAINT fk_isc_item    FOREIGN KEY (item_id)         REFERENCES item_master (id) ON DELETE CASCADE,
        CONSTRAINT fk_isc_variant FOREIGN KEY (variant_id)      REFERENCES item_variant (id) ON DELETE CASCADE,
        CONSTRAINT fk_isc_session FOREIGN KEY (menu_session_id) REFERENCES menu_session (id) ON DELETE CASCADE,
        CONSTRAINT fk_isc_user    FOREIGN KEY (closed_by)       REFERENCES user_profiles (id) ON DELETE SET NULL
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci
    ''');
    final iscVariantCol = await db.one(
      "SELECT COLUMN_NAME FROM information_schema.COLUMNS "
      "WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'item_session_closure' AND COLUMN_NAME = 'variant_id'",
    );
    if (iscVariantCol == null) {
      await db.exec(
        'ALTER TABLE item_session_closure '
        'ADD COLUMN variant_id CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NULL AFTER item_id',
      );
      final oldUq = await db.one(
        "SELECT INDEX_NAME FROM information_schema.STATISTICS "
        "WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'item_session_closure' "
        "AND INDEX_NAME = 'uq_isc_day' LIMIT 1",
      );
      if (oldUq != null) {
        await db.exec('ALTER TABLE item_session_closure DROP INDEX uq_isc_day');
      }
      await db.exec(
        'ALTER TABLE item_session_closure '
        'ADD KEY ix_isc_day (company_id, item_id, variant_id, menu_session_id, business_date)',
      );
    }
    final mergeCol = await db.one(
      "SELECT COLUMN_NAME FROM information_schema.COLUMNS "
      "WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'table_session' AND COLUMN_NAME = 'merged_table_ids'",
    );
    if (mergeCol == null) {
      await db.exec(
        'ALTER TABLE table_session ADD COLUMN merged_table_ids TEXT NULL AFTER total_pax',
      );
    }
  }
}
