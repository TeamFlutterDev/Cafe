/// Builds the bill, KOT and CANCEL slips as [ReceiptDoc]s, using the
/// restaurant's [PrintFlags] and self-aligned [PrintLayoutDesign].
library;

import 'package:intl/intl.dart';

import '../../models/company_settings.dart';
import 'print_layout_design.dart';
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

String? _ruleChar(LayoutRuleStyle style) => switch (style) {
  LayoutRuleStyle.dash => '-',
  LayoutRuleStyle.doubleRule => '=',
  LayoutRuleStyle.invert || LayoutRuleStyle.none => null,
};

String? _dividerChar(LayoutDividerStyle style) => switch (style) {
  LayoutDividerStyle.dot => '.',
  LayoutDividerStyle.dash => '-',
  LayoutDividerStyle.none => null,
};

ReceiptDoc buildBillReceipt(BillPrintData d, PrintFlags f) {
  final out = <ReceiptLine>[];
  final b = f.design.bill;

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

  for (final section in b.sectionOrder) {
    if (!b.isVisible(section)) continue;
    switch (section) {
      case BillSectionId.brand:
        _appendBillBrand(out, d, f, b);
      case BillSectionId.compliance:
        _appendBillCompliance(out, d, f, b);
      case BillSectionId.title:
        _appendBillTitle(out, d, b);
      case BillSectionId.meta:
        _appendBillMeta(out, d, f, b);
      case BillSectionId.items:
        _appendBillItems(out, d, f, b);
      case BillSectionId.totals:
        _appendBillTotals(out, d, f, b);
      case BillSectionId.footer:
        _appendBillFooter(out, d, f, b);
    }
  }
  return ReceiptDoc(out);
}

void _appendBillBrand(
  List<ReceiptLine> out,
  BillPrintData d,
  PrintFlags f,
  BillLayoutDesign b,
) {
  if (f.showLogo) {
    out.add(LogoLine(logoUrl: d.logoUrl, align: b.logoAlign));
  }
  out.add(
    TextLine(
      d.companyName.toUpperCase(),
      align: b.nameAlign,
      bold: true,
      size: b.nameSize,
    ),
  );
  if (_has(d.address)) {
    out.add(TextLine(d.address!.trim(), align: b.addressAlign));
  }
  if (b.showPhone && _has(d.phone)) {
    out.add(TextLine('Ph: ${d.phone!.trim()}', align: b.addressAlign));
  }
}

void _appendBillCompliance(
  List<ReceiptLine> out,
  BillPrintData d,
  PrintFlags f,
  BillLayoutDesign b,
) {
  if (f.showGstin && d.gstType != GstType.none && _has(d.gstin)) {
    out.add(TextLine('GSTIN: ${d.gstin!.trim()}', align: b.complianceAlign));
  }
  if (f.showFssai && _has(d.fssai)) {
    out.add(TextLine('FSSAI: ${d.fssai!.trim()}', align: b.complianceAlign));
  }
}

void _appendBillTitle(
  List<ReceiptLine> out,
  BillPrintData d,
  BillLayoutDesign b,
) {
  final heading = switch (d.gstType) {
    GstType.regular => 'TAX INVOICE',
    GstType.composition => 'BILL OF SUPPLY',
    GstType.none => 'BILL',
  };
  if (b.titleStyle == LayoutBannerStyle.ruled) {
    out.add(const RuleLine());
  }
  out.add(
    TextLine(
      heading,
      align: b.titleAlign,
      bold: true,
      invert: b.titleStyle == LayoutBannerStyle.invert,
    ),
  );
  if (b.titleStyle == LayoutBannerStyle.ruled) {
    out.add(const RuleLine());
  }
}

void _appendBillMeta(
  List<ReceiptLine> out,
  BillPrintData d,
  PrintFlags f,
  BillLayoutDesign b,
) {
  final dateStr = DateFormat('dd-MM-yyyy  hh:mm a').format(d.dateTime);
  final waiter = f.showWaiter && _has(d.waiterName)
      ? 'Waiter: ${d.waiterName}'
      : '';
  final guests = f.showPax && d.pax != null ? 'Guests: ${d.pax}' : '';
  final hasTable = f.showTable && _has(d.tableLabel);

  if (b.metaLayout == MetaRowLayout.split) {
    out.add(TextLine('Bill: ${d.billNo}'));
    out.add(TextLine(dateStr));
    if (hasTable) {
      out.add(PairLine('Table: ${d.tableLabel}', d.coverLabel ?? ''));
    }
    if (waiter.isNotEmpty || guests.isNotEmpty) {
      out.add(PairLine(waiter, guests));
    }
    return;
  }

  final align = b.metaLayout == MetaRowLayout.center
      ? ReceiptAlign.center
      : ReceiptAlign.left;
  out.add(TextLine('Bill: ${d.billNo}', align: align));
  out.add(TextLine(dateStr, align: align));
  if (hasTable) {
    final tbl = _has(d.coverLabel)
        ? 'Table: ${d.tableLabel} · ${d.coverLabel}'
        : 'Table: ${d.tableLabel}';
    out.add(TextLine(tbl, align: align));
  }
  if (waiter.isNotEmpty || guests.isNotEmpty) {
    final joined = [waiter, guests].where((s) => s.isNotEmpty).join(' · ');
    out.add(TextLine(joined, align: align));
  }
}

void _appendBillItems(
  List<ReceiptLine> out,
  BillPrintData d,
  PrintFlags f,
  BillLayoutDesign b,
) {
  final rule = _ruleChar(b.itemHeaderRule);
  final invertHeader = b.itemHeaderRule == LayoutRuleStyle.invert;
  final divChar = _dividerChar(b.itemDivider);

  if (b.itemRowMode == BillItemRowMode.tabular) {
    List<ReceiptCol> colsFor(String sno, String name, String qty, String rate, String amt) {
      final list = <ReceiptCol>[];
      if (b.colSno.enabled) {
        list.add(ReceiptCol(sno, align: b.colSno.align, width80: 3, width58: 2));
      }
      list.add(ReceiptCol(name, align: b.colName.align, flex: true));
      if (b.colQty.enabled) {
        list.add(ReceiptCol(qty, align: b.colQty.align, width80: 4, width58: 3));
      }
      if (b.colRate.enabled) {
        list.add(ReceiptCol(rate, align: b.colRate.align, width80: 7, width58: 6));
      }
      if (b.colAmt.enabled) {
        list.add(ReceiptCol(amt, align: b.colAmt.align, width80: 8, width58: 7));
      }
      return list;
    }

    if (b.showItemHeader) {
      if (rule != null) out.add(RuleLine(rule));
      out.add(
        ColumnsLine(
          colsFor(
            b.colSno.label,
            b.colName.label,
            b.colQty.label,
            b.colRate.label,
            b.colAmt.label,
          ),
          bold: true,
          invert: invertHeader,
        ),
      );
      if (rule != null) out.add(RuleLine(rule));
    } else {
      out.add(const RuleLine());
    }

    for (var i = 0; i < d.lines.length; i++) {
      final l = d.lines[i];
      out.add(
        ColumnsLine(
          colsFor(
            '${i + 1}',
            l.name,
            _qty(l.qty),
            _money(l.rate),
            _money(l.amount),
          ),
        ),
      );
      if (f.showHsn && _has(l.hsn)) {
        out.add(TextLine('  HSN ${l.hsn}'));
      }
      if (divChar != null && i < d.lines.length - 1) {
        out.add(RuleLine(divChar));
      }
    }
    return;
  }

  // Two-line detailed mode.
  if (b.showItemHeader) {
    if (rule != null) out.add(RuleLine(rule));
    out.add(
      PairLine(
        b.colName.label,
        b.colAmt.label,
        bold: true,
        invert: invertHeader,
      ),
    );
    if (rule != null) out.add(RuleLine(rule));
  } else {
    out.add(const RuleLine());
  }
  for (var i = 0; i < d.lines.length; i++) {
    final l = d.lines[i];
    final prefix = b.colSno.enabled ? '${i + 1}. ' : '';
    out.add(PairLine('$prefix${l.name}', _money(l.amount)));
    out.add(
      TextLine(
        '  ${_qty(l.qty)} x ${_money(l.rate)}'
        '${f.showHsn && _has(l.hsn) ? '  HSN ${l.hsn}' : ''}',
      ),
    );
    if (divChar != null && i < d.lines.length - 1) {
      out.add(RuleLine(divChar));
    }
  }
}

void _appendBillTotals(
  List<ReceiptLine> out,
  BillPrintData d,
  PrintFlags f,
  BillLayoutDesign b,
) {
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
    ..add(
      PairLine(
        'TOTAL',
        '₹${_money(d.total)}',
        bold: true,
        size: b.totalSize,
        invert: b.totalInvert,
      ),
    )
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

  if (b.showPayment && d.isPaid && _has(d.paymentMode)) {
    out.add(
      PairLine('Paid: ${d.paymentMode}', '₹${_money(d.received ?? d.total)}'),
    );
    if ((d.change ?? 0) > 0) {
      out.add(PairLine('Change', '₹${_money(d.change!)}'));
    }
  }
}

void _appendBillFooter(
  List<ReceiptLine> out,
  BillPrintData d,
  PrintFlags f,
  BillLayoutDesign b,
) {
  if (f.showUpiQr && _has(d.upiId) && !d.isDuplicate) {
    out
      ..add(const BlankLine())
      ..add(
        QrLine(
          upiPayUrl(d.upiId!.trim(), d.companyName, d.total),
          align: b.qrAlign,
        ),
      )
      ..add(
        TextLine(
          'Scan to pay ₹${_money(d.total)} · ${d.upiId!.trim()}',
          align: b.qrAlign,
        ),
      );
  }

  if (_has(f.footerText)) {
    out
      ..add(const RuleLine())
      ..add(TextLine(f.footerText.trim(), align: b.footerAlign));
  }
  if (b.feedLines > 0) {
    out.add(BlankLine(b.feedLines));
  }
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
    this.pax,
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
  final int? pax;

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
  final k = f.design.kot;

  for (final section in k.sectionOrder) {
    if (!k.isVisible(section)) continue;
    switch (section) {
      case KotSectionId.banner:
        _appendKotBanner(out, d, k);
      case KotSectionId.table:
        _appendKotTable(out, d, f, k);
      case KotSectionId.meta:
        _appendKotMeta(out, d, f, k);
      case KotSectionId.items:
        _appendKotItems(out, d, f, k);
      case KotSectionId.footer:
        _appendKotFooter(out, d, k);
    }
  }
  return ReceiptDoc(out);
}

void _appendKotBanner(List<ReceiptLine> out, KotPrintData d, KotLayoutDesign k) {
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
  } else {
    final title = _has(k.titleText) ? k.titleText.trim() : 'KOT';
    if (k.titleStyle == LayoutBannerStyle.ruled) {
      out.add(const RuleLine('='));
    }
    out.add(
      TextLine(
        title,
        align: k.titleAlign,
        bold: true,
        size: k.titleSize,
        invert: k.titleStyle == LayoutBannerStyle.invert,
      ),
    );
    if (k.titleStyle == LayoutBannerStyle.ruled) {
      out.add(const RuleLine('='));
    }
  }

  final kotLabel = 'KOT ${d.kotNumber}';
  final orderType = k.showOrderType
      ? (_has(d.tableLabel) ? '[DINE-IN]' : '[TAKEAWAY]')
      : '';
  if (k.kotNoAlign == LinePlacement.split && orderType.isNotEmpty) {
    out.add(PairLine(kotLabel, orderType, bold: !d.isCancel, size: k.kotNoSize));
  } else {
    final joined = [kotLabel, orderType].where((s) => s.isNotEmpty).join('  ');
    out.add(
      TextLine(
        joined,
        align: switch (k.kotNoAlign) {
          LinePlacement.left || LinePlacement.split => ReceiptAlign.left,
          LinePlacement.center => ReceiptAlign.center,
          LinePlacement.right => ReceiptAlign.right,
        },
        bold: !d.isCancel,
        size: k.kotNoSize,
      ),
    );
  }
}

void _appendKotTable(
  List<ReceiptLine> out,
  KotPrintData d,
  PrintFlags f,
  KotLayoutDesign k,
) {
  final table = _has(d.tableLabel)
      ? (k.showCover && _has(d.coverLabel)
            ? '${d.tableLabel} · ${d.coverLabel}'
            : d.tableLabel!)
      : 'TAKEAWAY';
  final size = f.kotBigTable ? 2 : 1;
  if (k.tableStyle == KotTableBoxStyle.box) {
    out.add(const RuleLine('='));
  }
  out.add(
    TextLine(
      table,
      align: k.tableAlign,
      bold: true,
      size: size,
      invert: k.tableStyle == KotTableBoxStyle.invert,
    ),
  );
  if (k.tableStyle == KotTableBoxStyle.box) {
    out.add(const RuleLine('='));
  }
}

void _appendKotMeta(
  List<ReceiptLine> out,
  KotPrintData d,
  PrintFlags f,
  KotLayoutDesign k,
) {
  final waiter = f.kotShowWaiter && _has(d.waiterName)
      ? 'Waiter: ${d.waiterName}'
      : '';
  final timeStr = k.showTime ? DateFormat('hh:mm a').format(d.time) : '';
  final paxStr = k.showPax && d.pax != null ? 'Pax: ${d.pax}' : '';
  final refStr = d.isCancel && _has(d.refKot) ? 'Ref KOT: ${d.refKot}' : '';

  if (k.metaLayout == MetaRowLayout.split) {
    if (waiter.isNotEmpty || timeStr.isNotEmpty) {
      out.add(PairLine(waiter, timeStr));
    }
    if (paxStr.isNotEmpty || refStr.isNotEmpty) {
      out.add(PairLine(paxStr, refStr));
    }
    return;
  }

  final align = k.metaLayout == MetaRowLayout.center
      ? ReceiptAlign.center
      : ReceiptAlign.left;
  if (align == ReceiptAlign.center) {
    final parts = [waiter, timeStr, paxStr].where((s) => s.isNotEmpty).join(' · ');
    if (parts.isNotEmpty) out.add(TextLine(parts, align: align));
    if (refStr.isNotEmpty) out.add(TextLine(refStr, align: align));
  } else {
    for (final line in [waiter, timeStr, paxStr, refStr]) {
      if (line.isNotEmpty) out.add(TextLine(line, align: align));
    }
  }
}

void _appendKotItems(
  List<ReceiptLine> out,
  KotPrintData d,
  PrintFlags f,
  KotLayoutDesign k,
) {
  final rule = _ruleChar(k.itemHeaderRule);
  final invertHeader = k.itemHeaderRule == LayoutRuleStyle.invert;
  final divChar = _dividerChar(k.itemDivider);

  List<ReceiptCol> colsFor(String sno, String name, String qty) =>
      switch (k.colPreset) {
        KotColPreset.qtyItem => [
          ReceiptCol(qty, align: k.colQty.align, width80: 6, width58: 6),
          ReceiptCol(name, align: k.colName.align, flex: true),
        ],
        KotColPreset.itemQty => [
          ReceiptCol(name, align: k.colName.align, flex: true),
          ReceiptCol(qty, align: k.colQty.align, width80: 6, width58: 6),
        ],
        KotColPreset.snoItemQty => [
          ReceiptCol(sno, align: k.colSno.align, width80: 4, width58: 4),
          ReceiptCol(name, align: k.colName.align, flex: true),
          ReceiptCol(qty, align: k.colQty.align, width80: 6, width58: 6),
        ],
      };

  if (k.showItemHeader) {
    if (rule != null) out.add(RuleLine(rule));
    out.add(
      ColumnsLine(
        colsFor(k.colSno.label, k.colName.label, k.colQty.label),
        bold: true,
        invert: invertHeader,
        matchDoubleWidth: k.itemSize >= 2,
      ),
    );
    if (rule != null) out.add(RuleLine(rule));
  } else {
    out.add(const RuleLine());
  }

  String fmtQty(num q) {
    final base = '${d.isCancel ? '-' : ''}${_qty(q)}';
    return switch (k.qtyFormat) {
      KotQtyFormat.num => base,
      KotQtyFormat.xRight => '${base}x',
      KotQtyFormat.xLeft => 'x$base',
    };
  }

  String? lastCat;
  for (var i = 0; i < d.items.length; i++) {
    final item = d.items[i];
    if (k.groupByCategory && _has(item.categoryKey)) {
      final cat = item.categoryKey!.trim().toUpperCase();
      if (cat != lastCat) {
        lastCat = cat;
        out.add(TextLine('[ $cat ]', bold: true));
      }
    }
    var name = f.kotUseKitchenName && _has(item.kitchenName)
        ? item.kitchenName!.trim()
        : item.name;
    if (k.uppercaseItems) name = name.toUpperCase();
    out.add(
      ColumnsLine(
        colsFor('${i + 1}', name, fmtQty(item.qty)),
        bold: k.itemBold,
        size: k.itemSize,
      ),
    );
    if (_has(item.notes)) {
      final prefix = _has(k.notePrefix) ? k.notePrefix.trim() : '>>';
      out.add(
        TextLine(
          '   $prefix ${item.notes!.trim()}',
          bold: f.kotNotesBold,
          invert: k.notesInvert,
        ),
      );
    }
    if (divChar != null && i < d.items.length - 1) {
      out.add(RuleLine(divChar));
    }
  }

  if (d.isCancel) {
    out
      ..add(const RuleLine())
      ..add(TextLine('Reason: ${d.cancelReason ?? 'Cancelled'}', bold: true));
    if (_has(d.editedBy)) out.add(TextLine('By: ${d.editedBy}'));
  }
}

void _appendKotFooter(List<ReceiptLine> out, KotPrintData d, KotLayoutDesign k) {
  out.add(const RuleLine());

  if (k.showSummary) {
    final totalQty = d.items.fold<num>(0, (s, it) => s + it.qty);
    final left = 'Items: ${d.items.length}';
    final right = 'Total Qty: ${_qty(totalQty)}';
    if (k.summaryAlign == LinePlacement.split) {
      out.add(PairLine(left, right, bold: true));
    } else {
      out.add(
        TextLine(
          '$left · $right',
          align: switch (k.summaryAlign) {
            LinePlacement.left || LinePlacement.split => ReceiptAlign.left,
            LinePlacement.center => ReceiptAlign.center,
            LinePlacement.right => ReceiptAlign.right,
          },
          bold: true,
        ),
      );
    }
  }

  if (k.showStation) {
    final kitchen = _has(d.printerName) ? d.printerName!.trim() : null;
    final part = d.partTotal > 1 ? '${d.partIndex} of ${d.partTotal}' : null;
    final footer = [kitchen, part].whereType<String>().join(' · ');
    if (footer.isNotEmpty) {
      out.add(TextLine(footer, align: k.stationAlign));
    }
  }

  if (_has(k.customNote)) {
    out.add(TextLine(k.customNote.trim(), align: k.stationAlign));
  }

  if (k.feedLines > 0) {
    out.add(BlankLine(k.feedLines));
  }
}
