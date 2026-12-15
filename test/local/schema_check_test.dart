import 'dart:io';

import 'package:cafe/core/local/local_db.dart';
import 'package:cafe/core/local/local_schema.dart';
import 'package:cafe/core/local/local_setup.dart';
import 'package:cafe/core/local/offline_sync_models.dart';
import 'package:cafe/core/local/schema_watcher.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers the schema queries from [tables] instead of a real server.
class FakeSchemaDb extends LocalDb {
  FakeSchemaDb(this.tables)
    : super(
        const LocalDbConfig(
          host: 'h',
          database: 'cafe',
          user: 'pos_app',
          password: 'p',
        ),
      );

  Map<String, Set<String>> tables;
  bool offline = false;

  @override
  Future<List<Map<String, dynamic>>> rows(
    String sql, [
    Map<String, dynamic>? params,
  ]) async {
    if (offline) throw const LocalDbException('Server not reachable.');
    if (sql.contains('information_schema.COLUMNS')) {
      return [
        for (final MapEntry(:key, :value) in tables.entries)
          for (final column in value) {'tbl': key, 'col': column},
      ];
    }
    if (sql.contains('schema_version')) {
      return [
        {'v': kLocalSchemaVersion},
      ];
    }
    return const [];
  }
}

const _newBuffetColumns = {
  'diet_mode',
  'weekend_adult_rate',
  'child_rate',
  'weekend_child_rate',
  'non_veg_adult_rate',
  'weekend_non_veg_adult_rate',
  'non_veg_child_rate',
  'weekend_non_veg_child_rate',
  'kids_under_5_free',
  'group_buy_paid',
  'group_free_count',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final script = File('assets/sql/local_schema.sql').readAsStringSync();
  Map<String, Set<String>> full() => LocalSchema.tablesIn(script);

  group('LocalSchema.tablesIn', () {
    test('reads every table and only real columns', () {
      final tables = full();
      expect(
        tables.length,
        'CREATE TABLE IF NOT EXISTS'.allMatches(script).length,
      );
      expect(tables.values.every((c) => c.isNotEmpty), isTrue);
      expect(tables['schema_version'], {'version', 'applied_at', 'note'});
      expect(tables['buffet_session'], containsAll(_newBuffetColumns));
    });
  });

  group('LocalSetup.inspectSchema', () {
    test('a complete database needs no update', () async {
      final db = FakeSchemaDb(full());
      final status = await LocalSetup.inspectSchema(db);
      expect(status.needsUpdate, isFalse);
      expect(db.missingSchema.value, isEmpty);
    });

    test('finds missing columns although the version is the same', () async {
      final tables = full();
      tables['buffet_session'] = tables['buffet_session']!.difference(
        _newBuffetColumns,
      );
      final db = FakeSchemaDb(tables);
      final status = await LocalSetup.inspectSchema(db);

      expect(status.installedVersion, status.requiredVersion);
      expect(status.needsUpdate, isTrue);
      expect(db.missingSchema.value, {
        for (final c in _newBuffetColumns) 'buffet_session.$c',
      });

      db.tables = full();
      await LocalSetup.inspectSchema(db);
      expect(db.missingSchema.value, isEmpty);
    });

    test('a whole missing table is reported once', () async {
      final db = FakeSchemaDb(full()..remove('buffet_session'));
      await LocalSetup.inspectSchema(db);
      expect(db.missingSchema.value, {'buffet_session'});
    });

    test('an unreachable server is not reported as outdated', () async {
      final db = FakeSchemaDb(full())..offline = true;
      await expectLater(
        LocalSetup.inspectSchema(db),
        throwsA(isA<LocalDbException>()),
      );
      expect(db.schemaOutdated.value, isFalse);
      expect(db.missingSchema.value, isEmpty);
    });
  });

  group('SchemaWatcher', () {
    Future<void> settle() => Future<void>.delayed(Duration.zero);

    test('checks on start and on every reconnect', () async {
      final reconnects = ValueNotifier(0);
      var checks = 0;
      final watcher = SchemaWatcher(
        check: () async => checks++,
        reconnected: reconnects,
      )..start();
      await settle();
      expect(checks, 1);

      reconnects.value++;
      await settle();
      expect(checks, 2);

      watcher.dispose();
      reconnects.value++;
      await settle();
      expect(checks, 2);
    });

    test('checks again only after the server was offline', () async {
      const online = SyncSnapshot(state: SyncConnectionState.synced);
      final status = ValueNotifier(online);
      var checks = 0;
      final watcher = SchemaWatcher(
        check: () async => checks++,
        syncStatus: status,
      )..start();
      addTearDown(watcher.dispose);
      await settle();

      status.value = const SyncSnapshot(
        state: SyncConnectionState.synced,
        syncing: true,
      );
      await settle();
      expect(checks, 1);

      status.value = const SyncSnapshot(state: SyncConnectionState.offline);
      await settle();
      expect(checks, 1);

      status.value = online;
      await settle();
      expect(checks, 2);
    });

    test('tries again after a failed first check', () async {
      final status = ValueNotifier(
        const SyncSnapshot(state: SyncConnectionState.synced),
      );
      var checks = 0;
      final watcher = SchemaWatcher(
        check: () async {
          if (++checks == 1) throw const LocalDbException('down');
        },
        syncStatus: status,
      )..start();
      addTearDown(watcher.dispose);
      await settle();

      status.value = const SyncSnapshot(
        state: SyncConnectionState.synced,
        syncing: true,
      );
      await settle();
      expect(checks, 2);
    });
  });
}
