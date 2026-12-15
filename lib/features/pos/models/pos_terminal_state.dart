import '../../../models/company_settings.dart';
import '../../../models/counter_billing.dart';
import '../../../models/gst_rule.dart';
import '../../../models/models.dart';

enum PosOrderType { quick, takeaway, dinein }

enum PosGridDensity { photo, densePhoto, textOnly }

enum PosDietFilter { all, veg, egg, nonVeg }

/// Parked quick order kept in session memory so staff can resume it later.
class HeldPosOrder {
  const HeldPosOrder({
    required this.id,
    required this.tokenNumber,
    required this.orderType,
    required this.items,
    required this.heldAt,
    this.customerName = '',
    this.orderNote = '',
    this.tableId,
    this.pax = 1,
    this.packingEnabled = false,
    this.serviceEnabled = false,
  });

  final String id;
  final int tokenNumber;
  final PosOrderType orderType;
  final List<CartItem> items;
  final DateTime heldAt;
  final String customerName;
  final String orderNote;
  final String? tableId;
  final int pax;
  final bool packingEnabled;
  final bool serviceEnabled;

  String get displayTitle => customerName.trim().isNotEmpty
      ? 'Token #$tokenNumber · ${customerName.trim()}'
      : 'Quick Order #Q-$tokenNumber';

  double get rawSubtotal => items.fold(0, (s, ci) => s + ci.total);
}

/// Flattened sellable entry rendered on the POS menu grid.
class PosSellableEntry {
  const PosSellableEntry({
    required this.item,
    this.variant,
    required this.isOutOfTime,
    required this.isAllDay,
    this.isSessionClosed = false,
    this.closedSessionLabel,
    this.closedReason,
  });

  final Item item;
  final ItemVariant? variant;
  final bool isOutOfTime;
  final bool isAllDay;
  final bool isSessionClosed;
  final String? closedSessionLabel;
  final String? closedReason;

  String get key => '${item.id}:${variant?.id ?? 'default'}';

  String get displayName {
    final v = variant;
    return (v == null || v.isDefaultName) ? item.itemName : v.variantName;
  }

  double get rate => item.effectiveRateFor(variant);

  String get foodType => variant?.foodType ?? item.foodType;

  String? get imageUrl => variant?.imageUrl ?? item.imageUrl;

  double get gstRate => variant?.gstRate ?? item.gstRate;

  bool get isAvailable =>
      !isSessionClosed &&
      item.isActive &&
      (variant == null || (variant!.isActive && variant!.isAvailable));
}

/// Computed bill totals for the Main POS Terminal drawer & receipt.
class PosTotals {
  const PosTotals({
    required this.itemCount,
    required this.subtotal,
    required this.discountAmount,
    required this.netSales,
    required this.cgst,
    required this.sgst,
    required this.packingCharge,
    required this.serviceCharge,
    required this.roundOff,
    required this.total,
    required this.effectiveDiscountPercent,
  });

  final int itemCount;
  final double subtotal;
  final double discountAmount;
  final double netSales;
  final double cgst;
  final double sgst;
  final double packingCharge;
  final double serviceCharge;
  final double roundOff;
  final double total;
  final double effectiveDiscountPercent;

  double get taxTotal => cgst + sgst;
}

double _r2(double v) => double.parse(v.toStringAsFixed(2));

/// Pure calculation of POS totals matching [CompanySettings] GST, discount,
/// packing, service charge, and round-off rules.
PosTotals computePosTotals({
  required List<CartItem> cart,
  required CompanySettings settings,
  required DiscountKind discountKind,
  required double discountValue,
  required bool allowDiscount,
  required bool packingEnabled,
  required bool serviceEnabled,
}) {
  if (cart.isEmpty) {
    return const PosTotals(
      itemCount: 0,
      subtotal: 0,
      discountAmount: 0,
      netSales: 0,
      cgst: 0,
      sgst: 0,
      packingCharge: 0,
      serviceCharge: 0,
      roundOff: 0,
      total: 0,
      effectiveDiscountPercent: 0,
    );
  }

  final itemCount = cart.fold<int>(0, (s, ci) => s + ci.qty);
  final subtotal = _r2(cart.fold<double>(0, (s, ci) => s + ci.total));

  var discountAmount = 0.0;
  final safeDisc = discountValue < 0 ? 0.0 : discountValue;
  if (allowDiscount && safeDisc > 0 && subtotal > 0) {
    if (discountKind == DiscountKind.percent) {
      discountAmount = _r2(subtotal * safeDisc.clamp(0, 100) / 100);
    } else {
      discountAmount = _r2(safeDisc > subtotal ? subtotal : safeDisc);
    }
  }

  final netSales = _r2((subtotal - discountAmount).clamp(0, subtotal));
  final taxableRatio = subtotal > 0 ? netSales / subtotal : 0.0;

  var cgst = 0.0;
  var sgst = 0.0;
  if (settings.gstType == GstType.regular && netSales > 0) {
    var rawTax = 0.0;
    for (final ci in cart) {
      rawTax += GstRule.of(settings).taxOn(
        ci.total * taxableRatio,
        ci.variant?.gstRate ?? ci.item.gstRate,
        taxable: ci.item.isTaxable,
      );
    }
    cgst = _r2(rawTax / 2);
    sgst = _r2(rawTax / 2);
  }

  final packingAmt = packingEnabled
      ? _r2(settings.packingCharge > 0 ? settings.packingCharge : 15)
      : 0.0;
  final svcPct = settings.serviceChargePercent > 0
      ? settings.serviceChargePercent
      : 5.0;
  final serviceAmt = serviceEnabled ? _r2(netSales * (svcPct / 100)) : 0.0;

  final preRound = settings.pricesIncludeGst
      ? (netSales + packingAmt + serviceAmt)
      : (netSales + cgst + sgst + packingAmt + serviceAmt);
  final roundedPre = _r2(preRound);
  final double finalTotal;
  final double roundOff;
  if (settings.roundOff == RoundOffMode.nearest1) {
    finalTotal = roundedPre.roundToDouble();
    roundOff = _r2(finalTotal - roundedPre);
  } else {
    finalTotal = roundedPre;
    roundOff = 0.0;
  }

  final effPct = subtotal > 0
      ? ((discountAmount / subtotal) * 100).clamp(0, 100).toDouble()
      : 0.0;

  return PosTotals(
    itemCount: itemCount,
    subtotal: subtotal,
    discountAmount: discountAmount,
    netSales: netSales,
    cgst: cgst,
    sgst: sgst,
    packingCharge: packingAmt,
    serviceCharge: serviceAmt,
    roundOff: roundOff,
    total: finalTotal,
    effectiveDiscountPercent: effPct,
  );
}
