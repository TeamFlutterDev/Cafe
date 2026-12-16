import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/widgets/shell_menu_button.dart';
import '../../../models/employee_hr.dart';
import '../../../models/models.dart';
import '../../../providers/employee_hr_provider.dart';
import '../../../providers/providers.dart';
import '../widgets/employee_hr_dialogs.dart';
import '../widgets/employee_hr_theme.dart';
import '../widgets/top_attendance_bar.dart';

enum _HrTab {
  today("Today's Board", Icons.access_time_filled_rounded),
  employees('Employees & KYC', Icons.groups_rounded),
  reports('Attendance Report', Icons.bar_chart_rounded),
  ledger('Salary & Ledger', Icons.menu_book_rounded),
  activity('Activity Log', Icons.history_rounded),
  settings('Controls', Icons.tune_rounded);

  const _HrTab(this.label, this.icon);
  final String label;
  final IconData icon;
}

class EmployeeHrHubScreen extends ConsumerStatefulWidget {
  const EmployeeHrHubScreen({super.key, required this.user});

  final UserProfile user;

  @override
  ConsumerState<EmployeeHrHubScreen> createState() =>
      _EmployeeHrHubScreenState();
}

class _EmployeeHrHubScreenState extends ConsumerState<EmployeeHrHubScreen> {
  _HrTab _tab = _HrTab.today;
  String _todayFilter = 'all'; // 'all' | 'in_not_out' | 'checked_out' | 'not_in'
  late String _todayDate;
  String _empStatusFilter = 'active'; // 'active' | 'inactive' | 'all'
  bool _maskKyc = true;

  String? _selectedReportEmpId;
  late String _reportFrom;
  late String _reportTo;

  String? _selectedLedgerEmpId;
  String _ledgerSubTab = 'passbook'; // 'passbook' | 'payroll'
  late String _ledgerFrom;
  late String _ledgerTo;

  String _activityFilter = 'all';
  String _activityDate = '';

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _todayDate = isoDateToday(now);
    _reportFrom = isoDateToday(DateTime(now.year, now.month, 1));
    _reportTo = _todayDate;
    _ledgerFrom = _reportFrom;
    _ledgerTo = _todayDate;
  }

  Future<String?> _pickDate(String currentIso) async {
    final init = DateTime.tryParse(currentIso) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: init,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    return picked == null ? null : isoDateToday(picked);
  }

  void _openEmpLedger(String empId) {
    setState(() {
      _selectedLedgerEmpId = empId;
      _ledgerSubTab = 'passbook';
      _tab = _HrTab.ledger;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = HrPalette.of(context);
    final hr = ref.watch(employeeHrProvider(widget.user.companyId));
    final company = ref.watch(companyProvider(widget.user.companyId)).value;
    final access = ref.watch(currentAccessProvider);
    final isMobile = MediaQuery.sizeOf(context).width < 720;

    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: Column(
          children: [
            // Header + Responsive Navigation Tabs
            Container(
              padding: EdgeInsets.fromLTRB(
                isMobile ? 12 : 22,
                isMobile ? 10 : 14,
                isMobile ? 12 : 22,
                12,
              ),
              decoration: BoxDecoration(
                color: p.panel,
                border: Border(bottom: BorderSide(color: p.line)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      ShellMenuButton(color: p.ink),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _tab.label,
                              style: hrHeadingStyle(p, size: isMobile ? 18 : 21),
                            ),
                            Text(
                              _subtitleFor(_tab),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                color: p.mute,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (!isMobile)
                        FilledButton.icon(
                          onPressed: () => showQuickCheckInKiosk(
                            context,
                            ref: ref,
                            user: widget.user,
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: p.brand,
                            foregroundColor: Colors.white,
                          ),
                          icon: const Icon(Icons.access_time_filled_rounded, size: 16),
                          label: const Text('Quick Check In / Out'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final t in _HrTab.values)
                          if (t != _HrTab.settings || access.can('hr.settings') || access.can('hr.view'))
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: _TabPillButton(
                                icon: t.icon,
                                label: t.label,
                                active: _tab == t,
                                badge: _badgeFor(t, hr),
                                onTap: () => setState(() => _tab = t),
                              ),
                            ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: hr.isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : switch (_tab) {
                      _HrTab.today => _buildTodayBoard(p, hr, isMobile),
                      _HrTab.employees => _buildEmployeesTab(p, hr, isMobile, access.can('hr.edit')),
                      _HrTab.reports => _buildReportsTab(p, hr, isMobile),
                      _HrTab.ledger => _buildLedgerTab(
                        p,
                        hr,
                        isMobile,
                        company?.companyName ?? 'CafePOS',
                        access.can('hr.ledger'),
                      ),
                      _HrTab.activity => _buildActivityTab(p, hr, isMobile),
                      _HrTab.settings => _buildSettingsTab(p, hr, isMobile),
                    },
            ),
          ],
        ),
      ),
    );
  }

  String _subtitleFor(_HrTab tab) => switch (tab) {
    _HrTab.today => 'Checked In & Not Out, Checked Out, Weekly Off & Edit Time',
    _HrTab.employees => 'Name, Designation, Aadhaar, PAN, Docs, Weekly Off & Pay',
    _HrTab.reports => 'Date-range attendance log, Present/Half/Absent & Hours',
    _HrTab.ledger => 'Employee passbook, Advances, Payroll Sheet & Payslip',
    _HrTab.activity => 'Audit trail of Salary increments, Check-Ins, Cash & Toggles',
    _HrTab.settings => 'Enable / Disable auto-attendance pay, advance recovery & Cash sync',
  };

  String? _badgeFor(_HrTab tab, EmployeeHrState hr) {
    final today = isoDateToday();
    return switch (tab) {
      _HrTab.today =>
        '${hr.activeEmployees.where((e) => hr.attendanceFor(e.id, today).isCheckedIn).length} In',
      _HrTab.employees => '${hr.activeEmployees.length}',
      _HrTab.activity => '${hr.activityLog.length}',
      _ => null,
    };
  }

  // ─── 1. TODAY'S LIVE ATTENDANCE BOARD ───────────────────────────────────────

  Widget _buildTodayBoard(HrPalette p, EmployeeHrState hr, bool isMobile) {
    final active = hr.activeEmployees;
    final rows = [
      for (final e in active) (emp: e, rec: hr.attendanceFor(e.id, _todayDate)),
    ];
    final inList = rows.where((r) => r.rec.isCheckedIn).toList();
    final outList = rows.where((r) => r.rec.isCheckedOut).toList();
    final notInList = rows.where((r) => !r.rec.isCheckedIn && !r.rec.isCheckedOut).toList();
    final totalAdv = hr.employees.fold<double>(
      0,
      (sum, e) => sum + computeEmployeeLedgerStats(e, hr.ledgerFor(e.id), hr.settings).advances,
    );

    final filtered = rows.where((r) {
      return switch (_todayFilter) {
        'in_not_out' => r.rec.isCheckedIn,
        'checked_out' => r.rec.isCheckedOut,
        'not_in' => !r.rec.isCheckedIn && !r.rec.isCheckedOut,
        _ => true,
      };
    }).toList();

    final todayIso = isoDateToday();
    final yesterdayIso = isoDateToday(DateTime.now().subtract(const Duration(days: 1)));
    final isToday = _todayDate == todayIso;

    return ListView(
      padding: EdgeInsets.all(isMobile ? 12 : 20),
      children: [
        // KPI Strip
        LayoutBuilder(
          builder: (ctx, box) {
            final cols = box.maxWidth >= 1000
                ? 5
                : (box.maxWidth >= 600 ? 3 : 2);
            final w = (box.maxWidth - (cols - 1) * 10) / cols;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                SizedBox(
                  width: w,
                  child: HrKpiCard(
                    label: 'Active Staff',
                    value: '${rows.length}',
                    sub: 'On rolls',
                    onTap: () => setState(() => _todayFilter = 'all'),
                  ),
                ),
                SizedBox(
                  width: w,
                  child: HrKpiCard(
                    label: 'In & Not Checked Out',
                    value: '${inList.length}',
                    valueColor: p.green,
                    sub: 'Currently on floor',
                    accentBottomColor: p.green,
                    trailing: HrPill(
                      label: isToday ? 'LIVE' : _todayDate,
                      fg: p.green,
                      bg: p.greenSoft,
                      fontSize: 9.5,
                    ),
                    onTap: () => setState(() => _todayFilter = 'in_not_out'),
                  ),
                ),
                SizedBox(
                  width: w,
                  child: HrKpiCard(
                    label: 'Checked Out',
                    value: '${outList.length}',
                    valueColor: p.blue,
                    sub: 'Shift completed',
                    onTap: () => setState(() => _todayFilter = 'checked_out'),
                  ),
                ),
                SizedBox(
                  width: w,
                  child: HrKpiCard(
                    label: 'Not In / Off',
                    value: '${notInList.length}',
                    valueColor: p.amber,
                    sub: 'Pending / Weekly Off',
                    onTap: () => setState(() => _todayFilter = 'not_in'),
                  ),
                ),
                SizedBox(
                  width: w,
                  child: HrKpiCard(
                    label: 'Advances Given',
                    value: formatRupees(totalAdv),
                    valueColor: p.brand,
                    sub: 'Tap for ledger ->',
                    onTap: () => setState(() => _tab = _HrTab.ledger),
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        HrCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Date Filter Header
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: p.line)),
                ),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'Check-In & Out · $_todayDate',
                              style: hrHeadingStyle(p, size: 15.5),
                            ),
                            HrPill(
                              label: isToday ? 'Today' : 'Selected Date',
                              fg: isToday ? p.green : p.ink2,
                              bg: isToday ? p.greenSoft : p.soft,
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Tap Edit to fix missed punch-outs or mark Weekly Off / Paid Leave',
                          style: GoogleFonts.inter(fontSize: 11.5, color: p.mute),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () async {
                            final d = await _pickDate(_todayDate);
                            if (d != null) setState(() => _todayDate = d);
                          },
                          icon: const Icon(Icons.calendar_today_rounded, size: 14),
                          label: Text(_todayDate, style: hrMonoStyle(p, size: 12)),
                        ),
                        ChoiceChip(
                          label: const Text('Today'),
                          selected: _todayDate == todayIso,
                          onSelected: (_) => setState(() => _todayDate = todayIso),
                        ),
                        ChoiceChip(
                          label: const Text('Yesterday'),
                          selected: _todayDate == yesterdayIso,
                          onSelected: (_) => setState(() => _todayDate = yesterdayIso),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              // Status Filter Tabs
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                color: p.soft.withValues(alpha: 0.45),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _FilterChipTab(
                        label: 'All (${rows.length})',
                        active: _todayFilter == 'all',
                        onTap: () => setState(() => _todayFilter = 'all'),
                      ),
                      const SizedBox(width: 6),
                      _FilterChipTab(
                        label: 'Checked In & Not Out (${inList.length})',
                        active: _todayFilter == 'in_not_out',
                        onTap: () => setState(() => _todayFilter = 'in_not_out'),
                      ),
                      const SizedBox(width: 6),
                      _FilterChipTab(
                        label: 'Checked Out (${outList.length})',
                        active: _todayFilter == 'checked_out',
                        onTap: () => setState(() => _todayFilter = 'checked_out'),
                      ),
                      const SizedBox(width: 6),
                      _FilterChipTab(
                        label: 'Not In / Off (${notInList.length})',
                        active: _todayFilter == 'not_in',
                        onTap: () => setState(() => _todayFilter = 'not_in'),
                      ),
                    ],
                  ),
                ),
              ),
              if (filtered.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(28),
                  child: Center(
                    child: Text(
                      active.isEmpty
                          ? 'No employees yet. Go to Employees & KYC to add staff.'
                          : 'No employees match this filter on $_todayDate.',
                      style: GoogleFonts.inter(fontSize: 13, color: p.mute),
                    ),
                  ),
                )
              else if (isMobile)
                // Mobile-Optimized Cards
                Column(
                  children: [
                    for (final item in filtered)
                      _MobileAttendanceCard(
                        emp: item.emp,
                        rec: item.rec,
                        onClock: (isIn) => ref
                            .read(employeeHrProvider(widget.user.companyId).notifier)
                            .clockEmployee(
                              item.emp.id,
                              checkIn: isIn,
                              source: 'Admin Panel',
                              actorName: widget.user.fullName,
                              dateIso: _todayDate,
                            ),
                        onEdit: () => showEditAttendanceDialog(
                          context,
                          ref: ref,
                          emp: item.emp,
                          current: item.rec,
                          actorName: widget.user.fullName,
                        ),
                        onLedger: () => _openEmpLedger(item.emp.id),
                      ),
                  ],
                )
              else
                // Desktop / Tablet Data Table
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    headingRowColor: WidgetStatePropertyAll(p.soft.withValues(alpha: 0.6)),
                    columns: const [
                      DataColumn(label: Text('EMPLOYEE')),
                      DataColumn(label: Text('DESIGNATION / SHIFT')),
                      DataColumn(label: Text('CHECK-IN')),
                      DataColumn(label: Text('CHECK-OUT')),
                      DataColumn(label: Text('DURATION')),
                      DataColumn(label: Text('STATUS')),
                      DataColumn(label: Text('ACTIONS')),
                    ],
                    rows: [
                      for (final item in filtered)
                        _buildTodayDataRow(p, item.emp, item.rec),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  DataRow _buildTodayDataRow(
    HrPalette p,
    EmployeeRecord emp,
    EmployeeAttendanceRecord rec,
  ) {
    final (lbl, fg, bg) = _statusStyle(p, rec.status);
    final isIn = rec.isCheckedIn;
    final isOut = rec.isCheckedOut;
    final isOff = rec.isLeaveOrOff;

    return DataRow(
      cells: [
        DataCell(
          Row(
            children: [
              HrAvatar(initials: emp.initials, accent: emp.accentColor, size: 32),
              const SizedBox(width: 10),
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(emp.name, style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 13)),
                  Text('${emp.code} · Off: ${emp.weeklyOff}', style: hrMonoStyle(p, size: 10.5, color: p.mute, weight: FontWeight.w500)),
                ],
              ),
            ],
          ),
        ),
        DataCell(
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(emp.designation, style: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 12.5)),
              Text(
                '${emp.shift}${rec.sessions.length > 1 ? ' · ${rec.sessions.length} Split' : ''}',
                style: GoogleFonts.inter(fontSize: 11, color: p.mute),
              ),
            ],
          ),
        ),
        DataCell(Text(rec.checkIn ?? '—', style: hrMonoStyle(p, size: 12.5))),
        DataCell(
          Text(
            isIn ? 'Not Checked Out' : (rec.checkOut ?? '—'),
            style: hrMonoStyle(p, size: 12.5, color: isIn ? p.amber : p.ink),
          ),
        ),
        DataCell(Text(rec.duration, style: hrMonoStyle(p, size: 12.5))),
        DataCell(HrPill(label: lbl, fg: fg, bg: bg)),
        DataCell(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isIn)
                OutlinedButton(
                  onPressed: () => ref
                      .read(employeeHrProvider(widget.user.companyId).notifier)
                      .clockEmployee(
                        emp.id,
                        checkIn: false,
                        source: 'Admin Panel',
                        actorName: widget.user.fullName,
                        dateIso: _todayDate,
                      ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: p.red,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    minimumSize: const Size(0, 30),
                  ),
                  child: const Text('Force Out', style: TextStyle(fontSize: 11.5)),
                )
              else if (!isOff)
                FilledButton(
                  onPressed: () => ref
                      .read(employeeHrProvider(widget.user.companyId).notifier)
                      .clockEmployee(
                        emp.id,
                        checkIn: true,
                        source: 'Admin Panel',
                        actorName: widget.user.fullName,
                        dateIso: _todayDate,
                      ),
                  style: FilledButton.styleFrom(
                    backgroundColor: p.green,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    minimumSize: const Size(0, 30),
                  ),
                  child: Text(isOut ? 'Split In' : 'Check In', style: const TextStyle(fontSize: 11.5)),
                ),
              const SizedBox(width: 6),
              OutlinedButton(
                onPressed: () => showEditAttendanceDialog(
                  context,
                  ref: ref,
                  emp: emp,
                  current: rec,
                  actorName: widget.user.fullName,
                ),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  minimumSize: const Size(0, 30),
                ),
                child: const Text('Edit', style: TextStyle(fontSize: 11.5)),
              ),
              const SizedBox(width: 6),
              OutlinedButton(
                onPressed: () => _openEmpLedger(emp.id),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  minimumSize: const Size(0, 30),
                ),
                child: const Text('Ledger', style: TextStyle(fontSize: 11.5)),
              ),
            ],
          ),
        ),
      ],
    );
  }

  (String, Color, Color) _statusStyle(HrPalette p, AttendanceStatus s) =>
      switch (s) {
        AttendanceStatus.checkedIn => ('On Floor (In)', p.green, p.greenSoft),
        AttendanceStatus.checkedOut => ('Checked Out', p.blue, p.blueSoft),
        AttendanceStatus.weeklyOff => ('Weekly Off', p.purple, p.purpleSoft),
        AttendanceStatus.paidLeave => ('Paid Leave', p.teal, p.tealSoft),
        AttendanceStatus.notIn => ('Not In', p.amber, p.amberSoft),
      };

  // ─── 2. EMPLOYEE MASTER & KYC ───────────────────────────────────────────────

  Widget _buildEmployeesTab(
    HrPalette p,
    EmployeeHrState hr,
    bool isMobile,
    bool canEdit,
  ) {
    final activeCount = hr.employees.where((e) => e.isActive).length;
    final relievedCount = hr.employees.where((e) => !e.isActive).length;
    final list = hr.employees.where((e) {
      if (_empStatusFilter == 'active') return e.isActive;
      if (_empStatusFilter == 'inactive') return !e.isActive;
      return true;
    }).toList();

    return ListView(
      padding: EdgeInsets.all(isMobile ? 12 : 20),
      children: [
        HrCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: p.line)),
                ),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _FilterChipTab(
                          label: 'Active ($activeCount)',
                          active: _empStatusFilter == 'active',
                          onTap: () => setState(() => _empStatusFilter = 'active'),
                        ),
                        _FilterChipTab(
                          label: 'Relieved ($relievedCount)',
                          active: _empStatusFilter == 'inactive',
                          onTap: () => setState(() => _empStatusFilter = 'inactive'),
                        ),
                        _FilterChipTab(
                          label: 'All (${hr.employees.length})',
                          active: _empStatusFilter == 'all',
                          onTap: () => setState(() => _empStatusFilter = 'all'),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => setState(() => _maskKyc = !_maskKyc),
                          icon: Icon(
                            _maskKyc ? Icons.visibility_rounded : Icons.visibility_off_rounded,
                            size: 15,
                          ),
                          label: Text(_maskKyc ? 'Show Aadhaar' : 'Mask Aadhaar'),
                        ),
                        if (canEdit)
                          OutlinedButton.icon(
                            onPressed: () async {
                              final added = await ref
                                  .read(employeeHrProvider(widget.user.companyId).notifier)
                                  .syncFromUsers(widget.user.fullName);
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      added > 0
                                          ? 'Imported $added staff from User Master!'
                                          : 'All active User Master accounts are already synced.',
                                    ),
                                  ),
                                );
                              }
                            },
                            icon: const Icon(Icons.sync_rounded, size: 15),
                            label: const Text('Sync Users'),
                          ),
                        if (canEdit)
                          FilledButton.icon(
                            onPressed: () => showAddEditEmployeeDialog(
                              context,
                              ref: ref,
                              companyId: widget.user.companyId,
                              actorName: widget.user.fullName,
                            ),
                            style: FilledButton.styleFrom(backgroundColor: p.brand),
                            icon: const Icon(Icons.person_add_rounded, size: 16),
                            label: const Text('Add Employee'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(28),
                  child: Center(
                    child: Text(
                      'No employees in this tab. Tap Add Employee or Sync Users.',
                      style: GoogleFonts.inter(fontSize: 13, color: p.mute),
                    ),
                  ),
                )
              else if (isMobile)
                Column(
                  children: [
                    for (final e in list)
                      _MobileEmployeeCard(
                        emp: e,
                        stats: computeEmployeeLedgerStats(e, hr.ledgerFor(e.id), hr.settings),
                        maskKyc: _maskKyc,
                        canEdit: canEdit,
                        onEdit: () => showAddEditEmployeeDialog(
                          context,
                          ref: ref,
                          companyId: widget.user.companyId,
                          actorName: widget.user.fullName,
                          existing: e,
                        ),
                        onRevisePay: () => showReviseSalaryDialog(
                          context,
                          ref: ref,
                          emp: e,
                          actorName: widget.user.fullName,
                        ),
                        onKyc: () => showEmployeeDetailDialog(
                          context,
                          emp: e,
                          stats: computeEmployeeLedgerStats(e, hr.ledgerFor(e.id), hr.settings),
                          onOpenLedger: () => _openEmpLedger(e.id),
                          onEdit: () => showAddEditEmployeeDialog(
                            context,
                            ref: ref,
                            companyId: widget.user.companyId,
                            actorName: widget.user.fullName,
                            existing: e,
                          ),
                        ),
                        onLedger: () => _openEmpLedger(e.id),
                      ),
                  ],
                )
              else
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    headingRowColor: WidgetStatePropertyAll(p.soft.withValues(alpha: 0.6)),
                    columns: const [
                      DataColumn(label: Text('EMPLOYEE')),
                      DataColumn(label: Text('DESIGNATION / OFF')),
                      DataColumn(label: Text('PHONE / LOGIN')),
                      DataColumn(label: Text('AADHAAR, PAN & DOCS')),
                      DataColumn(label: Text('SALARY RATE')),
                      DataColumn(label: Text('ADVANCES')),
                      DataColumn(label: Text('ACTIONS')),
                    ],
                    rows: [
                      for (final e in list)
                        _buildEmployeeDataRow(p, hr, e, canEdit),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  DataRow _buildEmployeeDataRow(
    HrPalette p,
    EmployeeHrState hr,
    EmployeeRecord e,
    bool canEdit,
  ) {
    final st = computeEmployeeLedgerStats(e, hr.ledgerFor(e.id), hr.settings);
    return DataRow(
      cells: [
        DataCell(
          Row(
            children: [
              HrAvatar(initials: e.initials, accent: e.accentColor, size: 32),
              const SizedBox(width: 10),
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(e.name, style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 13)),
                      if (!e.isActive) ...[
                        const SizedBox(width: 6),
                        HrPill(label: 'Relieved', fg: p.mute, bg: p.soft, fontSize: 9.5),
                      ],
                    ],
                  ),
                  Text(
                    '${e.code} · ${e.isActive ? 'Joined ${e.doj}' : 'Left ${e.leftDate ?? ''}'}',
                    style: hrMonoStyle(p, size: 10.5, color: p.mute, weight: FontWeight.w500),
                  ),
                ],
              ),
            ],
          ),
        ),
        DataCell(
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(e.designation, style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 12.5)),
              Text('${e.department} · Off: ${e.weeklyOff}', style: GoogleFonts.inter(fontSize: 11, color: p.mute)),
            ],
          ),
        ),
        DataCell(
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(e.phone.isEmpty ? '—' : e.phone, style: hrMonoStyle(p, size: 12)),
              HrPill(
                label: e.loginEnabled ? 'POS: ${e.linkedUsername ?? 'Yes'}' : 'Kiosk PIN: ${e.pin}',
                fg: e.loginEnabled ? p.green : p.ink2,
                bg: e.loginEnabled ? p.greenSoft : p.soft,
                fontSize: 9.5,
              ),
            ],
          ),
        ),
        DataCell(
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(maskAadhaarNumber(e.aadhaar, masked: _maskKyc), style: hrMonoStyle(p, size: 11.5)),
              Row(
                children: [
                  Text(e.pan, style: hrMonoStyle(p, size: 10.5, color: e.pan == 'PENDING' ? p.amber : p.mute)),
                  const SizedBox(width: 6),
                  HrPill(
                    label: '${e.docsCount}/3 Docs',
                    fg: e.docsCount == 3 ? p.green : p.amber,
                    bg: e.docsCount == 3 ? p.greenSoft : p.amberSoft,
                    fontSize: 9.5,
                  ),
                ],
              ),
            ],
          ),
        ),
        DataCell(
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(formatSalaryRate(e), style: hrMonoStyle(p, size: 12.5)),
              HrPill(
                label: e.payType.label,
                fg: e.payType == EmployeePayType.daily ? p.purple : p.blue,
                bg: e.payType == EmployeePayType.daily ? p.purpleSoft : p.blueSoft,
                fontSize: 9.5,
              ),
            ],
          ),
        ),
        DataCell(
          Text(
            formatRupees(st.advances),
            style: hrMonoStyle(p, size: 12.5, color: st.advances > 0 ? p.red : p.mute),
          ),
        ),
        DataCell(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (canEdit) ...[
                OutlinedButton(
                  onPressed: () => showAddEditEmployeeDialog(
                    context,
                    ref: ref,
                    companyId: widget.user.companyId,
                    actorName: widget.user.fullName,
                    existing: e,
                  ),
                  style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 9), minimumSize: const Size(0, 30)),
                  child: const Text('Edit', style: TextStyle(fontSize: 11.5)),
                ),
                const SizedBox(width: 5),
                OutlinedButton(
                  onPressed: () => showReviseSalaryDialog(
                    context,
                    ref: ref,
                    emp: e,
                    actorName: widget.user.fullName,
                  ),
                  style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 9), minimumSize: const Size(0, 30)),
                  child: const Text('Pay', style: TextStyle(fontSize: 11.5)),
                ),
                const SizedBox(width: 5),
              ],
              OutlinedButton(
                onPressed: () => showEmployeeDetailDialog(
                  context,
                  emp: e,
                  stats: st,
                  onOpenLedger: () => _openEmpLedger(e.id),
                  onEdit: () => showAddEditEmployeeDialog(
                    context,
                    ref: ref,
                    companyId: widget.user.companyId,
                    actorName: widget.user.fullName,
                    existing: e,
                  ),
                ),
                style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 9), minimumSize: const Size(0, 30)),
                child: const Text('KYC', style: TextStyle(fontSize: 11.5)),
              ),
              const SizedBox(width: 5),
              FilledButton(
                onPressed: () => _openEmpLedger(e.id),
                style: FilledButton.styleFrom(
                  backgroundColor: p.brand,
                  padding: const EdgeInsets.symmetric(horizontal: 9),
                  minimumSize: const Size(0, 30),
                ),
                child: const Text('Ledger', style: TextStyle(fontSize: 11.5)),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ─── 3. EMPLOYEE-WISE ATTENDANCE REPORT ─────────────────────────────────────

  Widget _buildReportsTab(HrPalette p, EmployeeHrState hr, bool isMobile) {
    if (hr.employees.isEmpty) {
      return Center(
        child: Text('Add employees first to view attendance reports.', style: GoogleFonts.inter(color: p.mute)),
      );
    }
    final emp = hr.employees.where((e) => e.id == _selectedReportEmpId).firstOrNull ??
        hr.employees.first;
    final m = emp.monthSummary;

    // Collect records in [reportFrom .. reportTo]
    final dates = _datesInRange(_reportFrom, _reportTo);
    final dayRecords = [
      for (final d in dates.reversed)
        (dateIso: d, rec: hr.attendanceFor(emp.id, d)),
    ];

    final content = ListView(
      padding: EdgeInsets.all(isMobile ? 12 : 20),
      children: [
        if (isMobile) ...[
          _MobileEmployeePicker(
            employees: hr.employees,
            selectedId: emp.id,
            onSelected: (id) => setState(() => _selectedReportEmpId = id),
          ),
          const SizedBox(height: 12),
        ],
        HrCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    HrAvatar(initials: emp.initials, accent: emp.accentColor, size: 42),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${emp.name} — Attendance Report', style: hrHeadingStyle(p, size: 16)),
                          Text('${emp.code} · ${emp.designation} · ${emp.shift}', style: GoogleFonts.inter(fontSize: 11.5, color: p.mute)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: p.soft.withValues(alpha: 0.45),
                  border: Border.symmetric(horizontal: BorderSide(color: p.line)),
                ),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () async {
                        final d = await _pickDate(_reportFrom);
                        if (d != null) setState(() => _reportFrom = d);
                      },
                      icon: const Icon(Icons.calendar_today_rounded, size: 13),
                      label: Text(_reportFrom, style: hrMonoStyle(p, size: 11.5)),
                    ),
                    Text('to', style: GoogleFonts.inter(fontSize: 12, color: p.mute)),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final d = await _pickDate(_reportTo);
                        if (d != null) setState(() => _reportTo = d);
                      },
                      icon: const Icon(Icons.calendar_today_rounded, size: 13),
                      label: Text(_reportTo, style: hrMonoStyle(p, size: 11.5)),
                    ),
                    ChoiceChip(
                      label: const Text('Today'),
                      selected: _reportFrom == _reportTo && _reportTo == isoDateToday(),
                      onSelected: (_) => setState(() {
                        _reportFrom = isoDateToday();
                        _reportTo = isoDateToday();
                      }),
                    ),
                    ChoiceChip(
                      label: const Text('Last 7 Days'),
                      selected: _reportFrom == isoDateToday(DateTime.now().subtract(const Duration(days: 6))),
                      onSelected: (_) => setState(() {
                        _reportTo = isoDateToday();
                        _reportFrom = isoDateToday(DateTime.now().subtract(const Duration(days: 6)));
                      }),
                    ),
                    ChoiceChip(
                      label: const Text('This Month'),
                      selected: _reportFrom == isoDateToday(DateTime(DateTime.now().year, DateTime.now().month, 1)),
                      onSelected: (_) => setState(() {
                        final now = DateTime.now();
                        _reportFrom = isoDateToday(DateTime(now.year, now.month, 1));
                        _reportTo = isoDateToday(now);
                      }),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(14),
                child: LayoutBuilder(
                  builder: (ctx, box) {
                    final cols = box.maxWidth >= 640 ? 5 : 2;
                    final w = (box.maxWidth - (cols - 1) * 10) / cols;
                    return Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        SizedBox(width: w, child: HrKpiCard(label: 'Present', value: '${m.present}', valueColor: p.green, sub: 'Off/Leave: ${m.weeklyOff + m.paidLeave}')),
                        SizedBox(width: w, child: HrKpiCard(label: 'Half Days', value: '${m.half}', valueColor: p.blue, sub: '0.5x day')),
                        SizedBox(width: w, child: HrKpiCard(label: 'Absent', value: '${m.absent}', valueColor: p.red, sub: 'LOP days')),
                        SizedBox(width: w, child: HrKpiCard(label: 'Late Marks', value: '${m.late}', valueColor: p.amber, sub: '>10m grace')),
                        SizedBox(width: w, child: HrKpiCard(label: 'Total Hours', value: '${m.hours.toStringAsFixed(1)}h', sub: 'OT: ${m.ot.toStringAsFixed(1)}h')),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        HrCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.line))),
                child: Row(
                  children: [
                    Expanded(
                      child: Text('Day-by-Day Check-In / Out Log', style: hrHeadingStyle(p, size: 15)),
                    ),
                    HrPill(label: '${dayRecords.length} days', fg: p.ink2, bg: p.soft),
                  ],
                ),
              ),
              for (final item in dayRecords)
                _ReportDayTile(
                  dateIso: item.dateIso,
                  rec: item.rec,
                  shift: emp.shift,
                  onEdit: () => showEditAttendanceDialog(
                    context,
                    ref: ref,
                    emp: emp,
                    current: item.rec,
                    actorName: widget.user.fullName,
                  ),
                ),
            ],
          ),
        ),
      ],
    );

    if (isMobile) return content;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 310,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 0, 20),
            child: _DesktopEmployeePicker(
              employees: hr.employees,
              selectedId: emp.id,
              subtitleOf: (e) => e.designation,
              trailingOf: (e) => '${e.monthSummary.present}d P',
              onSelected: (id) => setState(() => _selectedReportEmpId = id),
            ),
          ),
        ),
        Expanded(child: content),
      ],
    );
  }

  List<String> _datesInRange(String fromIso, String toIso) {
    final start = DateTime.tryParse(fromIso) ?? DateTime.now();
    final end = DateTime.tryParse(toIso) ?? start;
    if (end.isBefore(start)) return [fromIso];
    final result = <String>[];
    var cur = start;
    var guard = 0;
    while (!cur.isAfter(end) && guard < 45) {
      result.add(isoDateToday(cur));
      cur = cur.add(const Duration(days: 1));
      guard++;
    }
    return result;
  }

  // ─── 4. SALARY & ADVANCE LEDGER ─────────────────────────────────────────────

  Widget _buildLedgerTab(
    HrPalette p,
    EmployeeHrState hr,
    bool isMobile,
    String companyName,
    bool canManageLedger,
  ) {
    if (hr.employees.isEmpty) {
      return Center(
        child: Text('Add employees first to manage salary & advances.', style: GoogleFonts.inter(color: p.mute)),
      );
    }
    final emp = hr.employees.where((e) => e.id == _selectedLedgerEmpId).firstOrNull ??
        hr.employees.first;
    final rawEntries = hr.ledgerFor(emp.id).where((r) => r.type != LedgerEntryType.accrual).toList();
    final stats = computeEmployeeLedgerStats(emp, rawEntries, hr.settings);

    final earnedEntry = EmployeeLedgerEntry(
      id: 'accrual_${emp.id}',
      employeeId: emp.id,
      dateIso: isoDateToday(),
      type: LedgerEntryType.accrual,
      title: hr.settings.autoAttendanceSalary
          ? 'Earned (${emp.monthSummary.present}P + ${emp.monthSummary.half}H · ${formatSalaryRate(emp)})'
          : 'Fixed Base Salary (${formatSalaryRate(emp)})',
      mode: hr.settings.autoAttendanceSalary ? 'Auto Attendance' : 'Fixed',
      credit: stats.earnedSalary,
    );
    final entries = [...rawEntries, earnedEntry]
        .where(
          (r) =>
              r.dateIso.compareTo(_ledgerFrom) >= 0 &&
              r.dateIso.compareTo(_ledgerTo) <= 0,
        )
        .toList();

    return ListView(
      padding: EdgeInsets.all(isMobile ? 12 : 20),
      children: [
        // Live Automation Status Bar
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: p.brandSoft,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: p.brand.withValues(alpha: 0.25)),
          ),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  HrPill(
                    label: 'Auto Attendance: ${hr.settings.autoAttendanceSalary ? 'ON' : 'OFF'}',
                    fg: hr.settings.autoAttendanceSalary ? p.green : p.ink2,
                    bg: hr.settings.autoAttendanceSalary ? p.greenSoft : p.soft,
                  ),
                  HrPill(
                    label: 'Auto Deduct Adv: ${hr.settings.autoDeductAdvance ? 'ON' : 'OFF'}',
                    fg: hr.settings.autoDeductAdvance ? p.green : p.amber,
                    bg: hr.settings.autoDeductAdvance ? p.greenSoft : p.amberSoft,
                  ),
                  HrPill(
                    label: 'Cash Sync: ${hr.settings.autoLogCashRegister ? 'ON' : 'OFF'}',
                    fg: hr.settings.autoLogCashRegister ? p.green : p.ink2,
                    bg: hr.settings.autoLogCashRegister ? p.greenSoft : p.soft,
                  ),
                ],
              ),
              OutlinedButton.icon(
                onPressed: () => setState(() => _tab = _HrTab.settings),
                icon: const Icon(Icons.tune_rounded, size: 15),
                label: const Text('Controls'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        // Sub-tabs + Action Buttons
        Wrap(
          spacing: 10,
          runSpacing: 10,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Wrap(
              spacing: 6,
              children: [
                _FilterChipTab(
                  label: 'Passbook Ledger',
                  active: _ledgerSubTab == 'passbook',
                  onTap: () => setState(() => _ledgerSubTab = 'passbook'),
                ),
                _FilterChipTab(
                  label: 'Monthly Payroll Sheet',
                  active: _ledgerSubTab == 'payroll',
                  onTap: () => setState(() => _ledgerSubTab = 'payroll'),
                ),
              ],
            ),
            if (canManageLedger)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => showPayslipDialog(
                      context,
                      emp: emp,
                      stats: stats,
                      settings: hr.settings,
                      companyName: companyName,
                    ),
                    icon: const Icon(Icons.receipt_long_rounded, size: 15),
                    label: const Text('Payslip'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => showLedgerEntryDialog(
                      context,
                      ref: ref,
                      companyId: widget.user.companyId,
                      initialEmpId: emp.id,
                      initialType: LedgerEntryType.advance,
                      actorName: widget.user.fullName,
                    ),
                    icon: const Icon(Icons.payments_rounded, size: 15),
                    label: const Text('+ Advance'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => showLedgerEntryDialog(
                      context,
                      ref: ref,
                      companyId: widget.user.companyId,
                      initialEmpId: emp.id,
                      initialType: LedgerEntryType.bonus,
                      actorName: widget.user.fullName,
                    ),
                    icon: const Icon(Icons.star_rounded, size: 15),
                    label: const Text('+ Bonus'),
                  ),
                  FilledButton.icon(
                    onPressed: () => showLedgerEntryDialog(
                      context,
                      ref: ref,
                      companyId: widget.user.companyId,
                      initialEmpId: emp.id,
                      initialType: LedgerEntryType.salaryPaid,
                      actorName: widget.user.fullName,
                    ),
                    style: FilledButton.styleFrom(backgroundColor: p.brand),
                    icon: const Icon(Icons.check_circle_rounded, size: 15),
                    label: const Text('Pay Salary'),
                  ),
                ],
              ),
          ],
        ),
        const SizedBox(height: 14),
        if (_ledgerSubTab == 'passbook')
          _buildPassbookPane(p, hr, emp, stats, entries, isMobile)
        else
          _buildPayrollSheet(p, hr, isMobile, companyName, canManageLedger),
      ],
    );
  }

  Widget _buildPassbookPane(
    HrPalette p,
    EmployeeHrState hr,
    EmployeeRecord emp,
    EmployeeLedgerStats stats,
    List<EmployeeLedgerEntry> entries,
    bool isMobile,
  ) {
    var running = 0.0;
    final passbookCol = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isMobile) ...[
          _MobileEmployeePicker(
            employees: hr.employees,
            selectedId: emp.id,
            onSelected: (id) => setState(() => _selectedLedgerEmpId = id),
          ),
          const SizedBox(height: 12),
        ],
        LayoutBuilder(
          builder: (ctx, box) {
            final cols = box.maxWidth >= 600 ? 4 : 2;
            final w = (box.maxWidth - (cols - 1) * 10) / cols;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                SizedBox(
                  width: w,
                  child: HrKpiCard(
                    label: emp.payType == EmployeePayType.daily ? 'Daily Rate' : 'Monthly Base',
                    value: formatSalaryRate(emp),
                    sub: 'Tap to revise ->',
                    onTap: () => showReviseSalaryDialog(
                      context,
                      ref: ref,
                      emp: emp,
                      actorName: widget.user.fullName,
                    ),
                  ),
                ),
                SizedBox(
                  width: w,
                  child: HrKpiCard(
                    label: 'Earned + Bonus',
                    value: formatRupees(stats.credits),
                    valueColor: p.blue,
                    sub: hr.settings.autoAttendanceSalary ? 'Auto Attendance' : 'Fixed Salary',
                  ),
                ),
                SizedBox(
                  width: w,
                  child: HrKpiCard(
                    label: 'Advances & Paid',
                    value: formatRupees(stats.advances + stats.deductions + stats.paid),
                    valueColor: p.red,
                    sub: 'Adv: ${formatRupees(stats.advances)}',
                  ),
                ),
                SizedBox(
                  width: w,
                  child: HrKpiCard(
                    label: 'Net Payable',
                    value: formatRupees(stats.netBalance),
                    valueColor: p.green,
                    accentBottomColor: p.green,
                    sub: hr.settings.autoDeductAdvance
                        ? 'After advance recovery'
                        : 'Advance not auto-deducted',
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        HrCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.line))),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${emp.name} — Passbook Ledger', style: hrHeadingStyle(p, size: 15.5)),
                        Text('Bank/UPI: ${emp.bankOrUpi}', style: hrMonoStyle(p, size: 11, color: p.mute, weight: FontWeight.w500)),
                      ],
                    ),
                    Wrap(
                      spacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () async {
                            final d = await _pickDate(_ledgerFrom);
                            if (d != null) setState(() => _ledgerFrom = d);
                          },
                          icon: const Icon(Icons.calendar_today_rounded, size: 13),
                          label: Text(_ledgerFrom, style: hrMonoStyle(p, size: 11)),
                        ),
                        Text('to', style: GoogleFonts.inter(fontSize: 11.5, color: p.mute)),
                        OutlinedButton.icon(
                          onPressed: () async {
                            final d = await _pickDate(_ledgerTo);
                            if (d != null) setState(() => _ledgerTo = d);
                          },
                          icon: const Icon(Icons.calendar_today_rounded, size: 13),
                          label: Text(_ledgerTo, style: hrMonoStyle(p, size: 11)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              for (final row in entries)
                Builder(
                  builder: (_) {
                    final effDebit = (row.type == LedgerEntryType.advance &&
                            !hr.settings.autoDeductAdvance)
                        ? 0.0
                        : row.debit;
                    running += row.credit - effDebit;
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.line))),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    HrPill(
                                      label: row.type.label,
                                      fg: row.credit > 0 ? p.green : p.red,
                                      bg: row.credit > 0 ? p.greenSoft : p.redSoft,
                                      fontSize: 10,
                                    ),
                                    Text(
                                      row.title,
                                      style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700, color: p.ink),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '${row.dateIso} · ${row.mode}${row.cashVoucherRef != null ? ' · #${row.cashVoucherRef}' : ''}',
                                  style: hrMonoStyle(p, size: 11, color: p.mute, weight: FontWeight.w500),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                row.credit > 0
                                    ? '+${formatRupees(row.credit)}'
                                    : (row.debit > 0 ? '-${formatRupees(row.debit)}' : '—'),
                                style: hrMonoStyle(
                                  p,
                                  size: 13,
                                  color: row.credit > 0 ? p.green : p.red,
                                ),
                              ),
                              Text(
                                'Bal: ${formatRupees(running)}',
                                style: hrMonoStyle(p, size: 11, color: p.mute, weight: FontWeight.w600),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ],
    );

    if (isMobile) return passbookCol;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 300,
          child: _DesktopEmployeePicker(
            employees: hr.employees,
            selectedId: emp.id,
            subtitleOf: (e) {
              final s = computeEmployeeLedgerStats(e, hr.ledgerFor(e.id), hr.settings);
              return '${formatSalaryRate(e)} · Adv ${formatRupees(s.advances)}';
            },
            trailingOf: (e) {
              final s = computeEmployeeLedgerStats(e, hr.ledgerFor(e.id), hr.settings);
              return formatRupees(s.netBalance);
            },
            onSelected: (id) => setState(() => _selectedLedgerEmpId = id),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(child: passbookCol),
      ],
    );
  }

  Widget _buildPayrollSheet(
    HrPalette p,
    EmployeeHrState hr,
    bool isMobile,
    String companyName,
    bool canManageLedger,
  ) {
    return HrCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.line))),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('All-Staff Monthly Payroll Sheet', style: hrHeadingStyle(p, size: 15.5)),
                Text(
                  'Auto-Attendance (${hr.settings.autoAttendanceSalary ? 'ON' : 'OFF'}) · Auto-Deduct Advances (${hr.settings.autoDeductAdvance ? 'ON' : 'OFF'})',
                  style: GoogleFonts.inter(fontSize: 11.5, color: p.mute),
                ),
              ],
            ),
          ),
          for (final e in hr.employees)
            Builder(
              builder: (_) {
                final s = computeEmployeeLedgerStats(e, hr.ledgerFor(e.id), hr.settings);
                final m = e.monthSummary;
                return Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.line))),
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          HrAvatar(initials: e.initials, accent: e.accentColor),
                          const SizedBox(width: 10),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(e.name, style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 13.5)),
                              Text('${e.designation} · ${m.present}P ${m.half}H ${m.absent}A', style: GoogleFonts.inter(fontSize: 11.5, color: p.mute)),
                            ],
                          ),
                        ],
                      ),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('Net: ${formatRupees(s.netBalance)}', style: hrMonoStyle(p, size: 14, color: p.green)),
                          ],
                        ),
                        OutlinedButton(
                          onPressed: () => showPayslipDialog(
                            context,
                            emp: e,
                            stats: s,
                            settings: hr.settings,
                            companyName: companyName,
                          ),
                          style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10), minimumSize: const Size(0, 32)),
                          child: const Text('Slip', style: TextStyle(fontSize: 11.5)),
                        ),
                        OutlinedButton(
                          onPressed: () => _openEmpLedger(e.id),
                          style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10), minimumSize: const Size(0, 32)),
                          child: const Text('Passbook', style: TextStyle(fontSize: 11.5)),
                        ),
                        if (canManageLedger)
                          FilledButton(
                            onPressed: () => showLedgerEntryDialog(
                              context,
                              ref: ref,
                              companyId: widget.user.companyId,
                              initialEmpId: e.id,
                              initialType: LedgerEntryType.salaryPaid,
                              actorName: widget.user.fullName,
                            ),
                            style: FilledButton.styleFrom(
                              backgroundColor: p.brand,
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              minimumSize: const Size(0, 32),
                            ),
                            child: const Text('Pay', style: TextStyle(fontSize: 11.5)),
                          ),
                      ],
                    ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  // ─── 5. ACTIVITY LOG ────────────────────────────────────────────────────────

  Widget _buildActivityTab(HrPalette p, EmployeeHrState hr, bool isMobile) {
    final list = hr.activityLog.where((a) {
      final matchCat = _activityFilter == 'all' || a.category.wire == _activityFilter;
      final matchDate = _activityDate.isEmpty || a.dateIso == _activityDate;
      return matchCat && matchDate;
    }).toList();

    return ListView(
      padding: EdgeInsets.all(isMobile ? 12 : 20),
      children: [
        HrCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.line))),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Audit & Activity Log', style: hrHeadingStyle(p, size: 15.5)),
                        Text('Every salary increase, check-in/out, advance & setting change', style: GoogleFonts.inter(fontSize: 11.5, color: p.mute)),
                      ],
                    ),
                    Wrap(
                      spacing: 6,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () async {
                            final d = await _pickDate(_activityDate.isEmpty ? isoDateToday() : _activityDate);
                            if (d != null) setState(() => _activityDate = d);
                          },
                          icon: const Icon(Icons.calendar_today_rounded, size: 13),
                          label: Text(_activityDate.isEmpty ? 'Filter Date' : _activityDate),
                        ),
                        if (_activityDate.isNotEmpty)
                          OutlinedButton(
                            onPressed: () => setState(() => _activityDate = ''),
                            child: const Text('All Dates'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                color: p.soft.withValues(alpha: 0.45),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _FilterChipTab(label: 'All (${hr.activityLog.length})', active: _activityFilter == 'all', onTap: () => setState(() => _activityFilter = 'all')),
                      const SizedBox(width: 6),
                      _FilterChipTab(label: 'Salary Revisions', active: _activityFilter == 'salary', onTap: () => setState(() => _activityFilter = 'salary')),
                      const SizedBox(width: 6),
                      _FilterChipTab(label: 'Check-In / Out', active: _activityFilter == 'attendance', onTap: () => setState(() => _activityFilter = 'attendance')),
                      const SizedBox(width: 6),
                      _FilterChipTab(label: 'Advances & Pay', active: _activityFilter == 'ledger', onTap: () => setState(() => _activityFilter = 'ledger')),
                      const SizedBox(width: 6),
                      _FilterChipTab(label: 'Controls', active: _activityFilter == 'settings', onTap: () => setState(() => _activityFilter = 'settings')),
                    ],
                  ),
                ),
              ),
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(28),
                  child: Center(
                    child: Text('No activity entries yet.', style: GoogleFonts.inter(color: p.mute)),
                  ),
                )
              else
                for (final a in list)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.line))),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _ActivityIcon(cat: a.category),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(a.title, style: GoogleFonts.inter(fontSize: 13.5, fontWeight: FontWeight.w700, color: p.ink)),
                              const SizedBox(height: 2),
                              Text(a.detail, style: GoogleFonts.inter(fontSize: 12, color: p.mute)),
                              const SizedBox(height: 4),
                              Text('${a.timeLabel} · ${a.actor}', style: hrMonoStyle(p, size: 10.5, color: p.mute, weight: FontWeight.w500)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
            ],
          ),
        ),
      ],
    );
  }

  // ─── 6. HR & PAYROLL ENABLE / DISABLE CONTROLS ──────────────────────────────

  Widget _buildSettingsTab(HrPalette p, EmployeeHrState hr, bool isMobile) {
    final s = hr.settings;
    final notifier = ref.read(employeeHrProvider(widget.user.companyId).notifier);

    final controlsCard = HrCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.line))),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Automation & Visibility Controls', style: hrHeadingStyle(p, size: 15.5)),
                Text('Enable or disable rules — changes take effect immediately across Ledger & Staff Login', style: GoogleFonts.inter(fontSize: 11.5, color: p.mute)),
              ],
            ),
          ),
          _SettingSwitchRow(
            title: 'Auto-Calculate Salary from Attendance (Daily / Monthly)',
            subtitle: 'ON: Computes earned pay from Present, Half-Day, Weekly Off & Paid Leave. OFF: Uses fixed base salary.',
            value: s.autoAttendanceSalary,
            onChanged: (v) => notifier.updateSettings(
              s.copyWith(autoAttendanceSalary: v),
              changedLabel: 'Auto-Attendance Salary',
              newValue: v,
              actorName: widget.user.fullName,
            ),
          ),
          _SettingSwitchRow(
            title: 'Auto-Deduct Advances from Net Payable',
            subtitle: 'ON: Deducts pending advances automatically in Ledger & Payroll. OFF: Advances stay separate.',
            value: s.autoDeductAdvance,
            onChanged: (v) => notifier.updateSettings(
              s.copyWith(autoDeductAdvance: v),
              changedLabel: 'Auto-Deduct Advances',
              newValue: v,
              actorName: widget.user.fullName,
            ),
          ),
          _SettingSwitchRow(
            title: 'Auto-Log Cash Advances & Salary Payouts to Cash Register',
            subtitle: 'ON: Cash payouts automatically post a Cash Out voucher into today’s Cash Register shift.',
            value: s.autoLogCashRegister,
            onChanged: (v) => notifier.updateSettings(
              s.copyWith(autoLogCashRegister: v),
              changedLabel: 'Cash Register Auto-Sync',
              newValue: v,
              actorName: widget.user.fullName,
            ),
          ),
          _SettingSwitchRow(
            title: 'Enable Top-Bar Quick Check-In / Check-Out Kiosk',
            subtitle: 'Shows the top-bar Staff Check In / Out option across POS, Tables & Admin.',
            value: s.topBarKioskEnabled,
            onChanged: (v) => notifier.updateSettings(
              s.copyWith(topBarKioskEnabled: v),
              changedLabel: 'Top-Bar Kiosk',
              newValue: v,
              actorName: widget.user.fullName,
            ),
          ),
          _SettingSwitchRow(
            title: 'Allow Employee Self-Login to View Own Salary Ledger',
            subtitle: 'Recommended OFF: Staff login shows ONLY Check-In / Check-Out & Today’s shift.',
            value: s.staffCanViewLedger,
            onChanged: (v) => notifier.updateSettings(
              s.copyWith(staffCanViewLedger: v),
              changedLabel: 'Staff Personal Ledger Visibility',
              newValue: v,
              actorName: widget.user.fullName,
            ),
          ),
        ],
      ),
    );

    final cashCard = HrCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.line))),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Cash Register Auto-Sync Feed', style: hrHeadingStyle(p, size: 15.5)),
                      Text('Vouchers created on Cash Advances / Salary payouts', style: GoogleFonts.inter(fontSize: 11.5, color: p.mute)),
                    ],
                  ),
                ),
                HrPill(
                  label: s.autoLogCashRegister ? 'Sync ON' : 'Sync OFF',
                  fg: s.autoLogCashRegister ? p.green : p.amber,
                  bg: s.autoLogCashRegister ? p.greenSoft : p.amberSoft,
                ),
              ],
            ),
          ),
          if (hr.cashVouchers.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Center(
                child: Text('No Cash Register HR vouchers posted yet.', style: GoogleFonts.inter(color: p.mute)),
              ),
            )
          else
            for (final v in hr.cashVouchers)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.line))),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${v.id} · ${v.employeeName}', style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 13)),
                          Text('${v.dateIso} · ${v.kind}', style: hrMonoStyle(p, size: 11, color: p.mute, weight: FontWeight.w500)),
                        ],
                      ),
                    ),
                    Text('-${formatRupees(v.amount)}', style: hrMonoStyle(p, size: 13, color: p.red)),
                  ],
                ),
              ),
        ],
      ),
    );

    return ListView(
      padding: EdgeInsets.all(isMobile ? 12 : 20),
      children: isMobile
          ? [controlsCard, const SizedBox(height: 14), cashCard]
          : [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: controlsCard),
                  const SizedBox(width: 16),
                  Expanded(child: cashCard),
                ],
              ),
            ],
    );
  }
}

// ─── SUPPORTING RESPONSIVE SUB-WIDGETS ────────────────────────────────────────

class _TabPillButton extends StatelessWidget {
  const _TabPillButton({
    required this.icon,
    required this.label,
    required this.active,
    this.badge,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final String? badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = HrPalette.of(context);
    return Material(
      color: active ? p.brandSoft : p.card,
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(11),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: active ? p.brand : p.line,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: active ? p.brand : p.mute),
              const SizedBox(width: 6),
              Text(
                label,
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                  color: active ? p.brand : p.ink2,
                ),
              ),
              if (badge != null) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: active ? p.brand : p.soft2,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    badge!,
                    style: GoogleFonts.inter(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: active ? Colors.white : p.ink2,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _FilterChipTab extends StatelessWidget {
  const _FilterChipTab({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = HrPalette.of(context);
    return Material(
      color: active ? p.card : Colors.transparent,
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(9),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: active ? p.brand : p.line),
          ),
          child: Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: active ? p.brand : p.mute,
            ),
          ),
        ),
      ),
    );
  }
}

class _MobileAttendanceCard extends StatelessWidget {
  const _MobileAttendanceCard({
    required this.emp,
    required this.rec,
    required this.onClock,
    required this.onEdit,
    required this.onLedger,
  });

  final EmployeeRecord emp;
  final EmployeeAttendanceRecord rec;
  final ValueChanged<bool> onClock;
  final VoidCallback onEdit;
  final VoidCallback onLedger;

  @override
  Widget build(BuildContext context) {
    final p = HrPalette.of(context);
    final isIn = rec.isCheckedIn;
    final isOut = rec.isCheckedOut;
    final (lbl, fg, bg) = switch (rec.status) {
      AttendanceStatus.checkedIn => ('On Floor (In)', p.green, p.greenSoft),
      AttendanceStatus.checkedOut => ('Checked Out', p.blue, p.blueSoft),
      AttendanceStatus.weeklyOff => ('Weekly Off', p.purple, p.purpleSoft),
      AttendanceStatus.paidLeave => ('Paid Leave', p.teal, p.tealSoft),
      AttendanceStatus.notIn => ('Not In', p.amber, p.amberSoft),
    };

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.line))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              HrAvatar(initials: emp.initials, accent: emp.accentColor),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(emp.name, style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 14)),
                    Text('${emp.designation} · ${emp.code}', style: GoogleFonts.inter(fontSize: 11.5, color: p.mute)),
                  ],
                ),
              ),
              HrPill(label: lbl, fg: fg, bg: bg),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: _miniTime(p, 'Check-In', rec.checkIn ?? '—')),
              Expanded(child: _miniTime(p, 'Check-Out', isIn ? 'Not Out' : (rec.checkOut ?? '—'), color: isIn ? p.amber : null)),
              Expanded(child: _miniTime(p, 'Duration', rec.duration)),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (isIn)
                OutlinedButton(
                  onPressed: () => onClock(false),
                  style: OutlinedButton.styleFrom(foregroundColor: p.red),
                  child: const Text('Force Out'),
                )
              else if (!rec.isLeaveOrOff)
                FilledButton(
                  onPressed: () => onClock(true),
                  style: FilledButton.styleFrom(backgroundColor: p.green),
                  child: Text(isOut ? 'Split In' : 'Check In'),
                ),
              OutlinedButton(onPressed: onEdit, child: const Text('Edit Time')),
              OutlinedButton(onPressed: onLedger, child: const Text('Ledger')),
            ],
          ),
        ],
      ),
    );
  }

  Widget _miniTime(HrPalette p, String k, String v, {Color? color}) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(k.toUpperCase(), style: GoogleFonts.inter(fontSize: 9.5, fontWeight: FontWeight.w700, color: p.mute)),
      Text(v, style: hrMonoStyle(p, size: 12.5, color: color ?? p.ink)),
    ],
  );
}

class _MobileEmployeeCard extends StatelessWidget {
  const _MobileEmployeeCard({
    required this.emp,
    required this.stats,
    required this.maskKyc,
    required this.canEdit,
    required this.onEdit,
    required this.onRevisePay,
    required this.onKyc,
    required this.onLedger,
  });

  final EmployeeRecord emp;
  final EmployeeLedgerStats stats;
  final bool maskKyc;
  final bool canEdit;
  final VoidCallback onEdit;
  final VoidCallback onRevisePay;
  final VoidCallback onKyc;
  final VoidCallback onLedger;

  @override
  Widget build(BuildContext context) {
    final p = HrPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.line))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              HrAvatar(initials: emp.initials, accent: emp.accentColor),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(emp.name, style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 14)),
                    Text('${emp.designation} · Off: ${emp.weeklyOff}', style: GoogleFonts.inter(fontSize: 11.5, color: p.mute)),
                  ],
                ),
              ),
              Text(formatSalaryRate(emp), style: hrMonoStyle(p, size: 13)),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              HrPill(label: 'Aadhaar: ${maskAadhaarNumber(emp.aadhaar, masked: maskKyc)}', fg: p.ink2, bg: p.soft, fontSize: 10),
              HrPill(label: 'PAN: ${emp.pan}', fg: emp.pan == 'PENDING' ? p.amber : p.ink2, bg: emp.pan == 'PENDING' ? p.amberSoft : p.soft, fontSize: 10),
              HrPill(label: '${emp.docsCount}/3 Docs', fg: emp.docsCount == 3 ? p.green : p.amber, bg: emp.docsCount == 3 ? p.greenSoft : p.amberSoft, fontSize: 10),
              HrPill(label: 'Adv: ${formatRupees(stats.advances)}', fg: p.red, bg: p.redSoft, fontSize: 10),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (canEdit) OutlinedButton(onPressed: onEdit, child: const Text('Edit')),
              if (canEdit) OutlinedButton(onPressed: onRevisePay, child: const Text('Revise Pay')),
              OutlinedButton(onPressed: onKyc, child: const Text('KYC')),
              FilledButton(
                onPressed: onLedger,
                style: FilledButton.styleFrom(backgroundColor: p.brand),
                child: const Text('Ledger'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DesktopEmployeePicker extends StatelessWidget {
  const _DesktopEmployeePicker({
    required this.employees,
    required this.selectedId,
    required this.subtitleOf,
    required this.trailingOf,
    required this.onSelected,
  });

  final List<EmployeeRecord> employees;
  final String selectedId;
  final String Function(EmployeeRecord) subtitleOf;
  final String Function(EmployeeRecord) trailingOf;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final p = HrPalette.of(context);
    return HrCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.line))),
            child: Text('Select Employee', style: hrHeadingStyle(p, size: 15)),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 540),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(10),
              children: [
                for (final e in employees)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Material(
                      color: e.id == selectedId ? p.brandSoft : p.card,
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        onTap: () => onSelected(e.id),
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: e.id == selectedId ? p.brand : p.line),
                          ),
                          child: Row(
                            children: [
                              HrAvatar(initials: e.initials, accent: e.accentColor, size: 32),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 13)),
                                    Text(subtitleOf(e), maxLines: 1, overflow: TextOverflow.ellipsis, style: GoogleFonts.inter(fontSize: 11, color: p.mute)),
                                  ],
                                ),
                              ),
                              Text(trailingOf(e), style: hrMonoStyle(p, size: 11.5)),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MobileEmployeePicker extends StatelessWidget {
  const _MobileEmployeePicker({
    required this.employees,
    required this.selectedId,
    required this.onSelected,
  });

  final List<EmployeeRecord> employees;
  final String selectedId;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final p = HrPalette.of(context);
    return HrCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: DropdownButtonFormField<String>(
        initialValue: selectedId,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: 'Selected Employee',
          isDense: true,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        ),
        items: [
          for (final e in employees)
            DropdownMenuItem(
              value: e.id,
              child: Text('${e.name} (${e.designation})', style: GoogleFonts.inter(color: p.ink)),
            ),
        ],
        onChanged: (v) {
          if (v != null) onSelected(v);
        },
      ),
    );
  }
}

class _ReportDayTile extends StatelessWidget {
  const _ReportDayTile({
    required this.dateIso,
    required this.rec,
    required this.shift,
    required this.onEdit,
  });

  final String dateIso;
  final EmployeeAttendanceRecord rec;
  final String shift;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final p = HrPalette.of(context);
    final (lbl, fg, bg) = switch (rec.status) {
      AttendanceStatus.checkedIn => ('On Floor', p.green, p.greenSoft),
      AttendanceStatus.checkedOut => ('Checked Out', p.blue, p.blueSoft),
      AttendanceStatus.weeklyOff => ('Weekly Off', p.purple, p.purpleSoft),
      AttendanceStatus.paidLeave => ('Paid Leave', p.teal, p.tealSoft),
      AttendanceStatus.notIn => ('Not In', p.amber, p.amberSoft),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.line))),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(dateIso, style: hrMonoStyle(p, size: 12.5)),
                Text(
                  'In: ${rec.checkIn ?? '—'} · Out: ${rec.isCheckedIn ? 'Still In' : (rec.checkOut ?? '—')} · ${rec.duration}',
                  style: GoogleFonts.inter(fontSize: 11.5, color: p.mute),
                ),
              ],
            ),
          ),
          HrPill(label: lbl, fg: fg, bg: bg, fontSize: 10.5),
          const SizedBox(width: 8),
          IconButton(
            onPressed: onEdit,
            icon: Icon(Icons.edit_rounded, size: 17, color: p.mute),
            tooltip: 'Edit Punch / Leave',
          ),
        ],
      ),
    );
  }
}

class _ActivityIcon extends StatelessWidget {
  const _ActivityIcon({required this.cat});
  final HrActivityCategory cat;

  @override
  Widget build(BuildContext context) {
    final p = HrPalette.of(context);
    final (ico, fg, bg) = switch (cat) {
      HrActivityCategory.salary => (Icons.trending_up_rounded, p.purple, p.purpleSoft),
      HrActivityCategory.attendance => (Icons.access_time_filled_rounded, p.green, p.greenSoft),
      HrActivityCategory.ledger => (Icons.payments_rounded, p.brand, p.brandSoft),
      HrActivityCategory.settings => (Icons.tune_rounded, p.blue, p.blueSoft),
    };
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
      child: Icon(ico, size: 17, color: fg),
    );
  }
}

class _SettingSwitchRow extends StatelessWidget {
  const _SettingSwitchRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = HrPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.line))),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: GoogleFonts.inter(fontSize: 13.5, fontWeight: FontWeight.w700, color: p.ink)),
                const SizedBox(height: 3),
                Text(subtitle, style: GoogleFonts.inter(fontSize: 11.5, color: p.mute)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Switch.adaptive(
            value: value,
            activeTrackColor: p.green,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}
