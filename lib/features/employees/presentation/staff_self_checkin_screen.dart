import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/widgets/shell_menu_button.dart';
import '../../../models/employee_hr.dart';
import '../../../models/models.dart';
import '../../../providers/employee_hr_provider.dart';
import '../widgets/employee_hr_theme.dart';

/// Employee Self-Login screen:
/// Shows ONLY their 1-tap Check-In / Check-Out hero card and Today's Shift
/// Session (no past multi-day table, no Late marks, and no Salary Ledger
/// unless Admin explicitly enables `staffCanViewLedger`).
class StaffSelfCheckInScreen extends ConsumerWidget {
  const StaffSelfCheckInScreen({super.key, required this.user});

  final UserProfile user;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = HrPalette.of(context);
    final hr = ref.watch(employeeHrProvider(user.companyId));
    final today = isoDateToday();
    final emp = hr.employeeForUser(user);
    final rec = emp == null
        ? EmployeeAttendanceRecord(
            employeeId: user.id,
            dateIso: today,
            status: AttendanceStatus.notIn,
          )
        : hr.attendanceFor(emp.id, today);
    final isIn = rec.isCheckedIn;
    final showLedger = hr.settings.staffCanViewLedger && emp != null;
    final entries = emp == null
        ? const <EmployeeLedgerEntry>[]
        : hr.ledgerFor(emp.id).where((e) => e.type != LedgerEntryType.accrual).toList();
    final stats = emp == null
        ? null
        : computeEmployeeLedgerStats(emp, entries, hr.settings);

    final isMobile = MediaQuery.sizeOf(context).width < 640;

    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.all(isMobile ? 14 : 22),
          children: [
            Row(
              children: [
                ShellMenuButton(color: p.ink),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        showLedger
                            ? 'My Check-In & Personal Ledger'
                            : 'Employee Check-In / Check-Out',
                        style: hrHeadingStyle(p, size: isMobile ? 18 : 22),
                      ),
                      Text(
                        showLedger
                            ? 'Personal attendance + read-only passbook enabled by Admin'
                            : 'Staff login shows Today’s Check-In / Check-Out only',
                        style: GoogleFonts.inter(fontSize: 12, color: p.mute),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            // Hero Check-In / Check-Out Card
            Container(
              padding: EdgeInsets.all(isMobile ? 16 : 20),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [p.card, p.brandSoft],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: p.line),
              ),
              child: isMobile
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _HeroIdentity(user: user, emp: emp, rec: rec),
                        const SizedBox(height: 16),
                        _HeroClockButton(
                          isIn: isIn,
                          isOut: rec.isCheckedOut,
                          onPressed: () => _handleClock(context, ref, isIn),
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        Expanded(
                          child: _HeroIdentity(user: user, emp: emp, rec: rec),
                        ),
                        const SizedBox(width: 16),
                        _HeroClockButton(
                          isIn: isIn,
                          isOut: rec.isCheckedOut,
                          onPressed: () => _handleClock(context, ref, isIn),
                        ),
                      ],
                    ),
            ),
            const SizedBox(height: 16),
            // Today's Shift Session Only
            HrCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                    decoration: BoxDecoration(
                      border: Border(bottom: BorderSide(color: p.line)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                "Today's Shift Session",
                                style: hrHeadingStyle(p, size: 15.5),
                              ),
                              Text(
                                "Only today's Check-In / Check-Out status is shown to staff login",
                                style: GoogleFonts.inter(
                                  fontSize: 11.5,
                                  color: p.mute,
                                ),
                              ),
                            ],
                          ),
                        ),
                        HrPill(
                          label: isIn
                              ? 'Checked In'
                              : rec.isCheckedOut
                                  ? 'Checked Out'
                                  : 'Not Checked In',
                          fg: isIn ? p.green : (rec.isCheckedOut ? p.blue : p.amber),
                          bg: isIn
                              ? p.greenSoft
                              : (rec.isCheckedOut ? p.blueSoft : p.amberSoft),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: LayoutBuilder(
                      builder: (ctx, box) {
                        final cols = box.maxWidth >= 700 ? 4 : 2;
                        final w = (box.maxWidth - (cols - 1) * 10) / cols;
                        final shiftName =
                            (emp?.shift ?? 'General').split(' ').first;
                        return Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            SizedBox(
                              width: w,
                              child: HrKpiCard(
                                label: 'Shift',
                                value: shiftName,
                                sub: emp?.shift ?? 'General',
                                mono: false,
                              ),
                            ),
                            SizedBox(
                              width: w,
                              child: HrKpiCard(
                                label: 'Today Check-In',
                                value: rec.checkIn ?? '—',
                                sub: rec.source ?? 'Waiting',
                              ),
                            ),
                            SizedBox(
                              width: w,
                              child: HrKpiCard(
                                label: 'Today Check-Out',
                                value: isIn ? 'Active' : (rec.checkOut ?? '—'),
                                valueColor: isIn ? p.amber : p.ink,
                                sub: isIn ? 'Tap Check Out on exit' : 'Completed',
                              ),
                            ),
                            SizedBox(
                              width: w,
                              child: HrKpiCard(
                                label: 'Duration',
                                value: rec.duration,
                                sub: rec.note.isEmpty ? today : rec.note,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            if (showLedger && stats != null) ...[
              const SizedBox(height: 16),
              HrCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                      decoration: BoxDecoration(
                        border: Border(bottom: BorderSide(color: p.line)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'My Salary & Advance Ledger (Enabled by Admin)',
                                  style: hrHeadingStyle(p, size: 15),
                                ),
                                Text(
                                  'Net Payable: ${formatRupees(stats.netBalance)}',
                                  style: hrMonoStyle(
                                    p,
                                    size: 12.5,
                                    color: p.green,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    for (final entry in entries)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          border: Border(bottom: BorderSide(color: p.line)),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    entry.title,
                                    style: GoogleFonts.inter(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: p.ink,
                                    ),
                                  ),
                                  Text(
                                    '${entry.dateIso} · ${entry.mode}',
                                    style: hrMonoStyle(
                                      p,
                                      size: 11,
                                      color: p.mute,
                                      weight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              entry.credit > 0
                                  ? '+${formatRupees(entry.credit)}'
                                  : '-${formatRupees(entry.debit)}',
                              style: hrMonoStyle(
                                p,
                                size: 13,
                                color: entry.credit > 0 ? p.green : p.red,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _handleClock(
    BuildContext context,
    WidgetRef ref,
    bool isIn,
  ) async {
    final notifier = ref.read(employeeHrProvider(user.companyId).notifier);
    final linked = notifier.ensureLinkedEmployee(user);
    await notifier.clockEmployee(
      linked.id,
      checkIn: !isIn,
      source: 'Self Login',
      actorName: '${user.fullName} (Self Login)',
      note: isIn ? 'Shift ended' : 'Self check-in',
    );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isIn
                ? 'Checked Out at ${formatClockTime()}. Have a great day, ${user.fullName}!'
                : 'Checked In at ${formatClockTime()}, ${user.fullName}!',
          ),
        ),
      );
    }
  }
}

class _HeroIdentity extends StatelessWidget {
  const _HeroIdentity({
    required this.user,
    required this.emp,
    required this.rec,
  });

  final UserProfile user;
  final EmployeeRecord? emp;
  final EmployeeAttendanceRecord rec;

  @override
  Widget build(BuildContext context) {
    final p = HrPalette.of(context);
    final isIn = rec.isCheckedIn;
    return Row(
      children: [
        HrAvatar(
          initials: emp?.initials ??
              user.fullName
                  .trim()
                  .split(RegExp(r'\s+'))
                  .map((w) => w.isEmpty ? '' : w[0])
                  .take(2)
                  .join()
                  .toUpperCase(),
          accent: emp?.accentColor ?? p.brand,
          size: 56,
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Hello, ${user.fullName}',
                style: hrHeadingStyle(p, size: 20),
              ),
              const SizedBox(height: 2),
              Text(
                '${emp?.code ?? (user.employeeCode.isNotEmpty ? user.employeeCode : 'STAFF')} · ${emp?.designation ?? user.role.toUpperCase()}',
                style: GoogleFonts.inter(fontSize: 12.5, color: p.mute),
              ),
              const SizedBox(height: 8),
              HrPill(
                label: isIn
                    ? 'Currently Checked In since ${rec.checkIn ?? ''}'
                    : rec.isCheckedOut
                        ? 'Checked Out at ${rec.checkOut ?? ''}'
                        : 'Not Checked In Yet Today',
                fg: isIn ? p.green : (rec.isCheckedOut ? p.blue : p.amber),
                bg: isIn
                    ? p.greenSoft
                    : (rec.isCheckedOut ? p.blueSoft : p.amberSoft),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _HeroClockButton extends StatelessWidget {
  const _HeroClockButton({
    required this.isIn,
    required this.isOut,
    required this.onPressed,
  });

  final bool isIn;
  final bool isOut;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final p = HrPalette.of(context);
    return SizedBox(
      height: 48,
      child: FilledButton.icon(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: isIn ? p.red : p.green,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 22),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        icon: Icon(isIn ? Icons.logout_rounded : Icons.login_rounded, size: 18),
        label: Text(
          isIn
              ? 'Check Out Now'
              : (isOut ? 'Split Shift Check In' : 'Check In Now'),
          style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w800),
        ),
      ),
    );
  }
}
