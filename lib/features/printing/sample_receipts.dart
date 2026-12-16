/// Sample bill / KOT used by the layout preview and the test print.
library;

import '../../models/company_settings.dart';
import 'receipt_doc.dart';
import 'receipt_layouts.dart';

/// Company details printed at the top of a bill.
class PrintCompany {
  const PrintCompany({
    this.name = 'Rasabhojan Cafe',
    this.address = '12, Gandhi Road, Coimbatore',
    this.phone = '98430 12345',
    this.gstin = '33ABCDE1234F1Z5',
    this.fssai = '12422999000123',
    this.upiId,
    this.logoUrl,
  });

  final String name;
  final String? address;
  final String? phone;
  final String? gstin;
  final String? fssai;
  final String? upiId;
  final String? logoUrl;
}

BillPrintData sampleBill({
  PrintCompany company = const PrintCompany(),
  GstType gstType = GstType.regular,
  bool isPaid = true,
  bool isDuplicate = false,
  String billNo = 'CAFE/2026-27/000124',
}) {
  const lines = [
    BillPrintLine(name: 'Masala Dosa', qty: 2, rate: 90, hsn: '996331'),
    BillPrintLine(name: 'Filter Coffee', qty: 2, rate: 30, hsn: '996331'),
    BillPrintLine(name: 'Veg Biryani', qty: 1, rate: 150, hsn: '996331'),
  ];
  const subtotal = 390.0;
  final regular = gstType == GstType.regular;
  const tax = 9.75;
  final raw = subtotal + (regular ? tax * 2 : 0);
  final total = raw.roundToDouble();
  return BillPrintData(
    companyName: company.name,
    address: company.address,
    phone: company.phone,
    gstin: company.gstin,
    fssai: company.fssai,
    gstType: gstType,
    billNo: billNo,
    dateTime: DateTime(2026, 12, 5, 20, 42),
    tableLabel: 'T5',
    coverLabel: 'Covers: 1, 2',
    waiterName: 'Priya',
    pax: 4,
    lines: lines,
    subtotal: subtotal,
    gstRate: 5,
    cgst: regular ? tax : 0,
    sgst: regular ? tax : 0,
    roundOff: total - raw,
    total: total,
    paymentMode: 'Cash',
    received: 500,
    change: 500 - total,
    upiId: company.upiId,
    logoUrl: company.logoUrl,
    isPaid: isPaid,
    isDuplicate: isDuplicate,
  );
}

KotPrintData sampleKot({bool cancel = false}) => KotPrintData(
  kotNumber: 'K0042',
  tableLabel: 'T5',
  coverLabel: 'Cover 1',
  waiterName: 'Priya',
  pax: 4,
  time: DateTime(2026, 12, 5, 20, 42),
  printerName: 'Kitchen',
  partIndex: 1,
  partTotal: 2,
  isCancel: cancel,
  cancelReason: cancel ? 'Customer cancelled' : null,
  editedBy: cancel ? 'Counter 1' : null,
  refKot: cancel ? 'K0042' : null,
  items: cancel
      ? const [
          KotPrintItem(
            name: 'Masala Dosa',
            kitchenName: 'M DOSA',
            qty: 1,
            categoryKey: 'tiffin',
          ),
        ]
      : const [
          KotPrintItem(
            name: 'Masala Dosa',
            kitchenName: 'M DOSA',
            qty: 2,
            notes: 'less spicy, crisp',
            categoryKey: 'tiffin',
          ),
          KotPrintItem(
            name: 'Idli (2 pcs)',
            kitchenName: 'IDLI 2PC',
            qty: 1,
            categoryKey: 'tiffin',
          ),
          KotPrintItem(
            name: 'Veg Biryani',
            kitchenName: 'VEG BIRY',
            qty: 1,
            notes: 'no onion raita',
            categoryKey: 'meals',
          ),
        ],
);

/// A short slip that proves a printer works.
ReceiptDoc buildTestPrint({
  required String companyName,
  required String printerName,
  required String connection,
  DateTime? now,
}) => ReceiptDoc([
  TextLine(
    companyName.toUpperCase(),
    align: ReceiptAlign.center,
    bold: true,
    size: 2,
  ),
  const TextLine('TEST PRINT', align: ReceiptAlign.center, bold: true),
  const RuleLine(),
  TextLine('Printer: $printerName'),
  TextLine('Connection: $connection'),
  TextLine('Time: ${(now ?? DateTime.now()).toString().substring(0, 16)}'),
  const RuleLine(),
  const TextLine(
    'If you can read this, the printer works.',
    align: ReceiptAlign.center,
  ),
  const BlankLine(),
]);
