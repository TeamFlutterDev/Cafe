import 'package:flutter/material.dart';

/// Monthly fixed pay vs daily wage rate.
enum EmployeePayType {
  monthly('monthly', 'Monthly'),
  daily('daily', 'Daily Wage');

  const EmployeePayType(this.wire, this.label);
  final String wire;
  final String label;

  static EmployeePayType fromWire(String? raw) =>
      raw == 'daily' ? EmployeePayType.daily : EmployeePayType.monthly;
}

/// Attendance status for a given employee on a given calendar day.
enum AttendanceStatus {
  notIn('not_in', 'Not In'),
  checkedIn('in', 'On Floor (In)'),
  checkedOut('out', 'Checked Out'),
  weeklyOff('weekly_off', 'Weekly Off'),
  paidLeave('paid_leave', 'Paid Leave');

  const AttendanceStatus(this.wire, this.label);
  final String wire;
  final String label;

  static AttendanceStatus fromWire(String? raw) => switch (raw) {
    'in' => AttendanceStatus.checkedIn,
    'out' => AttendanceStatus.checkedOut,
    'weekly_off' => AttendanceStatus.weeklyOff,
    'paid_leave' => AttendanceStatus.paidLeave,
    _ => AttendanceStatus.notIn,
  };
}

/// One punch-in / punch-out pair (supports split shifts / breaks).
class AttendanceSession {
  const AttendanceSession({
    required this.inTime,
    this.outTime,
  });

  final String inTime;
  final String? outTime;

  Map<String, dynamic> toJson() => {
    'in_time': inTime,
    'out_time': outTime,
  };

  factory AttendanceSession.fromJson(Map<String, dynamic> json) =>
      AttendanceSession(
        inTime: json['in_time'] as String? ?? '09:00 AM',
        outTime: json['out_time'] as String?,
      );

  AttendanceSession copyWith({String? inTime, String? outTime, bool clearOut = false}) =>
      AttendanceSession(
        inTime: inTime ?? this.inTime,
        outTime: clearOut ? null : (outTime ?? this.outTime),
      );
}

/// Daily attendance record for one employee on one ISO date (`yyyy-MM-dd`).
class EmployeeAttendanceRecord {
  const EmployeeAttendanceRecord({
    required this.employeeId,
    required this.dateIso,
    required this.status,
    this.checkIn,
    this.checkOut,
    this.duration = '—',
    this.source,
    this.note = '',
    this.sessions = const [],
  });

  final String employeeId;
  final String dateIso;
  final AttendanceStatus status;
  final String? checkIn;
  final String? checkOut;
  final String duration;
  final String? source;
  final String note;
  final List<AttendanceSession> sessions;

  bool get isCheckedIn => status == AttendanceStatus.checkedIn;
  bool get isCheckedOut => status == AttendanceStatus.checkedOut;
  bool get isLeaveOrOff =>
      status == AttendanceStatus.weeklyOff ||
      status == AttendanceStatus.paidLeave;

  Map<String, dynamic> toJson() => {
    'employee_id': employeeId,
    'date_iso': dateIso,
    'status': status.wire,
    'check_in': checkIn,
    'check_out': checkOut,
    'duration': duration,
    'source': source,
    'note': note,
    'sessions': [for (final s in sessions) s.toJson()],
  };

  factory EmployeeAttendanceRecord.fromJson(Map<String, dynamic> json) =>
      EmployeeAttendanceRecord(
        employeeId: json['employee_id'] as String? ?? '',
        dateIso: json['date_iso'] as String? ?? '',
        status: AttendanceStatus.fromWire(json['status'] as String?),
        checkIn: json['check_in'] as String?,
        checkOut: json['check_out'] as String?,
        duration: json['duration'] as String? ?? '—',
        source: json['source'] as String?,
        note: json['note'] as String? ?? '',
        sessions: [
          for (final item in (json['sessions'] as List? ?? const []))
            if (item is Map<String, dynamic>) AttendanceSession.fromJson(item),
        ],
      );

  EmployeeAttendanceRecord copyWith({
    AttendanceStatus? status,
    String? checkIn,
    bool clearCheckIn = false,
    String? checkOut,
    bool clearCheckOut = false,
    String? duration,
    String? source,
    String? note,
    List<AttendanceSession>? sessions,
  }) => EmployeeAttendanceRecord(
    employeeId: employeeId,
    dateIso: dateIso,
    status: status ?? this.status,
    checkIn: clearCheckIn ? null : (checkIn ?? this.checkIn),
    checkOut: clearCheckOut ? null : (checkOut ?? this.checkOut),
    duration: duration ?? this.duration,
    source: source ?? this.source,
    note: note ?? this.note,
    sessions: sessions ?? this.sessions,
  );
}

/// Monthly attendance summary counts for an employee.
class EmployeeMonthSummary {
  const EmployeeMonthSummary({
    this.present = 0,
    this.half = 0,
    this.paidLeave = 0,
    this.weeklyOff = 0,
    this.absent = 0,
    this.late = 0,
    this.hours = 0,
    this.ot = 0,
  });

  final int present;
  final int half;
  final int paidLeave;
  final int weeklyOff;
  final int absent;
  final int late;
  final double hours;
  final double ot;

  Map<String, dynamic> toJson() => {
    'present': present,
    'half': half,
    'paid_leave': paidLeave,
    'weekly_off': weeklyOff,
    'absent': absent,
    'late': late,
    'hours': hours,
    'ot': ot,
  };

  factory EmployeeMonthSummary.fromJson(Map<String, dynamic> json) =>
      EmployeeMonthSummary(
        present: (json['present'] as num?)?.toInt() ?? 0,
        half: (json['half'] as num?)?.toInt() ?? 0,
        paidLeave: (json['paid_leave'] as num?)?.toInt() ?? 0,
        weeklyOff: (json['weekly_off'] as num?)?.toInt() ?? 0,
        absent: (json['absent'] as num?)?.toInt() ?? 0,
        late: (json['late'] as num?)?.toInt() ?? 0,
        hours: (json['hours'] as num?)?.toDouble() ?? 0,
        ot: (json['ot'] as num?)?.toDouble() ?? 0,
      );
}

/// Full Employee HR, KYC, and Compensation record.
class EmployeeRecord {
  const EmployeeRecord({
    required this.id,
    required this.companyId,
    required this.code,
    required this.name,
    required this.designation,
    required this.department,
    required this.phone,
    required this.shift,
    this.weeklyOff = 'None',
    required this.doj,
    this.isActive = true,
    this.leftDate,
    this.aadhaar = 'PENDING',
    this.pan = 'PENDING',
    this.hasPhotoDoc = false,
    this.hasAadhaarDoc = false,
    this.hasPanDoc = false,
    this.bankOrUpi = 'Cash Payout',
    this.emergencyContact = '—',
    this.payType = EmployeePayType.monthly,
    required this.salary,
    this.pin = '1234',
    this.loginEnabled = false,
    this.linkedUserId,
    this.linkedUsername,
    this.accentHex = 0xFFEA580C,
    this.monthSummary = const EmployeeMonthSummary(),
  });

  final String id;
  final String companyId;
  final String code;
  final String name;
  final String designation;
  final String department;
  final String phone;
  final String shift;
  final String weeklyOff;
  final String doj;
  final bool isActive;
  final String? leftDate;
  final String aadhaar;
  final String pan;
  final bool hasPhotoDoc;
  final bool hasAadhaarDoc;
  final bool hasPanDoc;
  final String bankOrUpi;
  final String emergencyContact;
  final EmployeePayType payType;
  final double salary;
  final String pin;
  final bool loginEnabled;
  final String? linkedUserId;
  final String? linkedUsername;
  final int accentHex;
  final EmployeeMonthSummary monthSummary;

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return 'EM';
    if (parts.length == 1) return parts.first.substring(0, parts.first.length >= 2 ? 2 : 1).toUpperCase();
    return '${parts.first[0]}${parts[1][0]}'.toUpperCase();
  }

  int get docsCount =>
      (hasPhotoDoc ? 1 : 0) + (hasAadhaarDoc ? 1 : 0) + (hasPanDoc ? 1 : 0);

  bool get kycVerified =>
      aadhaar.isNotEmpty && aadhaar != 'PENDING' && pan.isNotEmpty && pan != 'PENDING';

  Color get accentColor => Color(accentHex);

  Map<String, dynamic> toJson() => {
    'id': id,
    'company_id': companyId,
    'code': code,
    'name': name,
    'designation': designation,
    'department': department,
    'phone': phone,
    'shift': shift,
    'weekly_off': weeklyOff,
    'doj': doj,
    'is_active': isActive,
    'left_date': leftDate,
    'aadhaar': aadhaar,
    'pan': pan,
    'has_photo_doc': hasPhotoDoc,
    'has_aadhaar_doc': hasAadhaarDoc,
    'has_pan_doc': hasPanDoc,
    'bank_or_upi': bankOrUpi,
    'emergency_contact': emergencyContact,
    'pay_type': payType.wire,
    'salary': salary,
    'pin': pin,
    'login_enabled': loginEnabled,
    'linked_user_id': linkedUserId,
    'linked_username': linkedUsername,
    'accent_hex': accentHex,
    'month_summary': monthSummary.toJson(),
  };

  factory EmployeeRecord.fromJson(Map<String, dynamic> json) => EmployeeRecord(
    id: json['id'] as String? ?? '',
    companyId: json['company_id'] as String? ?? '',
    code: json['code'] as String? ?? 'EMP-001',
    name: json['name'] as String? ?? '',
    designation: json['designation'] as String? ?? 'Staff',
    department: json['department'] as String? ?? 'Floor Service',
    phone: json['phone'] as String? ?? '',
    shift: json['shift'] as String? ?? 'General (09:00 – 18:00)',
    weeklyOff: json['weekly_off'] as String? ?? 'None',
    doj: json['doj'] as String? ?? '',
    isActive: json['is_active'] as bool? ?? true,
    leftDate: json['left_date'] as String?,
    aadhaar: json['aadhaar'] as String? ?? 'PENDING',
    pan: json['pan'] as String? ?? 'PENDING',
    hasPhotoDoc: json['has_photo_doc'] as bool? ?? false,
    hasAadhaarDoc: json['has_aadhaar_doc'] as bool? ?? false,
    hasPanDoc: json['has_pan_doc'] as bool? ?? false,
    bankOrUpi: json['bank_or_upi'] as String? ?? 'Cash Payout',
    emergencyContact: json['emergency_contact'] as String? ?? '—',
    payType: EmployeePayType.fromWire(json['pay_type'] as String?),
    salary: (json['salary'] as num?)?.toDouble() ?? 15000,
    pin: json['pin'] as String? ?? '1234',
    loginEnabled: json['login_enabled'] as bool? ?? false,
    linkedUserId: json['linked_user_id'] as String?,
    linkedUsername: json['linked_username'] as String?,
    accentHex: (json['accent_hex'] as num?)?.toInt() ?? 0xFFEA580C,
    monthSummary: json['month_summary'] is Map<String, dynamic>
        ? EmployeeMonthSummary.fromJson(json['month_summary'] as Map<String, dynamic>)
        : const EmployeeMonthSummary(),
  );

  EmployeeRecord copyWith({
    String? code,
    String? name,
    String? designation,
    String? department,
    String? phone,
    String? shift,
    String? weeklyOff,
    bool? isActive,
    String? leftDate,
    bool clearLeftDate = false,
    String? aadhaar,
    String? pan,
    bool? hasPhotoDoc,
    bool? hasAadhaarDoc,
    bool? hasPanDoc,
    String? bankOrUpi,
    String? emergencyContact,
    EmployeePayType? payType,
    double? salary,
    String? pin,
    bool? loginEnabled,
    String? linkedUserId,
    String? linkedUsername,
    int? accentHex,
    EmployeeMonthSummary? monthSummary,
  }) => EmployeeRecord(
    id: id,
    companyId: companyId,
    code: code ?? this.code,
    name: name ?? this.name,
    designation: designation ?? this.designation,
    department: department ?? this.department,
    phone: phone ?? this.phone,
    shift: shift ?? this.shift,
    weeklyOff: weeklyOff ?? this.weeklyOff,
    doj: doj,
    isActive: isActive ?? this.isActive,
    leftDate: clearLeftDate ? null : (leftDate ?? this.leftDate),
    aadhaar: aadhaar ?? this.aadhaar,
    pan: pan ?? this.pan,
    hasPhotoDoc: hasPhotoDoc ?? this.hasPhotoDoc,
    hasAadhaarDoc: hasAadhaarDoc ?? this.hasAadhaarDoc,
    hasPanDoc: hasPanDoc ?? this.hasPanDoc,
    bankOrUpi: bankOrUpi ?? this.bankOrUpi,
    emergencyContact: emergencyContact ?? this.emergencyContact,
    payType: payType ?? this.payType,
    salary: salary ?? this.salary,
    pin: pin ?? this.pin,
    loginEnabled: loginEnabled ?? this.loginEnabled,
    linkedUserId: linkedUserId ?? this.linkedUserId,
    linkedUsername: linkedUsername ?? this.linkedUsername,
    accentHex: accentHex ?? this.accentHex,
    monthSummary: monthSummary ?? this.monthSummary,
  );
}

enum LedgerEntryType {
  opening('opening', 'Opening'),
  accrual('accrual', 'Salary Earned'),
  advance('advance', 'Advance'),
  bonus('bonus', 'Bonus/OT'),
  deduction('deduction', 'Deduction'),
  salaryPaid('salary_paid', 'Salary Paid');

  const LedgerEntryType(this.wire, this.label);
  final String wire;
  final String label;

  static LedgerEntryType fromWire(String? raw) => switch (raw) {
    'accrual' => LedgerEntryType.accrual,
    'advance' => LedgerEntryType.advance,
    'bonus' => LedgerEntryType.bonus,
    'deduction' => LedgerEntryType.deduction,
    'salary_paid' => LedgerEntryType.salaryPaid,
    _ => LedgerEntryType.opening,
  };
}

class EmployeeLedgerEntry {
  const EmployeeLedgerEntry({
    required this.id,
    required this.employeeId,
    required this.dateIso,
    required this.type,
    required this.title,
    required this.mode,
    this.credit = 0,
    this.debit = 0,
    this.cashVoucherRef,
  });

  final String id;
  final String employeeId;
  final String dateIso;
  final LedgerEntryType type;
  final String title;
  final String mode;
  final double credit;
  final double debit;
  final String? cashVoucherRef;

  Map<String, dynamic> toJson() => {
    'id': id,
    'employee_id': employeeId,
    'date_iso': dateIso,
    'type': type.wire,
    'title': title,
    'mode': mode,
    'credit': credit,
    'debit': debit,
    'cash_voucher_ref': cashVoucherRef,
  };

  factory EmployeeLedgerEntry.fromJson(Map<String, dynamic> json) =>
      EmployeeLedgerEntry(
        id: json['id'] as String? ?? '',
        employeeId: json['employee_id'] as String? ?? '',
        dateIso: json['date_iso'] as String? ?? '',
        type: LedgerEntryType.fromWire(json['type'] as String?),
        title: json['title'] as String? ?? '',
        mode: json['mode'] as String? ?? '—',
        credit: (json['credit'] as num?)?.toDouble() ?? 0,
        debit: (json['debit'] as num?)?.toDouble() ?? 0,
        cashVoucherRef: json['cash_voucher_ref'] as String?,
      );
}

enum HrActivityCategory {
  salary('salary', 'Salary Revision'),
  attendance('attendance', 'Attendance'),
  ledger('ledger', 'Ledger / Cash'),
  settings('settings', 'Controls');

  const HrActivityCategory(this.wire, this.label);
  final String wire;
  final String label;

  static HrActivityCategory fromWire(String? raw) => switch (raw) {
    'salary' => HrActivityCategory.salary,
    'ledger' => HrActivityCategory.ledger,
    'settings' => HrActivityCategory.settings,
    _ => HrActivityCategory.attendance,
  };
}

class HrActivityItem {
  const HrActivityItem({
    required this.id,
    required this.dateIso,
    required this.timeLabel,
    required this.category,
    required this.actor,
    required this.title,
    required this.detail,
  });

  final String id;
  final String dateIso;
  final String timeLabel;
  final HrActivityCategory category;
  final String actor;
  final String title;
  final String detail;

  Map<String, dynamic> toJson() => {
    'id': id,
    'date_iso': dateIso,
    'time_label': timeLabel,
    'category': category.wire,
    'actor': actor,
    'title': title,
    'detail': detail,
  };

  factory HrActivityItem.fromJson(Map<String, dynamic> json) => HrActivityItem(
    id: json['id'] as String? ?? '',
    dateIso: json['date_iso'] as String? ?? '',
    timeLabel: json['time_label'] as String? ?? '',
    category: HrActivityCategory.fromWire(json['category'] as String?),
    actor: json['actor'] as String? ?? 'System',
    title: json['title'] as String? ?? '',
    detail: json['detail'] as String? ?? '',
  );
}

class CashRegisterSyncVoucher {
  const CashRegisterSyncVoucher({
    required this.id,
    required this.dateIso,
    required this.employeeName,
    required this.kind,
    required this.amount,
  });

  final String id;
  final String dateIso;
  final String employeeName;
  final String kind;
  final double amount;

  Map<String, dynamic> toJson() => {
    'id': id,
    'date_iso': dateIso,
    'employee_name': employeeName,
    'kind': kind,
    'amount': amount,
  };

  factory CashRegisterSyncVoucher.fromJson(Map<String, dynamic> json) =>
      CashRegisterSyncVoucher(
        id: json['id'] as String? ?? '',
        dateIso: json['date_iso'] as String? ?? '',
        employeeName: json['employee_name'] as String? ?? '',
        kind: json['kind'] as String? ?? 'Advance (Cash Out)',
        amount: (json['amount'] as num?)?.toDouble() ?? 0,
      );
}

class HrPayrollSettings {
  const HrPayrollSettings({
    this.autoAttendanceSalary = true,
    this.autoDeductAdvance = true,
    this.autoLogCashRegister = true,
    this.topBarKioskEnabled = true,
    this.staffCanViewLedger = false,
  });

  final bool autoAttendanceSalary;
  final bool autoDeductAdvance;
  final bool autoLogCashRegister;
  final bool topBarKioskEnabled;
  final bool staffCanViewLedger;

  Map<String, dynamic> toJson() => {
    'auto_attendance_salary': autoAttendanceSalary,
    'auto_deduct_advance': autoDeductAdvance,
    'auto_log_cash_register': autoLogCashRegister,
    'top_bar_kiosk_enabled': topBarKioskEnabled,
    'staff_can_view_ledger': staffCanViewLedger,
  };

  factory HrPayrollSettings.fromJson(Map<String, dynamic> json) =>
      HrPayrollSettings(
        autoAttendanceSalary: json['auto_attendance_salary'] as bool? ?? true,
        autoDeductAdvance: json['auto_deduct_advance'] as bool? ?? true,
        autoLogCashRegister: json['auto_log_cash_register'] as bool? ?? true,
        topBarKioskEnabled: json['top_bar_kiosk_enabled'] as bool? ?? true,
        staffCanViewLedger: json['staff_can_view_ledger'] as bool? ?? false,
      );

  HrPayrollSettings copyWith({
    bool? autoAttendanceSalary,
    bool? autoDeductAdvance,
    bool? autoLogCashRegister,
    bool? topBarKioskEnabled,
    bool? staffCanViewLedger,
  }) => HrPayrollSettings(
    autoAttendanceSalary: autoAttendanceSalary ?? this.autoAttendanceSalary,
    autoDeductAdvance: autoDeductAdvance ?? this.autoDeductAdvance,
    autoLogCashRegister: autoLogCashRegister ?? this.autoLogCashRegister,
    topBarKioskEnabled: topBarKioskEnabled ?? this.topBarKioskEnabled,
    staffCanViewLedger: staffCanViewLedger ?? this.staffCanViewLedger,
  );
}

class EmployeeLedgerStats {
  const EmployeeLedgerStats({
    required this.earnedSalary,
    required this.manualCredits,
    required this.credits,
    required this.advances,
    required this.advanceDeducted,
    required this.deductions,
    required this.paid,
    required this.netBalance,
  });

  final double earnedSalary;
  final double manualCredits;
  final double credits;
  final double advances;
  final double advanceDeducted;
  final double deductions;
  final double paid;
  final double netBalance;
}

/// Computes earned salary for the current month honoring [HrPayrollSettings].
double computeAttendanceEarned(
  EmployeeRecord emp,
  HrPayrollSettings settings, {
  int calendarDay = 16,
}) {
  if (!emp.isActive) return 0;
  final m = emp.monthSummary;
  final paidDays = m.present + (m.half * 0.5) + m.paidLeave + m.weeklyOff;
  if (!settings.autoAttendanceSalary) {
    return emp.payType == EmployeePayType.daily
        ? (emp.salary * calendarDay).roundToDouble()
        : emp.salary.roundToDouble();
  }
  if (emp.payType == EmployeePayType.daily) {
    return (emp.salary * (m.present + m.half * 0.5)).roundToDouble();
  }
  return ((emp.salary / 30.0) * paidDays).roundToDouble();
}

EmployeeLedgerStats computeEmployeeLedgerStats(
  EmployeeRecord emp,
  List<EmployeeLedgerEntry> entries,
  HrPayrollSettings settings,
) {
  double manualCredits = 0;
  double advances = 0;
  double deductions = 0;
  double paid = 0;

  for (final e in entries) {
    if (e.type != LedgerEntryType.accrual) {
      manualCredits += e.credit;
    }
    if (e.type == LedgerEntryType.advance) {
      advances += e.debit;
    } else if (e.type == LedgerEntryType.salaryPaid) {
      paid += e.debit;
    } else if (e.type == LedgerEntryType.deduction ||
        e.type == LedgerEntryType.opening) {
      deductions += e.debit;
    }
  }

  final earned = computeAttendanceEarned(emp, settings);
  final credits = earned + manualCredits;
  final advanceDeducted = settings.autoDeductAdvance ? advances : 0.0;
  final netBalance = credits - advanceDeducted - deductions - paid;

  return EmployeeLedgerStats(
    earnedSalary: earned,
    manualCredits: manualCredits,
    credits: credits,
    advances: advances,
    advanceDeducted: advanceDeducted,
    deductions: deductions,
    paid: paid,
    netBalance: netBalance,
  );
}

String formatSalaryRate(EmployeeRecord e) => e.payType == EmployeePayType.daily
    ? '${formatRupees(e.salary)}/day'
    : '${formatRupees(e.salary)}/mo';

String formatRupees(double amount) {
  final rounded = amount.round();
  final neg = rounded < 0;
  final abs = rounded.abs().toString();
  final buf = StringBuffer();
  if (abs.length <= 3) {
    buf.write(abs);
  } else {
    final last3 = abs.substring(abs.length - 3);
    var rest = abs.substring(0, abs.length - 3);
    final groups = <String>[];
    while (rest.length > 2) {
      groups.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) groups.insert(0, rest);
    buf.write('${groups.join(',')},$last3');
  }
  return '${neg ? '-' : ''}₹$buf';
}

String maskAadhaarNumber(String raw, {required bool masked}) {
  if (raw.trim().isEmpty || raw == 'PENDING') return raw.isEmpty ? '—' : raw;
  if (!masked) return raw;
  final clean = raw.replaceAll(RegExp(r'\s+'), '');
  if (clean.length < 4) return raw;
  return 'XXXX XXXX ${clean.substring(clean.length - 4)}';
}

String isoDateToday([DateTime? now]) {
  final d = now ?? DateTime.now();
  final y = d.year.toString().padLeft(4, '0');
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '$y-$m-$day';
}

String formatClockTime([DateTime? now]) {
  final d = now ?? DateTime.now();
  final h12 = d.hour == 0 ? 12 : (d.hour > 12 ? d.hour - 12 : d.hour);
  final min = d.minute.toString().padLeft(2, '0');
  final ampm = d.hour >= 12 ? 'PM' : 'AM';
  return '${h12.toString().padLeft(2, '0')}:$min $ampm';
}
