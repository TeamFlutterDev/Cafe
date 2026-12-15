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
    final idx = rows.indexWhere(
      (r) =>
          r['company_id'] == data['company_id'] &&
          r['item_id'] == data['item_id'] &&
          r['menu_session_id'] == data['menu_session_id'] &&
          r['business_date'] == data['business_date'],
    );
    if (idx >= 0) {
      rows[idx] = Map<String, dynamic>.from(data);
    } else {
      rows.add(Map<String, dynamic>.from(data));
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

Item _item(String id, String name, double rate, {String section = 'Meals'}) =>
    Item.fromJson({
      'id': id,
      'company_id': 'c1',
      'item_name': name,
      'base_rate': rate,
      'section_label': section,
      'food_type': 'veg',
      'is_taxable': true,
      'company_hsn': {'gst_rate': 5},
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
  });
}
