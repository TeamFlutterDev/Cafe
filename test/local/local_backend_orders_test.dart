import 'package:cafe/models/company_settings.dart';
import 'package:cafe/models/counter_billing.dart';
import 'package:cafe/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'backend_env.dart';
import 'mysql_env.dart';

void main() {
  group('Local backend: orders, kitchen, bills, stock', skip: mysqlSkipReason, () {
    late Env e;
    setUp(() async => e = await Env.create());
    tearDown(() async => e.dispose());

    Future<({String sessionId, String coverId, String? kotNumber})> order(
      List<CartItem> cart, {
      String? tableId,
      String? coverId,
    }) => e.be.saveOrderWithKot(
      companyId: e.companyId,
      tableId: tableId ?? e.tableId,
      openedBy: e.adminId,
      cart: cart,
      coverId: coverId,
      tableName: 'T1',
    );

    Future<CoverSummary> summary(String sessionId, String coverId) async {
      final cover = TableCover.fromJson(
        (await e.be.getCoversForSession(sessionId)).firstWhere((c) => c['id'] == coverId),
      );
      final items = await e.be.getDetailedItemsForSession(sessionId);
      final raw = [
        for (final i in items.where((i) => i['cover_id'] == coverId))
          CoverLine(
            i['item_name'] as String,
            i['qty'] as int,
            (i['rate'] as num).toDouble(),
            billItemId: i['bill_item_id'] as String,
            billId: i['bill_id'] as String,
            itemId: i['item_id'] as String?,
            variantId: i['variant_id'] as String?,
            gstRate: (i['gst_rate'] as num).toDouble(),
            hsnCode: i['hsn_code'] as String?,
            isTaxable: i['is_taxable'] as bool,
          ),
      ];
      final totals = await e.be.getCoverTotals(sessionId);
      return CoverSummary(
        cover: cover,
        lines: raw,
        rawLines: raw,
        total: totals[coverId] ?? 0,
        paid: false,
      );
    }

    Future<double> stockOf(String materialId) async {
      final r = (await e.be.getCurrentStock(e.companyId)).firstWhere((s) => s['id'] == materialId);
      return (r['current_stock'] as num).toDouble();
    }

    // ─── Taking an order ─────────────────────────────────────────────────

    group('saveOrderWithKot', () {
      test('opens a sitting, Cover 1, a bill and a KOT with correct tax', () async {
        final r = await order([e.cart(e.dosa, e.masala, 2), e.cart(e.coffee, e.coffee.variants.first, 1)]);
        expect(r.kotNumber, isNotNull);
        final bills = await e.be.getSessionBills(r.sessionId);
        expect(bills, hasLength(1));
        final b = bills.single;
        expect(b['status'], 'open');
        // 2 x 100 taxed at 5% + 1 x 30 untaxed
        expect(b['subtotal'], 230.0);
        expect((b['cgst_amount'] as num).toDouble(), 5.0);
        expect((b['sgst_amount'] as num).toDouble(), 5.0);
        expect((b['total_amount'] as num).toDouble(), 240.0);
        expect(await e.be.isTableOccupied(e.tableId), isTrue);
        final covers = await e.be.getCoversForSession(r.sessionId);
        expect(covers.single['cover_number'], 1);
        expect((await e.be.getCoverTotals(r.sessionId))[r.coverId], 240.0);
      });

      test('a second order on the same table adds to the same bill and sitting', () async {
        final a = await order([e.cart(e.dosa, e.masala, 1)]);
        final b = await order([e.cart(e.dosa, e.masala, 1)]);
        expect(b.sessionId, a.sessionId);
        expect(b.coverId, a.coverId);
        expect(b.kotNumber, isNot(a.kotNumber));
        final bills = await e.be.getSessionBills(a.sessionId);
        expect(bills, hasLength(1));
        expect((bills.single['total_amount'] as num).toDouble(), 210.0);
        final items = await e.be.getDetailedItemsForSession(a.sessionId);
        expect(items.fold<int>(0, (s, i) => s + (i['qty'] as int)), 2);
      });

      test('a different cover gets its own bill', () async {
        final a = await order([e.cart(e.dosa, e.masala, 1)]);
        final c2 = await e.be.createCover(sessionId: a.sessionId, companyId: e.companyId, coverNumber: 2, pax: 2);
        final b = await order([e.cart(e.coffee, e.coffee.variants.first, 2)], coverId: c2['id'] as String);
        expect(b.coverId, c2['id']);
        final bills = await e.be.getSessionBills(a.sessionId);
        expect(bills.map((x) => x['bill_number']).toSet(), hasLength(2));
        final totals = await e.be.getCoverTotals(a.sessionId);
        expect(totals[a.coverId], 105.0);
        expect(totals[c2['id']], 60.0);
      });

      test('bill and KOT numbers follow the settings and never skip', () async {
        final n1 = await order([e.cart(e.coffee, e.coffee.variants.first, 1)], tableId: e.tableId);
        final n2 = await order([e.cart(e.coffee, e.coffee.variants.first, 1)], tableId: e.table2Id);
        // Open bills carry draft numbers until printed or settled.
        final open1 = (await e.be.getSessionBills(n1.sessionId)).single['bill_number'] as String;
        final open2 = (await e.be.getSessionBills(n2.sessionId)).single['bill_number'] as String;
        expect(open1, startsWith('OPEN-'));
        expect(open2, startsWith('OPEN-'));
        expect(n1.kotNumber, isNot(n2.kotNumber));

        await e.be.checkoutCover(coverId: n1.coverId, sessionId: n1.sessionId);
        await e.be.checkoutCover(coverId: n2.coverId, sessionId: n2.sessionId);
        final b1 = (await e.be.getSessionBills(n1.sessionId)).single['bill_number'] as String;
        final b2 = (await e.be.getSessionBills(n2.sessionId)).single['bill_number'] as String;
        expect(b1, isNot(b2));
        expect(b1, startsWith('CAFE'));
        expect(b1.endsWith('1'), isTrue);
        expect(b2.endsWith('2'), isTrue);
      });

      test('a failed save leaves nothing behind and gives the numbers back', () async {
        final ghost = Item.fromJson({
          'id': 'not-a-real-item',
          'company_id': e.companyId,
          'item_code': 'X',
          'item_name': 'Ghost',
        });
        await expectLater(
          order([e.cart(e.coffee, e.coffee.variants.first, 1), e.cart(ghost, null, 1)]),
          throwsA(isA<Object>()),
        );
        expect(await e.be.isTableOccupied(e.tableId), isFalse);
        expect((await e.db.one('SELECT COUNT(*) AS n FROM bill_master'))!['n'], 0);
        expect((await e.db.one('SELECT COUNT(*) AS n FROM kot_master'))!['n'], 0);
        final ok = await order([e.cart(e.coffee, e.coffee.variants.first, 1)]);
        expect(ok.kotNumber!.endsWith('1'), isTrue, reason: 'KOT number 1 was not used up by the failed save');
        await e.be.checkoutCover(coverId: ok.coverId, sessionId: ok.sessionId);
        final no = (await e.be.getSessionBills(ok.sessionId)).single['bill_number'] as String;
        expect(no.endsWith('1'), isTrue, reason: 'bill number 1 was not used up by the failed save');
      });

      test('notes travel to the kitchen item', () async {
        final r = await order([e.cart(e.dosa, e.masala, 1, notes: 'less oil')]);
        final kots = await e.be.getActiveKots(e.companyId);
        final item = (kots.single['kot_item'] as List).single as Map<String, dynamic>;
        expect(item['notes'], 'less oil');
        expect(r.kotNumber, kots.single['kot_number']);
      });
    });

    group('devices saving at the same moment', () {
      List<CartItem> coffee() => [e.cart(e.coffee, e.coffee.variants.first, 1)];

      test('different tables: every order saves, with its own numbers', () async {
        for (var i = 3; i <= 8; i++) {
          await e.be.createTable(companyId: e.companyId, tableNumber: 'T$i', seatingCapacity: 2);
        }
        final ids = [for (final t in await e.be.getTables(e.companyId)) t['id'] as String];
        for (var round = 0; round < 3; round++) {
          await Future.wait([for (final id in ids) order(coffee(), tableId: id)]);
        }
        final bills = await e.be.getBills(e.companyId);
        expect(bills, hasLength(8));
        expect(bills.map((b) => b['bill_number']).toSet(), hasLength(8));
        final kots = await e.db.rows('SELECT kot_number FROM kot_master');
        expect(kots.map((k) => k['kot_number']).toSet(), hasLength(24));
      });

      test('the same free table: one sitting, one bill, nothing lost', () async {
        final saved = await Future.wait([for (var i = 0; i < 4; i++) order(coffee())]);
        expect(saved.map((s) => s.sessionId).toSet(), hasLength(1));
        final bills = await e.be.getSessionBills(saved.first.sessionId);
        expect((bills.single['total_amount'] as num).toDouble(), 120.0);
        expect(saved.map((s) => s.kotNumber).toSet(), hasLength(4));
      });
    });

    // ─── Menu timings ────────────────────────────────────────────────────

    group('menu timing stamps', () {
      test('no timings configured: nothing is recorded', () async {
        final r = await order([e.cart(e.dosa, e.masala, 1)]);
        final bi = await e.db.one('SELECT menu_session_id, out_of_time FROM bill_item');
        expect(bi!['menu_session_id'], isNull);
        expect(bi['out_of_time'], isFalse);
        expect(r.sessionId, isNotEmpty);
      });

      test('a timing that is always running is recorded; an item outside its own timing is flagged', () async {
        final all = e.be.newId();
        final never = e.be.newId();
        await e.be.saveMenuSession({'id': all, 'company_id': e.companyId, 'name': 'All day', 'start_time': '00:00', 'end_time': '23:59', 'days_mask': 127});
        // a timing that is not running now: the one minute after "now", 1 hour wide at most
        final now = DateTime.now();
        final start = (now.hour * 60 + now.minute + 120) % 1440;
        final end = (start + 30) % 1440;
        String hm(int m) => '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
        await e.be.saveMenuSession({'id': never, 'company_id': e.companyId, 'name': 'Later', 'start_time': hm(start), 'end_time': hm(end), 'days_mask': 127});
        await e.be.setItemMenuSessions(companyId: e.companyId, itemId: e.dosa.id, sessionIds: [never]);

        await order([e.cart(e.dosa, e.masala, 1), e.cart(e.coffee, e.coffee.variants.first, 1)]);
        final rows = await e.db.rows('SELECT item_name_snapshot AS n, menu_session_id AS s, out_of_time AS o FROM bill_item ORDER BY n');
        final dosa = rows.firstWhere((r) => r['n'] == 'Masala Dosa');
        final coffee = rows.firstWhere((r) => (r['n'] as String).contains('Coffee'));
        expect(dosa['o'], isTrue);
        expect(dosa['s'], all);
        expect(coffee['o'], isFalse);
        expect(coffee['s'], all);
      });
    });

    // ─── Stock ───────────────────────────────────────────────────────────

    group('stock', () {
      late String milk;
      setUp(() async {
        milk = e.be.newId();
        await e.be.upsertRawMaterial({'id': milk, 'company_id': e.companyId, 'name': 'Milk', 'unit': 'ml', 'opening_stock': 1000, 'reorder_level': 100, 'cost_per_unit': 0.05});
        await e.be.upsertRecipeLine({'id': e.be.newId(), 'company_id': e.companyId, 'item_variant_id': e.coffee.variants.first.id, 'raw_material_id': milk, 'qty_per_unit': 150});
      });

      test('selling deducts the recipe and cancelling a kitchen line puts it back', () async {
        expect(await stockOf(milk), 1000);
        await order([e.cart(e.coffee, e.coffee.variants.first, 2)]);
        expect(await stockOf(milk), 700);
        final kot = (await e.be.getActiveKots(e.companyId)).single;
        final ki = (kot['kot_item'] as List).single as Map<String, dynamic>;
        await e.be.updateKotItemStatus(ki['id'] as String, 'cancelled');
        expect(await stockOf(milk), 1000);
        // cancelling twice never returns it twice
        await e.be.updateKotItemStatus(ki['id'] as String, 'cancelled');
        expect(await stockOf(milk), 1000);
      });

      test('the ledger and per-staff consumption reflect it', () async {
        await order([e.cart(e.coffee, e.coffee.variants.first, 2)]);
        final ledger = await e.be.getStockLedger(e.companyId, rawMaterialId: milk);
        expect(ledger.single['movement_type'], 'consumed');
        expect((ledger.single['qty'] as num).toDouble(), -300);
        final who = await e.be.getStaffConsumption(e.companyId);
        expect(who.single['staff_name'], 'Aarav');
        expect((who.single['total_consumed'] as num).toDouble(), 300);
        final ranged = await e.be.getStaffConsumption(e.companyId, from: DateTime.now().subtract(const Duration(hours: 1)), staffId: e.adminId);
        expect(ranged, hasLength(1));
        final future = await e.be.getStaffConsumption(e.companyId, from: DateTime.now().add(const Duration(hours: 1)));
        expect(future, isEmpty);
      });

      test('a manual adjustment and low-stock flag work', () async {
        await e.be.submitStockAdjustment(companyId: e.companyId, rawMaterialId: milk, qty: -950, movementType: 'wastage', note: 'spilt', staffId: e.adminId);
        final row = (await e.be.getCurrentStock(e.companyId)).single;
        expect((row['current_stock'] as num).toDouble(), 50);
        expect(row['is_low_stock'], isTrue);
      });

      test('materials hide when deleted; recipe counts are right', () async {
        expect(await e.be.countRecipeLinesUsingMaterial(milk), 1);
        expect(await e.be.getRecipeForVariant(e.coffee.variants.first.id), hasLength(1));
        expect(await e.be.getAllRecipesForCompany(e.companyId, variantIds: [e.coffee.variants.first.id]), hasLength(1));
        expect(await e.be.getAllRecipesForCompany(e.companyId), isEmpty);
        await e.be.deleteRawMaterial(milk);
        expect(await e.be.getRawMaterials(e.companyId), isEmpty);
        await e.be.upsertRawMaterial({'id': milk, 'company_id': e.companyId, 'name': 'Milk 2', 'unit': 'ml', 'is_active': true});
        expect((await e.be.getRawMaterials(e.companyId)).single['name'], 'Milk 2');
        final line = (await e.be.getRecipeForVariant(e.coffee.variants.first.id)).single['id'] as String;
        await e.be.deleteRecipeLine(line);
        expect(await e.be.countRecipeLinesUsingMaterial(milk), 0);
      });
    });

    // ─── Kitchen ─────────────────────────────────────────────────────────

    group('kitchen', () {
      test('active KOTs carry table, cover and item names; status and seen update', () async {
        await order([e.cart(e.dosa, e.masala, 1)]);
        var kot = (await e.be.getActiveKots(e.companyId)).single;
        expect(kot['table_session']['table_master']['table_number'], 'T1');
        expect(kot['table_cover']['cover_number'], 1);
        expect(((kot['kot_item'] as List).single as Map)['bill_item']['item_name_snapshot'], 'Masala Dosa');
        expect(kot['seen_at'], isNull);
        await e.be.markKotSeen(kot['id'] as String);
        await e.be.updateKotStatus(kot['id'] as String, 'in_progress');
        kot = (await e.be.getActiveKots(e.companyId)).single;
        expect(kot['seen_at'], isNotNull);
        expect(kot['status'], 'in_progress');
        final firstSeen = kot['seen_at'];
        await e.be.markKotSeen(kot['id'] as String);
        expect((await e.be.getActiveKots(e.companyId)).single['seen_at'], firstSeen);
      });

      test('cancelled slips drop off the board', () async {
        await order([e.cart(e.dosa, e.masala, 1)]);
        final id = (await e.be.getActiveKots(e.companyId)).single['id'] as String;
        await e.be.updateKotStatus(id, 'cancelled');
        expect(await e.be.getActiveKots(e.companyId), isEmpty);
      });
    });

    // ─── Covers ──────────────────────────────────────────────────────────

    group('covers', () {
      test('pax can change (never below 1), covers can be added and removed', () async {
        final r = await order([e.cart(e.dosa, e.masala, 1)]);
        await e.be.updateCoverPax(r.coverId, 4);
        expect((await e.be.getCoversForSession(r.sessionId)).single['pax'], 4);
        await e.be.updateCoverPax(r.coverId, 0);
        expect((await e.be.getCoversForSession(r.sessionId)).single['pax'], 1);
        final c2 = await e.be.createCover(sessionId: r.sessionId, companyId: e.companyId, coverNumber: 2, label: 'Birthday');
        expect(TableCover.fromJson(c2).displayName, 'Birthday');
        await expectLater(
          e.be.createCover(sessionId: r.sessionId, companyId: e.companyId, coverNumber: 2),
          throwsA(isA<Object>()),
        );
        await e.be.deleteCover(c2['id'] as String);
        expect(await e.be.getCoversForSession(r.sessionId), hasLength(1));
      });
    });

    // ─── Settling ────────────────────────────────────────────────────────

    group('settleOrPreBillCovers', () {
      Future<List<ComputedBillGroup>> preview(CoverSummary c, {double disc = 0}) async => computeBillGroups(
        selectedCovers: [c],
        splitMode: BillSplitMode.separate,
        discountKind: DiscountKind.percent,
        discountValue: disc,
        gstType: GstType.regular,
        roundOffMode: RoundOffMode.nearest1,
      );

      Future<({String billNumber, List<String> billIds})> settle(
        String sessionId,
        List<CoverSummary> covers, {
        BillSplitMode mode = BillSplitMode.separate,
        bool printOnly = false,
        double discount = 0,
      }) => e.be.settleOrPreBillCovers(
        companyId: e.companyId,
        sessionId: sessionId,
        tableId: e.tableId,
        tableName: 'T1',
        billedBy: e.adminId,
        covers: covers,
        splitMode: mode,
        discountKind: DiscountKind.percent,
        discountValue: discount,
        gstType: GstType.regular,
        roundOffMode: RoundOffMode.nearest1,
        paymentMode: 'upi',
        printOnly: printOnly,
      );

      test('settling one cover pays the bill, closes the cover and the sitting', () async {
        final r = await order([e.cart(e.dosa, e.masala, 1)]);
        final cover = await summary(r.sessionId, r.coverId);
        final out = await settle(r.sessionId, [cover], discount: 10);
        expect(out.billIds, hasLength(1));
        final b = (await e.be.getSessionBills(r.sessionId)).single;
        expect(b['status'], 'paid');
        expect(b['payment_mode'], 'upi');
        expect(b['discount_type'], 'percent');
        expect((b['discount_amount'] as num).toDouble(), 10.0);
        expect(b['is_printed'], isTrue);
        expect(b['print_count'], 1);
        expect((b['total_amount'] as num).toDouble(), 95.0); // 90 + 5% = 94.5 -> 95
        expect((b['round_off'] as num).toDouble(), 0.5);
        expect(out.billNumber, b['bill_number']);
        expect((await e.be.getCoversForSession(r.sessionId)).single['status'], 'billed');
        expect(await e.be.isTableOccupied(e.tableId), isFalse);
      });

      test('pre-billing prints but keeps everything open and counts prints', () async {
        final r = await order([e.cart(e.dosa, e.masala, 1)]);
        final cover = await summary(r.sessionId, r.coverId);
        await settle(r.sessionId, [cover], printOnly: true);
        await settle(r.sessionId, [cover], printOnly: true);
        final b = (await e.be.getSessionBills(r.sessionId)).single;
        expect(b['status'], 'open');
        expect(b['print_count'], 2);
        expect(await e.be.isTableOccupied(e.tableId), isTrue);
        await e.be.reprintBill(b['id'] as String);
        expect((await e.be.getSessionBills(r.sessionId)).single['print_count'], 3);
      });

      test('combined covers share one settlement number, consume only one bill number, and link bill_cover rows', () async {
        final a = await order([e.cart(e.dosa, e.masala, 1)]);
        final c2 = await e.be.createCover(sessionId: a.sessionId, companyId: e.companyId, coverNumber: 2, pax: 2);
        await order([e.cart(e.coffee, e.coffee.variants.first, 1)], coverId: c2['id'] as String);
        final s1 = await summary(a.sessionId, a.coverId);
        final s2 = await summary(a.sessionId, c2['id'] as String);
        final out = await settle(a.sessionId, [s1, s2], mode: BillSplitMode.combined);
        expect(out.billIds, hasLength(2));
        expect(out.billNumber.endsWith('1'), isTrue);
        final bills = await e.be.getSessionBills(a.sessionId);
        expect(bills.every((b) => b['status'] == 'paid'), isTrue);
        expect(bills.map((b) => b['settlement_no']).toSet().single, out.billNumber);
        expect(bills.where((b) => b['bill_number'] == out.billNumber), hasLength(1));
        expect(bills.where((b) => (b['bill_number'] as String).startsWith('CMB-')), hasLength(1));
        final links = await e.db.rows('SELECT * FROM bill_cover');
        expect(links, hasLength(2));
        expect(await e.be.isTableOccupied(e.tableId), isFalse);

        // Next bill gets sequence 2 (not 3).
        final next = await order([e.cart(e.dosa, e.masala, 1)], tableId: e.table2Id);
        final nextSum = await summary(next.sessionId, next.coverId);
        final out2 = await settle(next.sessionId, [nextSum]);
        expect(out2.billNumber.endsWith('2'), isTrue);
      });

      test('a cover someone already settled stops the whole settlement', () async {
        final a = await order([e.cart(e.dosa, e.masala, 1)]);
        final c2 = await e.be.createCover(sessionId: a.sessionId, companyId: e.companyId, coverNumber: 2);
        await order([e.cart(e.coffee, e.coffee.variants.first, 1)], coverId: c2['id'] as String);
        final s1 = await summary(a.sessionId, a.coverId);
        final s2 = await summary(a.sessionId, c2['id'] as String);
        await settle(a.sessionId, [s2]);
        await expectLater(settle(a.sessionId, [s1, s2]), throwsA(isA<Exception>()));
        final bills = await e.be.getSessionBills(a.sessionId);
        expect(bills.where((b) => b['status'] == 'paid'), hasLength(1), reason: 'cover 1 must not be half-settled');
        expect(await e.be.isTableOccupied(e.tableId), isTrue);
      });

      test('a bill paid out cannot be taken again', () async {
        final r = await order([e.cart(e.dosa, e.masala, 1)]);
        final cover = await summary(r.sessionId, r.coverId);
        await settle(r.sessionId, [cover]);
        await expectLater(settle(r.sessionId, [cover]), throwsA(isA<Exception>()));
        expect((await preview(cover)).single.total, greaterThan(0));
      });
    });

    // ─── Editing sent items ──────────────────────────────────────────────

    group('saveSentItemEdits', () {
      late String milk;
      setUp(() async {
        milk = e.be.newId();
        await e.be.upsertRawMaterial({'id': milk, 'company_id': e.companyId, 'name': 'Milk', 'unit': 'ml', 'opening_stock': 1000, 'reorder_level': 100, 'cost_per_unit': 0.05});
        await e.be.upsertRecipeLine({'id': e.be.newId(), 'company_id': e.companyId, 'item_variant_id': e.coffee.variants.first.id, 'raw_material_id': milk, 'qty_per_unit': 100});
      });

      Future<({String? cancelKotNumber, String? addKotNumber})> edit(
        String sessionId,
        CoverSummary cover,
        Map<String, int> target, {
        String? reason,
      }) => e.be.saveSentItemEdits(
        companyId: e.companyId,
        sessionId: sessionId,
        coverId: cover.cover.id,
        editedBy: e.adminId,
        originalRawLines: cover.rawLines,
        targetQtyByMergeKey: target,
        cancelReason: reason,
      );

      test('reducing a quantity writes a CANCEL slip, returns stock and fixes the totals', () async {
        final r = await order([e.cart(e.coffee, e.coffee.variants.first, 3)]);
        expect(await stockOf(milk), 700);
        final cover = await summary(r.sessionId, r.coverId);
        final key = cover.rawLines.single.mergeKey;
        final out = await edit(r.sessionId, cover, {key: 1}, reason: 'Guest changed mind');
        expect(out.cancelKotNumber, isNotNull);
        expect(out.addKotNumber, isNull);
        expect(await stockOf(milk), 900);
        final bill = (await e.be.getSessionBills(r.sessionId)).single;
        expect((bill['total_amount'] as num).toDouble(), 30.0);
        expect(bill['is_printed'], isFalse);
        final kots = await e.db.rows("SELECT * FROM kot_master WHERE kind = 'cancel'");
        expect(kots.single['cancel_reason'], 'Guest changed mind');
        expect(kots.single['kot_number'], out.cancelKotNumber);
        expect(await e.db.rows('SELECT * FROM kot_item WHERE kot_id = :k', {'k': kots.single['id']}), hasLength(1));
      });

      test('increasing writes an extra ORDER slip and takes stock', () async {
        final r = await order([e.cart(e.coffee, e.coffee.variants.first, 1)]);
        final cover = await summary(r.sessionId, r.coverId);
        final out = await edit(r.sessionId, cover, {cover.rawLines.single.mergeKey: 3});
        expect(out.addKotNumber, isNotNull);
        expect(out.cancelKotNumber, isNull);
        expect(await stockOf(milk), 700);
        expect((await e.be.getSessionBills(r.sessionId)).single['total_amount'], 90.0);
      });

      test('removing a line completely keeps a named item on the CANCEL slip', () async {
        final r = await order([e.cart(e.coffee, e.coffee.variants.first, 2), e.cart(e.dosa, e.masala, 1)]);
        final cover = await summary(r.sessionId, r.coverId);
        final coffeeLine = cover.rawLines.firstWhere((l) => l.name.contains('Coffee'));
        await edit(r.sessionId, cover, {coffeeLine.mergeKey: 0}, reason: 'Out of milk');
        final items = await e.be.getDetailedItemsForSession(r.sessionId);
        expect(items.map((i) => i['item_name']), ['Masala Dosa']);
        expect(await stockOf(milk), 1000);
        final kots = await e.be.getActiveKots(e.companyId);
        final cancelKot = KotMaster.fromJson(kots.firstWhere((k) => k['kind'] == 'cancel'));
        expect(cancelKot.cancelReason, 'Out of milk');
        expect(cancelKot.items.single.itemNameSnapshot, contains('Filter Coffee'));
        expect(cancelKot.items.single.qty, 2);
        expect((await e.be.getSessionBills(r.sessionId)).single['total_amount'], 105.0);
      });

      test('nothing changed means nothing is written', () async {
        final r = await order([e.cart(e.coffee, e.coffee.variants.first, 2)]);
        final cover = await summary(r.sessionId, r.coverId);
        final out = await edit(r.sessionId, cover, {cover.rawLines.single.mergeKey: 2});
        expect(out.cancelKotNumber, isNull);
        expect(out.addKotNumber, isNull);
        expect(await e.db.rows('SELECT * FROM kot_master'), hasLength(1));
      });

      test('a settled bill refuses edits and changes nothing', () async {
        final r = await order([e.cart(e.coffee, e.coffee.variants.first, 2)]);
        final cover = await summary(r.sessionId, r.coverId);
        await e.be.settleOrPreBillCovers(
          companyId: e.companyId, sessionId: r.sessionId, tableId: e.tableId, tableName: 'T1',
          billedBy: e.adminId, covers: [cover], splitMode: BillSplitMode.separate,
          discountKind: DiscountKind.percent, discountValue: 0, gstType: GstType.regular,
          roundOffMode: RoundOffMode.nearest1, paymentMode: 'cash', printOnly: false,
        );
        await expectLater(edit(r.sessionId, cover, {cover.rawLines.single.mergeKey: 0}), throwsA(isA<Exception>()));
        expect(await stockOf(milk), 800);
        expect(await e.db.rows("SELECT * FROM kot_master WHERE kind = 'cancel'"), isEmpty);
      });

      test('numbers are not used up by a refused edit', () async {
        final r = await order([e.cart(e.coffee, e.coffee.variants.first, 2)]);
        final cover = await summary(r.sessionId, r.coverId);
        final bogus = CoverLine('Filter Coffee', 2, 30, billItemId: 'zzz', billId: 'no-such-bill', gstRate: 0);
        await expectLater(
          e.be.saveSentItemEdits(
            companyId: e.companyId, sessionId: r.sessionId, coverId: 'no-cover', editedBy: e.adminId,
            originalRawLines: [bogus], targetQtyByMergeKey: {bogus.mergeKey: 0},
          ),
          throwsA(isA<Exception>()),
        );
        final out = await edit(r.sessionId, cover, {cover.rawLines.single.mergeKey: 1});
        // KOT 1 was the order, 2 is this cancel slip: the refused edit took no number.
        expect(out.cancelKotNumber!.endsWith('2'), isTrue);
      });
    });

    // ─── Quick bill, history, older checkout ─────────────────────────────

    group('quick bill and history', () {
      Map<String, dynamic> line(Item i, ItemVariant v, int qty, double rate, double gst) => {
        'item_id': i.id,
        'variant_id': v.id,
        'item_name': v.variantName,
        'qty': qty,
        'rate': rate,
        'gst_rate': gst,
        'is_taxable': gst > 0,
        'hsn_code': i.hsnCode,
      };

      Future<Map<String, dynamic>> quick({String type = 'takeaway'}) => e.be.createBill(
        companyId: e.companyId,
        billedBy: e.adminId,
        subtotal: 200,
        taxAmount: 10,
        totalAmount: 210,
        paymentMode: 'CASH',
        billType: type,
        billItems: [line(e.dosa, e.masala, 2, 100, 5)],
      );

      test('a quick bill is saved paid with lines, tax and a number', () async {
        final b = await quick();
        expect(b['status'], 'paid');
        expect(b['payment_mode'], 'cash');
        expect((b['cgst_amount'] as num).toDouble(), 5.0);
        expect(b['bill_number'], isNotEmpty);
        expect(b['fy'], matches(RegExp(r'^\d{4}-\d{2}$')));
        final hist = await e.be.getBills(e.companyId);
        expect(hist.single['bill_item'], hasLength(1));
        expect(((hist.single['bill_item'] as List).single as Map)['qty'], 2);
      });

      test('history filters by date and orders newest first', () async {
        await quick();
        await quick();
        final all = await e.be.getBills(e.companyId);
        expect(all, hasLength(2));
        expect(all.first['bill_number'], isNot(all.last['bill_number']));
        final none = await e.be.getBills(e.companyId, startDate: DateTime.now().add(const Duration(days: 1)));
        expect(none, isEmpty);
        final today = await e.be.getBills(
          e.companyId,
          startDate: DateTime.now().subtract(const Duration(days: 1)),
          endDate: DateTime.now().add(const Duration(days: 1)),
        );
        expect(today, hasLength(2));
      });

      test('cancelling a bill records the reason', () async {
        final b = await quick();
        await e.be.cancelBill(billId: b['id'] as String, reason: 'wrong order');
        final row = (await e.be.getBills(e.companyId)).single;
        expect(row['status'], 'cancelled');
        expect(row['notes'], 'Cancelled: wrong order');
      });

      test('editing a bill recalculates the lines and totals', () async {
        final b = await quick();
        final item = (await e.be.getBills(e.companyId)).single['bill_item'][0] as Map<String, dynamic>;
        await e.be.updateBill(
          billId: b['id'] as String,
          items: [{'id': item['id'], 'qty': 1, 'rate': 100, 'gst_rate': 5}],
          discountAmount: 5,
        );
        final row = (await e.be.getBills(e.companyId)).single;
        expect((row['subtotal'] as num).toDouble(), 100.0);
        expect((row['total_amount'] as num).toDouble(), 100.0); // 100 + 5 tax - 5 discount
      });

      test('table checkout (older flow) pays the open bill and frees the table', () async {
        await order([e.cart(e.dosa, e.masala, 2)]);
        final open = (await e.be.getOpenBillForTable(e.tableId))!;
        expect((open['total_amount'] as num).toDouble(), 210.0);
        final summaryRow = (await e.be.getOrderSummaryForTable(e.tableId))!;
        expect((summaryRow['ordered_items'] as List).single['qty'], 2);
        await e.be.checkoutTable(tableId: e.tableId, paymentMode: 'CARD', discountPercent: 10);
        expect(await e.be.isTableOccupied(e.tableId), isFalse);
        final row = (await e.be.getBills(e.companyId)).single;
        expect(row['status'], 'paid');
        expect(row['payment_mode'], 'card');
        expect((row['total_amount'] as num).toDouble(), 189.0);
        await expectLater(e.be.checkoutTable(tableId: e.tableId, paymentMode: 'cash'), throwsA(isA<Exception>()));
        expect(await e.be.getOpenBillForTable(e.tableId), isNull);
      });

      test('cover checkout pays only that cover; the sitting closes with the last one', () async {
        final a = await order([e.cart(e.dosa, e.masala, 1)]);
        final c2 = await e.be.createCover(sessionId: a.sessionId, companyId: e.companyId, coverNumber: 2);
        await order([e.cart(e.coffee, e.coffee.variants.first, 1)], coverId: c2['id'] as String);
        await e.be.checkoutCover(coverId: a.coverId, sessionId: a.sessionId);
        expect(await e.be.isTableOccupied(e.tableId), isTrue);
        await e.be.checkoutCover(coverId: c2['id'] as String, sessionId: a.sessionId, paymentMode: 'UPI');
        expect(await e.be.isTableOccupied(e.tableId), isFalse);
        await e.be.updateCoverStatus(c2['id'] as String, 'merged');
        expect((await e.be.getCoversForSession(a.sessionId)).last['status'], 'merged');
      });

      test('table card shows the running total of an occupied table', () async {
        await order([e.cart(e.dosa, e.masala, 1)]);
        final t = CafeTable.fromJson((await e.be.getTables(e.companyId)).firstWhere((t) => t['id'] == e.tableId));
        expect(t.isOccupied, isTrue);
        expect(t.activeOrderTotal, 105.0);
      });
    });
  });
}
