import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:uuid/uuid.dart';

import '../core/backend/backend.dart';
import '../core/local/app_bootstrap.dart';
import '../core/local/local_db.dart';
import '../core/local/offline_sync_models.dart';
import '../core/services/cash_register_store.dart';
import '../models/cash_register.dart';
import '../models/models.dart';

/// Bills fetcher used by [CashRegisterNotifier]; overridden in tests.
final cashRegisterBillsFetcherProvider =
    Provider<
      Future<List<Bill>> Function(String companyId, DateTime from, DateTime to)
    >(
      (ref) => (companyId, from, to) async {
        if (AppBootstrap.isLocalMode) {
          final offlineDb = activeOfflineDb;
          final localDb = activeLocalDb;
          final sync = activeSyncEngine;
          const cols =
              'id, company_id, billed_by, table_session_id, cover_id, bill_number, '
              'bill_type, subtotal, discount_amount, discount_type, cgst_amount, '
              'sgst_amount, igst_amount, total_amount, payment_mode, payment_ref, status, '
              'bill_date, created_at, is_printed, printed_at, print_count, '
              'table_name, settlement_no';
          const sql =
              'SELECT $cols FROM bill_master WHERE company_id = :c '
              'AND bill_date >= :a AND bill_date <= :b ORDER BY bill_date DESC';
          List<Map<String, dynamic>> rows;
          final monitor = activeLocalServerMonitor;
          if (monitor != null && localDb != null) {
            await monitor.ensureConnected();
            try {
              rows = await localDb
                  .rows(sql, {'c': companyId, 'a': from, 'b': to})
                  .timeout(const Duration(seconds: 15));
              monitor.noteServerActivity();
            } on Object catch (e) {
              if (isOfflineError(e)) {
                monitor.markDisconnected(e.toString());
                throw LocalDbException(monitor.disconnectedMessage, cause: e);
              }
              rethrow;
            }
          } else {
            final useOffline = sync != null &&
                (sync.isOffline ||
                    (offlineDb != null &&
                        (sync.status.value.waitingCount > 0)));
            if (!useOffline && localDb != null) {
              try {
                rows = await localDb
                    .rows(sql, {'c': companyId, 'a': from, 'b': to})
                    .timeout(const Duration(seconds: 15));
              } on Object catch (e) {
                if (!isOfflineError(e) || offlineDb == null) rethrow;
                sync?.markOffline();
                rows = await offlineDb
                    .rows(sql, {'c': companyId, 'a': from, 'b': to})
                    .timeout(const Duration(seconds: 10));
              }
            } else if (offlineDb != null) {
              rows = await offlineDb
                  .rows(sql, {'c': companyId, 'a': from, 'b': to})
                  .timeout(const Duration(seconds: 10));
            } else {
              rows = await Backend.getBills(
                companyId,
                startDate: from,
                endDate: to,
              ).timeout(const Duration(seconds: 15));
            }
          }
          return [for (final r in rows) Bill.fromJson(r)];
        }
        final rows = await Backend.getBills(
          companyId,
          startDate: from,
          endDate: to,
        ).timeout(const Duration(seconds: 15));
        return [for (final r in rows) Bill.fromJson(r)];
      },
    );

class CashRegisterState {
  const CashRegisterState({
    this.sessions = const [],
    this.todayBills = const [],
    this.strictMode = false,
    this.isLoading = true,
    this.error,
  });

  final List<CashRegisterSession> sessions;
  final List<Bill> todayBills;
  final bool strictMode;
  final bool isLoading;
  final String? error;

  CashRegisterSession? get openSession {
    final now = DateTime.now();
    for (final s in sessions) {
      if (s.isOpen && isSameCalendarDay(s.openedAt.toLocal(), now)) return s;
    }
    return sessions.where((s) => s.isOpen).firstOrNull;
  }

  InitialOpeningSuggestion get initialSuggestion => resolveInitialOpening(
    sessions: sessions,
    todayBills: todayBills,
  );

  /// Live bill totals for today (or the active open session window).
  WindowBillTotals get liveTotals {
    final active = openSession;
    final now = DateTime.now();
    final dayStart = DateTime(now.year, now.month, now.day);
    final from = active == null
        ? dayStart
        : _effectiveSessionStart(active, sessions);
    return computeWindowBillTotals(todayBills, from: from);
  }

  /// Open session enriched with live POS/Table cash, UPI, and card totals.
  CashRegisterSession? get liveOpenSession {
    final active = openSession;
    if (active == null) return null;
    final totals = liveTotals;
    return active.copyWith(
      cashSales: totals.cashSales,
      upiSales: totals.upiSales,
      cardSales: totals.cardSales + totals.splitSales,
      billCount: totals.billCount,
    );
  }

  /// All sessions with the open session enriched with live totals for reports.
  List<CashRegisterSession> get reportSessions {
    final live = liveOpenSession;
    return [
      for (final s in sessions)
        if (live != null && s.id == live.id) live else s,
    ];
  }

  CashRegisterState copyWith({
    List<CashRegisterSession>? sessions,
    List<Bill>? todayBills,
    bool? strictMode,
    bool? isLoading,
    String? error,
    bool clearError = false,
  }) => CashRegisterState(
    sessions: sessions ?? this.sessions,
    todayBills: todayBills ?? this.todayBills,
    strictMode: strictMode ?? this.strictMode,
    isLoading: isLoading ?? this.isLoading,
    error: clearError ? null : (error ?? this.error),
  );
}

DateTime _effectiveSessionStart(
  CashRegisterSession session,
  List<CashRegisterSession> all,
) {
  final opened = session.openedAt.toLocal();
  final dayStart = DateTime(opened.year, opened.month, opened.day);
  final earlierSameDayClosed = all.any(
    (other) =>
        other.id != session.id &&
        other.isClosed &&
        isSameCalendarDay(other.openedAt.toLocal(), opened) &&
        other.openedAt.isBefore(session.openedAt),
  );
  // First shift of the day also catches bills made before opening (Case D).
  return earlierSameDayClosed ? opened : dayStart;
}

final cashRegisterProvider = StateNotifierProvider.family<
  CashRegisterNotifier,
  CashRegisterState,
  String
>((ref, companyId) => CashRegisterNotifier(ref, companyId));

class CashRegisterNotifier extends StateNotifier<CashRegisterState> {
  CashRegisterNotifier(this._ref, this.companyId)
    : super(const CashRegisterState()) {
    load();
  }

  final Ref _ref;
  final String companyId;
  static const _uuid = Uuid();

  Future<void> load() async {
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final saved = await CashRegisterStore.load(companyId);
      final bills = await _fetchRelevantBills(saved.sessions);
      if (!mounted) return;
      state = state.copyWith(
        sessions: saved.sessions,
        todayBills: bills,
        strictMode: saved.strictMode,
        isLoading: false,
      );
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(
        isLoading: false,
        error: e.toString(),
      );
    }
  }

  Future<void> refreshBills() async {
    try {
      final bills = await _fetchRelevantBills(state.sessions);
      if (!mounted) return;
      state = state.copyWith(todayBills: bills, clearError: true);
    } catch (_) {
      // Non-fatal: keep existing cached totals visible.
    }
  }

  Future<List<Bill>> _fetchRelevantBills(
    List<CashRegisterSession> sessions,
  ) async {
    final now = DateTime.now();
    var start = DateTime(now.year, now.month, now.day);
    final open = sessions.where((s) => s.isOpen).firstOrNull;
    if (open != null && open.openedAt.toLocal().isBefore(start)) {
      final d = open.openedAt.toLocal();
      start = DateTime(d.year, d.month, d.day);
    }
    try {
      final fetcher = _ref.read(cashRegisterBillsFetcherProvider);
      return await fetcher(companyId, start, now);
    } catch (_) {
      return const [];
    }
  }

  String _nextRegisterNo(List<CashRegisterSession> existing) {
    var maxNum = 0;
    for (final s in existing) {
      final match = RegExp(r'(\d+)$').firstMatch(s.registerNo);
      if (match != null) {
        final n = int.tryParse(match.group(1)!) ?? 0;
        if (n > maxNum) maxNum = n;
      }
    }
    final next = (maxNum + 1).toString().padLeft(3, '0');
    return 'REG-$next';
  }

  Future<void> _requireRemoteServerIfNeeded() async {
    final monitor = activeLocalServerMonitor;
    if (monitor != null) {
      await monitor.ensureConnected();
    }
  }

  Future<void> openRegister({
    required double openingFloat,
    required String shiftLabel,
    required Map<int, int> denoms,
    required String staffName,
    String? note,
  }) async {
    await _requireRemoteServerIfNeeded();
    final now = DateTime.now();
    final session = CashRegisterSession(
      id: _uuid.v4(),
      registerNo: _nextRegisterNo(state.sessions),
      companyId: companyId,
      shiftLabel: shiftLabel,
      status: RegisterSessionStatus.open,
      openingFloat: openingFloat,
      openedBy: staffName,
      openedAt: now,
      openingNote: note?.trim().isEmpty ?? true ? null : note!.trim(),
      openingDenoms: Map<int, int>.from(denoms),
    );
    final next = [session, ...state.sessions];
    state = state.copyWith(sessions: next, clearError: true);
    await CashRegisterStore.saveSessions(companyId, next);
    await refreshBills();
  }

  Future<void> addMovement({
    required CashMovementKind kind,
    required double amount,
    required String note,
    required String staffName,
  }) async {
    await _requireRemoteServerIfNeeded();
    final active = state.openSession;
    if (active == null || amount <= 0) return;

    final movement = CashMovement(
      id: _uuid.v4(),
      sessionId: active.id,
      kind: kind,
      amount: amount,
      note: note.trim().isEmpty ? kind.label : note.trim(),
      createdBy: staffName,
      createdAt: DateTime.now(),
    );

    final updated = active.copyWith(
      movements: [movement, ...active.movements],
    );
    final next = [
      for (final s in state.sessions)
        if (s.id == updated.id) updated else s,
    ];
    state = state.copyWith(sessions: next);
    await CashRegisterStore.saveSessions(companyId, next);
  }

  Future<CashRegisterSession?> closeRegister({
    required double actualCounted,
    required double retainedNext,
    required Map<int, int> denoms,
    required String staffName,
    String? note,
    String? targetSessionId,
  }) async {
    await _requireRemoteServerIfNeeded();
    final target = targetSessionId != null
        ? state.sessions.where((s) => s.id == targetSessionId).firstOrNull
        : state.liveOpenSession;
    if (target == null) return null;

    final now = DateTime.now();
    final day = target.openedAt.toLocal();
    final windowStart = target.id == state.openSession?.id
        ? _effectiveSessionStart(target, state.sessions)
        : DateTime(day.year, day.month, day.day);
    final windowEnd = isSameCalendarDay(day, now)
        ? now
        : DateTime(day.year, day.month, day.day, 23, 59, 59, 999);
    final totals = computeWindowBillTotals(
      state.todayBills,
      from: windowStart,
      to: windowEnd,
    );

    final closed = target.copyWith(
      status: RegisterSessionStatus.closed,
      closedBy: staffName,
      closedAt: now,
      actualClosing: actualCounted,
      retainedNext: retainedNext,
      closingDenoms: Map<int, int>.from(denoms),
      closingNote: note?.trim().isEmpty ?? true ? null : note!.trim(),
      cashSales: totals.cashSales,
      upiSales: totals.upiSales,
      cardSales: totals.cardSales + totals.splitSales,
      billCount: totals.billCount,
    );

    final next = [
      for (final s in state.sessions)
        if (s.id == closed.id) closed else s,
    ];
    state = state.copyWith(sessions: next);
    await CashRegisterStore.saveSessions(companyId, next);
    return closed;
  }

  Future<void> toggleStrictMode() async {
    await _requireRemoteServerIfNeeded();
    final nextMode = !state.strictMode;
    state = state.copyWith(strictMode: nextMode);
    await CashRegisterStore.saveStrictMode(companyId, nextMode);
  }
}
