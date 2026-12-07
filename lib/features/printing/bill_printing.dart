/// Prints counter bills on a thermal / installed printer, falling back to the
/// existing PDF print when this device has no bill printer.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/services/device_settings_service.dart';
import '../../models/company_settings.dart';
import '../../models/counter_billing.dart';
import 'print_coordinator.dart';
import 'printing_providers.dart';
import 'receipt_layouts.dart';
import 'sample_receipts.dart';

String _payLabel(String mode) => switch (mode.toLowerCase()) {
  'upi' => 'UPI',
  'card' => 'Card',
  'cash' => 'Cash',
  final other => other.isEmpty
      ? other
      : other[0].toUpperCase() + other.substring(1),
};

/// One [BillPrintData] per bill in [groups] (one combined bill, or one per
/// cover when billed separately).
List<BillPrintData> billDataFromGroups({
  required PrintCompany company,
  required List<ComputedBillGroup> groups,
  required String billNumber,
  required GstType gstType,
  required bool printOnly,
  required String paymentMode,
  required String tableName,
  required DiscountKind discountKind,
  required double discountValue,
  String? waiterName,
  double? cashReceived,
  bool isDuplicate = false,
  DateTime? now,
}) {
  final when = now ?? DateTime.now();
  final single = groups.length == 1;
  return [
    for (var i = 0; i < groups.length; i++)
      () {
        final g = groups[i];
        final rates = {
          for (final l in g.lines)
            if (l.isTaxable && l.gstRate > 0) l.gstRate,
        };
        final covers = g.covers.map((c) => c.cover.coverNumber).toList();
        final shown = cashReceived != null && single && !printOnly;
        return BillPrintData(
          companyName: company.name,
          address: company.address,
          phone: company.phone,
          gstin: company.gstin,
          fssai: company.fssai,
          gstType: gstType,
          billNo: single
              ? (billNumber.isNotEmpty ? billNumber : 'BILL')
              : (g.covers.first.billNumber ?? '$billNumber-${i + 1}'),
          dateTime: when,
          tableLabel: tableName,
          coverLabel: covers.length == 1
              ? 'Cover ${covers.first}'
              : 'Covers: ${covers.join(', ')}',
          waiterName: waiterName,
          pax: g.pax,
          lines: [
            for (final l in g.lines)
              BillPrintLine(
                name: l.name,
                qty: l.qty,
                rate: l.rate,
                hsn: l.hsnCode,
              ),
          ],
          subtotal: g.subtotal,
          discountLabel: g.discountAmount <= 0
              ? null
              : discountKind == DiscountKind.percent
              ? 'Discount (${discountValue == discountValue.roundToDouble() ? discountValue.toInt() : discountValue}%)'
              : 'Discount',
          discountAmount: g.discountAmount,
          gstRate: rates.length == 1 ? rates.first : null,
          cgst: g.cgst,
          sgst: g.sgst,
          serviceCharge: g.serviceCharge,
          roundOff: g.roundOff,
          total: g.total,
          paymentMode: _payLabel(paymentMode),
          received: shown ? cashReceived : null,
          change: shown ? (cashReceived - g.total).clamp(0, double.infinity) : null,
          upiId: company.upiId,
          isPaid: !printOnly,
          isDuplicate: isDuplicate,
        );
      }(),
  ];
}

/// Prints [groups] on this device's bill printer. A result with
/// [PrintSummary.skipped] means nothing was printed (no printer for this
/// device, or settings unavailable) and the caller should use the PDF.
Future<PrintSummary> printCounterBillsThermal(
  BuildContext context, {
  required String companyId,
  required List<ComputedBillGroup> groups,
  required String billNumber,
  required CompanySettings settings,
  required bool printOnly,
  required String paymentMode,
  required String tableName,
  required DiscountKind discountKind,
  required double discountValue,
  String? waiterName,
  double? cashReceived,
  bool isDuplicate = false,
}) async {
  try {
    final device = await DeviceSettingsService.load();
    if (device.billPrinterId == null || groups.isEmpty) {
      return const PrintSummary(skipped: true);
    }
    if (!context.mounted) return const PrintSummary(skipped: true);
    final container = ProviderScope.containerOf(context, listen: false);
    final identity = await container.read(
      printIdentityProvider(companyId).future,
    );
    final coordinator = container.read(printCoordinatorProvider(companyId));

    final bills = billDataFromGroups(
      company: identity.company,
      groups: groups,
      billNumber: billNumber,
      gstType: settings.gstType,
      printOnly: printOnly,
      paymentMode: paymentMode,
      tableName: tableName,
      discountKind: discountKind,
      discountValue: discountValue,
      waiterName: waiterName,
      cashReceived: cashReceived,
      isDuplicate: isDuplicate,
    );

    final sent = <String>[];
    final queued = <String>[];
    final failed = <String>[];
    String? problem;
    for (final bill in bills) {
      final s = await coordinator.printBill(
        bill,
        billPrinterId: device.billPrinterId,
        isCashBill: !printOnly && paymentMode.toLowerCase() == 'cash',
      );
      if (s.skipped) return const PrintSummary(skipped: true);
      sent.addAll(s.sentTo);
      queued.addAll(s.queuedFor);
      failed.addAll(s.failed);
      problem ??= s.problem;
    }
    return PrintSummary(
      sentTo: sent.toSet().toList(),
      queuedFor: queued.toSet().toList(),
      failed: failed.toSet().toList(),
      problem: problem,
    );
  } on Object {
    // Never stop a sale because of printing: use the PDF instead.
    return const PrintSummary(skipped: true);
  }
}
