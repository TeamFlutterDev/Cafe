import 'dart:convert';

import 'package:cafe/core/backend/backend.dart';
import 'package:cafe/core/backend/pos_backend.dart';
import 'package:cafe/core/widgets/pos_widgets.dart';
import 'package:cafe/features/cash_counter/widgets/session_item_closure_pane.dart';
import 'package:cafe/features/orders/order_composer_screen.dart';
import 'package:cafe/features/pos/presentation/modern_pos_screen.dart';
import 'package:cafe/models/access.dart';
import 'package:cafe/models/company_settings.dart';
import 'package:cafe/models/master_lists.dart';
import 'package:cafe/models/menu_timing.dart';
import 'package:cafe/models/models.dart';
import 'package:cafe/models/session_item_closure.dart';
import 'package:cafe/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeClosureBackend implements PosBackend {
  final List<Map<String, dynamic>> rows = [];

  @override
  Future<List<Map<String, dynamic>>> getSessionItemClosures(
    String companyId, {
    String? businessDate,
  }) async {
    return [
      for (final r in rows)
        if (r['company_id'] == companyId &&
            (businessDate == null || r['business_date'] == businessDate))
          Map<String, dynamic>.from(r),
    ];
  }

  @override
  Future<void> saveSessionItemClosure(Map<String, dynamic> data) async {
    final v = (data['variant_id'] as String?)?.trim();
    final normVar = (v == null || v.isEmpty) ? null : v;
    final idx = rows.indexWhere(
      (r) =>
          r['company_id'] == data['company_id'] &&
          r['item_id'] == data['item_id'] &&
          (((r['variant_id'] as String?)?.trim().isEmpty ?? true)
                  ? null
                  : (r['variant_id'] as String?)?.trim()) ==
              normVar &&
          r['menu_session_id'] == data['menu_session_id'] &&
          r['business_date'] == data['business_date'],
    );
    final saved = {...Map<String, dynamic>.from(data), 'variant_id': normVar};
    if (idx >= 0) {
      rows[idx] = saved;
    } else {
      rows.add(saved);
    }
  }

  @override
  Future<void> reopenAllSessionItems({
    required String companyId,
    required String menuSessionId,
    required String businessDate,
    String? reopenedByName,
  }) async {
    for (var i = 0; i < rows.length; i++) {
      if (rows[i]['company_id'] == companyId &&
          rows[i]['menu_session_id'] == menuSessionId &&
          rows[i]['business_date'] == businessDate &&
          rows[i]['is_closed'] == true) {
        rows[i] = {
          ...rows[i],
          'is_closed': false,
          'reopened_by_name': reopenedByName,
        };
      }
    }
  }

  @override
  dynamic noSuchMethod(Invocation call) => super.noSuchMethod(call);
}

Item _item(
  String id,
  String name,
  double rate, {
  String section = 'Meals',
  List<Map<String, dynamic>> variants = const [],
}) => Item.fromJson({
  'id': id,
  'company_id': 'c1',
  'item_name': name,
  'base_rate': rate,
  'has_variants': variants.isNotEmpty,
  'section_label': section,
  'food_type': 'veg',
  'is_taxable': true,
  'company_hsn': {'gst_rate': 5},
  if (variants.isNotEmpty) 'item_variant': variants,
});

MenuTimingData _timing() => MenuTimingData(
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
    'i_dosa': {'morning'},
    'i_biryani': {'afternoon', 'dinner'},
    'i_thali': {'afternoon'},
  },
);

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('SessionItemClosure model & SessionClosureIndex', () {
    test('roundtrips JSON and handles SQLite int and bool is_closed', () {
      final c = SessionItemClosure.fromJson({
        'id': 'cl-1',
        'company_id': 'c1',
        'item_id': 'i_biryani',
        'menu_session_id': 'afternoon',
        'business_date': '2026-12-15',
        'is_closed': 1,
        'reason': 'Sold out',
        'closed_by_name': 'Meena',
        'closed_at': '2026-12-15T08:15:00.000Z',
      });
      expect(c.isClosed, isTrue);
      expect(c.businessDate, '2026-12-15');
      expect(c.toJson()['is_closed'], isTrue);

      final reopened = SessionItemClosure.fromJson({
        ...c.toJson(),
        'is_closed': 0,
      });
      expect(reopened.isClosed, isFalse);
    });

    test('sessionBusinessDate rolls back overnight sessions after midnight', () {
      const night = MenuSession(
        id: 'night',
        companyId: 'c1',
        name: 'Late Night',
        startMinute: 22 * 60,
        endMinute: 2 * 60,
      );
      expect(
        sessionBusinessDate(night, DateTime(2026, 12, 15, 23, 0)),
        '2026-12-15',
      );
      expect(
        sessionBusinessDate(night, DateTime(2026, 12, 16, 1, 15)),
        '2026-12-15',
      );
    });

    test('closure applies only to the closed session and date', () {
      final timing = _timing();
      final afternoonClock = DateTime(2026, 12, 15, 13, 30);
      final dinnerClock = DateTime(2026, 12, 15, 20, 0);
      final nextAfternoon = DateTime(2026, 12, 16, 13, 30);

      final closures = [
        SessionItemClosure(
          id: 'cl-1',
          companyId: 'c1',
          itemId: 'i_biryani',
          menuSessionId: 'afternoon',
          businessDate: '2026-12-15',
          isClosed: true,
          reason: 'Handi finished',
          closedAt: afternoonClock,
        ),
      ];

      final duringAfternoon = SessionClosureIndex(
        closures: closures,
        timing: timing,
        now: afternoonClock,
      );
      expect(duringAfternoon.isItemClosed('i_biryani'), isTrue);
      expect(duringAfternoon.isItemClosed('i_thali'), isFalse);
      expect(duringAfternoon.closedSessionNameFor('i_biryani'), 'Afternoon');

      // Manual switch to Dinner while real clock is Afternoon -> Biryani is OPEN.
      final switchedToDinner = SessionClosureIndex(
        closures: closures,
        timing: timing,
        now: afternoonClock,
        pickedSessionId: 'dinner',
      );
      expect(switchedToDinner.isItemClosed('i_biryani'), isFalse);

      // Actual Dinner clock -> Biryani is OPEN.
      final duringDinner = SessionClosureIndex(
        closures: closures,
        timing: timing,
        now: dinnerClock,
      );
      expect(duringDinner.isItemClosed('i_biryani'), isFalse);

      // Next day's Afternoon -> automatically OPEN.
      final tomorrowAfternoon = SessionClosureIndex(
        closures: closures,
        timing: timing,
        now: nextAfternoon,
      );
      expect(tomorrowAfternoon.isItemClosed('i_biryani'), isFalse);
    });

    test('variant-level closure blocks only that variant while group closure blocks all variants', () {
      final timing = _timing();
      final morningClock = DateTime(2026, 12, 15, 9, 0);

      final variantOnly = SessionClosureIndex(
        closures: [
          SessionItemClosure(
            id: 'cl-v1',
            companyId: 'c1',
            itemId: 'i_dosa',
            variantId: 'v_ghee',
            menuSessionId: 'morning',
            businessDate: '2026-12-15',
            isClosed: true,
            reason: 'Ghee finished',
            closedAt: morningClock,
          ),
        ],
        timing: timing,
        now: morningClock,
      );
      expect(variantOnly.isItemClosed('i_dosa', variantId: 'v_ghee'), isTrue);
      expect(variantOnly.isItemClosed('i_dosa', variantId: 'v_plain'), isFalse);
      expect(variantOnly.isItemClosed('i_dosa'), isFalse);
      expect(variantOnly.liveClosedCount, 1);

      final wholeGroup = SessionClosureIndex(
        closures: [
          SessionItemClosure(
            id: 'cl-g1',
            companyId: 'c1',
            itemId: 'i_dosa',
            variantId: null,
            menuSessionId: 'morning',
            businessDate: '2026-12-15',
            isClosed: true,
            reason: 'Batter finished',
            closedAt: morningClock,
          ),
        ],
        timing: timing,
        now: morningClock,
      );
      expect(wholeGroup.isItemClosed('i_dosa', variantId: 'v_ghee'), isTrue);
      expect(wholeGroup.isItemClosed('i_dosa', variantId: 'v_plain'), isTrue);
      expect(wholeGroup.isItemClosed('i_dosa'), isTrue);
    });
  });

  group('RBAC & UBAC for session item close', () {
    test('cc.itemClose and pos.itemClose keys are unique and gated per role', () {
      final keys = [
        for (final s in kAccessScreens) ...s.actions.map((a) => a.key),
      ];
      expect(keys.toSet().length, keys.length);
      expect(keys, containsAll(['cc.itemClose', 'pos.itemClose']));

      expect(resolveAccess(userRole: 'admin').allows('cc.itemClose'), isTrue);
      expect(resolveAccess(userRole: 'manager').allows('cc.itemClose'), isTrue);
      expect(resolveAccess(userRole: 'cashier').allows('cc.itemClose'), isTrue);
      expect(resolveAccess(userRole: 'cashier').allows('pos.itemClose'), isTrue);
      expect(resolveAccess(userRole: 'waiter').can('cc.itemClose'), isFalse);
      expect(resolveAccess(userRole: 'waiter').can('pos.itemClose'), isFalse);
      expect(resolveAccess(userRole: 'kitchen').can('cc.itemClose'), isFalse);

      final captain = resolveAccess(
        userRole: 'waiter',
        overrides: {'cc.itemClose': AccessLevel.ask},
      );
      expect(captain.level('cc.itemClose'), AccessLevel.ask);
      expect(captain.can('cc.itemClose'), isTrue);
      expect(captain.allows('cc.itemClose'), isFalse);
    });
  });

  group('POS Terminal & Table Order Take closed-item blocking', () {
    List<Item> sampleItems() => [
      _item('i_biryani', 'Chicken Biryani', 280),
      _item('i_thali', 'Mini Veg Thali', 170),
      _item('i_coffee', 'Filter Coffee', 60, section: 'Beverages'),
    ];

    testWidgets(
      'ModernPosScreen blocks tapping closed item in Afternoon, skips on Enter, and allows in Dinner',
      (tester) async {
        final backend = _FakeClosureBackend()
          ..rows.add(
            SessionItemClosure(
              id: 'cl-1',
              companyId: 'c1',
              itemId: 'i_biryani',
              menuSessionId: 'afternoon',
              businessDate: '2026-12-15',
              isClosed: true,
              reason: 'Sold out',
              closedAt: DateTime(2026, 12, 15, 13, 15),
            ).toJson(),
          );
        SharedPreferences.setMockInitialValues({
          'user_session': jsonEncode({
            'id': 'u1',
            'company_id': 'c1',
            'user_role': 'cashier',
            'user_name': 'Meena',
            'employee_code': 'C1',
          }),
        });
        Backend.use(backend);
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final items = sampleItems();
        final container = ProviderContainer(
          overrides: [
            itemGroupsProvider.overrideWith((ref, id) async => items),
            allItemsProvider.overrideWith((ref, id) async => items),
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
            currentAccessProvider.overrideWithValue(
              resolveAccess(userRole: 'cashier'),
            ),
            menuTimingProvider.overrideWith((ref, id) async => _timing()),
            menuClockProvider.overrideWith(
              (ref) => Stream.value(DateTime(2026, 12, 15, 13, 30)),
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
        await tester.pumpAndSettle();

        expect(find.text('CLOSED · AFTERNOON'), findsOneWidget);

        // Tapping closed Chicken Biryani must NOT add to cart.
        await tester.tap(
          find.descendant(
            of: find.byType(SimpleVariantTile),
            matching: find.text('Chicken Biryani'),
          ),
        );
        await tester.pump();
        expect(container.read(cartProvider(null)), isEmpty);

        // Search "Biryani" and press Enter -> must NOT add closed Biryani.
        await tester.enterText(find.byType(TextField).first, 'Biryani');
        await tester.pump();
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        expect(container.read(cartProvider(null)), isEmpty);

        // Clear search, switch timing pill to Dinner -> Biryani is open and addable!
        await tester.enterText(find.byType(TextField).first, '');
        await tester.pump();
        await tester.tap(find.text('Dinner'));
        await tester.pump();

        expect(find.text('CLOSED · AFTERNOON'), findsNothing);
        await tester.tap(
          find.descendant(
            of: find.byType(SimpleVariantTile),
            matching: find.text('Chicken Biryani'),
          ),
        );
        await tester.pump();
        expect(container.read(cartProvider(null)).length, 1);
        expect(container.read(cartProvider(null)).first.item.id, 'i_biryani');
      },
    );

    testWidgets(
      'OrderComposerScreen shows closed badge and blocks Waiter from adding closed item to table',
      (tester) async {
        final backend = _FakeClosureBackend()
          ..rows.add(
            SessionItemClosure(
              id: 'cl-1',
              companyId: 'c1',
              itemId: 'i_biryani',
              menuSessionId: 'afternoon',
              businessDate: '2026-12-15',
              isClosed: true,
              reason: 'Handi over',
              closedAt: DateTime(2026, 12, 15, 13, 15),
            ).toJson(),
          );
        Backend.use(backend);
        tester.view.physicalSize = const Size(1280, 820);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final items = sampleItems();
        final table = CafeTable(
          id: 't5',
          companyId: 'c1',
          tableNumber: 'T5',
        );
        final container = ProviderContainer(
          overrides: [
            itemGroupsProvider.overrideWith((ref, id) async => items),
            allItemsProvider.overrideWith((ref, id) async => items),
            itemCategoriesProvider.overrideWith(
              (ref, id) async => const <ItemCategory>[],
            ),
            companyProvider.overrideWith(
              (ref, id) async => Company(
                id: 'c1',
                companyName: 'Rasabhojan',
                companyCode: 'RB01',
                createdAt: DateTime(2026, 1, 1),
              ),
            ),
            currentAccessProvider.overrideWithValue(
              resolveAccess(userRole: 'waiter'),
            ),
            menuTimingProvider.overrideWith((ref, id) async => _timing()),
            menuClockProvider.overrideWith(
              (ref) => Stream.value(DateTime(2026, 12, 15, 13, 30)),
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: OrderComposerScreen(
                companyId: 'c1',
                table: table,
                coverNumber: 1,
                coverLabel: 'Cover 1',
                isMainSystem: true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('CLOSED · AFTERNOON'), findsOneWidget);

        // Tap closed Biryani -> blocked!
        await tester.tap(find.text('Chicken Biryani'));
        await tester.pump();
        expect(container.read(cartProvider('t5')), isEmpty);

        // Tap open Mini Veg Thali -> added to table cart!
        await tester.tap(find.text('Mini Veg Thali'));
        await tester.pump();
        expect(container.read(cartProvider('t5')).length, 1);
        expect(container.read(cartProvider('t5')).first.item.id, 'i_thali');
      },
    );
  });

  group('Cash Counter SessionItemClosurePane', () {
    testWidgets('Cashier can close and reopen item; Waiter is read-only', (
      tester,
    ) async {
      final backend = _FakeClosureBackend();
      SharedPreferences.setMockInitialValues({
        'user_session': jsonEncode({
          'id': 'u-cashier',
          'company_id': 'c1',
          'user_role': 'cashier',
          'user_name': 'Meena',
          'employee_code': 'C1',
        }),
      });
      Backend.use(backend);
      tester.view.physicalSize = const Size(1280, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final items = [
        _item('i_biryani', 'Chicken Biryani', 280),
        _item('i_thali', 'Mini Veg Thali', 170),
      ];

      final container = ProviderContainer(
        overrides: [
          allItemsProvider.overrideWith((ref, id) async => items),
          itemCategoriesProvider.overrideWith(
            (ref, id) async => const <ItemCategory>[],
          ),
          currentAccessProvider.overrideWithValue(
            resolveAccess(userRole: 'cashier'),
          ),
          menuTimingProvider.overrideWith((ref, id) async => _timing()),
          menuClockProvider.overrideWith(
            (ref) => Stream.value(DateTime(2026, 12, 15, 13, 30)),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: SessionItemClosurePane(companyId: 'c1')),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Close Chicken Biryani for Afternoon.
      await tester.tap(find.text('Close (Afternoon)').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mark Closed'));
      await tester.pumpAndSettle();

      expect(backend.rows.length, 1);
      expect(backend.rows.first['item_id'], 'i_biryani');
      expect(backend.rows.first['menu_session_id'], 'afternoon');
      expect(backend.rows.first['is_closed'], true);
      expect(find.text('Reopen'), findsOneWidget);

      // Reopen Chicken Biryani.
      await tester.tap(find.text('Reopen'));
      await tester.pumpAndSettle();
      expect(backend.rows.first['is_closed'], false);

      // Waiter with cc.itemClose = No sees read-only notice.
      final waiterContainer = ProviderContainer(
        overrides: [
          allItemsProvider.overrideWith((ref, id) async => items),
          itemCategoriesProvider.overrideWith(
            (ref, id) async => const <ItemCategory>[],
          ),
          currentAccessProvider.overrideWithValue(
            resolveAccess(userRole: 'waiter'),
          ),
          menuTimingProvider.overrideWith((ref, id) async => _timing()),
          menuClockProvider.overrideWith(
            (ref) => Stream.value(DateTime(2026, 12, 15, 13, 30)),
          ),
        ],
      );
      addTearDown(waiterContainer.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: waiterContainer,
          child: const MaterialApp(
            home: Scaffold(body: SessionItemClosurePane(companyId: 'c1')),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(
        find.textContaining('Read-only: Your role does not have permission'),
        findsOneWidget,
      );
    });

    testWidgets(
      'clicking an Item Group shows its variants and closes a single variant; ModernPosScreen enforces per-variant lock',
      (tester) async {
        final backend = _FakeClosureBackend();
        SharedPreferences.setMockInitialValues({
          'user_session': jsonEncode({
            'id': 'u-cashier',
            'company_id': 'c1',
            'user_role': 'cashier',
            'user_name': 'Meena',
            'employee_code': 'C1',
          }),
        });
        Backend.use(backend);
        tester.view.physicalSize = const Size(1280, 820);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final dosaGroup = _item(
          'i_dosa',
          'Dosa',
          70,
          section: 'South Indian',
          variants: [
            {
              'id': 'v_plain',
              'item_id': 'i_dosa',
              'variant_name': 'Plain Dosa',
              'base_rate': 70,
              'is_active': true,
              'is_available': true,
              'display_order': 1,
            },
            {
              'id': 'v_ghee',
              'item_id': 'i_dosa',
              'variant_name': 'Ghee Roast Dosa',
              'base_rate': 115,
              'is_active': true,
              'is_available': true,
              'display_order': 2,
            },
          ],
        );

        final container = ProviderContainer(
          overrides: [
            itemGroupsProvider.overrideWith((ref, id) async => [dosaGroup]),
            allItemsProvider.overrideWith((ref, id) async => [dosaGroup]),
            itemCategoriesProvider.overrideWith(
              (ref, id) async => const <ItemCategory>[],
            ),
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
            currentAccessProvider.overrideWithValue(
              resolveAccess(userRole: 'cashier'),
            ),
            menuTimingProvider.overrideWith((ref, id) async => _timing()),
            menuClockProvider.overrideWith(
              (ref) => Stream.value(DateTime(2026, 12, 15, 9, 0)),
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              home: Scaffold(body: SessionItemClosurePane(companyId: 'c1')),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Group card shows Dosa + variant count in subtitle, variants hidden until clicked.
        expect(find.text('Dosa'), findsOneWidget);
        expect(find.textContaining('2 variants'), findsOneWidget);
        expect(find.text('Ghee Roast Dosa'), findsNothing);

        // Tap the Dosa group card -> drills down to Plain Dosa & Ghee Roast Dosa.
        await tester.tap(find.text('Dosa'));
        await tester.pumpAndSettle();

        expect(find.text('All Groups'), findsOneWidget);
        expect(find.text('Plain Dosa'), findsOneWidget);
        expect(find.text('Ghee Roast Dosa'), findsOneWidget);

        // Close ONLY Ghee Roast Dosa (second card in the variant grid).
        await tester.tap(find.text('Close (Morning)').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Mark Closed'));
        await tester.pumpAndSettle();

        expect(backend.rows.length, 1);
        expect(backend.rows.first['item_id'], 'i_dosa');
        expect(backend.rows.first['variant_id'], 'v_ghee');
        expect(backend.rows.first['menu_session_id'], 'morning');
        expect(backend.rows.first['is_closed'], true);

        // Back to All Groups -> shows partial closure status on Dosa card.
        await tester.tap(find.text('All Groups'));
        await tester.pumpAndSettle();
        expect(
          find.text('⛔ 1 of 2 variants closed · Tap to view'),
          findsOneWidget,
        );

        // Now verify ModernPosScreen blocks ONLY Ghee Roast Dosa and allows Plain Dosa.
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: ModernPosScreen()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('CLOSED · MORNING'), findsOneWidget);

        await tester.tap(
          find.descendant(
            of: find.byType(SimpleVariantTile),
            matching: find.text('Ghee Roast Dosa'),
          ),
        );
        await tester.pump();
        expect(container.read(cartProvider(null)), isEmpty);

        await tester.tap(
          find.descendant(
            of: find.byType(SimpleVariantTile),
            matching: find.text('Plain Dosa'),
          ),
        );
        await tester.pump();
        expect(container.read(cartProvider(null)).length, 1);
        expect(container.read(cartProvider(null)).first.variant?.id, 'v_plain');
      },
    );

    testWidgets(
      'search surfaces variants directly; reopening one variant splits group closure',
      (tester) async {
        final backend = _FakeClosureBackend();
        SharedPreferences.setMockInitialValues({
          'user_session': jsonEncode({
            'id': 'u-cashier',
            'company_id': 'c1',
            'user_role': 'cashier',
            'user_name': 'Meena',
            'employee_code': 'C1',
          }),
        });
        Backend.use(backend);
        tester.view.physicalSize = const Size(1280, 820);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final dosaGroup = _item(
          'i_dosa',
          'Dosa',
          70,
          section: 'South Indian',
          variants: [
            {
              'id': 'v_plain',
              'item_id': 'i_dosa',
              'variant_name': 'Plain Dosa',
              'base_rate': 70,
              'is_active': true,
              'is_available': true,
              'display_order': 1,
            },
            {
              'id': 'v_ghee',
              'item_id': 'i_dosa',
              'variant_name': 'Ghee Roast Dosa',
              'base_rate': 115,
              'is_active': true,
              'is_available': true,
              'display_order': 2,
            },
          ],
        );

        final container = ProviderContainer(
          overrides: [
            allItemsProvider.overrideWith((ref, id) async => [dosaGroup]),
            itemCategoriesProvider.overrideWith(
              (ref, id) async => const <ItemCategory>[],
            ),
            currentAccessProvider.overrideWithValue(
              resolveAccess(userRole: 'cashier'),
            ),
            menuTimingProvider.overrideWith((ref, id) async => _timing()),
            menuClockProvider.overrideWith(
              (ref) => Stream.value(DateTime(2026, 12, 15, 9, 0)),
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              home: Scaffold(body: SessionItemClosurePane(companyId: 'c1')),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Typing "Ghee" surfaces Ghee Roast Dosa directly without drilling down.
        await tester.enterText(find.byType(TextField).first, 'Ghee');
        await tester.pumpAndSettle();
        expect(find.text('Ghee Roast Dosa'), findsOneWidget);
        expect(find.text('Plain Dosa'), findsNothing);

        // Clear search -> back to group card, close the entire Dosa group.
        await tester.enterText(find.byType(TextField).first, '');
        await tester.pumpAndSettle();
        await tester.tap(find.text('Close (Morning)'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Mark Closed'));
        await tester.pumpAndSettle();

        expect(backend.rows.length, 1);
        expect(backend.rows.first['item_id'], 'i_dosa');
        expect(backend.rows.first['variant_id'], isNull);
        expect(backend.rows.first['is_closed'], true);

        // Drill into Dosa -> both variants appear closed; reopen ONLY Plain Dosa.
        await tester.tap(find.text('Dosa'));
        await tester.pumpAndSettle();
        expect(find.text('Reopen'), findsNWidgets(2));

        await tester.tap(find.text('Reopen').first);
        await tester.pumpAndSettle();

        // Group row reopened, and Ghee Roast Dosa kept closed via variant row.
        final activeRows = [
          for (final r in backend.rows)
            if (r['is_closed'] == true) r,
        ];
        expect(activeRows.length, 1);
        expect(activeRows.first['variant_id'], 'v_ghee');
      },
    );
  });
}
