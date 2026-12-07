import 'package:cafe/features/reports/report_pdf.dart';
import 'package:cafe/features/reports/sales_reports_screen.dart';
import 'package:cafe/models/models.dart';
import 'package:cafe/models/sales_report.dart';
import 'package:cafe/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:pdf/pdf.dart';

final _now = DateTime.now();

ReportBill _bill(
  String id, {
  double sales = 100,
  String? waiterId = 'w1',
  String? waiterName = 'Ravi',
  String tableId = 't1',
  String tableName = '1',
  bool cancelled = false,
}) => ReportBill(
  id: id,
  number: 'B-$id',
  at: DateTime(_now.year, _now.month, _now.day, 12),
  sales: sales,
  discount: 0,
  guests: 2,
  covers: 1,
  paymentMode: 'upi',
  cancelled: cancelled,
  sittingId: 's-$id',
  tableId: tableId,
  tableName: tableName,
  waiterId: waiterId,
  waiterName: waiterName,
);

final _bills = [
  _bill('1', sales: 300),
  _bill(
    '2',
    sales: 200,
    waiterId: null,
    waiterName: null,
    tableId: 't2',
    tableName: '2',
  ),
  _bill('3', cancelled: true),
];

CafeTable _table(String id, String number, String section) => CafeTable(
  id: id,
  companyId: 'c1',
  tableNumber: number,
  section: section,
);

Future<void> _pump(
  WidgetTester tester, {
  List<ReportBill>? bills,
  Size size = const Size(1400, 900),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        reportBillsProvider.overrideWith((ref, query) async => bills ?? _bills),
        tablesProvider.overrideWith(
          (ref, id) async => [
            _table('t1', '1', 'AC Hall'),
            _table('t2', '2', 'Garden'),
          ],
        ),
        companyUsersProvider.overrideWith((ref, id) async => <UserProfile>[]),
        companyProvider.overrideWith((ref, id) async => null),
      ],
      child: const MaterialApp(home: SalesReportsScreen(companyId: 'c1')),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('shows totals, the "No waiter" row and cancelled count', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.text('₹500'), findsWidgets);
    expect(find.text('No waiter'), findsWidgets);
    expect(find.textContaining('1 cancelled bill excluded'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('section filter limits the totals', (tester) async {
    await _pump(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Garden'));
    await tester.pumpAndSettle();
    expect(find.text('₹500'), findsNothing);
    expect(find.text('₹200'), findsWidgets);
  });

  testWidgets('table tab shows the floor and opens a table\'s bills', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(find.text('Table-wise covers'));
    await tester.pumpAndSettle();
    expect(find.text('Guests by table'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('floor-t1')));
    await tester.pumpAndSettle();
    expect(find.text('Table 1 — bills'), findsOneWidget);
    expect(find.text('B-1'), findsOneWidget);
    expect(find.text('Cancelled'), findsOneWidget);
    expect(find.text('B-2'), findsNothing);
  });

  testWidgets('says so when there are no bills', (tester) async {
    await _pump(tester, bills: const []);
    expect(find.text('No bills in this range.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fits a 390 px phone on both tabs', (tester) async {
    await _pump(tester, size: const Size(390, 844));
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Table-wise covers'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  group('printing', () {
    for (final tab in ReportTab.values) {
      for (final format in [PdfPageFormat.a4, PdfPageFormat.a5.landscape]) {
        for (final charts in [true, false]) {
          test('${tab.name} builds a PDF '
              '(${format.width.round()} wide, charts: $charts)', () async {
            final range = ReportRange(
              DateTime(_now.year, _now.month, _now.day - 40),
              DateTime(_now.year, _now.month, _now.day + 1),
            );
            final bytes = await buildReportPdf(
              ReportPrintData(
                tab: tab,
                companyName: 'Cafe',
                rangeNote: 'demo',
                range: range,
                bills: [
                  for (var i = 0; i < 90; i++)
                    _bill('$i', tableId: 't$i', tableName: '$i'),
                ],
              ),
              format: format,
              charts: charts,
            );
            expect(bytes.length, greaterThan(1000));
          });
        }
      }
    }

    test('dashes the PDF font cannot draw are replaced', () {
      expect(pdfSafe('Cafe — 1 Dec – 5 Dec · —'), 'Cafe - 1 Dec - 5 Dec · -');
    });

    test('an empty report still builds', () async {
      final bytes = await buildReportPdf(
        ReportPrintData(
          tab: ReportTab.waiter,
          companyName: 'Cafe',
          rangeNote: 'demo',
          range: ReportRange(_now, _now),
          bills: const [],
        ),
        format: PdfPageFormat.a4,
        charts: true,
      );
      expect(bytes.length, greaterThan(500));
    });
  });
}
