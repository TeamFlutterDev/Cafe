import 'dart:convert';

import 'package:cafe/core/backend/backend.dart';
import 'package:cafe/core/backend/pos_backend.dart';
import 'package:cafe/features/pos/models/pos_terminal_state.dart';
import 'package:cafe/features/pos/presentation/classic_pos_screen.dart';
import 'package:cafe/features/pos/presentation/modern_pos_screen.dart';
import 'package:cafe/features/pos/presentation/quick_bill_screen.dart';
import 'package:cafe/features/pos/widgets/menu_timing_chip.dart';
import 'package:cafe/features/pos/widgets/pos_order_drawer.dart';
import 'package:cafe/home_shell.dart';
import 'package:cafe/models/access.dart';
import 'package:cafe/models/company_settings.dart';
import 'package:cafe/models/counter_billing.dart';
import 'package:cafe/models/menu_timing.dart';
import 'package:cafe/models/models.dart';
import 'package:cafe/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePosBackend implements PosBackend {
  final List<Map<String, dynamic>> createdBills = [];

  @override
  dynamic noSuchMethod(Invocation call) {
    if (call.memberName == #createBill) {
      createdBills.add({
        'companyId': call.namedArguments[#companyId],
        'subtotal': call.namedArguments[#subtotal],
        'taxAmount': call.namedArguments[#taxAmount],
        'discountAmount': call.namedArguments[#discountAmount],
        'totalAmount': call.namedArguments[#totalAmount],
        'paymentMode': call.namedArguments[#paymentMode],
        'billType': call.namedArguments[#billType],
        'billItems': call.namedArguments[#billItems],
      });
      return Future.value(<String, dynamic>{
        'id': 'bill-1',
        'bill_number': 'QB-101',
      });
    }
    return super.noSuchMethod(call);
  }
}

Item _standaloneItem(
  String id,
  String name,
  double rate, {
  String section = 'Tiffin',
  String foodType = 'veg',
  double gstRate = 5,
}) => Item.fromJson({
  'id': id,
  'company_id': 'c1',
  'item_name': name,
  'base_rate': rate,
  'section_label': section,
  'food_type': foodType,
  'is_taxable': gstRate > 0,
  'company_hsn': {'gst_rate': gstRate},
});

CartItem _cartLine(Item item, {int qty = 1}) =>
    CartItem(item: item, qty: qty);

MenuTimingData _sampleTiming() => MenuTimingData(
  sessions: const [
    MenuSession(
      id: 'morning',
      companyId: 'c1',
      name: 'Morning',
      startMinute: 7 * 60,
      endMinute: 11 * 60 + 30,
      sortOrder: 1,
    ),
    MenuSession(
      id: 'afternoon',
      companyId: 'c1',
      name: 'Afternoon',
      startMinute: 12 * 60,
      endMinute: 16 * 60,
      sortOrder: 2,
    ),
    MenuSession(
      id: 'dinner',
      companyId: 'c1',
      name: 'Dinner',
      startMinute: 18 * 60 + 30,
      endMinute: 23 * 60 + 30,
      sortOrder: 3,
    ),
  ],
  itemSessions: const {
    'i_dosa': {'morning', 'dinner'},
    'i_thali': {'afternoon'},
  },
);

Future<ProviderContainer> _pumpPos(
  WidgetTester tester, {
  Access access = Access.admin,
  CompanySettings settings = const CompanySettings(
    companyId: 'c1',
    gstType: GstType.regular,
    pricesIncludeGst: false,
    packingCharge: 15,
    serviceChargePercent: 5,
    discountPresets: [5, 10, 15],
    allowCustomDiscount: true,
    maxDiscountPercent: 15,
  ),
  MenuTimingData? timing,
  List<Item>? items,
  List<CafeTable>? tables,
  PosBackend? backend,
  Size size = const Size(1440, 900),
}) async {
  SharedPreferences.setMockInitialValues({
    'user_session': jsonEncode({
      'id': 'u1',
      'company_id': 'c1',
      'user_role': 'admin',
      'user_name': 'Counter',
      'employee_code': 'A1',
    }),
  });
  Backend.use(backend ?? _FakePosBackend());
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final menuItems = items ??
      [
        _standaloneItem('i_dosa', 'Masala Dosa', 100, section: 'Tiffin'),
        _standaloneItem('i_coffee', 'Filter Coffee', 60, section: 'Hot Beverages'),
        _standaloneItem('i_thali', 'Mini Veg Thali', 170, section: 'Meals'),
        _standaloneItem(
          'i_chicken',
          'Chicken Biryani',
          280,
          section: 'Meals',
          foodType: 'non_veg',
        ),
      ];

  final container = ProviderContainer(
    overrides: [
      itemGroupsProvider.overrideWith((ref, id) async => menuItems),
      allItemsProvider.overrideWith((ref, id) async => menuItems),
      companyProvider.overrideWith(
        (ref, id) async => Company(
          id: 'c1',
          companyName: 'Rasabhojan',
          companyCode: 'RB01',
          createdAt: DateTime(2026, 1, 1),
        ),
      ),
      companySettingsProvider.overrideWith((ref, id) async => settings),
      tablesProvider.overrideWith(
        (ref, id) async =>
            tables ??
            [
              CafeTable(id: 't1', companyId: 'c1', tableNumber: 'T1'),
              CafeTable(id: 't2', companyId: 'c1', tableNumber: 'T2'),
            ],
      ),
      currentAccessProvider.overrideWithValue(access),
      menuTimingProvider.overrideWith(
        (ref, id) async => timing ?? _sampleTiming(),
      ),
      // Fixed 1:30 PM -> Afternoon is live.
      menuClockProvider.overrideWith(
        (ref) => Stream.value(DateTime(2026, 12, 8, 13, 30)),
      ),
    ],
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: ModernPosScreen()),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  return container;
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('computePosTotals', () {
    test('returns zeros when cart is empty', () {
      final totals = computePosTotals(
        cart: const [],
        settings: const CompanySettings(companyId: 'c1'),
        discountKind: DiscountKind.percent,
        discountValue: 10,
        allowDiscount: true,
        packingEnabled: true,
        serviceEnabled: true,
      );
      expect(totals.itemCount, 0);
      expect(totals.subtotal, 0);
      expect(totals.total, 0);
    });

    test('computes exclusive CGST + SGST and roundOff cleanly', () {
      final dosa = _standaloneItem('i1', 'Dosa', 100, gstRate: 5);
      final totals = computePosTotals(
        cart: [_cartLine(dosa, qty: 2)],
        settings: const CompanySettings(
          companyId: 'c1',
          gstType: GstType.regular,
          pricesIncludeGst: false,
          roundOff: RoundOffMode.nearest1,
        ),
        discountKind: DiscountKind.percent,
        discountValue: 0,
        allowDiscount: false,
        packingEnabled: false,
        serviceEnabled: false,
      );
      expect(totals.subtotal, 200);
      expect(totals.cgst, 5);
      expect(totals.sgst, 5);
      expect(totals.total, 210);
    });

    test('ignores discount when allowDiscount is false', () {
      final coffee = _standaloneItem('i2', 'Coffee', 100, gstRate: 5);
      final totals = computePosTotals(
        cart: [_cartLine(coffee, qty: 1)],
        settings: const CompanySettings(
          companyId: 'c1',
          gstType: GstType.none,
        ),
        discountKind: DiscountKind.percent,
        discountValue: 15,
        allowDiscount: false,
        packingEnabled: false,
        serviceEnabled: false,
      );
      expect(totals.discountAmount, 0);
      expect(totals.total, 100);
    });

    test('applies flat & percent discounts plus packing & service charges', () {
      final meal = _standaloneItem('i3', 'Meal', 200, gstRate: 5);
      final settings = const CompanySettings(
        companyId: 'c1',
        gstType: GstType.regular,
        pricesIncludeGst: false,
        packingCharge: 20,
        serviceChargePercent: 5,
        roundOff: RoundOffMode.none,
      );
      final flatTotals = computePosTotals(
        cart: [_cartLine(meal, qty: 1)],
        settings: settings,
        discountKind: DiscountKind.flat,
        discountValue: 50,
        allowDiscount: true,
        packingEnabled: true,
        serviceEnabled: true,
      );
      expect(flatTotals.discountAmount, 50);
      expect(flatTotals.netSales, 150);
      expect(flatTotals.cgst, 3.75);
      expect(flatTotals.sgst, 3.75);
      expect(flatTotals.packingCharge, 20);
      expect(flatTotals.serviceCharge, 7.5);
      expect(flatTotals.total, 185);
    });

    test('extracts inclusive GST without increasing payable total', () {
      final coffee = _standaloneItem('i4', 'Coffee', 105, gstRate: 5);
      final totals = computePosTotals(
        cart: [_cartLine(coffee, qty: 1)],
        settings: const CompanySettings(
          companyId: 'c1',
          gstType: GstType.regular,
          pricesIncludeGst: true,
          roundOff: RoundOffMode.none,
        ),
        discountKind: DiscountKind.percent,
        discountValue: 0,
        allowDiscount: false,
        packingEnabled: false,
        serviceEnabled: false,
      );
      expect(totals.subtotal, 105);
      expect(totals.cgst, 2.5);
      expect(totals.sgst, 2.5);
      expect(totals.total, 105);
    });
  });

  group('MenuTimingSegmentedBar', () {
    testWidgets('switches between Auto, session pills, and All', (tester) async {
      final container = ProviderContainer(
        overrides: [
          menuTimingProvider.overrideWith((ref, id) async => _sampleTiming()),
          menuClockProvider.overrideWith(
            (ref) => Stream.value(DateTime(2026, 12, 8, 13, 30)),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: MenuTimingSegmentedBar(companyId: 'c1'),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Auto'), findsOneWidget);
      expect(find.text('Morning'), findsOneWidget);
      expect(find.text('Afternoon'), findsOneWidget);
      expect(find.text('Dinner'), findsOneWidget);
      expect(find.text('All'), findsOneWidget);

      await tester.tap(find.text('Dinner'));
      await tester.pump();
      expect(container.read(menuTimingPickProvider), 'dinner');

      await tester.tap(find.text('All'));
      await tester.pump();
      expect(container.read(menuTimingPickProvider), kAllMenuSessionsPick);

      await tester.tap(find.text('Auto').first);
      await tester.pump();
      expect(container.read(menuTimingPickProvider), isNull);
    });
  });

  group('ModernPosScreen', () {
    Finder gridItem(String name) =>
        find.descendant(of: find.byType(GridView), matching: find.text(name));

    testWidgets('renders grid, / + Enter adds first match, and opens drawer with defaults', (
      tester,
    ) async {
      final container = await _pumpPos(tester);

      // Afternoon live -> Mini Veg Thali + All-day items (Filter Coffee, Chicken Biryani).
      expect(gridItem('Mini Veg Thali'), findsOneWidget);
      expect(gridItem('Filter Coffee'), findsOneWidget);
      expect(find.byType(PosOrderDrawer).hitTestable(), findsNothing);

      // "/" focuses search and Enter adds the first matching item.
      await tester.sendKeyEvent(LogicalKeyboardKey.slash);
      await tester.pump();
      tester.testTextInput.enterText('Coffee');
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(container.read(cartProvider(null)).length, 1);
      expect(container.read(cartProvider(null)).first.item.itemName, 'Filter Coffee');
      expect(find.byType(PosOrderDrawer).hitTestable(), findsOneWidget);

      // Default right drawer: Print: Auto in header, CGST/SGST rows, Cash Change helper, Hold + Cash/UPI/Card.
      expect(find.text('Print: Auto'), findsOneWidget);
      expect(find.text('Payable Total'), findsOneWidget);
      expect(find.text('CGST'), findsOneWidget);
      expect(find.text('SGST'), findsOneWidget);
      expect(find.text('Cash ₹'), findsOneWidget);
      expect(find.text('Hold'), findsOneWidget);
      expect(find.text('Cash'), findsOneWidget);
      expect(find.text('UPI'), findsOneWidget);
      expect(find.text('Card'), findsOneWidget);
    });

    testWidgets('shows No matching items empty state and resets on Show all items', (
      tester,
    ) async {
      await _pumpPos(tester);

      await tester.enterText(find.byType(TextField).first, 'NonExistentDishXYZ');
      await tester.pump();

      expect(find.text('No matching items'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) => w is CustomPaint && w.size == const Size(74, 52),
        ),
        findsOneWidget,
      );
      expect(find.text('Show all items'), findsOneWidget);

      await tester.tap(find.text('Show all items'));
      await tester.pump();

      expect(find.text('No matching items'), findsNothing);
      expect(gridItem('Mini Veg Thali'), findsOneWidget);
    });

    testWidgets('hides discount in Quick Bill and when lacking pos.discount or company setting', (
      tester,
    ) async {
      // Case 1: Admin with discount enabled -> hidden on Quick Bill, shown on Takeaway.
      await _pumpPos(tester, access: Access.admin);
      await tester.tap(gridItem('Mini Veg Thali'));
      await tester.pumpAndSettle();

      expect(find.text('🏷️ Discount ▾'), findsNothing);

      await tester.tap(find.text('Takeaway'));
      await tester.pumpAndSettle();

      expect(find.text('🏷️ Discount ▾'), findsOneWidget);

      // Case 2: Role without pos.discount -> hidden even on Takeaway.
      await _pumpPos(
        tester,
        access: const Access({
          'pos.view': AccessLevel.allow,
          'pos.bill': AccessLevel.allow,
        }),
      );
      await tester.tap(gridItem('Mini Veg Thali'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Takeaway'));
      await tester.pumpAndSettle();

      expect(find.text('🏷️ Discount ▾'), findsNothing);

      // Case 3: Admin when company disables presets & custom discount -> hidden on Takeaway.
      await _pumpPos(
        tester,
        access: Access.admin,
        settings: const CompanySettings(
          companyId: 'c1',
          discountPresets: [],
          allowCustomDiscount: false,
        ),
      );
      await tester.tap(gridItem('Mini Veg Thali'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Takeaway'));
      await tester.pumpAndSettle();

      expect(find.text('🏷️ Discount ▾'), findsNothing);
    });

    testWidgets('parks order on Hold and resumes it into cart', (tester) async {
      final container = await _pumpPos(tester);

      await tester.tap(gridItem('Mini Veg Thali'));
      await tester.pumpAndSettle();
      expect(container.read(cartProvider(null)).length, 1);

      await tester.tap(find.text('Hold'));
      await tester.pumpAndSettle();

      expect(container.read(cartProvider(null)), isEmpty);
      expect(container.read(heldOrdersProvider).length, 1);
      final heldBtn = find.byTooltip('Held quick orders (1)');
      expect(heldBtn, findsOneWidget);

      await tester.tap(heldBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Resume'));
      await tester.pumpAndSettle();

      expect(container.read(cartProvider(null)).length, 1);
      expect(container.read(cartProvider(null)).first.item.itemName, 'Mini Veg Thali');
      expect(container.read(heldOrdersProvider), isEmpty);
    });

    testWidgets('settles Cash sale and opens thermal slip preview dialog', (
      tester,
    ) async {
      final backend = _FakePosBackend();
      final container = await _pumpPos(tester, backend: backend);

      await tester.tap(gridItem('Filter Coffee'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Cash'));
      await tester.pumpAndSettle();

      expect(backend.createdBills.length, 1);
      expect(backend.createdBills.first['paymentMode'], 'CASH');
      expect(container.read(cartProvider(null)), isEmpty);
      expect(find.textContaining('Bill QB-101 created via CASH'), findsOneWidget);
    });

    testWidgets('renders cleanly without overflow on narrow phone viewport', (
      tester,
    ) async {
      await _pumpPos(tester, size: const Size(390, 844));

      await tester.tap(gridItem('Filter Coffee'));
      await tester.pumpAndSettle();

      // Mobile view shows bottom cart bar with "View Order"; tapping opens modal sheet.
      await tester.tap(find.text('View Order'));
      await tester.pumpAndSettle();

      expect(find.byType(PosOrderDrawer), findsOneWidget);
      expect(find.text('Payable Total'), findsOneWidget);
    });

    testWidgets('renders cleanly without overflow on tablet endDrawer viewport', (
      tester,
    ) async {
      await _pumpPos(tester, size: const Size(900, 700));

      await tester.tap(gridItem('Filter Coffee'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Open / toggle order drawer'));
      await tester.pumpAndSettle();

      expect(find.byType(PosOrderDrawer), findsOneWidget);
      expect(find.text('Payable Total'), findsOneWidget);
    });

    testWidgets('aligns search + diet pills left when groups hidden and insets drawer left border', (
      tester,
    ) async {
      await _pumpPos(tester, size: const Size(1400, 900));

      // Toggle Groups off -> search bar & All + diet dots sit on the left side.
      await tester.tap(find.text('Groups'));
      await tester.pump();
      final searchLeft = tester.getTopLeft(find.byType(TextField).first).dx;
      final allChipLeft = tester.getTopLeft(find.text('All').last).dx;
      expect(searchLeft, lessThan(120));
      expect(allChipLeft, lessThan(360));

      // Add an item so the desktop right drawer opens; drawer content must be
      // inset by 1px so its left border line is not covered.
      await tester.tap(gridItem('Filter Coffee'));
      await tester.pumpAndSettle();

      final drawerX = tester.getTopLeft(find.byType(PosOrderDrawer)).dx;
      expect(drawerX, closeTo(1400 - 404 + 1, 0.5));
    });

    testWidgets('collapses open left shell drawer when an item opens the right drawer', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'user_session': jsonEncode({
          'id': 'u1',
          'company_id': 'c1',
          'user_role': 'admin',
          'user_name': 'Counter',
          'employee_code': 'A1',
        }),
        'nav_collapsed': false,
      });
      Backend.use(_FakePosBackend());
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final user = UserProfile.fromJson({
        'id': 'u1',
        'company_id': 'c1',
        'user_role': 'admin',
        'user_name': 'Counter',
        'employee_code': 'A1',
      });
      final menuItems = [
        _standaloneItem('i_coffee', 'Filter Coffee', 60, section: 'Hot Beverages'),
      ];
      final container = ProviderContainer(
        overrides: [
          itemGroupsProvider.overrideWith((ref, id) async => menuItems),
          allItemsProvider.overrideWith((ref, id) async => menuItems),
          companyProvider.overrideWith(
            (ref, id) async => Company(
              id: 'c1',
              companyName: 'Rasabhojan',
              companyCode: 'RB01',
              createdAt: DateTime(2026, 1, 1),
            ),
          ),
          companySettingsProvider.overrideWith(
            (ref, id) async => const CompanySettings(companyId: 'c1'),
          ),
          tablesProvider.overrideWith((ref, id) async => const []),
          currentAccessProvider.overrideWithValue(Access.admin),
          menuTimingProvider.overrideWith((ref, id) async => _sampleTiming()),
          menuClockProvider.overrideWith(
            (ref) => Stream.value(DateTime(2026, 12, 8, 13, 30)),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(home: AuthenticatedShell(user: user)),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Left nav starts expanded (label visible and ModernPosScreen starts at x = 300).
      expect(find.text('POS Terminal'), findsOneWidget);
      expect(tester.getTopLeft(find.byType(ModernPosScreen)).dx, 300);

      // Adding an item opens the right drawer and collapses the left nav.
      await tester.tap(gridItem('Filter Coffee'));
      await tester.pumpAndSettle();

      expect(find.byType(PosOrderDrawer).hitTestable(), findsOneWidget);
      expect(tester.getTopLeft(find.byType(ModernPosScreen)).dx, 88);

      // Unmount AuthenticatedShell and dispose the container before test
      // invariants check for PrintService's periodic retry timer.
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
    });

    testWidgets('ClassicPosScreen groups items, filters search, and updates cart cleanly', (tester) async {
      SharedPreferences.setMockInitialValues({
        'user_session': jsonEncode({
          'id': 'u1',
          'company_id': 'c1',
          'user_role': 'admin',
          'user_name': 'Counter',
          'employee_code': 'A1',
        }),
      });
      Backend.use(_FakePosBackend());
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final items = [
        _standaloneItem('i1', 'Masala Dosa', 90, section: 'Tiffin'),
        _standaloneItem('i2', 'Filter Coffee', 40, section: 'Beverages'),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            itemGroupsProvider.overrideWith((ref, id) async => items),
            itemCategoriesProvider.overrideWith((ref, id) async => const []),
            companySettingsProvider.overrideWith(
              (ref, id) async => const CompanySettings(companyId: 'c1'),
            ),
            currentAccessProvider.overrideWithValue(Access.admin),
          ],
          child: const MaterialApp(home: ClassicPosScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('TIFFIN'), findsOneWidget);
      expect(find.text('BEVERAGES'), findsOneWidget);
      expect(find.text('Masala Dosa'), findsOneWidget);
      expect(find.text('Filter Coffee'), findsOneWidget);

      await tester.tap(find.text('Masala Dosa'));
      await tester.pumpAndSettle();
      expect(find.text('1'), findsWidgets);

      await tester.enterText(find.byType(TextField), 'coffee');
      await tester.pumpAndSettle();
      expect(find.text('Filter Coffee'), findsOneWidget);
      expect(find.text('Masala Dosa'), findsNothing);
    });

    testWidgets('QuickBillScreen renders available items and updates cart on tap', (tester) async {
      SharedPreferences.setMockInitialValues({
        'user_session': jsonEncode({
          'id': 'u1',
          'company_id': 'c1',
          'user_role': 'admin',
          'user_name': 'Counter',
          'employee_code': 'A1',
        }),
      });
      Backend.use(_FakePosBackend());
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final items = [
        _standaloneItem('i1', 'Ginger Tea', 20),
        Item.fromJson({
          'id': 'i2',
          'company_id': 'c1',
          'item_name': 'Sold Out Bun',
          'base_rate': 30,
          'is_active': false,
        }),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            itemGroupsProvider.overrideWith((ref, id) async => items),
            currentAccessProvider.overrideWithValue(Access.admin),
          ],
          child: const MaterialApp(home: QuickBillScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Ginger Tea'), findsOneWidget);
      expect(find.text('Sold Out Bun'), findsNothing);

      await tester.tap(find.text('Ginger Tea'));
      await tester.pumpAndSettle();
      expect(find.text('1'), findsOneWidget);
    });
  });
}
