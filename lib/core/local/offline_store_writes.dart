part of 'offline_store.dart';

double _r2(double v) => double.parse(v.toStringAsFixed(2));

mixin OfflineStoreWrites on OfflineStoreBase {
  Future<Map<String, dynamic>?> _findOpenSessionForTable(
    OfflineSqlRunner tx,
    String cid,
    String tableId,
  ) async {
    final direct = await tx.one(
      "SELECT * FROM table_session WHERE company_id = :c AND table_id = :t AND status = 'open' LIMIT 1",
      {'c': cid, 't': tableId},
    );
    if (direct != null) return direct;
    final merged = await tx.rows(
      "SELECT * FROM table_session WHERE company_id = :c AND status = 'open' AND merged_table_ids IS NOT NULL",
      {'c': cid},
    );
    for (final s in merged) {
      if (parseMergedTableIds(s['merged_table_ids']).contains(tableId)) {
        return s;
      }
    }
    return null;
  }

  Future<({String sessionId, String coverId, String? kotNumber})>
  saveOrderWithKotOffline({
    required String cid,
    required String tableId,
    required String openedBy,
    required List<dynamic> cart,
    String? coverId,
    String? waiterId,
    String? waiterName,
    String? enteredBy,
    int pax = 1,
    String? tableName,
    OnlineSeriesAllocator? onlineCommon,
  }) => db.transaction((tx) async {
    final mutations = <SyncMutation>[];
    final now = DateTime.now().toUtc().toIso8601String();

    var sessionRow = await _findOpenSessionForTable(tx, cid, tableId);
    String sessionId;
    if (sessionRow == null) {
      sessionId = newId();
      final sData = {
        'id': sessionId,
        'company_id': cid,
        'table_id': tableId,
        'opened_by': openedBy,
        'status': 'open',
        'waiter_id': waiterId,
        'waiter_name': waiterName,
        'opened_at': now,
        'total_pax': pax < 1 ? 1 : pax,
      };
      await db.save('table_session', sData, via: tx);
      mutations.add(SyncMutation.upsert(table: 'table_session', data: sData));
    } else {
      sessionId = sessionRow['id'] as String;
    }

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
        final cData = {
          'id': effectiveCoverId,
          'table_session_id': sessionId,
          'company_id': cid,
          'cover_number': 1,
          'pax': pax < 1 ? 1 : pax,
          'status': 'active',
          'created_at': now,
        };
        await db.save('table_cover', cData, via: tx);
        mutations.add(SyncMutation.upsert(table: 'table_cover', data: cData));
      }
    }

    final gst = GstRule.of(await loadSettings(tx, cid));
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

    final existingBill = await tx.one(
      'SELECT * FROM bill_master '
      "WHERE table_session_id = :s AND cover_id = :c AND status = 'open' LIMIT 1",
      {'s': sessionId, 'c': effectiveCoverId},
    );
    String billId;
    if (existingBill != null) {
      billId = existingBill['id'] as String;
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
      final updatedBill = {
        ...existingBill,
        'subtotal': sub,
        'taxable_amount': gst.taxableValue(sub, cgst + sgst),
        'cgst_amount': cgst,
        'sgst_amount': sgst,
        'discount_amount': 0.0,
        'discount_type': null,
        'discount_value': null,
        'net_sales': null,
        'round_off': 0.0,
        'total_amount': gst.payable(sub, cgst + sgst),
        'is_printed': false,
      };
      await db.save('bill_master', updatedBill, via: tx, upsert: true);
      mutations.add(SyncMutation.upsert(table: 'bill_master', data: updatedBill));
    } else {
      billId = newId();
      final newBill = {
        'id': billId,
        'company_id': cid,
        'billed_by': openedBy,
        'table_session_id': sessionId,
        'cover_id': effectiveCoverId,
        'table_id': tableId,
        'table_name': tableName,
        'pax': pax < 1 ? 1 : pax,
        'bill_number': draftBillNumber(billId),
        'bill_type': 'dine_in',
        'subtotal': subtotal,
        'discount_amount': 0.0,
        'taxable_amount': gst.taxableValue(subtotal, totalCgst + totalSgst),
        'cgst_amount': totalCgst,
        'sgst_amount': totalSgst,
        'igst_amount': 0.0,
        'round_off': 0.0,
        'total_amount': gst.payable(subtotal, totalCgst + totalSgst),
        'payment_mode': 'cash',
        'status': 'open',
        'is_printed': false,
        'print_count': 0,
        'bill_date': now,
        'created_at': now,
        'waiter_id': waiterId,
        'waiter_name': waiterName,
      };
      await db.save('bill_master', newBill, via: tx);
      mutations.add(SyncMutation.upsert(table: 'bill_master', data: newBill));
    }

    await stampMenuTimings(tx, cid, lines);
    for (final line in lines) {
      line['bill_id'] = billId;
      final cleanLine = Map<String, dynamic>.of(line)..remove('_cart_qty');
      await db.save('bill_item', cleanLine, via: tx);
      mutations.add(SyncMutation.upsert(table: 'bill_item', data: cleanLine));
    }

    final kotNumber = await allocateKotNumber(
      tx,
      cid,
      onlineCommon: onlineCommon,
    );
    final kotId = newId();
    final kotRow = {
      'id': kotId,
      'company_id': cid,
      'bill_id': billId,
      'table_session_id': sessionId,
      'cover_id': effectiveCoverId,
      'kot_number': kotNumber,
      'status': 'pending',
      'kind': 'order',
      'is_printed': false,
      'created_by': openedBy,
      'waiter_id': waiterId,
      'entered_by': enteredBy ?? openedBy,
      'created_at': now,
    };
    await db.save('kot_master', kotRow, via: tx);
    mutations.add(SyncMutation.upsert(table: 'kot_master', data: kotRow));

    for (final line in lines) {
      final kotItemId = newId();
      final kiRow = {
        'id': kotItemId,
        'kot_id': kotId,
        'bill_item_id': line['id'],
        'item_name_snapshot': line['item_name_snapshot'],
        'qty': line['_cart_qty'],
        'notes': line['notes'],
        'status': 'pending',
      };
      await db.save('kot_item', kiRow, via: tx);
      mutations.add(SyncMutation.upsert(table: 'kot_item', data: kiRow));
      await recordStockMovements(
        tx,
        mutations,
        cid: cid,
        kotItemId: kotItemId,
        variantId: line['variant_id'] as String?,
        qty: line['_cart_qty'] as double,
        movementType: 'consumed',
        note: 'auto KOT deduction',
        staffId: openedBy,
      );
    }

    final tableLabel = (tableName ?? '').trim().isEmpty ? 'Table' : tableName!.trim();
    await enqueue(
      tx,
      cid: cid,
      entityType: 'KOT',
      displayNumber: kotNumber,
      details: '$tableLabel · ${lines.length} item${lines.length == 1 ? '' : 's'}',
      operations: mutations,
    );
    return (sessionId: sessionId, coverId: effectiveCoverId, kotNumber: kotNumber);
  });

  Future<Map<String, dynamic>> createBillOffline({
    required String cid,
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
    OnlineSeriesAllocator? onlineCommon,
  }) => db.transaction((tx) async {
    final mutations = <SyncMutation>[];
    final billNo = await allocateBillNumber(
      tx,
      cid,
      billType: billType,
      onlineCommon: onlineCommon,
    );
    final now = DateTime.now().toUtc().toIso8601String();
    final gst = GstRule.of(await loadSettings(tx, cid));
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
        'discount_amount': bi['discount_item'] ?? 0.0,
        'hsn_code_snapshot': bi['hsn_code'],
        'gst_rate_snapshot': gstRate,
        'cgst_amount': cgst,
        'sgst_amount': sgst,
        'igst_amount': 0.0,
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
    final billRow = {
      'id': billId,
      'company_id': cid,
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
      'igst_amount': 0.0,
      'round_off': 0.0,
      'total_amount': totalAmount,
      'payment_mode': paymentMode.toLowerCase(),
      'status': 'paid',
      'bill_date': now,
      'created_at': now,
      'fy': billNo.fy,
      'business_date': billNo.businessDate,
      'waiter_id': waiterId,
      'waiter_name': waiterName,
    };
    await db.save('bill_master', billRow, via: tx);
    mutations.add(SyncMutation.upsert(table: 'bill_master', data: billRow));

    await stampMenuTimings(tx, cid, lines);
    for (final l in lines) {
      final row = {...l, 'bill_id': billId};
      await db.save('bill_item', row, via: tx);
      mutations.add(SyncMutation.upsert(table: 'bill_item', data: row));
    }

    if (tableSessionId != null) {
      final session = await tx.one(
        'SELECT * FROM table_session WHERE id = :s',
        {'s': tableSessionId},
      );
      if (session != null) {
        final updated = {...session, 'status': 'billed', 'closed_at': now};
        await db.save('table_session', updated, via: tx, upsert: true);
        mutations.add(SyncMutation.upsert(table: 'table_session', data: updated));
      }
    }

    await enqueue(
      tx,
      cid: cid,
      entityType: 'Bill',
      displayNumber: billNo.number,
      details: '$billType · ₹${totalAmount.toStringAsFixed(0)}',
      operations: mutations,
    );
    return (await tx.one('SELECT * FROM bill_master WHERE id = :id', {'id': billId}))!;
  });

  Future<({String billNumber, List<String> billIds})> settleOrPreBillCoversOffline({
    required String cid,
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
    OnlineSeriesAllocator? onlineCommon,
  }) async {
    if (covers.isEmpty) {
      throw Exception('Select at least one cover with items.');
    }

    return db.transaction((tx) async {
      final settings = await loadSettings(tx, cid);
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
      final mutations = <SyncMutation>[];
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
        "SELECT * FROM bill_master WHERE status = 'open' AND cover_id IN ({in})",
        coverIds,
        via: tx,
      );
      final billByCover = {for (final r in open) r['cover_id'] as String: r};

      final now = DateTime.now().toUtc().toIso8601String();
      final bizDate = businessDateFor(
        DateTime.now(),
        cutoffTime: settings.businessDayCutoff,
      );
      final fy = financialYearFor(bizDate);
      final bizStr = formatBusinessDate(bizDate);

      final billIds = <String>[];
      String? display;
      var grandTotal = 0.0;
      for (final group in groups) {
        Map<String, dynamic>? numberedRow;
        for (final c in group.covers) {
          final row = billByCover[c.cover.id];
          if (row == null) {
            throw Exception(
              'Bill already settled or not found for ${c.displayName}',
            );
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
          final allocated = await allocateBillNumber(
            tx,
            cid,
            onlineCommon: onlineCommon,
          );
          primaryNo = allocated.number;
          primaryId = first['id'] as String;
        }
        display ??= primaryNo;
        final settlementNo =
            group.isCombined && primaryNo.isNotEmpty ? primaryNo : null;
        grandTotal += group.total;

        for (final share in group.coverShares) {
          final row = billByCover[share.cover.cover.id];
          if (row == null) {
            throw Exception(
              'Bill already settled or not found for ${share.cover.displayName}',
            );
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
          final updated = {
            ...row,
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
            'print_count': ((row['print_count'] as num?)?.toInt() ?? 0) + 1,
            'table_id': tableId,
            'table_name': tableName,
            'pax': group.isCombined ? group.pax : share.cover.cover.pax,
            'cover_count': group.isCombined ? group.covers.length : 1,
            if (settlementNo != null) 'settlement_no': settlementNo,
            if (waiterId != null) 'waiter_id': waiterId,
            if (waiterName != null) 'waiter_name': waiterName,
            'fy': fy,
            'business_date': bizStr,
          };
          await db.save('bill_master', updated, via: tx, upsert: true);
          mutations.add(SyncMutation.upsert(table: 'bill_master', data: updated));

          if (!printOnly && group.isCombined) {
            final existingBc = await tx.one(
              'SELECT id FROM bill_cover WHERE bill_id = :b AND cover_id = :c',
              {'b': primaryId, 'c': share.cover.cover.id},
            );
            final bcRow = {
              'id': (existingBc?['id'] as String?) ?? newId(),
              'bill_id': primaryId,
              'cover_id': share.cover.cover.id,
              'cover_number': share.cover.cover.coverNumber,
              'pax': share.cover.cover.pax < 1 ? 1 : share.cover.cover.pax,
              'cover_subtotal': share.subtotal,
              'created_at': now,
            };
            await db.save('bill_cover', bcRow, via: tx, upsert: true);
            mutations.add(SyncMutation.upsert(table: 'bill_cover', data: bcRow));
          }
        }
      }

      if (!printOnly) {
        for (final id in coverIds) {
          final cov = await tx.one('SELECT * FROM table_cover WHERE id = :id', {'id': id});
          if (cov != null) {
            final updatedCov = {...cov, 'status': 'billed'};
            await db.save('table_cover', updatedCov, via: tx, upsert: true);
            mutations.add(SyncMutation.upsert(table: 'table_cover', data: updatedCov));
          }
        }
        final activeLeft = await tx.one(
          "SELECT 1 AS x FROM table_cover WHERE table_session_id = :s AND status = 'active' LIMIT 1",
          {'s': sessionId},
        );
        if (activeLeft == null) {
          final sess = await tx.one(
            'SELECT * FROM table_session WHERE id = :s',
            {'s': sessionId},
          );
          if (sess != null) {
            final updatedSess = {...sess, 'status': 'billed', 'closed_at': now};
            await db.save('table_session', updatedSess, via: tx, upsert: true);
            mutations.add(SyncMutation.upsert(table: 'table_session', data: updatedSess));
          }
        }
      }

      await enqueue(
        tx,
        cid: cid,
        entityType: printOnly ? 'Pre-bill' : 'Bill',
        displayNumber: display ?? '',
        details: '$tableName · ₹${grandTotal.toStringAsFixed(0)}',
        operations: mutations,
      );
      return (billNumber: display ?? '', billIds: billIds);
    });
  }

  Future<({String? cancelKotNumber, String? addKotNumber})>
  saveSentItemEditsOffline({
    required String cid,
    required String sessionId,
    required String coverId,
    required String editedBy,
    required List<CoverLine> originalRawLines,
    required Map<String, int> targetQtyByMergeKey,
    String? cancelReason,
    String? waiterId,
    OnlineSeriesAllocator? onlineCommon,
  }) async {
    return db.transaction((tx) async {
      final rule = GstRule.of(await loadSettings(tx, cid));
      final plan = planSentItemEdits(
        originalRawLines: originalRawLines,
        targetQtyByMergeKey: targetQtyByMergeKey,
        gst: rule,
      );
      if (plan.isEmpty) return (cancelKotNumber: null, addKotNumber: null);

      final mutations = <SyncMutation>[];
      final now = DateTime.now().toUtc().toIso8601String();
      String? billId;
      for (final l in originalRawLines) {
        if (l.billId != null && l.billId!.isNotEmpty) {
          billId = l.billId;
          break;
        }
      }
      final bill = billId != null
          ? await tx.one(
              'SELECT * FROM bill_master WHERE id = :id AND company_id = :c',
              {'id': billId, 'c': cid},
            )
          : await tx.one(
              "SELECT * FROM bill_master WHERE cover_id = :c AND status = 'open' LIMIT 1",
              {'c': coverId},
            );
      if (bill == null) throw Exception('No open bill found for this cover.');
      if (bill['status'] != 'open') {
        throw Exception('This bill is already settled and cannot be edited.');
      }
      billId = bill['id'] as String;

      final cancelNo = plan.hasCancel
          ? await allocateKotNumber(tx, cid, onlineCommon: onlineCommon)
          : null;
      final addNo = plan.hasAdd
          ? await allocateKotNumber(tx, cid, onlineCommon: onlineCommon)
          : null;
      final clean = (cancelReason ?? '').trim().isEmpty
          ? 'Cancelled'
          : cancelReason!.trim();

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
        await recordStockMovements(
          tx,
          mutations,
          cid: cid,
          variantId: row['variant_id'] as String?,
          qty: removed,
          movementType: 'void_reversal',
          note: 'Counter edit: items cancelled',
          staffId: editedBy,
        );
      }

      for (final u in plan.updates) {
        final existing = await tx.one(
          'SELECT * FROM bill_item WHERE id = :id AND bill_id = :b',
          {'id': u.id, 'b': billId},
        );
        if (existing == null) continue;
        final gross = _r2(u.qty * u.sample.rate);
        final tax = rule.taxOn(
          u.qty * u.sample.rate,
          u.sample.gstRate,
          taxable: u.sample.isTaxable,
        );
        final updatedItem = {
          ...existing,
          'qty': u.qty,
          'gross_amount': gross,
          'cgst_amount': _r2(tax / 2),
          'sgst_amount': _r2(tax / 2),
          'net_amount': _r2(rule.payable(gross, tax)),
        };
        await db.save('bill_item', updatedItem, via: tx, upsert: true);
        mutations.add(SyncMutation.upsert(table: 'bill_item', data: updatedItem));
      }

      if (cancelNo != null) {
        final kotId = newId();
        final kotRow = {
          'id': kotId,
          'company_id': cid,
          'bill_id': billId,
          'table_session_id': sessionId,
          'cover_id': coverId,
          'kot_number': cancelNo,
          'status': 'pending',
          'kind': 'cancel',
          'cancel_reason': clean,
          'is_printed': false,
          'created_by': editedBy,
          'waiter_id': waiterId,
          'entered_by': editedBy,
          'created_at': now,
        };
        await db.save('kot_master', kotRow, via: tx);
        mutations.add(SyncMutation.upsert(table: 'kot_master', data: kotRow));
        for (final i in plan.cancelItems) {
          final kiRow = {
            'id': newId(),
            'kot_id': kotId,
            'bill_item_id': i.billItemId,
            'item_name_snapshot': i.itemName,
            'qty': i.qty,
            'notes': clean,
            'status': 'pending',
          };
          await db.save('kot_item', kiRow, via: tx);
          mutations.add(SyncMutation.upsert(table: 'kot_item', data: kiRow));
        }
      }

      if (addNo != null) {
        final kotId = newId();
        final kotRow = {
          'id': kotId,
          'company_id': cid,
          'bill_id': billId,
          'table_session_id': sessionId,
          'cover_id': coverId,
          'kot_number': addNo,
          'status': 'pending',
          'kind': 'order',
          'is_printed': false,
          'created_by': editedBy,
          'waiter_id': waiterId,
          'entered_by': editedBy,
          'created_at': now,
        };
        await db.save('kot_master', kotRow, via: tx);
        mutations.add(SyncMutation.upsert(table: 'kot_master', data: kotRow));
        for (final i in plan.addItems) {
          final kotItemId = newId();
          final kiRow = {
            'id': kotItemId,
            'kot_id': kotId,
            'bill_item_id': i.billItemId,
            'item_name_snapshot': i.itemName,
            'qty': i.qty,
            'status': 'pending',
          };
          await db.save('kot_item', kiRow, via: tx);
          mutations.add(SyncMutation.upsert(table: 'kot_item', data: kiRow));
          final variant = (await tx.one(
            'SELECT variant_id FROM bill_item WHERE id = :id',
            {'id': i.billItemId},
          ))?['variant_id'] as String?;
          await recordStockMovements(
            tx,
            mutations,
            cid: cid,
            kotItemId: kotItemId,
            variantId: variant,
            qty: i.qty.toDouble(),
            movementType: 'consumed',
            note: 'auto KOT deduction',
            staffId: editedBy,
          );
        }
      }

      for (final id in plan.deleteIds) {
        await tx.exec(
          'DELETE FROM bill_item WHERE id = :id AND bill_id = :b',
          {'id': id, 'b': billId},
        );
        mutations.add(SyncMutation.deleteById(table: 'bill_item', id: id));
      }

      final emptied = plan.updates.isEmpty && plan.addItems.isEmpty && plan.subtotal <= 0;
      final updatedBill = {
        ...bill,
        'subtotal': plan.subtotal,
        'taxable_amount': plan.taxableAmount,
        'cgst_amount': plan.cgst,
        'sgst_amount': plan.sgst,
        'discount_amount': 0.0,
        'discount_type': null,
        'discount_value': null,
        'net_sales': null,
        'round_off': 0.0,
        'total_amount': _r2(plan.total),
        'is_printed': false,
        if (emptied) 'status': 'cancelled',
      };
      await db.save('bill_master', updatedBill, via: tx, upsert: true);
      mutations.add(SyncMutation.upsert(table: 'bill_master', data: updatedBill));

      if (emptied) {
        final cov = await tx.one('SELECT * FROM table_cover WHERE id = :c', {'c': coverId});
        if (cov != null) {
          final updatedCov = {...cov, 'status': 'billed'};
          await db.save('table_cover', updatedCov, via: tx, upsert: true);
          mutations.add(SyncMutation.upsert(table: 'table_cover', data: updatedCov));
        }
        final activeLeft = await tx.one(
          "SELECT 1 AS x FROM table_cover WHERE table_session_id = :s AND status = 'active' LIMIT 1",
          {'s': sessionId},
        );
        if (activeLeft == null) {
          final sess = await tx.one('SELECT * FROM table_session WHERE id = :s', {'s': sessionId});
          if (sess != null) {
            final updatedSess = {...sess, 'status': 'billed', 'closed_at': now};
            await db.save('table_session', updatedSess, via: tx, upsert: true);
            mutations.add(SyncMutation.upsert(table: 'table_session', data: updatedSess));
          }
        }
      }

      await enqueue(
        tx,
        cid: cid,
        entityType: cancelNo != null ? 'Cancel KOT' : 'KOT',
        displayNumber: cancelNo ?? addNo ?? (bill['bill_number'] as String? ?? ''),
        details: 'Edit sent items',
        operations: mutations,
      );
      return (cancelKotNumber: cancelNo, addKotNumber: addNo);
    });
  }

  // ─── Simple Transaction Mutations ──────────────────────────────────────────

  Future<void> reprintBillOffline(String billId) => db.transaction((tx) async {
    final row = await tx.one('SELECT * FROM bill_master WHERE id = :id', {'id': billId});
    if (row == null) return;
    final updated = {
      ...row,
      'is_printed': true,
      'printed_at': DateTime.now().toUtc().toIso8601String(),
      'print_count': ((row['print_count'] as num?)?.toInt() ?? 0) + 1,
    };
    await db.save('bill_master', updated, via: tx, upsert: true);
    await enqueue(
      tx,
      cid: (row['company_id'] as String?) ?? companyId,
      entityType: 'Reprint',
      displayNumber: (row['bill_number'] as String?) ?? '',
      details: 'Bill reprinted',
      operations: [SyncMutation.upsert(table: 'bill_master', data: updated)],
    );
  });

  Future<void> cancelBillOffline({
    required String billId,
    String? reason,
  }) => db.transaction((tx) async {
    final row = await tx.one('SELECT * FROM bill_master WHERE id = :id', {'id': billId});
    if (row == null) return;
    final updated = {
      ...row,
      'status': 'cancelled',
      if (reason != null && reason.isNotEmpty) 'notes': 'Cancelled: $reason',
    };
    await db.save('bill_master', updated, via: tx, upsert: true);
    await enqueue(
      tx,
      cid: (row['company_id'] as String?) ?? companyId,
      entityType: 'Cancel bill',
      displayNumber: (row['bill_number'] as String?) ?? '',
      details: reason?.trim().isNotEmpty == true ? reason!.trim() : 'Cancelled',
      operations: [SyncMutation.upsert(table: 'bill_master', data: updated)],
    );
  });

  Future<void> updateBillOffline({
    required String billId,
    required List<Map<String, dynamic>> items,
    List<String> removedItemIds = const [],
    double discountAmount = 0,
  }) => db.transaction((tx) async {
    final mutations = <SyncMutation>[];
    final bill = await tx.one('SELECT * FROM bill_master WHERE id = :id', {'id': billId});
    if (bill == null) return;

    for (final id in removedItemIds) {
      await tx.exec('DELETE FROM bill_item WHERE id = :id', {'id': id});
      mutations.add(SyncMutation.deleteById(table: 'bill_item', id: id));
    }
    final rule = GstRule.of(
      await loadSettings(tx, bill['company_id'] as String? ?? companyId),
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
      final existing = await tx.one('SELECT * FROM bill_item WHERE id = :id', {'id': it['id']});
      if (existing != null) {
        final updated = {
          ...existing,
          'qty': qty,
          'gross_amount': line,
          'cgst_amount': tax / 2,
          'sgst_amount': tax / 2,
          'net_amount': rule.payable(line, tax),
        };
        await db.save('bill_item', updated, via: tx, upsert: true);
        mutations.add(SyncMutation.upsert(table: 'bill_item', data: updated));
      }
    }
    final netSales = subtotal - discountAmount;
    final paidShare = subtotal > 0 ? (netSales / subtotal).clamp(0, 1) : 0;
    cgst = _r2(cgst * paidShare);
    sgst = _r2(sgst * paidShare);
    final total = rule.payable(netSales, cgst + sgst);
    final updatedBill = {
      ...bill,
      'subtotal': subtotal,
      'taxable_amount': _r2(rule.taxableValue(netSales, cgst + sgst)),
      'cgst_amount': cgst,
      'sgst_amount': sgst,
      'discount_amount': discountAmount,
      'total_amount': total < 0 ? 0.0 : total,
    };
    await db.save('bill_master', updatedBill, via: tx, upsert: true);
    mutations.add(SyncMutation.upsert(table: 'bill_master', data: updatedBill));

    await enqueue(
      tx,
      cid: (bill['company_id'] as String?) ?? companyId,
      entityType: 'Bill edit',
      displayNumber: (bill['bill_number'] as String?) ?? '',
      details: '₹${(updatedBill['total_amount'] as num).toStringAsFixed(0)}',
      operations: mutations,
    );
  });

  Future<void> checkoutTableOffline({
    required String tableId,
    required String paymentMode,
    double discountPercent = 0,
    OnlineSeriesAllocator? onlineCommon,
  }) => db.transaction((tx) async {
    final session = await tx.one(
      "SELECT * FROM table_session WHERE table_id = :t AND status = 'open' LIMIT 1",
      {'t': tableId},
    );
    if (session == null) throw Exception('No open order found for this table');
    final bill = await tx.one(
      "SELECT * FROM bill_master WHERE table_session_id = :s AND status = 'open' LIMIT 1",
      {'s': session['id']},
    );
    if (bill == null) throw Exception('No open bill found for this table');
    final raw = (bill['total_amount'] as num?)?.toDouble() ?? 0.0;
    final discount = raw * (discountPercent / 100);
    final now = DateTime.now().toUtc().toIso8601String();
    final cid = (bill['company_id'] as String?) ?? companyId;
    final billNo = isDraftBillNumber(bill['bill_number'] as String?)
        ? await allocateBillNumber(tx, cid, onlineCommon: onlineCommon)
        : null;
    final updatedBill = {
      ...bill,
      'status': 'paid',
      'payment_mode': paymentMode.toLowerCase(),
      'discount_amount': discount,
      'total_amount': raw - discount,
      'bill_date': now,
      if (billNo != null) 'bill_number': billNo.number,
      if (billNo != null) 'fy': billNo.fy,
      if (billNo != null) 'business_date': billNo.businessDate,
    };
    final updatedSession = {...session, 'status': 'billed', 'closed_at': now};
    await db.save('bill_master', updatedBill, via: tx, upsert: true);
    await db.save('table_session', updatedSession, via: tx, upsert: true);
    await enqueue(
      tx,
      cid: cid,
      entityType: 'Bill',
      displayNumber: (updatedBill['bill_number'] as String?) ?? '',
      details: 'Table checkout · ₹${(raw - discount).toStringAsFixed(0)}',
      operations: [
        SyncMutation.upsert(table: 'bill_master', data: updatedBill),
        SyncMutation.upsert(table: 'table_session', data: updatedSession),
      ],
    );
  });

  Future<void> checkoutCoverOffline({
    required String coverId,
    required String sessionId,
    String paymentMode = 'cash',
    double discountPercent = 0,
    OnlineSeriesAllocator? onlineCommon,
  }) => db.transaction((tx) async {
    final bill = await tx.one(
      "SELECT * FROM bill_master WHERE cover_id = :c AND status = 'open' LIMIT 1",
      {'c': coverId},
    );
    if (bill == null) throw Exception('No open bill for this cover');
    final raw = (bill['total_amount'] as num?)?.toDouble() ?? 0.0;
    final discount = raw * (discountPercent / 100);
    final now = DateTime.now().toUtc().toIso8601String();
    final cid = (bill['company_id'] as String?) ?? companyId;
    final billNo = isDraftBillNumber(bill['bill_number'] as String?)
        ? await allocateBillNumber(tx, cid, onlineCommon: onlineCommon)
        : null;
    final mutations = <SyncMutation>[];
    final updatedBill = {
      ...bill,
      'status': 'paid',
      'payment_mode': paymentMode.toLowerCase(),
      'discount_amount': discount,
      'total_amount': raw - discount,
      'bill_date': now,
      if (billNo != null) 'bill_number': billNo.number,
      if (billNo != null) 'fy': billNo.fy,
      if (billNo != null) 'business_date': billNo.businessDate,
    };
    await db.save('bill_master', updatedBill, via: tx, upsert: true);
    mutations.add(SyncMutation.upsert(table: 'bill_master', data: updatedBill));

    final cov = await tx.one('SELECT * FROM table_cover WHERE id = :c', {'c': coverId});
    if (cov != null) {
      final updatedCov = {...cov, 'status': 'billed'};
      await db.save('table_cover', updatedCov, via: tx, upsert: true);
      mutations.add(SyncMutation.upsert(table: 'table_cover', data: updatedCov));
    }

    final activeLeft = await tx.one(
      "SELECT 1 AS x FROM table_cover WHERE table_session_id = :s AND status = 'active' LIMIT 1",
      {'s': sessionId},
    );
    if (activeLeft == null) {
      final sess = await tx.one('SELECT * FROM table_session WHERE id = :s', {'s': sessionId});
      if (sess != null) {
        final updatedSess = {...sess, 'status': 'billed', 'closed_at': now};
        await db.save('table_session', updatedSess, via: tx, upsert: true);
        mutations.add(SyncMutation.upsert(table: 'table_session', data: updatedSess));
      }
    }

    await enqueue(
      tx,
      cid: cid,
      entityType: 'Bill',
      displayNumber: (updatedBill['bill_number'] as String?) ?? '',
      details: 'Cover checkout · ₹${(raw - discount).toStringAsFixed(0)}',
      operations: mutations,
    );
  });

  Future<Map<String, dynamic>> createCoverOffline({
    required String sessionId,
    required String cid,
    required int coverNumber,
    String? label,
    int pax = 1,
  }) => db.transaction((tx) async {
    final existing = await tx.one(
      'SELECT * FROM table_cover WHERE table_session_id = :s AND cover_number = :n LIMIT 1',
      {'s': sessionId, 'n': coverNumber},
    );
    if (existing != null) return existing;
    final row = {
      'id': newId(),
      'table_session_id': sessionId,
      'company_id': cid,
      'cover_number': coverNumber,
      'label': label,
      'pax': pax < 1 ? 1 : pax,
      'status': 'active',
      'created_at': DateTime.now().toUtc().toIso8601String(),
    };
    await db.save('table_cover', row, via: tx);
    await enqueue(
      tx,
      cid: cid,
      entityType: 'Cover',
      displayNumber: 'Cover $coverNumber',
      details: 'Opened cover',
      operations: [SyncMutation.upsert(table: 'table_cover', data: row)],
    );
    return (await tx.one('SELECT * FROM table_cover WHERE id = :id', {'id': row['id']}))!;
  });

  Future<void> deleteCoverOffline(String coverId) => db.transaction((tx) async {
    final cov = await tx.one('SELECT * FROM table_cover WHERE id = :id', {'id': coverId});
    await tx.exec('DELETE FROM table_cover WHERE id = :id', {'id': coverId});
    if (cov != null) {
      await enqueue(
        tx,
        cid: (cov['company_id'] as String?) ?? companyId,
        entityType: 'Cover',
        displayNumber: 'Cover ${cov['cover_number']}',
        details: 'Removed empty cover',
        operations: [SyncMutation.deleteById(table: 'table_cover', id: coverId)],
      );
    }
  });

  Future<void> updateCoverStatusOffline(String coverId, String status) =>
      db.transaction((tx) async {
        final cov = await tx.one('SELECT * FROM table_cover WHERE id = :id', {'id': coverId});
        if (cov == null) return;
        final updated = {...cov, 'status': status};
        await db.save('table_cover', updated, via: tx, upsert: true);
        await enqueue(
          tx,
          cid: (cov['company_id'] as String?) ?? companyId,
          entityType: 'Cover',
          displayNumber: 'Cover ${cov['cover_number']}',
          details: 'Status → $status',
          operations: [SyncMutation.upsert(table: 'table_cover', data: updated)],
        );
      });

  Future<void> updateCoverPaxOffline(String coverId, int pax) =>
      db.transaction((tx) async {
        final cov = await tx.one('SELECT * FROM table_cover WHERE id = :id', {'id': coverId});
        if (cov == null) return;
        final updated = {...cov, 'pax': pax < 1 ? 1 : pax};
        await db.save('table_cover', updated, via: tx, upsert: true);
        await enqueue(
          tx,
          cid: (cov['company_id'] as String?) ?? companyId,
          entityType: 'Cover',
          displayNumber: 'Cover ${cov['cover_number']}',
          details: 'Guests → ${updated['pax']}',
          operations: [SyncMutation.upsert(table: 'table_cover', data: updated)],
        );
      });

  Future<Map<String, dynamic>> createOrderOffline({
    required String cid,
    String? tableId,
    String? openedBy,
  }) async {
    if (tableId == null || openedBy == null) {
      throw Exception('A table and a user are needed to open an order.');
    }
    return db.transaction((tx) async {
      final existing = await _findOpenSessionForTable(tx, cid, tableId);
      if (existing != null) return existing;
      final row = {
        'id': newId(),
        'company_id': cid,
        'table_id': tableId,
        'opened_by': openedBy,
        'status': 'open',
        'opened_at': DateTime.now().toUtc().toIso8601String(),
      };
      await db.save('table_session', row, via: tx);
      await enqueue(
        tx,
        cid: cid,
        entityType: 'Order',
        displayNumber: 'Table session',
        details: 'Opened table',
        operations: [SyncMutation.upsert(table: 'table_session', data: row)],
      );
      return (await tx.one('SELECT * FROM table_session WHERE id = :id', {'id': row['id']}))!;
    });
  }

  Future<void> updateKotStatusOffline(String kotId, String status) =>
      db.transaction((tx) async {
        final kot = await tx.one('SELECT * FROM kot_master WHERE id = :id', {'id': kotId});
        if (kot == null) return;
        final updated = {...kot, 'status': status};
        await db.save('kot_master', updated, via: tx, upsert: true);
        await enqueue(
          tx,
          cid: (kot['company_id'] as String?) ?? companyId,
          entityType: 'KOT',
          displayNumber: (kot['kot_number'] as String?) ?? '',
          details: 'Kitchen status → $status',
          operations: [SyncMutation.upsert(table: 'kot_master', data: updated)],
        );
      });

  Future<void> updateKotItemStatusOffline(String kotItemId, String status) =>
      db.transaction((tx) async {
        final ki = await tx.one('SELECT * FROM kot_item WHERE id = :id', {'id': kotItemId});
        if (ki == null) return;
        final mutations = <SyncMutation>[];
        final updated = {...ki, 'status': status};
        await db.save('kot_item', updated, via: tx, upsert: true);
        mutations.add(SyncMutation.upsert(table: 'kot_item', data: updated));

        final kot = await tx.one(
          'SELECT kot_number, company_id, created_by FROM kot_master WHERE id = :id',
          {'id': ki['kot_id']},
        );
        if (status == 'cancelled' && ki['status'] != 'cancelled') {
          final bi = await tx.one(
            'SELECT variant_id FROM bill_item WHERE id = :id',
            {'id': ki['bill_item_id']},
          );
          await recordStockMovements(
            tx,
            mutations,
            cid: (kot?['company_id'] as String?) ?? companyId,
            variantId: bi?['variant_id'] as String?,
            qty: (ki['qty'] as num).toDouble(),
            movementType: 'void_reversal',
            note: 'KOT void reversal',
            staffId: kot?['created_by'] as String?,
          );
        }
        await enqueue(
          tx,
          cid: (kot?['company_id'] as String?) ?? companyId,
          entityType: 'KOT',
          displayNumber: (kot?['kot_number'] as String?) ?? '',
          details: 'Kitchen item → $status',
          operations: mutations,
        );
      });

  Future<void> markKotSeenOffline(String kotId) => db.transaction((tx) async {
    final kot = await tx.one('SELECT * FROM kot_master WHERE id = :id', {'id': kotId});
    if (kot == null || kot['seen_at'] != null) return;
    final updated = {...kot, 'seen_at': DateTime.now().toUtc().toIso8601String()};
    await db.save('kot_master', updated, via: tx, upsert: true);
    await enqueue(
      tx,
      cid: (kot['company_id'] as String?) ?? companyId,
      entityType: 'KOT',
      displayNumber: (kot['kot_number'] as String?) ?? '',
      details: 'Kitchen acknowledged',
      operations: [SyncMutation.upsert(table: 'kot_master', data: updated)],
    );
  });

  Future<void> submitStockAdjustmentOffline({
    required String cid,
    required String rawMaterialId,
    required double qty,
    String movementType = 'adjustment',
    double? unitCost,
    String? note,
    String? shiftLabel,
    String? staffId,
  }) => db.transaction((tx) async {
    final row = {
      'id': newId(),
      'company_id': cid,
      'raw_material_id': rawMaterialId,
      'movement_type': movementType,
      'qty': qty,
      'unit_cost': unitCost,
      'note': note,
      'shift_label': shiftLabel,
      'staff_id': staffId,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    };
    await db.save('stock_ledger', row, via: tx);
    await enqueue(
      tx,
      cid: cid,
      entityType: 'Stock',
      displayNumber: movementType,
      details: 'Qty ${qty >= 0 ? '+$qty' : '$qty'}',
      operations: [SyncMutation.upsert(table: 'stock_ledger', data: row)],
    );
  });

  Future<void> saveSessionItemClosureOffline(Map<String, dynamic> data) =>
      db.transaction((tx) async {
        final cid = (data['company_id'] as String?) ?? companyId;
        final rawVar = (data['variant_id'] as String?)?.trim();
        final variantId = (rawVar == null || rawVar.isEmpty) ? null : rawVar;
        final existing = await tx.one(
          variantId == null
              ? 'SELECT id FROM item_session_closure '
                    'WHERE company_id = :c AND item_id = :i '
                    "AND (variant_id IS NULL OR variant_id = '') "
                    'AND menu_session_id = :s AND business_date = :d '
                    'LIMIT 1'
              : 'SELECT id FROM item_session_closure '
                    'WHERE company_id = :c AND item_id = :i AND variant_id = :v '
                    'AND menu_session_id = :s AND business_date = :d '
                    'LIMIT 1',
          {
            'c': cid,
            'i': data['item_id'],
            if (variantId != null) 'v': variantId,
            's': data['menu_session_id'],
            'd': data['business_date'],
          },
        );
        final now = DateTime.now().toUtc().toIso8601String();
        final isClosed = data['is_closed'] == true || data['is_closed'] == 1;
        final row = <String, dynamic>{
          ...data,
          'id': (existing?['id'] as String?) ?? (data['id'] as String?) ?? newId(),
          'company_id': cid,
          'variant_id': variantId,
          'is_closed': isClosed ? 1 : 0,
          'closed_at': (data['closed_at'] as String?) ?? now,
          'updated_at': now,
        };
        await db.save('item_session_closure', row, via: tx, upsert: true);
        await enqueue(
          tx,
          cid: cid,
          entityType: 'MenuClosure',
          displayNumber: (data['business_date'] as String?) ?? '',
          details: isClosed ? 'Closed item for session' : 'Reopened item for session',
          operations: [SyncMutation.upsert(table: 'item_session_closure', data: row)],
        );
      });

  Future<void> reopenAllSessionItemsOffline({
    required String cid,
    required String menuSessionId,
    required String businessDate,
    String? reopenedByName,
  }) => db.transaction((tx) async {
    final rows = await tx.rows(
      'SELECT * FROM item_session_closure '
      'WHERE company_id = :c AND menu_session_id = :s AND business_date = :d AND is_closed = 1',
      {'c': cid, 's': menuSessionId, 'd': businessDate},
    );
    if (rows.isEmpty) return;
    final now = DateTime.now().toUtc().toIso8601String();
    final ops = <SyncMutation>[];
    for (final r in rows) {
      final updated = <String, dynamic>{
        ...r,
        'is_closed': 0,
        'reopened_at': now,
        'reopened_by_name': reopenedByName,
        'updated_at': now,
      };
      await db.save('item_session_closure', updated, via: tx, upsert: true);
      ops.add(SyncMutation.upsert(table: 'item_session_closure', data: updated));
    }
    await enqueue(
      tx,
      cid: cid,
      entityType: 'MenuClosure',
      displayNumber: businessDate,
      details: 'Reopened ${rows.length} item(s) for session',
      operations: ops,
    );
  });

  Future<String> mergeTablesOffline({
    required String cid,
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

    final now = DateTime.now().toUtc().toIso8601String();
    final openSessions = await tx.rows(
      "SELECT * FROM table_session WHERE company_id = :c AND status = 'open'",
      {'c': cid},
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

    final mutations = <SyncMutation>[];
    late final String hostSessionId;

    if (involved.isEmpty) {
      addIds(orderedIds);
      hostSessionId = newId();
      final effectivePax = pax < 1 ? 1 : pax;
      final sRow = {
        'id': hostSessionId,
        'company_id': cid,
        'table_id': combinedIds.first,
        'opened_by': openedBy,
        'waiter_id': waiterId,
        'waiter_name': waiterName,
        'opened_at': now,
        'status': 'open',
        'total_pax': effectivePax,
        'merged_table_ids': encodeMergedTableIds(combinedIds),
        'updated_at': now,
      };
      await db.save('table_session', sRow, via: tx);
      mutations.add(SyncMutation.upsert(table: 'table_session', data: sRow));

      final coverRow = {
        'id': newId(),
        'table_session_id': hostSessionId,
        'company_id': cid,
        'cover_number': 1,
        'pax': effectivePax,
        'status': 'active',
        'created_at': now,
        'updated_at': now,
      };
      await db.save('table_cover', coverRow, via: tx);
      mutations.add(SyncMutation.upsert(table: 'table_cover', data: coverRow));
    } else {
      final host = involved.first;
      hostSessionId = host['id'] as String;
      final hostPrimary = host['table_id'] as String;
      addIds([hostPrimary, ...parseMergedTableIds(host['merged_table_ids'])]);
      for (final s in involved.skip(1)) {
        addIds([
          s['table_id'] as String,
          ...parseMergedTableIds(s['merged_table_ids']),
        ]);
      }
      addIds(orderedIds);

      final hostCovers = await tx.rows(
        'SELECT cover_number, pax FROM table_cover WHERE table_session_id = :s',
        {'s': hostSessionId},
      );
      var maxCoverNum = hostCovers.fold<int>(
        0,
        (m, r) =>
            ((r['cover_number'] as num?)?.toInt() ?? 0) > m
                ? (r['cover_number'] as num).toInt()
                : m,
      );

      for (final sec in involved.skip(1)) {
        final secId = sec['id'] as String;
        final secClosed = {
          ...sec,
          'status': 'closed',
          'closed_at': now,
          'merged_table_ids': null,
          'updated_at': now,
        };
        await db.save('table_session', secClosed, via: tx, upsert: true);
        mutations.add(
          SyncMutation.upsert(table: 'table_session', data: secClosed),
        );

        final secCovers = await tx.rows(
          'SELECT * FROM table_cover WHERE table_session_id = :s ORDER BY cover_number',
          {'s': secId},
        );
        for (final c in secCovers) {
          maxCoverNum++;
          final moved = {
            ...c,
            'table_session_id': hostSessionId,
            'cover_number': maxCoverNum,
            'updated_at': now,
          };
          await db.save('table_cover', moved, via: tx, upsert: true);
          mutations.add(
            SyncMutation.upsert(table: 'table_cover', data: moved),
          );
        }

        for (final b in await tx.rows(
          'SELECT * FROM bill_master WHERE table_session_id = :s',
          {'s': secId},
        )) {
          final moved = {
            ...b,
            'table_session_id': hostSessionId,
            'updated_at': now,
          };
          await db.save('bill_master', moved, via: tx, upsert: true);
          mutations.add(
            SyncMutation.upsert(table: 'bill_master', data: moved),
          );
        }

        for (final k in await tx.rows(
          'SELECT * FROM kot_master WHERE table_session_id = :s',
          {'s': secId},
        )) {
          final moved = {
            ...k,
            'table_session_id': hostSessionId,
            'updated_at': now,
          };
          await db.save('kot_master', moved, via: tx, upsert: true);
          mutations.add(
            SyncMutation.upsert(table: 'kot_master', data: moved),
          );
        }
      }

      final totalPax = (await tx.rows(
        "SELECT pax FROM table_cover WHERE table_session_id = :s AND status = 'active'",
        {'s': hostSessionId},
      )).fold<int>(0, (sum, r) => sum + ((r['pax'] as num?)?.toInt() ?? 1));

      final updatedHost = {
        ...host,
        'total_pax': totalPax > 0 ? totalPax : (host['total_pax'] ?? 1),
        'merged_table_ids': encodeMergedTableIds(combinedIds),
        'updated_at': now,
      };
      await db.save('table_session', updatedHost, via: tx, upsert: true);
      mutations.add(
        SyncMutation.upsert(table: 'table_session', data: updatedHost),
      );
    }

    await enqueue(
      tx,
      cid: cid,
      entityType: 'TableMerge',
      displayNumber: '${combinedIds.length} tables',
      details: 'Merged ${combinedIds.length} tables',
      operations: mutations,
    );
    return hostSessionId;
  });

  Future<void> unmergeTablesOffline({
    required String sessionId,
    String? removeTableId,
  }) => db.transaction((tx) async {
    final session = await tx.one(
      "SELECT * FROM table_session WHERE id = :s AND status = 'open' LIMIT 1",
      {'s': sessionId},
    );
    if (session == null) return;
    final now = DateTime.now().toUtc().toIso8601String();
    final cid = session['company_id'] as String;
    final hostId = session['table_id'] as String;
    final current = parseMergedTableIds(session['merged_table_ids']);
    final groupIds = current.length > 1
        ? [if (!current.contains(hostId)) hostId, ...current]
        : [hostId];
    if (groupIds.length <= 1) return;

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
    // Once a KOT (or any bill item) exists the merged order is locked.
    if (hasItems != null || hasKots != null) {
      throw Exception(kMergedSplitLockedMessage);
    }

    final mutations = <SyncMutation>[];
    // No items yet: drop the empty merged covers so their guest count (sized
    // for the whole group) cannot overflow the remaining tables.
    final covers = await tx.rows(
      'SELECT id FROM table_cover WHERE table_session_id = :s',
      {'s': sessionId},
    );
    await tx.exec(
      'DELETE FROM table_cover WHERE table_session_id = :s',
      {'s': sessionId},
    );
    for (final c in covers) {
      mutations.add(
        SyncMutation.deleteById(table: 'table_cover', id: c['id'] as String),
      );
    }
    final remainingAfterRemove = removeTableId == null
        ? const <String>[]
        : [
            for (final id in groupIds)
              if (id != removeTableId) id,
          ];
    // Splitting everything, or removing a member leaves a single empty table:
    // close the (item-less) session so that table goes back to Free instead of
    // staying Busy with no covers.
    if (removeTableId == null || remainingAfterRemove.length == 1) {
      final closed = {
        ...session,
        'status': 'closed',
        'closed_at': now,
        'merged_table_ids': null,
        'updated_at': now,
      };
      await db.save('table_session', closed, via: tx, upsert: true);
      mutations.add(SyncMutation.upsert(table: 'table_session', data: closed));
    } else {
      final remaining = [
        for (final id in groupIds)
          if (id != removeTableId) id,
      ];
      if (remaining.isEmpty) return;
      final updated = {
        ...session,
        'table_id': remaining.first,
        'merged_table_ids': encodeMergedTableIds(remaining),
        'total_pax': 1,
        'updated_at': now,
      };
      await db.save('table_session', updated, via: tx, upsert: true);
      mutations.add(
        SyncMutation.upsert(table: 'table_session', data: updated),
      );
    }

    await enqueue(
      tx,
      cid: cid,
      entityType: 'TableMerge',
      displayNumber: 'Unmerge',
      details: removeTableId == null ? 'Split all merged tables' : 'Unmerged 1 table',
      operations: mutations,
    );
  });
}
