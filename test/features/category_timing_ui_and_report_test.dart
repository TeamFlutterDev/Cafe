import 'dart:typed_data';

import 'package:cafe/features/orders/widgets/cart_pane.dart';
import 'package:cafe/features/orders/widgets/counter_order_view.dart';
import 'package:cafe/features/pos/models/pos_terminal_state.dart';
import 'package:cafe/features/pos/widgets/menu_timing_chip.dart';
import 'package:cafe/features/pos/widgets/pos_top_bar.dart';
import 'package:cafe/features/printing/bill_printing.dart';
import 'package:cafe/features/printing/print_coordinator.dart';
import 'package:cafe/features/printing/print_models.dart';
import 'package:cafe/features/printing/print_service.dart';
import 'package:cafe/features/printing/printer_transports.dart';
import 'package:cafe/features/printing/printing_providers.dart';
import 'package:cafe/features/printing/sample_receipts.dart';
import 'package:cafe/features/reports/report_data.dart';
import 'package:cafe/features/reports/widgets/bills_analytics_views.dart';
import 'package:cafe/models/company_settings.dart';
import 'package:cafe/models/master_lists.dart';
import 'package:cafe/models/menu_timing.dart';
import 'package:cafe/models/models.dart';
import 'package:cafe/providers/report_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeLanTransport implements PrinterTransport {
  final sentPayloads = <Uint8List>[];

  @override
  Future<void> send(PrinterConfig printer, Uint8List payload) async {
    sentPayloads.add(payload);
  }
}

void main() {
  group('Category ordering & colour resolution (Step 2)', () {
    test('orderMenuCategories respects sortOrder, active flag, and colour hex', () {
      const cats = [
        ItemCategory(
          id: 'cat-1',
          companyId: 'c1',
          name: 'Beverages',
          color: '#2563EB',
          sortOrder: 2,
          isActive: true,
        ),
        ItemCategory(
          id: 'cat-2',
          companyId: 'c1',
          name: 'Tiffin',
          color: '#EA580C',
          sortOrder: 1,
          isActive: true,
        ),
        ItemCategory(
          id: 'cat-3',
          companyId: 'c1',
          name: 'Hidden',
          color: '#000000',
          sortOrder: 0,
          isActive: false,
        ),
      ];

      final res = orderMenuCategories(
        masterCategories: cats,
        items: const [
          (categoryId: 'cat-1', sectionLabel: 'Beverages'),
          (categoryId: null, sectionLabel: 'Legacy Desserts'),
          (categoryId: 'cat-2', sectionLabel: 'Tiffin'),
          (categoryId: 'cat-3', sectionLabel: 'Hidden'),
        ],
      );

      // Tiffin (sortOrder 1) comes before Beverages (sortOrder 2), followed
      // alphabetically by extras ('Hidden' isn't promoted in active list first,
      // and legacy strings follow).
      expect(res.names.take(2).toList(), ['Tiffin', 'Beverages']);
      expect(res.names.last, 'Legacy Desserts');
      expect(res.colors['Tiffin'], '#EA580C');
      expect(res.colors['Beverages'], '#2563EB');
      expect(parseMasterHexColor(res.colors['Tiffin']), 0xFFEA580C);
    });
  });

  group('Out-of-timing report calculation (Step 6)', () {
    test('BillItem parses MySQL and Supabase out_of_time values and aggregates', () {
      final b1 = Bill.fromJson({
        'id': 'b1',
        'company_id': 'c1',
        'bill_number': 'CAFE/1',
        'subtotal': 180,
        'total_amount': 180,
        'payment_mode': 'CASH',
        'status': 'paid',
        'bill_item': [
          {
            'id': 'bi1',
            'bill_id': 'b1',
            'item_id': 'dosa',
            'item_name_snapshot': 'Masala Dosa',
            'qty': 2,
            'rate_snapshot': 90,
            'menu_session_id': 'sess-morning',
            'out_of_time': 1,
          },
          {
            'id': 'bi2',
            'bill_id': 'b1',
            'item_id': 'coffee',
            'item_name_snapshot': 'Filter Coffee',
            'qty': 1,
            'rate_snapshot': 30,
            'out_of_time': 0,
          },
        ],
      });

      final b2 = Bill.fromJson({
        'id': 'b2',
        'company_id': 'c1',
        'bill_number': 'CAFE/2',
        'subtotal': 90,
        'total_amount': 90,
        'payment_mode': 'UPI',
        'status': 'paid',
        'bill_item': [
          {
            'id': 'bi3',
            'bill_id': 'b2',
            'item_id': 'dosa',
            'item_name_snapshot': 'Masala Dosa',
            'qty': 1,
            'rate_snapshot': 90,
            'out_of_time': true,
          },
        ],
      });

      final cancelled = Bill.fromJson({
        'id': 'b3',
        'company_id': 'c1',
        'bill_number': 'CAFE/3',
        'subtotal': 100,
        'total_amount': 100,
        'payment_mode': 'CASH',
        'status': 'cancelled',
        'bill_item': [
          {
            'id': 'bi4',
            'bill_id': 'b3',
            'item_id': 'idli',
            'item_name_snapshot': 'Idli',
            'qty': 5,
            'rate_snapshot': 20,
            'out_of_time': true,
          },
        ],
      });

      final summary = outOfTimingItemsFromBills([b1, b2, cancelled]);
      expect(summary, hasLength(1));
      expect(summary.first.name, 'Masala Dosa');
      expect(summary.first.qty, 3);
      expect(summary.first.revenue, 270);
      expect(summary.first.billCount, 2);
    });
  });

  group('UI widgets: OutOfTimeBadge, CartPane & Insights Report', () {
    testWidgets('CartPane renders "out of time" badge for out-of-time items', (
      tester,
    ) async {
      final item = Item(
        id: 'i-dosa',
        companyId: 'c1',
        itemCode: 'DOS',
        itemName: 'Masala Dosa',
        baseRate: 90,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CartPane(
              title: 'T1 · Cover 1',
              cart: [CartItem(item: item, qty: 2)],
              sent: const [],
              sentTotal: 0,
              saving: false,
              outOfTimeItemIds: const {'i-dosa'},
              onChangeQty: (_, __) {},
              onClear: () {},
              onSend: () {},
              onSendAndBill: () {},
            ),
          ),
        ),
      );

      expect(find.text('Masala Dosa'), findsOneWidget);
      expect(find.text('out of time'), findsOneWidget);
    });

    testWidgets('BillsInsightsTab displays Items Sold Outside Timing card', (
      tester,
    ) async {
      final bill = Bill(
        id: 'b-oot',
        companyId: 'c1',
        billNumber: 'CAFE/42',
        subtotal: 180,
        totalAmount: 180,
        paymentMode: 'CASH',
        status: 'paid',
        items: [
          BillItem(
            id: 'bi1',
            billId: 'b-oot',
            itemId: 'i-dosa',
            itemName: 'Masala Dosa',
            qty: 2,
            rate: 90,
            outOfTime: true,
          ),
        ],
      );
      final reportState = ReportState(
        bills: [bill],
        filter: ReportDateFilter.today,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: BillsInsightsTab(
                state: reportState,
                categorySales: const {'Tiffin': 180},
                itemQuantities: const {'Masala Dosa': 2},
                itemRevenues: const {'Masala Dosa': 180},
                hourlyInsight: 'Peak hour: 12 PM',
              ),
            ),
          ),
        ),
      );

      expect(find.text('Items Sold Outside Timing'), findsOneWidget);
      expect(find.text('Masala Dosa'), findsAtLeastNWidgets(1));
      expect(find.text('out of time'), findsOneWidget);
    });

    testWidgets('CounterMenu & PosMenuToolbar accept category colors', (
      tester,
    ) async {
      final item = Item(
        id: 'i1',
        companyId: 'c1',
        itemCode: 'I1',
        itemName: 'Dosa',
        baseRate: 90,
        sectionLabel: 'Tiffin',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                PosMenuToolbar(
                  isDark: false,
                  groupView: true,
                  groups: [item],
                  selectedGroupId: null,
                  groupItemCounts: const {'i1': 1},
                  groupColors: const {'i1': Color(0xFFEA580C)},
                  totalItemCount: 1,
                  timing: MenuTimingView(
                    timing: MenuTimingData.empty,
                    now: DateTime(2026),
                    pickedSessionId: null,
                  ),
                  searchController: TextEditingController(),
                  searchFocusNode: FocusNode(),
                  searchQuery: '',
                  dietFilter: PosDietFilter.all,
                  isVoiceEnabled: false,
                  isListening: false,
                  onSelectGroup: (_) {},
                  onSearchChanged: (_) {},
                  onSearchSubmitted: () {},
                  onClearSearch: () {},
                  onToggleMic: () {},
                  onSelectDiet: (_) {},
                ),
                Expanded(
                  child: CounterMenu(
                    searchController: TextEditingController(),
                    searchFocus: FocusNode(),
                    onSearchChanged: () {},
                    onSearchSubmitted: () {},
                    onBack: () {},
                    categories: const ['Tiffin'],
                    category: null,
                    categoryColors: const {'Tiffin': Color(0xFFEA580C)},
                    onCategory: (_) {},
                    items: [(item, null)],
                    quantityOf: (_, __) => 0,
                    onAdd: (_, __) {},
                    tileWrapper: (_, child) => child,
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('Tiffin'), findsOneWidget);
      expect(find.text('Dosa'), findsNWidgets(2));
    });
  });

  group('Shared cart bill thermal printing (Classic / Quick Bill / PaymentDialog)', () {
    testWidgets('printCartBillThermal routes through PrintCoordinator when printer set', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'bill_printer_id': 'p-bill'});
      final transport = _FakeLanTransport();
      final service = PrintService(
        transports: {PrinterConnection.lan: transport},
        prepareDoc: (_, d) async => d,
      );
      const printer = PrinterConfig(
        id: 'p-bill',
        companyId: 'c1',
        name: 'Counter Printer',
        connection: PrinterConnection.lan,
        address: '192.168.1.50',
      );
      final coordinator = PrintCoordinator(
        service: service,
        loadPrinters: () async => [printer],
        loadSetup: () async => const PrintSetup(),
      );

      late BuildContext captured;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            printIdentityProvider('c1').overrideWith(
              (ref) async => const PrintIdentity(
                company: PrintCompany(name: 'Rasabhojan'),
                gstType: GstType.regular,
              ),
            ),
            printCoordinatorProvider('c1').overrideWithValue(coordinator),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) {
                captured = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      final summary = await printCartBillThermal(
        captured,
        companyId: 'c1',
        billNumber: 'CAFE/99',
        cart: [
          CartItem(
            item: Item(
              id: 'i1',
              companyId: 'c1',
              itemCode: 'D1',
              itemName: 'Masala Dosa',
              baseRate: 90,
            ),
            qty: 2,
          ),
        ],
        subtotal: 180,
        total: 189,
        paymentMode: 'CASH',
        settings: const CompanySettings(companyId: 'c1'),
      );

      expect(summary.skipped, isFalse);
      expect(summary.allSent, isTrue);
      expect(summary.sentTo, ['Counter Printer']);
      expect(transport.sentPayloads, hasLength(1));
      final ascii = String.fromCharCodes(transport.sentPayloads.first);
      expect(ascii, contains('CAFE/99'));
      expect(ascii, contains('Masala Dosa'));
    });

    testWidgets('printCartBillThermal returns skipped=true when no bill printer set', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      late BuildContext captured;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Builder(
              builder: (context) {
                captured = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      final summary = await printCartBillThermal(
        captured,
        companyId: 'c1',
        billNumber: 'CAFE/100',
        cart: [
          CartItem(
            item: Item(
              id: 'i1',
              companyId: 'c1',
              itemCode: 'D1',
              itemName: 'Idli',
              baseRate: 40,
            ),
          ),
        ],
        subtotal: 40,
        total: 40,
        paymentMode: 'UPI',
        settings: const CompanySettings(companyId: 'c1'),
      );

      expect(summary.skipped, isTrue);
    });
  });
}
