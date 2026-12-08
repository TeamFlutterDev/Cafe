import 'package:sqflite/sqflite.dart';

Future<DatabaseFactory> resolveSqliteFactory() {
  throw UnsupportedError('Offline SQLite database is not supported on web.');
}

Future<String> defaultOfflineDbPath(String name) {
  throw UnsupportedError('Offline SQLite database is not supported on web.');
}

Future<void> deleteDbDirectoryIfNeeded(String path) async {}
