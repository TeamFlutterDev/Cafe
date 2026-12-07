import 'package:cafe/features/reports/widgets/bill_receipt_inspector.dart';
import 'package:cafe/features/reports/widgets/bills_analytics_views.dart';
import 'package:cafe/features/reports/widgets/bills_kpi_strip.dart';
import 'package:cafe/features/reports/widgets/bills_ledger_pane.dart';
import 'package:cafe/features/reports/widgets/bills_style.dart';
import 'package:cafe/models/models.dart';
import 'package:cafe/providers/report_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

List<Bill> _sampleBills() => [
  Bill(
    id: 'b1',
    companyId: 'c1',
    billNumber: 'RB-1048',
    subtotal: 500,
    taxAmount: 25,
    discountAmount: 0,
    totalAmount: 525,
    paymentMode: 'UPI',
    status: 'paid',
    tableName: 'T-04',
    coverNumber: 2,
    coverLabel: 'Window Duo',
    createdAt: DateTime(2026, 12, 4, 18, 42),
    items: [
      BillItem(
        id: 'i1',
        billId: 'b1',
        itemId: 'm1',
        itemName: 'Masala Dosa',
        qty: 2,
        rate: 160,
        taxPercentage: 5,
      ),
      BillItem(
        id: 'i2',
        billId: 'b1',
        itemId: 'm2',
        itemName: 'Filter Coffee',
        qty: 2,
        rate: 90,
        taxPercentage: 5,
      ),
    ],
  ),
  Bill(
    id: 'b2',
    companyId: 'c1',
    billNumber: 'RB-1047',
    subtotal: 400,
    taxAmount: 20,
    discountAmount: 20,
    totalAmount: 400,
    paymentMode: 'CASH',
    status: 'paid',
    createdAt: DateTime(2026, 12, 4, 17, 15),
    items: [
      BillItem(
        id: 'i3',
        billId: 'b2',
        itemId: 'm3',
        itemName: 'Paneer Panini',
        qty: 2,
        rate: 200,
        taxPercentage: 5,
      ),
    ],
  ),
  Bill(
    id: 'b3',
    companyId: 'c1',
    billNumber: 'RB-1046',
    subtotal: 200,
    taxAmount: 10,
    discountAmount: 0,
    totalAmount: 210,
    paymentMode: 'CARD',
    status: 'cancelled',
    isVoided: true,
    createdAt: DateTime(2026, 12, 4, 16, 05),
    items: [
      BillItem(
        id: 'i4',
        billId: 'b3',
        itemId: 'm2',
        itemName: 'Filter Coffee',
        qty: 2,
        rate: 100,
        taxPercentage: 5,
      ),
    ],
  ),
];

void main() {
  test('formatInr formats Indian grouping and decimals', () {
    expect(formatInr(38420), '₹38,420');
    expect(formatInr(1234567.5, decimals: 2), '₹12,34,567.50');
    expect(formatInr(-420), '-₹420');
  });

  testWidgets('BillsKpiStrip renders valid totals and excludes cancelled', (tester) async {
    final state = ReportState(bills: _sampleBills());
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 1200,
            child: BillsKpiStrip(state: state, isWide: true),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Net Revenue'), findsOneWidget);
    expect(find.text('₹925'), findsOneWidget); // 525 + 400 (210 cancelled excluded)
    expect(find.text('Processed Bills'), findsOneWidget);
    expect(find.text('1 cancelled'), findsOneWidget);
    expect(find.text('₹400'), findsOneWidget); // Cash
    expect(find.text('₹525'), findsOneWidget); // Digital
  });

  testWidgets('BillsLedgerPane switches between table and mobile cards', (tester) async {
    final bills = _sampleBills();
    final ctrl = TextEditingController();
    final focus = FocusNode();
    addTearDown(() {
      ctrl.dispose();
      focus.dispose();
    });

    Bill? tapped;
    Widget buildPane(double width) => MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(
            width: width,
            child: BillsLedgerPane(
              bills: bills,
              selectedBillId: 'b1',
              searchController: ctrl,
              searchFocusNode: focus,
              statusFilter: 'ALL',
              paymentFilter: 'ALL',
              orderTypeFilter: 'ALL',
              sortColumn: BillSortColumn.time,
              sortAsc: false,
              page: 1,
              pageSize: 8,
              canEdit: true,
              canCancel: true,
              onSearchChanged: (_) {},
              onStatusChanged: (_) {},
              onPaymentChanged: (_) {},
              onOrderTypeChanged: (_) {},
              onSort: (_) {},
              onSelectBill: (b) => tapped = b,
              onPrintBill: (_) {},
              onEditBill: (_) {},
              onCancelBill: (_) {},
              onPageChanged: (_) {},
              onPageSizeChanged: (_) {},
            ),
          ),
        ),
      ),
    );

    await tester.pumpWidget(buildPane(900));
    await tester.pump();
    expect(find.text('#RB-1048'), findsOneWidget);
    expect(find.text('Showing 1–3 of 3 bills'), findsOneWidget);

    await tester.tap(find.text('#RB-1047'));
    expect(tapped?.id, 'b2');

    // Narrow mobile cards fallback
    await tester.pumpWidget(buildPane(390));
    await tester.pump();
    expect(find.text('#RB-1048'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('BillReceiptInspector displays live vs cancelled actions properly', (tester) async {
    final bills = _sampleBills();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 390,
              child: BillReceiptInspector(
                bill: bills.first,
                companyName: 'RasaBhojan',
                canEdit: true,
                canCancel: true,
                onEdit: () {},
                onCancel: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('#RB-1048'), findsOneWidget);
    expect(find.text('Masala Dosa'), findsOneWidget);
    expect(find.text('Edit Bill'), findsOneWidget);
    expect(find.text('Cancel Bill'), findsOneWidget);

    // Cancelled bill hides Edit/Cancel and shows void banner
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 390,
              child: BillReceiptInspector(
                bill: bills.last,
                companyName: 'RasaBhojan',
                canEdit: true,
                canCancel: true,
                onEdit: () {},
                onCancel: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining('voided'), findsWidgets);
    expect(find.text('Edit Bill'), findsNothing);
    expect(find.text('Cancel Bill'), findsNothing);
  });

  testWidgets('BillsOverviewTab and BillsInsightsTab render cleanly', (tester) async {
    final state = ReportState(bills: _sampleBills());

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 1100,
              child: Column(
                children: [
                  BillsOverviewTab(
                    state: state,
                    paymentInsight: 'UPI leads.',
                    hourlyInsight: 'Peak hour 6 PM.',
                  ),
                  const SizedBox(height: 16),
                  BillsInsightsTab(
                    state: state,
                    categorySales: const {'South Indian': 320, 'Beverages': 180},
                    itemQuantities: const {'Masala Dosa': 2, 'Filter Coffee': 2},
                    itemRevenues: const {'Masala Dosa': 320, 'Filter Coffee': 180},
                    hourlyInsight: 'Peak hour 6 PM.',
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Tax & Audit Summary'), findsOneWidget);
    expect(find.text('Sales by Category'), findsOneWidget);
    expect(find.text('Top Selling Items'), findsOneWidget);
    expect(find.text('Cover-wise Sales'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Full SingleChildScrollView split layout renders KPIs, table, and inspector', (tester) async {
    final bills = _sampleBills();
    final state = ReportState(bills: bills);
    final ctrl = TextEditingController();
    final focus = FocusNode();
    addTearDown(() {
      ctrl.dispose();
      focus.dispose();
    });

    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                BillsKpiStrip(state: state, isWide: true),
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: BillsLedgerPane(
                        bills: bills,
                        selectedBillId: 'b1',
                        searchController: ctrl,
                        searchFocusNode: focus,
                        statusFilter: 'ALL',
                        paymentFilter: 'ALL',
                        orderTypeFilter: 'ALL',
                        sortColumn: BillSortColumn.time,
                        sortAsc: false,
                        page: 1,
                        pageSize: 8,
                        canEdit: true,
                        canCancel: true,
                        onSearchChanged: (_) {},
                        onStatusChanged: (_) {},
                        onPaymentChanged: (_) {},
                        onOrderTypeChanged: (_) {},
                        onSort: (_) {},
                        onSelectBill: (_) {},
                        onPrintBill: (_) {},
                        onEditBill: (_) {},
                        onCancelBill: (_) {},
                        onPageChanged: (_) {},
                        onPageSizeChanged: (_) {},
                      ),
                    ),
                    const SizedBox(width: 16),
                    SizedBox(
                      width: 390,
                      child: BillReceiptInspector(
                        bill: bills.first,
                        companyName: 'RasaBhojan',
                        canEdit: true,
                        canCancel: true,
                        onEdit: () {},
                        onCancel: () {},
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Net Revenue'), findsOneWidget);
    expect(find.text('#RB-1048'), findsNWidgets(2)); // table row + receipt inspector
    expect(find.text('Print Receipt'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
