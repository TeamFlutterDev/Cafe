import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:uuid/uuid.dart';

import '../core/backend/backend.dart';
import '../core/services/employee_hr_store.dart';
import '../models/cash_register.dart';
import '../models/employee_hr.dart';
import '../models/models.dart';
import 'cash_register_provider.dart';

class EmployeeHrState {
  const EmployeeHrState({
    this.employees = const [],
    this.attendanceByDate = const {},
    this.ledgerByEmployee = const {},
    this.activityLog = const [],
    this.cashVouchers = const [],
    this.settings = const HrPayrollSettings(),
    this.isLoading = true,
  });

  final List<EmployeeRecord> employees;
  final Map<String, Map<String, EmployeeAttendanceRecord>> attendanceByDate;
  final Map<String, List<EmployeeLedgerEntry>> ledgerByEmployee;
  final List<HrActivityItem> activityLog;
  final List<CashRegisterSyncVoucher> cashVouchers;
  final HrPayrollSettings settings;
  final bool isLoading;

  List<EmployeeRecord> get activeEmployees =>
      employees.where((e) => e.isActive).toList();

  EmployeeAttendanceRecord attendanceFor(String empId, String dateIso) {
    final byDate = attendanceByDate[dateIso];
    final existing = byDate?[empId];
    if (existing != null) return existing;
    final emp = employees.where((e) => e.id == empId).firstOrNull;
    if (emp != null &&
        emp.weeklyOff != 'None' &&
        _weekdayName(dateIso) == emp.weeklyOff) {
      return EmployeeAttendanceRecord(
        employeeId: empId,
        dateIso: dateIso,
        status: AttendanceStatus.weeklyOff,
        source: 'Auto Roster',
        note: 'Weekly Off (${emp.weeklyOff})',
      );
    }
    return EmployeeAttendanceRecord(
      employeeId: empId,
      dateIso: dateIso,
      status: AttendanceStatus.notIn,
    );
  }

  EmployeeRecord? employeeForUser(UserProfile user) {
    for (final e in employees) {
      if (e.linkedUserId == user.id) return e;
    }
    for (final e in employees) {
      if (e.name.trim().toLowerCase() == user.fullName.trim().toLowerCase()) {
        return e;
      }
    }
    return null;
  }

  List<EmployeeLedgerEntry> ledgerFor(String empId) =>
      ledgerByEmployee[empId] ?? const [];

  EmployeeHrSnapshot toSnapshot() => EmployeeHrSnapshot(
    employees: employees,
    attendanceByDate: attendanceByDate,
    ledgerByEmployee: ledgerByEmployee,
    activityLog: activityLog,
    cashVouchers: cashVouchers,
    settings: settings,
  );

  EmployeeHrState copyWith({
    List<EmployeeRecord>? employees,
    Map<String, Map<String, EmployeeAttendanceRecord>>? attendanceByDate,
    Map<String, List<EmployeeLedgerEntry>>? ledgerByEmployee,
    List<HrActivityItem>? activityLog,
    List<CashRegisterSyncVoucher>? cashVouchers,
    HrPayrollSettings? settings,
    bool? isLoading,
  }) => EmployeeHrState(
    employees: employees ?? this.employees,
    attendanceByDate: attendanceByDate ?? this.attendanceByDate,
    ledgerByEmployee: ledgerByEmployee ?? this.ledgerByEmployee,
    activityLog: activityLog ?? this.activityLog,
    cashVouchers: cashVouchers ?? this.cashVouchers,
    settings: settings ?? this.settings,
    isLoading: isLoading ?? this.isLoading,
  );
}

String _weekdayName(String dateIso) {
  final dt = DateTime.tryParse(dateIso);
  if (dt == null) return '';
  return switch (dt.weekday) {
    DateTime.monday => 'Monday',
    DateTime.tuesday => 'Tuesday',
    DateTime.wednesday => 'Wednesday',
    DateTime.thursday => 'Thursday',
    DateTime.friday => 'Friday',
    DateTime.saturday => 'Saturday',
    DateTime.sunday => 'Sunday',
    _ => '',
  };
}

final employeeHrProvider = StateNotifierProvider.family<
  EmployeeHrNotifier,
  EmployeeHrState,
  String
>((ref, companyId) => EmployeeHrNotifier(ref, companyId));

class EmployeeHrNotifier extends StateNotifier<EmployeeHrState> {
  EmployeeHrNotifier(this._ref, this.companyId) : super(const EmployeeHrState()) {
    unawaited(load());
  }

  final Ref _ref;
  final String companyId;
  static const _uuid = Uuid();

  static const _palette = [
    0xFFEA580C,
    0xFF2563EB,
    0xFF7C3AED,
    0xFF0D9488,
    0xFFD97706,
    0xFF16A34A,
    0xFFDC2626,
  ];

  Future<void> load() async {
    final stored = await EmployeeHrStore.load(companyId);
    if (!mounted) return;
    if (stored != null) {
      state = EmployeeHrState(
        employees: stored.employees,
        attendanceByDate: stored.attendanceByDate,
        ledgerByEmployee: stored.ledgerByEmployee,
        activityLog: stored.activityLog,
        cashVouchers: stored.cashVouchers,
        settings: stored.settings,
        isLoading: false,
      );
      return;
    }

    // First run for this company: auto-import any existing UserMaster users.
    final imported = await _importUsersAsEmployees(const []);
    if (!mounted) return;
    final initialLedger = <String, List<EmployeeLedgerEntry>>{
      for (final e in imported)
        e.id: [
          EmployeeLedgerEntry(
            id: _uuid.v4(),
            employeeId: e.id,
            dateIso: isoDateToday(),
            type: LedgerEntryType.opening,
            title: 'Employee Profile Linked',
            mode: '—',
          ),
        ],
    };
    state = EmployeeHrState(
      employees: imported,
      ledgerByEmployee: initialLedger,
      isLoading: false,
    );
    await _persist();
  }

  Future<List<EmployeeRecord>> _importUsersAsEmployees(
    List<EmployeeRecord> existing,
  ) async {
    try {
      final rawUsers = await Backend.getUsersForCompany(companyId);
      final existingUserIds = {
        for (final e in existing)
          if (e.linkedUserId != null) e.linkedUserId!,
      };
      final next = [...existing];
      var idx = next.length;
      for (final row in rawUsers) {
        final u = UserProfile.fromJson(row);
        if (!u.isActive || existingUserIds.contains(u.id)) continue;
        idx++;
        next.add(
          EmployeeRecord(
            id: 'emp_${u.id}',
            companyId: companyId,
            code: u.employeeCode.isNotEmpty
                ? u.employeeCode
                : 'EMP-${idx.toString().padLeft(3, '0')}',
            name: u.fullName,
            designation: _designationFromRole(u.role),
            department: _departmentFromRole(u.role),
            phone: u.phone ?? '',
            shift: 'General (09:00 – 18:00)',
            doj: isoDateToday(u.createdAt ?? DateTime.now()),
            salary: 15000,
            loginEnabled: true,
            linkedUserId: u.id,
            linkedUsername: u.username,
            accentHex: _palette[idx % _palette.length],
          ),
        );
      }
      return next;
    } catch (_) {
      return existing;
    }
  }

  static String _designationFromRole(String role) => switch (role.toLowerCase()) {
    'admin' => 'Store Admin',
    'manager' => 'Store Manager',
    'cashier' => 'Cashier',
    'waiter' => 'Waiter / Steward',
    'kitchen' => 'Kitchen Chef',
    _ => 'Staff',
  };

  static String _departmentFromRole(String role) => switch (role.toLowerCase()) {
    'admin' || 'manager' => 'Management',
    'cashier' => 'Cash Counter',
    'kitchen' => 'Kitchen',
    _ => 'Floor Service',
  };

  Future<void> _persist() =>
      EmployeeHrStore.save(companyId, state.toSnapshot());

  EmployeeRecord ensureLinkedEmployee(UserProfile user) {
    final found = state.employeeForUser(user);
    if (found != null) return found;
    final idx = state.employees.length + 1;
    final created = EmployeeRecord(
      id: 'emp_${user.id}',
      companyId: companyId,
      code: user.employeeCode.isNotEmpty
          ? user.employeeCode
          : 'EMP-${idx.toString().padLeft(3, '0')}',
      name: user.fullName,
      designation: _designationFromRole(user.role),
      department: _departmentFromRole(user.role),
      phone: user.phone ?? '',
      shift: 'General (09:00 – 18:00)',
      doj: isoDateToday(),
      salary: 15000,
      loginEnabled: true,
      linkedUserId: user.id,
      linkedUsername: user.username,
      accentHex: _palette[idx % _palette.length],
    );
    state = state.copyWith(
      employees: [...state.employees, created],
      ledgerByEmployee: {
        ...state.ledgerByEmployee,
        created.id: [
          EmployeeLedgerEntry(
            id: _uuid.v4(),
            employeeId: created.id,
            dateIso: isoDateToday(),
            type: LedgerEntryType.opening,
            title: 'Employee Profile Linked',
            mode: '—',
          ),
        ],
      },
    );
    unawaited(_persist());
    return created;
  }

  Future<int> syncFromUsers(String actorName) async {
    final before = state.employees.length;
    final merged = await _importUsersAsEmployees(state.employees);
    final added = merged.length - before;
    if (added <= 0) return 0;
    final nextLedger = {...state.ledgerByEmployee};
    for (final e in merged) {
      nextLedger.putIfAbsent(
        e.id,
        () => [
          EmployeeLedgerEntry(
            id: _uuid.v4(),
            employeeId: e.id,
            dateIso: isoDateToday(),
            type: LedgerEntryType.opening,
            title: 'Synced from User Master',
            mode: '—',
          ),
        ],
      );
    }
    state = state.copyWith(employees: merged, ledgerByEmployee: nextLedger);
    _appendActivity(
      HrActivityCategory.salary,
      actorName,
      'Synced $added user(s) from User Master',
      'Linked POS login accounts to Employee directory',
    );
    await _persist();
    return added;
  }

  void _appendActivity(
    HrActivityCategory category,
    String actor,
    String title,
    String detail, {
    String? dateIso,
  }) {
    final now = DateTime.now();
    final d = dateIso ?? isoDateToday(now);
    final item = HrActivityItem(
      id: _uuid.v4(),
      dateIso: d,
      timeLabel: '$d · ${formatClockTime(now)}',
      category: category,
      actor: actor,
      title: title,
      detail: detail,
    );
    state = state.copyWith(activityLog: [item, ...state.activityLog]);
  }

  Future<void> clockEmployee(
    String empId, {
    required bool checkIn,
    required String source,
    required String actorName,
    String note = '',
    String? dateIso,
  }) async {
    final emp = state.employees.where((e) => e.id == empId).firstOrNull;
    if (emp == null) return;
    final d = dateIso ?? isoDateToday();
    final current = state.attendanceFor(empId, d);
    final now = DateTime.now();
    final nowTime = formatClockTime(now);
    final sessions = [...current.sessions];

    late EmployeeAttendanceRecord updated;
    if (checkIn) {
      sessions.add(AttendanceSession(inTime: nowTime));
      final isSplit = sessions.length > 1;
      updated = current.copyWith(
        status: AttendanceStatus.checkedIn,
        checkIn: sessions.first.inTime,
        clearCheckOut: true,
        duration: isSplit ? '${sessions.length} shifts active' : 'Active',
        source: source,
        note: note.trim().isNotEmpty
            ? note.trim()
            : (isSplit ? 'Split shift #${sessions.length}' : current.note),
        sessions: sessions,
      );
      _appendActivity(
        HrActivityCategory.attendance,
        actorName,
        '${emp.name} Checked In${isSplit ? ' (Split Shift #${sessions.length})' : ''}',
        note.trim().isNotEmpty
            ? note.trim()
            : '${emp.designation} · Punched in at $nowTime ($source)',
        dateIso: d,
      );
    } else {
      if (sessions.isNotEmpty) {
        sessions[sessions.length - 1] =
            sessions.last.copyWith(outTime: nowTime);
      } else {
        sessions.add(
          AttendanceSession(
            inTime: current.checkIn ?? nowTime,
            outTime: nowTime,
          ),
        );
      }
      final durLabel = _computeDurationLabel(sessions);
      updated = current.copyWith(
        status: AttendanceStatus.checkedOut,
        checkIn: sessions.first.inTime,
        checkOut: nowTime,
        duration: durLabel,
        source: source,
        note: note.trim().isNotEmpty ? note.trim() : current.note,
        sessions: sessions,
      );

      // Update monthly present count if this is the first completed punch today.
      var nextEmployees = state.employees;
      if (current.sessions.length <= 1 && !current.isCheckedOut) {
        final nextSummary = EmployeeMonthSummary(
          present: emp.monthSummary.present + 1,
          half: emp.monthSummary.half,
          paidLeave: emp.monthSummary.paidLeave,
          weeklyOff: emp.monthSummary.weeklyOff,
          absent: emp.monthSummary.absent,
          late: emp.monthSummary.late,
          hours: emp.monthSummary.hours + 8,
          ot: emp.monthSummary.ot,
        );
        nextEmployees = [
          for (final item in state.employees)
            if (item.id == emp.id) item.copyWith(monthSummary: nextSummary) else item,
        ];
      }

      _appendActivity(
        HrActivityCategory.attendance,
        actorName,
        '${emp.name} Checked Out',
        'Session #${sessions.length} ended at $nowTime ($durLabel)',
        dateIso: d,
      );
      state = state.copyWith(employees: nextEmployees);
    }

    final nextByDate = {
      for (final e in state.attendanceByDate.entries) e.key: {...e.value},
    };
    nextByDate.putIfAbsent(d, () => {})[empId] = updated;
    state = state.copyWith(attendanceByDate: nextByDate);
    await _persist();
  }

  static String _computeDurationLabel(List<AttendanceSession> sessions) {
    if (sessions.isEmpty) return '—';
    final first = _parseTimeMinutes(sessions.first.inTime);
    final lastOut = sessions.last.outTime;
    final last = lastOut == null ? null : _parseTimeMinutes(lastOut);
    if (first == null || last == null) return '${sessions.length} session(s)';
    var diff = last - first;
    if (diff < 0) diff += 24 * 60;
    final h = diff ~/ 60;
    final m = diff % 60;
    return '${h}h ${m.toString().padLeft(2, '0')}m';
  }

  static int? _parseTimeMinutes(String s) {
    final m = RegExp(r'^(\d{1,2}):(\d{2})\s*(AM|PM)$', caseSensitive: false)
        .firstMatch(s.trim());
    if (m == null) return null;
    var h = int.tryParse(m.group(1)!) ?? 0;
    final min = int.tryParse(m.group(2)!) ?? 0;
    final ampm = m.group(3)!.toUpperCase();
    if (ampm == 'PM' && h != 12) h += 12;
    if (ampm == 'AM' && h == 12) h = 0;
    return h * 60 + min;
  }

  Future<void> editAttendance({
    required String empId,
    required String dateIso,
    required AttendanceStatus status,
    String? checkIn,
    String? checkOut,
    required String note,
    required String actorName,
  }) async {
    final emp = state.employees.where((e) => e.id == empId).firstOrNull;
    if (emp == null) return;
    final cleanIn = checkIn?.trim();
    final cleanOut = checkOut?.trim();
    final isOffOrAbsent = status == AttendanceStatus.weeklyOff ||
        status == AttendanceStatus.paidLeave ||
        status == AttendanceStatus.notIn;

    final sessions = isOffOrAbsent
        ? const <AttendanceSession>[]
        : [
            AttendanceSession(
              inTime: (cleanIn != null && cleanIn.isNotEmpty)
                  ? cleanIn
                  : '09:00 AM',
              outTime: status == AttendanceStatus.checkedOut
                  ? ((cleanOut != null && cleanOut.isNotEmpty)
                        ? cleanOut
                        : '06:00 PM')
                  : null,
            ),
          ];

    final updated = EmployeeAttendanceRecord(
      employeeId: empId,
      dateIso: dateIso,
      status: status,
      checkIn: sessions.isEmpty ? null : sessions.first.inTime,
      checkOut: sessions.isEmpty ? null : sessions.first.outTime,
      duration: sessions.isEmpty
          ? '—'
          : (status == AttendanceStatus.checkedOut
                ? _computeDurationLabel(sessions)
                : 'Active'),
      source: 'Admin Edit',
      note: note.trim().isEmpty ? 'Edited by Admin' : note.trim(),
      sessions: sessions,
    );

    final nextByDate = {
      for (final e in state.attendanceByDate.entries) e.key: {...e.value},
    };
    nextByDate.putIfAbsent(dateIso, () => {})[empId] = updated;
    state = state.copyWith(attendanceByDate: nextByDate);
    _appendActivity(
      HrActivityCategory.attendance,
      actorName,
      'Edited Attendance: ${emp.name}',
      '$dateIso → ${status.label} (${updated.checkIn ?? '—'} – ${updated.checkOut ?? '—'}) · ${updated.note}',
      dateIso: dateIso,
    );
    await _persist();
  }

  Future<void> upsertEmployee(
    EmployeeRecord emp, {
    required bool isNew,
    required String actorName,
  }) async {
    final next = [...state.employees];
    final nextLedger = {...state.ledgerByEmployee};
    if (isNew) {
      next.insert(0, emp);
      nextLedger[emp.id] = [
        EmployeeLedgerEntry(
          id: _uuid.v4(),
          employeeId: emp.id,
          dateIso: isoDateToday(),
          type: LedgerEntryType.opening,
          title: 'Employee Profile Created',
          mode: '—',
        ),
      ];
      _appendActivity(
        HrActivityCategory.salary,
        actorName,
        'New Employee Added: ${emp.name}',
        '${emp.code} · ${emp.designation} · ${formatSalaryRate(emp)}',
      );
    } else {
      final idx = next.indexWhere((e) => e.id == emp.id);
      final wasActive = idx >= 0 ? next[idx].isActive : true;
      if (idx >= 0) {
        next[idx] = emp;
      } else {
        next.insert(0, emp);
      }
      if (wasActive && !emp.isActive) {
        _appendActivity(
          HrActivityCategory.salary,
          actorName,
          'Marked Inactive / Relieved: ${emp.name}',
          'Left ${emp.leftDate ?? isoDateToday()} · Ledger & history preserved',
        );
      } else {
        _appendActivity(
          HrActivityCategory.salary,
          actorName,
          'Updated Employee Profile: ${emp.name}',
          '${emp.code} · Off: ${emp.weeklyOff} · Docs: ${emp.docsCount}/3',
        );
      }
    }
    state = state.copyWith(employees: next, ledgerByEmployee: nextLedger);
    await _persist();
  }

  Future<void> reviseSalary({
    required String empId,
    required EmployeePayType newType,
    required double newSalary,
    required String effectiveDate,
    required String reason,
    required String actorName,
  }) async {
    final idx = state.employees.indexWhere((e) => e.id == empId);
    if (idx < 0) return;
    final oldEmp = state.employees[idx];
    final oldLabel = formatSalaryRate(oldEmp);
    final updated = oldEmp.copyWith(payType: newType, salary: newSalary);
    final newLabel = formatSalaryRate(updated);
    final next = [...state.employees]..[idx] = updated;
    state = state.copyWith(employees: next);
    _appendActivity(
      HrActivityCategory.salary,
      actorName,
      'Salary Revised: ${updated.name}',
      '$oldLabel → $newLabel (Effective $effectiveDate) · ${reason.trim().isEmpty ? 'Rate revision' : reason.trim()}',
    );
    await _persist();
  }

  Future<({bool cashLogged, String? voucherId})> postLedgerEntry({
    required String empId,
    required LedgerEntryType type,
    required double amount,
    required String mode,
    required String dateIso,
    required String note,
    required String actorName,
  }) async {
    final emp = state.employees.where((e) => e.id == empId).firstOrNull;
    if (emp == null || amount <= 0) {
      return (cashLogged: false, voucherId: null);
    }

    final isCredit = type == LedgerEntryType.bonus;
    String? voucherId;
    var cashLogged = false;
    var nextVouchers = state.cashVouchers;

    if (!isCredit &&
        mode == 'Cash (Register)' &&
        state.settings.autoLogCashRegister) {
      voucherId = 'CR-${800 + state.cashVouchers.length + 1}';
      final kindLabel = type == LedgerEntryType.salaryPaid
          ? 'Salary (Cash Out)'
          : 'Advance (Cash Out)';
      nextVouchers = [
        CashRegisterSyncVoucher(
          id: voucherId,
          dateIso: dateIso,
          employeeName: emp.name,
          kind: kindLabel,
          amount: amount,
        ),
        ...state.cashVouchers,
      ];
      cashLogged = true;
      // Sync into active Cash Register session if one is open!
      try {
        await _ref.read(cashRegisterProvider(companyId).notifier).addMovement(
          kind: CashMovementKind.pettyOut,
          amount: amount,
          note: '$kindLabel · ${emp.name}: $note',
          staffName: actorName,
        );
      } catch (_) {
        // Cash register might have no open shift or remote monitor; HR ledger still records voucher.
      }
    }

    final entry = EmployeeLedgerEntry(
      id: _uuid.v4(),
      employeeId: empId,
      dateIso: dateIso,
      type: type,
      title: note.trim().isEmpty ? type.label : note.trim(),
      mode: mode,
      credit: isCredit ? amount : 0,
      debit: isCredit ? 0 : amount,
      cashVoucherRef: voucherId,
    );

    final nextLedger = {
      for (final e in state.ledgerByEmployee.entries) e.key: [...e.value],
    };
    nextLedger.putIfAbsent(empId, () => []).add(entry);

    state = state.copyWith(
      ledgerByEmployee: nextLedger,
      cashVouchers: nextVouchers,
    );
    _appendActivity(
      HrActivityCategory.ledger,
      actorName,
      '${type.label} ${formatRupees(amount)} → ${emp.name}',
      '${entry.title} ($mode)${voucherId != null ? ' · Cash Register #$voucherId' : ''}',
    );
    await _persist();
    return (cashLogged: cashLogged, voucherId: voucherId);
  }

  Future<void> updateSettings(
    HrPayrollSettings nextSettings, {
    required String changedLabel,
    required bool newValue,
    required String actorName,
  }) async {
    state = state.copyWith(settings: nextSettings);
    _appendActivity(
      HrActivityCategory.settings,
      actorName,
      '$changedLabel ${newValue ? 'ENABLED' : 'DISABLED'}',
      'Updated from HR & Payroll Controls',
    );
    await _persist();
  }
}
