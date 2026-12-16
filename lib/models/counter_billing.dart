import 'company_settings.dart';
import 'gst_rule.dart';
import 'models.dart';

/// A single item line inside a cover (aggregated for display, or backed by a
/// single `bill_item` row inside `CoverSummary.rawLines`).
class CoverLine {
  const CoverLine(
    this.name,
    this.qty,
    this.rate, {
    this.billItemId,
    this.billId,
    this.itemId,
    this.variantId,
    this.gstRate = 0,
    this.hsnCode,
    this.isTaxable = true,
  });

  final String name;
  final int qty;
  final double rate;
  final String? billItemId;
  final String? billId;
  final String? itemId;
  final String? variantId;
  final double gstRate;
  final String? hsnCode;
  final bool isTaxable;

  /// Buffet lines are saved without an item id.
  bool get isBuffet => itemId == null && billItemId != null;

  double get lineTotal => qty * rate;
  double get amount => qty * rate;

  /// Stable UI key grouping identical item name + rate + GST rate together.
  String get mergeKey =>
      '$name|${rate.toStringAsFixed(2)}|${gstRate.toStringAsFixed(2)}';

  CoverLine copyWith({int? qty}) => CoverLine(
    name,
    qty ?? this.qty,
    rate,
    billItemId: billItemId,
    billId: billId,
    itemId: itemId,
    variantId: variantId,
    gstRate: gstRate,
    hsnCode: hsnCode,
    isTaxable: isTaxable,
  );
}

/// Summary of one cover on a table (used in `TablePanel`, `OrderComposerScreen`,
/// and `CounterBillDialog`).
class CoverSummary {
  const CoverSummary({
    required this.cover,
    required this.lines,
    required this.total,
    required this.paid,
    this.rawLines = const [],
    this.subtotal,
    this.taxAmount = 0,
    this.discountAmount = 0,
    this.isPrinted = false,
    this.billId,
    this.billNumber,
    this.settlementNo,
    this.paymentMode,
    this.paidAt,
    this.printCount = 0,
  });

  final TableCover cover;
  final List<CoverLine> lines;
  final List<CoverLine> rawLines;
  final double total;
  final bool paid;
  final double? subtotal;
  final double taxAmount;
  final double discountAmount;
  final bool isPrinted;
  final String? billId;
  final String? billNumber;
  final String? settlementNo;
  final String? paymentMode;
  final DateTime? paidAt;
  final int printCount;

  /// Still has an amount to pay.
  bool get isBillable => !paid && total > 0;

  /// Item subtotal before tax/discount; falls back to line sum or [total].
  double get effectiveSubtotal {
    if (subtotal != null) return subtotal!;
    if (lines.isNotEmpty) {
      return lines.fold<double>(0, (s, l) => s + l.lineTotal);
    }
    return total;
  }

  /// Unmerged underlying DB rows (falls back to [lines] in tests / legacy callers).
  List<CoverLine> get editableSourceLines =>
      rawLines.isNotEmpty ? rawLines : lines;

  /// Total unit count of items across this cover.
  int get itemCount => lines.fold(0, (a, l) => a + l.qty);

  /// Display name matching `TableCover.displayName` (e.g. `Cover 1`).
  String get displayName => cover.displayName;
}

/// How multiple covers are billed inside the Counter Bill dialog.
enum BillSplitMode {
  combined,
  separate;

  bool get isCombined => this == BillSplitMode.combined;
}

/// Discount mode (`percent` = %, `flat` = ₹). Wire names match existing
/// `bill_master.discount_type` values (`percent` / `flat`).
enum DiscountKind {
  percent('percent'),
  flat('flat');

  const DiscountKind(this.wire);
  final String wire;

  static DiscountKind fromWire(String? raw) =>
      raw == 'flat' ? DiscountKind.flat : DiscountKind.percent;
}

/// Calculated totals for a single cover's portion of a bill.
class ComputedCoverShare {
  const ComputedCoverShare({
    required this.cover,
    required this.subtotal,
    required this.discountAmount,
    required this.netSales,
    required this.cgst,
    required this.sgst,
    required this.serviceCharge,
    required this.roundOff,
    required this.total,
    this.taxIncluded = false,
  });

  final CoverSummary cover;
  final double subtotal;
  final double discountAmount;
  final double netSales;
  final double cgst;
  final double sgst;
  final double serviceCharge;
  final double roundOff;
  final double total;

  /// The GST is already inside [netSales] rather than added on top.
  final bool taxIncluded;

  double get taxTotal => cgst + sgst;

  /// The value the GST is charged on.
  double get taxableAmount =>
      taxIncluded ? _r2(netSales - taxTotal) : netSales;
}

/// One printable/settleable bill (either 1 combined bill covering `N` covers,
/// or 1 individual bill per cover when split mode is [BillSplitMode.separate]).
class ComputedBillGroup {
  const ComputedBillGroup({
    required this.covers,
    required this.coverShares,
    required this.lines,
    required this.subtotal,
    required this.discountAmount,
    required this.netSales,
    required this.cgst,
    required this.sgst,
    required this.serviceCharge,
    required this.roundOff,
    required this.total,
    this.taxIncluded = false,
  });

  final List<CoverSummary> covers;
  final List<ComputedCoverShare> coverShares;
  final List<CoverLine> lines;
  final double subtotal;
  final double discountAmount;
  final double netSales;
  final double cgst;
  final double sgst;
  final double serviceCharge;
  final double roundOff;
  final double total;

  /// The GST is already inside the menu prices.
  final bool taxIncluded;

  double get taxTotal => cgst + sgst;
  int get pax =>
      covers.fold<int>(0, (sum, c) => sum + (c.cover.pax < 1 ? 1 : c.cover.pax));
  bool get isCombined => covers.length > 1;
}

/// Computes the exact bill groups, proportional discount shares, GST, and
/// round-off according to store settings.
///
/// Design rules:
/// - In [BillSplitMode.combined], produces one [ComputedBillGroup] spanning all
///   selected covers, rounds the combined total once, and reconciles per-cover
///   shares (`coverShares`) so that database `bill_master` rows sum to the
///   exact printed total without paise drift.
/// - In [BillSplitMode.separate], produces one [ComputedBillGroup] per cover.
///   A percentage discount applies equally to each cover; a flat ₹ discount is
///   shared proportionally by each cover's subtotal.
/// - GST (`GstType.regular`) is calculated on discounted line value (`netSales`
///   ratio). `GstType.composition` and `GstType.none` collect ₹0 GST.
List<ComputedBillGroup> computeBillGroups({
  required List<CoverSummary> selectedCovers,
  required BillSplitMode splitMode,
  required DiscountKind discountKind,
  required double discountValue,
  required GstType gstType,
  required RoundOffMode roundOffMode,
  double serviceChargePercent = 0,
  bool pricesIncludeGst = false,
}) {
  if (selectedCovers.isEmpty) return const [];
  final gst = GstRule(type: gstType, inclusive: pricesIncludeGst);

  final clampedInput = discountValue < 0 ? 0.0 : discountValue;
  final subtotals = selectedCovers.map((c) => c.effectiveSubtotal).toList();
  final totalSubtotal = subtotals.fold<double>(0, (s, v) => s + v);

  final coverDiscounts = _allocateDiscounts(
    subtotals: subtotals,
    totalSubtotal: totalSubtotal,
    discountKind: discountKind,
    discountValue: clampedInput,
  );

  if (splitMode == BillSplitMode.combined) {
    final shares = <ComputedCoverShare>[];
    for (var i = 0; i < selectedCovers.length; i++) {
      shares.add(
        _computeCoverShare(
          cover: selectedCovers[i],
          subtotal: subtotals[i],
          discountAmount: coverDiscounts[i],
          gst: gst,
          serviceChargePercent: serviceChargePercent,
        ),
      );
    }

    final sumSub = _r2(shares.fold(0, (s, v) => s + v.subtotal));
    final sumDisc = _r2(shares.fold(0, (s, v) => s + v.discountAmount));
    final sumNet = _r2(shares.fold(0, (s, v) => s + v.netSales));
    final sumCgst = _r2(shares.fold(0, (s, v) => s + v.cgst));
    final sumSgst = _r2(shares.fold(0, (s, v) => s + v.sgst));
    final sumService = _r2(shares.fold(0, (s, v) => s + v.serviceCharge));
    final rawTotal = gst.payable(sumNet, sumCgst + sumSgst) + sumService;
    final (groupRoundOff, groupTotal) = _applyRoundOff(rawTotal, roundOffMode);

    // Reconcile the group's roundOff across cover shares so each bill_master row
    // stays consistent with the single printed combined bill.
    final reconciledShares = _reconcileCombinedRoundOff(
      shares,
      groupRoundOff,
      groupTotal,
    );

    return [
      ComputedBillGroup(
        covers: List.unmodifiable(selectedCovers),
        coverShares: List.unmodifiable(reconciledShares),
        lines: _mergeCoverLines(selectedCovers.expand((c) => c.lines)),
        subtotal: sumSub,
        discountAmount: sumDisc,
        netSales: sumNet,
        cgst: sumCgst,
        sgst: sumSgst,
        serviceCharge: sumService,
        roundOff: groupRoundOff,
        total: groupTotal,
        taxIncluded: gst.taxIsIncluded,
      ),
    ];
  }

  // Separate bill per cover — each cover is calculated and rounded independently.
  final groups = <ComputedBillGroup>[];
  for (var i = 0; i < selectedCovers.length; i++) {
    final c = selectedCovers[i];
    final share = _computeCoverShare(
      cover: c,
      subtotal: subtotals[i],
      discountAmount: coverDiscounts[i],
      gst: gst,
      serviceChargePercent: serviceChargePercent,
    );
    final rawTotal =
        gst.payable(share.netSales, share.taxTotal) + share.serviceCharge;
    final (roundOff, finalTotal) = _applyRoundOff(rawTotal, roundOffMode);
    final finalShare = ComputedCoverShare(
      cover: c,
      subtotal: share.subtotal,
      discountAmount: share.discountAmount,
      netSales: share.netSales,
      cgst: share.cgst,
      sgst: share.sgst,
      serviceCharge: share.serviceCharge,
      roundOff: roundOff,
      total: finalTotal,
      taxIncluded: share.taxIncluded,
    );
    groups.add(
      ComputedBillGroup(
        covers: [c],
        coverShares: [finalShare],
        lines: _mergeCoverLines(c.lines),
        subtotal: finalShare.subtotal,
        discountAmount: finalShare.discountAmount,
        netSales: finalShare.netSales,
        cgst: finalShare.cgst,
        sgst: finalShare.sgst,
        serviceCharge: finalShare.serviceCharge,
        roundOff: roundOff,
        total: finalTotal,
        taxIncluded: share.taxIncluded,
      ),
    );
  }
  return groups;
}

/// Converts a discount amount on [subtotal] to its effective `%` (0–100) for
/// checking [CompanySettings.maxDiscountPercent] and manager approval rules.
double computeDiscountPercentEquivalent({
  required double subtotal,
  required DiscountKind discountKind,
  required double discountValue,
}) {
  if (discountValue <= 0 || subtotal <= 0) return 0;
  if (discountKind == DiscountKind.percent) {
    return discountValue.clamp(0, 100).toDouble();
  }
  return ((discountValue / subtotal) * 100).clamp(0, 100).toDouble();
}

/// Builds up to 4 clean cash tendered suggestion chips (₹) above [billTotal].
/// The bill total itself is left out: the dialog's 'Exact' chip covers it.
List<int> quickCashSuggestions(double billTotal) {
  if (billTotal <= 0) return const [];
  final exact = billTotal.ceil();
  final candidates = <int>{exact};
  // Next clean ₹50 / ₹100 / ₹500 notes above exact
  final next100 = ((exact + 99) ~/ 100) * 100;
  if (next100 > exact) candidates.add(next100);
  for (final note in const [100, 200, 500, 1000, 2000]) {
    if (note >= exact) candidates.add(note);
  }
  final sorted = candidates.toList()..sort();
  return sorted.take(4).where((amt) => amt - billTotal > 0.001).toList();
}

/// Diff between original sent items of a cover and edited quantities in
/// `OrderComposerScreen`.
class SentItemDiff {
  const SentItemDiff({
    required this.cancelledLines,
    required this.addedLines,
    required this.updatedLines,
  });

  /// Items whose sent quantity decreased (including full removals to 0).
  final List<({CoverLine line, int cancelledQty})> cancelledLines;

  /// Existing sent items whose sent quantity increased directly in Edit mode.
  final List<({CoverLine line, int addedQty})> addedLines;

  /// Full target state for every merged line `(line, newQty)`.
  final List<({CoverLine line, int newQty})> updatedLines;

  bool get hasChanges => cancelledLines.isNotEmpty || addedLines.isNotEmpty;
  bool get requiresCancelReason => cancelledLines.isNotEmpty;
}

/// Compares original merged sent lines against `editedQuantities` (keyed by
/// [CoverLine.mergeKey]). Missing keys keep their original quantity.
SentItemDiff diffSentLines(
  List<CoverLine> originalLines,
  Map<String, int> editedQuantities,
) {
  final cancelled = <({CoverLine line, int cancelledQty})>[];
  final added = <({CoverLine line, int addedQty})>[];
  final updated = <({CoverLine line, int newQty})>[];

  for (final line in originalLines) {
    final target = (editedQuantities[line.mergeKey] ?? line.qty).clamp(0, 999);
    updated.add((line: line, newQty: target));
    if (target < line.qty) {
      cancelled.add((line: line, cancelledQty: line.qty - target));
    } else if (target > line.qty) {
      added.add((line: line, addedQty: target - line.qty));
    }
  }
  return SentItemDiff(
    cancelledLines: cancelled,
    addedLines: added,
    updatedLines: updated,
  );
}

List<double> _allocateDiscounts({
  required List<double> subtotals,
  required double totalSubtotal,
  required DiscountKind discountKind,
  required double discountValue,
}) {
  if (subtotals.isEmpty || discountValue <= 0 || totalSubtotal <= 0) {
    return List.filled(subtotals.length, 0);
  }

  if (discountKind == DiscountKind.percent) {
    final pct = discountValue.clamp(0, 100).toDouble();
    return subtotals.map((s) => _r2(s * (pct / 100))).toList();
  }

  // Flat ₹ discount shared proportionally across selected covers.
  final totalDisc = _r2(
    discountValue > totalSubtotal ? totalSubtotal : discountValue,
  );
  final out = List<double>.filled(subtotals.length, 0);
  var running = 0.0;
  var lastPositiveIdx = -1;
  for (var i = 0; i < subtotals.length; i++) {
    if (subtotals[i] > 0) lastPositiveIdx = i;
  }
  if (lastPositiveIdx < 0) return out;

  for (var i = 0; i < subtotals.length; i++) {
    if (subtotals[i] <= 0) continue;
    if (i == lastPositiveIdx) {
      out[i] = _r2((totalDisc - running).clamp(0, subtotals[i]));
    } else {
      final share = _r2(totalDisc * (subtotals[i] / totalSubtotal));
      out[i] = share > subtotals[i] ? subtotals[i] : share;
      running = _r2(running + out[i]);
    }
  }
  return out;
}

ComputedCoverShare _computeCoverShare({
  required CoverSummary cover,
  required double subtotal,
  required double discountAmount,
  required GstRule gst,
  required double serviceChargePercent,
}) {
  final clampedDisc = discountAmount.clamp(0, subtotal).toDouble();
  final netSales = _r2((subtotal - clampedDisc).clamp(0, subtotal));

  var cgst = 0.0;
  var sgst = 0.0;
  if (gst.type == GstType.regular && subtotal > 0 && netSales > 0) {
    final taxableRatio = netSales / subtotal;
    if (cover.lines.isNotEmpty) {
      double rawTax = 0;
      for (final line in cover.lines) {
        rawTax += gst.taxOn(
          line.lineTotal * taxableRatio,
          line.gstRate,
          taxable: line.isTaxable,
        );
      }
      cgst = _r2(rawTax / 2);
      sgst = _r2(rawTax / 2);
    } else if (cover.taxAmount > 0) {
      final scaled = cover.taxAmount * taxableRatio;
      cgst = _r2(scaled / 2);
      sgst = _r2(scaled / 2);
    }
  }

  final serviceCharge = serviceChargePercent > 0
      ? _r2(netSales * (serviceChargePercent / 100))
      : 0.0;
  final rawTotal = _r2(gst.payable(netSales, cgst + sgst) + serviceCharge);

  return ComputedCoverShare(
    cover: cover,
    subtotal: _r2(subtotal),
    discountAmount: _r2(clampedDisc),
    netSales: netSales,
    cgst: cgst,
    sgst: sgst,
    serviceCharge: serviceCharge,
    roundOff: 0,
    total: rawTotal,
    taxIncluded: gst.taxIsIncluded,
  );
}

(double roundOff, double total) _applyRoundOff(
  double rawTotal,
  RoundOffMode mode,
) {
  final roundedRaw = _r2(rawTotal);
  if (mode == RoundOffMode.nearest1) {
    final finalTotal = roundedRaw.roundToDouble();
    final diff = _r2(finalTotal - roundedRaw);
    return (diff, finalTotal);
  }
  return (0, roundedRaw);
}

List<ComputedCoverShare> _reconcileCombinedRoundOff(
  List<ComputedCoverShare> shares,
  double groupRoundOff,
  double groupTotal,
) {
  if (shares.isEmpty) return shares;
  final sumPriorRaw = _r2(
    shares
        .take(shares.length - 1)
        .fold(0, (s, v) => s + v.total),
  );
  final out = <ComputedCoverShare>[];
  for (var i = 0; i < shares.length; i++) {
    final s = shares[i];
    if (i < shares.length - 1) {
      out.add(s);
    } else {
      final lastTotal = _r2(groupTotal - sumPriorRaw);
      final lastRoundOff = _r2(lastTotal - s.total);
      out.add(
        ComputedCoverShare(
          cover: s.cover,
          subtotal: s.subtotal,
          discountAmount: s.discountAmount,
          netSales: s.netSales,
          cgst: s.cgst,
          sgst: s.sgst,
          serviceCharge: s.serviceCharge,
          roundOff: lastRoundOff,
          total: lastTotal,
          taxIncluded: s.taxIncluded,
        ),
      );
    }
  }
  return out;
}

List<CoverLine> _mergeCoverLines(Iterable<CoverLine> source) {
  final map = <String, CoverLine>{};
  for (final l in source) {
    if (l.qty <= 0) continue;
    final key = l.mergeKey;
    final existing = map[key];
    map[key] = existing == null
        ? l
        : existing.copyWith(qty: existing.qty + l.qty);
  }
  return map.values.toList();
}

double _r2(double v) => double.parse(v.toStringAsFixed(2));

/// One `bill_item` row whose quantity changes (still above zero afterwards).
/// True when [number] is an internal draft/placeholder number for an
/// unsettled cover bill (`OPEN-...`) or secondary combined-cover row (`CMB-...`)
/// rather than a printed/settled sequence number.
bool isDraftBillNumber(String? number) {
  final n = number?.trim() ?? '';
  return n.isEmpty || n.startsWith('OPEN-') || n.startsWith('CMB-');
}

/// Unique placeholder `bill_number` stored on an `open` (unprinted/unsettled)
/// cover bill or secondary combined-cover row so `UNIQUE(company_id, bill_number)`
/// holds without consuming a real bill sequence number.
String draftBillNumber(String billId, {bool combined = false}) {
  final short = billId.replaceAll('-', '').padRight(8, '0').substring(0, 8);
  return '${combined ? 'CMB' : 'OPEN'}-$short';
}

typedef SentLineUpdate = ({String id, int qty, CoverLine sample});

/// A `kot_item` the kitchen slip should carry.
/// [billItemId] is null when a sent line was removed completely (`bill_item` deleted).
typedef SentKotItem = ({String? billItemId, String itemName, int qty});

/// Everything needed to apply an "edit already-sent items" action in one go.
/// Built by [planSentItemEdits]; the database applies it as one transaction.
class SentEditPlan {
  const SentEditPlan({
    required this.updates,
    required this.deleteIds,
    required this.cancelItems,
    required this.addItems,
    required this.removedDescriptions,
    required this.hasCancel,
    required this.subtotal,
    required this.cgst,
    required this.sgst,
    this.gst = const GstRule(),
  });

  final GstRule gst;
  final List<SentLineUpdate> updates;
  final List<String> deleteIds;

  /// Kitchen items for the CANCEL slip (partial reductions).
  final List<SentKotItem> cancelItems;

  /// Kitchen items for an extra ORDER slip (quantity increases).
  final List<SentKotItem> addItems;

  /// Fully removed lines ("2x Dosa"); their `bill_item` rows are deleted, so
  /// they can only be named in the slip's reason text.
  final List<String> removedDescriptions;

  /// True when any quantity went down (a CANCEL slip is needed).
  final bool hasCancel;

  /// New totals of the whole cover bill (before discount).
  final double subtotal;
  final double cgst;
  final double sgst;

  bool get hasAdd => addItems.isNotEmpty;
  bool get isEmpty => !hasCancel && !hasAdd;
  double get total => gst.payable(subtotal, cgst + sgst);
  double get taxableAmount =>
      _round2(gst.taxableValue(subtotal, cgst + sgst));
}

double _round2(double v) => double.parse(v.toStringAsFixed(2));

/// Works out which `bill_item` rows change when [targetQtyByMergeKey] (keyed
/// by [CoverLine.mergeKey]) replaces the sent quantities of
/// [originalRawLines]. Missing keys keep their quantity.
///
/// Reductions take from the newest row first. Rows a reduction does not touch
/// are kept in the new totals.
SentEditPlan planSentItemEdits({
  required List<CoverLine> originalRawLines,
  required Map<String, int> targetQtyByMergeKey,
  GstRule gst = const GstRule(),
}) {
  final grouped = <String, List<CoverLine>>{};
  for (final raw in originalRawLines) {
    grouped.putIfAbsent(raw.mergeKey, () => []).add(raw);
  }

  final updates = <SentLineUpdate>[];
  final deleteIds = <String>[];
  final unchanged = <CoverLine>[];
  final cancelItems = <SentKotItem>[];
  final addItems = <SentKotItem>[];
  final removed = <String>[];
  var hasCancel = false;

  for (final entry in grouped.entries) {
    final rows = entry.value;
    final origTotal = rows.fold<int>(0, (s, r) => s + r.qty);
    final target = (targetQtyByMergeKey[entry.key] ?? origTotal).clamp(0, 999);

    if (target == origTotal) {
      unchanged.addAll(rows);
      continue;
    }

    if (target < origTotal) {
      hasCancel = true;
      var remaining = origTotal - target;
      String? survivorId;
      for (var i = rows.length - 1; i >= 0; i--) {
        final row = rows[i];
        if (remaining <= 0) {
          unchanged.add(row);
          survivorId ??= row.billItemId;
          continue;
        }
        final take = row.qty < remaining ? row.qty : remaining;
        remaining -= take;
        final left = row.qty - take;
        if (left <= 0) {
          if (row.billItemId != null) deleteIds.add(row.billItemId!);
        } else if (row.billItemId != null) {
          updates.add((id: row.billItemId!, qty: left, sample: row));
          survivorId ??= row.billItemId;
        } else {
          unchanged.add(row.copyWith(qty: left));
        }
      }
      final cancelled = origTotal - target;
      cancelItems.add((
        billItemId: survivorId,
        itemName: rows.first.name,
        qty: cancelled,
      ));
      if (survivorId == null) {
        removed.add('${cancelled}x ${rows.first.name}');
      }
    } else {
      final added = target - origTotal;
      unchanged.addAll(rows.sublist(0, rows.length - 1));
      final last = rows.last;
      if (last.billItemId != null) {
        updates.add((id: last.billItemId!, qty: last.qty + added, sample: last));
        addItems.add((
          billItemId: last.billItemId!,
          itemName: last.name,
          qty: added,
        ));
      } else {
        unchanged.add(last.copyWith(qty: last.qty + added));
      }
    }
  }

  var subtotal = 0.0;
  var cgst = 0.0;
  var sgst = 0.0;
  void add(CoverLine l, int qty) {
    final gross = qty * l.rate;
    final tax = gst.taxOn(gross, l.gstRate, taxable: l.isTaxable);
    subtotal += gross;
    cgst += tax / 2;
    sgst += tax / 2;
  }

  for (final l in unchanged) {
    add(l, l.qty);
  }
  for (final u in updates) {
    add(u.sample, u.qty);
  }

  return SentEditPlan(
    updates: List.unmodifiable(updates),
    deleteIds: List.unmodifiable(deleteIds),
    cancelItems: List.unmodifiable(cancelItems),
    addItems: List.unmodifiable(addItems),
    removedDescriptions: List.unmodifiable(removed),
    hasCancel: hasCancel,
    subtotal: _round2(subtotal),
    cgst: _round2(cgst),
    sgst: _round2(sgst),
    gst: gst,
  );
}
