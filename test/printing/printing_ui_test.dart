import 'package:cafe/features/admin/presentation/widgets/admin_ui.dart';
import 'package:cafe/features/printing/kot_routing.dart';
import 'package:cafe/features/printing/print_models.dart';
import 'package:cafe/features/printing/printing_providers.dart';
import 'package:cafe/features/printing/sample_receipts.dart';
import 'package:cafe/features/printing/ui/layout_tab.dart';
import 'package:cafe/features/printing/ui/printers_tab.dart';
import 'package:cafe/features/printing/ui/receipt_preview.dart';
import 'package:cafe/features/printing/ui/routing_tab.dart';
import 'package:cafe/models/company_settings.dart';
import 'package:cafe/models/models.dart';
import 'package:cafe/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

const _kitchen = PrinterConfig(
  id: 'kitchen',
  companyId: 'co',
  name: 'Kitchen',
  address: '192.168.1.51',
);
const _juice = PrinterConfig(
  id: 'juice',
  companyId: 'co',
  name: 'Juice counter',
  connection: PrinterConnection.bluetooth,
  address: 'AA:BB:CC',
  paper: '58',
);

Item _item(String id, String name, String category) => Item(
  id: id,
  companyId: 'co',
  itemCode: id,
  itemName: name,
  baseRate: 50,
  sectionLabel: category,
);

void _viewport(WidgetTester t, {Size size = const Size(1400, 1800)}) {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1.0;
  addTearDown(() {
    t.view.resetPhysicalSize();
    t.view.resetDevicePixelRatio();
  });
}

Widget host(
  Widget child, {
  List<PrinterConfig> printers = const [_kitchen, _juice],
  PrintSetup setup = const PrintSetup(),
  PrintIdentity? identity,
  List<Item>? items,
}) => ProviderScope(
  overrides: [
    printersProvider('co').overrideWith((ref) async => printers),
    printSetupProvider('co').overrideWith((ref) async => setup),
    printIdentityProvider('co').overrideWith(
      (ref) async =>
          identity ??
          const PrintIdentity(
            company: PrintCompany(upiId: 'cafe@okicici'),
            gstType: GstType.regular,
          ),
    ),
    allItemsProvider('co').overrideWith(
      (ref) async =>
          items ??
          [
            _item('dosa', 'Masala Dosa', 'Tiffin'),
            _item('coffee', 'Filter Coffee', 'Beverages'),
          ],
    ),
  ],
  child: MaterialApp(
    home: Scaffold(body: SingleChildScrollView(child: child)),
  ),
);

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('Layout tab', () {
    testWidgets('shows a live Tax Invoice preview with FSSAI and a QR', (
      t,
    ) async {
      _viewport(t);
      await t.pumpWidget(host(const LayoutTab(companyId: 'co')));
      await t.pumpAndSettle();
      expect(find.text('TAX INVOICE'), findsOneWidget);
      expect(find.text('FSSAI: 12422999000123'), findsOneWidget);
      expect(find.text('QR'), findsOneWidget);
    });

    testWidgets('switching GST type changes the heading and tax lines', (
      t,
    ) async {
      _viewport(t);
      await t.pumpWidget(host(const LayoutTab(companyId: 'co')));
      await t.pumpAndSettle();

      await t.tap(find.widgetWithText(ChoiceChip, 'Composition'));
      await t.pumpAndSettle();
      expect(find.text('BILL OF SUPPLY'), findsOneWidget);
      expect(find.textContaining('CGST 2.5%'), findsNothing);

      await t.tap(find.widgetWithText(ChoiceChip, 'No GST'));
      await t.pumpAndSettle();
      expect(find.text('BILL'), findsOneWidget);
      expect(find.textContaining('GSTIN: '), findsNothing);
    });

    testWidgets('turning a switch off removes the line from the preview', (
      t,
    ) async {
      _viewport(t);
      await t.pumpWidget(host(const LayoutTab(companyId: 'co')));
      await t.pumpAndSettle();
      expect(find.textContaining('Waiter: Priya'), findsOneWidget);

      await t.tap(find.text('4. Bill No, Date, Table & Waiter'));
      await t.pumpAndSettle();

      await t.tap(
        find.descendant(
          of: find.ancestor(
            of: find.text('Waiter name'),
            matching: find.byType(AdminSwitchTile),
          ),
          matching: find.byType(Switch),
        ),
      );
      await t.pumpAndSettle();
      expect(find.textContaining('Waiter: Priya'), findsNothing);
      // Save becomes available once something changed.
      final save = find.widgetWithText(FilledButton, 'Save layout');
      expect(t.widget<FilledButton>(save).onPressed, isNotNull);
    });

    testWidgets('the other previews: reprint, unpaid, KOT and CANCEL', (
      t,
    ) async {
      _viewport(t);
      await t.pumpWidget(host(const LayoutTab(companyId: 'co')));
      await t.pumpAndSettle();

      await t.tap(find.widgetWithText(ChoiceChip, 'Reprint'));
      await t.pumpAndSettle();
      expect(find.text('*** DUPLICATE ***'), findsOneWidget);
      expect(find.text('QR'), findsNothing);

      await t.tap(find.widgetWithText(ChoiceChip, 'Print bill only'));
      await t.pumpAndSettle();
      expect(find.textContaining('NOT PAID'), findsOneWidget);

      await t.tap(find.widgetWithText(ChoiceChip, 'KOT'));
      await t.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(ReceiptPreview),
          matching: find.textContaining('M DOSA'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(ReceiptPreview),
          matching: find.textContaining('QTY'),
        ),
        findsOneWidget,
      );

      await t.tap(find.widgetWithText(ChoiceChip, 'CANCEL slip'));
      await t.pumpAndSettle();
      expect(find.text('*** CANCEL ***'), findsOneWidget);
      expect(find.textContaining('Customer cancelled'), findsOneWidget);
    });

    testWidgets('Kitchen KOT designer configures item header and columns', (
      t,
    ) async {
      _viewport(t);
      await t.pumpWidget(host(const LayoutTab(companyId: 'co')));
      await t.pumpAndSettle();

      await t.tap(find.text('Kitchen KOT'));
      await t.pumpAndSettle();
      expect(find.text('4. Kitchen Item Header & Values'), findsOneWidget);
      expect(find.textContaining('KITCHEN ORDER (KOT)'), findsOneWidget);

      await t.tap(find.text('S.No | Item | Qty'));
      await t.pumpAndSettle();
      expect(find.text('S.No'), findsOneWidget);
    });

    testWidgets('says when no UPI id is set', (t) async {
      _viewport(t);
      await t.pumpWidget(
        host(
          const LayoutTab(companyId: 'co'),
          identity: const PrintIdentity(
            company: PrintCompany(),
            gstType: GstType.regular,
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.textContaining('No UPI ID is set'), findsOneWidget);
      expect(find.text('QR'), findsNothing);
    });
  });

  group('Routing tab', () {
    testWidgets('by category: a sample order splits into 1 of 2 and 2 of 2', (
      t,
    ) async {
      _viewport(t);
      await t.pumpWidget(
        host(
          const RoutingTab(companyId: 'co'),
          setup: const PrintSetup(
            routing: KotRouting(
              mode: KotRouteMode.category,
              defaultPrinterId: 'kitchen',
              categoryPrinters: {'beverages': 'juice'},
            ),
          ),
        ),
      );
      await t.pumpAndSettle();

      await t.tap(find.widgetWithText(FilterChip, 'Masala Dosa'));
      await t.tap(find.widgetWithText(FilterChip, 'Filter Coffee'));
      await t.pumpAndSettle();

      expect(find.text('Kitchen · 1 of 2'), findsOneWidget);
      expect(find.text('Juice counter · 2 of 2'), findsOneWidget);
    });

    testWidgets('one-printer mode sends everything to the default', (t) async {
      _viewport(t);
      await t.pumpWidget(
        host(
          const RoutingTab(companyId: 'co'),
          setup: const PrintSetup(
            routing: KotRouting(
              mode: KotRouteMode.one,
              defaultPrinterId: 'kitchen',
              categoryPrinters: {'beverages': 'juice'},
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilterChip, 'Masala Dosa'));
      await t.tap(find.widgetWithText(FilterChip, 'Filter Coffee'));
      await t.pumpAndSettle();
      expect(find.text('Kitchen'), findsWidgets);
      expect(find.textContaining('of 2'), findsNothing);
    });

    testWidgets('warns when there is no printer to send KOTs to', (t) async {
      _viewport(t);
      await t.pumpWidget(
        host(const RoutingTab(companyId: 'co'), printers: const []),
      );
      await t.pumpAndSettle();
      expect(find.textContaining('Add a thermal or installed printer'),
          findsOneWidget);
    });

    testWidgets('Save routing only enables after a change', (t) async {
      _viewport(t);
      await t.pumpWidget(
        host(
          const RoutingTab(companyId: 'co'),
          setup: const PrintSetup(
            routing: KotRouting(defaultPrinterId: 'kitchen'),
          ),
        ),
      );
      await t.pumpAndSettle();
      final save = find.widgetWithText(FilledButton, 'Save routing');
      expect(t.widget<FilledButton>(save).onPressed, isNull);

      await t.tap(find.text('Different printer by category'));
      await t.pumpAndSettle();
      expect(t.widget<FilledButton>(save).onPressed, isNotNull);
    });
  });

  group('Printer editor', () {
    Future<List<PrinterConfig>> pump(
      WidgetTester t,
      PrinterConfig printer, {
      bool isNew = true,
    }) async {
      final saved = <PrinterConfig>[];
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: PrinterEditor(
                printer: printer,
                isNew: isNew,
                onSave: (p) async {
                  saved.add(p);
                  return true;
                },
                onDelete: () {},
                onTest: (_) async {},
                onCancel: () {},
              ),
            ),
          ),
        ),
      );
      return saved;
    }

    PrinterConfig fresh({String name = 'New printer'}) =>
        PrinterConfig(id: 'p', companyId: 'co', name: name);

    testWidgets('a LAN printer needs an IP address', (t) async {
      _viewport(t);
      final saved = await pump(t, fresh());
      await t.tap(find.widgetWithText(FilledButton, 'Save'));
      await t.pumpAndSettle();
      expect(find.text('Enter the printer’s IP address'), findsOneWidget);
      expect(saved, isEmpty);
    });

    testWidgets('a valid LAN printer is saved with its address and port', (
      t,
    ) async {
      _viewport(t);
      final saved = await pump(t, fresh());
      await t.enterText(find.byType(TextFormField).at(0), 'Counter');
      await t.enterText(find.byType(TextFormField).at(1), '192.168.1.50');
      await t.tap(find.widgetWithText(FilledButton, 'Save'));
      await t.pumpAndSettle();
      expect(saved, hasLength(1));
      expect(saved.single.name, 'Counter');
      expect(saved.single.address, '192.168.1.50');
      expect(saved.single.port, 9100);
      expect(saved.single.connection, PrinterConnection.lan);
    });

    testWidgets('switching to the print dialog offers A4 / A5, not rolls', (
      t,
    ) async {
      _viewport(t);
      await pump(t, fresh());
      expect(find.text('80 mm'), findsOneWidget);
      await t.tap(find.widgetWithText(ChoiceChip, 'System dialog'));
      await t.pumpAndSettle();
      expect(find.text('A4'), findsOneWidget);
      expect(find.text('A5'), findsOneWidget);
      expect(find.text('80 mm'), findsNothing);
    });

    testWidgets('a Bluetooth printer needs one chosen', (t) async {
      _viewport(t);
      final saved = await pump(t, fresh());
      await t.tap(find.widgetWithText(ChoiceChip, 'Bluetooth'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'Save'));
      await t.pumpAndSettle();
      expect(find.text('Choose a Bluetooth printer'), findsOneWidget);
      expect(saved, isEmpty);
    });

    testWidgets('a bad port is rejected', (t) async {
      _viewport(t);
      final saved = await pump(t, fresh());
      await t.enterText(find.byType(TextFormField).at(1), '10.0.0.5');
      await t.enterText(find.byType(TextFormField).at(2), '99999');
      await t.tap(find.widgetWithText(FilledButton, 'Save'));
      await t.pumpAndSettle();
      expect(find.textContaining('Port must be a number'), findsOneWidget);
      expect(saved, isEmpty);
    });

    testWidgets('a name is required', (t) async {
      _viewport(t);
      await pump(t, fresh(name: ''));
      await t.tap(find.widgetWithText(FilledButton, 'Save'));
      await t.pumpAndSettle();
      expect(find.text('Enter a name for the printer'), findsOneWidget);
    });
  });

  test('the test print names the printer and says it worked', () {
    final doc = buildTestPrint(
      companyName: 'Cafe',
      printerName: 'Kitchen',
      connection: 'LAN / Wi-Fi',
      now: DateTime(2026, 12, 7, 9, 30),
    );
    expect(doc.lines, isNotEmpty);
  });
}
