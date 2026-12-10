import 'package:cafe/features/orders/order_composer_screen.dart';
import 'package:cafe/features/orders/tables_screen.dart';
import 'package:cafe/models/access.dart';
import 'package:cafe/models/company_settings.dart';
import 'package:cafe/models/counter_billing.dart';
import 'package:cafe/features/orders/widgets/counter_floor.dart';
import 'package:cafe/features/orders/widgets/counter_table_panel.dart';
import 'package:cafe/features/orders/widgets/tables_floor.dart' show matchTable;
import 'package:cafe/features/orders/widgets/waiter_picker_dialog.dart';
import 'package:cafe/models/menu_timing.dart';
import 'package:cafe/models/models.dart';
import 'package:cafe/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

ItemVariant _variant(String id, String item, String name) =>
    ItemVariant.fromJson({
      'id': id,
      'item_id': item,
      'variant_name': name,
      'base_rate': 80,
    });

Item _item(String id, String name, String section, List<String> variants) {
  final base = Item.fromJson({
    'id': id,
    'company_id': 'c1',
    'item_name': name,
    'has_variants': variants.isNotEmpty,
    'section_label': section,
  });
  return base.copyWith(
    variants: [
      for (var i = 0; i < variants.length; i++)
        _variant('$id-$i', id, variants[i]),
    ],
  );
}

final _items = [
  _item('i1', 'Coffee', 'Drinks', const []),
  _item('i2', 'Dosa', 'Tiffin', const ['Masala Dosa', 'Ghee Dosa']),
];

CafeTable _table(String id, String number) =>
    CafeTable(id: id, companyId: 'c1', tableNumber: number);

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('order screen', () {
    late ProviderContainer container;

    Future<void> pump(
      WidgetTester tester, {
      Size size = const Size(1300, 800),
      bool mainSystem = true,
      List<CoverLine> sent = const [],
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      container = ProviderContainer(
        overrides: [
          allItemsProvider.overrideWith((ref, id) async => _items),
          itemCategoriesProvider.overrideWith((ref, id) async => const []),
          companyProvider.overrideWith((ref, id) async => null),
          menuTimingProvider.overrideWith(
            (ref, id) async => MenuTimingData.empty,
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
              table: _table('t2', '2'),
              coverNumber: 1,
              coverLabel: 'Cover 1',
              isMainSystem: mainSystem,
              coverId: sent.isEmpty ? null : 'cv1',
              sent: sent,
              sentTotal: sent.isEmpty ? 0 : 80,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    Future<void> enter(WidgetTester tester) async {
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
    }

    List<(String?, int)> cart() => [
      for (final c in container.read(cartProvider('t2')))
        (c.variant?.variantName ?? c.item.itemName, c.qty),
    ];

    TextField search(WidgetTester tester) =>
        tester.widget<TextField>(find.byType(TextField).first);

    testWidgets('type "ghee dos" + Enter adds it; Enter again adds one more', (
      tester,
    ) async {
      await pump(tester);
      expect(search(tester).focusNode!.hasFocus, isTrue, reason: 'ready to type');

      tester.testTextInput.enterText('ghee dos');
      await tester.pump();
      await enter(tester);
      expect(cart(), [('Ghee Dosa', 1)]);
      expect(search(tester).focusNode!.hasFocus, isTrue, reason: 'stays ready');
      expect(
        search(tester).controller!.selection,
        const TextSelection(baseOffset: 0, extentOffset: 8),
        reason: 'the next typing replaces the search',
      );

      await enter(tester);
      expect(cart(), [('Ghee Dosa', 2)]);
    });

    testWidgets('looks like the preview: bar, Back/Esc, chips, ticket', (
      tester,
    ) async {
      await pump(tester);
      expect(find.text('Main system'), findsOneWidget);
      expect(find.text('Back'), findsOneWidget);
      expect(find.text('Esc'), findsOneWidget);
      expect(find.byTooltip('Back (Esc)'), findsOneWidget);
      expect(find.byIcon(Icons.mic_rounded), findsNothing);
      expect(find.text('2 · Cover 1'), findsOneWidget);
      expect(find.text('New cover'), findsOneWidget);
      expect(find.textContaining('One tap = one quantity'), findsOneWidget);
      expect(find.text('Send KOT'), findsOneWidget);
      expect(find.text('Bill this cover'), findsNothing);
      expect(find.text('Cart'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a running cover shows what was sent and can be billed', (
      tester,
    ) async {
      await pump(tester, sent: const [CoverLine('Ghee Dosa', 2, 40)]);
      expect(find.text('Adding items'), findsOneWidget);
      expect(find.text('ALREADY SENT TO KITCHEN'), findsOneWidget);
      expect(find.text('× 2'), findsOneWidget);
      expect(find.text('Cover total'), findsOneWidget);
      expect(find.text('Bill this cover'), findsOneWidget);

      await tester.tap(find.text('Coffee'));
      await tester.pump();
      expect(find.text('NEW — WILL GO IN NEXT KOT'), findsOneWidget);
      expect(find.text('Bill this cover'), findsNothing);

      await tester.tap(find.text('✎ Edit sent'));
      await tester.pump();
      expect(find.text('Editing'), findsOneWidget);
      await tester.tap(find.byTooltip('Less Ghee Dosa'));
      await tester.pump();
      expect(find.text('−1 · was 2'), findsOneWidget);
      expect(find.text('Save & send KOT'), findsOneWidget);
    });

    testWidgets('own-device mode keeps its screen', (tester) async {
      await pump(tester, mainSystem: false);
      expect(find.text('Cart'), findsOneWidget);
      expect(find.text('Main system'), findsNothing);
    });

    testWidgets('Enter on an empty search adds nothing', (tester) async {
      await pump(tester);
      await enter(tester);
      expect(cart(), isEmpty);
    });

    testWidgets('searching looks in every category', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Drinks').first);
      await tester.pump();
      await tester.showKeyboard(find.byType(TextField).first);
      tester.testTextInput.enterText('ghee');
      await tester.pump();
      await enter(tester);
      expect(cart(), [('Ghee Dosa', 1)]);
    });

    testWidgets('a phone does not open the keyboard by itself', (tester) async {
      await pump(tester, size: const Size(390, 800));
      expect(search(tester).focusNode!.hasFocus, isFalse);
    });
  });

  testWidgets('counter flow: "/", "t2", Enter, "ghee dos", Enter', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        tablesProvider.overrideWith(
          (ref, id) async => [_table('t1', '1'), _table('t2', '2')],
        ),
        companySettingsProvider.overrideWith(
          (ref, id) async => const CompanySettings(
            companyId: 'c1',
            waiterMode: WaiterMode.mainSystem,
          ),
        ),
        companyUsersProvider.overrideWith((ref, id) async => <UserProfile>[]),
        companyProvider.overrideWith((ref, id) async => null),
        allItemsProvider.overrideWith((ref, id) async => _items),
        itemCategoriesProvider.overrideWith((ref, id) async => const []),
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

    await tester.sendKeyEvent(LogicalKeyboardKey.slash);
    await tester.pump();
    tester.testTextInput.enterText('t2');
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pumpAndSettle();
    expect(find.byType(OrderComposerScreen), findsOneWidget);

    tester.testTextInput.enterText('ghee dos');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(
      [for (final c in container.read(cartProvider('t2'))) c.variant?.variantName],
      ['Ghee Dosa'],
    );

    // Clear the cart, Esc back, and "/" works again.
    container.read(cartProvider('t2').notifier).clear();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(OrderComposerScreen), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.slash);
    await tester.pump();
    tester.testTextInput.enterText('1');
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pumpAndSettle();
    expect(find.byType(OrderComposerScreen), findsOneWidget);
    // The Tables screen keeps a 30 s timer; remove it before the test ends.
    await tester.pumpWidget(const SizedBox());
  });

  group('table number box', () {
    final tables = [_table('a', '2'), _table('b', 'T7'), _table('c', 'Garden 1')];

    test('"t2" finds table 2 and "7" finds T7', () {
      expect(matchTable('t2', tables)?.id, 'a');
      expect(matchTable('2', tables)?.id, 'a');
      expect(matchTable('7', tables)?.id, 'b');
      expect(matchTable('garden 1', tables)?.id, 'c');
    });

    test('no match, or two matches, opens nothing', () {
      expect(matchTable('9', tables), isNull);
      expect(matchTable('t', tables), isNull);
      expect(
        matchTable('1', [_table('x', 'T1'), _table('y', 'Garden 1')]),
        isNull,
      );
    });
  });

  group('floor', () {
    Future<void> pump(WidgetTester tester, {required bool admin}) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CounterFloor(
              tables: [_table('t1', 'T1')],
              waiters: const [],
              waiterFilter: null,
              onWaiterFilter: (_) {},
              selectedId: null,
              onTap: (_) {},
              onJump: (_) {},
              adminExtras: admin,
            ),
          ),
        ),
      );
    }

    testWidgets('other roles see only the preview', (tester) async {
      await pump(tester, admin: false);
      for (final text in ['All tables', 'Table no.', 'Enter', 'e.g. 5']) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      expect(find.text('Free'), findsOneWidget);
      expect(find.text('Tap to order'), findsOneWidget);
      expect(find.text('Running total'), findsNothing);
      expect(find.text('Occupied'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an admin also sees the figures and status filters', (
      tester,
    ) async {
      await pump(tester, admin: true);
      for (final text in [
        'Running total',
        'Open covers',
        'Tables free',
        'Longest seated',
        'Occupied',
        'Available',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('a number key picks the waiter', (tester) async {
    WaiterPickResult? result;
    final waiters = [
      for (final n in ['Ravi', 'Suresh'])
        UserProfile(
          id: n,
          companyId: 'c1',
          role: 'waiter',
          fullName: n,
          employeeCode: n,
        ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await WaiterPickerDialog.show(
                context,
                tableName: '2',
                waiters: waiters,
              ),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('Keys 1–2 pick a waiter'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    await tester.pumpAndSettle();
    expect(result?.waiter?.id, 'Suresh');
  });

  testWidgets('a single waiter shows "Key 1 picks a waiter", not "Keys 1–1"', (
    tester,
  ) async {
    final waiters = [
      UserProfile(
        id: 'ravi',
        companyId: 'c1',
        role: 'waiter',
        fullName: 'Ravi',
        employeeCode: 'W1',
      ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WaiterPickerDialog(tableName: '2', waiters: waiters),
        ),
      ),
    );
    expect(find.text('Key 1 picks a waiter'), findsOneWidget);
    expect(find.textContaining('Keys 1–1'), findsNothing);
  });

  testWidgets('a busy table: Enter starts a new cover', (tester) async {
    tester.view.physicalSize = const Size(1000, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var started = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Focus(
            autofocus: true,
            child: CounterTablePanel(
              table: _table('t2', '2'),
              covers: const [],
              total: 0,
              loading: false,
              busy: false,
              waiterColor: Colors.blue,
              onClose: () {},
              onNewCover: () => started++,
              onAddItems: (_) {},
              onEditSent: (_) {},
              onBillCover: (_) {},
              onBillTable: () {},
              onReprintCover: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(started, 1);
  });
}
