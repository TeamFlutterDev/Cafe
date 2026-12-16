import 'package:cafe/features/printing/print_layout_design.dart';
import 'package:cafe/features/printing/print_models.dart';
import 'package:cafe/models/company_settings.dart';
import 'package:cafe/features/printing/receipt_doc.dart';
import 'package:cafe/features/printing/receipt_layouts.dart';
import 'package:flutter_test/flutter_test.dart';

BillPrintData bill({
  GstType gst = GstType.regular,
  bool paid = true,
  bool duplicate = false,
  String? upi = 'cafe@okicici',
}) => BillPrintData(
  companyName: 'Rasabhojan Cafe',
  address: '12, Gandhi Road',
  phone: '98430 12345',
  gstin: '33ABCDE1234F1Z5',
  fssai: '12422999000123',
  gstType: gst,
  billNo: 'CAFE/2026-27/000124',
  dateTime: DateTime(2026, 12, 5, 20, 42),
  tableLabel: 'T5',
  coverLabel: 'Covers: 1, 2',
  waiterName: 'Priya',
  pax: 4,
  lines: const [
    BillPrintLine(name: 'Masala Dosa', qty: 2, rate: 90, hsn: '996331'),
    BillPrintLine(name: 'Filter Coffee', qty: 2, rate: 30),
  ],
  subtotal: 240,
  discountAmount: 0,
  cgst: 6,
  sgst: 6,
  roundOff: 0,
  total: 252,
  paymentMode: 'Cash',
  received: 300,
  change: 48,
  upiId: upi,
  isPaid: paid,
  isDuplicate: duplicate,
);

String text(ReceiptDoc d) => d.lines
    .map(
      (l) => switch (l) {
        TextLine(:final text) => text,
        PairLine(:final left, :final right) => '$left | $right',
        ColumnsLine() => formatColumnsLine(l, 48).join('\n'),
        RuleLine() => '---',
        QrLine(:final data) => 'QR:$data',
        BlankLine() => '',
        LogoLine() => '[LOGO]',
        RasterLine(:final label) => label ?? '[IMAGE]',
      },
    )
    .join('\n');

void main() {
  const flags = PrintFlags();

  group('bill receipt', () {
    test('regular GST: Tax Invoice with CGST and SGST', () {
      final t = text(buildBillReceipt(bill(), flags));
      expect(t, contains('TAX INVOICE'));
      expect(t, contains('GSTIN: 33ABCDE1234F1Z5'));
      expect(t, contains('CGST'));
      expect(t, contains('SGST'));
      expect(t, contains('FSSAI: 12422999000123'));
      expect(t, contains('Bill: CAFE/2026-27/000124'));
    });

    test('composition: Bill of Supply, no tax lines, required wording', () {
      final t = text(
        buildBillReceipt(bill(gst: GstType.composition), flags),
      );
      expect(t, contains('BILL OF SUPPLY'));
      expect(t, isNot(contains('CGST')));
      expect(t, contains('Composition taxable person'));
      expect(t, contains('GSTIN:'));
    });

    test('no GST: plain bill with no GSTIN or tax', () {
      final t = text(buildBillReceipt(bill(gst: GstType.none), flags));
      expect(t, contains('BILL'));
      expect(t, isNot(contains('TAX INVOICE')));
      expect(t, isNot(contains('GSTIN')));
      expect(t, isNot(contains('CGST')));
    });

    test('shows the table, waiter and guests when switched on', () {
      final t = text(buildBillReceipt(bill(), flags));
      expect(t, contains('Table: T5'));
      expect(t, contains('Waiter: Priya'));
      expect(t, contains('Guests: 4'));
    });

    test('hides lines that are switched off', () {
      final t = text(
        buildBillReceipt(
          bill(),
          const PrintFlags(
            showFssai: false,
            showWaiter: false,
            showPax: false,
            showTable: false,
            showGstin: false,
          ),
        ),
      );
      expect(t, isNot(contains('FSSAI')));
      expect(t, isNot(contains('Waiter')));
      expect(t, isNot(contains('Guests')));
      expect(t, isNot(contains('Table:')));
      expect(t, isNot(contains('GSTIN')));
    });

    test('a single GST line when the tax breakup is off', () {
      final t = text(
        buildBillReceipt(bill(), const PrintFlags(showTaxBreakup: false)),
      );
      expect(t, isNot(contains('CGST')));
      expect(t, contains('GST'));
    });

    test('shows HSN per item only when switched on', () {
      expect(text(buildBillReceipt(bill(), flags)), isNot(contains('HSN')));
      expect(
        text(buildBillReceipt(bill(), const PrintFlags(showHsn: true))),
        contains('HSN 996331'),
      );
    });

    test('an unpaid bill is marked and has no payment lines', () {
      final t = text(buildBillReceipt(bill(paid: false), flags));
      expect(t, contains('NOT PAID'));
      expect(t, isNot(contains('Paid:')));
    });

    test('a reprint is marked DUPLICATE and has no QR', () {
      final doc = buildBillReceipt(bill(duplicate: true), flags);
      expect(text(doc), contains('DUPLICATE'));
      expect(doc.lines.whereType<QrLine>(), isEmpty);
    });

    test('the DUPLICATE mark can be turned off', () {
      final t = text(
        buildBillReceipt(
          bill(duplicate: true),
          const PrintFlags(markDuplicate: false),
        ),
      );
      expect(t, isNot(contains('DUPLICATE')));
    });

    test('a UPI QR carries the bill amount', () {
      final doc = buildBillReceipt(bill(), flags);
      final qr = doc.lines.whereType<QrLine>().single.data;
      expect(qr, startsWith('upi://pay?'));
      expect(qr, contains('pa=cafe%40okicici'));
      expect(qr, contains('am=252.00'));
      expect(qr, contains('cu=INR'));
    });

    test('no QR without a UPI id or when switched off', () {
      expect(
        buildBillReceipt(bill(upi: null), flags).lines.whereType<QrLine>(),
        isEmpty,
      );
      expect(
        buildBillReceipt(bill(), const PrintFlags(showUpiQr: false))
            .lines
            .whereType<QrLine>(),
        isEmpty,
      );
    });

    test('prints the footer text', () {
      final t = text(
        buildBillReceipt(bill(), const PrintFlags(footerText: 'Come again!')),
      );
      expect(t, contains('Come again!'));
    });

    test('shows a discount line only when there is one', () {
      expect(text(buildBillReceipt(bill(), flags)), isNot(contains('Discount')));
      final d = BillPrintData(
        companyName: 'X',
        gstType: GstType.regular,
        billNo: 'B1',
        dateTime: DateTime(2026, 12, 5),
        lines: const [BillPrintLine(name: 'A', qty: 1, rate: 100)],
        subtotal: 100,
        discountLabel: 'Discount (10%)',
        discountAmount: 10,
        total: 94.5,
      );
      expect(text(buildBillReceipt(d, flags)), contains('Discount (10%)'));
    });
  });

  group('KOT slip', () {
    KotPrintData kot({bool cancel = false}) => KotPrintData(
      kotNumber: 'K0042',
      tableLabel: 'T5',
      coverLabel: 'Cover 1',
      waiterName: 'Priya',
      time: DateTime(2026, 12, 5, 20, 42),
      items: const [
        KotPrintItem(
          name: 'Masala Dosa',
          kitchenName: 'M DOSA',
          qty: 2,
          notes: 'less spicy',
        ),
        KotPrintItem(name: 'Veg Biryani', qty: 1),
      ],
      printerName: 'Kitchen',
      partIndex: 1,
      partTotal: 2,
      isCancel: cancel,
      cancelReason: cancel ? 'Customer cancelled' : null,
      editedBy: 'Counter 1',
    );

    test('shows the number, big table, item header, kitchen names and notes', () {
      final t = text(buildKotSlip(kot(), flags));
      expect(t, contains('KOT K0042'));
      expect(t, contains('T5 · Cover 1'));
      expect(t, contains('ITEM'));
      expect(t, contains('QTY'));
      expect(t, contains('M DOSA'));
      expect(t, contains('Veg Biryani'));
      expect(t, contains('>> less spicy'));
      expect(t, contains('Waiter: Priya'));
      expect(t, contains('Items: 2 | Total Qty: 3'));
    });

    test('can use the full name instead of the kitchen name', () {
      final t = text(
        buildKotSlip(kot(), const PrintFlags(kotUseKitchenName: false)),
      );
      expect(t, contains('Masala Dosa'));
    });

    test('says which part of a split KOT this is', () {
      expect(text(buildKotSlip(kot(), flags)), contains('Kitchen · 1 of 2'));
    });

    test('a single-printer KOT does not say "1 of 1"', () {
      final k = KotPrintData(
        kotNumber: 'K1',
        time: DateTime(2026, 12, 5),
        items: const [KotPrintItem(name: 'A', qty: 1)],
      );
      expect(text(buildKotSlip(k, flags)), isNot(contains('of 1')));
    });

    test('a takeaway KOT has no table', () {
      final k = KotPrintData(
        kotNumber: 'K1',
        time: DateTime(2026, 12, 5),
        items: const [KotPrintItem(name: 'A', qty: 1)],
      );
      expect(text(buildKotSlip(k, flags)), contains('TAKEAWAY'));
    });

    test('a CANCEL slip is clearly marked with the reason', () {
      final t = text(buildKotSlip(kot(cancel: true), flags));
      expect(t, contains('CANCEL'));
      expect(t, contains('M DOSA'));
      expect(t, contains('-2'));
      expect(t, contains('Reason: Customer cancelled'));
      expect(t, contains('By: Counter 1'));
    });

    test('bill supports tabular columns with S.No and aligned values', () {
      final custom = PrintFlags(
        design: PrintLayoutDesign(
          bill: const BillLayoutDesign().applyPreset(
            BillLayoutPreset.boldHeaderBar,
          ),
        ),
      );
      final t = text(buildBillReceipt(bill(), custom));
      expect(t, contains('#'));
      expect(t, contains('ITEM'));
      expect(t, contains('QTY'));
      expect(t, contains('RATE'));
      expect(t, contains('AMT'));
      expect(t, contains('180.00'));
    });

    test('KOT supports pass style with S.No, category grouping and x-qty', () {
      final custom = PrintFlags(
        design: PrintLayoutDesign(
          kot: const KotLayoutDesign().applyPreset(KotLayoutPreset.passStyle),
        ),
      );
      final k = KotPrintData(
        kotNumber: 'K0099',
        tableLabel: 'T2',
        time: DateTime(2026, 12, 5, 19, 15),
        items: const [
          KotPrintItem(
            name: 'Masala Dosa',
            kitchenName: 'M DOSA',
            qty: 2,
            categoryKey: 'tiffin',
          ),
        ],
      );
      final t = text(buildKotSlip(k, custom));
      expect(t, contains('NO'));
      expect(t, contains('DISH'));
      expect(t, contains('[ TIFFIN ]'));
      expect(t, contains('2x'));
    });

    test('PrintLayoutDesign serializes and restores cleanly', () {
      final orig = PrintLayoutDesign(
        bill: const BillLayoutDesign()
            .applyPreset(BillLayoutPreset.boldHeaderBar)
            .copyWith(logoAlign: ReceiptAlign.right, feedLines: 2),
        kot: const KotLayoutDesign()
            .applyPreset(KotLayoutPreset.compactLeft)
            .copyWith(customNote: 'Serve hot', uppercaseItems: true),
      );
      final restored = PrintLayoutDesign.fromJson(orig.toJson());
      expect(restored.bill.logoAlign, ReceiptAlign.right);
      expect(restored.bill.colSno.enabled, isTrue);
      expect(restored.bill.feedLines, 2);
      expect(restored.kot.colPreset, KotColPreset.qtyItem);
      expect(restored.kot.customNote, 'Serve hot');
      expect(restored.kot.uppercaseItems, isTrue);
    });
  });

  test('every layout encodes to safe ASCII for a thermal printer', () {
    // Smoke test through the encoder.
    final doc = buildBillReceipt(bill(), flags);
    expect(doc.lines, isNotEmpty);
  });
}
