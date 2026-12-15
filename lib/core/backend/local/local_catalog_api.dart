import '../../../models/models.dart';
import '../../local/app_bootstrap.dart';
import '../../local/local_media_store.dart';
import '../../local/offline_sync_models.dart';
import 'local_backend_base.dart';

/// Items, selling items (variants) and tables.
mixin LocalCatalogApi on LocalBackendBase {
  // ─── Items ─────────────────────────────────────────────────────────────────

  /// Item groups with their HSN and selling items, the way Cloud mode
  /// returns them (`company_hsn` object, `item_variant` list).
  Future<List<Map<String, dynamic>>> _itemsWithVariants(
    String companyId,
    String orderBy,
  ) async {
    final items = await db.rows(
      'SELECT * FROM item_master WHERE company_id = :c ORDER BY $orderBy',
      {'c': companyId},
    );
    if (items.isEmpty) return const [];
    final hsns = {
      for (final h in await getHsnRows(companyId)) h['id'] as String: h,
    };
    final variants = await db.rows(
      'SELECT v.* FROM item_variant v '
      'JOIN item_master i ON i.id = v.item_id '
      'WHERE i.company_id = :c '
      'ORDER BY v.display_order, v.variant_name',
      {'c': companyId},
    );
    final byItem = <String, List<Map<String, dynamic>>>{};
    for (final v in variants) {
      (byItem[v['item_id'] as String] ??= []).add({
        ...v,
        'company_hsn': hsns[v['hsn_id']],
      });
    }
    return [
      for (final i in items)
        {
          ...i,
          'company_hsn': hsns[i['hsn_id']],
          'item_variant': byItem[i['id']] ?? const <Map<String, dynamic>>[],
        },
    ];
  }

  Future<List<Map<String, dynamic>>> getHsnRows(String companyId) => db.rows(
    'SELECT * FROM company_hsn WHERE company_id = :c',
    {'c': companyId},
  );

  Future<List<Map<String, dynamic>>> getItemGroups(String companyId) =>
      _itemsWithVariants(companyId, 'display_order');

  Future<List<Map<String, dynamic>>> getAllItems(String companyId) =>
      _itemsWithVariants(companyId, 'item_name');

  Future<List<Map<String, dynamic>>> getVariantsByGroup(
    String itemId, {
    bool onlySellable = false,
  }) async {
    final rows = await db.rows(
      'SELECT * FROM item_variant WHERE item_id = :i '
      '${onlySellable ? 'AND is_active = 1 AND is_available = 1 ' : ''}'
      'ORDER BY display_order, variant_name',
      {'i': itemId},
    );
    final hsns = {
      for (final h in await rowsIn(
        'SELECT * FROM company_hsn WHERE id IN ({in})',
        [for (final v in rows) if (v['hsn_id'] != null) v['hsn_id'] as String],
      ))
        h['id'] as String: h,
    };
    return [for (final v in rows) {...v, 'company_hsn': hsns[v['hsn_id']]}];
  }

  Future<void> deleteItemMaster(String id) async {
    await db.exec('DELETE FROM item_master WHERE id = :id', {'id': id});
  }

  Future<void> upsertVariant(Map<String, dynamic> data) =>
      db.transaction((tx) async {
        final itemId = data['item_id'] as String?;
        final isDef = data['is_default'] == true || data['is_default'] == 1;
        if (isDef && itemId != null) {
          await tx.exec(
            'UPDATE item_variant SET is_default = 0 WHERE item_id = :i AND id <> :id',
            {'i': itemId, 'id': data['id'] ?? ''},
          );
        }
        await db.save('item_variant', data, via: tx, upsert: true);
      });

  Future<void> deleteVariant(String variantId) async {
    await db.exec('DELETE FROM item_variant WHERE id = :id', {'id': variantId});
  }

  /// Makes [variantId] the one default selling item of its group.
  Future<void> setDefaultVariant({
    required String itemId,
    required String variantId,
  }) => db.transaction((tx) async {
    await tx.exec('UPDATE item_variant SET is_default = 0 WHERE item_id = :i', {'i': itemId});
    await tx.exec('UPDATE item_variant SET is_default = 1 WHERE id = :v', {'v': variantId});
    await tx.exec(
      'UPDATE item_master SET default_variant_id = :v WHERE id = :i',
      {'v': variantId, 'i': itemId},
    );
  });

  Future<String> uploadItemImage(String id, List<int> bytes, String extension) async {
    final row = await db.one(
      'SELECT company_id FROM item_master WHERE id = :id LIMIT 1',
      {'id': id},
    ) ?? await db.one(
      'SELECT i.company_id FROM item_variant v '
      'JOIN item_master i ON i.id = v.item_id WHERE v.id = :id LIMIT 1',
      {'id': id},
    );
    return LocalMediaStore.saveToMysql(
      db: db,
      ownerType: 'item',
      ownerId: id,
      bytes: bytes,
      extension: extension,
      companyId: row?['company_id'] as String?,
      offlineDb: activeOfflineDb,
    );
  }

  Future<void> saveItemGroup(Map<String, dynamic> itemData) =>
      db.save('item_master', itemData, upsert: true);

  Future<void> setGroupDefaultVariantPointer({
    required String itemId,
    required String variantId,
  }) async {
    await db.exec(
      'UPDATE item_master SET default_variant_id = :v WHERE id = :i',
      {'v': variantId, 'i': itemId},
    );
  }

  // ─── Tables ────────────────────────────────────────────────────────────────

  /// The database's own clock, so "how long has this table been busy" is
  /// right even when a phone's clock is wrong.
  Future<DateTime> serverNow() async {
    final row = await db.one('SELECT UTC_TIMESTAMP(3) AS now');
    return DateTime.parse(row!['now'] as String).toUtc();
  }

  Future<List<Map<String, dynamic>>> getTables(String companyId) async {
    final tables = await db.rows(
      'SELECT * FROM table_master WHERE company_id = :c ORDER BY table_number',
      {'c': companyId},
    );
    List<Map<String, dynamic>> sessions;
    try {
      sessions = await db.rows(
        'SELECT id, table_id, opened_at, waiter_id, waiter_name, merged_table_ids FROM table_session '
        "WHERE company_id = :c AND status = 'open'",
        {'c': companyId},
      );
    } on Object catch (e) {
      if (!isUnknownMysqlColumnError(e)) rethrow;
      sessions = await db.rows(
        'SELECT id, table_id, opened_at, waiter_id, waiter_name FROM table_session '
        "WHERE company_id = :c AND status = 'open'",
        {'c': companyId},
      );
    }
    final bySession = {for (final s in sessions) s['id'] as String: s};
    final ids = bySession.keys;

    final totals = <String, double>{};
    final openBills = <String, int>{};
    final printed = <String, int>{};
    final covers = <String, int>{};
    final paxTotals = <String, int>{};
    final buffetSessions = <String>{};
    DateTime? now;
    if (ids.isNotEmpty) {
      now = await serverNow();
      for (final b in await rowsIn(
        'SELECT table_session_id AS sid, '
        'SUM(IF(total_amount > 0, total_amount, subtotal + cgst_amount + sgst_amount)) AS total, '
        'COUNT(*) AS n, SUM(is_printed) AS printed '
        "FROM bill_master WHERE status = 'open' AND table_session_id IN ({in}) "
        'GROUP BY table_session_id',
        ids,
      )) {
        final sid = b['sid'] as String;
        totals[sid] = (b['total'] as num?)?.toDouble() ?? 0;
        openBills[sid] = (b['n'] as num).toInt();
        printed[sid] = (b['printed'] as num?)?.toInt() ?? 0;
      }
      for (final b in await rowsIn(
        'SELECT DISTINCT bm.table_session_id AS sid FROM bill_master bm '
        'JOIN bill_item bi ON bi.bill_id = bm.id '
        "WHERE bm.status = 'open' AND bi.item_id IS NULL AND bi.qty > 0 "
        'AND bm.table_session_id IN ({in})',
        ids,
      )) {
        buffetSessions.add(b['sid'] as String);
      }
      for (final c in await rowsIn(
        'SELECT table_session_id AS sid, COUNT(*) AS n, '
        'COALESCE(SUM(CASE WHEN pax IS NULL OR pax < 1 THEN 1 ELSE pax END), 0) AS pax '
        'FROM table_cover '
        "WHERE status = 'active' AND table_session_id IN ({in}) GROUP BY table_session_id",
        ids,
      )) {
        final sid = c['sid'] as String;
        covers[sid] = (c['n'] as num).toInt();
        paxTotals[sid] = (c['pax'] as num?)?.toInt() ?? 0;
      }
    }

    return buildEnrichedTableRows(
      tables: tables,
      openSessions: sessions,
      totals: totals,
      openBills: openBills,
      printed: printed,
      covers: covers,
      paxTotals: paxTotals,
      buffetSessions: buffetSessions,
      resolveOpenedSince: (s) {
        final opened = s['opened_at'] as String?;
        if (opened != null && now != null) {
          final elapsed = now.difference(DateTime.parse(opened).toUtc());
          return DateTime.now()
              .toUtc()
              .subtract(elapsed.isNegative ? Duration.zero : elapsed)
              .toIso8601String();
        }
        return opened;
      },
    );
  }

  Future<void> createTable({
    required String companyId,
    required String tableNumber,
    String? section,
    String? sectionId,
    String? allocatedWaiterId,
    int sortOrder = 0,
    required int seatingCapacity,
    bool isActive = true,
  }) => db.save('table_master', {
    'id': newId(),
    'company_id': companyId,
    'table_number': tableNumber,
    'section': (section == null || section.trim().isEmpty) ? 'Main' : section.trim(),
    'section_id': sectionId,
    'allocated_waiter_id': allocatedWaiterId,
    'sort_order': sortOrder,
    'seating_capacity': seatingCapacity,
    'is_active': isActive,
  });

  Future<void> updateTable({
    required String id,
    required String tableNumber,
    String? section,
    String? sectionId,
    String? allocatedWaiterId,
    bool setAllocatedWaiter = false,
    int? sortOrder,
    required int seatingCapacity,
    required bool isActive,
  }) async {
    await db.updateWhere(
      'table_master',
      {
        'table_number': tableNumber,
        'section': (section == null || section.trim().isEmpty) ? 'Main' : section.trim(),
        'section_id': ?sectionId,
        if (setAllocatedWaiter) 'allocated_waiter_id': allocatedWaiterId,
        'sort_order': ?sortOrder,
        'seating_capacity': seatingCapacity,
        'is_active': isActive,
      },
      'id = :id',
      {'id': id},
    );
  }

  /// Gives a table to a waiter for good, and moves any running order on it
  /// (the sitting, its open bills and KOTs) to that waiter too.
  Future<void> assignTableWaiter({
    required String companyId,
    required String tableId,
    String? waiterId,
    String? waiterName,
    String? sessionId,
  }) => db.transaction((tx) async {
    await tx.exec(
      'UPDATE table_master SET allocated_waiter_id = :w WHERE id = :t AND company_id = :c',
      {'w': waiterId, 't': tableId, 'c': companyId},
    );
    var sid = sessionId;
    sid ??= (await tx.one(
      "SELECT id FROM table_session WHERE company_id = :c AND table_id = :t AND status = 'open' LIMIT 1",
      {'c': companyId, 't': tableId},
    ))?['id'] as String?;
    if (sid == null) return;
    await tx.exec(
      'UPDATE table_session SET waiter_id = :w, waiter_name = :n WHERE id = :s',
      {'w': waiterId, 'n': waiterName, 's': sid},
    );
    await tx.exec(
      "UPDATE bill_master SET waiter_id = :w, waiter_name = :n WHERE table_session_id = :s AND status = 'open'",
      {'w': waiterId, 'n': waiterName, 's': sid},
    );
    await tx.exec(
      "UPDATE kot_master SET waiter_id = :w WHERE table_session_id = :s AND status <> 'cancelled'",
      {'w': waiterId, 's': sid},
    );
  });

  Future<bool> isTableOccupied(String tableId) async {
    final row = await db.one(
      "SELECT 1 AS x FROM table_session WHERE table_id = :t AND status = 'open' LIMIT 1",
      {'t': tableId},
    );
    if (row != null) return true;
    try {
      for (final s in await db.rows(
        "SELECT merged_table_ids FROM table_session WHERE status = 'open' AND merged_table_ids IS NOT NULL",
      )) {
        if (parseMergedTableIds(s['merged_table_ids']).contains(tableId)) {
          return true;
        }
      }
    } on Object catch (e) {
      if (!isUnknownMysqlColumnError(e)) rethrow;
    }
    return false;
  }
}
