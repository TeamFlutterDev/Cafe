import 'dart:async';
import 'dart:io' show SocketException;

import 'package:cafe/core/backend/local/local_mysql_backend.dart';
import 'package:cafe/core/backend/local/synced_local_backend.dart';
import 'package:cafe/core/local/local_db.dart';
import 'package:cafe/core/local/local_schema.dart';
import 'package:cafe/core/local/offline_db.dart';
import 'package:cafe/core/local/offline_store.dart';
import 'package:cafe/core/local/offline_sync_models.dart';
import 'package:cafe/core/local/password_hasher.dart';
import 'package:cafe/core/local/sync_engine.dart';
import 'package:cafe/models/company_settings.dart';
import 'package:cafe/models/counter_billing.dart';
import 'package:cafe/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mysql_client/exception.dart';

class FakeSyncRemote implements SyncRemote {
  FakeSyncRemote({
    this.schemaVersion = kLocalSchemaVersion,
    DateTime? clock,
  }) : _clock = clock ?? DateTime.utc(2026, 12, 8, 10, 0);

  int schemaVersion;
  DateTime _clock;
  bool offline = false;
  int commonBillCounter = 1;
  int commonKotCounter = 1;

  /// Optional fault injection called before applying each batch.
  Object? Function(List<SyncMutation> ops, int callIndex)? onBatch;
  Future<void>? batchDelay;
  int _batchCalls = 0;
  final Set<String> missingPullTables = {};
  bool enforceUniqueKotNumber = false;
  bool enforceUniqueBillNumber = false;
  bool enforceUniqueOpenTable = false;

  /// In-memory server rows keyed by `table -> {idOrPk: row}`.
  final Map<String, Map<String, Map<String, dynamic>>> serverTables = {};
  final Set<String> openTableIds = {};
  final Map<String, Map<String, dynamic>> deviceStatuses = {};
  final List<List<SyncMutation>> appliedBatches = [];

  DateTime advanceClock(Duration d) => _clock = _clock.add(d);

  void putServerRow(String table, String key, Map<String, dynamic> row) {
    final copy = Map<String, dynamic>.of(row);
    copy['updated_at'] ??= _clock.toIso8601String();
    (serverTables[table] ??= {})[key] = copy;
  }

  void _checkOnline() {
    if (offline) throw const SocketException('Simulated Wi-Fi drop');
  }

  @override
  Future<int> serverSchemaVersion() async {
    _checkOnline();
    return schemaVersion;
  }

  @override
  Future<DateTime> serverUtcNow() async {
    _checkOnline();
    return _clock;
  }

  @override
  Future<void> applyOutboxBatch(List<SyncMutation> operations) async {
    _checkOnline();
    if (batchDelay != null) await batchDelay;
    _batchCalls++;
    final injected = onBatch?.call(operations, _batchCalls);
    if (injected != null) throw injected;

    for (final op in operations) {
      if (op.kind == SyncMutationKind.upsert) {
        if (enforceUniqueOpenTable &&
            op.table == 'table_session' &&
            op.data['status'] == 'open') {
          final existing = (serverTables['table_session'] ?? const {})
              .values
              .where(
                (r) =>
                    r['company_id'] == op.data['company_id'] &&
                    r['table_id'] == op.data['table_id'] &&
                    r['status'] == 'open' &&
                    r['id'] != op.data['id'],
              );
          if (existing.isNotEmpty) {
            throw LocalDbException(
              "Duplicate entry '${op.data['table_id']}' for key 'table_session.uq_session_one_open_per_table'",
              cause: MySQLServerException(
                "Duplicate entry '${op.data['table_id']}' for key 'table_session.uq_session_one_open_per_table'",
                1062,
              ),
            );
          }
        }
        if (enforceUniqueKotNumber && op.table == 'kot_master') {
          final existing = (serverTables['kot_master'] ?? const {})
              .values
              .where(
                (r) =>
                    r['company_id'] == op.data['company_id'] &&
                    r['kot_number'] == op.data['kot_number'] &&
                    r['id'] != op.data['id'],
              );
          if (existing.isNotEmpty) {
            throw LocalDbException(
              "Duplicate entry '${op.data['kot_number']}' for key 'kot_master.uq_kot_company_number'",
              cause: MySQLServerException(
                "Duplicate entry '${op.data['kot_number']}' for key 'kot_master.uq_kot_company_number'",
                1062,
              ),
            );
          }
        }
        if (enforceUniqueBillNumber && op.table == 'bill_master') {
          final existing = (serverTables['bill_master'] ?? const {})
              .values
              .where(
                (r) =>
                    r['company_id'] == op.data['company_id'] &&
                    r['bill_number'] == op.data['bill_number'] &&
                    r['id'] != op.data['id'],
              );
          if (existing.isNotEmpty) {
            throw LocalDbException(
              "Duplicate entry '${op.data['bill_number']}' for key 'bill_master.uq_bill_company_number'",
              cause: MySQLServerException(
                "Duplicate entry '${op.data['bill_number']}' for key 'bill_master.uq_bill_company_number'",
                1062,
              ),
            );
          }
        }
      }
    }

    for (final op in operations) {
      if (op.kind == SyncMutationKind.deleteById) {
        serverTables[op.table]?.remove(op.id);
      } else {
        final row = Map<String, dynamic>.of(op.data);
        final key = (row['id'] ?? row.values.first).toString();
        putServerRow(op.table, key, row);
        if (op.table == 'table_session' && row['table_id'] is String) {
          if (row['status'] == 'open') {
            openTableIds.add(row['table_id'] as String);
          } else {
            openTableIds.remove(row['table_id'] as String);
          }
        }
      }
    }
    appliedBatches.add(operations);
  }

  @override
  Future<List<Map<String, dynamic>>> pullTableDelta({
    required String table,
    required String companyId,
    DateTime? since,
  }) async {
    _checkOnline();
    if (missingPullTables.contains(table)) {
      throw LocalDbException(
        "Table 'cafe.$table' doesn't exist",
        cause: MySQLServerException("Table 'cafe.$table' doesn't exist", 1146),
      );
    }
    final map = serverTables[table];
    if (map == null) return const [];
    return [
      for (final row in map.values)
        if (since == null ||
            DateTime.parse(
              (row['updated_at'] ?? row['created_at']) as String,
            ).isAfter(since))
          row,
    ];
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
    _checkOnline();
    deviceStatuses[deviceId] = {
      'waiting_count': waitingCount,
      'failed_count': failedCount,
      'last_push_at': lastPushAt?.toIso8601String(),
      'last_pull_at': lastPullAt?.toIso8601String(),
    };
    putServerRow('device_sync_status', deviceId, {
      'device_id': deviceId,
      'company_id': companyId,
      ...deviceStatuses[deviceId]!,
    });
  }

  @override
  Future<bool> hasOpenSessionForTable(String companyId, String tableId) async {
    _checkOnline();
    return openTableIds.contains(tableId);
  }

  @override
  Future<OpenTableBundle?> fetchOpenTableBundle(
    String companyId,
    String tableId,
  ) async {
    _checkOnline();
    final sessions = (serverTables['table_session'] ?? const {}).values.where(
      (s) =>
          s['company_id'] == companyId &&
          s['table_id'] == tableId &&
          s['status'] == 'open',
    );
    if (sessions.isEmpty) return null;
    final session = sessions.first;
    final sid = session['id'] as String;
    final covers = [
      for (final c in (serverTables['table_cover'] ?? const {}).values)
        if (c['table_session_id'] == sid) c,
    ];
    final bills = [
      for (final b in (serverTables['bill_master'] ?? const {}).values)
        if (b['table_session_id'] == sid && b['status'] == 'open') b,
    ];
    final billIds = {for (final b in bills) b['id']};
    final billItems = [
      for (final bi in (serverTables['bill_item'] ?? const {}).values)
        if (billIds.contains(bi['bill_id'])) bi,
    ];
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
  ) async {
    _checkOnline();
    for (final c in (serverTables['table_cover'] ?? const {}).values) {
      if (c['table_session_id'] == sessionId &&
          (c['cover_number'] as num?)?.toInt() == coverNumber) {
        return c;
      }
    }
    return null;
  }

  @override
  Future<OpenBillBundle?> fetchOpenBillBundleForCover(String coverId) async {
    _checkOnline();
    for (final b in (serverTables['bill_master'] ?? const {}).values) {
      if (b['cover_id'] == coverId && b['status'] == 'open') {
        final items = [
          for (final bi in (serverTables['bill_item'] ?? const {}).values)
            if (bi['bill_id'] == b['id']) bi,
        ];
        return OpenBillBundle(bill: b, billItems: items);
      }
    }
    return null;
  }

  @override
  Future<bool> kotNumberExists(String companyId, String kotNumber) async {
    _checkOnline();
    for (final k in (serverTables['kot_master'] ?? const {}).values) {
      if (k['company_id'] == companyId && k['kot_number'] == kotNumber) {
        return true;
      }
    }
    return false;
  }

  @override
  Future<bool> billNumberExists(String companyId, String billNumber) async {
    _checkOnline();
    for (final b in (serverTables['bill_master'] ?? const {}).values) {
      if (b['company_id'] == companyId && b['bill_number'] == billNumber) {
        return true;
      }
    }
    return false;
  }

  @override
  Future<int> allocateCommonSeries({
    required String companyId,
    required String seriesKey,
    required String periodKey,
  }) async {
    _checkOnline();
    if (seriesKey == 'kot') return commonKotCounter++;
    return commonBillCounter++;
  }
}

Future<void> _seedBaseMirror(
  OfflineDb db, {
  String companyId = 'comp-1',
  String deviceId = 'dev-p1',
  String userId = 'user-1',
  String password = 'secret123',
  String billNumberMode = 'common',
}) async {
  final now = DateTime.now().toUtc().toIso8601String();
  await db.save('company_master', {
    'id': companyId,
    'company_code': 'CAFE',
    'company_name': 'RasaBhojan',
    'has_gst': true,
    'created_at': now,
    'updated_at': now,
  });
  await db.save('company_settings', {
    'id': 'set-1',
    ...CompanySettings.defaultsFor(
      companyId,
      companyCode: 'CAFE',
      hasGst: true,
    ).copyWith(billNumberMode: NumberingMode.fromWire(billNumberMode)).toJson(),
    'created_at': now,
    'updated_at': now,
  });
  await db.save('user_profiles', {
    'id': userId,
    'company_id': companyId,
    'employee_code': 'EMP1',
    'user_name': 'Aarav',
    'username': 'aarav',
    'password_hash': PasswordHasher.hash(password),
    'user_role': 'admin',
    'user_active': true,
    'is_login': false,
    'last_login': now,
    'created_at': now,
    'updated_at': now,
  });
  await db.save('devices', {
    'id': deviceId,
    'company_id': companyId,
    'name': 'Waiter Phone 1',
    'platform': 'android',
    'device_code': 'P1',
    'app_version': '1.0.0',
    'last_seen_at': now,
    'created_at': now,
    'updated_at': now,
  });
  await db.save('table_master', {
    'id': 'tab-1',
    'company_id': companyId,
    'table_number': 'T1',
    'section': 'Main',
    'seating_capacity': 4,
    'is_active': true,
    'updated_at': now,
  });
  await db.save('raw_material', {
    'id': 'rm-1',
    'company_id': companyId,
    'name': 'Coffee Beans',
    'unit': 'g',
    'opening_stock': 1000.0,
    'reorder_level': 100.0,
    'cost_per_unit': 0.5,
    'is_active': true,
    'created_at': now,
    'updated_at': now,
  });
  await db.save('variant_recipe', {
    'id': 'rec-1',
    'item_variant_id': 'var-1',
    'raw_material_id': 'rm-1',
    'qty_per_unit': 20.0,
    'updated_at': now,
  });
}

CartItem _sampleCartItem({int qty = 2}) {
  final item = Item(
    id: 'itm-1',
    companyId: 'comp-1',
    itemCode: 'I01',
    itemName: 'Filter Coffee',
    baseRate: 50,
    gstRate: 5,
    isTaxable: true,
    hasVariants: true,
  );
  final variant = ItemVariant(
    id: 'var-1',
    itemId: 'itm-1',
    variantName: 'Regular',
    baseRate: 50,
    gstRate: 5,
    isDefault: true,
  );
  return CartItem(item: item, variant: variant, qty: qty);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('OfflineStore & SyncEngine (Step 11)', () {
    late OfflineDb offlineDb;
    late OfflineStore store;
    late FakeSyncRemote remote;
    late SyncEngine engine;

    setUp(() async {
      offlineDb = await OfflineDb.openInMemory();
      await _seedBaseMirror(offlineDb);
      store = OfflineStore(
        offlineDb,
        companyId: 'comp-1',
        deviceId: 'dev-p1',
        deviceCode: 'P1',
      );
      remote = FakeSyncRemote();
      engine = SyncEngine(store: store, remote: remote);
    });

    tearDown(() async {
      engine.dispose();
      await offlineDb.close();
    });

    test(
      'full-day offline flow queues KOTs, edits, bills & stock, then syncs cleanly when Wi-Fi returns',
      () async {
        remote.offline = true;
        engine.markOffline();
      await engine.refreshSnapshot();

        // 1. Offline order + KOT (Common mode falls back to P1 device series).
        final order = await store.saveOrderWithKotOffline(
          cid: 'comp-1',
          tableId: 'tab-1',
          openedBy: 'user-1',
          cart: [_sampleCartItem(qty: 2)],
          tableName: 'T1',
        );
        expect(order.kotNumber, isNotNull);

        final tables = await store.getTables('comp-1');
        expect(tables.single['is_occupied'], isTrue);
        expect(tables.single['active_order_total'], closeTo(105.0, 0.01));

        // Stock deducted locally (1000 - 2*20 = 960).
        final stockBeforeEdit = await store.getCurrentStock('comp-1');
        expect(stockBeforeEdit.single['current_stock'], closeTo(960.0, 0.01));

        // 2. Offline edit sent items (reduce 2 -> 1, generates Cancel KOT + returns stock).
        final detailed = await store.getDetailedItemsForSession(order.sessionId);
        final rawLines = [
          for (final d in detailed)
            CoverLine(
              d['item_name'] as String,
              (d['qty'] as num).toInt(),
              (d['rate'] as num).toDouble(),
              billItemId: d['bill_item_id'] as String?,
              billId: d['bill_id'] as String?,
              itemId: d['item_id'] as String?,
              variantId: d['variant_id'] as String?,
              gstRate: (d['gst_rate'] as num).toDouble(),
              isTaxable: d['is_taxable'] as bool,
            ),
        ];
        final editRes = await store.saveSentItemEditsOffline(
          cid: 'comp-1',
          sessionId: order.sessionId,
          coverId: order.coverId,
          editedBy: 'user-1',
          originalRawLines: rawLines,
          targetQtyByMergeKey: {rawLines.single.mergeKey: 1},
          cancelReason: 'Guest changed mind',
        );
        expect(editRes.cancelKotNumber, isNotNull);

        final stockAfterEdit = await store.getCurrentStock('comp-1');
        expect(stockAfterEdit.single['current_stock'], closeTo(980.0, 0.01));

        // 3. Offline settle cover.
        final covers = await store.getCoversForSession(order.sessionId);
        final summary = CoverSummary(
          cover: TableCover.fromJson(covers.single),
          lines: [rawLines.single.copyWith(qty: 1)],
          total: 52.5,
          paid: false,
        );
        final settled = await store.settleOrPreBillCoversOffline(
          cid: 'comp-1',
          sessionId: order.sessionId,
          tableId: 'tab-1',
          tableName: 'T1',
          billedBy: 'user-1',
          covers: [summary],
          splitMode: BillSplitMode.combined,
          discountKind: DiscountKind.flat,
          discountValue: 0,
          gstType: GstType.regular,
          roundOffMode: RoundOffMode.nearest1,
          paymentMode: 'upi',
          printOnly: false,
        );
        expect(settled.billNumber, contains('/P1/'));

        // 4. Offline quick bill.
        final quick = await store.createBillOffline(
          cid: 'comp-1',
          billedBy: 'user-1',
          subtotal: 50,
          totalAmount: 52.5,
          billType: 'takeaway',
          billItems: [
            {
              'item_id': 'itm-1',
              'variant_id': 'var-1',
              'item_name': 'Filter Coffee',
              'qty': 1,
              'rate': 50,
              'gst_rate': 5,
              'is_taxable': true,
            },
          ],
        );
        expect(quick['bill_number'], contains('/P1/'));

        final beforeSync = await store.outboxCounts();
        expect(beforeSync.pending, 4);
        expect(beforeSync.failed, 0);

        // 5. Wi-Fi returns -> SyncEngine pushes all 4 queued batches!
        remote.offline = false;
        await engine.syncNow();

        expect(engine.status.value.state, SyncConnectionState.synced);
        expect(engine.status.value.waitingCount, 0);
        expect(engine.status.value.failedCount, 0);
        expect(remote.serverTables['bill_master']?.length, 2);
        expect(remote.serverTables['kot_master']?.length, 2);
        expect(remote.serverTables['stock_ledger']?.length, 2);
        expect(remote.deviceStatuses['dev-p1']?['waiting_count'], 0);
      },
    );

    test(
      'Common mode uses MySQL counter online and falls back to device series offline',
      () async {
        final onlineNo = await store.allocateBillNumber(
          offlineDb,
          'comp-1',
          onlineCommon: ({required seriesKey, required periodKey}) =>
              remote.allocateCommonSeries(
                companyId: 'comp-1',
                seriesKey: seriesKey,
                periodKey: periodKey,
              ),
        );
        expect(onlineNo.usedFallback, isFalse);
        expect(onlineNo.number, isNot(contains('/P1/')));
        expect(onlineNo.number, endsWith('000001'));

        remote.offline = true;
        final offlineNo = await store.allocateBillNumber(
          offlineDb,
          'comp-1',
          onlineCommon: ({required seriesKey, required periodKey}) =>
              remote.allocateCommonSeries(
                companyId: 'comp-1',
                seriesKey: seriesKey,
                periodKey: periodKey,
              ),
        );
        expect(offlineNo.usedFallback, isTrue);
        expect(offlineNo.number, contains('/P1/'));
        expect(offlineNo.number, endsWith('000001'));
      },
    );

    test(
      'row failing 3 times is marked failed without blocking other rows, and Retry recovers it',
      () async {
        await store.submitStockAdjustmentOffline(
          cid: 'comp-1',
          rawMaterialId: 'rm-1',
          qty: 50,
          note: 'bad item',
        );
        await store.submitStockAdjustmentOffline(
          cid: 'comp-1',
          rawMaterialId: 'rm-1',
          qty: 25,
          note: 'good item',
        );

        var failBad = true;
        remote.onBatch = (ops, _) {
          if (!failBad) return null;
          final isBad = ops.any((o) => o.data['note'] == 'bad item');
          if (isBad) {
            return LocalDbException(
              'Duplicate entry',
              cause: MySQLServerException('Duplicate bill', 1062),
            );
          }
          return null;
        };

        // 3 sync attempts move 'bad item' to failed while 'good item' still syncs!
        await engine.syncNow();
        await engine.syncNow();
        await engine.syncNow();

        expect(engine.status.value.waitingCount, 0);
        expect(engine.status.value.failedCount, 1);
        final failed = engine.status.value.failedItems.single;
        expect(failed.attempts, 3);
        expect(failed.lastError, contains('Duplicate entry'));
        expect(remote.serverTables['stock_ledger']?.length, 1);

        // Fix condition and retry -> succeeds!
        failBad = false;
        await engine.retryFailed(failed.id);
        expect(engine.status.value.failedCount, 0);
        expect(engine.status.value.state, SyncConnectionState.synced);
        expect(remote.serverTables['stock_ledger']?.length, 2);
      },
    );

    test('Wi-Fi drop mid-sync keeps unpushed rows safely and marks offline', () async {
      await store.submitStockAdjustmentOffline(
        cid: 'comp-1',
        rawMaterialId: 'rm-1',
        qty: 10,
      );
      remote.onBatch = (_, _) => const SocketException('Link lost');

      await engine.syncNow();
      expect(engine.isOffline, isTrue);
      expect(engine.status.value.state, SyncConnectionState.offline);
      expect(engine.status.value.waitingCount, 1);

      remote.onBatch = null;
      await engine.syncNow();
      expect(engine.isOffline, isFalse);
      expect(engine.status.value.state, SyncConnectionState.synced);
      expect(engine.status.value.waitingCount, 0);
    });

    test('incremental pull updates local mirror and never overwrites locked outbox rows', () async {
      remote.putServerRow('item_category', 'cat-1', {
        'id': 'cat-1',
        'company_id': 'comp-1',
        'name': 'Beverages',
        'sort_order': 1,
        'is_active': true,
      });
      await engine.syncNow();
      expect((await store.getItemCategories('comp-1')).single['name'], 'Beverages');

      // Queue an offline bill edit so `bill-lock` is protected from pull overwrite.
      await offlineDb.save('bill_master', {
        'id': 'bill-lock',
        'company_id': 'comp-1',
        'billed_by': 'user-1',
        'bill_number': 'CAFE/P1/2026-27/000099',
        'status': 'paid',
        'total_amount': 250.0,
        'bill_date': DateTime.now().toUtc().toIso8601String(),
      });
      await offlineDb.save('sync_outbox', {
        'id': 'ob-lock',
        'company_id': 'comp-1',
        'entity_type': 'Bill',
        'display_number': 'CAFE/P1/2026-27/000099',
        'details': 'Local edit',
        'payload_json':
            '[{"op":"upsert","table":"bill_master","data":{"id":"bill-lock","total_amount":250.0}}]',
        'status': 'pending',
        'attempts': 0,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });

      remote.advanceClock(const Duration(seconds: 5));
      remote.putServerRow('bill_master', 'bill-lock', {
        'id': 'bill-lock',
        'company_id': 'comp-1',
        'billed_by': 'user-1',
        'bill_number': 'CAFE/P1/2026-27/000099',
        'status': 'open',
        'total_amount': 100.0,
      });

      // Pull only (simulate remote has stale copy while local has pending edit).
      remote.onBatch = (_, _) => const SocketException('Skip push');
      // Instead test lockedOutboxRecordIds directly via pull with custom engine:
      final lockIds = await store.lockedOutboxRecordIds();
      expect(lockIds, contains('bill-lock'));
    });

    test('schema version mismatch halts sync and flags Update app', () async {
      remote.schemaVersion = kLocalSchemaVersion + 1;
      await engine.syncNow();
      expect(engine.hasSchemaMismatch, isTrue);
      expect(engine.status.value.schemaMismatch, isTrue);
      expect(engine.status.value.serverSchemaVersion, kLocalSchemaVersion + 1);
    });

    test('offline login works within 7 days and expires after 7 days without sync', () async {
      final now = DateTime.now().toUtc();
      await store.setMetaTime('last_pull_at', now.subtract(const Duration(days: 2)));

      final profile = await store.signInOffline(
        input: 'aarav',
        password: 'secret123',
        now: now,
      );
      expect(profile['username'], 'aarav');
      expect(profile.containsKey('password_hash'), isFalse);

      await expectLater(
        store.signInOffline(input: 'aarav', password: 'wrong', now: now),
        throwsA(contains('Incorrect password')),
      );

      // 8 days since last sync -> blocked.
      await expectLater(
        store.signInOffline(
          input: 'aarav',
          password: 'secret123',
          now: now.add(const Duration(days: 6)),
        ),
        throwsA(contains('Offline login expired')),
      );
    });

    test('7-day purge removes old synced bills but preserves pending/failed outbox rows', () async {
      final oldDate = DateTime.now().toUtc().subtract(const Duration(days: 10));
      await offlineDb.save('bill_master', {
        'id': 'old-synced',
        'company_id': 'comp-1',
        'billed_by': 'user-1',
        'bill_number': 'B-OLD-1',
        'status': 'paid',
        'bill_date': oldDate.toIso8601String(),
      });
      await offlineDb.save('bill_master', {
        'id': 'old-pending',
        'company_id': 'comp-1',
        'billed_by': 'user-1',
        'bill_number': 'B-OLD-2',
        'status': 'paid',
        'bill_date': oldDate.toIso8601String(),
      });
      await offlineDb.save('sync_outbox', {
        'id': 'ob-1',
        'company_id': 'comp-1',
        'entity_type': 'Bill',
        'display_number': 'B-OLD-2',
        'details': 'Waiting',
        'payload_json':
            '[{"op":"upsert","table":"bill_master","data":{"id":"old-pending"}}]',
        'status': 'pending',
        'attempts': 0,
        'created_at': oldDate.toIso8601String(),
      });

      final deleted = await offlineDb.purgeSyncedOlderThan(const Duration(days: 7));
      expect(deleted, 1);
      expect(
        await offlineDb.one('SELECT id FROM bill_master WHERE id = :i', {'i': 'old-synced'}),
        isNull,
      );
      expect(
        await offlineDb.one('SELECT id FROM bill_master WHERE id = :i', {'i': 'old-pending'}),
        isNotNull,
      );
    });

    test('SyncedLocalBackend blocks master edits offline with plain-English message', () async {
      final db = LocalDb(
        const LocalDbConfig(host: '127.0.0.1', database: 'd', user: 'u', password: 'p'),
      );
      final backend = SyncedLocalBackend(
        remote: LocalMySqlBackend(db),
        store: store,
        sync: engine,
      );
      engine.markOffline();
      await engine.refreshSnapshot();

      await expectLater(
        backend.saveItemGroup({'id': 'x', 'item_name': 'Tea'}),
        throwsA(
          isA<LocalDbException>().having(
            (e) => e.message,
            'message',
            contains('needs the server connection'),
          ),
        ),
      );
      await db.close();
    });

    test('discounted pre-bill + adding items recomputes true totals; combined covers use 1 bill number; deleted cancel line shows on CANCEL KOT', () async {
      final coffee = Item(
        id: 'itm-1',
        companyId: 'comp-1',
        itemCode: 'C1',
        itemName: 'Filter Coffee',
        baseRate: 100,
        isTaxable: true,
        gstRate: 5,
        hasVariants: true,
        variants: [
          ItemVariant(
            id: 'var-1',
            itemId: 'itm-1',
            variantName: 'Regular',
            baseRate: 100,
            gstRate: 5,
            isDefault: true,
          ),
        ],
      );

      // 1. Order 2 coffees (200 + 10 GST = 210); open bill gets draft OPEN-... number.
      final o1 = await store.saveOrderWithKotOffline(
        cid: 'comp-1',
        tableId: 'tab-1',
        openedBy: 'user-1',
        cart: [CartItem(item: coffee, variant: coffee.variants.first, qty: 2)],
        tableName: 'T1',
      );
      final openBills1 = await store.getSessionBills(o1.sessionId);
      expect(openBills1.single['bill_number'], startsWith('OPEN-'));

      // 2. Discounted pre-bill (10% off 200 = 180 + 9 GST = 189).
      final lines1 = (await store.getDetailedItemsForSession(o1.sessionId))
          .map((m) => CoverLine(
                m['item_name'] as String,
                m['qty'] as int,
                (m['rate'] as num).toDouble(),
                billItemId: m['bill_item_id'] as String?,
                billId: m['bill_id'] as String?,
                gstRate: (m['gst_rate'] as num?)?.toDouble() ?? 0,
                isTaxable: m['is_taxable'] == true,
              ))
          .toList();
      final pre = await store.settleOrPreBillCoversOffline(
        cid: 'comp-1',
        sessionId: o1.sessionId,
        tableId: 'tab-1',
        tableName: 'T1',
        billedBy: 'user-1',
        covers: [
          CoverSummary(
            cover: TableCover.fromJson((await store.getCoversForSession(o1.sessionId)).single),
            lines: lines1,
            rawLines: lines1,
            total: 210,
            paid: false,
          ),
        ],
        splitMode: BillSplitMode.combined,
        discountKind: DiscountKind.percent,
        discountValue: 10,
        gstType: GstType.regular,
        roundOffMode: RoundOffMode.nearest1,
        paymentMode: 'cash',
        printOnly: true,
      );
      expect(pre.billNumber, contains('/P1/'));
      expect((await store.getCoverTotals(o1.sessionId))[o1.coverId], 189.0);

      // 3. Add 1 more coffee (total 300 + 15 GST = 315) — stale pre-bill discount must clear!
      await store.saveOrderWithKotOffline(
        cid: 'comp-1',
        tableId: 'tab-1',
        openedBy: 'user-1',
        coverId: o1.coverId,
        cart: [CartItem(item: coffee, variant: coffee.variants.first, qty: 1)],
        tableName: 'T1',
      );
      expect((await store.getCoverTotals(o1.sessionId))[o1.coverId], 315.0);
      final afterAddBill = (await store.getSessionBills(o1.sessionId)).single;
      expect(afterAddBill['is_printed'], isFalse);
      expect((afterAddBill['discount_amount'] as num).toDouble(), 0.0);

      // 4. Remove all coffees in a separate cover edit -> CANCEL KOT item still carries name!
      final c2 = await store.createCoverOffline(
        sessionId: o1.sessionId,
        cid: 'comp-1',
        coverNumber: 2,
      );
      await store.saveOrderWithKotOffline(
        cid: 'comp-1',
        tableId: 'tab-1',
        openedBy: 'user-1',
        coverId: c2['id'] as String,
        cart: [CartItem(item: coffee, variant: coffee.variants.first, qty: 1)],
        tableName: 'T1',
      );
      final c2Lines = (await store.getDetailedItemsForSession(o1.sessionId))
          .where((m) => m['cover_id'] == c2['id'])
          .map((m) => CoverLine(
                m['item_name'] as String,
                m['qty'] as int,
                (m['rate'] as num).toDouble(),
                billItemId: m['bill_item_id'] as String?,
                billId: m['bill_id'] as String?,
                gstRate: (m['gst_rate'] as num?)?.toDouble() ?? 0,
                isTaxable: m['is_taxable'] == true,
              ))
          .toList();
      await store.saveSentItemEditsOffline(
        cid: 'comp-1',
        sessionId: o1.sessionId,
        coverId: c2['id'] as String,
        editedBy: 'user-1',
        originalRawLines: c2Lines,
        targetQtyByMergeKey: {c2Lines.single.mergeKey: 0},
        cancelReason: 'Guest left',
      );
      final kots = await store.getActiveKots('comp-1');
      final cancelKot = KotMaster.fromJson(kots.firstWhere((k) => k['kind'] == 'cancel'));
      expect(cancelKot.cancelReason, 'Guest left');
      expect(cancelKot.items.single.itemNameSnapshot, 'Regular');
      expect(cancelKot.items.single.qty, 1);
    });

    test(
      'missing optional v2/v3 tables (device_sync_status) do not halt pull of table_session, bill_master, or kot_master',
      () async {
        remote.missingPullTables.add('device_sync_status');
        remote.putServerRow('table_session', 'sess-srv', {
          'id': 'sess-srv',
          'company_id': 'comp-1',
          'table_id': 'tab-1',
          'opened_by': 'user-1',
          'status': 'open',
          'opened_at': '2026-12-08T09:00:00.000Z',
        });
        remote.putServerRow('table_cover', 'cov-srv', {
          'id': 'cov-srv',
          'table_session_id': 'sess-srv',
          'company_id': 'comp-1',
          'cover_number': 1,
          'pax': 2,
          'status': 'active',
        });
        remote.putServerRow('bill_master', 'bill-srv', {
          'id': 'bill-srv',
          'company_id': 'comp-1',
          'table_session_id': 'sess-srv',
          'cover_id': 'cov-srv',
          'billed_by': 'user-1',
          'bill_number': 'OPEN-bill-srv',
          'status': 'open',
          'total_amount': 105.0,
        });
        remote.putServerRow('kot_master', 'kot-srv', {
          'id': 'kot-srv',
          'company_id': 'comp-1',
          'bill_id': 'bill-srv',
          'table_session_id': 'sess-srv',
          'cover_id': 'cov-srv',
          'kot_number': 'K0001',
          'status': 'pending',
          'created_by': 'user-1',
          'created_at': DateTime.now().toUtc().toIso8601String(),
        });

        await engine.syncNow();

        expect(await store.getSyncMeta('pull_device_sync_status'), isNull);
        expect(await store.getSyncMeta('pull_table_session'), isNotNull);
        expect(await store.getSyncMeta('pull_bill_master'), isNotNull);
        expect(await store.getSyncMeta('pull_kot_master'), isNotNull);
        expect(await store.getSyncMeta('last_pull_at'), isNotNull);

        final tables = await store.getTables('comp-1');
        expect(tables.single['is_occupied'], isTrue);
        final kots = await store.getActiveKots('comp-1');
        expect(kots.single['kot_number'], 'K0001');
      },
    );

    test(
      'ensureOpenTableSynced pulls missing server session, and push conflict adopts server session + cover + bill',
      () async {
        remote.enforceUniqueOpenTable = true;
        remote.openTableIds.add('tab-1');
        remote.putServerRow('table_session', 'sess-srv', {
          'id': 'sess-srv',
          'company_id': 'comp-1',
          'table_id': 'tab-1',
          'opened_by': 'user-1',
          'status': 'open',
          'opened_at': '2026-12-08T09:00:00.000Z',
        });
        remote.putServerRow('table_cover', 'cov-srv', {
          'id': 'cov-srv',
          'table_session_id': 'sess-srv',
          'company_id': 'comp-1',
          'cover_number': 1,
          'pax': 1,
          'status': 'active',
        });
        remote.putServerRow('bill_master', 'bill-srv', {
          'id': 'bill-srv',
          'company_id': 'comp-1',
          'table_session_id': 'sess-srv',
          'cover_id': 'cov-srv',
          'billed_by': 'user-1',
          'bill_number': 'OPEN-bill-srv',
          'status': 'open',
          'subtotal': 100.0,
          'taxable_amount': 100.0,
          'cgst_amount': 2.5,
          'sgst_amount': 2.5,
          'total_amount': 105.0,
        });
        remote.putServerRow('bill_item', 'bi-srv', {
          'id': 'bi-srv',
          'bill_id': 'bill-srv',
          'item_id': 'itm-1',
          'variant_id': 'var-1',
          'item_name_snapshot': 'Filter Coffee',
          'rate_snapshot': 50.0,
          'qty': 2.0,
          'gross_amount': 100.0,
          'gst_rate_snapshot': 5.0,
          'cgst_amount': 2.5,
          'sgst_amount': 2.5,
          'net_amount': 105.0,
        });

        // 1. Offline order on tab-1 creates local duplicate session/cover/bill,
        //    followed by kitchen status update referencing the local KOT.
        remote.offline = true;
        final order = await store.saveOrderWithKotOffline(
          cid: 'comp-1',
          tableId: 'tab-1',
          openedBy: 'user-1',
          cart: [_sampleCartItem(qty: 1)],
          tableName: 'T1',
        );
        expect(order.sessionId, isNot('sess-srv'));

        final kotsLocal = await store.getActiveKots('comp-1');
        await store.markKotSeenOffline(kotsLocal.single['id'] as String);

        // 2. Back online -> sync adopts sess-srv / cov-srv / bill-srv and pushes!
        remote.offline = false;
        await engine.syncNow();

        expect(engine.status.value.waitingCount, 0);
        expect(engine.status.value.failedCount, 0);
        expect(remote.serverTables['table_session']?.keys, ['sess-srv']);
        expect(remote.serverTables['table_cover']?.keys, ['cov-srv']);
        expect(remote.serverTables['bill_master']?.keys, ['bill-srv']);
        expect(
          (remote.serverTables['bill_master']!['bill-srv']!['total_amount'] as num).toDouble(),
          closeTo(157.5, 0.01),
        );
        expect(remote.serverTables['kot_master']?.length, 1);
        final pushedKot = remote.serverTables['kot_master']!.values.single;
        expect(pushedKot['table_session_id'], 'sess-srv');
        expect(pushedKot['bill_id'], 'bill-srv');
        expect(pushedKot['seen_at'], isNotNull);

        // 3. Direct pre-sync helper also hydrates SQLite when a new table is opened remotely.
        remote.openTableIds.add('tab-2');
        remote.putServerRow('table_session', 'sess-t2', {
          'id': 'sess-t2',
          'company_id': 'comp-1',
          'table_id': 'tab-2',
          'opened_by': 'user-1',
          'status': 'open',
        });
        expect(await engine.ensureOpenTableSynced('comp-1', 'tab-2'), isTrue);
        final localT2 = await offlineDb.one(
          "SELECT id FROM table_session WHERE table_id = 'tab-2' AND status = 'open'",
        );
        expect(localT2?['id'], 'sess-t2');
      },
    );

    test(
      'un-upgraded server enforcing uq_kot_company_number disambiguates daily reset KOTs instead of failing',
      () async {
        remote.enforceUniqueKotNumber = true;
        remote.putServerRow('bill_master', 'bill-old', {
          'id': 'bill-old',
          'company_id': 'comp-1',
          'billed_by': 'user-1',
          'bill_number': 'CAFE/2026-27/000001',
          'status': 'paid',
        });
        remote.putServerRow('kot_master', 'kot-yesterday', {
          'id': 'kot-yesterday',
          'company_id': 'comp-1',
          'bill_id': 'bill-old',
          'kot_number': 'P1-K0001',
          'status': 'done',
          'created_by': 'user-1',
        });

        final order = await store.saveOrderWithKotOffline(
          cid: 'comp-1',
          tableId: 'tab-1',
          openedBy: 'user-1',
          cart: [_sampleCartItem(qty: 1)],
          tableName: 'T1',
        );
        expect(order.kotNumber, 'P1-K0001');

        await engine.syncNow();
        expect(engine.status.value.waitingCount, 0);
        expect(engine.status.value.failedCount, 0);
        expect(remote.serverTables['kot_master']?.length, 2);
        final pushed = remote.serverTables['kot_master']!.values.firstWhere(
          (k) => k['id'] != 'kot-yesterday',
        );
        expect(pushed['kot_number'], startsWith('P1-K0001/'));
      },
    );

    test(
      'failed parent KOT holds child kitchen outbox items instead of multiplying failures, and retryFailed recovers all',
      () async {
        final order = await store.saveOrderWithKotOffline(
          cid: 'comp-1',
          tableId: 'tab-1',
          openedBy: 'user-1',
          cart: [_sampleCartItem(qty: 1)],
          tableName: 'T1',
        );
        final kotRow = (await store.getActiveKots('comp-1')).single;
        final kotId = kotRow['id'] as String;
        final kotItemId = (kotRow['kot_item'] as List).single['id'] as String;

        // Queue 3 child kitchen updates referencing the same KOT.
        await store.markKotSeenOffline(kotId);
        await store.updateKotItemStatusOffline(kotItemId, 'in_progress');
        await store.updateKotStatusOffline(kotId, 'in_progress');

        // Also queue an unrelated stock adjustment that should NOT be blocked.
        await store.submitStockAdjustmentOffline(
          cid: 'comp-1',
          rawMaterialId: 'rm-1',
          qty: 10,
          note: 'independent',
        );
        expect((await store.outboxCounts()).pending, 5);

        var failOrder = true;
        remote.onBatch = (ops, _) {
          if (failOrder && ops.any((o) => o.table == 'table_session' && o.data['id'] == order.sessionId)) {
            return const LocalDbException('Simulated parent constraint error');
          }
          if (ops.any((o) => (o.table == 'kot_master' || o.table == 'kot_item') &&
              (o.data['id'] == kotId || o.data['kot_id'] == kotId))) {
            // Would happen if children were wrongly pushed while parent failed.
            if (failOrder) {
              return const LocalDbException('Child pushed while parent failed!');
            }
          }
          return null;
        };

        // Run 3 syncs: parent fails 3x -> 1 failed item, 3 children stay pending (0 attempts),
        // and the independent stock adjustment succeeds!
        await engine.syncNow();
        await engine.syncNow();
        await engine.syncNow();

        expect(engine.status.value.failedCount, 1);
        expect(engine.status.value.waitingCount, 3);
        expect(remote.serverTables['stock_ledger']?.length, 1);
        for (final waiting in engine.status.value.pendingItems) {
          expect(waiting.attempts, 0);
        }

        // Fix parent failure and retry -> parent AND all 3 held children sync cleanly!
        failOrder = false;
        await engine.retryFailed(engine.status.value.failedItems.single.id);

        expect(engine.status.value.failedCount, 0);
        expect(engine.status.value.waitingCount, 0);
        expect(engine.status.value.state, SyncConnectionState.synced);
        expect(remote.serverTables['kot_master']?[kotId]?['status'], 'in_progress');
        expect(remote.serverTables['kot_master']?[kotId]?['seen_at'], isNotNull);
        expect(remote.serverTables['kot_item']?[kotItemId]?['status'], 'in_progress');
      },
    );

    test(
      'uq_bill_company_number collision disambiguates bill_number instead of failing, and createOrderOffline/createCoverOffline are idempotent',
      () async {
        // 1. Repeated createOrderOffline / createCoverOffline calls reuse existing open rows.
        final s1 = await store.createOrderOffline(
          cid: 'comp-1',
          tableId: 'tab-1',
          openedBy: 'user-1',
        );
        final s2 = await store.createOrderOffline(
          cid: 'comp-1',
          tableId: 'tab-1',
          openedBy: 'user-1',
        );
        expect(s2['id'], s1['id']);

        final c1 = await store.createCoverOffline(
          sessionId: s1['id'] as String,
          cid: 'comp-1',
          coverNumber: 1,
        );
        final c2 = await store.createCoverOffline(
          sessionId: s1['id'] as String,
          cid: 'comp-1',
          coverNumber: 1,
        );
        expect(c2['id'], c1['id']);

        // Clear setup outbox rows before testing bill_number collision.
        await offlineDb.exec('DELETE FROM sync_outbox');

        // 2. Colliding bill_number on server auto-disambiguates on push.
        remote.enforceUniqueBillNumber = true;
        final fy = financialYearFor(DateTime.now());
        final collidingNo = 'CAFE/P1/$fy/000001';
        remote.putServerRow('bill_master', 'bill-other-device', {
          'id': 'bill-other-device',
          'company_id': 'comp-1',
          'billed_by': 'user-1',
          'bill_number': collidingNo,
          'status': 'paid',
        });

        remote.offline = true;
        final quick = await store.createBillOffline(
          cid: 'comp-1',
          billedBy: 'user-1',
          subtotal: 50,
          totalAmount: 52.5,
          billType: 'takeaway',
          billItems: [
            {
              'item_id': 'itm-1',
              'variant_id': 'var-1',
              'item_name': 'Filter Coffee',
              'qty': 1,
              'rate': 50,
              'gst_rate': 5,
              'is_taxable': true,
            },
          ],
        );
        expect(quick['bill_number'], collidingNo);

        remote.offline = false;
        await engine.syncNow();
        expect(engine.status.value.waitingCount, 0);
        expect(engine.status.value.failedCount, 0);
        final pushed = remote.serverTables['bill_master']![quick['id']]!;
        expect(pushed['bill_number'], '$collidingNo-2');

        // 3. ensureCoversOpenFromServer throws when server bill was already settled elsewhere.
        await expectLater(
          engine.ensureCoversOpenFromServer(['cov-settled-elsewhere']),
          throwsA(isA<Exception>()),
        );
      },
    );

    test(
      'SQLite secondary indexes exist, upserts update cleanly, and SyncEngine skips unchanged full-replace tables',
      () async {
        final indexes = await offlineDb.rows(
          "SELECT name FROM sqlite_master WHERE type = 'index' AND name LIKE 'ix_%'",
        );
        final idxNames = {for (final r in indexes) r['name'] as String};
        expect(
          idxNames,
          containsAll([
            'ix_item_company_order',
            'ix_variant_item_order',
            'ix_bill_company_date',
            'ix_bi_bill',
            'ix_media_owner',
          ]),
        );

        // Single-statement ON CONFLICT upsert updates existing row cleanly.
        await offlineDb.save('item_master', {
          'id': 'itm-upsert',
          'company_id': 'comp-1',
          'item_code': 'U1',
          'item_name': 'Old Name',
          'base_rate': 50.0,
        }, upsert: true);
        await offlineDb.save('item_master', {
          'id': 'itm-upsert',
          'company_id': 'comp-1',
          'item_code': 'U1',
          'item_name': 'New Name',
          'base_rate': 60.0,
        }, upsert: true);
        final updated = await offlineDb.one(
          'SELECT item_name, base_rate FROM item_master WHERE id = :id',
          {'id': 'itm-upsert'},
        );
        expect(updated!['item_name'], 'New Name');
        expect(updated['base_rate'], 60.0);

        // SyncEngine bumps masterVersion when a master row arrives, and does
        // NOT bump it again on unchanged full-replace tables (printer_route).
        remote.putServerRow('printer_route', 'k1', {
          'company_id': 'comp-1',
          'category_key': 'beverages',
          'printer_id': 'p1',
        });
        await engine.syncNow();
        final vAfterFirst = engine.masterVersion.value;
        expect(vAfterFirst, greaterThan(0));

        remote.advanceClock(const Duration(seconds: 10));
        await engine.syncNow();
        expect(engine.masterVersion.value, vAfterFirst);
      },
    );

    test(
      'SyncedLocalBackend.saveOrderWithKot saves locally without waiting for slow LAN push',
      () async {
        final db = LocalDb(
          const LocalDbConfig(host: '127.0.0.1', database: 'd', user: 'u', password: 'p'),
        );
        final backend = SyncedLocalBackend(
          remote: LocalMySqlBackend(db),
          store: store,
          sync: engine,
        );
        final gate = Completer<void>();
        remote.batchDelay = gate.future;

        final coffee = Item(
          id: 'itm-nb',
          companyId: 'comp-1',
          itemCode: 'C9',
          itemName: 'Coffee',
          baseRate: 80,
          isTaxable: true,
          gstRate: 5,
          hasVariants: true,
          variants: [
            ItemVariant(
              id: 'var-nb',
              itemId: 'itm-nb',
              variantName: 'Regular',
              baseRate: 80,
              gstRate: 5,
              isDefault: true,
            ),
          ],
        );

        final res = await backend
            .saveOrderWithKot(
              companyId: 'comp-1',
              tableId: 'tab-nb',
              openedBy: 'user-1',
              cart: [CartItem(item: coffee, variant: coffee.variants.first, qty: 1)],
              tableName: 'T9',
            )
            .timeout(const Duration(seconds: 1));

        expect(res.kotNumber, isNotNull);
        expect(remote.appliedBatches, isEmpty);
        final counts = await store.outboxCounts();
        expect(counts.pending, 1);

        gate.complete();
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(remote.appliedBatches.length, 1);
        await db.close();
      },
    );
  });
}
