import 'dart:io';

import 'package:cafe/core/local/local_db.dart';
import 'package:cafe/core/local/local_schema.dart';

/// Integration tests need a real MySQL 8 server. Start one and set
/// CAFE_TEST_MYSQL_PORT (and optionally CAFE_TEST_MYSQL_HOST / _USER /
/// _PASSWORD / _DB); without it these tests are skipped.
LocalDbConfig? testMysqlConfig() {
  final port = int.tryParse(Platform.environment['CAFE_TEST_MYSQL_PORT'] ?? '');
  if (port == null) return null;
  return LocalDbConfig(
    host: Platform.environment['CAFE_TEST_MYSQL_HOST'] ?? '127.0.0.1',
    port: port,
    database: Platform.environment['CAFE_TEST_MYSQL_DB'] ?? 'cafe',
    user: Platform.environment['CAFE_TEST_MYSQL_USER'] ?? 'root',
    password: Platform.environment['CAFE_TEST_MYSQL_PASSWORD'] ?? '',
  );
}

final String? mysqlSkipReason = testMysqlConfig() == null
    ? 'set CAFE_TEST_MYSQL_PORT to run the MySQL integration tests'
    : null;

String schemaScript() => File('assets/sql/local_schema.sql').readAsStringSync();

/// Drops every table and installs a fresh schema.
Future<LocalDb> freshDatabase({int poolSize = 3}) async {
  final db = LocalDb(testMysqlConfig()!, poolSize: poolSize);
  await db.exec('SET FOREIGN_KEY_CHECKS = 0');
  final tables = await db.rows(
    'SELECT TABLE_NAME AS name, TABLE_TYPE AS kind FROM information_schema.TABLES '
    'WHERE TABLE_SCHEMA = DATABASE()',
  );
  for (final t in tables) {
    final kind = t['kind'] == 'VIEW' ? 'VIEW' : 'TABLE';
    await db.exec('DROP $kind IF EXISTS `${t['name']}`');
  }
  await db.exec('SET FOREIGN_KEY_CHECKS = 1');
  await LocalSchema.apply(db, script: schemaScript());
  return db;
}
