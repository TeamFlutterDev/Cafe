import '../../../models/company_settings.dart';
import '../../../models/counter_billing.dart';
import '../dashboard_queries.dart';
import '../../../models/gst_rule.dart';
import '../../../models/models.dart';
import '../../../models/split_payment.dart';
import 'local_backend_base.dart';
import 'local_company_api.dart';
import 'local_orders_api.dart';

double _r2(double v) => double.parse(v.toStringAsFixed(2));

/// Bills: quick bills, counter billing (settle / pre-bill covers), editing
/// sent items, history and the old whole-table checkout.
mixin LocalBillingApi on LocalBackendBase, LocalCompanyApi, LocalOrdersApi {
  // ─── Quick bill (POS) ──────────────────────────────────────────────────────

  Future<Map<String, dynamic>> createBill({
    required String companyId,
    required String billedBy,
    String? tableSessionId,
    String? waiterId,
    String? waiterName,
    required double subtotal,
    double taxAmount = 0,
    double discountAmount = 0,
    String? discountType,
    required double totalAmount,
    String paymentMode = 'cash',
    String billType = 'dine_in',
    required List<Map<String, dynamic>> billItems,
  }) => db.transaction((tx) async {
    final billNo = await allocateBillNumber(tx, companyId, billType: billType);
    final now = DateTime.now().toUtc();
    final gst = GstRule.of(await loadSettings(tx, companyId));
    var cgstTotal = 0.0, sgstTotal = 0.0;
    final lines = <Map<String, dynamic>>[];
    for (final bi in billItems) {
      final qty = (bi['qty'] as num).toDouble();
      final rate = (bi['rate'] as num).toDouble();
      final gstRate = (bi['gst_rate'] as num?)?.toDouble() ?? 0;
      final taxable = bi['is_taxable'] as bool? ?? true;
      final tax = gst.taxOn(qty * rate, gstRate, taxable: taxable);
      final cgst = tax / 2, sgst = tax / 2;
      cgstTotal += cgst;
      sgstTotal += sgst;
      lines.add({
        'id': newId(),
        'item_id': bi['item_id'],
        'variant_id': bi['variant_id'],
        'item_name_snapshot': bi['item_name'] ?? '',
        'rate_snapshot': rate,
        'qty': qty,
        'gross_amount': qty * rate,
        'discount_amount': bi['discount_item'] ?? 0,
        'hsn_code_snapshot': bi['hsn_code'],
        'gst_rate_snapshot': gstRate,
        'cgst_amount': cgst,
        'sgst_amount': sgst,
        'igst_amount': 0,
        'net_amount': gst.payable(qty * rate, tax),
        'notes': bi['notes'],
      });
    }
    // A bill discount lowers the taxed value, so the tax shrinks with it.
    final netSales = subtotal - discountAmount;
    final paidShare = subtotal > 0 ? (netSales / subtotal).clamp(0, 1) : 0;
    cgstTotal = _r2(cgstTotal * paidShare);
    sgstTotal = _r2(sgstTotal * paidShare);
    final billId = newId();
    await db.save('bill_master', {
      'id': billId,
      'company_id': companyId,
      'billed_by': billedBy,
      'table_session_id': tableSessionId,
      'bill_number': billNo.number,
      'bill_type': billType,
      'subtotal': subtotal,
      'discount_amount': discountAmount,
      'discount_type': discountType,
      'taxable_amount': _r2(gst.taxableValue(netSales, cgstTotal + sgstTotal)),
      'cgst_amount': cgstTotal,
      'sgst_amount': sgstTotal,
      'igst_amount': 0,
      'total_amount': totalAmount,
      'payment_mode': paymentMode.toLowerCase(),
      'status': 'paid',
      'bill_date': now,
      'fy': billNo.fy,
      'business_date': billNo.businessDate,
      'waiter_id': waiterId,
      'waiter_name': waiterName,
    }, via: tx);
    await stampMenuTimings(tx, companyId, lines);
    for (final l in lines) {
      await db.save('bill_item', {...l, 'bill_id': billId}, via: tx);
    }
    if (tableSessionId != null) {
      await tx.exec(
        "UPDATE table_session SET status = 'billed', closed_at = :n WHERE id = :s",
        {'n': now, 's': tableSessionId},
      );
    }
    return (await tx.one('SELECT * FROM bill_master WHERE id = :id', {'id': billId}))!;
  });

  // ─── History ───────────────────────────────────────────────────────────────

  Future<Map<String, dynamic>> getDashboardSummary(
    String companyId, {
    required DateTime since,
  }) => dashboardSummaryFromSql(db.rows, companyId, since: since);

  Future<List<Map<String, dynamic>>> getBills(
    String companyId, {
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final bills = await db.rows(
      'SELECT * FROM bill_master WHERE company_id = :c '
      '${startDate != null ? 'AND bill_date >= :a ' : ''}'
      '${endDate != null ? 'AND bill_date <= :b ' : ''}'
      'ORDER BY bill_date DESC',
      {'c': companyId, 'a': ?startDate, 'b': ?endDate},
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
      resolveSessionLabelsById(sessionIds),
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
              : {'table_master': {'table_number': tables[b['table_session_id']]}},
          'table_cover': covers[b['cover_id']],
        },
    ];
  }

  Future<void> cancelBill({required String billId, String? reason}) async {
    await db.exec(
      "UPDATE bill_master SET status = 'cancelled'"
      '${reason != null && reason.isNotEmpty ? ', notes = :n' : ''} WHERE id = :id',
      {'id': billId, if (reason != null && reason.isNotEmpty) 'n': 'Cancelled: $reason'},
    );
  }

  Future<void> updateBill({
    required String billId,
    required List<Map<String, dynamic>> items,
    List<String> removedItemIds = const [],
    double discountAmount = 0,
  }) => db.transaction((tx) async {
    for (final id in removedItemIds) {
      await tx.exec('DELETE FROM bill_item WHERE id = :id', {'id': id});
    }
    final owner = await tx.one(
      'SELECT company_id FROM bill_master WHERE id = :id',
      {'id': billId},
    );
    final rule = GstRule.of(
      await loadSettings(tx, owner?['company_id'] as String? ?? ''),
    );
    var subtotal = 0.0, cgst = 0.0, sgst = 0.0;
    for (final it in items) {
      final qty = (it['qty'] as num).toDouble();
      final rate = (it['rate'] as num).toDouble();
      final gst = (it['gst_rate'] as num?)?.toDouble() ?? 0;
      final line = qty * rate;
      final tax = rule.taxOn(line, gst);
      subtotal += line;
      cgst += tax / 2;
      sgst += tax / 2;
      await tx.exec(
        'UPDATE bill_item SET qty = :q, gross_amount = :g, cgst_amount = :c, '
        'sgst_amount = :s, net_amount = :n WHERE id = :id',
        {'q': qty, 'g': line, 'c': tax / 2, 's': tax / 2, 'n': rule.payable(line, tax), 'id': it['id']},
      );
    }
    final netSales = subtotal - discountAmount;
    final paidShare = subtotal > 0 ? (netSales / subtotal).clamp(0, 1) : 0;
    cgst = _r2(cgst * paidShare);
    sgst = _r2(sgst * paidShare);
    final total = rule.payable(netSales, cgst + sgst);
    await tx.exec(
      'UPDATE bill_master SET subtotal = :st, taxable_amount = :tv, cgst_amount = :c, '
      'sgst_amount = :s, discount_amount = :d, total_amount = :t WHERE id = :id',
      {'st': subtotal, 'tv': _r2(rule.taxableValue(netSales, cgst + sgst)), 'c': cgst, 's': sgst, 'd': discountAmount, 't': total < 0 ? 0 : total, 'id': billId},
    );
  });

  // ─── Whole-table checkout (older flow) ─────────────────────────────────────

  Future<Map<String, dynamic>?> getOpenBillForTable(String tableId) async {
    var session = await db.one(
      "SELECT id FROM table_session WHERE table_id = :t AND status = 'open' LIMIT 1",
      {'t': tableId},
    );
    if (session == null) {
      try {
        for (final s in await db.rows(
          "SELECT id, merged_table_ids FROM table_session WHERE status = 'open' AND merged_table_ids IS NOT NULL",
        )) {
          if (parseMergedTableIds(s['merged_table_ids']).contains(tableId)) {
            session = s;
            break;
          }
        }
      } catch (_) {}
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

  Future<void> checkoutTable({
    required String tableId,
    required String paymentMode,
    double discountPercent = 0,
  }) => db.transaction((tx) async {
    final session = await tx.one(
      "SELECT id FROM table_session WHERE table_id = :t AND status = 'open' LIMIT 1 FOR UPDATE",
      {'t': tableId},
    );
    if (session == null) throw Exception('No open order found for this table');
    final bill = await tx.one(
      "SELECT id, company_id, bill_number, total_amount FROM bill_master WHERE table_session_id = :s AND status = 'open' LIMIT 1 FOR UPDATE",
      {'s': session['id']},
    );
    if (bill == null) throw Exception('No open bill found for this table');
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
    await tx.exec(
      "UPDATE table_session SET status = 'billed', closed_at = :n WHERE id = :s",
      {'n': now, 's': session['id']},
    );
  });

  // ─── Counter billing ───────────────────────────────────────────────────────

  Future<void> reprintBill(String billId) async {
    await db.exec(
      'UPDATE bill_master SET is_printed = 1, printed_at = :t, print_count = print_count + 1 WHERE id = :id',
      {'t': DateTime.now().toUtc(), 'id': billId},
    );
  }

  /// Settles (or only pre-bills) the chosen covers as one transaction: every
  /// cover's bill, the combined-bill links, the cover status and closing the
  /// sitting succeed or fail together. A bill that someone else already
  /// settled stops the whole thing.
  Future<({String billNumber, List<String> billIds})> settleOrPreBillCovers({
    required String companyId,
    required String sessionId,
    required String tableId,
    required String tableName,
    required String billedBy,
    required List<CoverSummary> covers,
    required BillSplitMode splitMode,
    required DiscountKind discountKind,
    required double discountValue,
    required GstType gstType,
    required RoundOffMode roundOffMode,
    required String paymentMode,
    required bool printOnly,
    double serviceChargePercent = 0,
    String? waiterId,
    String? waiterName,
    SplitPayment? split,
  }) async {
    if (covers.isEmpty) {
      throw Exception('Select at least one cover with items.');
    }

    return db.transaction((tx) async {
      final settings = await loadSettings(tx, companyId);
      final groups = computeBillGroups(
        selectedCovers: covers,
        splitMode: splitMode,
        discountKind: discountKind,
        discountValue: discountValue,
        gstType: gstType,
        roundOffMode: roundOffMode,
        serviceChargePercent: serviceChargePercent,
        pricesIncludeGst: settings.pricesIncludeGst,
      );
      final splitByCover = <String, SplitPayment>{};
      if (split != null && !printOnly) {
        final shares = [for (final g in groups) ...g.coverShares];
        final parts = split.allocate([for (final s in shares) s.total]);
        for (var i = 0; i < shares.length; i++) {
          splitByCover[shares[i].cover.cover.id] = parts[i];
        }
      }
      final coverIds = covers.map((c) => c.cover.id).toList();
      final open = await rowsIn(
        "SELECT id, cover_id, bill_number FROM bill_master WHERE status = 'open' AND cover_id IN ({in}) FOR UPDATE",
        coverIds,
        via: tx,
      );
      final billByCover = {for (final r in open) r['cover_id'] as String: r};

      final now = DateTime.now().toUtc();
      final bizDate = businessDateFor(DateTime.now(), cutoffTime: settings.businessDayCutoff);
      final fy = financialYearFor(bizDate);
      final bizStr = formatBusinessDate(bizDate);

      final billIds = <String>[];
      String? display;
      for (final group in groups) {
        Map<String, dynamic>? numberedRow;
        for (final c in group.covers) {
          final row = billByCover[c.cover.id];
          if (row == null) {
            throw Exception('Bill already settled or not found for ${c.displayName}');
          }
          if (!isDraftBillNumber(row['bill_number'] as String?)) {
            numberedRow = row;
            break;
          }
        }
        final first = billByCover[group.covers.first.cover.id]!;
        final String primaryNo;
        final String primaryId;
        if (numberedRow != null) {
          primaryNo = (numberedRow['bill_number'] as String).trim();
          primaryId = numberedRow['id'] as String;
        } else {
          final allocated = await allocateBillNumber(tx, companyId);
          primaryNo = allocated.number;
          primaryId = first['id'] as String;
        }
        display ??= primaryNo;
        final settlementNo = group.isCombined && primaryNo.isNotEmpty ? primaryNo : null;

        for (final share in group.coverShares) {
          final row = billByCover[share.cover.cover.id];
          if (row == null) {
            throw Exception('Bill already settled or not found for ${share.cover.displayName}');
          }
          final billId = row['id'] as String;
          billIds.add(billId);
          final isPrimary = billId == primaryId;
          final existingNo = row['bill_number'] as String?;
          final assignedBillNo = isPrimary
              ? primaryNo
              : (isDraftBillNumber(existingNo)
                  ? draftBillNumber(billId, combined: true)
                  : existingNo!);
          await db.updateWhere('bill_master', {
            'bill_number': assignedBillNo,
            if (!printOnly) 'status': 'paid',
            if (!printOnly) 'payment_mode': paymentMode.toLowerCase(),
            if (!printOnly)
              'payment_ref': splitByCover[share.cover.cover.id]?.toRef(),
            if (!printOnly) 'billed_by': billedBy,
            if (!printOnly) 'bill_date': now,
            'subtotal': share.subtotal,
            'discount_type': discountKind.wire,
            'discount_amount': share.discountAmount,
            'discount_value': discountValue,
            'net_sales': share.netSales,
            'taxable_amount': share.taxableAmount,
            'cgst_amount': share.cgst,
            'sgst_amount': share.sgst,
            'round_off': share.roundOff,
            'total_amount': share.total,
            'is_printed': true,
            'printed_at': now,
            'table_id': tableId,
            'table_name': tableName,
            'pax': group.isCombined ? group.pax : share.cover.cover.pax,
            'cover_count': group.isCombined ? group.covers.length : 1,
            'settlement_no': ?settlementNo,
            'waiter_id': ?waiterId,
            'waiter_name': ?waiterName,
            'fy': fy,
            'business_date': bizStr,
          }, 'id = :id', {'id': billId}, via: tx);
          await tx.exec(
            'UPDATE bill_master SET print_count = print_count + 1 WHERE id = :id',
            {'id': billId},
          );
          if (!printOnly && group.isCombined) {
            await tx.exec(
              'INSERT INTO bill_cover (id, bill_id, cover_id, cover_number, pax, cover_subtotal) '
              'VALUES (:i, :b, :c, :n, :p, :s) ON DUPLICATE KEY UPDATE '
              'cover_number = VALUES(cover_number), pax = VALUES(pax), cover_subtotal = VALUES(cover_subtotal)',
              {
                'i': newId(),
                'b': primaryId,
                'c': share.cover.cover.id,
                'n': share.cover.cover.coverNumber,
                'p': share.cover.cover.pax < 1 ? 1 : share.cover.cover.pax,
                's': share.subtotal,
              },
            );
          }
        }
      }

      if (!printOnly) {
        for (final id in coverIds) {
          await tx.exec("UPDATE table_cover SET status = 'billed' WHERE id = :id", {'id': id});
        }
        await tx.exec(
          "UPDATE table_session SET status = 'billed', closed_at = :n WHERE id = :s "
          "AND NOT EXISTS (SELECT 1 FROM table_cover WHERE table_session_id = :s AND status = 'active')",
          {'n': now, 's': sessionId},
        );
      }
      return (billNumber: display ?? '', billIds: billIds);
    });
  }

  // ─── Editing items already sent to the kitchen ─────────────────────────────

  /// Applies "edit sent items" for one cover as ONE transaction: bill lines,
  /// the CANCEL / extra ORDER slips, stock returned for what was cancelled
  /// and the new totals are saved together. Refuses if the bill is settled.
  Future<({String? cancelKotNumber, String? addKotNumber})> saveSentItemEdits({
    required String companyId,
    required String sessionId,
    required String coverId,
    required String editedBy,
    required List<CoverLine> originalRawLines,
    required Map<String, int> targetQtyByMergeKey,
    String? cancelReason,
    String? waiterId,
  }) async {
    return db.transaction((tx) async {
      final rule = GstRule.of(await loadSettings(tx, companyId));
      final plan = planSentItemEdits(
        originalRawLines: originalRawLines,
        targetQtyByMergeKey: targetQtyByMergeKey,
        gst: rule,
      );
      if (plan.isEmpty) return (cancelKotNumber: null, addKotNumber: null);

      // The cover's open bill, locked while we change it.
      String? billId;
      for (final l in originalRawLines) {
        if (l.billId != null && l.billId!.isNotEmpty) {
          billId = l.billId;
          break;
        }
      }
      final bill = billId != null
          ? await tx.one(
              'SELECT id, status FROM bill_master WHERE id = :id AND company_id = :c FOR UPDATE',
              {'id': billId, 'c': companyId},
            )
          : await tx.one(
              "SELECT id, status FROM bill_master WHERE cover_id = :c AND status = 'open' LIMIT 1 FOR UPDATE",
              {'c': coverId},
            );
      if (bill == null) throw Exception('No open bill found for this cover.');
      if (bill['status'] != 'open') {
        throw Exception('This bill is already settled and cannot be edited.');
      }
      billId = bill['id'] as String;

      final cancelNo = plan.hasCancel ? await allocateKotNumber(tx, companyId) : null;
      final addNo = plan.hasAdd ? await allocateKotNumber(tx, companyId) : null;
      final clean = (cancelReason ?? '').trim().isEmpty ? 'Cancelled' : cancelReason!.trim();

      // Stock goes back for every cancelled quantity (from the saved quantities).
      final affected = <String, int>{
        for (final u in plan.updates) u.id: u.qty,
        for (final id in plan.deleteIds) id: 0,
      };
      for (final entry in affected.entries) {
        final row = await tx.one(
          'SELECT variant_id, qty FROM bill_item WHERE id = :id AND bill_id = :b',
          {'id': entry.key, 'b': billId},
        );
        if (row == null) continue;
        final removed = (row['qty'] as num).toDouble() - entry.value;
        await returnStock(
          tx,
          companyId: companyId,
          variantId: row['variant_id'] as String?,
          qty: removed,
          staffId: editedBy,
          note: 'Counter edit: items cancelled',
        );
      }

      for (final u in plan.updates) {
        final gross = _r2(u.qty * u.sample.rate);
        final tax = rule.taxOn(
          u.qty * u.sample.rate,
          u.sample.gstRate,
          taxable: u.sample.isTaxable,
        );
        await tx.exec(
          'UPDATE bill_item SET qty = :q, gross_amount = :g, cgst_amount = :c, '
          'sgst_amount = :s, net_amount = :n WHERE id = :id AND bill_id = :b',
          {'q': u.qty, 'g': gross, 'c': _r2(tax / 2), 's': _r2(tax / 2), 'n': _r2(rule.payable(gross, tax)), 'id': u.id, 'b': billId},
        );
      }

      if (cancelNo != null) {
        final kotId = newId();
        await db.save('kot_master', {
          'id': kotId,
          'company_id': companyId,
          'bill_id': billId,
          'table_session_id': sessionId,
          'cover_id': coverId,
          'kot_number': cancelNo,
          'status': 'pending',
          'kind': 'cancel',
          'cancel_reason': clean,
          'created_by': editedBy,
          'waiter_id': waiterId,
          'entered_by': editedBy,
        }, via: tx);
        for (final i in plan.cancelItems) {
          await db.save('kot_item', {
            'id': newId(),
            'kot_id': kotId,
            'bill_item_id': i.billItemId,
            'item_name_snapshot': i.itemName,
            'qty': i.qty,
            'notes': clean,
            'status': 'pending',
          }, via: tx);
        }
      }

      if (addNo != null) {
        final kotId = newId();
        await db.save('kot_master', {
          'id': kotId,
          'company_id': companyId,
          'bill_id': billId,
          'table_session_id': sessionId,
          'cover_id': coverId,
          'kot_number': addNo,
          'status': 'pending',
          'kind': 'order',
          'created_by': editedBy,
          'waiter_id': waiterId,
          'entered_by': editedBy,
        }, via: tx);
        for (final i in plan.addItems) {
          final kotItemId = newId();
          await db.save('kot_item', {
            'id': kotItemId,
            'kot_id': kotId,
            'bill_item_id': i.billItemId,
            'item_name_snapshot': i.itemName,
            'qty': i.qty,
            'status': 'pending',
          }, via: tx);
          final variant = (await tx.one(
            'SELECT variant_id FROM bill_item WHERE id = :id',
            {'id': i.billItemId},
          ))?['variant_id'] as String?;
          await deductStock(
            tx,
            companyId: companyId,
            kotItemId: kotItemId,
            variantId: variant,
            qty: i.qty.toDouble(),
            staffId: editedBy,
          );
        }
      }

      for (final id in plan.deleteIds) {
        await tx.exec('DELETE FROM bill_item WHERE id = :id AND bill_id = :b', {'id': id, 'b': billId});
      }

      final emptied = plan.updates.isEmpty && plan.addItems.isEmpty && plan.subtotal <= 0;
      await db.updateWhere('bill_master', {
        'subtotal': plan.subtotal,
        'taxable_amount': plan.taxableAmount,
        'cgst_amount': plan.cgst,
        'sgst_amount': plan.sgst,
        'discount_amount': 0,
        'discount_type': null,
        'discount_value': null,
        'net_sales': null,
        'round_off': 0,
        'total_amount': _r2(plan.total),
        'is_printed': false,
        if (emptied) 'status': 'cancelled',
      }, 'id = :id', {'id': billId}, via: tx);

      if (emptied) {
        await tx.exec("UPDATE table_cover SET status = 'billed' WHERE id = :c", {'c': coverId});
        await tx.exec(
          "UPDATE table_session SET status = 'billed', closed_at = :n WHERE id = :s "
          "AND NOT EXISTS (SELECT 1 FROM table_cover WHERE table_session_id = :s AND status = 'active')",
          {'n': DateTime.now().toUtc(), 's': sessionId},
        );
      }

      return (cancelKotNumber: cancelNo, addKotNumber: addNo);
    });
  }
}
