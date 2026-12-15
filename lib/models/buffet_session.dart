/// Session-wise Buffet Master model, tiered cover pricing (Adult / Child /
/// Kids <5 Free / Comp), weekday vs. weekend rates, and N+M free group offers.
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

class BuffetSession {
  const BuffetSession({
    required this.id,
    required this.companyId,
    required this.name,
    required this.startMinute,
    required this.endMinute,
    required this.ratePerPerson,
    this.weekendAdultRate = 0,
    this.childRate = 0,
    this.weekendChildRate = 0,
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
  final int startMinute;
  final int endMinute;

  /// Weekday adult per-person rate (stored in `rate_per_person` for DB compat).
  final double ratePerPerson;

  /// Optional weekend adult rate; `0` falls back to [ratePerPerson].
  final double weekendAdultRate;

  /// Separate child rate (5–12 yrs); `0` means no separate child charge.
  final double childRate;

  /// Optional weekend child rate; `0` falls back to [childRate].
  final double weekendChildRate;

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

  static bool isWeekendDate(DateTime dt) =>
      dt.weekday == DateTime.saturday || dt.weekday == DateTime.sunday;

  double effectiveAdultRate({DateTime? now, bool? isWeekend}) {
    final weekend = isWeekend ?? isWeekendDate(now ?? DateTime.now());
    return weekend && weekendAdultRate > 0 ? weekendAdultRate : ratePerPerson;
  }

  double effectiveChildRate({DateTime? now, bool? isWeekend}) {
    final weekend = isWeekend ?? isWeekendDate(now ?? DateTime.now());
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

  /// Computes tiered pricing & N+M free guest breakdown for the given covers.
  BuffetCoverBreakdown calculateBreakdown({
    required int adults,
    int children = 0,
    int infants = 0,
    int comp = 0,
    DateTime? now,
    bool? isWeekend,
  }) {
    final weekend = isWeekend ?? isWeekendDate(now ?? DateTime.now());
    final aRate = effectiveAdultRate(isWeekend: weekend);
    final cRate = effectiveChildRate(isWeekend: weekend);

    final safeAdults = adults < 0 ? 0 : adults;
    final safeChildren = children < 0 ? 0 : children;
    final safeInfants = kidsUnder5Free ? (infants < 0 ? 0 : infants) : 0;
    final safeComp = comp.clamp(0, safeAdults);

    final eligibleAdults = (safeAdults - safeComp).clamp(0, safeAdults);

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

    final paidAdults = (eligibleAdults - groupFreeAdults).clamp(0, eligibleAdults);
    final grossAdultAmt = safeAdults * aRate;
    final compSavings = safeComp * aRate;
    final groupSavings = groupFreeAdults * aRate;
    final netAdultAmt = paidAdults * aRate;
    final childAmt = safeChildren * cRate;
    final netBuffetTotal = netAdultAmt + childAmt;
    final totalCovers = safeAdults + safeChildren + safeInfants;
    final freeCovers = groupFreeAdults + safeComp + safeInfants;
    final paidCovers = (totalCovers - freeCovers).clamp(0, totalCovers);

    return BuffetCoverBreakdown(
      adultRate: aRate,
      childRate: cRate,
      adults: safeAdults,
      children: safeChildren,
      infants: safeInfants,
      comp: safeComp,
      groupFreeAdults: groupFreeAdults,
      paidAdults: paidAdults,
      neededForNextFree: neededForNextFree,
      blockSize: blockSize,
      grossAdultAmt: grossAdultAmt,
      compSavings: compSavings,
      groupSavings: groupSavings,
      netAdultAmt: netAdultAmt,
      childAmt: childAmt,
      netBuffetTotal: netBuffetTotal,
      totalCovers: totalCovers,
      freeCovers: freeCovers,
      paidCovers: paidCovers,
      isWeekend: weekend,
    );
  }

  /// Creates a [CartItem] representing either simple flat-rate [guests] or
  /// full tiered [selection] covers on this buffet session.
  CartItem toCartItem({
    int guests = 1,
    int children = 0,
    int infants = 0,
    int comp = 0,
    String? compReason,
    DateTime? now,
    bool? isWeekend,
  }) {
    final safeAdults = (guests < 0 ? 0 : guests);
    final totalInput = safeAdults + children + infants;
    final effectiveAdults = totalInput <= 0 ? 1 : safeAdults;
    final weekend = isWeekend ?? isWeekendDate(now ?? DateTime.now());
    final selection = BuffetCoverSelection(
      session: this,
      adults: effectiveAdults,
      children: children < 0 ? 0 : children,
      infants: kidsUnder5Free ? (infants < 0 ? 0 : infants) : 0,
      comp: comp.clamp(0, effectiveAdults),
      compReason: comp > 0 ? (compReason ?? kBuffetCompReasons.first) : null,
      isWeekend: weekend,
    );
    return selection.toCartItem();
  }

  factory BuffetSession.fromJson(Map<String, dynamic> json) => BuffetSession(
    id: json['id'] as String,
    companyId: json['company_id'] as String,
    name: json['name'] as String,
    startMinute: parseTimeOfDay(json['start_time'] as String),
    endMinute: parseTimeOfDay(json['end_time'] as String),
    ratePerPerson: (json['rate_per_person'] as num?)?.toDouble() ?? 0,
    weekendAdultRate: (json['weekend_adult_rate'] as num?)?.toDouble() ?? 0,
    childRate: (json['child_rate'] as num?)?.toDouble() ?? 0,
    weekendChildRate: (json['weekend_child_rate'] as num?)?.toDouble() ?? 0,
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
    'start_time': formatTimeOfDay(startMinute),
    'end_time': formatTimeOfDay(endMinute),
    'rate_per_person': ratePerPerson,
    'weekend_adult_rate': weekendAdultRate,
    'child_rate': childRate,
    'weekend_child_rate': weekendChildRate,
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
    int? startMinute,
    int? endMinute,
    double? ratePerPerson,
    double? weekendAdultRate,
    double? childRate,
    double? weekendChildRate,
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
    startMinute: startMinute ?? this.startMinute,
    endMinute: endMinute ?? this.endMinute,
    ratePerPerson: ratePerPerson ?? this.ratePerPerson,
    weekendAdultRate: weekendAdultRate ?? this.weekendAdultRate,
    childRate: childRate ?? this.childRate,
    weekendChildRate: weekendChildRate ?? this.weekendChildRate,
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

/// Captures a chosen buffet session and its per-tier guest counts inside a [CartItem].
class BuffetCoverSelection {
  const BuffetCoverSelection({
    required this.session,
    required this.adults,
    this.children = 0,
    this.infants = 0,
    this.comp = 0,
    this.compReason,
    this.isWeekend = false,
  });

  final BuffetSession session;
  final int adults;
  final int children;
  final int infants;
  final int comp;
  final String? compReason;
  final bool isWeekend;

  BuffetCoverBreakdown get breakdown => session.calculateBreakdown(
    adults: adults,
    children: children,
    infants: infants,
    comp: comp,
    isWeekend: isWeekend,
  );

  BuffetCoverSelection copyWith({
    BuffetSession? session,
    int? adults,
    int? children,
    int? infants,
    int? comp,
    String? compReason,
    bool? isWeekend,
  }) => BuffetCoverSelection(
    session: session ?? this.session,
    adults: adults ?? this.adults,
    children: children ?? this.children,
    infants: infants ?? this.infants,
    comp: comp ?? this.comp,
    compReason: compReason ?? this.compReason,
    isWeekend: isWeekend ?? this.isWeekend,
  );

  CartItem toCartItem({String? notes}) {
    final bd = breakdown;
    final cgst = session.gstRate / 2;
    final sgst = session.gstRate / 2;

    // Preserve simple per-person qty*rate when only flat-rate adults are present
    // so bill_item snapshots keep clean unit qty/rate without group/child splits.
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
    required this.adults,
    required this.children,
    required this.infants,
    required this.comp,
    required this.groupFreeAdults,
    required this.paidAdults,
    required this.neededForNextFree,
    required this.blockSize,
    required this.grossAdultAmt,
    required this.compSavings,
    required this.groupSavings,
    required this.netAdultAmt,
    required this.childAmt,
    required this.netBuffetTotal,
    required this.totalCovers,
    required this.freeCovers,
    required this.paidCovers,
    required this.isWeekend,
  });

  final double adultRate;
  final double childRate;
  final int adults;
  final int children;
  final int infants;
  final int comp;
  final int groupFreeAdults;
  final int paidAdults;
  final int neededForNextFree;
  final int blockSize;
  final double grossAdultAmt;
  final double compSavings;
  final double groupSavings;
  final double netAdultAmt;
  final double childAmt;
  final double netBuffetTotal;
  final int totalCovers;
  final int freeCovers;
  final int paidCovers;
  final bool isWeekend;

  double get totalSavings => groupSavings + compSavings;
  double get grossBuffetTotal => grossAdultAmt + childAmt;
  bool get isSimpleAdultOnly =>
      children == 0 &&
      infants == 0 &&
      comp == 0 &&
      groupFreeAdults == 0 &&
      adults > 0;

  String get shortCoverTag {
    final parts = <String>[];
    if (adults > 0) parts.add('${adults}A');
    if (children > 0) parts.add('${children}C');
    if (infants > 0) parts.add('$infants<5y');
    return parts.join('·');
  }

  String receiptSummary({BuffetSession? session, String? compReason}) {
    final parts = <String>[];
    if (adults > 0) {
      final offerNote = groupFreeAdults > 0
          ? ' incl. $groupFreeAdults Free (${session?.groupOfferLabel ?? 'Offer'})'
          : '';
      parts.add('$adults Adult ($paidAdults paid × ₹${adultRate.toStringAsFixed(0)}$offerNote)');
    }
    if (children > 0) {
      parts.add('$children Child × ₹${childRate.toStringAsFixed(0)}');
    }
    if (infants > 0) {
      parts.add('$infants <5y Free');
    }
    if (comp > 0) {
      parts.add('$comp Comp (${compReason ?? 'Comp'})');
    }
    return parts.join(' · ');
  }
}

/// Validates a buffet session before saving; returns an error message or null.
String? validateBuffetSession({
  required String name,
  required double ratePerPerson,
  double weekendAdultRate = 0,
  double childRate = 0,
  double weekendChildRate = 0,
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
  if (ratePerPerson <= 0) return 'Enter Adult rate above 0';
  if (weekendAdultRate < 0) return 'Weekend adult rate cannot be negative';
  if (childRate < 0 || weekendChildRate < 0) {
    return 'Child rate cannot be negative';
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
