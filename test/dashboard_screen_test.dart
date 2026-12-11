import 'package:cafe/core/backend/backend.dart';
import 'package:cafe/core/backend/pos_backend.dart';
import 'package:cafe/features/dashboard/dashboard_screen.dart';
import 'package:cafe/models/access.dart';
import 'package:cafe/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

String ago(int minutes) => DateTime.now()
    .toUtc()
    .subtract(Duration(minutes: minutes))
    .toIso8601String();

class FakeDashboardBackend implements PosBackend {
  @override
  Future<List<Map<String, dynamic>>> getTables(String companyId) async => [
    for (var i = 1; i <= 40; i++)
      {
        'id': 't$i',
        'company_id': 'c1',
        'table_number': 'T-$i',
        'section': ['Main', 'AC', 'Patio', 'VIP'][(i - 1) ~/ 10],
        'seating_capacity': [2, 4, 4, 6, 8][i % 5],
        'allocated_waiter_id': 'w${i % 20}',
        'is_occupied': i % 4 != 0,
        'active_session_id': i % 4 != 0 ? 's$i' : null,
        'active_order_total': i % 4 != 0 ? 500.0 + i : 0,
        'active_pax': i % 4 != 0 ? 2 : 0,
        'occupied_since': i % 4 != 0 ? ago(i) : null,
        'has_printed_bill': i % 9 == 0,
      },
  ];

  @override
  Future<List<Map<String, dynamic>>> getActiveKots(String companyId) async => [
    for (var i = 1; i <= 24; i++)
      {
        'id': 'k$i',
        'company_id': 'c1',
        'bill_id': 'b',
        'table_session_id': 's$i',
        'table_session': {
          'table_master': {'table_number': 'T-$i'},
        },
        'kot_number': '$i',
        'status': i % 5 == 0 ? 'done' : 'pending',
        'created_by': 'u',
        'created_at': ago(i * 2),
        'kot_item': [
          {
            'id': 'a$i',
            'kot_id': 'k$i',
            'item_name_snapshot': 'Margherita Pizza',
            'qty': 2,
          },
          {
            'id': 'c$i',
            'kot_id': 'k$i',
            'item_name_snapshot': 'Cold Brew',
            'qty': 1,
          },
        ],
      },
  ];

  @override
  Future<List<Map<String, dynamic>>> getUsersForCompany(
    String companyId,
  ) async => [
    for (var i = 0; i < 20; i++)
      {
        'id': 'w$i',
        'company_id': 'c1',
        'username': 'w$i',
        'user_name': 'Waiter $i',
        'user_role': 'waiter',
        'user_active': true,
        'is_waiter_eligible': true,
        'is_login': i % 5 != 0,
      },
  ];

  @override
  Future<Map<String, dynamic>> getDashboardSummary(
    String companyId, {
    required DateTime since,
  }) async => {
    'payments': [
      {'mode': 'upi', 'total': 27395},
      {'mode': 'cash', 'total': 13698},
      {'mode': 'card', 'total': 7827},
    ],
    'waiters': [
      {'waiter_id': 'w1', 'total': 14250},
    ],
    'top': [
      {'name': 'Caramel Latte', 'qty': 34},
    ],
    'yesterday': 43000,
    'recent': [
      for (var i = 0; i < 10; i++)
        {
          'bill_number': 'B-${2094 - i}',
          'bill_date': ago(i * 9),
          'total_amount': 1180,
          'payment_mode': 'upi',
          'status': i == 6 ? 'cancelled' : 'paid',
          'table_name': 'T-$i',
        },
    ],
  };

  @override
  Future<List<Map<String, dynamic>>> getCurrentStock(String companyId) async =>
      [
        {
          'name': 'Oat Milk',
          'unit': 'L',
          'current_stock': 1.5,
          'reorder_level': 5,
          'is_low_stock': true,
        },
      ];

  @override
  Future<Map<String, dynamic>?> getCompany(String companyId) async => null;

  @override
  Future<Map<String, dynamic>?> getCompanySettings(String companyId) async =>
      null;

  @override
  Future<List<Map<String, dynamic>>> getBills(
    String companyId, {
    DateTime? startDate,
    DateTime? endDate,
  }) async => [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> pumpDashboard(
  WidgetTester tester, {
  Access access = Access.admin,
  Size size = const Size(1600, 1000),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [currentAccessProvider.overrideWithValue(access)],
      child: const MaterialApp(
        home: Scaffold(body: DashboardScreen(companyId: 'c1')),
      ),
    ),
  );
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Stops the screen's timers.
Future<void> close(WidgetTester tester) => tester.pumpWidget(const SizedBox());

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Backend.use(FakeDashboardBackend());
  });

  testWidgets('shows every section with real figures', (tester) async {
    await pumpDashboard(tester);
    expect(tester.takeException(), isNull);
    for (final text in [
      '3D Floor Plan',
      'Active Orders',
      'Kitchen',
      'Last 10 Bills',
      'Waiters',
      'Payment Split & Till',
      'Low Stock',
      '30 / 40',
      '16 / 20',
      '₹48,920',
    ]) {
      expect(find.text(text), findsWidgets, reason: text);
    }
    await close(tester);
  });

  testWidgets('without dash.money no sales, till or bills are shown', (
    tester,
  ) async {
    await pumpDashboard(
      tester,
      access: const Access({'dash.view': AccessLevel.allow}),
    );
    expect(find.text('30 / 40'), findsOneWidget);
    for (final text in [
      '₹48,920',
      'Payment Split & Till',
      'Last 10 Bills',
      "TODAY'S SALES",
      'CASH TILL',
    ]) {
      expect(find.text(text), findsNothing, reason: text);
    }
    expect(find.text('⇄ Assign / Transfer Waiter'), findsNothing);
    await close(tester);
  });

  testWidgets('a filter wraps the tables downwards', (tester) async {
    await pumpDashboard(tester);
    Offset at(String table) => tester.getTopLeft(
      find.descendant(
        of: find.byKey(const ValueKey('Main')),
        matching: find.text(table),
      ),
    );
    expect(at('T-9').dy, at('T-1').dy);
    await tester.tap(find.text('Busy').first);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('Main')), findsOneWidget);
    expect(at('T-10').dy, greaterThanOrEqualTo(at('T-1').dy));
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('fits a tablet and a phone', (tester) async {
    for (final size in [const Size(1000, 800), const Size(390, 844)]) {
      await pumpDashboard(tester, size: size);
      expect(tester.takeException(), isNull, reason: '$size');
      await close(tester);
    }
  });
}
