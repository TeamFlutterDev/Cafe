/// Session-wise Buffet Master model, dietary category (Veg / Non-Veg / Both),
/// tiered cover pricing (Adult / Child / Kids <5 Free / Comp), weekday vs.
/// weekend rates, and N+M free group offers.
library;

import 'master_lists.dart';
import 'menu_timing.dart';
import 'models.dart';

/// Prefix used on the synthetic `Item.id` inside a buffet [CartItem] so cart
/// keys stay unique per buffet session while DB persistence writes `item_id: null`.
const String kBuffetCartItemPrefix = '__buffet__:';

/// Standard manager complimentary reasons available in the Buffet Guest picker.
const List<String> kBuffetCompReasons = [
  'Birthday Special',
  'Manager Comp',
  'VIP / Influencer',
  'Service Recovery',
];

/// Supported dietary categories for a buffet session (`'veg'`, `'nonveg'`, `'both'`).
abstract final class BuffetDietModes {
  static const String veg = 'veg';
  static const String nonVeg = 'nonveg';
  static const String both = 'both';

  static String normalize(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case veg:
        return veg;
      case nonVeg:
        return nonVeg;
      default:
        return both;
    }
  }
}

class BuffetSession {
  const BuffetSession({
    required this.id,
    required this.companyId,
    required this.name,
    this.dietMode = BuffetDietModes.both,
    required this.startMinute,
    required this.endMinute,
    required this.ratePerPerson,
    this.weekendAdultRate = 0,
    this.childRate = 0,
    this.weekendChildRate = 0,
    this.nonVegAdultRate = 0,
    this.weekendNonVegAdultRate = 0,
    this.nonVegChildRate = 0,
    this.weekendNonVegChildRate = 0,
    this.kidsUnder5Free = true,
    this.groupBuyPaid = 0,
    this.groupFreeCount = 0,
    this.gstRate = 5,
    this.daysMask = kAllDays,
    this.color,
    this.sortOrder = 0,
    this.isActive = true,
  });

  final String id;
  final String companyId;
  final String name;

  /// `'veg'`, `'nonveg'`, or `'both'`.
  final String dietMode;
  final int startMinute;
  final int endMinute;

  /// Weekday Veg / shared adult per-person rate (`rate_per_person` in DB).
  final double ratePerPerson;

  /// Optional weekend Veg / shared adult rate; `0` falls back to [ratePerPerson].
  final double weekendAdultRate;

  /// Veg / shared child rate (5–12 yrs); `0` means no separate child charge.
  final double childRate;

  /// Optional weekend Veg / shared child rate; `0` falls back to [childRate].
  final double weekendChildRate;

  /// Optional distinct Non-Veg adult rate (`0` falls back to [ratePerPerson]).
  final double nonVegAdultRate;

  /// Optional weekend Non-Veg adult rate.
  final double weekendNonVegAdultRate;

  /// Optional distinct Non-Veg child rate (`0` falls back to [childRate]).
  final double nonVegChildRate;

  /// Optional weekend Non-Veg child rate.
  final double weekendNonVegChildRate;

  /// Whether children under 5 yrs are tracked in total covers at ₹0.
  final bool kidsUnder5Free;

  /// Paid adult count in an N+M group offer (e.g. `5` in `5+1 Free`).
  final int groupBuyPaid;

  /// Free adult count unlocked per group block (e.g. `1` in `5+1 Free`).
  final int groupFreeCount;

  final double gstRate;
  final int daysMask;
  final String? color;
  final int sortOrder;
  final bool isActive;

  bool get crossesMidnight => endMinute < startMinute;
  bool get hasGroupOffer => groupBuyPaid > 0 && groupFreeCount > 0;
  String get groupOfferLabel =>
      hasGroupOffer ? '$groupBuyPaid+$groupFreeCount Free' : '';

  String get normalizedDietMode => BuffetDietModes.normalize(dietMode);
  bool get allowsVeg => normalizedDietMode != BuffetDietModes.nonVeg;
  bool get allowsNonVeg => normalizedDietMode != BuffetDietModes.veg;

  /// True when the session carries separate Non-Veg pricing columns (`dietMode == 'both'`).
  bool get showsSplitDiet =>
      normalizedDietMode == BuffetDietModes.both &&
      (nonVegAdultRate > 0 ||
          weekendNonVegAdultRate > 0 ||
          nonVegChildRate > 0 ||
          weekendNonVegChildRate > 0);

  static bool isWeekendDate(DateTime dt) =>
      dt.weekday == DateTime.saturday || dt.weekday == DateTime.sunday;

  double effectiveAdultRate({DateTime? now, bool? isWeekend}) {
    final weekend = isWeekend ?? isWeekendDate(now ?? DateTime.now());
    if (normalizedDietMode == BuffetDietModes.nonVeg) {
      return effectiveNonVegAdultRate(now: now, isWeekend: weekend);
    }
    return weekend && weekendAdultRate > 0 ? weekendAdultRate : ratePerPerson;
  }

  double effectiveChildRate({DateTime? now, bool? isWeekend}) {
    final weekend = isWeekend ?? isWeekendDate(now ?? DateTime.now());
    if (normalizedDietMode == BuffetDietModes.nonVeg) {
      return effectiveNonVegChildRate(now: now, isWeekend: weekend);
    }
    return weekend && weekendChildRate > 0 ? weekendChildRate : childRate;
  }

  double effectiveNonVegAdultRate({DateTime? now, bool? isWeekend}) {
    if (normalizedDietMode == BuffetDietModes.veg) return 0;
    final weekend = isWeekend ?? isWeekendDate(now ?? DateTime.now());
    if (weekend && weekendNonVegAdultRate > 0) return weekendNonVegAdultRate;
    if (nonVegAdultRate > 0) return nonVegAdultRate;
    return weekend && weekendAdultRate > 0 ? weekendAdultRate : ratePerPerson;
  }

  double effectiveNonVegChildRate({DateTime? now, bool? isWeekend}) {
    if (normalizedDietMode == BuffetDietModes.veg) return 0;
    final weekend = isWeekend ?? isWeekendDate(now ?? DateTime.now());
    if (weekend && weekendNonVegChildRate > 0) return weekendNonVegChildRate;
    if (nonVegChildRate > 0) return nonVegChildRate;
    return weekend && weekendChildRate > 0 ? weekendChildRate : childRate;
  }

  /// [weekday] is `DateTime.weekday` (1 = Monday … 7 = Sunday).
  bool hasDay(int weekday) => (daysMask >> (weekday - 1)) & 1 == 1;

  /// Whether this buffet session is live at [t].
  bool isActiveAt(DateTime t) {
    if (!isActive) return false;
    final minute = t.hour * 60 + t.minute;
    final today = t.weekday;
    final yesterday = today == 1 ? 7 : today - 1;
    if (!crossesMidnight) {
      return hasDay(today) && minute >= startMinute && minute < endMinute;
    }
    return (minute >= startMinute && hasDay(today)) ||
        (minute < endMinute && hasDay(yesterday));
  }

  /// Computes tiered pricing (Veg / Non-Veg Adult & Child, Kids <5 Free, Comp,
  /// and N+1 Group Free Offer deducting the lowest-priced adult cover first).
  BuffetCoverBreakdown calculateBreakdown({
    required int adults,
    int children = 0,
    int nonVegAdults = 0,
    int nonVegChildren = 0,
    int infants = 0,
    int comp = 0,
    DateTime? now,
    bool? isWeekend,
  }) {
    final weekend = isWeekend ?? isWeekendDate(now ?? DateTime.now());
    final vegAdultRate = normalizedDietMode == BuffetDietModes.nonVeg
        ? 0.0
        : (weekend && weekendAdultRate > 0 ? weekendAdultRate : ratePerPerson);
    final vegChildRate = normalizedDietMode == BuffetDietModes.nonVeg
        ? 0.0
        : (weekend && weekendChildRate > 0 ? weekendChildRate : childRate);
    final nvAdultRate = effectiveNonVegAdultRate(isWeekend: weekend);
    final nvChildRate = effectiveNonVegChildRate(isWeekend: weekend);

    var safeVegAdults = adults < 0 ? 0 : adults;
    var safeVegChildren = children < 0 ? 0 : children;
    var safeNvAdults = nonVegAdults < 0 ? 0 : nonVegAdults;
    var safeNvChildren = nonVegChildren < 0 ? 0 : nonVegChildren;

    if (normalizedDietMode == BuffetDietModes.veg) {
      safeNvAdults = 0;
      safeNvChildren = 0;
    } else if (normalizedDietMode == BuffetDietModes.nonVeg) {
      safeNvAdults += safeVegAdults;
      safeNvChildren += safeVegChildren;
      safeVegAdults = 0;
      safeVegChildren = 0;
    }

    final safeInfants = kidsUnder5Free ? (infants < 0 ? 0 : infants) : 0;
    final totalAdults = safeVegAdults + safeNvAdults;
    final safeComp = comp.clamp(0, totalAdults);
    final eligibleAdults = (totalAdults - safeComp).clamp(0, totalAdults);

    var groupFreeAdults = 0;
    var neededForNextFree = 0;
    final blockSize = hasGroupOffer ? groupBuyPaid + groupFreeCount : 0;
    if (blockSize > 0) {
      final fullBlocks = eligibleAdults ~/ blockSize;
      groupFreeAdults = fullBlocks * groupFreeCount;
      final remainder = eligibleAdults % blockSize;
      if (remainder >= groupBuyPaid && remainder < blockSize) {
        neededForNextFree = blockSize - remainder;
      } else {
        neededForNextFree = groupBuyPaid + 1 - remainder;
      }
    }

    // Deduct Comp & Group Offer from lowest-priced adult covers first.
    final tickets = <({bool isVeg, double rate})>[
      for (var i = 0; i < safeVegAdults; i++) (isVeg: true, rate: vegAdultRate),
      for (var i = 0; i < safeNvAdults; i++) (isVeg: false, rate: nvAdultRate),
    ]..sort((a, b) => a.rate.compareTo(b.rate));

    var compSavings = 0.0;
    var groupSavings = 0.0;
    var freeVegAdults = 0;
    var freeNonVegAdults = 0;
    var idx = 0;

    for (var c = 0; c < safeComp && idx < tickets.length; c++, idx++) {
      compSavings += tickets[idx].rate;
    }
    for (var g = 0; g < groupFreeAdults && idx < tickets.length; g++, idx++) {
      groupSavings += tickets[idx].rate;
      if (tickets[idx].isVeg) {
        freeVegAdults++;
      } else {
        freeNonVegAdults++;
      }
    }

    var paidVegAdults = 0;
    var paidNonVegAdults = 0;
    var netVegAdultAmt = 0.0;
    var netNonVegAdultAmt = 0.0;
    for (; idx < tickets.length; idx++) {
      if (tickets[idx].isVeg) {
        paidVegAdults++;
        netVegAdultAmt += tickets[idx].rate;
      } else {
        paidNonVegAdults++;
        netNonVegAdultAmt += tickets[idx].rate;
      }
    }

    final grossVegAdultAmt = safeVegAdults * vegAdultRate;
    final grossNonVegAdultAmt = safeNvAdults * nvAdultRate;
    final grossAdultAmt = grossVegAdultAmt + grossNonVegAdultAmt;
    final netAdultAmt = netVegAdultAmt + netNonVegAdultAmt;
    final vegChildAmt = safeVegChildren * vegChildRate;
    final nonVegChildAmt = safeNvChildren * nvChildRate;
    final childAmt = vegChildAmt + nonVegChildAmt;
    final netBuffetTotal = netAdultAmt + childAmt;

    final totalVegCovers = safeVegAdults + safeVegChildren;
    final totalNonVegCovers = safeNvAdults + safeNvChildren;
    final totalCovers = totalVegCovers + totalNonVegCovers + safeInfants;
    final freeCovers = groupFreeAdults + safeComp + safeInfants;
    final paidCovers = (totalCovers - freeCovers).clamp(0, totalCovers);
    final displayAdultRate = safeVegAdults > 0 || normalizedDietMode == BuffetDietModes.veg
        ? vegAdultRate
        : nvAdultRate;
    final displayChildRate =
        safeVegChildren > 0 || normalizedDietMode == BuffetDietModes.veg
        ? vegChildRate
        : nvChildRate;

    return BuffetCoverBreakdown(
      adultRate: displayAdultRate,
      childRate: displayChildRate,
      nonVegAdultRate: nvAdultRate,
      nonVegChildRate: nvChildRate,
      adults: safeVegAdults,
      children: safeVegChildren,
      nonVegAdults: safeNvAdults,
      nonVegChildren: safeNvChildren,
      infants: safeInfants,
      comp: safeComp,
      groupFreeAdults: groupFreeAdults,
      freeVegAdults: freeVegAdults,
      freeNonVegAdults: freeNonVegAdults,
      paidVegAdults: paidVegAdults,
      paidNonVegAdults: paidNonVegAdults,
      neededForNextFree: neededForNextFree,
      blockSize: blockSize,
      grossAdultAmt: grossAdultAmt,
      compSavings: compSavings,
      groupSavings: groupSavings,
      netVegAdultAmt: netVegAdultAmt,
      netNonVegAdultAmt: netNonVegAdultAmt,
      netAdultAmt: netAdultAmt,
      vegChildAmt: vegChildAmt,
      nonVegChildAmt: nonVegChildAmt,
      childAmt: childAmt,
      netBuffetTotal: netBuffetTotal,
      totalVegCovers: totalVegCovers,
      totalNonVegCovers: totalNonVegCovers,
      totalCovers: totalCovers,
      freeCovers: freeCovers,
      paidCovers: paidCovers,
      isWeekend: weekend,
    );
  }

  /// Creates a [CartItem] representing [guests] Veg/default guests or tiered
  /// Veg + Non-Veg guest counts on this buffet session.
  CartItem toCartItem({
    int guests = 1,
    int children = 0,
    int nonVegAdults = 0,
    int nonVegChildren = 0,
    int infants = 0,
    int comp = 0,
    String? compReason,
    DateTime? now,
    bool? isWeekend,
  }) {
    final safeVegAdults = guests < 0 ? 0 : guests;
    final safeNvAdults = nonVegAdults < 0 ? 0 : nonVegAdults;
    final totalInput =
        safeVegAdults + children + safeNvAdults + nonVegChildren + infants;
    final effectiveAdults =
        totalInput <= 0 && normalizedDietMode != BuffetDietModes.nonVeg
        ? 1
        : safeVegAdults;
    final effectiveNvAdults =
        totalInput <= 0 && normalizedDietMode == BuffetDietModes.nonVeg
        ? 1
        : safeNvAdults;
    final weekend = isWeekend ?? isWeekendDate(now ?? DateTime.now());
    final selection = BuffetCoverSelection(
      session: this,
      adults: effectiveAdults,
      children: children < 0 ? 0 : children,
      nonVegAdults: effectiveNvAdults,
      nonVegChildren: nonVegChildren < 0 ? 0 : nonVegChildren,
      infants: kidsUnder5Free ? (infants < 0 ? 0 : infants) : 0,
      comp: comp.clamp(0, effectiveAdults + effectiveNvAdults),
      compReason: comp > 0 ? (compReason ?? kBuffetCompReasons.first) : null,
      isWeekend: weekend,
    );
    return selection.toCartItem();
  }

  factory BuffetSession.fromJson(Map<String, dynamic> json) => BuffetSession(
    id: json['id'] as String,
    companyId: json['company_id'] as String,
    name: json['name'] as String,
    dietMode: BuffetDietModes.normalize(json['diet_mode'] as String?),
    startMinute: parseTimeOfDay(json['start_time'] as String),
    endMinute: parseTimeOfDay(json['end_time'] as String),
    ratePerPerson: (json['rate_per_person'] as num?)?.toDouble() ?? 0,
    weekendAdultRate: (json['weekend_adult_rate'] as num?)?.toDouble() ?? 0,
    childRate: (json['child_rate'] as num?)?.toDouble() ?? 0,
    weekendChildRate: (json['weekend_child_rate'] as num?)?.toDouble() ?? 0,
    nonVegAdultRate: (json['non_veg_adult_rate'] as num?)?.toDouble() ?? 0,
    weekendNonVegAdultRate:
        (json['weekend_non_veg_adult_rate'] as num?)?.toDouble() ?? 0,
    nonVegChildRate: (json['non_veg_child_rate'] as num?)?.toDouble() ?? 0,
    weekendNonVegChildRate:
        (json['weekend_non_veg_child_rate'] as num?)?.toDouble() ?? 0,
    kidsUnder5Free: json['kids_under_5_free'] == null
        ? true
        : (json['kids_under_5_free'] == true || json['kids_under_5_free'] == 1),
    groupBuyPaid: (json['group_buy_paid'] as num?)?.toInt() ?? 0,
    groupFreeCount: (json['group_free_count'] as num?)?.toInt() ?? 0,
    gstRate: (json['gst_rate'] as num?)?.toDouble() ?? 5,
    daysMask: (json['days_mask'] as num?)?.toInt() ?? kAllDays,
    color: json['color'] as String?,
    sortOrder: (json['sort_order'] as num?)?.toInt() ?? 0,
    isActive: json['is_active'] == true || json['is_active'] == 1,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'company_id': companyId,
    'name': name.trim(),
    'diet_mode': normalizedDietMode,
    'start_time': formatTimeOfDay(startMinute),
    'end_time': formatTimeOfDay(endMinute),
    'rate_per_person': ratePerPerson,
    'weekend_adult_rate': weekendAdultRate,
    'child_rate': childRate,
    'weekend_child_rate': weekendChildRate,
    'non_veg_adult_rate': nonVegAdultRate,
    'weekend_non_veg_adult_rate': weekendNonVegAdultRate,
    'non_veg_child_rate': nonVegChildRate,
    'weekend_non_veg_child_rate': weekendNonVegChildRate,
    'kids_under_5_free': kidsUnder5Free,
    'group_buy_paid': groupBuyPaid,
    'group_free_count': groupFreeCount,
    'gst_rate': gstRate,
    'days_mask': daysMask,
    'color': color,
    'sort_order': sortOrder,
    'is_active': isActive,
  };

  BuffetSession copyWith({
    String? name,
    String? dietMode,
    int? startMinute,
    int? endMinute,
    double? ratePerPerson,
    double? weekendAdultRate,
    double? childRate,
    double? weekendChildRate,
    double? nonVegAdultRate,
    double? weekendNonVegAdultRate,
    double? nonVegChildRate,
    double? weekendNonVegChildRate,
    bool? kidsUnder5Free,
    int? groupBuyPaid,
    int? groupFreeCount,
    double? gstRate,
    int? daysMask,
    String? color,
    int? sortOrder,
    bool? isActive,
  }) => BuffetSession(
    id: id,
    companyId: companyId,
    name: name ?? this.name,
    dietMode: dietMode ?? this.dietMode,
    startMinute: startMinute ?? this.startMinute,
    endMinute: endMinute ?? this.endMinute,
    ratePerPerson: ratePerPerson ?? this.ratePerPerson,
    weekendAdultRate: weekendAdultRate ?? this.weekendAdultRate,
    childRate: childRate ?? this.childRate,
    weekendChildRate: weekendChildRate ?? this.weekendChildRate,
    nonVegAdultRate: nonVegAdultRate ?? this.nonVegAdultRate,
    weekendNonVegAdultRate:
        weekendNonVegAdultRate ?? this.weekendNonVegAdultRate,
    nonVegChildRate: nonVegChildRate ?? this.nonVegChildRate,
    weekendNonVegChildRate:
        weekendNonVegChildRate ?? this.weekendNonVegChildRate,
    kidsUnder5Free: kidsUnder5Free ?? this.kidsUnder5Free,
    groupBuyPaid: groupBuyPaid ?? this.groupBuyPaid,
    groupFreeCount: groupFreeCount ?? this.groupFreeCount,
    gstRate: gstRate ?? this.gstRate,
    daysMask: daysMask ?? this.daysMask,
    color: color ?? this.color,
    sortOrder: sortOrder ?? this.sortOrder,
    isActive: isActive ?? this.isActive,
  );
}

/// Captures a chosen buffet session and its Veg / Non-Veg per-tier guest counts.
class BuffetCoverSelection {
  const BuffetCoverSelection({
    required this.session,
    required this.adults,
    this.children = 0,
    this.nonVegAdults = 0,
    this.nonVegChildren = 0,
    this.infants = 0,
    this.comp = 0,
    this.compReason,
    this.isWeekend = false,
  });

  final BuffetSession session;
  final int adults;
  final int children;
  final int nonVegAdults;
  final int nonVegChildren;
  final int infants;
  final int comp;
  final String? compReason;
  final bool isWeekend;

  BuffetCoverBreakdown get breakdown => session.calculateBreakdown(
    adults: adults,
    children: children,
    nonVegAdults: nonVegAdults,
    nonVegChildren: nonVegChildren,
    infants: infants,
    comp: comp,
    isWeekend: isWeekend,
  );

  bool get _stepsNonVeg =>
      session.normalizedDietMode == BuffetDietModes.nonVeg ||
      (adults == 0 && nonVegAdults > 0);

  /// Primary adult count adjusted when a single stepper increments/decrements.
  int get primaryStepAdults => _stepsNonVeg ? nonVegAdults : adults;

  /// Compact stepper label (`4` for simple adult-only, or `6A` / `4NVA`).
  String get primaryStepLabel =>
      _stepsNonVeg ? '${nonVegAdults}NVA' : '${adults}A';

  BuffetCoverSelection copyWith({
    BuffetSession? session,
    int? adults,
    int? children,
    int? nonVegAdults,
    int? nonVegChildren,
    int? infants,
    int? comp,
    String? compReason,
    bool? isWeekend,
  }) => BuffetCoverSelection(
    session: session ?? this.session,
    adults: adults ?? this.adults,
    children: children ?? this.children,
    nonVegAdults: nonVegAdults ?? this.nonVegAdults,
    nonVegChildren: nonVegChildren ?? this.nonVegChildren,
    infants: infants ?? this.infants,
    comp: comp ?? this.comp,
    compReason: compReason ?? this.compReason,
    isWeekend: isWeekend ?? this.isWeekend,
  );

  CartItem toCartItem({String? notes}) {
    final bd = breakdown;
    final cgst = session.gstRate / 2;
    final sgst = session.gstRate / 2;

    final useUnitLine = bd.isSimpleAdultOnly;
    final lineName = useUnitLine
        ? session.name
        : '${session.name} (${bd.shortCoverTag})';
    final lineQty = useUnitLine ? bd.adults : 1;
    final lineRate = useUnitLine ? bd.adultRate : bd.netBuffetTotal;

    return CartItem(
      item: Item(
        id: '$kBuffetCartItemPrefix${session.id}',
        companyId: session.companyId,
        itemCode: 'BUFFET',
        itemName: lineName,
        unitOfMeasure: 'GUEST',
        baseRate: lineRate,
        hasVariants: false,
        isTaxable: session.gstRate > 0,
        isActive: session.isActive,
        sectionLabel: 'Buffet',
        colorTag: session.color,
        gstRate: session.gstRate,
        cgstRate: cgst,
        sgstRate: sgst,
      ),
      qty: lineQty,
      notes: notes,
      buffetSessionId: session.id,
      buffetSelection: this,
    );
  }
}

/// Computed pricing & cover breakdown for a [BuffetCoverSelection].
class BuffetCoverBreakdown {
  const BuffetCoverBreakdown({
    required this.adultRate,
    required this.childRate,
    required this.nonVegAdultRate,
    required this.nonVegChildRate,
    required this.adults,
    required this.children,
    required this.nonVegAdults,
    required this.nonVegChildren,
    required this.infants,
    required this.comp,
    required this.groupFreeAdults,
    required this.freeVegAdults,
    required this.freeNonVegAdults,
    required this.paidVegAdults,
    required this.paidNonVegAdults,
    required this.neededForNextFree,
    required this.blockSize,
    required this.grossAdultAmt,
    required this.compSavings,
    required this.groupSavings,
    required this.netVegAdultAmt,
    required this.netNonVegAdultAmt,
    required this.netAdultAmt,
    required this.vegChildAmt,
    required this.nonVegChildAmt,
    required this.childAmt,
    required this.netBuffetTotal,
    required this.totalVegCovers,
    required this.totalNonVegCovers,
    required this.totalCovers,
    required this.freeCovers,
    required this.paidCovers,
    required this.isWeekend,
  });

  final double adultRate;
  final double childRate;
  final double nonVegAdultRate;
  final double nonVegChildRate;
  final int adults;
  final int children;
  final int nonVegAdults;
  final int nonVegChildren;
  final int infants;
  final int comp;
  final int groupFreeAdults;
  final int freeVegAdults;
  final int freeNonVegAdults;
  final int paidVegAdults;
  final int paidNonVegAdults;
  final int neededForNextFree;
  final int blockSize;
  final double grossAdultAmt;
  final double compSavings;
  final double groupSavings;
  final double netVegAdultAmt;
  final double netNonVegAdultAmt;
  final double netAdultAmt;
  final double vegChildAmt;
  final double nonVegChildAmt;
  final double childAmt;
  final double netBuffetTotal;
  final int totalVegCovers;
  final int totalNonVegCovers;
  final int totalCovers;
  final int freeCovers;
  final int paidCovers;
  final bool isWeekend;

  int get paidAdults => paidVegAdults + paidNonVegAdults;
  int get totalAdults => adults + nonVegAdults;
  int get totalChildren => children + nonVegChildren;
  double get totalSavings => groupSavings + compSavings;
  double get grossBuffetTotal => grossAdultAmt + childAmt;
  bool get hasMixedDiet => totalVegCovers > 0 && totalNonVegCovers > 0;
  bool get isSimpleAdultOnly =>
      children == 0 &&
      nonVegAdults == 0 &&
      nonVegChildren == 0 &&
      infants == 0 &&
      comp == 0 &&
      groupFreeAdults == 0 &&
      adults > 0;

  String get shortCoverTag {
    final parts = <String>[];
    if (nonVegAdults > 0 || nonVegChildren > 0) {
      if (adults > 0) parts.add('${adults}VA');
      if (children > 0) parts.add('${children}VC');
      if (nonVegAdults > 0) parts.add('${nonVegAdults}NVA');
      if (nonVegChildren > 0) parts.add('${nonVegChildren}NVC');
    } else {
      if (adults > 0) parts.add('${adults}A');
      if (children > 0) parts.add('${children}C');
    }
    if (infants > 0) parts.add('$infants<5y');
    return parts.join('·');
  }

  String receiptSummary({BuffetSession? session, String? compReason}) {
    final parts = <String>[];
    final showDietLabels =
        session?.showsSplitDiet == true ||
        nonVegAdults > 0 ||
        nonVegChildren > 0 ||
        session?.normalizedDietMode != BuffetDietModes.both;
    if (adults > 0) {
      final prefix = showDietLabels ? 'Veg Adult' : 'Adult';
      final offerNote = freeVegAdults > 0
          ? ' incl. $freeVegAdults Free (${session?.groupOfferLabel ?? 'Offer'})'
          : '';
      parts.add(
        '$adults $prefix ($paidVegAdults paid × ₹${adultRate.toStringAsFixed(0)}$offerNote)',
      );
    }
    if (children > 0) {
      final prefix = showDietLabels ? 'Veg Child' : 'Child';
      parts.add('$children $prefix × ₹${childRate.toStringAsFixed(0)}');
    }
    if (nonVegAdults > 0) {
      final offerNote = freeNonVegAdults > 0
          ? ' incl. $freeNonVegAdults Free (${session?.groupOfferLabel ?? 'Offer'})'
          : '';
      parts.add(
        '$nonVegAdults Non-Veg Adult ($paidNonVegAdults paid × ₹${nonVegAdultRate.toStringAsFixed(0)}$offerNote)',
      );
    }
    if (nonVegChildren > 0) {
      parts.add(
        '$nonVegChildren Non-Veg Child × ₹${nonVegChildRate.toStringAsFixed(0)}',
      );
    }
    if (infants > 0) parts.add('$infants <5y Free');
    if (comp > 0) parts.add('$comp Comp (${compReason ?? 'Comp'})');
    return parts.join(' · ');
  }
}

/// Validates a buffet session before saving; returns an error message or null.
String? validateBuffetSession({
  required String name,
  String dietMode = BuffetDietModes.both,
  required double ratePerPerson,
  double weekendAdultRate = 0,
  double childRate = 0,
  double weekendChildRate = 0,
  double nonVegAdultRate = 0,
  double weekendNonVegAdultRate = 0,
  double nonVegChildRate = 0,
  double weekendNonVegChildRate = 0,
  int groupBuyPaid = 0,
  int groupFreeCount = 0,
  required double gstRate,
  required int startMinute,
  required int endMinute,
  required int daysMask,
}) {
  if (name.trim().isEmpty) return 'Enter a session name';
  if (name.trim().length > kMasterNameMaxLength) {
    return 'Keep it under $kMasterNameMaxLength letters';
  }
  final mode = BuffetDietModes.normalize(dietMode);
  if (mode != BuffetDietModes.nonVeg && ratePerPerson <= 0) {
    return 'Enter Veg / Adult rate above 0';
  }
  if (mode == BuffetDietModes.nonVeg &&
      nonVegAdultRate <= 0 &&
      ratePerPerson <= 0) {
    return 'Enter Non-Veg Adult rate above 0';
  }
  if (weekendAdultRate < 0 ||
      nonVegAdultRate < 0 ||
      weekendNonVegAdultRate < 0) {
    return 'Adult rates cannot be negative';
  }
  if (childRate < 0 ||
      weekendChildRate < 0 ||
      nonVegChildRate < 0 ||
      weekendNonVegChildRate < 0) {
    return 'Child rates cannot be negative';
  }
  if (groupBuyPaid < 0 || groupFreeCount < 0) {
    return 'Group offer counts cannot be negative';
  }
  if (groupBuyPaid > 0 && groupFreeCount <= 0) {
    return 'Enter free guests per group (e.g. 1)';
  }
  if (groupFreeCount > 0 && groupBuyPaid <= 0) {
    return 'Enter paid guests required for group offer (e.g. 5)';
  }
  if (gstRate < 0 || gstRate > 28) return 'GST % must be between 0 and 28';
  if (startMinute == endMinute) return 'Start and end time must be different';
  if (daysMask & kAllDays == 0) return 'Pick at least one active day';
  return null;
}

/// Returns the currently live active session at [now], or the first active
/// session if none matches the exact clock window.
BuffetSession? pickDefaultBuffetSession(
  List<BuffetSession> sessions,
  DateTime now,
) {
  final active = sessions.where((s) => s.isActive).toList();
  if (active.isEmpty) return null;
  for (final s in active) {
    if (s.isActiveAt(now)) return s;
  }
  return active.first;
}
