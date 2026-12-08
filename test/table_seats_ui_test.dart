import 'package:cafe/features/orders/widgets/cart_pane.dart';
import 'package:cafe/features/orders/widgets/counter_floor.dart';
import 'package:cafe/features/orders/widgets/counter_order_view.dart';
import 'package:cafe/features/orders/widgets/counter_table_panel.dart';
import 'package:cafe/features/orders/widgets/table_panel.dart';
import 'package:cafe/features/orders/widgets/tables_floor.dart';
import 'package:cafe/models/counter_billing.dart';
import 'package:cafe/models/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  CafeTable table({
    String id = 't1',
    String no = 'T1',
    int seats = 4,
    bool occupied = false,
    int covers = 0,
    int activePax = 0,
  }) => CafeTable(
    id: id,
    companyId: 'c1',
    tableNumber: no,
    section: 'Main Hall',
    seatingCapacity: seats,
    isOccupied: occupied,
    activeCoverCount: covers,
    activePax: activePax,
    activeOrderTotal: occupied ? 480 : 0,
  );

  test('CafeTable parses active_pax and falls back to activeCoverCount', () {
    final withPax = CafeTable.fromJson({
      'id': 't1',
      'company_id': 'c1',
      'table_number': 'T1',
      'seating_capacity': 4,
      'is_occupied': true,
      'active_cover_count': 1,
      'active_pax': 3,
    });
    expect(withPax.activePax, 3);
    expect(withPax.effectiveActivePax, 3);

    final withoutPax = CafeTable.fromJson({
      'id': 't2',
      'company_id': 'c1',
      'table_number': 'T2',
      'seating_capacity': 6,
      'is_occupied': true,
      'active_cover_count': 2,
    });
    expect(withoutPax.activePax, 0);
    expect(withoutPax.effectiveActivePax, 2);
  });

  testWidgets('CounterFloor shows chair icon, seat counts, and handles 12-seat tiles cleanly', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CounterFloor(
            tables: [
              table(id: 't1', no: 'T1', seats: 4),
              table(
                id: 't2',
                no: 'T2',
                seats: 4,
                occupied: true,
                covers: 1,
                activePax: 3,
              ),
              table(
                id: 't3',
                no: 'T3',
                seats: 12,
                occupied: true,
                covers: 2,
                activePax: 14,
              ),
            ],
            waiters: const [],
            waiterFilter: null,
            onWaiterFilter: (_) {},
            selectedId: null,
            onTap: (_) {},
            onJump: (_) {},
          ),
        ),
      ),
    );

    expect(find.text('3 tables · 🪑 20 seats'), findsOneWidget);
    expect(find.text('🪑 4'), findsOneWidget);
    expect(find.text('Tap to order'), findsOneWidget);
    expect(find.text('🪑 3/4'), findsOneWidget);
    expect(find.text('🪑 14/12'), findsOneWidget);
    expect(find.text('+7'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('CounterTablePanel shows seats allowed and occupied guests', (
    tester,
  ) async {
    final t = table(id: 't2', no: 'T2', seats: 4, occupied: true, covers: 1);
    final cover = CoverSummary(
      cover: TableCover(
        id: 'cov1',
        companyId: 'c1',
        tableSessionId: 's1',
        coverNumber: 1,
        pax: 3,
      ),
      lines: const [],
      total: 480,
      paid: false,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 420,
            child: CounterTablePanel(
              table: t,
              covers: [cover],
              total: 480,
              loading: false,
              busy: false,
              onClose: () {},
              onAddItems: (_) {},
              onEditSent: (_) {},
              onBillCover: (_) {},
              onNewCover: () {},
              onBillTable: () {},
              onReprintCover: (_) {},
              waiterColor: Colors.grey,
            ),
          ),
        ),
      ),
    );

    expect(find.text('🪑 4 seats allowed'), findsOneWidget);
    expect(find.text('Main Hall · 3 of 4 seats occupied'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('CounterTicket shows seat limit and non-blocking warning when guests exceed seats', (
    tester,
  ) async {
    int pax = 3;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SizedBox(
              width: 400,
              child: CounterTicket(
                title: 'T2 · Cover 1',
                isNewCover: true,
                waiterName: 'Arun',
                waiterColor: Colors.blue,
                canChangeWaiter: false,
                onChangeWaiter: () {},
                pax: pax,
                seatingCapacity: 4,
                onChangePax: (v) => setState(() => pax = v),
                cart: const [],
                sent: const [],
                sentTotal: 0,
                editingSent: false,
                editedSentQty: const {},
                diff: const SentItemDiff(
                  cancelledLines: [],
                  addedLines: [],
                  updatedLines: [],
                ),
                saving: false,
                onChangeQty: (_, _) {},
                onEditSent: null,
                onChangeSentQty: (_, _) {},
                onSend: () {},
                onBill: () {},
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('🪑 4 seats'), findsOneWidget);
    expect(find.text('(3 of 4 seats)'), findsOneWidget);
    expect(find.textContaining('More guests'), findsNothing);

    await tester.tap(find.text('+'));
    await tester.pump();
    await tester.tap(find.text('+'));
    await tester.pump();

    expect(find.text('🪑 5/4 seats'), findsOneWidget);
    expect(find.text('(5 of 4 seats)'), findsOneWidget);
    expect(
      find.text(
        '⚠ More guests (5) than table\'s 4 seats allowed — still allowed to save.',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('CartPane shows chair icon seat count and over-seat hint', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 380,
            child: CartPane(
              title: 'Table T2 · Cover 1',
              cart: const [],
              sent: const [],
              sentTotal: 0,
              saving: false,
              onChangeQty: (_, _) {},
              onClear: () {},
              onSend: () {},
              onSendAndBill: () {},
              showPaxControl: true,
              pax: 5,
              seatingCapacity: 4,
              onChangePax: (_) {},
            ),
          ),
        ),
      ),
    );

    expect(find.text('Table T2 · Cover 1 · 🪑 4 seats'), findsOneWidget);
    expect(find.text('· 🪑 5/4'), findsOneWidget);
    expect(
      find.text('⚠ More guests (5) than table\'s 4 seats allowed'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Own-device TablesFloor and TablePanel show chair icon with seat count', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final t = table(id: 't1', no: 'T1', seats: 4);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              Expanded(
                child: TablesFloor(
                  tables: [t],
                  filter: TableFilter.all,
                  onFilter: (_) {},
                  selectedId: null,
                  onTap: (_) {},
                  showWaiterControls: false,
                  waiters: const [],
                  waiterFilter: null,
                  onWaiterFilter: (_) {},
                ),
              ),
              SizedBox(
                width: 380,
                child: TablePanel(
                  table: t,
                  covers: const [],
                  total: 0,
                  loading: false,
                  busy: false,
                  onClose: () {},
                  onAddItems: (_) {},
                  onEditSent: (_) {},
                  onBillCover: (_) {},
                  onNewCover: () {},
                  onBillTable: () {},
                  onReprintCover: (_) {},
                  waiterColor: Colors.grey,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('🪑 4 seats · Small'), findsOneWidget);
    expect(find.text('Main Hall · Small · 🪑 4 seats'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
