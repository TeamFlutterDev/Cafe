import 'package:cafe/core/services/device_settings_service.dart';
import 'package:cafe/features/orders/widgets/counter_floor.dart';
import 'package:cafe/features/orders/widgets/counter_table_panel.dart';
import 'package:cafe/features/orders/widgets/table_panel.dart';
import 'package:cafe/features/orders/widgets/tables_floor.dart';
import 'package:cafe/models/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  CafeTable mkTable({
    required String id,
    required String no,
    String section = 'Main Hall',
    int seats = 4,
    bool occupied = false,
    int covers = 0,
    int pax = 0,
    double total = 0,
    String? waiterId,
  }) => CafeTable(
    id: id,
    companyId: 'c1',
    tableNumber: no,
    section: section,
    seatingCapacity: seats,
    isOccupied: occupied,
    activeCoverCount: covers,
    activePax: pax,
    activeOrderTotal: total,
    allocatedWaiterId: waiterId,
  );

  test('CafeTable computes remainingSeats, hasFreeSeats, and overCapacityGuests', () {
    final partial = mkTable(
      id: 't4',
      no: 'T4',
      seats: 4,
      occupied: true,
      covers: 1,
      pax: 2,
    );
    expect(partial.remainingSeats, 2);
    expect(partial.hasFreeSeats, isTrue);
    expect(partial.overCapacityGuests, 0);

    final full = mkTable(
      id: 't5',
      no: 'T5',
      seats: 4,
      occupied: true,
      covers: 1,
      pax: 4,
    );
    expect(full.remainingSeats, 0);
    expect(full.hasFreeSeats, isFalse);

    final over = mkTable(
      id: 't6',
      no: 'T6',
      seats: 4,
      occupied: true,
      covers: 1,
      pax: 6,
    );
    expect(over.remainingSeats, 0);
    expect(over.hasFreeSeats, isFalse);
    expect(over.overCapacityGuests, 2);

    final empty = mkTable(id: 't1', no: 'T1', seats: 6);
    expect(empty.remainingSeats, 6);
    expect(empty.hasFreeSeats, isTrue);
  });

  test('DeviceSettingsService persists and clamps tableCardWidth', () async {
    SharedPreferences.setMockInitialValues({});
    final initial = await DeviceSettingsService.load();
    expect(initial.tableCardWidth, 176);

    await DeviceSettingsService.save(initial.copyWith(tableCardWidth: 120));
    final reloaded = await DeviceSettingsService.load();
    expect(reloaded.tableCardWidth, 120);

    await DeviceSettingsService.save(initial.copyWith(tableCardWidth: 50));
    expect((await DeviceSettingsService.load()).tableCardWidth, 116);
  });

  testWidgets('TablesFloor scales 44 tables manually with XS/Compact/Std/Lg and no overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final tables = [
      for (var i = 1; i <= 44; i++)
        mkTable(
          id: 't$i',
          no: 'T$i',
          section: i <= 22 ? 'AC Hall' : 'Garden',
          seats: 4,
          occupied: i.isEven,
          covers: i.isEven ? 1 : 0,
          pax: i.isEven ? 2 : 0,
          total: i.isEven ? 420 : 0,
        ),
    ];

    double cardWidth = 184;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: TablesFloor(
              tables: tables,
              filter: TableFilter.all,
              onFilter: (_) {},
              selectedId: null,
              onTap: (_) {},
              cardMinWidth: cardWidth,
              onCardMinWidthChanged: (w) => setState(() => cardWidth = w),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('CARD SIZE'), findsOneWidget);
    expect(find.text('184px · 7 cols'), findsOneWidget);

    await tester.tap(find.text('XS'));
    await tester.pumpAndSettle();
    expect(cardWidth, 120);
    expect(find.text('120px · 10 cols'), findsOneWidget);

    await tester.tap(find.text('Compact'));
    await tester.pumpAndSettle();
    expect(cardWidth, 148);
    expect(find.text('148px · 8 cols'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pumpAndSettle();
    expect(cardWidth, 164);

    expect(tester.takeException(), isNull);
  });

  testWidgets('TablesFloor hides non-matching tables on Available/Seats free & shows free seats', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final tables = [
      mkTable(id: 't1', no: 'T1', section: 'Hall', seats: 4),
      mkTable(
        id: 't4',
        no: 'T4',
        section: 'Hall',
        seats: 4,
        occupied: true,
        covers: 1,
        pax: 2,
        total: 640,
      ),
      mkTable(
        id: 't5',
        no: 'T5',
        section: 'Garden',
        seats: 4,
        occupied: true,
        covers: 1,
        pax: 4,
        total: 920,
      ),
    ];

    TableFilter filter = TableFilter.all;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: TablesFloor(
              tables: tables,
              filter: filter,
              onFilter: (f) => setState(() => filter = f),
              selectedId: null,
              onTap: (_) {},
              showRunningTotal: false,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Non-admin does not see Running total.
    expect(find.text('Running total'), findsNothing);

    // Table-wise remaining free seats shown accurately.
    expect(find.text('4 free'), findsOneWidget);
    expect(find.text('2 free · 2/4'), findsOneWidget);
    expect(find.text('Full · 4/4'), findsOneWidget);

    // Click Available -> occupied tables & empty Garden section are completely hidden (no greyed cards).
    await tester.tap(find.text('Available'));
    await tester.pumpAndSettle();
    expect(find.text('T1'), findsOneWidget);
    expect(find.text('T4'), findsNothing);
    expect(find.text('T5'), findsNothing);
    expect(find.text('Garden'), findsNothing);

    // Click Seats free -> both T1 (4 free) and partially-occupied T4 (2 free) appear; full T5 stays hidden.
    await tester.tap(find.text('Seats free'));
    await tester.pumpAndSettle();
    expect(find.text('T1'), findsOneWidget);
    expect(find.text('T4'), findsOneWidget);
    expect(find.text('T5'), findsNothing);
  });

  testWidgets('TablesFloor shows Running total only when showRunningTotal is true (Admin)', (
    tester,
  ) async {
    final tables = [
      mkTable(
        id: 't4',
        no: 'T4',
        seats: 4,
        occupied: true,
        covers: 1,
        pax: 2,
        total: 640,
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
            showRunningTotal: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Running total'), findsOneWidget);
    expect(find.text('₹640'), findsWidgets);
  });

  testWidgets('TablesFloor and CounterFloor place Card Size control above Running total', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final tables = [
      mkTable(
        id: 't4',
        no: 'T4',
        seats: 6,
        occupied: true,
        covers: 1,
        pax: 5,
        total: 1450,
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CounterFloor(
            tables: tables,
            waiters: const [],
            waiterFilter: null,
            onWaiterFilter: (_) {},
            selectedId: null,
            onTap: (_) {},
            onJump: (_) {},
            adminExtras: true,
            cardMinWidth: 148,
            onCardMinWidthChanged: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final cardSizeY = tester.getCenter(find.text('CARD SIZE')).dy;
    final statusChipY = tester.getCenter(find.text('Occupied')).dy;
    final runningTotalY = tester.getCenter(find.text('Running total')).dy;
    expect(cardSizeY, lessThan(runningTotalY));
    expect((cardSizeY - statusChipY).abs(), lessThan(24));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TablesFloor(
            tables: tables,
            filter: TableFilter.all,
            onFilter: (_) {},
            selectedId: null,
            onTap: (_) {},
            showRunningTotal: true,
            cardMinWidth: 148,
            onCardMinWidthChanged: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester.getCenter(find.text('CARD SIZE')).dy,
      lessThan(tester.getCenter(find.text('Running total')).dy),
    );
  });

  testWidgets('CounterFloor hides non-matching tables when Available is clicked and shows free seats', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final waiters = [
      UserProfile(
        id: 'w1',
        companyId: 'c1',
        role: 'waiter',
        fullName: 'Ravi',
        employeeCode: 'W1',
        isWaiterEligible: true,
      ),
    ];
    final tables = [
      mkTable(id: 't1', no: 'T1', section: 'Hall', seats: 4, waiterId: 'w1'),
      mkTable(
        id: 't4',
        no: 'T4',
        section: 'Garden',
        seats: 4,
        occupied: true,
        covers: 1,
        pax: 2,
        total: 640,
        waiterId: 'w1',
      ),
    ];

    TableFilter filter = TableFilter.all;
    double cardWidth = 160;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: CounterFloor(
              tables: tables,
              waiters: waiters,
              waiterFilter: null,
              onWaiterFilter: (_) {},
              selectedId: null,
              onTap: (_) {},
              onJump: (_) {},
              adminExtras: true,
              filter: filter,
              onFilter: (f) => setState(() => filter = f),
              cardMinWidth: cardWidth,
              onCardMinWidthChanged: (w) => setState(() => cardWidth = w),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // T4 has 2 of 4 guests seated -> 2 free (on both tile and GARDEN section badge).
    expect(find.text('2 free'), findsNWidgets(2));
    expect(find.text('4 free'), findsWidgets);

    // Click Available -> T4 and its Garden section disappear completely (no grey cards).
    await tester.tap(find.text('Available'));
    await tester.pumpAndSettle();
    expect(find.text('T1'), findsOneWidget);
    expect(find.text('T4'), findsNothing);
    expect(find.text('GARDEN'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('TablePanel and CounterTablePanel display remaining free seats', (
    tester,
  ) async {
    final t = mkTable(
      id: 't4',
      no: 'T4',
      seats: 4,
      occupied: true,
      covers: 1,
      pax: 2,
      total: 640,
    );
    final cover = CoverSummary(
      cover: TableCover(
        id: 'c1',
        companyId: 'c1',
        tableSessionId: 's1',
        coverNumber: 1,
        pax: 2,
      ),
      lines: const [],
      total: 640,
      paid: false,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              SizedBox(
                width: 380,
                child: TablePanel(
                  table: t,
                  covers: [cover],
                  total: 640,
                  loading: false,
                  busy: false,
                  onClose: () {},
                  onAddItems: (_) {},
                  onBillCover: (_) {},
                  onNewCover: () {},
                  onBillTable: () {},
                ),
              ),
              SizedBox(
                width: 380,
                child: CounterTablePanel(
                  table: t,
                  covers: [cover],
                  total: 640,
                  loading: false,
                  busy: false,
                  onClose: () {},
                  onAddItems: (_) {},
                  onEditSent: (_) {},
                  onBillCover: (_) {},
                  onNewCover: () {},
                  onBillTable: () {},
                  onReprintCover: (_) {},
                  waiterColor: Colors.blue,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Total'), findsNWidgets(2));
    expect(find.text('Covers'), findsNWidgets(2));
    expect(find.text('Seats free'), findsNWidgets(2));
    expect(find.text('New cover for another guest (2 free)'), findsOneWidget);
    expect(find.text('2 seats free'), findsNWidgets(2));
    expect(find.text('2 seated out of 4 available seats'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });
}
