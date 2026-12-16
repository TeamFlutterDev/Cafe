import '../../../models/company_settings.dart';
import '../../../models/counter_billing.dart';
import '../../../models/gst_rule.dart';
import '../../../models/menu_timing.dart';
import '../../../models/models.dart';
import '../../local/local_db.dart';
import '../../local/offline_sync_models.dart';
import '../../services/device_settings_service.dart';
import 'local_backend_base.dart';
import 'local_company_api.dart';

/// Sittings, covers, orders (KOT), kitchen and plain bills.
///
/// Everything that changes several rows runs as ONE transaction, so a dropped
/// connection can never leave an order, its bill and its KOT half saved. Bill
/// and KOT numbers are taken inside the same transaction, so a failed save
/// never uses up a number.
mixin LocalOrdersApi on LocalBackendBase, LocalCompanyApi {
  // ─── Numbering ─────────────────────────────────────────────────────────────

  Future<CompanySettings> loadSettings(SqlRunner tx, String companyId) async {
    final settings = await tx.one(
      'SELECT * FROM company_settings WHERE company_id = :c',
      {'c': companyId},
    );
    final company = await tx.one(
      'SELECT company_code, has_gst FROM company_master WHERE id = :c',
      {'c': companyId},
    );
    final code = company?['company_code'] as String?;
    final hasGst = company?['has_gst'] as bool? ?? true;
    return settings == null
        ? CompanySettings.defaultsFor(companyId, companyCode: code, hasGst: hasGst)
        : CompanySettings.fromJson(
            settings,
            fallbackCompanyCode: code,
            fallbackHasGst: hasGst,
          );
  }

  Future<String> _deviceCode() async {
    try {
      return (await DeviceSettingsService.load()).deviceCode;
    } on Object {
      return DeviceSettingsService.defaultDeviceCode();
    }
  }

  /// The next bill number, with its financial year and business date.
  Future<({String number, String fy, String businessDate})> allocateBillNumber(
    SqlRunner tx,
    String companyId, {
    String billType = 'dine_in',
  }) async {
    final settings = await loadSettings(tx, companyId);
    final bizDate = businessDateFor(
      DateTime.now(),
      cutoffTime: settings.businessDayCutoff,
    );
    final devCode = settings.billNumberMode == NumberingMode.device
        ? await _deviceCode()
        : '';
    final seq = await nextSeriesNumber(
      companyId: companyId,
      seriesKey: billSeriesKey(settings, billType: billType),
      deviceCode: devCode,
      periodKey: billPeriodKey(settings, bizDate),
      via: tx,
    );
    return (
      number: formatBillNumber(
        settings,
        sequence: seq,
        businessDate: bizDate,
        deviceCode: devCode,
        billType: billType,
      ),
      fy: financialYearFor(bizDate),
      businessDate: formatBusinessDate(bizDate),
    );
  }

  Future<String> allocateKotNumber(SqlRunner tx, String companyId) async {
    final settings = await loadSettings(tx, companyId);
    final bizDate = businessDateFor(
      DateTime.now(),
      cutoffTime: settings.businessDayCutoff,
    );
    final devCode = settings.kotNumberMode == NumberingMode.device
        ? await _deviceCode()
        : '';
    final seq = await nextSeriesNumber(
      companyId: companyId,
      seriesKey: 'kot',
      deviceCode: devCode,
      periodKey: kotPeriodKey(settings, bizDate),
      via: tx,
    );
    return formatKotNumber(settings, sequence: seq, deviceCode: devCode);
  }

  // ─── Menu timings and stock (applied while saving an order) ────────────────

  /// Marks each sold line with the timing running now and whether it was
  /// sold outside its own timing. Does nothing without configured timings.
  Future<void> stampMenuTimings(
    SqlRunner tx,
    String companyId,
    List<Map<String, dynamic>> rows,
  ) async {
    final sessions = await tx.rows(
      'SELECT * FROM menu_session WHERE company_id = :c',
      {'c': companyId},
    );
    if (sessions.isEmpty) return;
    final links = <String, Set<String>>{};
    for (final r in await tx.rows(
      'SELECT item_id, menu_session_id FROM item_menu_session WHERE company_id = :c',
      {'c': companyId},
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

  /// Takes stock for a sent item: every ingredient of its recipe is used up.
  Future<void> deductStock(
    SqlRunner tx, {
    required String companyId,
    required String kotItemId,
    required String? variantId,
    required double qty,
    String? staffId,
  }) async {
    if (variantId == null) return;
    await tx.exec(
      'INSERT INTO stock_ledger (id, company_id, raw_material_id, movement_type, qty, unit_cost, kot_item_id, staff_id, note) '
      "SELECT UUID(), :c, vr.raw_material_id, 'consumed', -(vr.qty_per_unit * :q), rm.cost_per_unit, :ki, :st, 'auto KOT deduction' "
      'FROM variant_recipe vr JOIN raw_material rm ON rm.id = vr.raw_material_id '
      'WHERE vr.item_variant_id = :v',
      {'c': companyId, 'q': qty, 'ki': kotItemId, 'st': staffId, 'v': variantId},
    );
  }

  /// Puts stock back for [qty] of a variant that was cancelled.
  Future<void> returnStock(
    SqlRunner tx, {
    required String companyId,
    required String? variantId,
    required double qty,
    String? staffId,
    String note = 'Items cancelled',
  }) async {
    if (variantId == null || qty <= 0) return;
    await tx.exec(
      'INSERT INTO stock_ledger (id, company_id, raw_material_id, movement_type, qty, unit_cost, staff_id, note) '
      "SELECT UUID(), :c, vr.raw_material_id, 'void_reversal', vr.qty_per_unit * :q, rm.cost_per_unit, :st, :n "
      'FROM variant_recipe vr JOIN raw_material rm ON rm.id = vr.raw_material_id '
      'WHERE vr.item_variant_id = :v',
      {'c': companyId, 'q': qty, 'st': staffId, 'n': note, 'v': variantId},
    );
  }

  // ─── Sittings and covers ───────────────────────────────────────────────────

  Future<List<Map<String, dynamic>>> getCoversForSession(String sessionId) => db.rows(
    'SELECT * FROM table_cover WHERE table_session_id = :s ORDER BY cover_number',
    {'s': sessionId},
  );

  Future<Map<String, double>> getCoverTotals(String sessionId) async {
    final rows = await db.rows(
      'SELECT cover_id, SUM(IF(total_amount > 0, total_amount, subtotal + cgst_amount + sgst_amount)) AS total '
      "FROM bill_master WHERE table_session_id = :s AND status = 'open' AND cover_id IS NOT NULL "
      'GROUP BY cover_id',
      {'s': sessionId},
    );
    return {
      for (final r in rows)
        r['cover_id'] as String: (r['total'] as num?)?.toDouble() ?? 0.0,
    };
  }

  Future<List<Map<String, dynamic>>> getDetailedItemsForSession(String sessionId) async {
    final bills = await db.rows(
      'SELECT id, cover_id FROM bill_master WHERE table_session_id = :s',
      {'s': sessionId},
    );
    if (bills.isEmpty) return const [];
    final coverOfBill = {for (final b in bills) b['id'] as String: b['cover_id'] as String?};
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

  Future<void> updateCoverPax(String coverId, int pax) async {
    await db.exec(
      'UPDATE table_cover SET pax = :p WHERE id = :id',
      {'p': pax < 1 ? 1 : pax, 'id': coverId},
    );
  }

  Future<Map<String, dynamic>> createCover({
    required String sessionId,
    required String companyId,
    required int coverNumber,
    String? label,
    int pax = 1,
  }) => db.transaction((tx) async {
    final existing = await tx.one(
      'SELECT * FROM table_cover WHERE table_session_id = :s AND cover_number = :n LIMIT 1 FOR UPDATE',
      {'s': sessionId, 'n': coverNumber},
    );
    if (existing != null) return existing;
    final id = newId();
    await db.save('table_cover', {
      'id': id,
      'table_session_id': sessionId,
      'company_id': companyId,
      'cover_number': coverNumber,
      'label': label,
      'pax': pax,
      'status': 'active',
    }, via: tx);
    return (await tx.one('SELECT * FROM table_cover WHERE id = :id', {'id': id}))!;
  });

  Future<void> deleteCover(String coverId) async {
    await db.exec('DELETE FROM table_cover WHERE id = :id', {'id': coverId});
  }

  Future<void> updateCoverStatus(String coverId, String status) async {
    await db.exec('UPDATE table_cover SET status = :s WHERE id = :id', {'s': status, 'id': coverId});
  }

  Future<void> checkoutCover({
    required String coverId,
    required String sessionId,
    String paymentMode = 'cash',
    double discountPercent = 0,
  }) => db.transaction((tx) async {
    final bill = await tx.one(
      "SELECT id, company_id, bill_number, total_amount FROM bill_master WHERE cover_id = :c AND status = 'open' LIMIT 1 FOR UPDATE",
      {'c': coverId},
    );
    if (bill == null) throw Exception('No open bill for this cover');
    final raw = (bill['total_amount'] as num?)?.toDouble() ?? 0.0;
    final discount = raw * (discountPercent / 100);
    final now = DateTime.now().toUtc();
    final billNo = isDraftBillNumber(bill['bill_number'] as String?)
        ? await allocateBillNumber(tx, bill['company_id'] as String)
        : null;
    await db.updateWhere(
      'bill_master',
      {
        'status': 'paid',
        'payment_mode': paymentMode.toLowerCase(),
        'discount_amount': discount,
        'total_amount': raw - discount,
        'bill_date': now,
        if (billNo != null) 'bill_number': billNo.number,
        if (billNo != null) 'fy': billNo.fy,
        if (billNo != null) 'business_date': billNo.businessDate,
      },
      'id = :id',
      {'id': bill['id']},
      via: tx,
    );
    await tx.exec("UPDATE table_cover SET status = 'billed' WHERE id = :c", {'c': coverId});
    await tx.exec(
      "UPDATE table_session SET status = 'billed', closed_at = :n WHERE id = :s "
      "AND NOT EXISTS (SELECT 1 FROM table_cover WHERE table_session_id = :s AND status = 'active')",
      {'n': now, 's': sessionId},
    );
  });

  Future<Map<String, dynamic>?> findOpenSessionForTable(
    SqlRunner runner,
    String companyId,
    String tableId, {
    bool forUpdate = false,
  }) async {
    final lock = forUpdate ? ' FOR UPDATE' : '';
    final direct = await runner.one(
      "SELECT * FROM table_session WHERE company_id = :c AND table_id = :t AND status = 'open' LIMIT 1$lock",
      {'c': companyId, 't': tableId},
    );
    if (direct != null) return direct;
    try {
      final merged = await runner.rows(
        "SELECT * FROM table_session WHERE company_id = :c AND status = 'open' AND merged_table_ids IS NOT NULL$lock",
        {'c': companyId},
      );
      for (final s in merged) {
        if (parseMergedTableIds(s['merged_table_ids']).contains(tableId)) {
          return s;
        }
      }
    } on Object catch (e) {
      if (!isUnknownMysqlColumnError(e)) rethrow;
    }
    return null;
  }

  Future<Map<String, String>> resolveSessionLabelsById(
    Iterable<String> sessionIds,
  ) async {
    final ids = sessionIds.toSet().toList();
    if (ids.isEmpty) return const {};
    List<Map<String, dynamic>> sessionRows;
    try {
      sessionRows = await rowsIn(
        'SELECT s.id, s.table_id, s.merged_table_ids, t.table_number '
        'FROM table_session s JOIN table_master t ON t.id = s.table_id '
        'WHERE s.id IN ({in})',
        ids,
      );
    } on Object catch (e) {
      if (!isUnknownMysqlColumnError(e)) rethrow;
      sessionRows = await rowsIn(
        'SELECT s.id, s.table_id, t.table_number '
        'FROM table_session s JOIN table_master t ON t.id = s.table_id '
        'WHERE s.id IN ({in})',
        ids,
      );
    }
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

  Future<String> mergeTables({
    required String companyId,
    required List<String> tableIds,
    required String openedBy,
    String? waiterId,
    String? waiterName,
    int pax = 1,
  }) => db.transaction((tx) async {
    final orderedIds = <String>[];
    for (final id in tableIds) {
      final t = id.trim();
      if (t.isNotEmpty && !orderedIds.contains(t)) orderedIds.add(t);
    }
    if (orderedIds.length < 2) {
      throw Exception('Select at least 2 tables to merge.');
    }

    final openSessions = await tx.rows(
      "SELECT * FROM table_session WHERE company_id = :c AND status = 'open' FOR UPDATE",
      {'c': companyId},
    );
    final involved = <Map<String, dynamic>>[];
    final seenSessionIds = <String>{};
    for (final tid in orderedIds) {
      for (final s in openSessions) {
        final sid = s['id'] as String;
        if (seenSessionIds.contains(sid)) continue;
        final sHost = s['table_id'] as String;
        final sMerged = parseMergedTableIds(s['merged_table_ids']);
        if (sHost == tid || sMerged.contains(tid)) {
          seenSessionIds.add(sid);
          involved.add(s);
        }
      }
    }

    final combinedIds = <String>[];
    void addIds(Iterable<String> src) {
      for (final id in src) {
        if (!combinedIds.contains(id)) combinedIds.add(id);
      }
    }

    if (involved.isEmpty) {
      addIds(orderedIds);
      final hostSessionId = newId();
      final effectivePax = pax < 1 ? 1 : pax;
      await db.save('table_session', {
        'id': hostSessionId,
        'company_id': companyId,
        'table_id': combinedIds.first,
        'opened_by': openedBy,
        'waiter_id': waiterId,
        'waiter_name': waiterName,
        'status': 'open',
        'total_pax': effectivePax,
        'merged_table_ids': encodeMergedTableIds(combinedIds),
      }, via: tx);
      await db.save('table_cover', {
        'id': newId(),
        'table_session_id': hostSessionId,
        'company_id': companyId,
        'cover_number': 1,
        'pax': effectivePax,
        'status': 'active',
      }, via: tx);
      return hostSessionId;
    }

    final host = involved.first;
    final hostSessionId = host['id'] as String;
    addIds([
      host['table_id'] as String,
      ...parseMergedTableIds(host['merged_table_ids']),
    ]);
    for (final s in involved.skip(1)) {
      addIds([
        s['table_id'] as String,
        ...parseMergedTableIds(s['merged_table_ids']),
      ]);
    }
    addIds(orderedIds);

    final hostCovers = await tx.rows(
      'SELECT cover_number FROM table_cover WHERE table_session_id = :s FOR UPDATE',
      {'s': hostSessionId},
    );
    var maxCoverNum = hostCovers.fold<int>(
      0,
      (m, r) =>
          ((r['cover_number'] as num?)?.toInt() ?? 0) > m
              ? (r['cover_number'] as num).toInt()
              : m,
    );

    final now = DateTime.now().toUtc();
    for (final sec in involved.skip(1)) {
      final secId = sec['id'] as String;
      await tx.exec(
        "UPDATE table_session SET status = 'closed', closed_at = :n, merged_table_ids = NULL WHERE id = :id",
        {'n': now, 'id': secId},
      );
      final secCovers = await tx.rows(
        'SELECT id FROM table_cover WHERE table_session_id = :s ORDER BY cover_number FOR UPDATE',
        {'s': secId},
      );
      for (final c in secCovers) {
        maxCoverNum++;
        await tx.exec(
          'UPDATE table_cover SET table_session_id = :h, cover_number = :num WHERE id = :id',
          {'h': hostSessionId, 'num': maxCoverNum, 'id': c['id']},
        );
      }
      await tx.exec(
        'UPDATE bill_master SET table_session_id = :h WHERE table_session_id = :s',
        {'h': hostSessionId, 's': secId},
      );
      await tx.exec(
        'UPDATE kot_master SET table_session_id = :h WHERE table_session_id = :s',
        {'h': hostSessionId, 's': secId},
      );
    }

    final totalPaxRow = await tx.one(
      "SELECT COALESCE(SUM(CASE WHEN pax IS NULL OR pax < 1 THEN 1 ELSE pax END), 0) AS p "
      "FROM table_cover WHERE table_session_id = :s AND status = 'active'",
      {'s': hostSessionId},
    );
    final totalPax = (totalPaxRow?['p'] as num?)?.toInt() ?? 1;
    await db.updateWhere(
      'table_session',
      {
        'total_pax': totalPax > 0 ? totalPax : 1,
        'merged_table_ids': encodeMergedTableIds(combinedIds),
      },
      'id = :id',
      {'id': hostSessionId},
      via: tx,
    );
    return hostSessionId;
  });

  Future<void> unmergeTables({
    required String sessionId,
    String? removeTableId,
  }) => db.transaction((tx) async {
    final session = await tx.one(
      "SELECT * FROM table_session WHERE id = :s AND status = 'open' LIMIT 1 FOR UPDATE",
      {'s': sessionId},
    );
    if (session == null) return;
    final hostId = session['table_id'] as String;
    final current = parseMergedTableIds(session['merged_table_ids']);
    final groupIds = current.length > 1
        ? [if (!current.contains(hostId)) hostId, ...current]
        : [hostId];
    if (groupIds.length <= 1) return;

    // Once a KOT (or any bill item) exists the merged order is locked.
    final hasItems = await tx.one(
      'SELECT 1 AS x FROM bill_master b '
      'JOIN bill_item bi ON bi.bill_id = b.id '
      'WHERE b.table_session_id = :s LIMIT 1',
      {'s': sessionId},
    );
    final hasKots = await tx.one(
      'SELECT 1 AS x FROM kot_master WHERE table_session_id = :s LIMIT 1',
      {'s': sessionId},
    );
    if (hasItems != null || hasKots != null) {
      throw Exception(kMergedSplitLockedMessage);
    }

    // No items yet: drop the empty merged cover so its guest count (sized for
    // the whole group) cannot overflow the remaining tables.
    await tx.exec(
      'DELETE FROM table_cover WHERE table_session_id = :s',
      {'s': sessionId},
    );
    final remaining = removeTableId == null
        ? const <String>[]
        : [
            for (final id in groupIds)
              if (id != removeTableId) id,
          ];
    // Splitting everything, or removing a member leaves a single empty table:
    // close the (item-less) session so that table goes back to Free instead of
    // staying Busy with no covers.
    if (removeTableId == null || remaining.length == 1) {
      await tx.exec(
        "UPDATE table_session SET status = 'closed', closed_at = :n, merged_table_ids = NULL WHERE id = :s",
        {'n': DateTime.now().toUtc(), 's': sessionId},
      );
      return;
    }
    if (remaining.isEmpty) return;
    await db.updateWhere(
      'table_session',
      {
        'table_id': remaining.first,
        'merged_table_ids': encodeMergedTableIds(remaining),
        'total_pax': 1,
      },
      'id = :s',
      {'s': sessionId},
      via: tx,
    );
  });

  Future<Map<String, dynamic>> createOrder({
    required String companyId,
    String? tableId,
    String? openedBy,
    String orderType = 'DINING',
  }) async {
    if (tableId == null || openedBy == null) {
      throw Exception('A table and a user are needed to open an order.');
    }
    return db.transaction((tx) async {
      final existing = await findOpenSessionForTable(
        tx,
        companyId,
        tableId,
        forUpdate: true,
      );
      if (existing != null) return existing;
      final id = newId();
      await db.save('table_session', {
        'id': id,
        'company_id': companyId,
        'table_id': tableId,
        'opened_by': openedBy,
        'status': 'open',
      }, via: tx);
      return (await tx.one('SELECT * FROM table_session WHERE id = :id', {'id': id}))!;
    });
  }

  // ─── Taking an order (KOT) ─────────────────────────────────────────────────

  /// Opens the sitting and cover if needed, adds the items to the cover's
  /// open bill (creating it if needed) and writes the KOT — all or nothing.
  Future<({String sessionId, String coverId, String? kotNumber})> saveOrderWithKot({
    required String companyId,
    required String tableId,
    required String openedBy,
    required List<dynamic> cart,
    String? coverId,
    String? waiterId,
    String? waiterName,
    String? enteredBy,
    int pax = 1,
    String? tableName,
  }) => db.transaction((tx) async {
    // 1. The open sitting of the table, or a new one.
    var sessionId = (await findOpenSessionForTable(
      tx,
      companyId,
      tableId,
      forUpdate: true,
    ))?['id'] as String?;
    if (sessionId == null) {
      sessionId = newId();
      await db.save('table_session', {
        'id': sessionId,
        'company_id': companyId,
        'table_id': tableId,
        'opened_by': openedBy,
        'status': 'open',
        'waiter_id': waiterId,
        'waiter_name': waiterName,
      }, via: tx);
    }

    // 2. The cover (Cover 1 when none is given).
    String effectiveCoverId;
    if (coverId != null) {
      effectiveCoverId = coverId;
    } else {
      final existing = await tx.one(
        "SELECT id FROM table_cover WHERE table_session_id = :s AND cover_number = 1 AND status = 'active' LIMIT 1",
        {'s': sessionId},
      );
      if (existing != null) {
        effectiveCoverId = existing['id'] as String;
      } else {
        effectiveCoverId = newId();
        await db.save('table_cover', {
          'id': effectiveCoverId,
          'table_session_id': sessionId,
          'company_id': companyId,
          'cover_number': 1,
          'pax': pax < 1 ? 1 : pax,
          'status': 'active',
        }, via: tx);
      }
    }

    // 3. The sold lines with their tax.
    final gst = GstRule.of(await loadSettings(tx, companyId));
    var subtotal = 0.0, totalCgst = 0.0, totalSgst = 0.0;
    final lines = <Map<String, dynamic>>[];
    for (final raw in cart) {
      final ci = raw as CartItem;
      final qty = ci.qty.toDouble();
      final rate = ci.rate;
      final gstRate = ci.variant?.gstRate ?? ci.item.gstRate;
      final tax = gst.taxOn(qty * rate, gstRate, taxable: ci.item.isTaxable);
      final cgst = tax / 2, sgst = tax / 2;
      totalCgst += cgst;
      totalSgst += sgst;
      subtotal += qty * rate;
      lines.add({
        'id': newId(),
        'item_id': ci.isBuffet ? null : ci.item.id,
        'variant_id': ci.isBuffet ? null : ci.variant?.id,
        'item_name_snapshot': ci.itemName,
        'rate_snapshot': rate,
        'qty': qty,
        'gross_amount': qty * rate,
        'discount_amount': 0.0,
        'hsn_code_snapshot': ci.variant?.hsnCode ?? ci.item.hsnCode,
        'gst_rate_snapshot': gstRate,
        'cgst_amount': cgst,
        'sgst_amount': sgst,
        'igst_amount': 0.0,
        'net_amount': gst.payable(qty * rate, tax),
        'notes': ci.notes,
        '_cart_qty': qty,
      });
    }

    // 4. The cover's open bill: add to it, or open one.
    final existingBill = await tx.one(
      "SELECT id FROM bill_master "
      "WHERE table_session_id = :s AND cover_id = :c AND status = 'open' LIMIT 1 FOR UPDATE",
      {'s': sessionId, 'c': effectiveCoverId},
    );
    String billId;
    if (existingBill != null) {
      billId = existingBill['id'] as String;
      // Recompute from stored lines + new lines so an earlier discounted
      // pre-bill never leaves stale taxes or totals behind.
      final sumRow = await tx.one(
        'SELECT COALESCE(SUM(gross_amount), 0) AS s, '
        'COALESCE(SUM(cgst_amount), 0) AS c, '
        'COALESCE(SUM(sgst_amount), 0) AS g '
        'FROM bill_item WHERE bill_id = :b',
        {'b': billId},
      );
      final sub = ((sumRow?['s'] as num?)?.toDouble() ?? 0.0) + subtotal;
      final cgst = ((sumRow?['c'] as num?)?.toDouble() ?? 0.0) + totalCgst;
      final sgst = ((sumRow?['g'] as num?)?.toDouble() ?? 0.0) + totalSgst;
      await db.updateWhere('bill_master', {
        'subtotal': sub,
        'taxable_amount': gst.taxableValue(sub, cgst + sgst),
        'cgst_amount': cgst,
        'sgst_amount': sgst,
        'discount_amount': 0,
        'discount_type': null,
        'discount_value': null,
        'net_sales': null,
        'round_off': 0,
        'total_amount': gst.payable(sub, cgst + sgst),
        'is_printed': false,
      }, 'id = :id', {'id': billId}, via: tx);
    } else {
      billId = newId();
      await db.save('bill_master', {
        'id': billId,
        'company_id': companyId,
        'billed_by': openedBy,
        'table_session_id': sessionId,
        'cover_id': effectiveCoverId,
        'table_id': tableId,
        'table_name': tableName,
        'pax': pax < 1 ? 1 : pax,
        'bill_number': draftBillNumber(billId),
        'bill_type': 'dine_in',
        'subtotal': subtotal,
        'discount_amount': 0,
        'taxable_amount': gst.taxableValue(subtotal, totalCgst + totalSgst),
        'cgst_amount': totalCgst,
        'sgst_amount': totalSgst,
        'igst_amount': 0,
        'total_amount': gst.payable(subtotal, totalCgst + totalSgst),
        'payment_mode': 'cash',
        'status': 'open',
        'bill_date': DateTime.now().toUtc(),
        'waiter_id': waiterId,
        'waiter_name': waiterName,
      }, via: tx);
    }

    // 5. The lines, the kitchen slip and the stock they use.
    await stampMenuTimings(tx, companyId, lines);
    for (final line in lines) {
      line['bill_id'] = billId;
      await db.save('bill_item', {...line}..remove('_cart_qty'), via: tx);
    }
    final kotNumber = await allocateKotNumber(tx, companyId);
    final kotId = newId();
    await db.save('kot_master', {
      'id': kotId,
      'company_id': companyId,
      'bill_id': billId,
      'table_session_id': sessionId,
      'cover_id': effectiveCoverId,
      'kot_number': kotNumber,
      'status': 'pending',
      'kind': 'order',
      'created_by': openedBy,
      'waiter_id': waiterId,
      'entered_by': enteredBy ?? openedBy,
    }, via: tx);
    for (final line in lines) {
      final kotItemId = newId();
      await db.save('kot_item', {
        'id': kotItemId,
        'kot_id': kotId,
        'bill_item_id': line['id'],
        'item_name_snapshot': line['item_name_snapshot'],
        'qty': line['_cart_qty'],
        'notes': line['notes'],
        'status': 'pending',
      }, via: tx);
      await deductStock(
        tx,
        companyId: companyId,
        kotItemId: kotItemId,
        variantId: line['variant_id'] as String?,
        qty: line['_cart_qty'] as double,
        staffId: openedBy,
      );
    }
    return (sessionId: sessionId, coverId: effectiveCoverId, kotNumber: kotNumber);
  });

  // ─── Kitchen ───────────────────────────────────────────────────────────────

  Future<List<Map<String, dynamic>>> getActiveKots(String companyId) async {
    final now = DateTime.now().toUtc();
    final todayStart = DateTime.utc(now.year, now.month, now.day);
    final kots = await db.rows(
      "SELECT * FROM kot_master WHERE company_id = :c AND status <> 'cancelled' "
      'AND created_at >= :t ORDER BY created_at',
      {'c': companyId, 't': todayStart},
    );
    if (kots.isEmpty) return const [];
    final kotIds = [for (final k in kots) k['id'] as String];
    List<Map<String, dynamic>> items;
    try {
      items = await rowsIn(
        'SELECT ki.*, COALESCE(ki.item_name_snapshot, bi.item_name_snapshot) AS _name '
        'FROM kot_item ki LEFT JOIN bill_item bi ON bi.id = ki.bill_item_id '
        'WHERE ki.kot_id IN ({in})',
        kotIds,
      );
    } on Object catch (e) {
      if (!isUnknownMysqlColumnError(e)) rethrow;
      items = await rowsIn(
        'SELECT ki.*, bi.item_name_snapshot AS _name '
        'FROM kot_item ki LEFT JOIN bill_item bi ON bi.id = ki.bill_item_id '
        'WHERE ki.kot_id IN ({in})',
        kotIds,
      );
    }
    final byKot = <String, List<Map<String, dynamic>>>{};
    for (final i in items) {
      final name = i.remove('_name');
      (byKot[i['kot_id'] as String] ??= []).add({
        ...i,
        'bill_item': {'item_name_snapshot': name},
      });
    }
    final tables = await resolveSessionLabelsById([
      for (final k in kots)
        if (k['table_session_id'] != null) k['table_session_id'] as String,
    ]);
    final covers = {
      for (final r in await rowsIn(
        'SELECT id, cover_number FROM table_cover WHERE id IN ({in})',
        [for (final k in kots) if (k['cover_id'] != null) k['cover_id'] as String],
      ))
        r['id'] as String: r['cover_number'],
    };
    return [
      for (final k in kots)
        {
          ...k,
          'table_session': tables[k['table_session_id']] == null
              ? null
              : {'table_master': {'table_number': tables[k['table_session_id']]}},
          'table_cover': covers[k['cover_id']] == null
              ? null
              : {'cover_number': covers[k['cover_id']]},
          'kot_item': byKot[k['id']] ?? const <Map<String, dynamic>>[],
        },
    ];
  }

  Future<void> updateKotStatus(String kotId, String status) async {
    await db.exec('UPDATE kot_master SET status = :s WHERE id = :id', {'s': status, 'id': kotId});
  }

  /// Marks one kitchen line. Cancelling a line puts its stock back.
  Future<void> updateKotItemStatus(String kotItemId, String status) => db.transaction((tx) async {
    final before = await tx.one(
      'SELECT ki.status, ki.qty, bi.variant_id, km.company_id, km.created_by '
      'FROM kot_item ki JOIN kot_master km ON km.id = ki.kot_id '
      'LEFT JOIN bill_item bi ON bi.id = ki.bill_item_id WHERE ki.id = :id FOR UPDATE',
      {'id': kotItemId},
    );
    await tx.exec('UPDATE kot_item SET status = :s WHERE id = :id', {'s': status, 'id': kotItemId});
    if (before != null && status == 'cancelled' && before['status'] != 'cancelled') {
      await returnStock(
        tx,
        companyId: before['company_id'] as String,
        variantId: before['variant_id'] as String?,
        qty: (before['qty'] as num).toDouble(),
        staffId: before['created_by'] as String?,
        note: 'KOT void reversal',
      );
    }
  });

  Future<void> markKotSeen(String kotId) async {
    await db.exec(
      'UPDATE kot_master SET seen_at = :t WHERE id = :id AND seen_at IS NULL',
      {'t': DateTime.now().toUtc(), 'id': kotId},
    );
  }
}
