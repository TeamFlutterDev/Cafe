import 'package:cafe/features/printing/bill_printing.dart';
import 'package:cafe/features/printing/receipt_layouts.dart';
import 'package:cafe/features/printing/sample_receipts.dart';
import 'package:cafe/models/company_settings.dart';
import 'package:cafe/models/counter_billing.dart';
import 'package:cafe/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

CoverSummary cover(
  String id,
  int number,
  List<CoverLine> lines, {
  int pax = 2,
  String? billNo,
}) => CoverSummary(
  cover: TableCover(
    id: id,
    tableSessionId: 's',
    companyId: 'c',
    coverNumber: number,
    pax: pax,
  ),
  lines: lines,
  total: 0,
  paid: false,
  billNumber: billNo,
);

CoverLine line(String name, int qty, double rate, {double gst = 5}) =>
    CoverLine(name, qty, rate, gstRate: gst, hsnCode: '996331');

const identity = PrintCompany(
  name: 'Cafe',
  address: 'Road',
  gstin: '33AAAAA',
  fssai: '123',
  upiId: 'cafe@upi',
);

List<BillPrintData> build(
  List<ComputedBillGroup> groups, {
  bool printOnly = false,
  String payment = 'cash',
  double? cash,
  bool duplicate = false,
  DiscountKind kind = DiscountKind.percent,
  double discount = 0,
  String billNumber = 'B/1',
}) => billDataFromGroups(
  company: identity,
  groups: groups,
  billNumber: billNumber,
  gstType: GstType.regular,
  printOnly: printOnly,
  paymentMode: payment,
  tableName: 'T5',
  waiterName: 'Priya',
  cashReceived: cash,
  isDuplicate: duplicate,
  discountKind: kind,
  discountValue: discount,
  now: DateTime(2026, 12, 7, 12),
);

List<ComputedBillGroup> groups(
  List<CoverSummary> covers, {
  BillSplitMode mode = BillSplitMode.combined,
  DiscountKind kind = DiscountKind.percent,
  double discount = 0,
}) => computeBillGroups(
  selectedCovers: covers,
  splitMode: mode,
  discountKind: kind,
  discountValue: discount,
  gstType: GstType.regular,
  roundOffMode: RoundOffMode.nearest1,
);

void main() {
  final dosa = line('Masala Dosa', 2, 100);
  final tea = line('Tea', 1, 20, gst: 0);

  test('one cover becomes one bill with its lines and totals', () {
    final g = groups([cover('a', 1, [dosa])]);
    final bills = build(g);
    expect(bills, hasLength(1));
    final b = bills.single;
    expect(b.billNo, 'B/1');
    expect(b.companyName, 'Cafe');
    expect(b.gstin, '33AAAAA');
    expect(b.tableLabel, 'T5');
    expect(b.coverLabel, 'Cover 1');
    expect(b.waiterName, 'Priya');
    expect(b.pax, 2);
    expect(b.lines.single.name, 'Masala Dosa');
    expect(b.lines.single.qty, 2);
    expect(b.lines.single.hsn, '996331');
    expect(b.subtotal, 200);
    expect(b.total, g.single.total);
    expect(b.isPaid, isTrue);
    expect(b.paymentMode, 'Cash');
    expect(b.upiId, 'cafe@upi');
  });

  test('a single GST rate is shown on the tax lines, mixed rates are not', () {
    expect(build(groups([cover('a', 1, [dosa])])).single.gstRate, 5);
    // Zero-rated items don't count; two different rates are mixed.
    expect(build(groups([cover('a', 1, [dosa, tea])])).single.gstRate, 5);
    final juice = line('Juice', 1, 50, gst: 18);
    expect(
      build(groups([cover('a', 1, [dosa, juice])])).single.gstRate,
      isNull,
    );
  });

  test('a combined bill lists the covers and adds up the guests', () {
    final g = groups([
      cover('a', 1, [dosa], pax: 2),
      cover('b', 2, [tea], pax: 3),
    ]);
    final bills = build(g);
    expect(bills, hasLength(1));
    expect(bills.single.coverLabel, 'Covers: 1, 2');
    expect(bills.single.pax, 5);
    expect(bills.single.lines, hasLength(2));
  });

  test('separate bills use each cover’s own bill number', () {
    final g = groups([
      cover('a', 1, [dosa], billNo: 'B/11'),
      cover('b', 2, [tea]),
    ], mode: BillSplitMode.separate);
    final bills = build(g);
    expect(bills, hasLength(2));
    expect(bills[0].billNo, 'B/11');
    expect(bills[1].billNo, 'B/1-2');
  });

  test('print bill only is unpaid and shows no payment', () {
    final b = build(groups([cover('a', 1, [dosa])]), printOnly: true).single;
    expect(b.isPaid, isFalse);
  });

  test('cash received and change show on a single paid bill', () {
    final g = groups([cover('a', 1, [dosa])]);
    final b = build(g, cash: 500).single;
    expect(b.received, 500);
    expect(b.change, closeTo(500 - g.single.total, 0.001));
  });

  test('with several bills no single change is printed', () {
    final g = groups([
      cover('a', 1, [dosa]),
      cover('b', 2, [tea]),
    ], mode: BillSplitMode.separate);
    final bills = build(g, cash: 1000);
    expect(bills.every((b) => b.received == null && b.change == null), isTrue);
  });

  test('a percent discount is labelled with its percentage', () {
    final g = groups([cover('a', 1, [dosa])], discount: 10);
    final b = build(g, discount: 10).single;
    expect(b.discountLabel, 'Discount (10%)');
    expect(b.discountAmount, 20);
  });

  test('a rupee discount is labelled plainly', () {
    final g = groups(
      [cover('a', 1, [dosa])],
      kind: DiscountKind.flat,
      discount: 25,
    );
    final b = build(g, kind: DiscountKind.flat, discount: 25).single;
    expect(b.discountLabel, 'Discount');
    expect(b.discountAmount, 25);
  });

  test('a reprint is marked', () {
    final b = build(groups([cover('a', 1, [dosa])]), duplicate: true).single;
    expect(b.isDuplicate, isTrue);
  });

  test('payment modes read nicely', () {
    String mode(String p) =>
        build(groups([cover('a', 1, [dosa])]), payment: p).single.paymentMode!;
    expect(mode('upi'), 'UPI');
    expect(mode('card'), 'Card');
    expect(mode('cash'), 'Cash');
  });
}
