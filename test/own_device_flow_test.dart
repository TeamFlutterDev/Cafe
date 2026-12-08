import 'dart:convert';

import 'package:cafe/core/backend/backend.dart';
import 'package:cafe/core/backend/pos_backend.dart';
import 'package:cafe/features/orders/order_composer_screen.dart';
import 'package:cafe/features/orders/tables_screen.dart';
import 'package:cafe/features/orders/widgets/cart_pane.dart';
import 'package:cafe/features/orders/widgets/payment_dialog.dart';
import 'package:cafe/features/orders/widgets/table_panel.dart';
import 'package:cafe/features/orders/widgets/tables_floor.dart';
import 'package:cafe/models/access.dart';
import 'package:cafe/models/company_settings.dart';
import 'package:cafe/models/counter_billing.dart';
import 'package:cafe/models/menu_timing.dart';
import 'package:cafe/models/models.dart';
import 'package:cafe/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeOwnDeviceBackend implements PosBackend {
  final savedOrders = <int>[];
  final checkedOut = <({String coverId, String mode})>[];
  final savedEdits = <Map<String, int>>[];

  bool _occupied = false;

  @override
  dynamic noSuchMethod(Invocation call) {
    switch (call.memberName) {
      case #getCoversForSession:
        return Future.value(
          _occupied
              ? <Map<String, dynamic>>[
                  {
                    'id': 'cv1',
                    'table_session_id': 's1',
                    'company_id': 'c1',
                    'cover_number': 1,
                    'status': 'active',
                    'pax': 1,
                  },
                ]
              : const <Map<String, dynamic>>[],
        );
      case #getCoverTotals:
        return Future.value(
          _occupied ? <String, double>{'cv1': 120} : <String, double>{},
        );
      case #getDetailedItemsForSession:
        return Future.value(
          _occupied
              ? <Map<String, dynamic>>[
                  {
                    'bill_item_id': 'bi1',
                    'bill_id': 'b1',
                    'cover_id': 'cv1',
                    'item_id': 'i1',
                    'item_name': 'Masala Dosa',
                    'qty': 2,
                    'rate': 60,
                    'gst_rate': 0,
                    'is_taxable': false,
                  },
                ]
              : const <Map<String, dynamic>>[],
        );
      case #getSessionBills:
        return Future.value(
          _occupied
              ? <Map<String, dynamic>>[
                  {
                    'id': 'b1',
                    'cover_id': 'cv1',
                    'bill_number': 'OPEN-12345678',
                    'status': 'open',
                    'subtotal': 120,
                    'total_amount': 120,
                  },
                ]
              : const <Map<String, dynamic>>[],
        );
      case #saveOrderWithKot:
        _occupied = true;
        savedOrders.add((call.namedArguments[#cart] as List).length);
        return Future<({String sessionId, String coverId, String? kotNumber})>
            .value((sessionId: 's1', coverId: 'cv1', kotNumber: 'K-001'));
      case #saveSentItemEdits:
        savedEdits.add(
          Map<String, int>.from(
            call.namedArguments[#targetQtyByMergeKey] as Map,
          ),
        );
        return Future<({String? cancelKotNumber, String? addKotNumber})>.value(
          (cancelKotNumber: 'K-002', addKotNumber: null),
        );
      case #checkoutCover:
        _occupied = false;
        checkedOut.add((
          coverId: call.namedArguments[#coverId] as String,
          mode: call.namedArguments[#paymentMode] as String,
        ));
        return Future<void>.value();
    }
    return super.noSuchMethod(call);
  }
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('own_device mode: free table -> TablePanel -> CartPane -> Edit sent live total -> PaymentDialog', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'user_session': jsonEncode({
        'id': 'u1',
        'company_id': 'c1',
        'user_role': 'waiter',
        'user_name': 'Ravi',
        'employee_code': 'W1',
      }),
    });
    final backend = _FakeOwnDeviceBackend();
    Backend.use(backend);
    tester.view.physicalSize = const Size(1280, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final dosa = Item.fromJson({
      'id': 'i1',
      'company_id': 'c1',
      'item_name': 'Masala Dosa',
      'base_rate': 60,
      'section_label': 'Tiffin',
    });

    final container = ProviderContainer(
      overrides: [
        tablesProvider.overrideWith(
          (ref, id) async => [
            CafeTable(id: 't1', companyId: 'c1', tableNumber: 'T1'),
          ],
        ),
        companySettingsProvider.overrideWith(
          (ref, id) async => const CompanySettings(
            companyId: 'c1',
            waiterMode: WaiterMode.ownDevice,
          ),
        ),
        companyUsersProvider.overrideWith((ref, id) async => <UserProfile>[]),
        companyProvider.overrideWith((ref, id) async => null),
        allItemsProvider.overrideWith((ref, id) async => [dosa]),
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

    // own_device shows TablesFloor (not CounterFloor) and no waiter controls.
    expect(find.byType(TablesFloor), findsOneWidget);
    expect(find.text('Table no.'), findsNothing);

    // Tapping a free table opens TablePanel (does NOT jump straight to menu).
    await tester.tap(find.text('T1'));
    await tester.pumpAndSettle();
    expect(find.byType(TablePanel), findsOneWidget);
    expect(find.text('Start a cover'), findsOneWidget);

    await tester.tap(find.text('Start a cover'));
    await tester.pumpAndSettle();
    expect(find.byType(OrderComposerScreen), findsOneWidget);
    expect(find.byType(CartPane), findsOneWidget);

    // Add 2 Masala Dosa and send KOT.
    await tester.tap(find.text('Masala Dosa').first);
    await tester.pump();
    await tester.tap(find.text('Masala Dosa').first);
    await tester.pump();
    await tester.tap(find.textContaining('Send KOT'));
    await tester.pumpAndSettle();

    expect(backend.savedOrders, [1]);
    // Close saved dialog.
    expect(find.text('KOT sent to kitchen.'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    // TablePanel now shows Cover 1 with ✎ Edit and Bill.
    expect(find.byType(TablePanel), findsOneWidget);
    expect(find.text('✎ Edit'), findsOneWidget);
    await tester.tap(find.text('✎ Edit'));
    await tester.pumpAndSettle();
    expect(find.byType(CartPane), findsOneWidget);
    expect(find.text('₹120'), findsWidgets);

    // Reducing sent qty from 2 -> 1 updates CartPane live total to ₹60!
    await tester.tap(find.byTooltip('Reduce qty'));
    await tester.pump();
    expect(find.text('Was 2 → 1'), findsOneWidget);
    expect(find.text('₹60'), findsWidgets);

    // Cancel back to TablePanel without saving edit, then Bill via PaymentDialog.
    await tester.tap(find.byTooltip('Back to table'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bill'));
    await tester.pumpAndSettle();
    expect(find.byType(PaymentDialog), findsOneWidget);
    await tester.tap(find.text('UPI'));
    await tester.pump();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();

    expect(backend.checkedOut, [(coverId: 'cv1', mode: 'UPI')]);
    expect(find.text('Cover 1 paid.'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.byType(TablePanel), findsNothing);

    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(seconds: 5));
  });

  test('CartPane.effectiveSentTotal scales sent total cleanly on edits', () {
    final lines = [
      const CoverLine('Dosa', 2, 100),
      const CoverLine('Coffee', 1, 50),
    ];
    final edited = {lines[0].mergeKey: 1}; // 200+50=250 -> 100+50=150
    final diff = diffSentLines(lines, edited);
    final total = CartPane.effectiveSentTotal(
      sent: lines,
      sentTotal: 262.5, // includes 5% tax
      editedSentQty: edited,
      sentDiff: diff,
    );
    expect(total, closeTo(157.5, 0.01));
  });
}
