import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../providers/providers.dart';
import '../../../core/widgets/shell_notifications.dart';
import '../../../models/employee_hr.dart';
import '../../../models/models.dart';
import '../../../providers/employee_hr_provider.dart';
import 'employee_hr_theme.dart';

/// Persistent top-bar attendance widget rendered inside `AuthenticatedShell`.
///
/// - For Admin / Kiosk operators: shows live In/Out counts and opens the
///   Quick Staff Check-In / Check-Out Kiosk (search/choose name -> Check In, or
///   auto-switches to Check Out if already checked in).
/// - For Staff self-login: shows their own live status and 1-tap Check-In /
///   Check-Out right from the top bar.
class EmployeeAttendanceTopBar extends ConsumerWidget {
  const EmployeeAttendanceTopBar({
    super.key,
    required this.user,
    this.onOpenHrHub,
    this.onOpenSelfCheckIn,
  });

  final UserProfile user;
  final VoidCallback? onOpenHrHub;
  final VoidCallback? onOpenSelfCheckIn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hr = ref.watch(employeeHrProvider(user.companyId));
    if (hr.isLoading) return const SizedBox.shrink();

    final access = ref.watch(currentAccessProvider);
    final isAdminOrKiosk =
        access.can('hr.view') || access.can('hr.kiosk');

    if (!hr.settings.topBarKioskEnabled && !isAdminOrKiosk) {
      return const SizedBox.shrink();
    }
    if (!hr.settings.topBarKioskEnabled && isAdminOrKiosk && !access.can('hr.view')) {
      return const SizedBox.shrink();
    }

    final p = HrPalette.of(context);
    final today = isoDateToday();
    final isCompact = MediaQuery.sizeOf(context).width < 640;

    if (isAdminOrKiosk && hr.settings.topBarKioskEnabled) {
      final active = hr.activeEmployees;
      var inCount = 0;
      var outCount = 0;
      var pendingCount = 0;
      for (final e in active) {
        final rec = hr.attendanceFor(e.id, today);
        if (rec.isCheckedIn) {
          inCount++;
        } else if (rec.isCheckedOut) {
          outCount++;
        } else if (!rec.isLeaveOrOff) {
          pendingCount++;
        }
      }

      return Material(
        color: p.panel,
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: isCompact ? 12 : 18,
            vertical: 7,
          ),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: p.line)),
          ),
          child: Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: inCount > 0 ? p.green : p.amber,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: InkWell(
                  onTap: onOpenHrHub,
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          isCompact
                              ? 'Staff · $inCount In / $outCount Out'
                              : 'Staff Attendance · $inCount In · $outCount Out · $pendingCount Pending',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: p.ink,
                          ),
                        ),
                        if (!isCompact)
                          Text(
                            'Choose employee name to Check In — already checked in switches to Check Out',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 10.5,
                              color: p.mute,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              if (onOpenHrHub != null && !isCompact) ...[
                TextButton.icon(
                  onPressed: onOpenHrHub,
                  style: TextButton.styleFrom(
                    foregroundColor: p.ink2,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: const Icon(Icons.groups_rounded, size: 16),
                  label: Text(
                    'HR & Ledger',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              FilledButton.icon(
                onPressed: () => showQuickCheckInKiosk(
                  context,
                  ref: ref,
                  user: user,
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: p.brand,
                  foregroundColor: Colors.white,
                  padding: EdgeInsets.symmetric(
                    horizontal: isCompact ? 11 : 14,
                    vertical: 8,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(Icons.access_time_filled_rounded, size: 15),
                label: Text(
                  isCompact ? 'Check In/Out' : 'Staff Check In / Out',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    // Staff Self-Login bar: 1-tap Check-In / Check-Out for the logged-in employee
    final linked = hr.employeeForUser(user);
    final rec = linked == null
        ? EmployeeAttendanceRecord(
            employeeId: user.id,
            dateIso: today,
            status: AttendanceStatus.notIn,
          )
        : hr.attendanceFor(linked.id, today);
    final isIn = rec.isCheckedIn;

    return Material(
      color: p.panel,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: isCompact ? 12 : 18,
          vertical: 7,
        ),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: p.line)),
        ),
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: isIn ? p.green : p.amber,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: InkWell(
                onTap: onOpenSelfCheckIn,
                borderRadius: BorderRadius.circular(8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      user.fullName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: p.ink,
                      ),
                    ),
                    Text(
                      isIn
                          ? 'Checked In · ${rec.checkIn ?? ''}'
                          : rec.isCheckedOut
                              ? 'Checked Out · ${rec.checkOut ?? ''}'
                              : 'Not Checked In Today',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: p.mute,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            FilledButton.icon(
              onPressed: () async {
                final notifier =
                    ref.read(employeeHrProvider(user.companyId).notifier);
                final emp = notifier.ensureLinkedEmployee(user);
                await notifier.clockEmployee(
                  emp.id,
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
              },
              style: FilledButton.styleFrom(
                backgroundColor: isIn ? p.red : p.green,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              icon: Icon(
                isIn ? Icons.logout_rounded : Icons.login_rounded,
                size: 15,
              ),
              label: Text(
                isIn ? 'Check Out' : (rec.isCheckedOut ? 'Split In' : 'Check In'),
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens the Top-Bar Quick Check-In / Check-Out Kiosk (BottomSheet on phones,
/// clean Dialog on tablets/desktop).
Future<void> showQuickCheckInKiosk(
  BuildContext context, {
  required WidgetRef ref,
  required UserProfile user,
  String? preselectEmpId,
}) async {
  const CollapseLeftNavNotification().dispatch(context);
  final isCompact = MediaQuery.sizeOf(context).width < 640;
  if (isCompact) {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.88,
        minChildSize: 0.55,
        maxChildSize: 0.96,
        expand: false,
        builder: (ctx, scrollCtrl) => _QuickKioskSheet(
          user: user,
          preselectEmpId: preselectEmpId,
          scrollController: scrollCtrl,
          isBottomSheet: true,
        ),
      ),
    );
  } else {
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680, maxHeight: 720),
          child: _QuickKioskSheet(
            user: user,
            preselectEmpId: preselectEmpId,
            isBottomSheet: false,
          ),
        ),
      ),
    );
  }
}

class _QuickKioskSheet extends ConsumerStatefulWidget {
  const _QuickKioskSheet({
    required this.user,
    this.preselectEmpId,
    this.scrollController,
    required this.isBottomSheet,
  });

  final UserProfile user;
  final String? preselectEmpId;
  final ScrollController? scrollController;
  final bool isBottomSheet;

  @override
  ConsumerState<_QuickKioskSheet> createState() => _QuickKioskSheetState();
}

class _QuickKioskSheetState extends ConsumerState<_QuickKioskSheet> {
  final _searchCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  String _filter = 'all'; // 'all' | 'out' | 'in'
  String? _selectedEmpId;

  @override
  void initState() {
    super.initState();
    _selectedEmpId = widget.preselectEmpId;
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _pinCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = HrPalette.of(context);
    final hr = ref.watch(employeeHrProvider(widget.user.companyId));
    final today = isoDateToday();
    final active = hr.activeEmployees;

    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = active.where((e) {
      final rec = hr.attendanceFor(e.id, today);
      final matchQ = q.isEmpty ||
          e.name.toLowerCase().contains(q) ||
          e.code.toLowerCase().contains(q) ||
          e.designation.toLowerCase().contains(q);
      final matchF = _filter == 'all' ||
          (_filter == 'in' && rec.isCheckedIn) ||
          (_filter == 'out' && !rec.isCheckedIn);
      return matchQ && matchF;
    }).toList();

    final selected = active.where((e) => e.id == _selectedEmpId).firstOrNull ??
        (filtered.isNotEmpty ? filtered.first : active.firstOrNull);

    return Container(
      decoration: BoxDecoration(
        color: p.panel,
        borderRadius: widget.isBottomSheet
            ? const BorderRadius.vertical(top: Radius.circular(24))
            : BorderRadius.circular(22),
        border: Border.all(color: p.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          if (widget.isBottomSheet)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: p.lineStrong,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
          Container(
            padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
            decoration: BoxDecoration(
              color: p.card,
              border: Border(bottom: BorderSide(color: p.line)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Quick Staff Check-In / Check-Out',
                        style: hrHeadingStyle(p, size: 17),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Choose employee name — automatically detects In or Out status',
                        style: GoogleFonts.inter(fontSize: 12, color: p.mute),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded, color: p.ink),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: LayoutBuilder(
              builder: (ctx, box) {
                final narrow = box.maxWidth < 460;
                final searchField = TextField(
                  controller: _searchCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'Search by name, code or role...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 18),
                    isDense: true,
                    filled: true,
                    fillColor: p.card,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(11),
                      borderSide: BorderSide(color: p.line),
                    ),
                  ),
                );
                final filterDrop = DropdownButtonFormField<String>(
                  initialValue: _filter,
                  isExpanded: true,
                  isDense: true,
                  decoration: InputDecoration(
                    isDense: true,
                    filled: true,
                    fillColor: p.card,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(11),
                      borderSide: BorderSide(color: p.line),
                    ),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'all', child: Text('All Staff')),
                    DropdownMenuItem(value: 'out', child: Text('Not Checked In')),
                    DropdownMenuItem(value: 'in', child: Text('Checked In')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _filter = v);
                  },
                );
                if (narrow) {
                  return Column(
                    children: [
                      searchField,
                      const SizedBox(height: 8),
                      filterDrop,
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: searchField),
                    const SizedBox(width: 10),
                    SizedBox(width: 190, child: filterDrop),
                  ],
                );
              },
            ),
          ),
          Expanded(
            child: active.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'No employees added yet.\nOpen Store & Admin -> Employees & Payroll to add staff.',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(fontSize: 13, color: p.mute),
                      ),
                    ),
                  )
                : ListView(
                    controller: widget.scrollController,
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                    children: [
                      LayoutBuilder(
                        builder: (ctx, box) {
                          final cols = box.maxWidth >= 500 ? 2 : 1;
                          final itemWidth = cols == 2
                              ? (box.maxWidth - 10) / 2
                              : box.maxWidth;
                          return Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: [
                              for (final e in filtered)
                                SizedBox(
                                  width: itemWidth,
                                  child: _KioskEmployeeTile(
                                    emp: e,
                                    rec: hr.attendanceFor(e.id, today),
                                    isSelected: selected?.id == e.id,
                                    onTap: () => setState(() {
                                      _selectedEmpId = e.id;
                                      _pinCtrl.clear();
                                    }),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                      if (selected != null) ...[
                        const SizedBox(height: 14),
                        _KioskActionCard(
                          emp: selected,
                          rec: hr.attendanceFor(selected.id, today),
                          pinController: _pinCtrl,
                          noteController: _noteCtrl,
                          onClock: (isCheckIn) async {
                            final enteredPin = _pinCtrl.text.trim();
                            if (enteredPin.isNotEmpty &&
                                enteredPin != selected.pin) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'PIN did not match for ${selected.name}',
                                  ),
                                ),
                              );
                              return;
                            }
                            await ref
                                .read(
                                  employeeHrProvider(widget.user.companyId)
                                      .notifier,
                                )
                                .clockEmployee(
                                  selected.id,
                                  checkIn: isCheckIn,
                                  source: 'Top-Bar Kiosk',
                                  actorName: 'Top-Bar Kiosk (${widget.user.fullName})',
                                  note: _noteCtrl.text.trim(),
                                );
                            _pinCtrl.clear();
                            _noteCtrl.clear();
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    isCheckIn
                                        ? '${selected.name} checked in at ${formatClockTime()}'
                                        : '${selected.name} checked out at ${formatClockTime()}',
                                  ),
                                ),
                              );
                            }
                          },
                        ),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _KioskEmployeeTile extends StatelessWidget {
  const _KioskEmployeeTile({
    required this.emp,
    required this.rec,
    required this.isSelected,
    required this.onTap,
  });

  final EmployeeRecord emp;
  final EmployeeAttendanceRecord rec;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = HrPalette.of(context);
    final (String pillLbl, Color fg, Color bg) = switch (rec.status) {
      AttendanceStatus.checkedIn => (
        'In (${rec.checkIn ?? ''})',
        p.green,
        p.greenSoft,
      ),
      AttendanceStatus.checkedOut => (
        'Out (${rec.checkOut ?? ''})',
        p.blue,
        p.blueSoft,
      ),
      AttendanceStatus.weeklyOff => ('Weekly Off', p.purple, p.purpleSoft),
      AttendanceStatus.paidLeave => ('Paid Leave', p.teal, p.tealSoft),
      AttendanceStatus.notIn => ('Not In', p.amber, p.amberSoft),
    };

    return Material(
      color: isSelected ? p.brandSoft : p.card,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isSelected ? p.brand : p.line,
              width: isSelected ? 1.6 : 1,
            ),
          ),
          child: Row(
            children: [
              HrAvatar(initials: emp.initials, accent: emp.accentColor),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      emp.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: p.ink,
                      ),
                    ),
                    Text(
                      emp.designation,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(fontSize: 11, color: p.mute),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              HrPill(label: pillLbl, fg: fg, bg: bg, fontSize: 10.5),
            ],
          ),
        ),
      ),
    );
  }
}

class _KioskActionCard extends StatelessWidget {
  const _KioskActionCard({
    required this.emp,
    required this.rec,
    required this.pinController,
    required this.noteController,
    required this.onClock,
  });

  final EmployeeRecord emp;
  final EmployeeAttendanceRecord rec;
  final TextEditingController pinController;
  final TextEditingController noteController;
  final Future<void> Function(bool isCheckIn) onClock;

  @override
  Widget build(BuildContext context) {
    final p = HrPalette.of(context);
    final isIn = rec.isCheckedIn;
    final isOut = rec.isCheckedOut;

    return HrCard(
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              HrAvatar(
                initials: emp.initials,
                accent: emp.accentColor,
                size: 42,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${emp.name} (${emp.code})',
                      style: GoogleFonts.inter(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: p.ink,
                      ),
                    ),
                    Text(
                      '${emp.designation} · ${emp.shift}',
                      style: GoogleFonts.inter(fontSize: 11.5, color: p.mute),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          HrPill(
            label: isIn
                ? 'Already Checked In at ${rec.checkIn ?? ''} (${rec.duration})'
                : isOut
                    ? 'Checked Out at ${rec.checkOut ?? ''} (${rec.duration})'
                    : 'Not Checked In Today',
            fg: isIn ? p.green : (isOut ? p.blue : p.amber),
            bg: isIn ? p.greenSoft : (isOut ? p.blueSoft : p.amberSoft),
            fontSize: 11.5,
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (ctx, box) {
              final narrow = box.maxWidth < 420;
              final pinField = TextField(
                controller: pinController,
                obscureText: true,
                maxLength: 4,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'PIN (Optional)',
                  counterText: '',
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              );
              final noteField = TextField(
                controller: noteController,
                decoration: InputDecoration(
                  labelText: 'Shift Note / Remark',
                  hintText: isIn
                      ? 'e.g. Shift completed / Half day'
                      : 'e.g. On time / Counter duty',
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              );
              if (narrow) {
                return Column(
                  children: [
                    pinField,
                    const SizedBox(height: 10),
                    noteField,
                  ],
                );
              }
              return Row(
                children: [
                  SizedBox(width: 130, child: pinField),
                  const SizedBox(width: 10),
                  Expanded(child: noteField),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          Text(
            isIn
                ? 'Already checked in -> action automatically switched to Check Out.'
                : 'Ready to record Check-In timestamp.',
            style: GoogleFonts.inter(fontSize: 11.5, color: p.mute),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 44,
            child: FilledButton.icon(
              onPressed: () => onClock(!isIn),
              style: FilledButton.styleFrom(
                backgroundColor: isIn ? p.red : p.green,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(11),
                ),
              ),
              icon: Icon(
                isIn ? Icons.logout_rounded : Icons.check_circle_rounded,
                size: 18,
              ),
              label: Text(
                isIn
                    ? 'Check Out Now (${formatClockTime()})'
                    : (isOut
                          ? 'Re-Check In (Split Shift · ${formatClockTime()})'
                          : 'Check In Now (${formatClockTime()})'),
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
