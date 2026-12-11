/// Builds the bill, KOT and CANCEL slips as [ReceiptDoc]s, following the
/// approved Settings preview (docs/web-view/settings_config_preview.html).
library;

import 'package:intl/intl.dart';

import '../../models/company_settings.dart';
import 'print_models.dart';
import 'receipt_doc.dart';

// ─── Bill ────────────────────────────────────────────────────────────────────

class BillPrintLine {
  const BillPrintLine({
    required this.name,
    required this.qty,
    required this.rate,
    this.hsn,
  });

  final String name;
  final num qty;
  final double rate;
  final String? hsn;

  double get amount => qty * rate;
}

class BillPrintData {
  const BillPrintData({
    required this.companyName,
    required this.gstType,
    required this.billNo,
    required this.dateTime,
    required this.lines,
    required this.subtotal,
    required this.total,
    this.address,
    this.phone,
    this.gstin,
    this.fssai,
    this.tableLabel,
    this.coverLabel,
    this.waiterName,
    this.pax,
    this.discountLabel,
    this.discountAmount = 0,
    this.gstRate,
    this.cgst = 0,
    this.sgst = 0,
    this.taxIncluded = false,
    this.serviceCharge = 0,
    this.roundOff = 0,
    this.paymentMode,
    this.received,
    this.change,
    this.upiId,
    this.logoUrl,
    this.isPaid = true,
    this.isDuplicate = false,
  });

  final String companyName;
  final String? address;
  final String? phone;
  final String? gstin;
  final String? fssai;
  final GstType gstType;
  final String billNo;
  final DateTime dateTime;
  final String? tableLabel;
  final String? coverLabel;
  final String? waiterName;
  final int? pax;
  final List<BillPrintLine> lines;
  final double subtotal;
  final String? discountLabel;
  final double discountAmount;

  /// Total GST percentage (e.g. 5), used for "CGST 2.5%".
  final double? gstRate;
  final double cgst;
  final double sgst;

  /// The tax is already inside [subtotal].
  final bool taxIncluded;
  final double serviceCharge;
  final double roundOff;
  final double total;
  final String? paymentMode;
  final double? received;
  final double? change;
  final String? upiId;
  final String? logoUrl;

  /// False for "Print bill only" (printed before payment).
  final bool isPaid;
  final bool isDuplicate;
}

String _money(num v) => v.toStringAsFixed(2);

String _qty(num q) => q == q.roundToDouble()
    ? q.toInt().toString()
    : q.toStringAsFixed(3).replaceFirst(RegExp(r'0+$'), '');

String _pct(double v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toString();

bool _has(String? s) => s != null && s.trim().isNotEmpty;

ReceiptDoc buildBillReceipt(BillPrintData d, PrintFlags f) {
  final out = <ReceiptLine>[];

  if (d.isDuplicate && f.markDuplicate) {
    out.add(
      const TextLine(
        '*** DUPLICATE ***',
        align: ReceiptAlign.center,
        bold: true,
        invert: true,
      ),
    );
  }
  if (!d.isPaid) {
    out.add(
      const TextLine(
        'NOT PAID · CHECK BILL',
        align: ReceiptAlign.center,
        bold: true,
        invert: true,
      ),
    );
  }

  if (f.showLogo) {
    out.add(LogoLine(logoUrl: d.logoUrl));
  }

  out.add(
    TextLine(
      d.companyName.toUpperCase(),
      align: ReceiptAlign.center,
      bold: true,
      size: 2,
    ),
  );
  if (_has(d.address)) {
    out.add(TextLine(d.address!.trim(), align: ReceiptAlign.center));
  }
  if (_has(d.phone)) {
    out.add(TextLine('Ph: ${d.phone!.trim()}', align: ReceiptAlign.center));
  }
  if (f.showGstin && d.gstType != GstType.none && _has(d.gstin)) {
    out.add(TextLine('GSTIN: ${d.gstin!.trim()}', align: ReceiptAlign.center));
  }
  if (f.showFssai && _has(d.fssai)) {
    out.add(TextLine('FSSAI: ${d.fssai!.trim()}', align: ReceiptAlign.center));
  }

  out.add(const RuleLine());
  out.add(
    TextLine(
      switch (d.gstType) {
        GstType.regular => 'TAX INVOICE',
        GstType.composition => 'BILL OF SUPPLY',
        GstType.none => 'BILL',
      },
      align: ReceiptAlign.center,
      bold: true,
    ),
  );
  out.add(const RuleLine());

  out.add(TextLine('Bill: ${d.billNo}'));
  out.add(TextLine(DateFormat('dd-MM-yyyy  hh:mm a').format(d.dateTime)));
  if (f.showTable && _has(d.tableLabel)) {
    out.add(PairLine('Table: ${d.tableLabel}', d.coverLabel ?? ''));
  }
  final waiter = f.showWaiter && _has(d.waiterName)
      ? 'Waiter: ${d.waiterName}'
      : '';
  final guests = f.showPax && d.pax != null ? 'Guests: ${d.pax}' : '';
  if (waiter.isNotEmpty || guests.isNotEmpty) {
    out.add(PairLine(waiter, guests));
  }

  out
    ..add(const RuleLine())
    ..add(const PairLine('Item', 'Amount', bold: true))
    ..add(const RuleLine());
  for (final l in d.lines) {
    out.add(PairLine(l.name, _money(l.amount)));
    out.add(
      TextLine(
        '  ${_qty(l.qty)} x ${_money(l.rate)}'
        '${f.showHsn && _has(l.hsn) ? '  HSN ${l.hsn}' : ''}',
      ),
    );
  }

  out
    ..add(const RuleLine())
    ..add(PairLine('Subtotal', _money(d.subtotal)));
  if (d.discountAmount > 0) {
    out.add(
      PairLine(d.discountLabel ?? 'Discount', '-${_money(d.discountAmount)}'),
    );
  }
  if (d.gstType == GstType.regular && (d.cgst + d.sgst) > 0) {
    final note = d.taxIncluded ? ' (incl.)' : '';
    if (f.showTaxBreakup) {
      final half = d.gstRate == null ? '' : ' ${_pct(d.gstRate! / 2)}%';
      out
        ..add(PairLine('CGST$half$note', _money(d.cgst)))
        ..add(PairLine('SGST$half$note', _money(d.sgst)));
    } else {
      final rate = d.gstRate == null ? '' : ' ${_pct(d.gstRate!)}%';
      out.add(PairLine('GST$rate$note', _money(d.cgst + d.sgst)));
    }
  }
  if (d.serviceCharge > 0) {
    out.add(PairLine('Service charge', _money(d.serviceCharge)));
  }
  if (d.roundOff != 0) {
    out.add(
      PairLine(
        'Round off',
        '${d.roundOff > 0 ? '+' : '-'}${_money(d.roundOff.abs())}',
      ),
    );
  }
  out
    ..add(const RuleLine())
    ..add(PairLine('TOTAL', '₹${_money(d.total)}', bold: true, size: 2))
    ..add(const RuleLine());

  if (d.gstType == GstType.composition) {
    out
      ..add(
        const TextLine(
          'Composition taxable person, not eligible to collect tax on supplies',
          align: ReceiptAlign.center,
          bold: true,
        ),
      )
      ..add(const RuleLine());
  }

  if (d.isPaid && _has(d.paymentMode)) {
    out.add(
      PairLine('Paid: ${d.paymentMode}', '₹${_money(d.received ?? d.total)}'),
    );
    if ((d.change ?? 0) > 0) {
      out.add(PairLine('Change', '₹${_money(d.change!)}'));
    }
  }

  if (f.showUpiQr && _has(d.upiId) && !d.isDuplicate) {
    out
      ..add(const BlankLine())
      ..add(QrLine(upiPayUrl(d.upiId!.trim(), d.companyName, d.total)))
      ..add(
        TextLine(
          'Scan to pay ₹${_money(d.total)} · ${d.upiId!.trim()}',
          align: ReceiptAlign.center,
        ),
      );
  }

  if (_has(f.footerText)) {
    out
      ..add(const RuleLine())
      ..add(TextLine(f.footerText.trim(), align: ReceiptAlign.center));
  }
  return ReceiptDoc(out);
}

/// `upi://pay?...` link with the bill amount, for the QR on the bill.
String upiPayUrl(String upiId, String payeeName, double amount) =>
    'upi://pay?pa=${Uri.encodeComponent(upiId)}'
    '&pn=${Uri.encodeComponent(payeeName)}'
    '&am=${amount.toStringAsFixed(2)}&cu=INR';

// ─── KOT ─────────────────────────────────────────────────────────────────────

class KotPrintItem {
  const KotPrintItem({
    required this.name,
    required this.qty,
    this.kitchenName,
    this.notes,
    this.categoryKey,
  });

  final String name;
  final num qty;

  /// Short name for the kitchen ("M DOSA").
  final String? kitchenName;
  final String? notes;

  /// Normalised category name used to pick the printer (see `categoryRouteKey`).
  final String? categoryKey;
}

class KotPrintData {
  const KotPrintData({
    required this.kotNumber,
    required this.time,
    required this.items,
    this.tableLabel,
    this.coverLabel,
    this.waiterName,
    this.printerName,
    this.partIndex = 1,
    this.partTotal = 1,
    this.isCancel = false,
    this.cancelReason,
    this.editedBy,
    this.refKot,
  });

  final String kotNumber;
  final DateTime time;
  final List<KotPrintItem> items;
  final String? tableLabel;
  final String? coverLabel;
  final String? waiterName;

  /// Which kitchen this slip is for ("Kitchen", "Juice counter").
  final String? printerName;
  final int partIndex;
  final int partTotal;
  final bool isCancel;
  final String? cancelReason;
  final String? editedBy;

  /// The original KOT a CANCEL slip refers to.
  final String? refKot;
}

ReceiptDoc buildKotSlip(KotPrintData d, PrintFlags f) {
  final out = <ReceiptLine>[];

  if (d.isCancel) {
    out.add(
      const TextLine(
        '*** CANCEL ***',
        align: ReceiptAlign.center,
        bold: true,
        size: 2,
        invert: true,
      ),
    );
  }
  out.add(
    TextLine(
      'KOT ${d.kotNumber}',
      align: ReceiptAlign.center,
      bold: !d.isCancel,
    ),
  );

  final table = _has(d.tableLabel)
      ? (_has(d.coverLabel) ? '${d.tableLabel} · ${d.coverLabel}' : d.tableLabel!)
      : 'TAKEAWAY';
  out.add(
    TextLine(
      table,
      align: ReceiptAlign.center,
      bold: true,
      size: f.kotBigTable ? 2 : 1,
    ),
  );

  if (f.kotShowWaiter) {
    out.add(
      PairLine(
        _has(d.waiterName) ? 'Waiter: ${d.waiterName}' : '',
        DateFormat('hh:mm a').format(d.time),
      ),
    );
  }
  if (d.isCancel && _has(d.refKot)) {
    out.add(TextLine('Ref KOT: ${d.refKot}'));
  }
  out.add(const RuleLine());

  for (final item in d.items) {
    final name = f.kotUseKitchenName && _has(item.kitchenName)
        ? item.kitchenName!.trim()
        : item.name;
    out.add(
      TextLine(
        '${d.isCancel ? '- ' : ''}${_qty(item.qty)} x $name',
        bold: true,
        size: 2,
      ),
    );
    if (_has(item.notes)) {
      out.add(TextLine('   >> ${item.notes!.trim()}', bold: f.kotNotesBold));
    }
  }

  if (d.isCancel) {
    out
      ..add(const RuleLine())
      ..add(TextLine('Reason: ${d.cancelReason ?? 'Cancelled'}', bold: true));
    if (_has(d.editedBy)) out.add(TextLine('By: ${d.editedBy}'));
  }

  out.add(const RuleLine());
  final kitchen = _has(d.printerName) ? d.printerName!.trim() : null;
  final part = d.partTotal > 1 ? '${d.partIndex} of ${d.partTotal}' : null;
  final footer = [kitchen, part].whereType<String>().join(' · ');
  if (footer.isNotEmpty) {
    out.add(TextLine(footer, align: ReceiptAlign.center));
  }
  return ReceiptDoc(out);
}
