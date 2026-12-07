import 'package:cafe/features/orders/widgets/cart_pane.dart';
import 'package:cafe/features/orders/widgets/table_panel.dart';
import 'package:cafe/features/orders/widgets/tables_floor.dart';
import 'package:cafe/features/orders/widgets/waiter_picker_dialog.dart';
import 'package:cafe/models/models.dart';
import 'package:cafe/models/waiter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

UserProfile _user({
  required String id,
  required String name,
  String role = 'waiter',
  bool isActive = true,
  bool? isWaiter,
  int? colorSlot,
  int sortOrder = 0,
}) => UserProfile.fromJson({
  'id': id,
  'company_id': 'c1',
  'user_role': role,
  'user_name': name,
  'employee_code': id.toUpperCase(),
  'user_active': isActive,
  if (isWaiter != null) 'is_waiter': isWaiter,
  if (colorSlot != null) 'color_slot': colorSlot,
  'sort_order': sortOrder,
});

CafeTable _table({
  required String id,
  required String number,
  String? allocatedWaiterId,
  bool isOccupied = false,
  String? sessionWaiterId,
  String? sessionWaiterName,
}) => CafeTable(
  id: id,
  companyId: 'c1',
  tableNumber: number,
  section: 'AC Hall',
  seatingCapacity: 4,
  allocatedWaiterId: allocatedWaiterId,
  isOccupied: isOccupied,
  activeSessionId: isOccupied ? 's-$id' : null,
  activeSessionWaiterId: sessionWaiterId,
  activeSessionWaiterName: sessionWaiterName,
  activeCoverCount: isOccupied ? 1 : 0,
  activeOrderTotal: isOccupied ? 240 : 0,
);

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('UserProfile & UserPermission waiter fields', () {
    test('separates waiter-only login role from waiter eligibility', () {
      final cashierWaiter = _user(
        id: 'u1',
        name: 'Priya',
        role: 'cashier',
        isWaiter: true,
        colorSlot: 3,
      );
      expect(cashierWaiter.isWaiter, isFalse);
      expect(cashierWaiter.isCashier, isTrue);
      expect(cashierWaiter.canBeAllocatedAsWaiter, isTrue);
      expect(cashierWaiter.colorSlot, 3);

      final waiterRole = _user(id: 'u2', name: 'Ravi', role: 'waiter');
      expect(waiterRole.isWaiter, isTrue);
      expect(waiterRole.canBeAllocatedAsWaiter, isTrue);
    });

    test('UserPermission round-trips new permissions and defaults safely', () {
      final legacy = UserPermission.fromJson({'user_id': 'u1'});
      expect(legacy.canChangeWaiter, isTrue);
      expect(legacy.canGiveDiscount, isTrue);
      expect(legacy.canCancelItems, isTrue);
      expect(legacy.canReprint, isTrue);

      final waiterDefaults = UserPermission.forRole('u2', 'waiter');
      expect(waiterDefaults.canChangeWaiter, isFalse);
      expect(waiterDefaults.canCancelItems, isFalse);

      final custom = UserPermission.fromJson({
        'user_id': 'u3',
        'can_change_waiter': false,
        'can_give_discount': true,
        'can_cancel_items': false,
        'can_reprint': true,
      });
      expect(custom.toJson()['can_change_waiter'], isFalse);
      expect(custom.toJson()['can_reprint'], isTrue);
    });
  });

  group('Waiter ordering, colours, and table resolution', () {
    test('activeWaitersFrom filters inactive/non-waiters and sorts deterministically', () {
      final list = activeWaitersFrom([
        _user(id: '1', name: 'Zara', sortOrder: 2),
        _user(id: '2', name: 'Inactive', isActive: false),
        _user(id: '3', name: 'CashierOnly', role: 'cashier', isWaiter: false),
        _user(id: '4', name: 'Ravi', sortOrder: 1),
        _user(id: '5', name: 'Priya', role: 'cashier', isWaiter: true, sortOrder: 1),
      ]);

      expect(list.map((w) => w.fullName), ['Priya', 'Ravi', 'Zara']);
    });

    test('nextWaiterColorSlot chooses lowest unused slot 1..8', () {
      final existing = [
        _user(id: '1', name: 'A', colorSlot: 1),
        _user(id: '2', name: 'B', colorSlot: 2),
        _user(id: '3', name: 'C', colorSlot: 4),
      ];
      expect(nextWaiterColorSlot(existing), 3);
      expect(
        nextWaiterColorSlot(existing, excludeUserId: '1'),
        1,
      );
    });

    test('resolveTableWaiter uses session waiter when occupied, else allocation', () {
      final waiters = [
        _user(id: 'w1', name: 'Ravi', colorSlot: 1),
        _user(id: 'w2', name: 'Priya', colorSlot: 3),
      ];

      final freeWithAlloc = _table(
        id: 't1',
        number: 'T1',
        allocatedWaiterId: 'w1',
      );
      final r1 = resolveTableWaiter(freeWithAlloc, waiters);
      expect(r1.name, 'Ravi');
      expect(r1.color, kWaiterPalette[0]);

      final busyOverride = _table(
        id: 't2',
        number: 'T2',
        allocatedWaiterId: 'w1',
        isOccupied: true,
        sessionWaiterId: 'w2',
      );
      final r2 = resolveTableWaiter(busyOverride, waiters);
      expect(r2.name, 'Priya');
      expect(r2.color, kWaiterPalette[2]);

      final unallocated = _table(id: 't3', number: 'T3');
      final r3 = resolveTableWaiter(unallocated, waiters);
      expect(r3.id, isNull);
      expect(r3.name, isNull);
      expect(r3.color, kNoWaiterColor);
    });
  });

  group('TablesFloor, TablePanel, CartPane & WaiterPickerDialog widgets', () {
    final waiters = [
      _user(id: 'w1', name: 'Ravi', colorSlot: 1, sortOrder: 1),
      _user(id: 'w2', name: 'Priya', colorSlot: 3, sortOrder: 2),
    ];
    final tables = [
      _table(id: 't1', number: 'T1', allocatedWaiterId: 'w1'),
      _table(id: 't2', number: 'T2', allocatedWaiterId: 'w2', isOccupied: true),
      _table(id: 't3', number: 'T3'),
    ];

    testWidgets('own_device mode hides waiter chips and labels', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TablesFloor(
              tables: tables,
              filter: TableFilter.all,
              onFilter: (_) {},
              selectedId: null,
              onTap: (_) {},
              showWaiterControls: false,
              waiters: waiters,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('All waiters'), findsNothing);
      expect(find.text('No waiter'), findsNothing);
      expect(find.text('Ravi'), findsNothing);
    });

    testWidgets('main_system mode shows waiter chips and dims non-matching tables', (
      tester,
    ) async {
      String? selectedFilter;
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
                showWaiterControls: true,
                waiters: waiters,
                waiterFilter: selectedFilter,
                onWaiterFilter: (w) => setState(() => selectedFilter = w),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('All waiters'), findsOneWidget);
      // Waiter names appear on both filter chips and table cards.
      expect(find.text('Ravi'), findsNWidgets(2));
      expect(find.text('Priya'), findsNWidgets(2));
      expect(find.text('No waiter'), findsNWidgets(2));

      // Tap Ravi chip -> T1 stays full opacity, T2 & T3 dim to 0.28 (not hidden).
      await tester.tap(find.text('Ravi').first);
      await tester.pumpAndSettle();

      expect(find.text('T1'), findsOneWidget);
      expect(find.text('T2'), findsOneWidget);
      expect(find.text('T3'), findsOneWidget);

      final opacities = tester
          .widgetList<AnimatedOpacity>(find.byType(AnimatedOpacity))
          .map((w) => w.opacity)
          .toList();
      expect(opacities, [1.0, 0.28, 0.28]);
    });

    testWidgets('TablePanel & CartPane show waiter row and respect canChangeWaiter', (
      tester,
    ) async {
      var changed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                Expanded(
                  child: TablePanel(
                    table: tables[1],
                    covers: const [],
                    total: 0,
                    loading: false,
                    busy: false,
                    onClose: () {},
                    onAddItems: (_) {},
                    onBillCover: (_) {},
                    onNewCover: () {},
                    onBillTable: () {},
                    showWaiterControls: true,
                    waiterName: 'Priya',
                    waiterColor: kWaiterPalette[2],
                    canChangeWaiter: true,
                    onChangeWaiter: () => changed = true,
                  ),
                ),
                Expanded(
                  child: CartPane(
                    title: 'Table T3 · Cover 1',
                    cart: const [],
                    sent: const [],
                    sentTotal: 0,
                    saving: false,
                    onChangeQty: (_, __) {},
                    onClear: () {},
                    onSend: () {},
                    onSendAndBill: () {},
                    showWaiterControls: true,
                    waiterName: null,
                    waiterColor: kNoWaiterColor,
                    canChangeWaiter: false,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Priya'), findsOneWidget);
      expect(find.text('Change'), findsOneWidget);
      expect(find.text('No waiter'), findsOneWidget);
      expect(find.text('＋ Assign'), findsNothing);

      await tester.tap(find.text('Change'));
      expect(changed, isTrue);
    });

    testWidgets('WaiterPickerDialog returns selected waiter and supports clearing', (
      tester,
    ) async {
      WaiterPickResult? picked;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  picked = await WaiterPickerDialog.show(
                    context,
                    tableName: 'T5',
                    waiters: waiters,
                    currentWaiterId: 'w1',
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Change waiter'), findsOneWidget);
      expect(find.text('Current'), findsOneWidget);
      expect(find.text('Remove waiter'), findsOneWidget);

      await tester.tap(find.text('Priya'));
      await tester.pumpAndSettle();
      expect(picked?.picked, isTrue);
      expect(picked?.waiter?.id, 'w2');
    });
  });
}
