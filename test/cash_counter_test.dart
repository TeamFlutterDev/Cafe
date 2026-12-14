import 'package:cafe/features/cash_counter/cash_counter_models.dart';
import 'package:cafe/features/cash_counter/cash_counter_store.dart';
import 'package:cafe/features/cash_counter/widgets/settled_ledger_pane.dart';
import 'package:cafe/features/cash_counter/widgets/settlement_inspector_pane.dart';
import 'package:cafe/features/cash_counter/widgets/table_bills_pane.dart';
import 'package:cafe/features/cash_counter/widgets/takeaway_board_pane.dart';
import 'package:cafe/models/access.dart';
import 'package:cafe/models/company_settings.dart';
import 'package:cafe/models/counter_billing.dart';
import 'package:cafe/models/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

CounterTableBill _sampleBill({
  required String key,
  required String sessionId,
  required String tableNo,
  bool isRunning = false,
  List<CounterCoverEntry>? covers,
  List<KotMaster>? kots,
}) {
  final t = CafeTable(
    id: 'tbl-$tableNo',
    companyId: 'c1',
    tableNumber: tableNo,
    isOccupied: true,
    activeSessionId: sessionId,
  );
  return CounterTableBill(
    key: key,
    table: t,
    sessionId: sessionId,
    billNo: isRunning ? 'RUN-$tableNo' : 'PRE-$tableNo',
    waiterName: 'Arjun',
    waiterId: 'w1',
    waiterColor: Colors.deepOrange,
    startedAt: DateTime(2026, 12, 14, 12, 0),
    isRunning: isRunning,
    isHeld: false,
    isPartialCover: false,
    preBillPrintCount: isRunning ? 0 : 1,
    covers: covers ??
        [
          CounterCoverEntry(
            cover: TableCover(
              id: '$sessionId-c1',
              tableSessionId: sessionId,
              companyId: 'c1',
              coverNumber: 1,
            ),
            lines: const [
              CoverLine('Butter Chicken', 1, 320, gstRate: 5, isTaxable: true),
            ],
            rawLines: const [
              CoverLine('Butter Chicken', 1, 320, gstRate: 5, isTaxable: true),
            ],
            subtotal: 320,
            taxAmount: 16,
            total: 336,
            isPrinted: !isRunning,
            printCount: isRunning ? 0 : 1,
          ),
        ],
    kots: kots ??
        [
          KotMaster(
            id: 'k-$sessionId',
            companyId: 'c1',
            billId: 'b-$sessionId',
            tableSessionId: sessionId,
            tableName: tableNo,
            kotNumber: 'K-101',
            status: KotStatus.done,
            createdBy: 'w1',
            items: [
              KotItem(
                id: 'ki-1',
                kotId: 'k-$sessionId',
                itemNameSnapshot: 'Butter Chicken',
                qty: 1,
                status: KotItemStatus.done,
              ),
            ],
          ),
        ],
  );
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  group('Cash Counter RBAC & UBAC (cc.*)', () {
    test('built-in roles expose expected cc.* permissions', () {
      final cashier = resolveAccess(userRole: 'cashier');
      expect(cashier.can('cc.view'), isTrue);
      expect(cashier.can('cc.settle'), isTrue);
      expect(cashier.can('cc.merge'), isTrue);
      expect(cashier.can('cc.takeaway'), isTrue);
      expect(cashier.can('cc.packHandover'), isTrue);
      expect(cashier.can('cc.pullRunning'), isTrue);
      expect(cashier.can('cc.discount'), isTrue);
      expect(cashier.level('cc.hold'), AccessLevel.ask);
      expect(cashier.level('cc.compVoid'), AccessLevel.ask);

      final waiter = resolveAccess(userRole: 'waiter');
      expect(waiter.can('cc.view'), isFalse);
      expect(waiter.can('cc.settle'), isFalse);

      final manager = resolveAccess(userRole: 'manager');
      expect(manager.can('cc.compVoid'), isTrue);
      expect(manager.allows('cc.compVoid'), isTrue);
    });

    test('UBAC user overrides apply cleanly on top of role', () {
      final customCashier = resolveAccess(
        userRole: 'cashier',
        overrides: {
          'cc.compVoid': AccessLevel.allow,
          'cc.merge': AccessLevel.deny,
        },
      );
      expect(customCashier.allows('cc.compVoid'), isTrue);
      expect(customCashier.can('cc.compVoid'), isTrue);
      expect(customCashier.can('cc.merge'), isFalse);
    });
  });

  group('Cover-wise merge & CashCounterStore', () {
    test('computeTargetsTotals merges selected covers across two tables', () {
      final t1 = _sampleBill(key: 's1', sessionId: 's1', tableNo: 'T-01');
      final t4 = _sampleBill(
        key: 's4',
        sessionId: 's4',
        tableNo: 'T-04',
        covers: [
          CounterCoverEntry(
            cover: TableCover(
              id: 's4-c2',
              tableSessionId: 's4',
              companyId: 'c1',
              coverNumber: 2,
            ),
            lines: const [
              CoverLine('Garlic Naan', 2, 90, gstRate: 5, isTaxable: true),
            ],
            rawLines: const [
              CoverLine('Garlic Naan', 2, 90, gstRate: 5, isTaxable: true),
            ],
            subtotal: 180,
            taxAmount: 9,
            total: 189,
            isPrinted: true,
            printCount: 1,
          ),
        ],
      );

      final totals = computeTargetsTotals(
        targets: [
          CounterTargetCover(bill: t1, cover: t1.covers.first),
          CounterTargetCover(bill: t4, cover: t4.covers.first),
        ],
        discountKind: DiscountKind.percent,
        discountValue: 10,
        gstType: GstType.regular,
        roundOffMode: RoundOffMode.nearest1,
      );

      expect(totals.lines.length, 2);
      expect(totals.subtotal, 500);
      expect(totals.discountAmount, 50);
      expect(totals.taxTotal, closeTo(22.5, 0.1));
      expect(totals.total, 473);
    });

    test('CashCounterStore persists held, pulled covers, and takeaway state', () async {
      SharedPreferences.setMockInitialValues({});
      final ticket = TakeawayOrderTicket(
        id: 'tw-1',
        billId: 'b-tw-1',
        token: '#TW-01',
        billNumber: 'TW-001',
        customerName: 'Ramesh',
        paymentMode: 'upi',
        subtotal: 200,
        taxAmount: 10,
        packingCharge: 20,
        total: 230,
        createdAt: DateTime(2026, 12, 14, 12, 5),
        stage: TakeawayPackStage.readyToPack,
        kotNumber: 'K-TW-01',
        items: const [TakeawayTicketItem(name: 'Masala Dosa', qty: 2, rate: 100)],
      );
      await CashCounterStore.save(
        'c1',
        CashCounterLocalState(
          heldSessionKeys: const {'s1'},
          pulledCoverIds: const {'s2-c1'},
          takeaways: [ticket],
          nextTokenSeq: 2,
          mergedBillTags: const {'b-m1': 'T-01·C1 + T-04·C2'},
          compOrVoidTags: const {'b-v1': 'VOID'},
        ),
      );
      final loaded = await CashCounterStore.load('c1');
      expect(loaded.heldSessionKeys, {'s1'});
      expect(loaded.pulledCoverIds, {'s2-c1'});
      expect(loaded.nextTokenSeq, 2);
      expect(loaded.takeaways.single.token, '#TW-01');
      expect(loaded.takeaways.single.stage, TakeawayPackStage.readyToPack);
      expect(loaded.mergedBillTags['b-m1'], 'T-01·C1 + T-04·C2');
      expect(loaded.compOrVoidTags['b-v1'], 'VOID');
    });
  });

  group('Cash Counter Widgets', () {
    testWidgets('TableBillsPane toggles Running view in-screen and handles cover pick',
        (tester) async {
      CounterTableFilter filter = CounterTableFilter.all;
      String? pickedCoverId;

      final waiting = _sampleBill(key: 's1', sessionId: 's1', tableNo: 'T-01');
      final running = _sampleBill(
        key: 's2:running',
        sessionId: 's2',
        tableNo: 'T-02',
        isRunning: true,
        covers: [
          CounterCoverEntry(
            cover: TableCover(
              id: 's2-c1',
              tableSessionId: 's2',
              companyId: 'c1',
              coverNumber: 1,
            ),
            lines: const [CoverLine('Dosa', 1, 120)],
            rawLines: const [CoverLine('Dosa', 1, 120)],
            subtotal: 120,
            taxAmount: 0,
            total: 120,
            isPrinted: false,
            printCount: 0,
          ),
          CounterCoverEntry(
            cover: TableCover(
              id: 's2-c2',
              tableSessionId: 's2',
              companyId: 'c1',
              coverNumber: 2,
            ),
            lines: const [CoverLine('Idli', 2, 60)],
            rawLines: const [CoverLine('Idli', 2, 60)],
            subtotal: 120,
            taxAmount: 0,
            total: 120,
            isPrinted: false,
            printCount: 0,
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => TableBillsPane(
                waitingBills: [waiting],
                runningBills: [running],
                filter: filter,
                sort: CounterTableSort.oldest,
                waiterFilter: 'all',
                searchQuery: '',
                selectedBillKey: 's2:running',
                selectedSingleCoverId: pickedCoverId,
                mergeKeys: const {},
                cozyCards: true,
                canMerge: true,
                canPullRunning: true,
                now: DateTime(2026, 12, 14, 12, 10),
                onFilterChanged: (f) => setState(() => filter = f),
                onSortChanged: (_) {},
                onWaiterFilterChanged: (_) {},
                onSelectBill: (_) {},
                onSelectRunningCover: (_, c) =>
                    setState(() => pickedCoverId = c.cover.id),
                onToggleCoverMerge: (_, _) {},
                onToggleWholeTableMerge: (_) {},
                onClearMerge: () {},
                onPullRunning: (_, {required printPreBill}) {},
                onOpenRunningInPanel: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('T-01'), findsOneWidget);
      await tester.tap(find.textContaining('Running (1)'));
      await tester.pumpAndSettle();
      expect(find.text('T-02'), findsOneWidget);

      await tester.tap(find.textContaining('C1 · ₹120'));
      await tester.pumpAndSettle();
      expect(pickedCoverId, 's2-c1');
    });

    testWidgets('SettlementInspectorPane hides Disc until toggled, shows KOT legend, has no Split Equal',
        (tester) async {
      bool discEnabled = false;
      final bill = _sampleBill(key: 's1', sessionId: 's1', tableNo: 'T-01');
      final targets = [CounterTargetCover(bill: bill, cover: bill.covers.first)];
      final totals = computeTargetsTotals(
        targets: targets,
        discountKind: DiscountKind.percent,
        discountValue: 0,
        gstType: GstType.regular,
        roundOffMode: RoundOffMode.nearest1,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 410,
              height: 760,
              child: StatefulBuilder(
                builder: (context, setState) => SettlementInspectorPane(
                  targets: targets,
                  isMerged: false,
                  totals: totals,
                  settings: CompanySettings.defaultsFor('c1'),
                  selectedSingleCoverId: null,
                  discEnabled: discEnabled,
                  discKind: DiscountKind.percent,
                  discValue: 0,
                  payMode: 'CASH',
                  canDiscount: true,
                  canSettle: true,
                  canHold: true,
                  canCompVoid: true,
                  canReprint: true,
                  canPullRunning: true,
                  busy: false,
                  now: DateTime(2026, 12, 14, 12, 10),
                  onSelectCover: (_) {},
                  onToggleDiscount: () =>
                      setState(() => discEnabled = !discEnabled),
                  onDiscKindChanged: (_) {},
                  onDiscValueChanged: (_) {},
                  onPayModeChanged: (_) {},
                  onClearMerge: () {},
                  onToggleHold: (_) {},
                  onMarkComp: (_) {},
                  onVoidBill: (_) {},
                  onShowQr: (_, _) {},
                  onPreviewPrint: () {},
                  onPrintAndMoveToWaiting: (_) {},
                  onMarkPaid: (_, _, _) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Split Equal'), findsNothing);
      expect(find.text('Disc:'), findsNothing);

      await tester.tap(find.text('% Disc'));
      await tester.pumpAndSettle();
      expect(find.text('Disc:'), findsOneWidget);

      await tester.tap(find.textContaining('KOTs (1)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Green = Ready'), findsOneWidget);
      expect(find.textContaining('🖨 = Bill Printed'), findsOneWidget);
    });

    testWidgets('TakeawayBoardPane renders 3-stage Grouped Board and visible items',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final tickets = [
        TakeawayOrderTicket(
          id: 't1',
          billId: 'b1',
          token: '#TW-01',
          billNumber: 'TW-001',
          customerName: 'Karthik',
          paymentMode: 'upi',
          subtotal: 180,
          taxAmount: 9,
          packingCharge: 0,
          total: 189,
          createdAt: DateTime(2026, 12, 14, 12, 0),
          stage: TakeawayPackStage.pending,
          kotNumber: 'K-TW-01',
          items: const [
            TakeawayTicketItem(name: 'Paneer Tikka Roll', qty: 2, rate: 90),
          ],
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 1100,
              height: 680,
              child: TakeawayBoardPane(
                tickets: tickets,
                kotsByNumber: const {},
                viewMode: TakeawayViewMode.grouped,
                sort: TakeawaySort.oldest,
                searchQuery: '',
                canCreate: true,
                canPackHandover: true,
                canReprint: true,
                now: DateTime(2026, 12, 14, 12, 10),
                onViewModeChanged: (_) {},
                onSortChanged: (_) {},
                onNewTakeaway: () {},
                onAdvanceStage: (_, _) {},
                onViewSlip: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('1. Cooking (Paid ✓)'), findsOneWidget);
      expect(find.text('2. Ready to Pack'), findsOneWidget);
      expect(find.text('3. Packed · Pickup Ready'), findsOneWidget);
      expect(find.text('#TW-01'), findsOneWidget);
      expect(
        find.textContaining('Paneer Tikka Roll', findRichText: true),
        findsOneWidget,
      );
    });

    testWidgets('SettledLedgerPane renders MERGED tag and filters time',
        (tester) async {
      final now = DateTime(2026, 12, 14, 14, 0);
      final bills = [
        Bill(
          id: 'b-merge',
          companyId: 'c1',
          billNumber: 'INV-101',
          subtotal: 500,
          taxAmount: 25,
          discountAmount: 0,
          totalAmount: 525,
          paymentMode: 'upi',
          status: 'paid',
          tableName: 'T-01',
          createdAt: now.subtract(const Duration(minutes: 10)),
        ),
        Bill(
          id: 'b-old',
          companyId: 'c1',
          billNumber: 'INV-090',
          subtotal: 200,
          taxAmount: 10,
          discountAmount: 0,
          totalAmount: 210,
          paymentMode: 'cash',
          status: 'paid',
          tableName: 'T-03',
          createdAt: now.subtract(const Duration(hours: 3)),
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SettledLedgerPane(
              bills: bills,
              mergedTags: const {'b-merge': 'T-01·C1 + T-04·C2'},
              compVoidTags: const {},
              takeawaysByBillId: const {},
              filterKind: SettledFilterKind.all,
              timeFilter: SettledTimeFilter.last30m,
              searchQuery: '',
              canReprint: true,
              now: now,
              onFilterKindChanged: (_) {},
              onTimeFilterChanged: (_) {},
              onReprintBill: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('INV-101'), findsOneWidget);
      expect(find.text('MERGED'), findsOneWidget);
      expect(find.text('T-01·C1 + T-04·C2'), findsOneWidget);
      expect(find.text('INV-090'), findsNothing);
    });
  });
}
