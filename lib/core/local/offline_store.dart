/// Core SQLite offline store: local numbering (with Common-mode fallback),
/// menu-timing stamping, stock-movement generation, and outbox queueing.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../backend/dashboard_queries.dart';
import '../../models/company_settings.dart';
import '../../models/counter_billing.dart';
import '../../models/gst_rule.dart';
import '../../models/menu_timing.dart';
import '../../models/models.dart';
import '../../models/split_payment.dart';
import '../services/device_settings_service.dart';
import 'offline_db.dart';
import 'offline_sync_models.dart';
import 'password_hasher.dart';

part 'offline_store_reads.dart';
part 'offline_store_writes.dart';

typedef OnlineSeriesAllocator = Future<int> Function({
  required String seriesKey,
  required String periodKey,
});

class OfflineStore extends OfflineStoreBase
    with OfflineStoreReads, OfflineStoreWrites {
  OfflineStore(
    super.db, {
    required super.companyId,
    required super.deviceId,
    required super.deviceCode,
  });
}

abstract class OfflineStoreBase {
  OfflineStoreBase(
    this.db, {
    required this.companyId,
    required this.deviceId,
    required this.deviceCode,
  });

  final OfflineDb db;
  final String companyId;
  final String deviceId;
  final String deviceCode;

  static const _uuid = Uuid();

  String newId() => _uuid.v4();

  String get effectiveDeviceCode => deviceCode.trim().isEmpty
      ? DeviceSettingsService.defaultDeviceCode()
      : deviceCode.trim();

  Future<List<Map<String, dynamic>>> rowsIn(
    String sql,
    Iterable<String> ids, {
    Map<String, dynamic> params = const {},
    OfflineSqlRunner? via,
  }) async {
    final list = ids.toSet().toList();
    if (list.isEmpty) return const [];
    const chunkSize = 400;
    final runner = via ?? db;
    if (list.length <= chunkSize) {
      final names = [for (var i = 0; i < list.length; i++) ':in$i'];
      return runner.rows(
        sql.replaceAll('{in}', names.join(', ')),
        {...params, for (var i = 0; i < list.length; i++) 'in$i': list[i]},
      );
    }
    final out = <Map<String, dynamic>>[];
    for (var start = 0; start < list.length; start += chunkSize) {
      final end = (start + chunkSize < list.length) ? start + chunkSize : list.length;
      final chunk = list.sublist(start, end);
      final names = [for (var i = 0; i < chunk.length; i++) ':in$i'];
      out.addAll(
        await runner.rows(
          sql.replaceAll('{in}', names.join(', ')),
          {...params, for (var i = 0; i < chunk.length; i++) 'in$i': chunk[i]},
        ),
      );
    }
    return out;
  }

  Future<CompanySettings> loadSettings(
    OfflineSqlRunner runner,
    String cid,
  ) async {
    final settings = await runner.one(
      'SELECT * FROM company_settings WHERE company_id = :c',
      {'c': cid},
    );
    final company = await runner.one(
      'SELECT company_code, has_gst FROM company_master WHERE id = :c',
      {'c': cid},
    );
    final code = company?['company_code'] as String?;
    final hasGst = company?['has_gst'] as bool? ?? true;
    return settings == null
        ? CompanySettings.defaultsFor(cid, companyCode: code, hasGst: hasGst)
        : CompanySettings.fromJson(
            settings,
            fallbackCompanyCode: code,
            fallbackHasGst: hasGst,
          );
  }

  /// Atomically allocates the next number in SQLite `number_series`.
  Future<int> nextLocalSeriesNumber(
    OfflineSqlRunner tx, {
    required String cid,
    required String seriesKey,
    required String devCode,
    required String periodKey,
  }) async {
    final p = {'c': cid, 'k': seriesKey, 'd': devCode, 'p': periodKey};
    final existing = await tx.one(
      'SELECT next_value FROM number_series '
      'WHERE company_id = :c AND series_key = :k AND device_code = :d AND period_key = :p',
      p,
    );
    if (existing == null) {
      await tx.exec(
        'INSERT INTO number_series (company_id, series_key, device_code, period_key, next_value, created_at, updated_at) '
        'VALUES (:c, :k, :d, :p, 2, :t, :t)',
        {...p, 't': DateTime.now().toUtc()},
      );
      return 1;
    }
    final value = (existing['next_value'] as num).toInt();
    await tx.exec(
      'UPDATE number_series SET next_value = :n, updated_at = :t '
      'WHERE company_id = :c AND series_key = :k AND device_code = :d AND period_key = :p',
      {...p, 'n': value + 1, 't': DateTime.now().toUtc()},
    );
    return value;
  }

  /// Allocates a bill number. When [settings.billNumberMode] is `common` and
  /// [onlineCommon] is provided + reachable, takes the shared MySQL counter;
  /// otherwise falls back to this device's own series so offline bills never
  /// collide.
  Future<({String number, String fy, String businessDate, bool usedFallback})>
  allocateBillNumber(
    OfflineSqlRunner tx,
    String cid, {
    String billType = 'dine_in',
    OnlineSeriesAllocator? onlineCommon,
  }) async {
    final settings = await loadSettings(tx, cid);
    final bizDate = businessDateFor(
      DateTime.now(),
      cutoffTime: settings.businessDayCutoff,
    );
    final sKey = billSeriesKey(settings, billType: billType);
    final pKey = billPeriodKey(settings, bizDate);

    if (settings.billNumberMode == NumberingMode.common &&
        onlineCommon != null) {
      try {
        final seq = await onlineCommon(seriesKey: sKey, periodKey: pKey);
        return (
          number: formatBillNumber(
            settings,
            sequence: seq,
            businessDate: bizDate,
            deviceCode: '',
            billType: billType,
          ),
          fy: financialYearFor(bizDate),
          businessDate: formatBusinessDate(bizDate),
          usedFallback: false,
        );
      } on Object catch (e) {
        if (!isOfflineError(e)) rethrow;
      }
    }

    // Device-wise mode, OR offline fallback from Common mode.
    final dev = effectiveDeviceCode;
    final seq = await nextLocalSeriesNumber(
      tx,
      cid: cid,
      seriesKey: sKey,
      devCode: dev,
      periodKey: pKey,
    );
    return (
      number: formatBillNumber(
        settings,
        sequence: seq,
        businessDate: bizDate,
        deviceCode: dev,
        billType: billType,
        forceDeviceCode: true,
      ),
      fy: financialYearFor(bizDate),
      businessDate: formatBusinessDate(bizDate),
      usedFallback: settings.billNumberMode == NumberingMode.common,
    );
  }

  Future<String> allocateKotNumber(
    OfflineSqlRunner tx,
    String cid, {
    OnlineSeriesAllocator? onlineCommon,
  }) async {
    final settings = await loadSettings(tx, cid);
    final bizDate = businessDateFor(
      DateTime.now(),
      cutoffTime: settings.businessDayCutoff,
    );
    final pKey = kotPeriodKey(settings, bizDate);

    if (settings.kotNumberMode == NumberingMode.common &&
        onlineCommon != null) {
      try {
        final seq = await onlineCommon(seriesKey: 'kot', periodKey: pKey);
        return formatKotNumber(settings, sequence: seq, deviceCode: '');
      } on Object catch (e) {
        if (!isOfflineError(e)) rethrow;
      }
    }

    final dev = effectiveDeviceCode;
    final seq = await nextLocalSeriesNumber(
      tx,
      cid: cid,
      seriesKey: 'kot',
      devCode: dev,
      periodKey: pKey,
    );
    return formatKotNumber(
      settings,
      sequence: seq,
      deviceCode: dev,
      forceDeviceCode: true,
    );
  }

  Future<void> stampMenuTimings(
    OfflineSqlRunner tx,
    String cid,
    List<Map<String, dynamic>> rows,
  ) async {
    final sessions = await tx.rows(
      'SELECT * FROM menu_session WHERE company_id = :c',
      {'c': cid},
    );
    if (sessions.isEmpty) return;
    final links = <String, Set<String>>{};
    for (final r in await tx.rows(
      'SELECT item_id, menu_session_id FROM item_menu_session WHERE company_id = :c',
      {'c': cid},
    )) {
      (links[r['item_id'] as String] ??= {}).add(r['menu_session_id'] as String);
    }
    final data = MenuTimingData(
      sessions: sessions.map(MenuSession.fromJson),
      itemSessions: links,
    );
    if (!data.isConfigured) return;
    final now = DateTime.now();
    for (final row in rows) {
      final itemId = row['item_id'] as String?;
      if (itemId == null) continue;
      final stamp = data.stampFor(itemId, now);
      if (stamp.sessionId != null) row['menu_session_id'] = stamp.sessionId;
      row['out_of_time'] = stamp.outOfTime;
    }
  }

  Future<void> recordStockMovements(
    OfflineSqlRunner tx,
    List<SyncMutation> mutations, {
    required String cid,
    required String? variantId,
    required double qty,
    required String movementType,
    required String note,
    String? kotItemId,
    String? staffId,
  }) async {
    if (variantId == null || qty <= 0) return;
    final recipe = await tx.rows(
      'SELECT vr.raw_material_id, vr.qty_per_unit, rm.cost_per_unit '
      'FROM variant_recipe vr JOIN raw_material rm ON rm.id = vr.raw_material_id '
      'WHERE vr.item_variant_id = :v',
      {'v': variantId},
    );
    final sign = movementType == 'consumed' ? -1.0 : 1.0;
    final now = DateTime.now().toUtc().toIso8601String();
    for (final r in recipe) {
      final perUnit = (r['qty_per_unit'] as num).toDouble();
      final row = {
        'id': newId(),
        'company_id': cid,
        'raw_material_id': r['raw_material_id'],
        'movement_type': movementType,
        'qty': sign * perUnit * qty,
        'unit_cost': r['cost_per_unit'],
        'kot_item_id': kotItemId,
        'staff_id': staffId,
        'note': note,
        'created_at': now,
      };
      await db.save('stock_ledger', row, via: tx);
      mutations.add(SyncMutation.upsert(table: 'stock_ledger', data: row));
    }
  }

  Future<void> enqueue(
    OfflineSqlRunner tx, {
    required String cid,
    required String entityType,
    required String displayNumber,
    required String details,
    required List<SyncMutation> operations,
  }) async {
    await db.save('sync_outbox', {
      'id': newId(),
      'company_id': cid,
      'entity_type': entityType,
      'display_number': displayNumber,
      'details': details,
      'payload_json': jsonEncode([for (final op in operations) op.toJson()]),
      'status': 'pending',
      'attempts': 0,
      'last_error': null,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    }, via: tx);
  }

  // ─── Outbox & meta accessors ───────────────────────────────────────────────

  Future<List<SyncOutboxItem>> pendingOutbox({int limit = 200}) async {
    final rows = await db.rows(
      "SELECT * FROM sync_outbox WHERE status = 'pending' "
      'ORDER BY created_at ASC, id ASC LIMIT ${limit.clamp(1, 1000)}',
    );
    return rows.map(SyncOutboxItem.fromRow).toList();
  }

  Future<List<SyncOutboxItem>> failedOutbox({int? limit}) async {
    final limitClause = limit == null ? '' : ' LIMIT ${limit.clamp(1, 1000)}';
    final rows = await db.rows(
      "SELECT * FROM sync_outbox WHERE status = 'failed' "
      'ORDER BY created_at DESC, id DESC$limitClause',
    );
    return rows.map(SyncOutboxItem.fromRow).toList();
  }

  Future<List<SyncOutboxItem>> recentSyncedOutbox({
    Duration window = const Duration(minutes: 10),
    DateTime? now,
    int limit = 200,
  }) async {
    final cutoff = (now ?? DateTime.now().toUtc())
        .subtract(window)
        .toUtc()
        .toIso8601String();
    final rows = await db.rows(
      "SELECT * FROM sync_outbox WHERE status = 'synced' AND synced_at >= :cutoff "
      'ORDER BY synced_at DESC, id DESC LIMIT ${limit.clamp(1, 1000)}',
      {'cutoff': cutoff},
    );
    return rows.map(SyncOutboxItem.fromRow).toList();
  }

  Future<void> markOutboxSynced(String id, {DateTime? now}) async {
    final ts = (now ?? DateTime.now().toUtc()).toUtc().toIso8601String();
    await db.exec(
      "UPDATE sync_outbox SET status = 'synced', synced_at = :ts, last_error = NULL WHERE id = :id",
      {'ts': ts, 'id': id},
    );
  }

  Future<void> purgeOldSyncedOutbox({
    Duration window = const Duration(minutes: 10),
    DateTime? now,
  }) async {
    final cutoff = (now ?? DateTime.now().toUtc())
        .subtract(window)
        .toUtc()
        .toIso8601String();
    await db.exec(
      "DELETE FROM sync_outbox WHERE status = 'synced' AND (synced_at IS NULL OR synced_at < :cutoff)",
      {'cutoff': cutoff},
    );
  }

  Future<({int pending, int failed})> outboxCounts() async {
    final row = await db.one(
      "SELECT "
      "SUM(CASE WHEN status = 'pending' THEN 1 ELSE 0 END) AS p, "
      "SUM(CASE WHEN status = 'failed' THEN 1 ELSE 0 END) AS f "
      'FROM sync_outbox',
    );
    return (
      pending: (row?['p'] as num?)?.toInt() ?? 0,
      failed: (row?['f'] as num?)?.toInt() ?? 0,
    );
  }

  /// IDs of rows currently referenced by pending/failed outbox entries so a
  /// pull never overwrites local un-pushed changes.
  Future<Set<String>> lockedOutboxRecordIds() async {
    final rows = await db.rows(
      "SELECT payload_json FROM sync_outbox WHERE status IN ('pending', 'failed')",
    );
    final ids = <String>{};
    for (final r in rows) {
      final raw = r['payload_json'] as String?;
      if (raw == null || raw.isEmpty) continue;
      final ops = jsonDecode(raw) as List<dynamic>;
      for (final op in ops) {
        if (op is Map<String, dynamic>) {
          final data = op['data'];
          if (data is Map<String, dynamic> && data['id'] is String) {
            ids.add(data['id'] as String);
          }
          if (op['id'] is String) ids.add(op['id'] as String);
        }
      }
    }
    return ids;
  }

  Future<String?> getSyncMeta(String key) async {
    final row = await db.one(
      'SELECT value FROM sync_meta WHERE key = :k',
      {'k': key},
    );
    return row?['value'] as String?;
  }

  Future<void> setSyncMeta(String key, String? value) async {
    if (value == null) {
      await db.exec('DELETE FROM sync_meta WHERE key = :k', {'k': key});
    } else {
      await db.save('sync_meta', {'key': key, 'value': value}, upsert: true);
    }
  }

  Future<DateTime?> getMetaTime(String key) async {
    final raw = await getSyncMeta(key);
    return raw == null ? null : DateTime.tryParse(raw)?.toUtc();
  }

  Future<void> setMetaTime(String key, DateTime value) =>
      setSyncMeta(key, value.toUtc().toIso8601String());

  Future<DateTime?> lastSuccessfulSyncAt() async {
    final push = await getMetaTime('last_push_at');
    final pull = await getMetaTime('last_pull_at');
    if (push == null) return pull;
    if (pull == null) return push;
    return push.isAfter(pull) ? push : pull;
  }
}
