import 'package:flutter/material.dart';

import '../../models/company_settings.dart';
import '../../models/counter_billing.dart';
import '../../models/models.dart';

enum CounterMainTab { tables, takeaway, settled, sessionClose }

enum CounterTableFilter { all, kotReady, cooking, late15, held, running }

enum CounterTableSort { oldest, newest, tableNo }

enum TakeawayPackStage {
  pending('pending', 'COOKING'),
  readyToPack('ready_to_pack', 'TO PACK'),
  packed('packed', 'PICKUP'),
  handedOver('handed_over', 'HANDED OVER');

  const TakeawayPackStage(this.wire, this.label);
  final String wire;
  final String label;

  static TakeawayPackStage fromWire(String? raw) => switch (raw) {
    'ready_to_pack' => TakeawayPackStage.readyToPack,
    'packed' => TakeawayPackStage.packed,
    'handed_over' => TakeawayPackStage.handedOver,
    _ => TakeawayPackStage.pending,
  };
}

enum TakeawayViewMode { grouped, cards, dense }

enum TakeawaySort { oldest, newest }

enum SettledFilterKind { all, dinein, takeaway, cash, upi, card }

enum SettledTimeFilter { today, last30m, last2h }

class CounterCoverEntry {
  const CounterCoverEntry({
    required this.cover,
    required this.lines,
    required this.rawLines,
    required this.subtotal,
    required this.taxAmount,
    required this.total,
    required this.isPrinted,
    required this.printCount,
    this.billId,
    this.billNumber,
    this.startedAt,
  });

  final TableCover cover;
  final List<CoverLine> lines;
  final List<CoverLine> rawLines;
  final double subtotal;
  final double taxAmount;
  final double total;
  final bool isPrinted;
  final int printCount;
  final String? billId;
  final String? billNumber;
  final DateTime? startedAt;

  String get shortLabel => 'C${cover.coverNumber}';
  String get fullLabel => cover.displayName;
  bool get paid => cover.isBilled;

  CoverSummary toCoverSummary() => CoverSummary(
    cover: cover,
    lines: lines,
    rawLines: rawLines,
    total: total,
    paid: false,
    subtotal: subtotal,
    taxAmount: taxAmount,
    isPrinted: isPrinted,
    billId: billId,
    billNumber: billNumber,
    printCount: printCount,
  );
}

class CounterTableBill {
  const CounterTableBill({
    required this.key,
    required this.table,
    required this.sessionId,
    required this.billNo,
    required this.waiterName,
    this.waiterId,
    required this.waiterColor,
    required this.startedAt,
    required this.isRunning,
    required this.isHeld,
    required this.isPartialCover,
    required this.preBillPrintCount,
    required this.covers,
    required this.kots,
  });

  final String key;
  final CafeTable table;
  final String sessionId;
  final String billNo;
  final String waiterName;
  final String? waiterId;
  final Color waiterColor;
  final DateTime startedAt;
  final bool isRunning;
  final bool isHeld;
  final bool isPartialCover;
  final int preBillPrintCount;
  final List<CounterCoverEntry> covers;
  final List<KotMaster> kots;

  List<CounterCoverEntry> get unpaidCovers =>
      covers.where((c) => !c.paid).toList();

  double get unpaidTotal => unpaidCovers.fold<double>(0, (s, c) => s + c.total);

  int elapsedMinutes(DateTime now) =>
      now.difference(startedAt).inMinutes.clamp(0, 9999);

  bool get allKotsDone =>
      kots.isEmpty || kots.every((k) => k.status == KotStatus.done);

  bool get anyKotCooking => kots.any((k) => k.status == KotStatus.inProgress);
}

class CounterTargetCover {
  const CounterTargetCover({required this.bill, required this.cover});

  final CounterTableBill bill;
  final CounterCoverEntry cover;

  String get mergeKey => '${bill.sessionId}:${cover.cover.id}';

  String get displayTag => (bill.covers.length > 1 || bill.isPartialCover)
      ? '${bill.table.displayTableName}·${cover.shortLabel}'
      : bill.table.displayTableName;
}

class ComputedTargetTotals {
  const ComputedTargetTotals({
    required this.lines,
    required this.subtotal,
    required this.discountAmount,
    required this.cgst,
    required this.sgst,
    required this.serviceCharge,
    required this.roundOff,
    required this.total,
  });

  final List<({String tag, CoverLine line})> lines;
  final double subtotal;
  final double discountAmount;
  final double cgst;
  final double sgst;
  final double serviceCharge;
  final double roundOff;
  final double total;

  double get taxTotal => cgst + sgst;
}

ComputedTargetTotals computeTargetsTotals({
  required List<CounterTargetCover> targets,
  required DiscountKind discountKind,
  required double discountValue,
  required GstType gstType,
  required RoundOffMode roundOffMode,
  double serviceChargePercent = 0,
}) {
  if (targets.isEmpty) {
    return const ComputedTargetTotals(
      lines: [],
      subtotal: 0,
      discountAmount: 0,
      cgst: 0,
      sgst: 0,
      serviceCharge: 0,
      roundOff: 0,
      total: 0,
    );
  }

  final taggedLines = <({String tag, CoverLine line})>[];
  for (final t in targets) {
    for (final l in t.cover.lines) {
      taggedLines.add((tag: t.displayTag, line: l));
    }
  }

  // Group targets by sessionId to reuse exact computeBillGroups tax/roundOff math.
  final bySession = <String, List<CounterTargetCover>>{};
  for (final t in targets) {
    (bySession[t.bill.sessionId] ??= []).add(t);
  }

  var subtotal = 0.0;
  var discountAmount = 0.0;
  var cgst = 0.0;
  var sgst = 0.0;
  var serviceCharge = 0.0;

  final totalRawSub = taggedLines.fold<double>(
    0,
    (s, e) => s + e.line.lineTotal,
  );
  final safeDisc = discountValue < 0 ? 0.0 : discountValue;
  final totalDisc = discountKind == DiscountKind.percent
      ? double.parse(
          (totalRawSub * safeDisc.clamp(0, 100) / 100).toStringAsFixed(2),
        )
      : (safeDisc > totalRawSub ? totalRawSub : safeDisc);

  for (final entry in bySession.entries) {
    final covers = entry.value.map((e) => e.cover.toCoverSummary()).toList();
    final sessionSub = covers.fold<double>(
      0,
      (s, c) => s + c.effectiveSubtotal,
    );
    final sessionDisc = discountKind == DiscountKind.percent
        ? safeDisc
        : (totalRawSub > 0 ? totalDisc * (sessionSub / totalRawSub) : 0.0);

    final groups = computeBillGroups(
      selectedCovers: covers,
      splitMode: BillSplitMode.combined,
      discountKind: discountKind,
      discountValue: sessionDisc,
      gstType: gstType,
      roundOffMode: RoundOffMode.none,
      serviceChargePercent: serviceChargePercent,
    );
    for (final g in groups) {
      subtotal += g.subtotal;
      discountAmount += g.discountAmount;
      cgst += g.cgst;
      sgst += g.sgst;
      serviceCharge += g.serviceCharge;
    }
  }

  final preRound = (subtotal - discountAmount) + cgst + sgst + serviceCharge;
  final rounded = switch (roundOffMode) {
    RoundOffMode.none => double.parse(preRound.toStringAsFixed(2)),
    RoundOffMode.nearest1 => preRound.roundToDouble(),
  };
  final roundOff = double.parse((rounded - preRound).toStringAsFixed(2));

  return ComputedTargetTotals(
    lines: taggedLines,
    subtotal: double.parse(subtotal.toStringAsFixed(2)),
    discountAmount: double.parse(discountAmount.toStringAsFixed(2)),
    cgst: double.parse(cgst.toStringAsFixed(2)),
    sgst: double.parse(sgst.toStringAsFixed(2)),
    serviceCharge: double.parse(serviceCharge.toStringAsFixed(2)),
    roundOff: roundOff,
    total: double.parse(rounded.toStringAsFixed(2)),
  );
}

class TakeawayTicketItem {
  const TakeawayTicketItem({
    required this.name,
    required this.qty,
    required this.rate,
    this.itemId,
    this.variantId,
    this.gstRate = 0,
    this.isTaxable = true,
  });

  final String name;
  final int qty;
  final double rate;
  final String? itemId;
  final String? variantId;
  final double gstRate;
  final bool isTaxable;

  Map<String, dynamic> toJson() => {
    'name': name,
    'qty': qty,
    'rate': rate,
    'item_id': itemId,
    'variant_id': variantId,
    'gst_rate': gstRate,
    'is_taxable': isTaxable,
  };

  factory TakeawayTicketItem.fromJson(Map<String, dynamic> j) =>
      TakeawayTicketItem(
        name: j['name'] as String? ?? '—',
        qty: (j['qty'] as num?)?.toInt() ?? 1,
        rate: (j['rate'] as num?)?.toDouble() ?? 0,
        itemId: j['item_id'] as String?,
        variantId: j['variant_id'] as String?,
        gstRate: (j['gst_rate'] as num?)?.toDouble() ?? 0,
        isTaxable: j['is_taxable'] as bool? ?? true,
      );
}

class TakeawayOrderTicket {
  const TakeawayOrderTicket({
    required this.id,
    required this.billId,
    required this.token,
    required this.billNumber,
    required this.customerName,
    this.customerPhone = '',
    this.note = '',
    required this.paymentMode,
    required this.subtotal,
    required this.taxAmount,
    required this.packingCharge,
    required this.total,
    required this.createdAt,
    required this.stage,
    required this.kotNumber,
    required this.items,
  });

  final String id;
  final String billId;
  final String token;
  final String billNumber;
  final String customerName;
  final String customerPhone;
  final String note;
  final String paymentMode;
  final double subtotal;
  final double taxAmount;
  final double packingCharge;
  final double total;
  final DateTime createdAt;
  final TakeawayPackStage stage;
  final String kotNumber;
  final List<TakeawayTicketItem> items;

  int elapsedMinutes(DateTime now) =>
      now.difference(createdAt).inMinutes.clamp(0, 9999);

  TakeawayOrderTicket copyWith({TakeawayPackStage? stage}) =>
      TakeawayOrderTicket(
        id: id,
        billId: billId,
        token: token,
        billNumber: billNumber,
        customerName: customerName,
        customerPhone: customerPhone,
        note: note,
        paymentMode: paymentMode,
        subtotal: subtotal,
        taxAmount: taxAmount,
        packingCharge: packingCharge,
        total: total,
        createdAt: createdAt,
        stage: stage ?? this.stage,
        kotNumber: kotNumber,
        items: items,
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'bill_id': billId,
    'token': token,
    'bill_number': billNumber,
    'customer_name': customerName,
    'customer_phone': customerPhone,
    'note': note,
    'payment_mode': paymentMode,
    'subtotal': subtotal,
    'tax_amount': taxAmount,
    'packing_charge': packingCharge,
    'total': total,
    'created_at': createdAt.toIso8601String(),
    'stage': stage.wire,
    'kot_number': kotNumber,
    'items': [for (final i in items) i.toJson()],
  };

  factory TakeawayOrderTicket.fromJson(Map<String, dynamic> j) =>
      TakeawayOrderTicket(
        id: j['id'] as String? ?? '',
        billId: j['bill_id'] as String? ?? '',
        token: j['token'] as String? ?? 'TW-01',
        billNumber: j['bill_number'] as String? ?? '',
        customerName: j['customer_name'] as String? ?? 'Walk-in',
        customerPhone: j['customer_phone'] as String? ?? '',
        note: j['note'] as String? ?? '',
        paymentMode: j['payment_mode'] as String? ?? 'CASH',
        subtotal: (j['subtotal'] as num?)?.toDouble() ?? 0,
        taxAmount: (j['tax_amount'] as num?)?.toDouble() ?? 0,
        packingCharge: (j['packing_charge'] as num?)?.toDouble() ?? 0,
        total: (j['total'] as num?)?.toDouble() ?? 0,
        createdAt:
            DateTime.tryParse(j['created_at'] as String? ?? '') ??
            DateTime.now(),
        stage: TakeawayPackStage.fromWire(j['stage'] as String?),
        kotNumber: j['kot_number'] as String? ?? 'KOT',
        items: [
          for (final raw in (j['items'] as List<dynamic>? ?? const []))
            if (raw is Map<String, dynamic>) TakeawayTicketItem.fromJson(raw),
        ],
      );
}
