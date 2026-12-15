import 'dart:math' as math;

import 'models.dart';

/// Standard Indian Rupee denominations used in drawer counting.
const List<int> kInrDenominations = [500, 200, 100, 50, 20, 10, 1];

enum RegisterSessionStatus {
  open('open'),
  closed('closed');

  const RegisterSessionStatus(this.wire);
  final String wire;

  static RegisterSessionStatus fromWire(String? raw) =>
      raw == 'closed' ? RegisterSessionStatus.closed : RegisterSessionStatus.open;
}

enum CashMovementKind {
  cashIn('cash_in', 'Change Top-up'),
  pettyOut('petty_out', 'Petty Expense'),
  safeDrop('safe_drop', 'Safe Drop');

  const CashMovementKind(this.wire, this.label);
  final String wire;
  final String label;

  bool get isInflow => this == CashMovementKind.cashIn;

  static CashMovementKind fromWire(String? raw) => switch (raw) {
    'cash_in' => CashMovementKind.cashIn,
    'safe_drop' => CashMovementKind.safeDrop,
    _ => CashMovementKind.pettyOut,
  };
}

/// How the initial opening balance is resolved when opening a register.
enum InitialOpeningCase {
  dayOne,
  carryForward,
  unclosedPrevious,
  midDayRollout,
}

class CashMovement {
  const CashMovement({
    required this.id,
    required this.sessionId,
    required this.kind,
    required this.amount,
    required this.note,
    required this.createdBy,
    required this.createdAt,
  });

  final String id;
  final String sessionId;
  final CashMovementKind kind;
  final double amount;
  final String note;
  final String createdBy;
  final DateTime createdAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'session_id': sessionId,
    'kind': kind.wire,
    'amount': amount,
    'note': note,
    'created_by': createdBy,
    'created_at': createdAt.toIso8601String(),
  };

  factory CashMovement.fromJson(Map<String, dynamic> json) => CashMovement(
    id: json['id'] as String? ?? '',
    sessionId: json['session_id'] as String? ?? '',
    kind: CashMovementKind.fromWire(json['kind'] as String?),
    amount: (json['amount'] as num?)?.toDouble() ?? 0,
    note: json['note'] as String? ?? '',
    createdBy: json['created_by'] as String? ?? 'Staff',
    createdAt: DateTime.tryParse(json['created_at'] as String? ?? '') ??
        DateTime.now(),
  );
}

class WindowBillTotals {
  const WindowBillTotals({
    this.cashSales = 0,
    this.upiSales = 0,
    this.cardSales = 0,
    this.splitSales = 0,
    this.billCount = 0,
  });

  final double cashSales;
  final double upiSales;
  final double cardSales;
  final double splitSales;
  final int billCount;

  double get digitalSales => upiSales + cardSales + splitSales;
  double get totalSales => cashSales + digitalSales;
}

class CashRegisterSession {
  const CashRegisterSession({
    required this.id,
    required this.registerNo,
    required this.companyId,
    required this.shiftLabel,
    required this.status,
    required this.openingFloat,
    required this.openedBy,
    required this.openedAt,
    this.openingNote,
    this.openingDenoms = const {},
    this.closedBy,
    this.closedAt,
    this.actualClosing,
    this.retainedNext,
    this.closingNote,
    this.closingDenoms = const {},
    this.movements = const [],
    this.cashSales = 0,
    this.upiSales = 0,
    this.cardSales = 0,
    this.billCount = 0,
  });

  final String id;
  final String registerNo;
  final String companyId;
  final String shiftLabel;
  final RegisterSessionStatus status;
  final double openingFloat;
  final String openedBy;
  final DateTime openedAt;
  final String? openingNote;
  final Map<int, int> openingDenoms;

  final String? closedBy;
  final DateTime? closedAt;
  final double? actualClosing;
  final double? retainedNext;
  final String? closingNote;
  final Map<int, int> closingDenoms;

  final List<CashMovement> movements;
  final double cashSales;
  final double upiSales;
  final double cardSales;
  final int billCount;

  bool get isOpen => status == RegisterSessionStatus.open;
  bool get isClosed => status == RegisterSessionStatus.closed;

  double get totalCashIn => movements
      .where((m) => m.kind == CashMovementKind.cashIn)
      .fold(0.0, (s, m) => s + m.amount);

  double get totalPettyOut => movements
      .where((m) => m.kind == CashMovementKind.pettyOut)
      .fold(0.0, (s, m) => s + m.amount);

  double get totalSafeDrop => movements
      .where((m) => m.kind == CashMovementKind.safeDrop)
      .fold(0.0, (s, m) => s + m.amount);

  double get netMovements => totalCashIn - totalPettyOut - totalSafeDrop;

  double get expectedDrawerCash =>
      openingFloat + cashSales + totalCashIn - totalPettyOut - totalSafeDrop;

  double get digitalSales => upiSales + cardSales;
  double get totalSales => cashSales + digitalSales;

  double get variance =>
      actualClosing == null ? 0.0 : actualClosing! - expectedDrawerCash;

  double get handoverAmount => actualClosing == null
      ? 0.0
      : math.max(0.0, actualClosing! - (retainedNext ?? 0.0));

  bool get isVarianceZero => variance.abs() < 0.01;

  CashRegisterSession copyWith({
    String? id,
    String? registerNo,
    String? companyId,
    String? shiftLabel,
    RegisterSessionStatus? status,
    double? openingFloat,
    String? openedBy,
    DateTime? openedAt,
    String? openingNote,
    Map<int, int>? openingDenoms,
    String? closedBy,
    DateTime? closedAt,
    double? actualClosing,
    double? retainedNext,
    String? closingNote,
    Map<int, int>? closingDenoms,
    List<CashMovement>? movements,
    double? cashSales,
    double? upiSales,
    double? cardSales,
    int? billCount,
  }) => CashRegisterSession(
    id: id ?? this.id,
    registerNo: registerNo ?? this.registerNo,
    companyId: companyId ?? this.companyId,
    shiftLabel: shiftLabel ?? this.shiftLabel,
    status: status ?? this.status,
    openingFloat: openingFloat ?? this.openingFloat,
    openedBy: openedBy ?? this.openedBy,
    openedAt: openedAt ?? this.openedAt,
    openingNote: openingNote ?? this.openingNote,
    openingDenoms: openingDenoms ?? this.openingDenoms,
    closedBy: closedBy ?? this.closedBy,
    closedAt: closedAt ?? this.closedAt,
    actualClosing: actualClosing ?? this.actualClosing,
    retainedNext: retainedNext ?? this.retainedNext,
    closingNote: closingNote ?? this.closingNote,
    closingDenoms: closingDenoms ?? this.closingDenoms,
    movements: movements ?? this.movements,
    cashSales: cashSales ?? this.cashSales,
    upiSales: upiSales ?? this.upiSales,
    cardSales: cardSales ?? this.cardSales,
    billCount: billCount ?? this.billCount,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'register_no': registerNo,
    'company_id': companyId,
    'shift_label': shiftLabel,
    'status': status.wire,
    'opening_float': openingFloat,
    'opened_by': openedBy,
    'opened_at': openedAt.toIso8601String(),
    'opening_note': openingNote,
    'opening_denoms': {
      for (final e in openingDenoms.entries) e.key.toString(): e.value,
    },
    'closed_by': closedBy,
    'closed_at': closedAt?.toIso8601String(),
    'actual_closing': actualClosing,
    'retained_next': retainedNext,
    'closing_note': closingNote,
    'closing_denoms': {
      for (final e in closingDenoms.entries) e.key.toString(): e.value,
    },
    'movements': [for (final m in movements) m.toJson()],
    'cash_sales': cashSales,
    'upi_sales': upiSales,
    'card_sales': cardSales,
    'bill_count': billCount,
  };

  factory CashRegisterSession.fromJson(Map<String, dynamic> json) {
    Map<int, int> parseDenoms(Object? raw) {
      if (raw is! Map) return const {};
      final out = <int, int>{};
      for (final e in raw.entries) {
        final k = int.tryParse('${e.key}');
        final v = (e.value as num?)?.toInt();
        if (k != null && v != null && v > 0) out[k] = v;
      }
      return out;
    }

    return CashRegisterSession(
      id: json['id'] as String? ?? '',
      registerNo: json['register_no'] as String? ?? 'REG-001',
      companyId: json['company_id'] as String? ?? '',
      shiftLabel: json['shift_label'] as String? ?? 'Full Day • Main Counter',
      status: RegisterSessionStatus.fromWire(json['status'] as String?),
      openingFloat: (json['opening_float'] as num?)?.toDouble() ?? 0,
      openedBy: json['opened_by'] as String? ?? 'Staff',
      openedAt: DateTime.tryParse(json['opened_at'] as String? ?? '') ??
          DateTime.now(),
      openingNote: json['opening_note'] as String?,
      openingDenoms: parseDenoms(json['opening_denoms']),
      closedBy: json['closed_by'] as String?,
      closedAt: json['closed_at'] != null
          ? DateTime.tryParse(json['closed_at'] as String)
          : null,
      actualClosing: (json['actual_closing'] as num?)?.toDouble(),
      retainedNext: (json['retained_next'] as num?)?.toDouble(),
      closingNote: json['closing_note'] as String?,
      closingDenoms: parseDenoms(json['closing_denoms']),
      movements: [
        for (final m in (json['movements'] as List? ?? const []))
          if (m is Map<String, dynamic>) CashMovement.fromJson(m),
      ],
      cashSales: (json['cash_sales'] as num?)?.toDouble() ?? 0,
      upiSales: (json['upi_sales'] as num?)?.toDouble() ?? 0,
      cardSales: (json['card_sales'] as num?)?.toDouble() ?? 0,
      billCount: (json['bill_count'] as num?)?.toInt() ?? 0,
    );
  }
}

class InitialOpeningSuggestion {
  const InitialOpeningSuggestion({
    required this.caseKind,
    required this.suggestedAmount,
    this.previousClosed,
    this.staleOpen,
    this.existingTodayCash = 0,
    this.existingTodayBills = 0,
  });

  final InitialOpeningCase caseKind;
  final double suggestedAmount;
  final CashRegisterSession? previousClosed;
  final CashRegisterSession? staleOpen;
  final double existingTodayCash;
  final int existingTodayBills;
}

/// Computes total INR cash value from a denomination count map.
double sumDenominationCounts(Map<int, int> counts) {
  var total = 0.0;
  for (final e in counts.entries) {
    if (e.value > 0) total += e.key * e.value;
  }
  return total;
}

/// Greedy breakdown of [amount] into Indian Rupee denominations for "Match Expected".
Map<int, int> breakdownToDenominations(double amount) {
  var rem = amount.round();
  if (rem <= 0) return const {};
  final out = <int, int>{};
  for (final d in kInrDenominations) {
    final count = rem ~/ d;
    if (count > 0) {
      out[d] = count;
      rem -= count * d;
    }
  }
  return out;
}

/// Aggregates valid (non-cancelled, non-open) bills inside `[from, to]` by payment mode.
WindowBillTotals computeWindowBillTotals(
  Iterable<Bill> bills, {
  required DateTime from,
  DateTime? to,
}) {
  var cash = 0.0;
  var upi = 0.0;
  var card = 0.0;
  var split = 0.0;
  var count = 0;

  for (final b in bills) {
    if (b.isCancelled) continue;
    if (b.status.toLowerCase() == 'open') continue;
    final at = b.createdAt?.toLocal();
    if (at != null) {
      if (at.isBefore(from)) continue;
      if (to != null && at.isAfter(to)) continue;
    }
    count++;
    for (final e in b.amountsByMode.entries) {
      switch (e.key) {
        case 'cash':
          cash += e.value;
        case 'upi':
          upi += e.value;
        case 'card':
          card += e.value;
        default:
          split += e.value;
      }
    }
  }

  return WindowBillTotals(
    cashSales: cash,
    upiSales: upi,
    cardSales: card,
    splitSales: split,
    billCount: count,
  );
}

bool isSameCalendarDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// Determines how the initial opening balance should be pre-filled for [now].
InitialOpeningSuggestion resolveInitialOpening({
  required List<CashRegisterSession> sessions,
  required Iterable<Bill> todayBills,
  DateTime? now,
}) {
  final current = now ?? DateTime.now();
  final todayStart = DateTime(current.year, current.month, current.day);
  final todayTotals = computeWindowBillTotals(todayBills, from: todayStart);

  final sorted = [...sessions]
    ..sort((a, b) => b.openedAt.compareTo(a.openedAt));

  final staleOpen = sorted
      .where((s) => s.isOpen && !isSameCalendarDay(s.openedAt.toLocal(), current))
      .firstOrNull;
  if (staleOpen != null) {
    return InitialOpeningSuggestion(
      caseKind: InitialOpeningCase.unclosedPrevious,
      suggestedAmount: staleOpen.retainedNext ?? staleOpen.openingFloat,
      staleOpen: staleOpen,
      existingTodayCash: todayTotals.cashSales,
      existingTodayBills: todayTotals.billCount,
    );
  }

  final lastClosed = sorted.where((s) => s.isClosed).firstOrNull;
  if (lastClosed != null) {
    return InitialOpeningSuggestion(
      caseKind: InitialOpeningCase.carryForward,
      suggestedAmount: lastClosed.retainedNext ?? 0,
      previousClosed: lastClosed,
      existingTodayCash: todayTotals.cashSales,
      existingTodayBills: todayTotals.billCount,
    );
  }

  if (todayTotals.billCount > 0) {
    return InitialOpeningSuggestion(
      caseKind: InitialOpeningCase.midDayRollout,
      suggestedAmount: 0,
      existingTodayCash: todayTotals.cashSales,
      existingTodayBills: todayTotals.billCount,
    );
  }

  return const InitialOpeningSuggestion(
    caseKind: InitialOpeningCase.dayOne,
    suggestedAmount: 2500,
  );
}
