import 'menu_timing.dart';

/// A per-session, per-day closure of a menu item (e.g., Biryani sold out for
/// today's Afternoon session only).
///
/// Closures never mutate `item_master.is_active`; once the session ends or the
/// next business day starts, the item is automatically open again.
class SessionItemClosure {
  const SessionItemClosure({
    required this.id,
    required this.companyId,
    required this.itemId,
    required this.menuSessionId,
    required this.businessDate,
    this.isClosed = true,
    this.reason,
    this.closedBy,
    this.closedByName,
    required this.closedAt,
    this.reopenedAt,
    this.reopenedByName,
    this.updatedAt,
  });

  final String id;
  final String companyId;
  final String itemId;
  final String menuSessionId;

  /// Local calendar date `YYYY-MM-DD` (or the start date for overnight sessions).
  final String businessDate;
  final bool isClosed;
  final String? reason;
  final String? closedBy;
  final String? closedByName;
  final DateTime closedAt;
  final DateTime? reopenedAt;
  final String? reopenedByName;
  final DateTime? updatedAt;

  static bool _asBool(Object? v, {bool fallback = false}) {
    if (v is bool) return v;
    if (v is num) return v != 0;
    if (v is String) {
      final s = v.trim().toLowerCase();
      if (s == '1' || s == 'true' || s == 'yes') return true;
      if (s == '0' || s == 'false' || s == 'no') return false;
    }
    return fallback;
  }

  static DateTime _parseTime(Object? v, [DateTime? fallback]) {
    if (v is DateTime) return v;
    if (v is String && v.trim().isNotEmpty) {
      return DateTime.tryParse(v) ?? fallback ?? DateTime.now();
    }
    return fallback ?? DateTime.now();
  }

  static DateTime? _parseOptTime(Object? v) {
    if (v == null) return null;
    if (v is DateTime) return v;
    if (v is String && v.trim().isNotEmpty) return DateTime.tryParse(v);
    return null;
  }

  factory SessionItemClosure.fromJson(Map<String, dynamic> json) =>
      SessionItemClosure(
        id: json['id'] as String,
        companyId: json['company_id'] as String,
        itemId: json['item_id'] as String,
        menuSessionId: json['menu_session_id'] as String,
        businessDate: (json['business_date'] ?? '').toString().substring(
          0,
          (json['business_date'] ?? '').toString().length >= 10
              ? 10
              : (json['business_date'] ?? '').toString().length,
        ),
        isClosed: _asBool(json['is_closed'], fallback: true),
        reason: json['reason'] as String?,
        closedBy: json['closed_by'] as String?,
        closedByName: json['closed_by_name'] as String?,
        closedAt: _parseTime(json['closed_at']),
        reopenedAt: _parseOptTime(json['reopened_at']),
        reopenedByName: json['reopened_by_name'] as String?,
        updatedAt: _parseOptTime(json['updated_at']),
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'company_id': companyId,
    'item_id': itemId,
    'menu_session_id': menuSessionId,
    'business_date': businessDate,
    'is_closed': isClosed,
    'reason': reason,
    'closed_by': closedBy,
    'closed_by_name': closedByName,
    'closed_at': closedAt.toUtc().toIso8601String(),
    'reopened_at': reopenedAt?.toUtc().toIso8601String(),
    'reopened_by_name': reopenedByName,
    'updated_at': (updatedAt ?? DateTime.now()).toUtc().toIso8601String(),
  };

  SessionItemClosure copyWith({
    bool? isClosed,
    String? reason,
    String? closedBy,
    String? closedByName,
    DateTime? closedAt,
    DateTime? reopenedAt,
    bool clearReopenedAt = false,
    String? reopenedByName,
    bool clearReopenedByName = false,
    DateTime? updatedAt,
  }) => SessionItemClosure(
    id: id,
    companyId: companyId,
    itemId: itemId,
    menuSessionId: menuSessionId,
    businessDate: businessDate,
    isClosed: isClosed ?? this.isClosed,
    reason: reason ?? this.reason,
    closedBy: closedBy ?? this.closedBy,
    closedByName: closedByName ?? this.closedByName,
    closedAt: closedAt ?? this.closedAt,
    reopenedAt: clearReopenedAt ? null : (reopenedAt ?? this.reopenedAt),
    reopenedByName: clearReopenedByName
        ? null
        : (reopenedByName ?? this.reopenedByName),
    updatedAt: updatedAt ?? this.updatedAt,
  );
}

/// Formats local calendar date as `YYYY-MM-DD`.
String formatBusinessDate(DateTime d) {
  final local = d.isUtc ? d.toLocal() : d;
  final y = local.year.toString().padLeft(4, '0');
  final m = local.month.toString().padLeft(2, '0');
  final day = local.day.toString().padLeft(2, '0');
  return '$y-$m-$day';
}

/// Resolves the business date for [session] at [now].
///
/// For overnight sessions (e.g. 22:00 - 02:00), times after midnight belong to
/// the day the session started on, matching [MenuSession.isActiveAt].
String sessionBusinessDate(MenuSession session, DateTime now) {
  final local = now.isUtc ? now.toLocal() : now;
  final minute = local.hour * 60 + local.minute;
  if (session.crossesMidnight && minute < session.endMinute) {
    return formatBusinessDate(local.subtract(const Duration(days: 1)));
  }
  return formatBusinessDate(local);
}

/// Fast read-only lookup for whether an item is closed in the active or
/// manually-picked timing session.
class SessionClosureIndex {
  SessionClosureIndex({
    required this.closures,
    required this.timing,
    required this.now,
    this.pickedSessionId,
  }) : _activeByKey = {
         for (final c in closures)
           if (c.isClosed)
             '${c.itemId}|${c.menuSessionId}|${c.businessDate}': c,
       };

  static final SessionClosureIndex empty = SessionClosureIndex(
    closures: const [],
    timing: MenuTimingData.empty,
    now: DateTime(2026),
  );

  final List<SessionItemClosure> closures;
  final MenuTimingData timing;
  final DateTime now;
  final String? pickedSessionId;
  final Map<String, SessionItemClosure> _activeByKey;

  /// Sessions checked for closure on POS / Order grids right now.
  ///
  /// When a cashier manually switches to a specific session (e.g. Dinner),
  /// only that session's closures apply so they can preview/verify Dinner
  /// availability independently of Afternoon closures. In Auto or All mode,
  /// currently running sessions on the clock apply.
  List<MenuSession> targetSessions({bool ignorePickedSession = false}) {
    if (!timing.isConfigured) return const [];
    if (!ignorePickedSession &&
        pickedSessionId != null &&
        pickedSessionId != '__ALL__') {
      final picked = timing.sessions
          .where((s) => s.id == pickedSessionId && s.isActive)
          .firstOrNull;
      if (picked != null) return [picked];
    }
    return timing.activeAt(now);
  }

  /// Active closure for [itemId] in the current/picked session, or null if open.
  SessionItemClosure? closureForItem(
    String itemId, {
    bool ignorePickedSession = false,
  }) {
    for (final s in targetSessions(ignorePickedSession: ignorePickedSession)) {
      final date = sessionBusinessDate(s, now);
      final hit = _activeByKey['$itemId|${s.id}|$date'];
      if (hit != null) return hit;
    }
    return null;
  }

  bool isItemClosed(String itemId, {bool ignorePickedSession = false}) =>
      closureForItem(itemId, ignorePickedSession: ignorePickedSession) != null;

  /// Human-readable session name for the active closure of [itemId].
  String? closedSessionNameFor(
    String itemId, {
    bool ignorePickedSession = false,
  }) {
    final c = closureForItem(itemId, ignorePickedSession: ignorePickedSession);
    if (c == null) return null;
    return timing.sessions
        .where((s) => s.id == c.menuSessionId)
        .firstOrNull
        ?.name;
  }

  /// Active closure for [itemId] in a specific [session] on its business date.
  SessionItemClosure? closureForItemInSession(
    String itemId,
    MenuSession session,
  ) {
    final date = sessionBusinessDate(session, now);
    return _activeByKey['$itemId|${session.id}|$date'];
  }

  /// Active closures in [session] on its business date.
  List<SessionItemClosure> activeClosuresForSession(MenuSession session) {
    final date = sessionBusinessDate(session, now);
    return [
      for (final c in closures)
        if (c.isClosed &&
            c.menuSessionId == session.id &&
            c.businessDate == date)
          c,
    ];
  }

  /// Total distinct closed items across currently active clock sessions.
  int get liveClosedCount {
    final ids = <String>{};
    for (final s in timing.activeAt(now)) {
      final date = sessionBusinessDate(s, now);
      for (final c in closures) {
        if (c.isClosed && c.menuSessionId == s.id && c.businessDate == date) {
          ids.add(c.itemId);
        }
      }
    }
    return ids.length;
  }
}
