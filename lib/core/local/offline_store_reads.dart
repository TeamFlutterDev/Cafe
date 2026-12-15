part of 'offline_store.dart';

bool _verifyPasswordIsolate(List<String> args) =>
    PasswordHasher.verify(args[0], args[1]);

mixin OfflineStoreReads on OfflineStoreBase {
  Map<String, dynamic> withoutSecrets(Map<String, dynamic> row) {
    final copy = Map<String, dynamic>.of(row);
    copy.remove('password_hash');
    return copy;
  }

  // ─── Offline Auth & Users ──────────────────────────────────────────────────

  Future<Map<String, dynamic>> signInOffline({
    required String input,
    required String password,
    DateTime? now,
  }) async {
    final trimmed = input.trim();
    final row = await db.one(
      'SELECT * FROM user_profiles WHERE username = :i OR user_email = :i LIMIT 1',
      {'i': trimmed},
    );
    if (row == null) {
      throw 'No cached account found for "$trimmed". Connect to the restaurant server for your first sign-in.';
    }
    if (!(row['user_active'] as bool? ?? true)) {
      throw 'This account is deactivated. Contact your administrator.';
    }
    final hash = row['password_hash'] as String? ?? '';
    final ok = await compute(_verifyPasswordIsolate, [password, hash]);
    if (!ok) throw 'Incorrect password. Please try again.';

    final cid = (row['company_id'] as String?) ?? companyId;
    final settings = await loadSettings(db, cid);
    final lastSync = await lastSuccessfulSyncAt();
    final lastLoginRaw = row['last_login'] as String?;
    final anchor = lastSync ?? (lastLoginRaw == null ? null : DateTime.tryParse(lastLoginRaw)?.toUtc());
    final current = (now ?? DateTime.now()).toUtc();
    if (anchor == null ||
        current.difference(anchor) > Duration(days: settings.offlineLoginDays)) {
      throw 'Offline login expired (limit ${settings.offlineLoginDays} days without sync). Connect to the server to sign in.';
    }

    final stamp = DateTime.fromMillisecondsSinceEpoch(
      current.millisecondsSinceEpoch,
      isUtc: true,
    );
    await db.exec(
      'UPDATE user_profiles SET is_login = 1, last_login = :t WHERE id = :id',
      {'t': stamp.toIso8601String(), 'id': row['id']},
    );
    return {
      ...withoutSecrets(row),
      'is_login': true,
      'last_login': stamp.toIso8601String(),
    };
  }

  Future<Map<String, dynamic>> getDashboardSummary(
    String cid, {
    required DateTime since,
  }) => dashboardSummaryFromSql(db.rows, cid, since: since);

  Future<List<Map<String, dynamic>>> getUsersForCompany(String cid) async {
    final rows = await db.rows(
      'SELECT * FROM user_profiles WHERE company_id = :c ORDER BY user_name',
      {'c': cid},
    );
    return [for (final r in rows) withoutSecrets(r)];
  }

  Future<Map<String, dynamic>?> getUserPermissions(String userId) =>
      db.one('SELECT * FROM user_permission WHERE user_id = :u', {'u': userId});

  Future<List<Map<String, dynamic>>> getAccessRoles(String cid) => db.rows(
    'SELECT * FROM access_role WHERE company_id = :c ORDER BY role_name',
    {'c': cid},
  );

  Future<Map<String, dynamic>?> getUserAccess(String userId) =>
      db.one('SELECT * FROM user_access WHERE user_id = :u', {'u': userId});

  Future<List<Map<String, dynamic>>> getUserAccessRows(
    List<String> userIds,
  ) async {
    if (userIds.isEmpty) return const [];
    final names = [for (var i = 0; i < userIds.length; i++) ':u$i'];
    return db.rows(
      'SELECT * FROM user_access WHERE user_id IN (${names.join(', ')})',
      {for (var i = 0; i < userIds.length; i++) 'u$i': userIds[i]},
    );
  }

  Future<Map<String, dynamic>?> verifyPassword({
    required String cid,
    required String username,
    required String password,
  }) async {
    final row = await db.one(
      'SELECT * FROM user_profiles WHERE company_id = :c AND username = :u AND user_active = 1',
      {'c': cid, 'u': username.trim()},
    );
    if (row == null) return null;
    final ok = await compute(_verifyPasswordIsolate, [
      password,
      row['password_hash'] as String? ?? '',
    ]);
    return ok ? withoutSecrets(row) : null;
  }

  // ─── Company, Settings & Masters ───────────────────────────────────────────

  Future<Map<String, dynamic>?> getCompany(String cid) =>
      db.one('SELECT * FROM company_master WHERE id = :id', {'id': cid});

  Future<List<Map<String, dynamic>>> getCompanyHsns(String cid) => db.rows(
    'SELECT * FROM company_hsn WHERE company_id = :c ORDER BY hsn_code',
    {'c': cid},
  );

  Future<Map<String, dynamic>?> getCompanySettings(String cid) => db.one(
    'SELECT * FROM company_settings WHERE company_id = :c',
    {'c': cid},
  );

  Future<List<Map<String, dynamic>>> getNumberSeries(String cid) => db.rows(
    'SELECT * FROM number_series WHERE company_id = :c ORDER BY series_key, device_code',
    {'c': cid},
  );

  Future<List<Map<String, dynamic>>> getItemCategories(String cid) => db.rows(
    'SELECT * FROM item_category WHERE company_id = :c ORDER BY sort_order, name',
    {'c': cid},
  );

  Future<List<Map<String, dynamic>>> getTableSections(String cid) => db.rows(
    'SELECT * FROM table_section WHERE company_id = :c ORDER BY sort_order, name',
    {'c': cid},
  );

  Future<List<Map<String, dynamic>>> getMenuSessions(String cid) => db.rows(
    'SELECT * FROM menu_session WHERE company_id = :c ORDER BY sort_order, name',
    {'c': cid},
  );

  Future<List<Map<String, dynamic>>> getBuffetSessions(String cid) => db.rows(
    'SELECT * FROM buffet_session WHERE company_id = :c ORDER BY sort_order, name',
    {'c': cid},
  );

  Future<List<Map<String, dynamic>>> getItemMenuSessions(String cid) => db.rows(
    'SELECT item_id, menu_session_id FROM item_menu_session WHERE company_id = :c',
    {'c': cid},
  );

  Future<List<Map<String, dynamic>>> getSessionItemClosures(
    String cid, {
    String? businessDate,
  }) => db.rows(
    businessDate == null
        ? 'SELECT * FROM item_session_closure WHERE company_id = :c ORDER BY updated_at DESC'
        : 'SELECT * FROM item_session_closure WHERE company_id = :c AND business_date = :d ORDER BY updated_at DESC',
    {'c': cid, if (businessDate != null) 'd': businessDate},
  );

  Future<List<Map<String, dynamic>>> getPrinters(String cid) => db.rows(
    'SELECT * FROM printer WHERE company_id = :c ORDER BY sort_order, name',
    {'c': cid},
  );

  Future<List<Map<String, dynamic>>> getPrinterRoutes(String cid) => db.rows(
    'SELECT category_key, printer_id FROM printer_route WHERE company_id = :c',
    {'c': cid},
  );

  Future<Map<String, dynamic>?> getPrintConfig(String cid) => db.one(
    'SELECT * FROM company_print_config WHERE company_id = :c',
    {'c': cid},
  );

  // ─── Items & Variants ──────────────────────────────────────────────────────

  Future<List<Map<String, dynamic>>> _itemsWithVariants(
    String cid,
    String orderBy,
  ) async {
    final items = await db.rows(
      'SELECT * FROM item_master WHERE company_id = :c ORDER BY $orderBy',
      {'c': cid},
    );
    if (items.isEmpty) return const [];
    final hsns = {
      for (final h in await getCompanyHsns(cid)) h['id'] as String: h,
    };
    final variants = await db.rows(
      'SELECT v.* FROM item_variant v '
      'JOIN item_master i ON i.id = v.item_id '
      'WHERE i.company_id = :c '
      'ORDER BY v.display_order, v.variant_name',
      {'c': cid},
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

  Future<List<Map<String, dynamic>>> getItemGroups(String cid) =>
      _itemsWithVariants(cid, 'display_order');

  Future<List<Map<String, dynamic>>> getAllItems(String cid) =>
      _itemsWithVariants(cid, 'item_name');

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

  // ─── Tables & Covers ───────────────────────────────────────────────────────

  Future<List<Map<String, dynamic>>> getTables(String cid) async {
    final tables = await db.rows(
      'SELECT * FROM table_master WHERE company_id = :c ORDER BY table_number',
      {'c': cid},
    );
    final sessions = await db.rows(
      'SELECT id, table_id, opened_at, waiter_id, waiter_name, merged_table_ids '
      "FROM table_session WHERE company_id = :c AND status = 'open'",
      {'c': cid},
    );
    final bySession = {for (final s in sessions) s['id'] as String: s};
    final ids = bySession.keys;

    final totals = <String, double>{};
    final openBills = <String, int>{};
    final printed = <String, int>{};
    final covers = <String, int>{};
    final paxTotals = <String, int>{};
    final buffetSessions = <String>{};
    if (ids.isNotEmpty) {
      for (final b in await rowsIn(
        'SELECT table_session_id AS sid, '
        'SUM(CASE WHEN total_amount > 0 THEN total_amount ELSE subtotal + cgst_amount + sgst_amount END) AS total, '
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
    );
  }

  Future<Map<String, String>> _sessionTableLabels(
    String cid,
    Iterable<String> sessionIds,
  ) async {
    final ids = sessionIds.toSet().toList();
    if (ids.isEmpty) return const {};
    final sessionRows = await rowsIn(
      'SELECT s.id, s.table_id, s.merged_table_ids, t.table_number '
      'FROM table_session s JOIN table_master t ON t.id = s.table_id '
      'WHERE s.id IN ({in})',
      ids,
    );
    final neededIds = <String>{
      for (final r in sessionRows) ...parseMergedTableIds(r['merged_table_ids']),
    };
    final tableNumberById = <String, String>{};
    if (neededIds.isNotEmpty) {
      for (final t in await rowsIn(
        'SELECT id, table_number FROM table_master WHERE id IN ({in})',
        neededIds,
      )) {
        tableNumberById[t['id'] as String] = t['table_number'] as String;
      }
    }
    return resolveSessionTableLabels(
      sessionRows: sessionRows,
      tableNumberById: tableNumberById,
    );
  }

  Future<List<Map<String, dynamic>>> getCoversForSession(String sessionId) =>
      db.rows(
        'SELECT * FROM table_cover WHERE table_session_id = :s ORDER BY cover_number',
        {'s': sessionId},
      );

  Future<Map<String, double>> getCoverTotals(String sessionId) async {
    final rows = await db.rows(
      'SELECT cover_id, SUM(CASE WHEN total_amount > 0 THEN total_amount ELSE subtotal + cgst_amount + sgst_amount END) AS total '
      "FROM bill_master WHERE table_session_id = :s AND status = 'open' AND cover_id IS NOT NULL "
      'GROUP BY cover_id',
      {'s': sessionId},
    );
    return {
      for (final r in rows)
        r['cover_id'] as String: (r['total'] as num?)?.toDouble() ?? 0.0,
    };
  }

  Future<List<Map<String, dynamic>>> getDetailedItemsForSession(
    String sessionId,
  ) async {
    final bills = await db.rows(
      'SELECT id, cover_id FROM bill_master WHERE table_session_id = :s',
      {'s': sessionId},
    );
    if (bills.isEmpty) return const [];
    final coverOfBill = {
      for (final b in bills) b['id'] as String: b['cover_id'] as String?,
    };
    final items = await rowsIn(
      'SELECT id, item_id, variant_id, item_name_snapshot, qty, rate_snapshot, '
      'gst_rate_snapshot, hsn_code_snapshot, bill_id FROM bill_item WHERE bill_id IN ({in})',
      coverOfBill.keys,
    );
    final covers = {
      for (final c in await rowsIn(
        'SELECT id, cover_number, label FROM table_cover WHERE id IN ({in})',
        coverOfBill.values.whereType<String>(),
      ))
        c['id'] as String: c,
    };
    return [
      for (final i in items)
        if (((i['qty'] as num?)?.toInt() ?? 1) > 0)
          () {
            final coverId = coverOfBill[i['bill_id']];
            final cover = coverId == null ? null : covers[coverId];
            final gst = (i['gst_rate_snapshot'] as num?)?.toDouble() ?? 0.0;
            return {
              'bill_item_id': i['id'],
              'bill_id': i['bill_id'],
              'item_id': i['item_id'],
              'variant_id': i['variant_id'],
              'item_name': (i['item_name_snapshot'] as String?) ?? '—',
              'qty': (i['qty'] as num?)?.toInt() ?? 1,
              'rate': (i['rate_snapshot'] as num?)?.toDouble() ?? 0.0,
              'gst_rate': gst,
              'hsn_code': i['hsn_code_snapshot'],
              'is_taxable': gst > 0,
              'cover_id': coverId,
              'cover_number': cover?['cover_number'],
              'cover_label': cover?['label'],
            };
          }(),
    ];
  }

  Future<List<Map<String, dynamic>>> getSessionBills(String sessionId) => db.rows(
    'SELECT id, cover_id, bill_number, status, payment_mode, subtotal, discount_type, '
    'discount_amount, discount_value, cgst_amount, sgst_amount, round_off, total_amount, '
    'is_printed, printed_at, print_count, settlement_no, bill_date, created_at '
    'FROM bill_master WHERE table_session_id = :s',
    {'s': sessionId},
  );

  // ─── Kitchen & Bills ───────────────────────────────────────────────────────

  Future<List<Map<String, dynamic>>> getActiveKots(String cid) async {
    final now = DateTime.now().toUtc();
    final todayStart = DateTime.utc(now.year, now.month, now.day).toIso8601String();
    final kots = await db.rows(
      "SELECT * FROM kot_master WHERE company_id = :c AND status <> 'cancelled' "
      'AND created_at >= :t ORDER BY created_at',
      {'c': cid, 't': todayStart},
    );
    if (kots.isEmpty) return const [];
    final items = await rowsIn(
      'SELECT ki.*, COALESCE(ki.item_name_snapshot, bi.item_name_snapshot) AS _name '
      'FROM kot_item ki LEFT JOIN bill_item bi ON bi.id = ki.bill_item_id '
      'WHERE ki.kot_id IN ({in})',
      [for (final k in kots) k['id'] as String],
    );
    final byKot = <String, List<Map<String, dynamic>>>{};
    for (final i in items) {
      final map = Map<String, dynamic>.of(i);
      final name = map.remove('_name');
      (byKot[map['kot_id'] as String] ??= []).add({
        ...map,
        'bill_item': {'item_name_snapshot': name},
      });
    }
    final tables = await _sessionTableLabels(cid, [
      for (final k in kots)
        if (k['table_session_id'] != null) k['table_session_id'] as String,
    ]);
    final covers = {
      for (final r in await rowsIn(
        'SELECT id, cover_number FROM table_cover WHERE id IN ({in})',
        [
          for (final k in kots)
            if (k['cover_id'] != null) k['cover_id'] as String,
        ],
      ))
        r['id'] as String: r['cover_number'],
    };
    return [
      for (final k in kots)
        {
          ...k,
          'table_session': tables[k['table_session_id']] == null
              ? null
              : {
                  'table_master': {'table_number': tables[k['table_session_id']]},
                },
          'table_cover': covers[k['cover_id']] == null
              ? null
              : {'cover_number': covers[k['cover_id']]},
          'kot_item': byKot[k['id']] ?? const <Map<String, dynamic>>[],
        },
    ];
  }

  Future<List<Map<String, dynamic>>> getBills(
    String cid, {
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final bills = await db.rows(
      'SELECT * FROM bill_master WHERE company_id = :c '
      '${startDate != null ? 'AND bill_date >= :a ' : ''}'
      '${endDate != null ? 'AND bill_date <= :b ' : ''}'
      'ORDER BY bill_date DESC',
      {'c': cid, 'a': ?startDate, 'b': ?endDate},
    );
    if (bills.isEmpty) return const [];
    final billIds = [for (final b in bills) b['id'] as String];
    final sessionIds = [
      for (final b in bills)
        if (b['table_session_id'] != null) b['table_session_id'] as String,
    ];
    final coverIds = [
      for (final b in bills)
        if (b['cover_id'] != null) b['cover_id'] as String,
    ];
    final fetched = await Future.wait([
      rowsIn('SELECT * FROM bill_item WHERE bill_id IN ({in})', billIds),
      _sessionTableLabels(cid, sessionIds),
      rowsIn(
        'SELECT id, cover_number, label FROM table_cover WHERE id IN ({in})',
        coverIds,
      ),
    ]);
    final items = <String, List<Map<String, dynamic>>>{};
    for (final i in fetched[0] as List<Map<String, dynamic>>) {
      (items[i['bill_id'] as String] ??= []).add(i);
    }
    final tables = fetched[1] as Map<String, String>;
    final covers = {
      for (final r in fetched[2] as List<Map<String, dynamic>>)
        r['id'] as String: {'cover_number': r['cover_number'], 'label': r['label']},
    };
    return [
      for (final b in bills)
        {
          ...b,
          'bill_item': items[b['id']] ?? const <Map<String, dynamic>>[],
          'table_session': tables[b['table_session_id']] == null
              ? null
              : {
                  'table_master': {'table_number': tables[b['table_session_id']]},
                },
          'table_cover': covers[b['cover_id']],
        },
    ];
  }

  Future<Map<String, dynamic>?> getOpenBillForTable(String tableId) async {
    var session = await db.one(
      "SELECT id FROM table_session WHERE table_id = :t AND status = 'open' LIMIT 1",
      {'t': tableId},
    );
    if (session == null) {
      for (final s in await db.rows(
        "SELECT id, merged_table_ids FROM table_session WHERE status = 'open' AND merged_table_ids IS NOT NULL",
      )) {
        if (parseMergedTableIds(s['merged_table_ids']).contains(tableId)) {
          session = s;
          break;
        }
      }
    }
    if (session == null) return null;
    final sessionId = session['id'] as String;
    final bill = await db.one(
      'SELECT id, subtotal, total_amount, cgst_amount, sgst_amount FROM bill_master '
      "WHERE table_session_id = :s AND status = 'open' LIMIT 1",
      {'s': sessionId},
    );
    if (bill == null) return {'session_id': sessionId, 'total_amount': 0.0};
    return {...bill, 'session_id': sessionId};
  }

  Future<Map<String, dynamic>?> getOrderSummaryForTable(String tableId) async {
    final bill = await getOpenBillForTable(tableId);
    if (bill == null) return null;
    final sessionId = bill['session_id'] as String;
    if (bill['id'] == null) {
      return {'session_id': sessionId, 'ordered_items': <Map<String, dynamic>>[]};
    }
    final items = await db.rows(
      'SELECT item_name_snapshot, qty, rate_snapshot FROM bill_item WHERE bill_id = :b',
      {'b': bill['id']},
    );
    return {...bill, 'ordered_items': items};
  }

  // ─── Inventory & Devices ───────────────────────────────────────────────────

  Future<List<Map<String, dynamic>>> getRawMaterials(String cid) => db.rows(
    'SELECT * FROM raw_material WHERE company_id = :c AND is_active = 1 ORDER BY name',
    {'c': cid},
  );

  Future<List<Map<String, dynamic>>> getRecipeForVariant(String variantId) =>
      db.rows(
        'SELECT * FROM variant_recipe WHERE item_variant_id = :v',
        {'v': variantId},
      );

  Future<List<Map<String, dynamic>>> getAllRecipesForCompany(
    String cid, {
    List<String> variantIds = const [],
  }) {
    if (variantIds.isNotEmpty) {
      return rowsIn(
        'SELECT * FROM variant_recipe WHERE item_variant_id IN ({in})',
        variantIds,
      );
    }
    return db.rows(
      'SELECT vr.* FROM variant_recipe vr '
      'JOIN raw_material rm ON rm.id = vr.raw_material_id '
      'WHERE rm.company_id = :c',
      {'c': cid},
    );
  }

  Future<int> countRecipeLinesUsingMaterial(String rawMaterialId) async {
    final row = await db.one(
      'SELECT COUNT(*) AS n FROM variant_recipe WHERE raw_material_id = :m',
      {'m': rawMaterialId},
    );
    return (row?['n'] as num?)?.toInt() ?? 0;
  }

  Future<List<Map<String, dynamic>>> getCurrentStock(String cid) async {
    final rows = await db.rows(
      'SELECT rm.id, rm.company_id, rm.name, rm.unit, rm.opening_stock, rm.reorder_level, '
      'rm.cost_per_unit, rm.category, rm.storage_zone, rm.pack_unit, rm.pack_size, '
      'rm.par_level, rm.supplier_name, rm.expiry_days, '
      'rm.opening_stock + COALESCE((SELECT SUM(sl.qty) FROM stock_ledger sl WHERE sl.raw_material_id = rm.id), 0) AS current_stock '
      'FROM raw_material rm WHERE rm.company_id = :c AND rm.is_active = 1 ORDER BY rm.name',
      {'c': cid},
    );
    return [
      for (final r in rows)
        () {
          final current = (r['current_stock'] as num?)?.toDouble() ?? 0;
          final reorder = (r['reorder_level'] as num?)?.toDouble() ?? 0;
          return {...r, 'is_low_stock': current <= reorder};
        }(),
    ];
  }

  Future<List<Map<String, dynamic>>> getStockLedger(
    String cid, {
    DateTime? from,
    DateTime? to,
    String? rawMaterialId,
    int limit = 250,
  }) => db.rows(
    'SELECT * FROM stock_ledger WHERE company_id = :c '
    '${rawMaterialId != null ? 'AND raw_material_id = :m ' : ''}'
    '${from != null ? 'AND created_at >= :f ' : ''}'
    '${to != null ? 'AND created_at <= :t ' : ''}'
    'ORDER BY created_at DESC LIMIT ${limit.clamp(1, 5000)}',
    {'c': cid, 'm': ?rawMaterialId, 'f': ?from, 't': ?to},
  );

  Future<List<Map<String, dynamic>>> getStaffConsumption(
    String cid, {
    DateTime? from,
    DateTime? to,
    String? staffId,
  }) => db.rows(
    'SELECT sl.staff_id, up.user_name AS staff_name, rm.id AS raw_material_id, '
    'rm.name AS raw_material_name, rm.unit, SUM(-sl.qty) AS total_consumed '
    'FROM stock_ledger sl JOIN raw_material rm ON rm.id = sl.raw_material_id '
    'LEFT JOIN user_profiles up ON up.id = sl.staff_id '
    "WHERE sl.company_id = :c AND sl.movement_type = 'consumed' "
    '${staffId != null ? 'AND sl.staff_id = :s ' : ''}'
    '${from != null ? 'AND sl.created_at >= :f ' : ''}'
    '${to != null ? 'AND sl.created_at <= :t ' : ''}'
    'GROUP BY sl.staff_id, up.user_name, rm.id, rm.name, rm.unit',
    {'c': cid, 's': ?staffId, 'f': ?from, 't': ?to},
  );

  Future<List<DeviceInfo>> getDevices() async {
    final rows = await db.rows(
      'SELECT d.*, s.waiting_count, s.failed_count, s.last_push_at, s.last_pull_at '
      'FROM devices d LEFT JOIN device_sync_status s ON s.device_id = d.id '
      'WHERE d.company_id = :c ORDER BY d.device_code',
      {'c': companyId},
    );
    final counts = await outboxCounts();
    return [
      for (final r in rows)
        () {
          final isMe = r['id'] == deviceId;
          DateTime? parseDt(String k) {
            final v = r[k] as String?;
            return v == null ? null : DateTime.tryParse(v)?.toUtc();
          }

          return DeviceInfo(
            id: r['id'] as String,
            name: r['name'] as String,
            deviceCode: r['device_code'] as String,
            platform: r['platform'] as String? ?? 'unknown',
            appVersion: r['app_version'] as String?,
            lastSeenAt: parseDt('last_seen_at'),
            waitingCount: isMe
                ? counts.pending
                : ((r['waiting_count'] as num?)?.toInt() ?? 0),
            failedCount: isMe
                ? counts.failed
                : ((r['failed_count'] as num?)?.toInt() ?? 0),
            lastPushAt: parseDt('last_push_at'),
            lastPullAt: parseDt('last_pull_at'),
            isCurrentDevice: isMe,
          );
        }(),
    ];
  }
}
