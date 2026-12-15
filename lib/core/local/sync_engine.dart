/// Push/pull sync engine between the on-device SQLite mirror (`OfflineStore`)
/// and the restaurant's MySQL server (`SyncRemote`).
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'local_db.dart';
import '../../models/models.dart';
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
  'buffet_session',
  'table_master',
  'item_master',
  'item_variant',
  'item_menu_session',
  'item_session_closure',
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

/// Master tables whose changes should refresh in-memory Riverpod providers.
const Set<String> kMasterPulledTables = {
  'company_master',
  'company_hsn',
  'company_settings',
  'printer',
  'company_print_config',
  'printer_route',
  'user_profiles',
  'user_permission',
  'access_role',
  'user_access',
  'item_category',
  'table_section',
  'menu_session',
  'buffet_session',
  'item_master',
  'item_variant',
  'item_menu_session',
  'item_session_closure',
  'raw_material',
  'variant_recipe',
};

/// Tables added in schema v2/v3 that may not exist on older MySQL servers.
const Set<String> _optionalPulledTables = {
  'device_sync_status',
  'access_role',
  'user_access',
  'buffet_session',
  'item_session_closure',
};

/// Timestamp keys that must be converted from ISO strings back to `DateTime`
/// before sending to MySQL `DATETIME(3)` columns.
const Set<String> _mysqlDateTimeKeys = {
  'created_at',
  'updated_at',
  'bill_date',
  'opened_at',
  'closed_at',
  'reopened_at',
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

class OpenTableBundle {
  const OpenTableBundle({
    required this.session,
    this.covers = const [],
    this.bills = const [],
    this.billItems = const [],
  });

  final Map<String, dynamic> session;
  final List<Map<String, dynamic>> covers;
  final List<Map<String, dynamic>> bills;
  final List<Map<String, dynamic>> billItems;
}

class OpenBillBundle {
  const OpenBillBundle({required this.bill, this.billItems = const []});

  final Map<String, dynamic> bill;
  final List<Map<String, dynamic>> billItems;
}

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
  Future<OpenTableBundle?> fetchOpenTableBundle(String companyId, String tableId);
  Future<Map<String, dynamic>?> fetchCoverByNumber(String sessionId, int coverNumber);
  Future<OpenBillBundle?> fetchOpenBillBundleForCover(String coverId);
  Future<bool> kotNumberExists(String companyId, String kotNumber);
  Future<bool> billNumberExists(String companyId, String billNumber);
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
            if (op.table == 'bill_cover' &&
                prepared['bill_id'] != null &&
                prepared['cover_id'] != null) {
              final existing = await tx.one(
                'SELECT id FROM bill_cover WHERE bill_id = :b AND cover_id = :c LIMIT 1',
                {'b': prepared['bill_id'], 'c': prepared['cover_id']},
              );
              if (existing != null) {
                prepared['id'] = existing['id'];
              }
            }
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

    try {
      switch (table) {
        case 'company_master':
          return await db.rows(
            'SELECT * FROM company_master t WHERE t.id = :c $whereTime',
            params,
          );
        case 'user_permission':
        case 'user_access':
        case 'user_preference':
          return await db.rows(
            'SELECT t.* FROM `$table` t '
            'JOIN user_profiles u ON u.id = t.user_id '
            'WHERE u.company_id = :c $whereTime',
            params,
          );
        case 'item_variant':
          return await db.rows(
            'SELECT t.* FROM item_variant t '
            'JOIN item_master i ON i.id = t.item_id '
            'WHERE i.company_id = :c $whereTime',
            params,
          );
        case 'variant_recipe':
          return await db.rows(
            'SELECT t.* FROM variant_recipe t '
            'JOIN raw_material r ON r.id = t.raw_material_id '
            'WHERE r.company_id = :c $whereTime',
            params,
          );
        case 'bill_item':
        case 'bill_cover':
          return await db.rows(
            'SELECT t.* FROM `$table` t '
            'JOIN bill_master b ON b.id = t.bill_id '
            'WHERE b.company_id = :c $whereTime',
            params,
          );
        case 'kot_item':
          return await db.rows(
            'SELECT t.* FROM kot_item t '
            'JOIN kot_master k ON k.id = t.kot_id '
            'WHERE k.company_id = :c $whereTime',
            params,
          );
        default:
          return await db.rows(
            'SELECT t.* FROM `$table` t WHERE t.company_id = :c $whereTime',
            params,
          );
      }
    } on Object catch (e) {
      if (_optionalPulledTables.contains(table) && isMissingMysqlTableError(e)) {
        return const [];
      }
      rethrow;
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

  Future<Map<String, dynamic>?> _findOpenSessionRow(
    String companyId,
    String tableId,
  ) async {
    final direct = await db.one(
      "SELECT * FROM table_session WHERE company_id = :c AND table_id = :t AND status = 'open' LIMIT 1",
      {'c': companyId, 't': tableId},
    );
    if (direct != null) return direct;
    try {
      final rows = await db.rows(
        "SELECT * FROM table_session WHERE company_id = :c AND status = 'open' AND merged_table_ids IS NOT NULL",
        {'c': companyId},
      );
      for (final s in rows) {
        if (parseMergedTableIds(s['merged_table_ids']).contains(tableId)) {
          return s;
        }
      }
    } catch (_) {}
    return null;
  }

  @override
  Future<bool> hasOpenSessionForTable(String companyId, String tableId) async {
    return (await _findOpenSessionRow(companyId, tableId)) != null;
  }

  @override
  Future<OpenTableBundle?> fetchOpenTableBundle(
    String companyId,
    String tableId,
  ) async {
    final session = await _findOpenSessionRow(companyId, tableId);
    if (session == null) return null;
    final sid = session['id'] as String;
    final covers = await db.rows(
      'SELECT * FROM table_cover WHERE table_session_id = :s',
      {'s': sid},
    );
    final bills = await db.rows(
      "SELECT * FROM bill_master WHERE table_session_id = :s AND status = 'open'",
      {'s': sid},
    );
    final billItems = <Map<String, dynamic>>[];
    if (bills.isNotEmpty) {
      final names = [for (var i = 0; i < bills.length; i++) ':b$i'];
      billItems.addAll(
        await db.rows(
          'SELECT * FROM bill_item WHERE bill_id IN (${names.join(', ')})',
          {for (var i = 0; i < bills.length; i++) 'b$i': bills[i]['id']},
        ),
      );
    }
    return OpenTableBundle(
      session: session,
      covers: covers,
      bills: bills,
      billItems: billItems,
    );
  }

  @override
  Future<Map<String, dynamic>?> fetchCoverByNumber(
    String sessionId,
    int coverNumber,
  ) => db.one(
    'SELECT * FROM table_cover WHERE table_session_id = :s AND cover_number = :n LIMIT 1',
    {'s': sessionId, 'n': coverNumber},
  );

  @override
  Future<OpenBillBundle?> fetchOpenBillBundleForCover(String coverId) async {
    final bill = await db.one(
      "SELECT * FROM bill_master WHERE cover_id = :c AND status = 'open' LIMIT 1",
      {'c': coverId},
    );
    if (bill == null) return null;
    final items = await db.rows(
      'SELECT * FROM bill_item WHERE bill_id = :b',
      {'b': bill['id']},
    );
    return OpenBillBundle(bill: bill, billItems: items);
  }

  @override
  Future<bool> kotNumberExists(String companyId, String kotNumber) async {
    final row = await db.one(
      'SELECT 1 AS x FROM kot_master WHERE company_id = :c AND kot_number = :k LIMIT 1',
      {'c': companyId, 'k': kotNumber},
    );
    return row != null;
  }

  @override
  Future<bool> billNumberExists(String companyId, String billNumber) async {
    final row = await db.one(
      'SELECT 1 AS x FROM bill_master WHERE company_id = :c AND bill_number = :b LIMIT 1',
      {'c': companyId, 'b': billNumber},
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

  /// Increments whenever a sync pull modifies any master table in SQLite.
  final ValueNotifier<int> masterVersion = ValueNotifier<int>(0);

  Timer? _timer;
  Future<void>? _activeSync;
  bool _offline = false;
  bool _schemaMismatch = false;
  bool _schemaCheckedOnline = false;
  int? _serverSchemaVersion;
  bool _disposed = false;
  Object? _lastSyncError;

  bool get isOffline => _offline;
  bool get hasSchemaMismatch => _schemaMismatch;
  Object? get lastSyncError => _lastSyncError;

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
    masterVersion.dispose();
  }

  Future<void> refreshSnapshot({bool syncing = false}) async {
    if (_disposed) return;
    try {
      await store.purgeOldSyncedOutbox();
      final pending = await store.pendingOutbox();
      final failed = await store.failedOutbox();
      final recentSynced = await store.recentSyncedOutbox();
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
        recentSyncedItems: recentSynced,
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
    _schemaCheckedOnline = false;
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

  /// Fast delta pull of master tables only (used right after admin master saves).
  Future<void> pullMastersNow() {
    if (_activeSync != null) return _activeSync!;
    final future = _runMasterPullOnly().whenComplete(() {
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
    final allFailed = await store.failedOutbox(limit: 1000);
    final toReset = <String>{outboxId};
    final seedIds = <String>{};
    for (final f in allFailed) {
      if (f.id == outboxId) {
        seedIds.addAll(_mutatedIds(f.operations));
        break;
      }
    }
    var added = true;
    while (added && seedIds.isNotEmpty) {
      added = false;
      for (final f in allFailed) {
        if (toReset.contains(f.id)) continue;
        if (_referencedIds(f.operations).any(seedIds.contains)) {
          toReset.add(f.id);
          seedIds.addAll(_mutatedIds(f.operations));
          added = true;
        }
      }
    }
    for (final id in toReset) {
      await store.db.exec(
        "UPDATE sync_outbox SET status = 'pending', attempts = 0, last_error = NULL "
        'WHERE id = :id',
        {'id': id},
      );
    }
    await refreshSnapshot();
    await syncNow();
  }

  static const _preWriteCheckTimeout = Duration(seconds: 3);

  /// Pulls any open session (plus its active covers, open bills & items) for
  /// [tableId] directly into SQLite when SQLite does not yet see one.
  Future<bool> ensureOpenTableSynced(String companyId, String tableId) async {
    final localOpen = await store.db.one(
      "SELECT id FROM table_session WHERE company_id = :c AND table_id = :t AND status = 'open' LIMIT 1",
      {'c': companyId, 't': tableId},
    );
    if (localOpen != null) return true;
    if (_offline) return false;
    try {
      final bundle = await remote
          .fetchOpenTableBundle(companyId, tableId)
          .timeout(_preWriteCheckTimeout);
      if (bundle == null) return false;
      await _saveOpenTableBundle(bundle);
      return true;
    } on Object catch (e) {
      if (isOfflineError(e)) {
        markOffline();
      }
      return false;
    }
  }

  /// Pulls a cover with `(sessionId, coverNumber)` directly into SQLite if it
  /// already exists on the server.
  Future<bool> ensureCoverSynced(String sessionId, int coverNumber) async {
    final local = await store.db.one(
      'SELECT id FROM table_cover WHERE table_session_id = :s AND cover_number = :n LIMIT 1',
      {'s': sessionId, 'n': coverNumber},
    );
    if (local != null) return true;
    if (_offline) return false;
    try {
      final cov = await remote
          .fetchCoverByNumber(sessionId, coverNumber)
          .timeout(_preWriteCheckTimeout);
      if (cov == null) return false;
      final protectedIds = await store.lockedOutboxRecordIds();
      final id = cov['id'];
      if (id is String && protectedIds.contains(id)) return false;
      await store.db.save('table_cover', cov, upsert: true);
      return true;
    } on Object catch (e) {
      if (isOfflineError(e)) {
        markOffline();
      }
      return false;
    }
  }

  /// Verifies that each cover in [coverIds] still has an open bill on the
  /// server (when online and not locally queued as an offline-created cover),
  /// syncing any remote updates into SQLite before local settlement/edit.
  Future<void> ensureCoversOpenFromServer(List<String> coverIds) async {
    if (_offline || coverIds.isEmpty) return;
    final protectedIds = await store.lockedOutboxRecordIds();
    for (final cid in coverIds) {
      final localBill = await store.db.one(
        "SELECT id FROM bill_master WHERE cover_id = :c AND status = 'open' LIMIT 1",
        {'c': cid},
      );
      if (localBill != null && protectedIds.contains(localBill['id'])) {
        continue;
      }
      if (protectedIds.contains(cid)) continue;
      try {
        final bundle = await remote
            .fetchOpenBillBundleForCover(cid)
            .timeout(_preWriteCheckTimeout);
        if (bundle == null) {
          throw Exception('Bill already settled on another device.');
        }
        await store.db.transaction((tx) async {
          final bid = bundle.bill['id'];
          if (bid is! String || !protectedIds.contains(bid)) {
            await store.db.save('bill_master', bundle.bill, via: tx, upsert: true);
          }
          for (final bi in bundle.billItems) {
            final biId = bi['id'];
            if (biId is String && protectedIds.contains(biId)) continue;
            await store.db.save('bill_item', bi, via: tx, upsert: true);
          }
        });
      } on Object catch (e) {
        if (isOfflineError(e)) {
          markOffline();
          return;
        }
        rethrow;
      }
    }
  }

  Future<void> _saveOpenTableBundle(OpenTableBundle bundle) async {
    final protectedIds = await store.lockedOutboxRecordIds();
    await store.db.transaction((tx) async {
      final sid = bundle.session['id'];
      if (sid is! String || !protectedIds.contains(sid)) {
        await store.db.save('table_session', bundle.session, via: tx, upsert: true);
      }
      for (final c in bundle.covers) {
        final cid = c['id'];
        if (cid is String && protectedIds.contains(cid)) continue;
        await store.db.save('table_cover', c, via: tx, upsert: true);
      }
      for (final b in bundle.bills) {
        final bid = b['id'];
        if (bid is String && protectedIds.contains(bid)) continue;
        await store.db.save('bill_master', b, via: tx, upsert: true);
      }
      for (final bi in bundle.billItems) {
        final biId = bi['id'];
        if (biId is String && protectedIds.contains(biId)) continue;
        await store.db.save('bill_item', bi, via: tx, upsert: true);
      }
    });
  }

  Future<bool> _checkSchemaVersion({bool force = false}) async {
    if (!force && _schemaCheckedOnline && !_schemaMismatch) return true;
    final serverVersion = await remote.serverSchemaVersion();
    _serverSchemaVersion = serverVersion;
    if (serverVersion > appSchemaVersion) {
      _schemaMismatch = true;
      _schemaCheckedOnline = false;
      await refreshSnapshot();
      return false;
    }
    _schemaMismatch = false;
    _schemaCheckedOnline = true;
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
        _schemaCheckedOnline = false;
      } else {
        rethrow;
      }
    } finally {
      await refreshSnapshot(syncing: false);
    }
  }

  Future<void> _runMasterPullOnly() async {
    await refreshSnapshot(syncing: true);
    try {
      if (!await _checkSchemaVersion()) return;
      await _pullDeltas(tables: kMasterPulledTables);
      _offline = false;
    } on Object catch (e) {
      if (isOfflineError(e)) {
        _offline = true;
        _schemaCheckedOnline = false;
      } else {
        debugPrint('Master pull error: $e');
      }
    } finally {
      await refreshSnapshot(syncing: false);
    }
  }

  Future<void> _runSync() async {
    _lastSyncError = null;
    await refreshSnapshot(syncing: true);
    try {
      if (!await _checkSchemaVersion(force: true)) return;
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
        _schemaCheckedOnline = false;
      } else {
        _lastSyncError = e;
        debugPrint('Sync error: $e');
      }
    } finally {
      await refreshSnapshot(syncing: false);
    }
  }

  static const _parentFkKeys = {
    'table_session_id',
    'cover_id',
    'bill_id',
    'kot_id',
    'bill_item_id',
    'kot_item_id',
  };

  static Set<String> _mutatedIds(List<SyncMutation> ops) {
    final ids = <String>{};
    for (final op in ops) {
      if (op.kind == SyncMutationKind.deleteById) {
        if (op.id != null) ids.add(op.id!);
      } else {
        final id = op.data['id'];
        if (id is String && id.isNotEmpty) ids.add(id);
      }
    }
    return ids;
  }

  static Set<String> _referencedIds(List<SyncMutation> ops) {
    final ids = _mutatedIds(ops);
    for (final op in ops) {
      if (op.kind != SyncMutationKind.upsert) continue;
      for (final k in _parentFkKeys) {
        final v = op.data[k];
        if (v is String && v.isNotEmpty) ids.add(v);
      }
    }
    return ids;
  }

  static bool _isBlocked(SyncOutboxItem item, Set<String> blockedIds) =>
      blockedIds.isNotEmpty &&
      _referencedIds(item.operations).any(blockedIds.contains);

  Future<bool> _pushPending() async {
    final failed = await store.failedOutbox(limit: 1000);
    final blockedIds = <String>{
      for (final f in failed) ..._mutatedIds(f.operations),
    };

    var pending = await store.pendingOutbox(limit: 500);
    if (pending.isEmpty) return true;

    // Group sequential unblocked pending items into batches of up to ~50
    // mutations when none have failed yet; if any item has prior errors or a
    // batch fails, isolate per item and hold any dependent child items whenever
    // a parent mutation fails.
    var i = 0;
    while (i < pending.length) {
      if (_isBlocked(pending[i], blockedIds)) {
        i++;
        continue;
      }

      final batch = <SyncOutboxItem>[];
      var opCount = 0;
      while (i < pending.length &&
          pending[i].attempts == 0 &&
          !_isBlocked(pending[i], blockedIds) &&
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
            await store.markOutboxSynced(item.id);
          }
          await store.setMetaTime('last_push_at', DateTime.now().toUtc());
          continue;
        } on Object catch (e) {
          if (isOfflineError(e)) {
            _offline = true;
            return false;
          }
          // Fall through to try each item in `batch` individually so only the
          // offending item increments attempts / becomes `failed` while
          // dependent follow-up items are held.
        }
      } else if (batch.isEmpty) {
        batch.add(pending[i++]);
      }

      var reloaded = false;
      for (final item in batch) {
        if (_isBlocked(item, blockedIds)) continue;
        try {
          await remote.applyOutboxBatch(item.operations);
          await store.markOutboxSynced(item.id);
          await store.setMetaTime('last_push_at', DateTime.now().toUtc());
        } on Object catch (e) {
          if (isOfflineError(e)) {
            _offline = true;
            return false;
          }
          if (isDuplicateMysqlKeyError(e)) {
            try {
              final resolved = await _tryResolveDuplicateKey(item, e);
              if (resolved != null) {
                await remote.applyOutboxBatch(resolved);
                await store.markOutboxSynced(item.id);
                await store.setMetaTime('last_push_at', DateTime.now().toUtc());
                // Rewriting SQLite outbox payloads invalidates in-memory
                // items loaded earlier in `pending` / `batch`; reload them.
                pending = await store.pendingOutbox(limit: 500);
                i = 0;
                reloaded = true;
                break;
              }
            } on Object catch (re) {
              if (isOfflineError(re)) {
                _offline = true;
                return false;
              }
            }
          }

          blockedIds.addAll(_mutatedIds(item.operations));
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
      if (reloaded) continue;
    }
    return true;
  }

  Future<List<SyncMutation>?> _tryResolveDuplicateKey(
    SyncOutboxItem item,
    Object error,
  ) async {
    final cause = error is LocalDbException ? error.cause : null;
    final errText = '$error ${cause ?? ''}'.toLowerCase();
    if (errText.contains('uq_session_one_open_per_table') ||
        errText.contains('open_table_key')) {
      return _resolveOpenSessionConflict(item);
    }
    if (errText.contains('uq_cover_session_number')) {
      return _resolveCoverConflict(item);
    }
    if (errText.contains('uq_bill_one_open_per_cover') ||
        errText.contains('open_cover_key')) {
      return _resolveOpenBillConflict(item);
    }
    if (errText.contains('uq_kot_company_number')) {
      return _resolveKotNumberConflict(item);
    }
    if (errText.contains('uq_bill_company_number')) {
      return _resolveBillNumberConflict(item);
    }
    return null;
  }

  Future<List<SyncMutation>?> _resolveOpenSessionConflict(
    SyncOutboxItem item,
  ) async {
    Map<String, dynamic>? localSession;
    for (final op in item.operations) {
      if (op.kind == SyncMutationKind.upsert &&
          op.table == 'table_session' &&
          op.data['status'] == 'open') {
        localSession = op.data;
        break;
      }
    }
    if (localSession == null) return null;
    final localSid = localSession['id'] as String?;
    final cid = localSession['company_id'] as String?;
    final tid = localSession['table_id'] as String?;
    if (localSid == null || cid == null || tid == null) return null;

    final bundle = await remote.fetchOpenTableBundle(cid, tid);
    if (bundle == null) return item.operations;

    final serverSid = bundle.session['id'] as String;
    if (serverSid == localSid) return null;

    final idMap = <String, String>{localSid: serverSid};
    final droppedIds = <String>{localSid};
    final serverBillById = <String, Map<String, dynamic>>{};

    for (final op in item.operations) {
      if (op.kind != SyncMutationKind.upsert || op.table != 'table_cover') {
        continue;
      }
      if (op.data['table_session_id'] != localSid) continue;
      final localCid = op.data['id'] as String?;
      final coverNo = (op.data['cover_number'] as num?)?.toInt();
      if (localCid == null || coverNo == null) continue;
      for (final sc in bundle.covers) {
        if ((sc['cover_number'] as num?)?.toInt() == coverNo &&
            sc['status'] == 'active') {
          final serverCid = sc['id'] as String;
          idMap[localCid] = serverCid;
          droppedIds.add(localCid);
          break;
        }
      }
    }

    for (final op in item.operations) {
      if (op.kind != SyncMutationKind.upsert ||
          op.table != 'bill_master' ||
          op.data['status'] != 'open') {
        continue;
      }
      final localBid = op.data['id'] as String?;
      final rawCid = op.data['cover_id'] as String?;
      final mappedCid = rawCid == null ? null : (idMap[rawCid] ?? rawCid);
      if (localBid == null || mappedCid == null) continue;
      for (final sb in bundle.bills) {
        if (sb['cover_id'] == mappedCid && sb['status'] == 'open') {
          final serverBid = sb['id'] as String;
          idMap[localBid] = serverBid;
          serverBillById[serverBid] = sb;
          break;
        }
      }
    }

    final updatedBills = await _applyIdRemapLocally(
      itemId: item.id,
      bundle: bundle,
      idMap: idMap,
      droppedIds: droppedIds,
      serverBillById: serverBillById,
    );

    return _rewriteOperations(
      item.operations,
      idMap: idMap,
      droppedIds: droppedIds,
      updatedBills: updatedBills,
    );
  }

  Future<List<SyncMutation>?> _resolveCoverConflict(SyncOutboxItem item) async {
    Map<String, dynamic>? localCover;
    for (final op in item.operations) {
      if (op.kind == SyncMutationKind.upsert && op.table == 'table_cover') {
        localCover = op.data;
        break;
      }
    }
    if (localCover == null) return null;
    final localCid = localCover['id'] as String?;
    final sid = localCover['table_session_id'] as String?;
    final coverNo = (localCover['cover_number'] as num?)?.toInt();
    if (localCid == null || sid == null || coverNo == null) return null;

    final serverCover = await remote.fetchCoverByNumber(sid, coverNo);
    if (serverCover == null) return item.operations;
    final serverCid = serverCover['id'] as String;
    if (serverCid == localCid) return null;

    final idMap = {localCid: serverCid};
    final droppedIds = {localCid};
    await _applyIdRemapLocally(
      itemId: item.id,
      extraCovers: [serverCover],
      idMap: idMap,
      droppedIds: droppedIds,
      serverBillById: const {},
    );
    return _rewriteOperations(
      item.operations,
      idMap: idMap,
      droppedIds: droppedIds,
      updatedBills: const {},
    );
  }

  Future<List<SyncMutation>?> _resolveOpenBillConflict(
    SyncOutboxItem item,
  ) async {
    Map<String, dynamic>? localBill;
    for (final op in item.operations) {
      if (op.kind == SyncMutationKind.upsert &&
          op.table == 'bill_master' &&
          op.data['status'] == 'open') {
        localBill = op.data;
        break;
      }
    }
    if (localBill == null) return null;
    final localBid = localBill['id'] as String?;
    final coverId = localBill['cover_id'] as String?;
    if (localBid == null || coverId == null) return null;

    final bundle = await remote.fetchOpenBillBundleForCover(coverId);
    if (bundle == null) return item.operations;
    final serverBid = bundle.bill['id'] as String;
    if (serverBid == localBid) return null;

    final idMap = {localBid: serverBid};
    final serverBillById = {serverBid: bundle.bill};
    final updatedBills = await _applyIdRemapLocally(
      itemId: item.id,
      extraBills: [bundle.bill],
      extraBillItems: bundle.billItems,
      idMap: idMap,
      droppedIds: const {},
      serverBillById: serverBillById,
    );
    return _rewriteOperations(
      item.operations,
      idMap: idMap,
      droppedIds: const {},
      updatedBills: updatedBills,
    );
  }

  Future<List<SyncMutation>?> _resolveKotNumberConflict(
    SyncOutboxItem item,
  ) async {
    final renames = <String, String>{};
    for (final op in item.operations) {
      if (op.kind != SyncMutationKind.upsert || op.table != 'kot_master') {
        continue;
      }
      final kotId = op.data['id'] as String?;
      final cid = op.data['company_id'] as String?;
      final kotNo = op.data['kot_number'] as String?;
      if (kotId == null || cid == null || kotNo == null || kotNo.isEmpty) {
        continue;
      }
      if (!await remote.kotNumberExists(cid, kotNo)) continue;
      final createdAt = DateTime.tryParse(
        (op.data['created_at'] as String?) ?? '',
      )?.toLocal();
      final dateTag = createdAt == null
          ? 'D'
          : '${createdAt.month.toString().padLeft(2, '0')}${createdAt.day.toString().padLeft(2, '0')}';
      var candidate = '$kotNo/$dateTag';
      var suffix = 2;
      while (await remote.kotNumberExists(cid, candidate)) {
        candidate = '$kotNo/$dateTag-$suffix';
        suffix++;
      }
      renames[kotId] = candidate;
    }
    if (renames.isEmpty) return null;

    await store.db.transaction((tx) async {
      for (final e in renames.entries) {
        await tx.exec(
          'UPDATE kot_master SET kot_number = :n WHERE id = :id',
          {'n': e.value, 'id': e.key},
        );
      }
      final queued = await tx.rows(
        "SELECT id, payload_json, display_number FROM sync_outbox WHERE status IN ('pending', 'failed')",
      );
      for (final row in queued) {
        final raw = row['payload_json'] as String?;
        if (raw == null || raw.isEmpty) continue;
        final ops = [
          for (final m in jsonDecode(raw) as List<dynamic>)
            SyncMutation.fromJson(Map<String, dynamic>.from(m as Map)),
        ];
        var changed = false;
        String? nextDisplay;
        final rewritten = [
          for (final op in ops)
            if (op.kind == SyncMutationKind.upsert &&
                op.table == 'kot_master' &&
                renames.containsKey(op.data['id']))
              () {
                changed = true;
                final newNo = renames[op.data['id']]!;
                nextDisplay ??= newNo;
                return SyncMutation.upsert(
                  table: op.table,
                  data: {...op.data, 'kot_number': newNo},
                );
              }()
            else
              op,
        ];
        if (changed) {
          await tx.exec(
            'UPDATE sync_outbox SET payload_json = :p, display_number = :d WHERE id = :id',
            {
              'p': jsonEncode([for (final o in rewritten) o.toJson()]),
              'd': nextDisplay ?? row['display_number'],
              'id': row['id'],
            },
          );
        }
      }
    });

    return [
      for (final op in item.operations)
        if (op.kind == SyncMutationKind.upsert &&
            op.table == 'kot_master' &&
            renames.containsKey(op.data['id']))
          SyncMutation.upsert(
            table: op.table,
            data: {...op.data, 'kot_number': renames[op.data['id']]!},
          )
        else
          op,
    ];
  }

  Future<List<SyncMutation>?> _resolveBillNumberConflict(
    SyncOutboxItem item,
  ) async {
    final renames = <String, ({String oldNo, String newNo})>{};
    for (final op in item.operations) {
      if (op.kind != SyncMutationKind.upsert || op.table != 'bill_master') {
        continue;
      }
      final billId = op.data['id'] as String?;
      final cid = op.data['company_id'] as String?;
      final billNo = op.data['bill_number'] as String?;
      if (billId == null || cid == null || billNo == null || billNo.isEmpty) {
        continue;
      }
      if (!await remote.billNumberExists(cid, billNo)) continue;
      var suffix = 2;
      var candidate = '$billNo-$suffix';
      while (await remote.billNumberExists(cid, candidate)) {
        suffix++;
        candidate = '$billNo-$suffix';
      }
      renames[billId] = (oldNo: billNo, newNo: candidate);
    }
    if (renames.isEmpty) return null;

    final settlementRenames = <String, String>{
      for (final r in renames.values) r.oldNo: r.newNo,
    };

    await store.db.transaction((tx) async {
      for (final e in renames.entries) {
        await tx.exec(
          'UPDATE bill_master SET bill_number = :n WHERE id = :id',
          {'n': e.value.newNo, 'id': e.key},
        );
      }
      for (final s in settlementRenames.entries) {
        await tx.exec(
          'UPDATE bill_master SET settlement_no = :n WHERE settlement_no = :o',
          {'n': s.value, 'o': s.key},
        );
      }
      final queued = await tx.rows(
        "SELECT id, payload_json, display_number FROM sync_outbox WHERE status IN ('pending', 'failed')",
      );
      for (final row in queued) {
        final raw = row['payload_json'] as String?;
        if (raw == null || raw.isEmpty) continue;
        final ops = [
          for (final m in jsonDecode(raw) as List<dynamic>)
            SyncMutation.fromJson(Map<String, dynamic>.from(m as Map)),
        ];
        var changed = false;
        String? nextDisplay;
        final rewritten = _rewriteBillNumbers(
          ops,
          renames: renames,
          settlementRenames: settlementRenames,
          onDisplay: (d) {
            changed = true;
            nextDisplay ??= d;
          },
        );
        if (changed) {
          await tx.exec(
            'UPDATE sync_outbox SET payload_json = :p, display_number = :d WHERE id = :id',
            {
              'p': jsonEncode([for (final o in rewritten) o.toJson()]),
              'd': nextDisplay ?? row['display_number'],
              'id': row['id'],
            },
          );
        }
      }
    });

    return _rewriteBillNumbers(
      item.operations,
      renames: renames,
      settlementRenames: settlementRenames,
    );
  }

  static List<SyncMutation> _rewriteBillNumbers(
    List<SyncMutation> ops, {
    required Map<String, ({String oldNo, String newNo})> renames,
    required Map<String, String> settlementRenames,
    void Function(String)? onDisplay,
  }) {
    final out = <SyncMutation>[];
    for (final op in ops) {
      if (op.kind != SyncMutationKind.upsert || op.table != 'bill_master') {
        out.add(op);
        continue;
      }
      final bid = op.data['id'] as String?;
      final setNo = op.data['settlement_no'] as String?;
      final billRename = bid == null ? null : renames[bid];
      final setRename = setNo == null ? null : settlementRenames[setNo];
      if (billRename == null && setRename == null) {
        out.add(op);
        continue;
      }
      if (billRename != null) onDisplay?.call(billRename.newNo);
      out.add(
        SyncMutation.upsert(
          table: op.table,
          data: {
            ...op.data,
            if (billRename != null) 'bill_number': billRename.newNo,
            if (setRename != null) 'settlement_no': setRename,
          },
        ),
      );
    }
    return out;
  }

  Future<Map<String, Map<String, dynamic>>> _applyIdRemapLocally({
    required String itemId,
    OpenTableBundle? bundle,
    List<Map<String, dynamic>> extraCovers = const [],
    List<Map<String, dynamic>> extraBills = const [],
    List<Map<String, dynamic>> extraBillItems = const [],
    required Map<String, String> idMap,
    required Set<String> droppedIds,
    required Map<String, Map<String, dynamic>> serverBillById,
  }) async {
    final protectedIds = await store.lockedOutboxRecordIds();
    final updatedBills = <String, Map<String, dynamic>>{};

    await store.db.transaction((tx) async {
      if (bundle != null) {
        final sid = bundle.session['id'];
        if (sid is! String || !protectedIds.contains(sid)) {
          await store.db.save('table_session', bundle.session, via: tx, upsert: true);
        }
        for (final c in bundle.covers) {
          final cid = c['id'];
          if (cid is String && protectedIds.contains(cid)) continue;
          await store.db.save('table_cover', c, via: tx, upsert: true);
        }
        for (final b in bundle.bills) {
          final bid = b['id'];
          if (bid is String && protectedIds.contains(bid)) continue;
          await store.db.save('bill_master', b, via: tx, upsert: true);
        }
        for (final bi in bundle.billItems) {
          final biId = bi['id'];
          if (biId is String && protectedIds.contains(biId)) continue;
          await store.db.save('bill_item', bi, via: tx, upsert: true);
        }
      }
      for (final c in extraCovers) {
        final cid = c['id'];
        if (cid is String && protectedIds.contains(cid)) continue;
        await store.db.save('table_cover', c, via: tx, upsert: true);
      }
      for (final b in extraBills) {
        final bid = b['id'];
        if (bid is String && protectedIds.contains(bid)) continue;
        await store.db.save('bill_master', b, via: tx, upsert: true);
      }
      for (final bi in extraBillItems) {
        final biId = bi['id'];
        if (biId is String && protectedIds.contains(biId)) continue;
        await store.db.save('bill_item', bi, via: tx, upsert: true);
      }

      for (final entry in idMap.entries) {
        final oldId = entry.key;
        final newId = entry.value;
        await tx.exec(
          'UPDATE table_cover SET table_session_id = :n WHERE table_session_id = :o',
          {'n': newId, 'o': oldId},
        );
        await tx.exec(
          'UPDATE bill_master SET table_session_id = :n WHERE table_session_id = :o',
          {'n': newId, 'o': oldId},
        );
        await tx.exec(
          'UPDATE bill_master SET cover_id = :n WHERE cover_id = :o',
          {'n': newId, 'o': oldId},
        );
        await tx.exec(
          'UPDATE bill_item SET bill_id = :n WHERE bill_id = :o',
          {'n': newId, 'o': oldId},
        );
        await tx.exec(
          'UPDATE bill_cover SET bill_id = :n WHERE bill_id = :o',
          {'n': newId, 'o': oldId},
        );
        await tx.exec(
          'UPDATE bill_cover SET cover_id = :n WHERE cover_id = :o',
          {'n': newId, 'o': oldId},
        );
        await tx.exec(
          'UPDATE kot_master SET table_session_id = :n WHERE table_session_id = :o',
          {'n': newId, 'o': oldId},
        );
        await tx.exec(
          'UPDATE kot_master SET cover_id = :n WHERE cover_id = :o',
          {'n': newId, 'o': oldId},
        );
        await tx.exec(
          'UPDATE kot_master SET bill_id = :n WHERE bill_id = :o',
          {'n': newId, 'o': oldId},
        );
        await tx.exec('DELETE FROM bill_master WHERE id = :o', {'o': oldId});
        await tx.exec('DELETE FROM table_cover WHERE id = :o', {'o': oldId});
        await tx.exec('DELETE FROM table_session WHERE id = :o', {'o': oldId});
      }

      for (final entry in serverBillById.entries) {
        final serverBid = entry.key;
        final sumRow = await tx.one(
          'SELECT COALESCE(SUM(gross_amount), 0) AS s, '
          'COALESCE(SUM(cgst_amount), 0) AS c, '
          'COALESCE(SUM(sgst_amount), 0) AS g '
          'FROM bill_item WHERE bill_id = :b',
          {'b': serverBid},
        );
        final sub = (sumRow?['s'] as num?)?.toDouble() ?? 0.0;
        final cgst = (sumRow?['c'] as num?)?.toDouble() ?? 0.0;
        final sgst = (sumRow?['g'] as num?)?.toDouble() ?? 0.0;
        final merged = {
          ...entry.value,
          'subtotal': sub,
          'taxable_amount': sub,
          'cgst_amount': cgst,
          'sgst_amount': sgst,
          'discount_amount': 0.0,
          'discount_type': null,
          'discount_value': null,
          'net_sales': null,
          'round_off': 0.0,
          'total_amount': sub + cgst + sgst,
          'is_printed': false,
        };
        await store.db.save('bill_master', merged, via: tx, upsert: true);
        updatedBills[serverBid] = merged;
      }

      final queued = await tx.rows(
        "SELECT id, payload_json FROM sync_outbox WHERE status IN ('pending', 'failed')",
      );
      for (final row in queued) {
        final raw = row['payload_json'] as String?;
        if (raw == null || raw.isEmpty) continue;
        final ops = [
          for (final m in jsonDecode(raw) as List<dynamic>)
            SyncMutation.fromJson(Map<String, dynamic>.from(m as Map)),
        ];
        final isTarget = row['id'] == itemId;
        final rewritten = _rewriteOperations(
          ops,
          idMap: idMap,
          droppedIds: isTarget ? droppedIds : const {},
          updatedBills: isTarget ? updatedBills : const {},
        );
        await tx.exec(
          'UPDATE sync_outbox SET payload_json = :p WHERE id = :id',
          {
            'p': jsonEncode([for (final o in rewritten) o.toJson()]),
            'id': row['id'],
          },
        );
      }
    });

    return updatedBills;
  }

  static List<SyncMutation> _rewriteOperations(
    List<SyncMutation> ops, {
    required Map<String, String> idMap,
    required Set<String> droppedIds,
    required Map<String, Map<String, dynamic>> updatedBills,
  }) {
    final out = <SyncMutation>[];
    for (final op in ops) {
      if (op.kind == SyncMutationKind.deleteById) {
        final mappedId = op.id == null ? null : (idMap[op.id!] ?? op.id!);
        if (mappedId != null) {
          out.add(SyncMutation.deleteById(table: op.table, id: mappedId));
        }
        continue;
      }
      final rawId = op.data['id'] as String?;
      if (rawId != null && droppedIds.contains(rawId)) {
        continue;
      }
      final mappedData = <String, dynamic>{};
      for (final e in op.data.entries) {
        final v = e.value;
        if (v is String &&
            (e.key == 'id' || _parentFkKeys.contains(e.key)) &&
            idMap.containsKey(v)) {
          mappedData[e.key] = idMap[v]!;
        } else {
          mappedData[e.key] = v;
        }
      }
      final mappedId = mappedData['id'] as String?;
      if (op.table == 'bill_master' &&
          mappedId != null &&
          updatedBills.containsKey(mappedId)) {
        out.add(
          SyncMutation.upsert(
            table: 'bill_master',
            data: updatedBills[mappedId]!,
          ),
        );
      } else {
        out.add(SyncMutation.upsert(table: op.table, data: mappedData));
      }
    }
    return out;
  }

  static String _rowSignature(String table, List<Map<String, dynamic>> rows) {
    if (rows.isEmpty) return '';
    final keys = switch (table) {
      'printer_route' => rows
          .map((r) => '${r['category_key']}|${r['printer_id']}')
          .toList()
        ..sort(),
      'item_menu_session' => rows
          .map((r) => '${r['item_id']}|${r['menu_session_id']}')
          .toList()
        ..sort(),
      'variant_recipe' => rows
          .map((r) => '${r['item_variant_id']}|${r['raw_material_id']}|${r['qty_per_unit']}')
          .toList()
        ..sort(),
      _ => const <String>[],
    };
    return keys.join(';');
  }

  Future<void> _pullDeltas({Set<String>? tables}) async {
    final serverNow = await remote.serverUtcNow();
    // 1-second overlap ensures rows written at the exact same millisecond aren't skipped.
    final nextCursor = serverNow.subtract(const Duration(seconds: 1));
    final protectedIds = await store.lockedOutboxRecordIds();
    var masterChanged = false;

    for (final table in kPulledTables) {
      if (tables != null && !tables.contains(table)) continue;
      final metaKey = 'pull_$table';
      final isFullReplace =
          table == 'printer_route' ||
          table == 'item_menu_session' ||
          table == 'variant_recipe';
      final since = isFullReplace ? null : await store.getMetaTime(metaKey);
      final List<Map<String, dynamic>> rows;
      try {
        rows = await remote.pullTableDelta(
          table: table,
          companyId: store.companyId,
          since: since,
        );
      } on Object catch (e) {
        if (_optionalPulledTables.contains(table) &&
            isMissingMysqlTableError(e)) {
          debugPrint('Skipping missing optional table $table during pull: $e');
          continue;
        }
        rethrow;
      }
      if (isFullReplace) {
        final existingRows = table == 'variant_recipe'
            ? await store.db.rows(
                'SELECT vr.item_variant_id, vr.raw_material_id, vr.qty_per_unit '
                'FROM variant_recipe vr JOIN raw_material rm ON rm.id = vr.raw_material_id '
                'WHERE rm.company_id = :c',
                {'c': store.companyId},
              )
            : await store.db.rows(
                'SELECT * FROM "$table" WHERE company_id = :c',
                {'c': store.companyId},
              );
        final changed = _rowSignature(table, existingRows) != _rowSignature(table, rows);
        if (changed) {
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
          if (kMasterPulledTables.contains(table)) masterChanged = true;
        }
      } else if (rows.isNotEmpty) {
        await store.db.transaction((tx) async {
          for (final r in rows) {
            final id = r['id'];
            if (id is String && protectedIds.contains(id)) continue;
            await store.db.save(table, r, via: tx, upsert: true);
          }
        });
        if (kMasterPulledTables.contains(table)) masterChanged = true;
      }
      await store.setMetaTime(metaKey, nextCursor);
    }

    if (tables == null) {
      await store.setMetaTime('last_pull_at', serverNow);
    }
    if (masterChanged && !_disposed) {
      masterVersion.value++;
    }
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
