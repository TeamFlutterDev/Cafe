/// Every counter key through the real Tables screen, with a stand-in backend.
library;

import 'dart:convert';

import 'package:cafe/core/backend/backend.dart';
import 'package:cafe/core/backend/pos_backend.dart';
import 'package:cafe/features/orders/order_composer_screen.dart';
import 'package:cafe/features/orders/tables_screen.dart';
import 'package:cafe/features/orders/widgets/counter_bill_dialog.dart';
import 'package:cafe/features/orders/widgets/counter_table_panel.dart';
import 'package:cafe/models/access.dart';
import 'package:cafe/models/company_settings.dart';
import 'package:cafe/models/menu_timing.dart';
import 'package:cafe/models/models.dart';
import 'package:cafe/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeBackend implements PosBackend {
  final sent = <int>[];

  @override
  dynamic noSuchMethod(Invocation call) {
    switch (call.memberName) {
      case #getCoversForSession:
        return Future.value(<Map<String, dynamic>>[
          {
            'id': 'cv1',
            'table_session_id': 's5',
            'company_id': 'c1',
            'cover_number': 1,
            'status': 'active',
            'pax': 2,
          },
        ]);
      case #getCoverTotals:
        return Future.value(<String, double>{'cv1': 80});
      case #getDetailedItemsForSession:
        return Future.value(<Map<String, dynamic>>[
          {'cover_id': 'cv1', 'item_name': 'Ghee Dosa', 'qty': 2, 'rate': 40},
        ]);
      case #getSessionBills:
        return Future.value(<Map<String, dynamic>>[]);
      case #saveOrderWithKot:
        sent.add((call.namedArguments[#cart] as List).length);
        return Future<({String sessionId, String coverId, String? kotNumber})>
            .value((sessionId: 's1', coverId: 'cv9', kotNumber: null));
      case #createCover:
        return Future.value(<String, dynamic>{'id': 'cv2'});
    }
    return super.noSuchMethod(call);
  }
}

final _coffee = Item.fromJson({
  'id': 'i1',
  'company_id': 'c1',
  'item_name': 'Coffee',
  'base_rate': 20,
});

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('/ t1 Enter, type, Ctrl+Enter, / t5 Enter, Enter, Esc, bill keys', (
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
    });
    final backend = _FakeBackend();
    Backend.use(backend);
    tester.view.physicalSize = const Size(1500, 950);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final container = ProviderContainer(
      overrides: [
        tablesProvider.overrideWith(
          (ref, id) async => [
            CafeTable(id: 't1', companyId: 'c1', tableNumber: 'T1'),
            CafeTable(
              id: 't5',
              companyId: 'c1',
              tableNumber: 'T5',
              isOccupied: true,
              activeSessionId: 's5',
              activeCoverCount: 1,
              activeOrderTotal: 80,
            ),
          ],
        ),
        companySettingsProvider.overrideWith(
          (ref, id) async => const CompanySettings(
            companyId: 'c1',
            waiterMode: WaiterMode.mainSystem,
          ),
        ),
        companyUsersProvider.overrideWith(
          (ref, id) async => [
            UserProfile(
              id: 'w1',
              companyId: 'c1',
              role: 'waiter',
              fullName: 'Ravi',
              employeeCode: 'W1',
              isWaiterEligible: true,
            ),
          ],
        ),
        companyProvider.overrideWith((ref, id) async => null),
        allItemsProvider.overrideWith((ref, id) async => [_coffee]),
        menuTimingProvider.overrideWith(
          (ref, id) async => MenuTimingData.empty,
        ),
        currentAccessProvider.overrideWithValue(Access.admin),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: TablesScreen(companyId: 'c1')),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> key(LogicalKeyboardKey k) async {
      await tester.sendKeyEvent(k);
      await tester.pumpAndSettle();
    }

    Future<void> jump(String table) async {
      await key(LogicalKeyboardKey.slash);
      tester.testTextInput.enterText(table);
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pumpAndSettle();
    }

    // "/" works right away, with nothing clicked.
    await jump('1');
    expect(find.byType(OrderComposerScreen), findsOneWidget);

    // Type, Enter adds, Ctrl+Enter sends the KOT and returns to the tables.
    tester.testTextInput.enterText('cof');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(backend.sent, [1], reason: 'one KOT with one line');
    expect(find.byType(OrderComposerScreen), findsNothing);

    // Esc closes the panel that opened after sending.
    await key(LogicalKeyboardKey.escape);
    expect(find.byType(CounterTablePanel), findsNothing);

    // A busy table opens its panel; Enter starts a new cover.
    await jump('t5');
    expect(find.byType(CounterTablePanel), findsOneWidget);
    await key(LogicalKeyboardKey.enter);
    expect(find.byType(OrderComposerScreen), findsOneWidget);
    expect(find.text('T5 · Cover 2'), findsOneWidget);

    // Esc goes back to the panel, Enter starts a new cover again, Esc returns,
    // and Esc closes the panel.
    await key(LogicalKeyboardKey.escape);
    expect(find.byType(OrderComposerScreen), findsNothing);
    expect(find.byType(CounterTablePanel), findsOneWidget);
    await key(LogicalKeyboardKey.enter);
    expect(find.byType(OrderComposerScreen), findsOneWidget);
    expect(find.text('T5 · Cover 2'), findsOneWidget);
    await key(LogicalKeyboardKey.escape);
    expect(find.byType(OrderComposerScreen), findsNothing);
    expect(find.byType(CounterTablePanel), findsOneWidget);

    // Bill the cover: the bill box opens, Esc closes it.
    await tester.tap(find.textContaining('Bill ₹'));
    await tester.pumpAndSettle();
    expect(find.byType(CounterBillDialog), findsOneWidget);
    await key(LogicalKeyboardKey.keyU);
    await key(LogicalKeyboardKey.escape);
    expect(find.byType(CounterBillDialog), findsNothing);
    await key(LogicalKeyboardKey.escape);
    expect(find.byType(CounterTablePanel), findsNothing);

    // "/" still works after all that.
    await jump('1');
    expect(find.byType(OrderComposerScreen), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });
}
