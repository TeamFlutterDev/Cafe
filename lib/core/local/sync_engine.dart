/// Push/pull sync engine between the on-device SQLite mirror (`OfflineStore`)
/// and the restaurant's MySQL server (`SyncRemote`).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'local_db.dart';
import 'local_schema.dart';
import 'offline_store.dart';
import 'offline_sync_models.dart';

/// Tables pulled from MySQL to the device, in dependency order.
const List<String> kPulledTables = [
  'company_master',
  'company_hsn',
  'company_settings',
  'number_series',
  'printer',
  'company_print_config',
  'printer_route',
  'user_profiles',
  'user_permission',
  'user_preference',
  'access_role',
  'user_access',
  'item_category',
  'table_section',
  'menu_session',
  'table_master',
  'item_master',
  'item_variant',
  'item_menu_session',
  'raw_material',
  'variant_recipe',
  'devices',
  'device_sync_status',
  'table_session',
  'table_cover',
  'bill_master',
  'bill_item',
  'bill_cover',
  'kot_master',
  'kot_item',
  'stock_ledger',
];

/// Timestamp keys that must be converted from ISO strings back to `DateTime`
/// before sending to MySQL `DATETIME(3)` columns.
const Set<String> _mysqlDateTimeKeys = {
  'created_at',
  'updated_at',
  'bill_date',
  'opened_at',
  'closed_at',
  'printed_at',
  'seen_at',
  'last_login',
  'kot_printed_at',
  'chosen_at',
  'last_seen_at',
  'last_push_at',
  'last_pull_at',
  'applied_at',
};

/// Abstraction over the restaurant's MySQL server so sync logic can be tested
/// deterministically without a live MySQL instance.
abstract interface class SyncRemote {
  Future<int> serverSchemaVersion();
  Future<DateTime> serverUtcNow();
  Future<void> applyOutboxBatch(List<SyncMutation> operations);
  Future<List<Map<String, dynamic>>> pullTableDelta({
    required String table,
    required String companyId,
    DateTime? since,
  });
  Future<void> updateDeviceStatus({
    required String companyId,
    required String deviceId,
    required int waitingCount,
    required int failedCount,
    DateTime? lastPushAt,
    DateTime? lastPullAt,
  });
  Future<bool> hasOpenSessionForTable(String companyId, String tableId);
  Future<int> allocateCommonSeries({
    required String companyId,
    required String seriesKey,
    required String periodKey,
  });
}

class MysqlSyncRemote implements SyncRemote {
  MysqlSyncRemote(this.db);
  final LocalDb db;

  @override
  Future<int> serverSchemaVersion() => LocalSchema.installedVersion(db);

  @override
  Future<DateTime> serverUtcNow() async {
    final row = await db.one('SELECT UTC_TIMESTAMP(3) AS now');
    return DateTime.parse(row!['now'] as String).toUtc();
  }

  @override
  Future<void> applyOutboxBatch(List<SyncMutation> operations) async {
    if (operations.isEmpty) return;
    await db.transaction((tx) async {
      for (final op in operations) {
        switch (op.kind) {
          case SyncMutationKind.upsert:
            final prepared = prepareMysqlRow(op.data);
            await db.save(op.table, prepared, via: tx, upsert: true);
          case SyncMutationKind.deleteById:
            await tx.exec(
              'DELETE FROM `${op.table}` WHERE id = :id',
              {'id': op.id},
            );
        }
      }
    });
  }

  static Map<String, dynamic> prepareMysqlRow(Map<String, dynamic> row) {
    final out = <String, dynamic>{};
    for (final e in row.entries) {
      // Let MySQL set `updated_at` (server time drives delta sync).
      if (e.key == 'updated_at') continue;
      final v = e.value;
      if (v is String && _mysqlDateTimeKeys.contains(e.key)) {
        out[e.key] = DateTime.tryParse(v)?.toUtc() ?? v;
      } else {
        out[e.key] = v;
      }
    }
    return out;
  }

  @override
  Future<List<Map<String, dynamic>>> pullTableDelta({
    required String table,
    required String companyId,
    DateTime? since,
  }) async {
    final cursorCol = table == 'stock_ledger' ? 'created_at' : 'updated_at';
    final hasSince = since != null;
    final whereTime = hasSince ? 'AND t.$cursorCol > :since ' : '';
    final params = <String, dynamic>{'c': companyId, 'since': ?since};

    switch (table) {
      case 'company_master':
        return db.rows(
          'SELECT * FROM company_master t WHERE t.id = :c $whereTime',
          params,
        );
      case 'user_permission':
      case 'user_access':
      case 'user_preference':
        return db.rows(
          'SELECT t.* FROM `$table` t '
          'JOIN user_profiles u ON u.id = t.user_id '
          'WHERE u.company_id = :c $whereTime',
          params,
        );
      case 'item_variant':
        return db.rows(
          'SELECT t.* FROM item_variant t '
          'JOIN item_master i ON i.id = t.item_id '
          'WHERE i.company_id = :c $whereTime',
          params,
        );
      case 'variant_recipe':
        return db.rows(
          'SELECT t.* FROM variant_recipe t '
          'JOIN raw_material r ON r.id = t.raw_material_id '
          'WHERE r.company_id = :c $whereTime',
          params,
        );
      case 'bill_item':
      case 'bill_cover':
        return db.rows(
          'SELECT t.* FROM `$table` t '
          'JOIN bill_master b ON b.id = t.bill_id '
          'WHERE b.company_id = :c $whereTime',
          params,
        );
      case 'kot_item':
        return db.rows(
          'SELECT t.* FROM kot_item t '
          'JOIN kot_master k ON k.id = t.kot_id '
          'WHERE k.company_id = :c $whereTime',
          params,
        );
      default:
        return db.rows(
          'SELECT t.* FROM `$table` t WHERE t.company_id = :c $whereTime',
          params,
        );
    }
  }

  @override
  Future<void> updateDeviceStatus({
    required String companyId,
    required String deviceId,
    required int waitingCount,
    required int failedCount,
    DateTime? lastPushAt,
    DateTime? lastPullAt,
  }) async {
    final now = DateTime.now().toUtc();
    await db.exec(
      'UPDATE devices SET last_seen_at = :t WHERE id = :id',
      {'t': now, 'id': deviceId},
    );
    try {
      await db.exec(
        'INSERT INTO device_sync_status '
        '(device_id, company_id, waiting_count, failed_count, last_push_at, last_pull_at) '
        'VALUES (:d, :c, :w, :f, :pu, :pl) '
        'ON DUPLICATE KEY UPDATE waiting_count = VALUES(waiting_count), '
        'failed_count = VALUES(failed_count), '
        'last_push_at = COALESCE(VALUES(last_push_at), last_push_at), '
        'last_pull_at = COALESCE(VALUES(last_pull_at), last_pull_at)',
        {
          'd': deviceId,
          'c': companyId,
          'w': waitingCount,
          'f': failedCount,
          'pu': lastPushAt,
          'pl': lastPullAt,
        },
      );
    } on LocalDbException catch (e) {
      if (isOfflineError(e)) rethrow;
      // Older v2 database that hasn't run the new `device_sync_status` table yet.
    }
  }

  @override
  Future<bool> hasOpenSessionForTable(String companyId, String tableId) async {
    final row = await db.one(
      "SELECT id FROM table_session WHERE company_id = :c AND table_id = :t AND status = 'open' LIMIT 1",
      {'c': companyId, 't': tableId},
    );
    return row != null;
  }

  @override
  Future<int> allocateCommonSeries({
    required String companyId,
    required String seriesKey,
    required String periodKey,
  }) => db.transaction((tx) async {
    final p = {'c': companyId, 'k': seriesKey, 'd': '', 'p': periodKey};
    await tx.exec(
      'INSERT INTO number_series (company_id, series_key, device_code, period_key, next_value) '
      'VALUES (:c, :k, :d, :p, 1) ON DUPLICATE KEY UPDATE next_value = next_value',
      p,
    );
    final row = await tx.one(
      'SELECT next_value FROM number_series '
      'WHERE company_id = :c AND series_key = :k AND device_code = :d AND period_key = :p FOR UPDATE',
      p,
    );
    final value = row!['next_value'] as int;
    await tx.exec(
      'UPDATE number_series SET next_value = :n '
      'WHERE company_id = :c AND series_key = :k AND device_code = :d AND period_key = :p',
      {...p, 'n': value + 1},
    );
    return value;
  });
}

class SyncEngine {
  SyncEngine({
    required this.store,
    required this.remote,
    this.maxPushAttempts = 3,
    this.appSchemaVersion = kLocalSchemaVersion,
  });

  final OfflineStore store;
  final SyncRemote remote;
  final int maxPushAttempts;
  final int appSchemaVersion;

  final ValueNotifier<SyncSnapshot> status = ValueNotifier(
    const SyncSnapshot(state: SyncConnectionState.synced),
  );

  Timer? _timer;
  Future<void>? _activeSync;
  bool _offline = false;
  bool _schemaMismatch = false;
  int? _serverSchemaVersion;
  bool _disposed = false;

  bool get isOffline => _offline;
  bool get hasSchemaMismatch => _schemaMismatch;

  void startPeriodic({Duration interval = const Duration(seconds: 45)}) {
    _timer?.cancel();
    _timer = Timer.periodic(interval, (_) {
      unawaited(syncNow());
    });
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    status.dispose();
  }

  Future<void> refreshSnapshot({bool syncing = false}) async {
    if (_disposed) return;
    try {
      final pending = await store.pendingOutbox();
      final failed = await store.failedOutbox();
      final devices = await store.getDevices();
      final lastPush = await store.getMetaTime('last_push_at');
      final lastPull = await store.getMetaTime('last_pull_at');
      final state = _offline
          ? SyncConnectionState.offline
          : (pending.isNotEmpty || failed.isNotEmpty)
              ? SyncConnectionState.waiting
              : SyncConnectionState.synced;
      if (_disposed) return;
      status.value = SyncSnapshot(
        state: state,
        lastPushAt: lastPush,
        lastPullAt: lastPull,
        pendingItems: pending,
        failedItems: failed,
        devices: devices,
        syncing: syncing,
        schemaMismatch: _schemaMismatch,
        serverSchemaVersion: _serverSchemaVersion,
      );
    } on Object {
      if (_disposed) return;
      rethrow;
    }
  }

  void markOffline() {
    _offline = true;
    unawaited(refreshSnapshot());
  }

  void markOnline() {
    _offline = false;
    unawaited(refreshSnapshot());
  }

  /// Runs push + pull + device heartbeat + periodic 7-day purge.
  Future<void> syncNow() {
    if (_activeSync != null) return _activeSync!;
    final future = _runSync().whenComplete(() {
      _activeSync = null;
    });
    _activeSync = future;
    return future;
  }

  Future<void> pushNow() {
    if (_activeSync != null) return _activeSync!;
    final future = _runPushOnly().whenComplete(() {
      _activeSync = null;
    });
    _activeSync = future;
    return future;
  }

  Future<void> retryFailed(String outboxId) async {
    await store.db.exec(
      "UPDATE sync_outbox SET status = 'pending', attempts = 0, last_error = NULL "
      'WHERE id = :id',
      {'id': outboxId},
    );
    await refreshSnapshot();
    await syncNow();
  }

  Future<bool> _checkSchemaVersion() async {
    final serverVersion = await remote.serverSchemaVersion();
    _serverSchemaVersion = serverVersion;
    if (serverVersion > appSchemaVersion) {
      _schemaMismatch = true;
      await refreshSnapshot();
      return false;
    }
    _schemaMismatch = false;
    return true;
  }

  Future<void> _runPushOnly() async {
    await refreshSnapshot(syncing: true);
    try {
      if (!await _checkSchemaVersion()) return;
      await _pushPending();
      _offline = false;
      final counts = await store.outboxCounts();
      await remote.updateDeviceStatus(
        companyId: store.companyId,
        deviceId: store.deviceId,
        waitingCount: counts.pending,
        failedCount: counts.failed,
        lastPushAt: await store.getMetaTime('last_push_at'),
      );
    } on Object catch (e) {
      if (isOfflineError(e)) {
        _offline = true;
      } else {
        rethrow;
      }
    } finally {
      await refreshSnapshot(syncing: false);
    }
  }

  Future<void> _runSync() async {
    await refreshSnapshot(syncing: true);
    try {
      if (!await _checkSchemaVersion()) return;
      final pushedOk = await _pushPending();
      if (!pushedOk && _offline) return;
      await _pullDeltas();
      _offline = false;

      final counts = await store.outboxCounts();
      await remote.updateDeviceStatus(
        companyId: store.companyId,
        deviceId: store.deviceId,
        waitingCount: counts.pending,
        failedCount: counts.failed,
        lastPushAt: await store.getMetaTime('last_push_at'),
        lastPullAt: await store.getMetaTime('last_pull_at'),
      );
      await _maybePurgeOldSyncedRows();
    } on Object catch (e) {
      if (isOfflineError(e)) {
        _offline = true;
      } else {
        debugPrint('Sync error: $e');
      }
    } finally {
      await refreshSnapshot(syncing: false);
    }
  }

  Future<bool> _pushPending() async {
    final pending = await store.pendingOutbox(limit: 200);
    if (pending.isEmpty) return true;

    // Group sequential pending items into batches of up to ~50 mutations when
    // none have failed yet; if any item has prior errors or batch fails, isolate
    // per item so a single bad row never blocks the rest.
    var i = 0;
    while (i < pending.length) {
      final batch = <SyncOutboxItem>[];
      var opCount = 0;
      while (i < pending.length &&
          pending[i].attempts == 0 &&
          (batch.isEmpty || opCount + pending[i].operations.length <= 50)) {
        batch.add(pending[i]);
        opCount += pending[i].operations.length;
        i++;
      }

      if (batch.length > 1) {
        try {
          await remote.applyOutboxBatch([
            for (final item in batch) ...item.operations,
          ]);
          for (final item in batch) {
            await store.db.exec(
              'DELETE FROM sync_outbox WHERE id = :id',
              {'id': item.id},
            );
          }
          await store.setMetaTime('last_push_at', DateTime.now().toUtc());
          continue;
        } on Object catch (e) {
          if (isOfflineError(e)) {
            _offline = true;
            return false;
          }
          // Fall through to try each item in `batch` individually so only the
          // offending item increments attempts / becomes `failed`.
        }
      } else if (batch.isEmpty) {
        batch.add(pending[i++]);
      }

      for (final item in batch) {
        try {
          await remote.applyOutboxBatch(item.operations);
          await store.db.exec(
            'DELETE FROM sync_outbox WHERE id = :id',
            {'id': item.id},
          );
          await store.setMetaTime('last_push_at', DateTime.now().toUtc());
        } on Object catch (e) {
          if (isOfflineError(e)) {
            _offline = true;
            return false;
          }
          final nextAttempts = item.attempts + 1;
          final nextStatus = nextAttempts >= maxPushAttempts ? 'failed' : 'pending';
          await store.db.exec(
            'UPDATE sync_outbox SET attempts = :a, status = :s, last_error = :err WHERE id = :id',
            {
              'a': nextAttempts,
              's': nextStatus,
              'err': '$e',
              'id': item.id,
            },
          );
        }
      }
    }
    return true;
  }

  Future<void> _pullDeltas() async {
    final serverNow = await remote.serverUtcNow();
    // 1-second overlap ensures rows written at the exact same millisecond aren't skipped.
    final nextCursor = serverNow.subtract(const Duration(seconds: 1));
    final protectedIds = await store.lockedOutboxRecordIds();

    for (final table in kPulledTables) {
      final metaKey = 'pull_$table';
      final isFullReplace =
          table == 'printer_route' ||
          table == 'item_menu_session' ||
          table == 'variant_recipe';
      final since = isFullReplace ? null : await store.getMetaTime(metaKey);
      final rows = await remote.pullTableDelta(
        table: table,
        companyId: store.companyId,
        since: since,
      );
      if (isFullReplace) {
        await store.db.transaction((tx) async {
          if (table == 'variant_recipe') {
            await tx.exec(
              'DELETE FROM variant_recipe WHERE raw_material_id IN '
              '(SELECT id FROM raw_material WHERE company_id = :c)',
              {'c': store.companyId},
            );
          } else {
            await tx.exec(
              'DELETE FROM "$table" WHERE company_id = :c',
              {'c': store.companyId},
            );
          }
          for (final r in rows) {
            await store.db.save(table, r, via: tx, upsert: true);
          }
        });
      } else if (rows.isNotEmpty) {
        await store.db.transaction((tx) async {
          for (final r in rows) {
            final id = r['id'];
            if (id is String && protectedIds.contains(id)) continue;
            await store.db.save(table, r, via: tx, upsert: true);
          }
        });
      }
      await store.setMetaTime(metaKey, nextCursor);
    }

    await store.setMetaTime('last_pull_at', serverNow);
  }

  Future<void> _maybePurgeOldSyncedRows() async {
    final lastPurge = await store.getMetaTime('last_purge_at');
    final now = DateTime.now().toUtc();
    if (lastPurge != null && now.difference(lastPurge) < const Duration(hours: 6)) {
      return;
    }
    await store.db.purgeSyncedOlderThan(const Duration(days: 7), now: now);
    await store.setMetaTime('last_purge_at', now);
  }
}
