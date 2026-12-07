/// Menu timings ("Morning", "Afternoon", "Night"): items can be limited to
/// certain times of day. Items with no timing are sold all day.
///
/// Rules (locked in the approved previews):
/// - the POS grid shows items of the running timing plus all-day items;
/// - search shows everything, and out-of-time items can still be added;
/// - a sold line records the timing running at that moment and whether the
///   item was sold outside its own timing ([MenuTimingData.stampFor]);
/// - the price is the same at all times.
library;

import 'master_lists.dart';

/// Bit mask for every day (bit 0 = Monday … bit 6 = Sunday).
const int kAllDays = 127;

const kDayLetters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
const kDayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// Minutes since midnight from `HH:MM` or `HH:MM:SS`.
int parseTimeOfDay(String value) {
  final parts = value.split(':');
  return int.parse(parts[0]) * 60 + int.parse(parts[1]);
}

/// `HH:MM` for the database.
String formatTimeOfDay(int minutes) =>
    '${(minutes ~/ 60).toString().padLeft(2, '0')}:'
    '${(minutes % 60).toString().padLeft(2, '0')}';

/// `7:30 am` for people.
String formatTimeOfDay12h(int minutes) {
  final h = minutes ~/ 60;
  final m = (minutes % 60).toString().padLeft(2, '0');
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return '$h12:$m ${h < 12 ? 'am' : 'pm'}';
}

class MenuSession {
  const MenuSession({
    required this.id,
    required this.companyId,
    required this.name,
    required this.startMinute,
    required this.endMinute,
    this.daysMask = kAllDays,
    this.color,
    this.sortOrder = 0,
    this.isActive = true,
  });

  final String id;
  final String companyId;
  final String name;

  /// Minutes since midnight. An [endMinute] earlier than [startMinute] means
  /// the window crosses midnight (e.g. 22:00 – 02:00).
  final int startMinute;
  final int endMinute;
  final int daysMask;
  final String? color;
  final int sortOrder;
  final bool isActive;

  bool get crossesMidnight => endMinute < startMinute;

  /// [weekday] is `DateTime.weekday` (1 = Monday … 7 = Sunday).
  bool hasDay(int weekday) => (daysMask >> (weekday - 1)) & 1 == 1;

  /// Whether this timing is running at [t]. After midnight, a window that
  /// crosses midnight belongs to the day it started on.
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

  bool _coversMinute(int m) => crossesMidnight
      ? (m >= startMinute || m < endMinute)
      : (m >= startMinute && m < endMinute);

  factory MenuSession.fromJson(Map<String, dynamic> json) => MenuSession(
    id: json['id'] as String,
    companyId: json['company_id'] as String,
    name: json['name'] as String,
    startMinute: parseTimeOfDay(json['start_time'] as String),
    endMinute: parseTimeOfDay(json['end_time'] as String),
    daysMask: json['days_mask'] as int? ?? kAllDays,
    color: json['color'] as String?,
    sortOrder: json['sort_order'] as int? ?? 0,
    isActive: json['is_active'] as bool? ?? true,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'company_id': companyId,
    'name': name.trim(),
    'start_time': formatTimeOfDay(startMinute),
    'end_time': formatTimeOfDay(endMinute),
    'days_mask': daysMask,
    'color': color,
    'sort_order': sortOrder,
    'is_active': isActive,
  };

  MenuSession copyWith({
    String? name,
    int? startMinute,
    int? endMinute,
    int? daysMask,
    String? color,
    int? sortOrder,
    bool? isActive,
  }) => MenuSession(
    id: id,
    companyId: companyId,
    name: name ?? this.name,
    startMinute: startMinute ?? this.startMinute,
    endMinute: endMinute ?? this.endMinute,
    daysMask: daysMask ?? this.daysMask,
    color: color ?? this.color,
    sortOrder: sortOrder ?? this.sortOrder,
    isActive: isActive ?? this.isActive,
  );
}

/// Error message, or null when the timing is acceptable.
String? validateMenuSession(
  String name,
  int startMinute,
  int endMinute,
  int daysMask,
) {
  if (name.trim().isEmpty) return 'Enter a name';
  if (name.trim().length > kMasterNameMaxLength) {
    return 'Keep it under 40 letters';
  }
  if (startMinute == endMinute) return 'Start and end must be different';
  if (daysMask & kAllDays == 0) return 'Pick at least one day';
  return null;
}

/// Other timings that share days and minutes with [candidate]. Overlaps are
/// allowed (items of both show during the overlap); this is only a warning.
List<MenuSession> overlappingSessions({
  required MenuSession candidate,
  required Iterable<MenuSession> others,
}) {
  bool overlaps(MenuSession o) {
    if (o.id == candidate.id || !o.isActive) return false;
    if (o.daysMask & candidate.daysMask == 0) return false;
    for (var m = 0; m < 1440; m++) {
      if (candidate._coversMinute(m) && o._coversMinute(m)) return true;
    }
    return false;
  }

  return others.where(overlaps).toList();
}

/// All timings of a restaurant plus which items belong to which timing.
class MenuTimingData {
  MenuTimingData({
    required Iterable<MenuSession> sessions,
    required Map<String, Set<String>> itemSessions,
  }) : sessions = List.unmodifiable(
         [...sessions]..sort((a, b) {
           final byOrder = a.sortOrder.compareTo(b.sortOrder);
           return byOrder != 0
               ? byOrder
               : a.name.toLowerCase().compareTo(b.name.toLowerCase());
         }),
       ),
       itemSessions = Map.unmodifiable(itemSessions);

  /// Every timing, ordered by sort order (hidden ones included).
  final List<MenuSession> sessions;

  /// Item id → ids of the timings it is limited to. Missing = all day.
  final Map<String, Set<String>> itemSessions;

  static final MenuTimingData empty = MenuTimingData(
    sessions: const [],
    itemSessions: const {},
  );

  /// True when at least one visible timing exists. With none, the POS behaves
  /// exactly as before (no chip, no filtering, nothing recorded).
  bool get isConfigured => sessions.any((s) => s.isActive);

  /// The timings an item is limited to, ignoring hidden or deleted ones.
  Set<String> effectiveSessionIds(String itemId) {
    final linked = itemSessions[itemId];
    if (linked == null || linked.isEmpty) return const {};
    final visible = {
      for (final s in sessions)
        if (s.isActive) s.id,
    };
    return linked.where(visible.contains).toSet();
  }

  bool isAllDay(String itemId) => effectiveSessionIds(itemId).isEmpty;

  /// Timings running at [now], ordered by sort order.
  List<MenuSession> activeAt(DateTime now) => [
    for (final s in sessions)
      if (s.isActiveAt(now)) s,
  ];

  /// True when the item is limited to timings and none of them is running.
  /// Always uses the real clock — a manual menu switch doesn't change it.
  bool isOutOfTime(String itemId, DateTime now) {
    final own = effectiveSessionIds(itemId);
    if (own.isEmpty) return false;
    return !activeAt(now).any((s) => own.contains(s.id));
  }

  /// Whether the item is listed on the POS grid. [pickedSessionId] is a
  /// manual menu switch ("show the Night menu").
  bool visibleInGrid(String itemId, DateTime now, {String? pickedSessionId}) {
    final own = effectiveSessionIds(itemId);
    if (own.isEmpty) return true;
    if (pickedSessionId != null) return own.contains(pickedSessionId);
    return !isOutOfTime(itemId, now);
  }

  /// What to save on a sold line: the running timing (preferring one the item
  /// belongs to) and whether it was sold outside its own timing.
  ({String? sessionId, bool outOfTime}) stampFor(String itemId, DateTime now) {
    final active = activeAt(now);
    final own = effectiveSessionIds(itemId);
    MenuSession? match;
    for (final s in active) {
      if (own.contains(s.id)) {
        match = s;
        break;
      }
    }
    final session = match ?? (active.isEmpty ? null : active.first);
    return (
      sessionId: session?.id,
      outOfTime: own.isNotEmpty && match == null,
    );
  }
}
