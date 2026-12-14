/// Session-wise Buffet Master model and helpers.
///
/// Matches the approved `docs/web-view/buffet_master_preview.html`:
/// Each buffet session defines a time window, active weekdays, GST %, and a
/// flat per-person amount collected per guest.
library;

import 'master_lists.dart';
import 'menu_timing.dart';
import 'models.dart';

/// Prefix used on the synthetic `Item.id` inside a buffet [CartItem] so cart
/// keys stay unique per buffet session while DB persistence writes `item_id: null`.
const String kBuffetCartItemPrefix = '__buffet__:';

class BuffetSession {
  const BuffetSession({
    required this.id,
    required this.companyId,
    required this.name,
    required this.startMinute,
    required this.endMinute,
    required this.ratePerPerson,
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
  final double ratePerPerson;
  final double gstRate;
  final int daysMask;
  final String? color;
  final int sortOrder;
  final bool isActive;

  bool get crossesMidnight => endMinute < startMinute;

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

  /// Creates a [CartItem] representing [guests] guests on this buffet session.
  CartItem toCartItem({required int guests}) {
    final safeGuests = guests < 1 ? 1 : guests;
    final cgst = gstRate / 2;
    final sgst = gstRate / 2;
    return CartItem(
      item: Item(
        id: '$kBuffetCartItemPrefix$id',
        companyId: companyId,
        itemCode: 'BUFFET',
        itemName: name,
        unitOfMeasure: 'GUEST',
        baseRate: ratePerPerson,
        hasVariants: false,
        isTaxable: gstRate > 0,
        isActive: isActive,
        sectionLabel: 'Buffet',
        colorTag: color,
        gstRate: gstRate,
        cgstRate: cgst,
        sgstRate: sgst,
      ),
      qty: safeGuests,
      buffetSessionId: id,
    );
  }

  factory BuffetSession.fromJson(Map<String, dynamic> json) => BuffetSession(
    id: json['id'] as String,
    companyId: json['company_id'] as String,
    name: json['name'] as String,
    startMinute: parseTimeOfDay(json['start_time'] as String),
    endMinute: parseTimeOfDay(json['end_time'] as String),
    ratePerPerson: (json['rate_per_person'] as num?)?.toDouble() ?? 0,
    gstRate: (json['gst_rate'] as num?)?.toDouble() ?? 5,
    daysMask: (json['days_mask'] as num?)?.toInt() ?? kAllDays,
    color: json['color'] as String?,
    sortOrder: (json['sort_order'] as num?)?.toInt() ?? 0,
    isActive: json['is_active'] as bool? ?? json['is_active'] == 1,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'company_id': companyId,
    'name': name.trim(),
    'start_time': formatTimeOfDay(startMinute),
    'end_time': formatTimeOfDay(endMinute),
    'rate_per_person': ratePerPerson,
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
    gstRate: gstRate ?? this.gstRate,
    daysMask: daysMask ?? this.daysMask,
    color: color ?? this.color,
    sortOrder: sortOrder ?? this.sortOrder,
    isActive: isActive ?? this.isActive,
  );
}

/// Validates a buffet session before saving; returns an error message or null.
String? validateBuffetSession({
  required String name,
  required double ratePerPerson,
  required double gstRate,
  required int startMinute,
  required int endMinute,
  required int daysMask,
}) {
  if (name.trim().isEmpty) return 'Enter a session name';
  if (name.trim().length > kMasterNameMaxLength) {
    return 'Keep it under $kMasterNameMaxLength letters';
  }
  if (ratePerPerson <= 0) return 'Enter per-person amount above 0';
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
