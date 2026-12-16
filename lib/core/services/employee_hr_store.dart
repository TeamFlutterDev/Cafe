import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../models/employee_hr.dart';

/// Persists Employee Master, Attendance, Passbook Ledger, Activity Log,
/// Cash Register sync vouchers, and HR/Payroll Enable/Disable settings per
/// company in [SharedPreferences] so it works identically in online, local,
/// and offline modes.
class EmployeeHrSnapshot {
  const EmployeeHrSnapshot({
    this.employees = const [],
    this.attendanceByDate = const {},
    this.ledgerByEmployee = const {},
    this.activityLog = const [],
    this.cashVouchers = const [],
    this.settings = const HrPayrollSettings(),
  });

  final List<EmployeeRecord> employees;
  final Map<String, Map<String, EmployeeAttendanceRecord>> attendanceByDate;
  final Map<String, List<EmployeeLedgerEntry>> ledgerByEmployee;
  final List<HrActivityItem> activityLog;
  final List<CashRegisterSyncVoucher> cashVouchers;
  final HrPayrollSettings settings;

  Map<String, dynamic> toJson() => {
    'employees': [for (final e in employees) e.toJson()],
    'attendance_by_date': {
      for (final dateEntry in attendanceByDate.entries)
        dateEntry.key: {
          for (final empEntry in dateEntry.value.entries)
            empEntry.key: empEntry.value.toJson(),
        },
    },
    'ledger_by_employee': {
      for (final entry in ledgerByEmployee.entries)
        entry.key: [for (final row in entry.value) row.toJson()],
    },
    'activity_log': [for (final a in activityLog) a.toJson()],
    'cash_vouchers': [for (final v in cashVouchers) v.toJson()],
    'settings': settings.toJson(),
  };

  factory EmployeeHrSnapshot.fromJson(Map<String, dynamic> json) {
    final attRaw = json['attendance_by_date'];
    final attendance = <String, Map<String, EmployeeAttendanceRecord>>{};
    if (attRaw is Map) {
      for (final d in attRaw.entries) {
        if (d.value is Map) {
          final byEmp = <String, EmployeeAttendanceRecord>{};
          for (final e in (d.value as Map).entries) {
            if (e.value is Map<String, dynamic>) {
              byEmp['${e.key}'] = EmployeeAttendanceRecord.fromJson(
                e.value as Map<String, dynamic>,
              );
            }
          }
          attendance['${d.key}'] = byEmp;
        }
      }
    }

    final ledRaw = json['ledger_by_employee'];
    final ledger = <String, List<EmployeeLedgerEntry>>{};
    if (ledRaw is Map) {
      for (final entry in ledRaw.entries) {
        if (entry.value is List) {
          ledger['${entry.key}'] = [
            for (final item in (entry.value as List))
              if (item is Map<String, dynamic>)
                EmployeeLedgerEntry.fromJson(item),
          ];
        }
      }
    }

    return EmployeeHrSnapshot(
      employees: [
        for (final item in (json['employees'] as List? ?? const []))
          if (item is Map<String, dynamic>) EmployeeRecord.fromJson(item),
      ],
      attendanceByDate: attendance,
      ledgerByEmployee: ledger,
      activityLog: [
        for (final item in (json['activity_log'] as List? ?? const []))
          if (item is Map<String, dynamic>) HrActivityItem.fromJson(item),
      ],
      cashVouchers: [
        for (final item in (json['cash_vouchers'] as List? ?? const []))
          if (item is Map<String, dynamic>)
            CashRegisterSyncVoucher.fromJson(item),
      ],
      settings: json['settings'] is Map<String, dynamic>
          ? HrPayrollSettings.fromJson(json['settings'] as Map<String, dynamic>)
          : const HrPayrollSettings(),
    );
  }
}

class EmployeeHrStore {
  EmployeeHrStore._();

  static String _key(String companyId) => 'employee_hr_v1_$companyId';

  static Future<EmployeeHrSnapshot?> load(String companyId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key(companyId));
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return EmployeeHrSnapshot.fromJson(decoded);
      }
    } catch (_) {}
    return null;
  }

  static Future<void> save(
    String companyId,
    EmployeeHrSnapshot snapshot,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key(companyId), jsonEncode(snapshot.toJson()));
  }
}
