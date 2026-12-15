import 'package:cafe/core/backend/backend.dart';
import 'package:cafe/core/backend/pos_backend.dart';
import 'package:cafe/core/local/offline_db.dart';
import 'package:cafe/core/local/offline_store.dart';
import 'package:cafe/features/cash_counter/cash_counter_models.dart';
import 'package:cafe/features/cash_counter/widgets/table_bills_pane.dart';
import 'package:cafe/features/orders/tables_screen.dart';
import 'package:cafe/features/orders/widgets/table_merge_widgets.dart';
import 'package:cafe/features/orders/widgets/table_panel.dart';
import 'package:cafe/features/orders/widgets/tables_floor.dart';
import 'package:cafe/models/access.dart';
import 'package:cafe/models/company_settings.dart';
import 'package:cafe/models/counter_billing.dart';
import 'package:cafe/models/models.dart';
import 'package:cafe/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

class _FakeAuthNotifier extends AuthNotifier {
  _FakeAuthNotifier(this.user);
  final UserProfile user;

  @override
  AsyncValue<UserProfile?> build() => AsyncValue.data(user);
}

class _FakeMergeScreenBackend implements PosBackend {
  _FakeMergeScreenBackend();

  final List<Map<String, dynamic>> _tables = [
    {'id': 't4', 'company_id': 'c1', 'table_number': 'T4', 'section': 'Main Hall', 'seating_capacity': 5, 'is_active': true},
    {'id': 't5', 'company_id': 'c1', 'table_number': 'T5', 'section': 'Main Hall', 'seating_capacity': 5, 'is_active': true},
    {'id': 't10', 'company_id': 'c1', 'table_number': 'T10', 'section': 'Main Hall', 'seating_capacity': 10, 'is_active': true},
  ];
  final List<Map<String, dynamic>> _sessions = [];
  final Map<String, List<Map<String, dynamic>>> _covers = {};

  @override
  Future<List<Map<String, dynamic>>> getTables(String companyId) async =>
      buildEnrichedTableRows(
        tables: _tables,
        openSessions: _sessions,
        totals: const {},
        openBills: const {},
        printed: const {},
        covers: {for (final e in _covers.entries) e.key: e.value.length},
        paxTotals: {
          for (final e in _covers.entries)
            e.key: e.value.fold<int>(0, (s, c) => s + ((c['pax'] as int?) ?? 1)),
        },
      );

  @override
  Future<String> mergeTables({
    required String companyId,
    required List<String> tableIds,
    required String openedBy,
    String? waiterId,
    String? waiterName,
    int pax = 1,
  }) async {
    const sid = 's_merged_1';
    _sessions.add({
      'id': sid,
      'company_id': companyId,
      'table_id': tableIds.first,
      'merged_table_ids': tableIds,
      'opened_at': DateTime.now().toUtc().toIso8601String(),
      'waiter_id': waiterId,
      'waiter_name': waiterName,
      'status': 'open',
      'total_pax': pax,
    });
    _covers[sid] = [
      {
        'id': 'cov_1',
        'table_session_id': sid,
        'company_id': companyId,
        'cover_number': 1,
        'pax': pax,
        'status': 'active',
      },
    ];
    return sid;
  }

  @override
  Future<void> unmergeTables({
    required String sessionId,
    String? removeTableId,
  }) async {
    _sessions.removeWhere((s) => s['id'] == sessionId);
    _covers.remove(sessionId);
  }

  @override
  Future<List<Map<String, dynamic>>> getCoversForSession(String sessionId) async =>
      _covers[sessionId] ?? const [];

  @override
  Future<Map<String, double>> getCoverTotals(String sessionId) async => const {};

  @override
  Future<List<Map<String, dynamic>>> getDetailedItemsForSession(
    String sessionId,
  ) async => const [];

  @override
  Future<List<Map<String, dynamic>>> getSessionBills(String sessionId) async =>
      const [];

  @override
  Future<Map<String, dynamic>?> getCompany(String companyId) async => {
    'id': companyId,
    'company_code': 'CAFE1',
    'company_name': 'Test Cafe',
    'has_gst': true,
    'has_table_management': true,
    'is_active': true,
  };

  @override
  Future<Map<String, dynamic>?> getCompanySettings(String companyId) async => {
    'company_id': companyId,
    'waiter_mode': 'own_device',
    'gst_type': 'none',
    'ask_pax': true,
  };

  @override
  Future<List<Map<String, dynamic>>> getUsersForCompany(
    String companyId,
  ) async => const [];

  @override
  Future<List<Map<String, dynamic>>> getAccessRoles(String companyId) async =>
      const [];

  @override
  Future<List<Map<String, dynamic>>> getUserAccessRows(
    List<String> userIds,
  ) async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => Future.value(null);
}

Future<OfflineStore> _seedOfflineStore() async {
  final db = await OfflineDb.openInMemory();
  final now = DateTime.now().toUtc().toIso8601String();
  await db.save('company_master', {
    'id': 'c1',
    'company_code': 'CAFE',
    'company_name': 'Test Cafe',
    'has_gst': 1,
    'has_table_management': 1,
    'is_active': 1,
    'updated_at': now,
  });
  await db.save('company_settings', {
    'id': 'cs1',
    'company_id': 'c1',
    'gst_type': 'none',
    'kot_prefix': 'K',
    'bill_prefix': 'B',
    'updated_at': now,
  });
  await db.save('user_profiles', {
    'id': 'u_waiter',
    'company_id': 'c1',
    'user_email': 'waiter@test.com',
    'username': 'waiter',
    'user_name': 'Karthik',
    'employee_code': 'W1',
    'password_hash': 'hash',
    'user_role': 'waiter',
    'is_waiter': 1,
    'user_active': 1,
    'updated_at': now,
  });
  for (final (id, num, cap) in [
    ('t1', 'T1', 4),
    ('t2', 'T2', 4),
    ('t4', 'T4', 5),
    ('t5', 'T5', 5),
    ('t7', 'T7', 4),
    ('t10', 'T10', 10),
  ]) {
    await db.save('table_master', {
      'id': id,
      'company_id': 'c1',
      'table_number': num,
      'section': 'Main Hall',
      'seating_capacity': cap,
      'is_active': 1,
      'updated_at': now,
    });
  }
  await db.save('item_master', {
    'id': 'i1',
    'company_id': 'c1',
    'item_code': 'DOSA',
    'item_name': 'Masala Dosa',
    'base_rate': 90.0,
    'is_taxable': 0,
    'is_active': 1,
    'updated_at': now,
  });
  return OfflineStore(
    db,
    companyId: 'c1',
    deviceId: 'dev1',
    deviceCode: 'D1',
  );
}

CartItem _dosaCart(int qty) => CartItem(
  item: Item(
    id: 'i1',
    companyId: 'c1',
    itemCode: 'DOSA',
    itemName: 'Masala Dosa',
    baseRate: 90,
    isTaxable: false,
  ),
  qty: qty,
);

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('Model & RBAC helpers', () {
    test('parseMergedTableIds and encodeMergedTableIds round-trip cleanly', () {
      expect(parseMergedTableIds(null), isEmpty);
      expect(parseMergedTableIds('["t4","t5"]'), ['t4', 't5']);
      expect(parseMergedTableIds('t4, t5'), ['t4', 't5']);
      expect(parseMergedTableIds(['t4', 't5']), ['t4', 't5']);

      expect(encodeMergedTableIds(const []), isNull);
      expect(encodeMergedTableIds(const ['t4']), isNull);
      expect(encodeMergedTableIds(const ['t4', 't5', 't4']), '["t4","t5"]');
    });

    test('buildEnrichedTableRows merges capacity, occupancy, and names', () {
      final rows = buildEnrichedTableRows(
        tables: [
          {'id': 't4', 'company_id': 'c1', 'table_number': 'T4', 'seating_capacity': 5},
          {'id': 't5', 'company_id': 'c1', 'table_number': 'T5', 'seating_capacity': 5},
          {'id': 't10', 'company_id': 'c1', 'table_number': 'T10', 'seating_capacity': 10},
        ],
        openSessions: [
          {
            'id': 's_merge',
            'table_id': 't4',
            'merged_table_ids': '["t4","t5"]',
            'opened_at': '2026-12-15T08:00:00Z',
          },
        ],
        totals: {'s_merge': 1250.0},
        openBills: {'s_merge': 1},
        printed: {'s_merge': 0},
        covers: {'s_merge': 1},
        paxTotals: {'s_merge': 10},
      );
      final parsed = rows.map(CafeTable.fromJson).toList();
      final t4 = parsed[0];
      final t5 = parsed[1];
      final t10 = parsed[2];

      expect(t4.isOccupied, isTrue);
      expect(t5.isOccupied, isTrue);
      expect(t4.isMerged, isTrue);
      expect(t5.isMerged, isTrue);
      expect(t4.isPrimaryInMerge, isTrue);
      expect(t5.isPrimaryInMerge, isFalse);
      expect(t4.displayTableName, 'T4 + T5');
      expect(t5.displayTableName, 'T4 + T5');
      expect(t4.effectiveSeatingCapacity, 10);
      expect(t4.remainingSeats, 0);
      expect(t4.sessionHostTableId, 't4');
      expect(t5.sessionHostTableId, 't4');

      expect(t10.isOccupied, isFalse);
      expect(t10.isMerged, isFalse);
      expect(t10.displayTableName, 'T10');

      final collapsed = collapseMergedFloorTables(parsed);
      expect(collapsed.map((t) => t.displayTableName).toList(), ['T4 + T5', 'T10']);

      final stats = computeFloorStats(parsed);
      expect(stats.occupiedCount, 1);
      expect(stats.freeCount, 1);
      expect(stats.totalSeatsFree, 10);
      expect(stats.coverCount, 1);
      expect(stats.runningTotal, 1250.0);
    });

    test('tab.merge permission is enabled for waiter, cashier, manager, admin', () {
      for (final roleKey in ['admin', 'manager', 'cashier', 'waiter']) {
        final role = kBuiltInRoles.firstWhere((r) => r.key == roleKey);
        expect(role.levels['tab.merge'], AccessLevel.allow);
      }
      final kitchen = kBuiltInRoles.firstWhere((r) => r.key == 'kitchen');
      expect(kitchen.levels['tab.merge'] ?? AccessLevel.deny, AccessLevel.deny);
    });
  });

  group('OfflineStore table merge flows', () {
    test(
      '10 guests: merge two free 5-seat tables (T4 + T5), order via T5, verify KDS/Bill show T4 + T5, settle frees both',
      () async {
        final store = await _seedOfflineStore();
        addTearDown(() => store.db.close());

        final sid = await store.mergeTablesOffline(
          cid: 'c1',
          tableIds: const ['t4', 't5'],
          openedBy: 'u_waiter',
          waiterId: 'u_waiter',
          waiterName: 'Karthik',
          pax: 10,
        );

        var tables = (await store.getTables('c1')).map(CafeTable.fromJson).toList();
        final t4 = tables.firstWhere((t) => t.id == 't4');
        final t5 = tables.firstWhere((t) => t.id == 't5');
        expect(t4.isOccupied, isTrue);
        expect(t5.isOccupied, isTrue);
        expect(t4.activeSessionId, sid);
        expect(t5.activeSessionId, sid);
        expect(t4.displayTableName, 'T4 + T5');
        expect(t4.effectiveSeatingCapacity, 10);
        expect(t4.effectiveActivePax, 10);
        expect(t4.remainingSeats, 0);

        // Even if an order is sent using secondary table T5.id, it attaches to the SAME session!
        final res = await store.saveOrderWithKotOffline(
          cid: 'c1',
          tableId: 't5',
          openedBy: 'u_waiter',
          cart: [_dosaCart(4)],
          pax: 10,
          tableName: 'T4 + T5',
        );
        expect(res.sessionId, sid);

        final kots = await store.getActiveKots('c1');
        expect(kots, hasLength(1));
        expect(KotMaster.fromJson(kots.single).tableName, 'T4 + T5');

        final billsBefore = await store.getBills('c1');
        expect(billsBefore, hasLength(1));
        expect(Bill.fromJson(billsBefore.single).tableName, 'T4 + T5');

        // Settle the single bill -> BOTH T4 and T5 return to Free!
        final covers = (await store.getCoversForSession(sid))
            .map(TableCover.fromJson)
            .toList();
        await store.settleOrPreBillCoversOffline(
          cid: 'c1',
          sessionId: sid,
          tableId: 't4',
          tableName: 'T4 + T5',
          billedBy: 'u_waiter',
          covers: [
            CoverSummary(
              cover: covers.single,
              lines: [CoverLine('Masala Dosa', 4, 90)],
              total: 360,
              paid: false,
            ),
          ],
          splitMode: BillSplitMode.combined,
          discountKind: DiscountKind.flat,
          discountValue: 0,
          gstType: GstType.none,
          roundOffMode: RoundOffMode.none,
          paymentMode: 'upi',
          printOnly: false,
        );

        tables = (await store.getTables('c1')).map(CafeTable.fromJson).toList();
        expect(tables.firstWhere((t) => t.id == 't4').isOccupied, isFalse);
        expect(tables.firstWhere((t) => t.id == 't5').isOccupied, isFalse);
      },
    );

    test('Occupied T1 + Free T2 keeps active KOT intact and expands seats', () async {
      final store = await _seedOfflineStore();
      addTearDown(() => store.db.close());

      final order = await store.saveOrderWithKotOffline(
        cid: 'c1',
        tableId: 't1',
        openedBy: 'u_waiter',
        cart: [_dosaCart(2)],
        pax: 3,
      );

      final mergedSid = await store.mergeTablesOffline(
        cid: 'c1',
        tableIds: const ['t1', 't2'],
        openedBy: 'u_waiter',
      );
      expect(mergedSid, order.sessionId);

      final tables = (await store.getTables('c1')).map(CafeTable.fromJson).toList();
      final t1 = tables.firstWhere((t) => t.id == 't1');
      final t2 = tables.firstWhere((t) => t.id == 't2');
      expect(t1.displayTableName, 'T1 + T2');
      expect(t1.effectiveSeatingCapacity, 8);
      expect(t1.activeOrderTotal, 180.0);
      expect(t2.activeSessionId, order.sessionId);
    });

    test('Occupied T1 + Occupied T7 combines covers, bills, and KOTs into 1 session', () async {
      final store = await _seedOfflineStore();
      addTearDown(() => store.db.close());

      final o1 = await store.saveOrderWithKotOffline(
        cid: 'c1',
        tableId: 't1',
        openedBy: 'u_waiter',
        cart: [_dosaCart(2)],
        pax: 3,
      );
      final o7 = await store.saveOrderWithKotOffline(
        cid: 'c1',
        tableId: 't7',
        openedBy: 'u_waiter',
        cart: [_dosaCart(3)],
        pax: 2,
      );

      final mergedSid = await store.mergeTablesOffline(
        cid: 'c1',
        tableIds: const ['t1', 't7'],
        openedBy: 'u_waiter',
      );
      expect(mergedSid, o1.sessionId);
      expect(mergedSid, isNot(o7.sessionId));

      final covers = (await store.getCoversForSession(mergedSid))
          .map(TableCover.fromJson)
          .toList();
      expect(covers.map((c) => c.coverNumber).toList(), [1, 2]);

      final tables = (await store.getTables('c1')).map(CafeTable.fromJson).toList();
      final t1 = tables.firstWhere((t) => t.id == 't1');
      expect(t1.displayTableName, 'T1 + T7');
      expect(t1.activeCoverCount, 2);
      expect(t1.activeOrderTotal, 450.0);
    });

    test('unmergeTablesOffline removes a single table or splits empty merge cleanly', () async {
      final store = await _seedOfflineStore();
      addTearDown(() => store.db.close());

      final sid = await store.mergeTablesOffline(
        cid: 'c1',
        tableIds: const ['t4', 't5'],
        openedBy: 'u_waiter',
        pax: 10,
      );
      await store.unmergeTablesOffline(sessionId: sid, removeTableId: 't5');
      var tables = (await store.getTables('c1')).map(CafeTable.fromJson).toList();
      expect(tables.firstWhere((t) => t.id == 't4').isOccupied, isTrue);
      expect(tables.firstWhere((t) => t.id == 't4').isMerged, isFalse);
      expect(tables.firstWhere((t) => t.id == 't5').isOccupied, isFalse);

      // Re-merge empty and split all -> both return to Free
      final sid2 = await store.mergeTablesOffline(
        cid: 'c1',
        tableIds: const ['t4', 't5'],
        openedBy: 'u_waiter',
        pax: 10,
      );
      await store.unmergeTablesOffline(sessionId: sid2);
      tables = (await store.getTables('c1')).map(CafeTable.fromJson).toList();
      expect(tables.firstWhere((t) => t.id == 't4').isOccupied, isFalse);
      expect(tables.firstWhere((t) => t.id == 't5').isOccupied, isFalse);
    });
  });

  group('UI & Widget tests', () {
    testWidgets('TablesFloor collapses merged tables into one card and toggles merge mode', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1100, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      var mergeToggled = false;
      final tables = [
        CafeTable(
          id: 't4',
          companyId: 'c1',
          tableNumber: 'T4',
          section: 'Main Hall',
          seatingCapacity: 5,
          isOccupied: true,
          activeSessionId: 's1',
          activeCoverCount: 1,
          activePax: 10,
          activeOrderTotal: 540,
          primaryTableId: 't4',
          mergedTableIds: const ['t4', 't5'],
          mergedTableNames: const ['T4', 'T5'],
          mergedSeatingCapacity: 10,
        ),
        CafeTable(
          id: 't5',
          companyId: 'c1',
          tableNumber: 'T5',
          section: 'Main Hall',
          seatingCapacity: 5,
          isOccupied: true,
          activeSessionId: 's1',
          activeCoverCount: 1,
          activePax: 10,
          activeOrderTotal: 540,
          primaryTableId: 't4',
          mergedTableIds: const ['t4', 't5'],
          mergedTableNames: const ['T4', 'T5'],
          mergedSeatingCapacity: 10,
        ),
        CafeTable(
          id: 't10',
          companyId: 'c1',
          tableNumber: 'T10',
          section: 'Main Hall',
          seatingCapacity: 10,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TablesFloor(
              tables: tables,
              filter: TableFilter.all,
              onFilter: (_) {},
              selectedId: null,
              onTap: (_) {},
              canMerge: true,
              onToggleMergeMode: () => mergeToggled = true,
            ),
          ),
        ),
      );

      expect(find.text('T4 + T5'), findsOneWidget);
      expect(find.text('T5'), findsNothing);
      expect(find.text('Merge Tables'), findsOneWidget);

      await tester.tap(find.text('Merge Tables'));
      expect(mergeToggled, isTrue);
    });

    testWidgets('TablePanel renders merged title, member chips, and Split all', (
      tester,
    ) async {
      var splitAllTapped = false;
      String? unmergedId;
      final t4 = CafeTable(
        id: 't4',
        companyId: 'c1',
        tableNumber: 'T4',
        section: 'Main Hall',
        seatingCapacity: 5,
        isOccupied: true,
        activeSessionId: 's1',
        activePax: 10,
        primaryTableId: 't4',
        mergedTableIds: const ['t4', 't5'],
        mergedTableNames: const ['T4', 'T5'],
        mergedSeatingCapacity: 10,
      );
      final t5 = CafeTable(
        id: 't5',
        companyId: 'c1',
        tableNumber: 'T5',
        section: 'Main Hall',
        seatingCapacity: 5,
        isOccupied: true,
        activeSessionId: 's1',
        primaryTableId: 't4',
        mergedTableIds: const ['t4', 't5'],
        mergedTableNames: const ['T4', 'T5'],
        mergedSeatingCapacity: 10,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 420,
              height: 760,
              child: TablePanel(
                table: t4,
                covers: [
                  CoverSummary(
                    cover: TableCover(
                      id: 'cov1',
                      tableSessionId: 's1',
                      companyId: 'c1',
                      coverNumber: 1,
                      pax: 10,
                    ),
                    lines: [CoverLine('Masala Dosa', 4, 90)],
                    total: 360,
                    paid: false,
                  ),
                ],
                total: 360,
                loading: false,
                busy: false,
                onClose: () {},
                onAddItems: (_) {},
                onBillCover: (_) {},
                onNewCover: () {},
                onBillTable: () {},
                canMerge: true,
                mergedTables: [t4, t5],
                onMergeWithOther: () {},
                onUnmergeTable: (id) => unmergedId = id,
                onSplitAll: () => splitAllTapped = true,
              ),
            ),
          ),
        ),
      );

      expect(find.text('Table T4 + T5'), findsOneWidget);
      expect(find.text('Merged (2 tables → 1 bill)'), findsOneWidget);
      expect(find.text('T4 · 5s'), findsOneWidget);
      expect(find.text('T5 · 5s'), findsOneWidget);

      await tester.tap(find.text('Split all'));
      expect(splitAllTapped, isTrue);

      await tester.tap(find.byIcon(Icons.close_rounded).last);
      expect(unmergedId, 't5');
    });

    testWidgets('TableBillsPane shows waiter-merged T4 + T5 as 1 combined bill', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(900, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final mergedTable = CafeTable(
        id: 't4',
        companyId: 'c1',
        tableNumber: 'T4',
        seatingCapacity: 5,
        isOccupied: true,
        activeSessionId: 's1',
        primaryTableId: 't4',
        mergedTableIds: const ['t4', 't5'],
        mergedTableNames: const ['T4', 'T5'],
        mergedSeatingCapacity: 10,
      );
      final bill = CounterTableBill(
        key: 's1',
        table: mergedTable,
        sessionId: 's1',
        billNo: 'PRE-T4 + T5',
        waiterName: 'Karthik',
        waiterColor: Colors.orange,
        startedAt: DateTime.now(),
        isRunning: false,
        isHeld: false,
        isPartialCover: false,
        preBillPrintCount: 1,
        covers: [
          CounterCoverEntry(
            cover: TableCover(
              id: 'c1',
              tableSessionId: 's1',
              companyId: 'c1',
              coverNumber: 1,
              pax: 10,
            ),
            lines: [CoverLine('Masala Dosa', 4, 90)],
            rawLines: [CoverLine('Masala Dosa', 4, 90)],
            subtotal: 360,
            taxAmount: 0,
            total: 360,
            isPrinted: true,
            printCount: 1,
            startedAt: DateTime.now(),
          ),
        ],
        kots: const [],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TableBillsPane(
              waitingBills: [bill],
              runningBills: const [],
              filter: CounterTableFilter.all,
              sort: CounterTableSort.oldest,
              waiterFilter: 'all',
              searchQuery: '',
              selectedBillKey: 's1',
              selectedSingleCoverId: null,
              mergeKeys: const {},
              cozyCards: true,
              canMerge: false,
              canPullRunning: true,
              now: DateTime.now(),
              onFilterChanged: (_) {},
              onSortChanged: (_) {},
              onWaiterFilterChanged: (_) {},
              onSelectBill: (_) {},
              onSelectRunningCover: (_, _) {},
              onToggleCoverMerge: (_, _) {},
              onToggleWholeTableMerge: (_) {},
              onClearMerge: () {},
              onPullRunning: (_, {required printPreBill}) {},
              onOpenRunningInPanel: (_) {},
            ),
          ),
        ),
      );

      expect(find.text('T4 + T5'), findsOneWidget);
      expect(find.text('🔗 Merged'), findsOneWidget);
    });

    testWidgets('TablesScreen end-to-end: waiter merges T4 + T5 on floor', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      Backend.use(_FakeMergeScreenBackend());

      final waiterUser = UserProfile(
        id: 'u_waiter',
        companyId: 'c1',
        role: 'waiter',
        fullName: 'Karthik',
        employeeCode: 'W1',
        isWaiterEligible: true,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authStateProvider.overrideWith(() => _FakeAuthNotifier(waiterUser)),
            companySettingsProvider('c1').overrideWith(
              (_) async => const CompanySettings(
                companyId: 'c1',
                waiterMode: WaiterMode.ownDevice,
              ),
            ),
            companyUsersProvider('c1').overrideWith((_) async => [waiterUser]),
            companyProvider('c1').overrideWith((_) async => null),
            currentAccessProvider.overrideWithValue(
              resolveAccess(userRole: 'waiter'),
            ),
          ],
          child: const MaterialApp(home: TablesScreen(companyId: 'c1')),
        ),
      );
      await tester.pumpAndSettle();

      // Initially T4 and T5 are separate free cards
      expect(find.text('T4'), findsOneWidget);
      expect(find.text('T5'), findsOneWidget);

      // Enter Merge Mode, select T4 and T5, click Merge Only
      await tester.tap(find.text('Merge Tables'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('T4'));
      await tester.pump();
      await tester.tap(find.text('T5'));
      await tester.pump();

      expect(find.text('T4 + T5 · 10 seats'), findsOneWidget);

      await tester.tap(find.text('Merge Only'));
      await tester.pumpAndSettle();

      // Floor & Panel now show unified T4 + T5!
      expect(find.text('T4 + T5'), findsOneWidget);
      expect(find.text('Table T4 + T5'), findsOneWidget);
      expect(find.text('Merged (2 tables → 1 bill)'), findsOneWidget);
    });
  });
}
