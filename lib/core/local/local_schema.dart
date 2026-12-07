/// Creates / upgrades the restaurant's local database from
/// `assets/sql/local_schema.sql`. Run by our team at installation with an
/// administrator account; the app itself then connects with a limited user.
library;

import 'package:flutter/services.dart';

import 'local_db.dart';

/// Bump when `local_schema.sql` gains a change older databases need.
const int kLocalSchemaVersion = 1;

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

  /// Applies the script. Every statement is `IF NOT EXISTS` / `INSERT
  /// IGNORE`, so it is safe to run again.
  static Future<int> apply(LocalDb db, {String? script}) async {
    final statements = split(script ?? await loadScript());
    for (final s in statements) {
      await db.exec(s);
    }
    return statements.length;
  }
}
