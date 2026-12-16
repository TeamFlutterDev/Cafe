import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:uuid/uuid.dart';

import '../../../core/widgets/money_text.dart';
import '../../../models/employee_hr.dart';
import '../../../providers/employee_hr_provider.dart';
import 'employee_hr_theme.dart';

Future<T?> _showResponsiveModal<T>(
  BuildContext context, {
  required Widget child,
  double maxWidth = 680,
}) {
  final isCompact = MediaQuery.sizeOf(context).width < 640;
  if (isCompact) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: DraggableScrollableSheet(
          initialChildSize: 0.9,
          minChildSize: 0.55,
          maxChildSize: 0.96,
          expand: false,
          builder: (_, __) => child,
        ),
      ),
    );
  }
  return showDialog<T>(
    context: context,
    builder: (_) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: 760),
        child: child,
      ),
    ),
  );
}

class _ModalFrame extends StatelessWidget {
  const _ModalFrame({
    required this.title,
    required this.subtitle,
    required this.body,
    required this.footer,
  });

  final String title;
  final String subtitle;
  final Widget body;
  final List<Widget> footer;

  @override
  Widget build(BuildContext context) {
    final p = HrPalette.of(context);
    final isCompact = MediaQuery.sizeOf(context).width < 640;
    return HrTheme(
      child: Container(
      decoration: BoxDecoration(
        color: p.panel,
        borderRadius: isCompact
            ? const BorderRadius.vertical(top: Radius.circular(24))
            : BorderRadius.circular(22),
        border: Border.all(color: p.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(18, 14, 12, 14),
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
                      Text(title, style: hrHeadingStyle(p, size: 19)),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: GoogleFonts.inter(fontSize: 14, color: p.mute),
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
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(18),
              child: body,
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
            decoration: BoxDecoration(
              color: p.card,
              border: Border(top: BorderSide(color: p.line)),
            ),
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: 10,
              runSpacing: 8,
              children: footer,
            ),
          ),
        ],
      ),
      ),
    );
  }
}

// ─── 1. ADD / EDIT EMPLOYEE DIALOG ────────────────────────────────────────────

Future<void> showAddEditEmployeeDialog(
  BuildContext context, {
  required WidgetRef ref,
  required String companyId,
  required String actorName,
  EmployeeRecord? existing,
}) {
  return _showResponsiveModal<void>(
    context,
    maxWidth: 740,
    child: _EmployeeFormModal(
      companyId: companyId,
      actorName: actorName,
      existing: existing,
    ),
  );
}

class _EmployeeFormModal extends ConsumerStatefulWidget {
  const _EmployeeFormModal({
    required this.companyId,
    required this.actorName,
    this.existing,
  });

  final String companyId;
  final String actorName;
  final EmployeeRecord? existing;

  @override
  ConsumerState<_EmployeeFormModal> createState() => _EmployeeFormModalState();
}

class _EmployeeFormModalState extends ConsumerState<_EmployeeFormModal> {
  static const _designations = [
    'Head Barista',
    'Barista',
    'Head Chef',
    'Kitchen Helper',
    'Waiter / Steward',
    'Cashier',
    'Store Manager',
    'Store Admin',
    'Housekeeping',
    'Staff',
  ];
  static const _departments = [
    'Beverage Bar',
    'Kitchen',
    'Floor Service',
    'Cash Counter',
    'Management',
  ];
  static const _shifts = [
    'Morning (08:00 – 16:00)',
    'General (09:00 – 18:00)',
    'Evening (14:00 – 22:30)',
    'Full Shift (10:00 – 21:00)',
  ];
  static const _weekDays = [
    'None',
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  late final TextEditingController _nameCtrl;
  late final TextEditingController _codeCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _aadhaarCtrl;
  late final TextEditingController _panCtrl;
  late final TextEditingController _dojCtrl;
  late final TextEditingController _emergencyCtrl;
  late final TextEditingController _salaryCtrl;
  late final TextEditingController _pinCtrl;
  late final TextEditingController _bankCtrl;

  late String _designation;
  late String _department;
  late String _shift;
  late String _weeklyOff;
  late bool _isActive;
  late EmployeePayType _payType;
  late bool _loginEnabled;
  late bool _docPhoto;
  late bool _docAadhaar;
  late bool _docPan;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    final hr = ref.read(employeeHrProvider(widget.companyId));
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _codeCtrl = TextEditingController(
      text: e?.code ?? 'EMP-${(hr.employees.length + 1).toString().padLeft(3, '0')}',
    );
    _phoneCtrl = TextEditingController(text: e?.phone ?? '');
    _aadhaarCtrl = TextEditingController(
      text: e == null || e.aadhaar == 'PENDING' ? '' : e.aadhaar,
    );
    _panCtrl = TextEditingController(
      text: e == null || e.pan == 'PENDING' ? '' : e.pan,
    );
    _dojCtrl = TextEditingController(text: e?.doj ?? isoDateToday());
    _emergencyCtrl = TextEditingController(
      text: e == null || e.emergencyContact == '—' ? '' : e.emergencyContact,
    );
    _salaryCtrl = TextEditingController(
      text: (e?.salary ?? 16000).round().toString(),
    );
    _pinCtrl = TextEditingController(text: e?.pin ?? '1234');
    _bankCtrl = TextEditingController(text: e?.bankOrUpi ?? '');

    _designation = _designations.contains(e?.designation)
        ? e!.designation
        : 'Barista';
    _department = _departments.contains(e?.department)
        ? e!.department
        : 'Beverage Bar';
    _shift = _shifts.contains(e?.shift) ? e!.shift : _shifts[1];
    _weeklyOff = _weekDays.contains(e?.weeklyOff) ? e!.weeklyOff : 'Tuesday';
    _isActive = e?.isActive ?? true;
    _payType = e?.payType ?? EmployeePayType.monthly;
    _loginEnabled = e?.loginEnabled ?? true;
    _docPhoto = e?.hasPhotoDoc ?? false;
    _docAadhaar = e?.hasAadhaarDoc ?? false;
    _docPan = e?.hasPanDoc ?? false;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _codeCtrl.dispose();
    _phoneCtrl.dispose();
    _aadhaarCtrl.dispose();
    _panCtrl.dispose();
    _dojCtrl.dispose();
    _emergencyCtrl.dispose();
    _salaryCtrl.dispose();
    _pinCtrl.dispose();
    _bankCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = HrPalette.of(context);
    final isNew = widget.existing == null;

    return _ModalFrame(
      title: isNew ? 'Add New Employee' : 'Edit Employee — ${widget.existing!.name}',
      subtitle: 'Profile, KYC (Aadhaar / PAN), Docs, Weekly Off & Daily/Monthly Salary',
      body: LayoutBuilder(
        builder: (ctx, box) {
          final twoCol = box.maxWidth >= 500;
          Widget pair(Widget a, Widget b) => twoCol
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: a),
                    const SizedBox(width: 12),
                    Expanded(child: b),
                  ],
                )
              : Column(
                  children: [a, const SizedBox(height: 10), b],
                );

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _sectionLabel(p, '1. Basic Identity & Role'),
              const SizedBox(height: 10),
              pair(
                _textField('Full Name *', _nameCtrl, hint: 'e.g. Priya Nair'),
                _textField('Employee Code *', _codeCtrl, hint: 'EMP-007', mono: true),
              ),
              const SizedBox(height: 10),
              pair(
                _drop('Designation *', _designation, _designations, (v) => setState(() => _designation = v)),
                _drop('Department', _department, _departments, (v) => setState(() => _department = v)),
              ),
              const SizedBox(height: 10),
              pair(
                _textField('Phone / WhatsApp *', _phoneCtrl, hint: '98765 43210', mono: true, keyboard: TextInputType.phone),
                _drop('Shift Timing', _shift, _shifts, (v) => setState(() => _shift = v)),
              ),
              const SizedBox(height: 10),
              pair(
                _drop('Weekly Off Day', _weeklyOff, _weekDays, (v) => setState(() => _weeklyOff = v)),
                DropdownButtonFormField<bool>(
                  initialValue: _isActive,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Employment Status',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: true, child: Text('Active (On Rolls)')),
                    DropdownMenuItem(value: false, child: Text('Inactive / Relieved')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _isActive = v);
                  },
                ),
              ),
              const SizedBox(height: 16),
              _sectionLabel(p, '2. KYC, Compliance & Document Uploads'),
              const SizedBox(height: 10),
              pair(
                _textField('Aadhaar Number (12 Digits)', _aadhaarCtrl, hint: '4512 8890 1234', mono: true),
                _textField('PAN Number', _panCtrl, hint: 'ABCDE1234F', mono: true, caps: TextCapitalization.characters),
              ),
              const SizedBox(height: 10),
              pair(
                _dateField('Date of Joining', _dojCtrl),
                _textField('Emergency Contact', _emergencyCtrl, hint: 'Ramesh (Father) · 98450 11223'),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _DocChip(
                    label: 'Staff Photo',
                    icon: Icons.photo_camera_rounded,
                    uploaded: _docPhoto,
                    onTap: () => setState(() => _docPhoto = !_docPhoto),
                  ),
                  _DocChip(
                    label: 'Aadhaar Scan',
                    icon: Icons.badge_rounded,
                    uploaded: _docAadhaar,
                    onTap: () => setState(() => _docAadhaar = !_docAadhaar),
                  ),
                  _DocChip(
                    label: 'PAN Scan',
                    icon: Icons.credit_card_rounded,
                    uploaded: _docPan,
                    onTap: () => setState(() => _docPan = !_docPan),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _sectionLabel(p, '3. Salary (Daily / Monthly), Bank & POS Login'),
              const SizedBox(height: 10),
              pair(
                DropdownButtonFormField<EmployeePayType>(
                  initialValue: _payType,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Salary Basis *',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final t in EmployeePayType.values)
                      DropdownMenuItem(value: t, child: Text(t.label)),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _payType = v);
                  },
                ),
                _textField('Base Rate / Salary (₹) *', _salaryCtrl, hint: '18000', mono: true, keyboard: TextInputType.number),
              ),
              const SizedBox(height: 10),
              pair(
                _textField('4-Digit Quick Check-In PIN', _pinCtrl, hint: '1234', mono: true, keyboard: TextInputType.number),
                _textField('Bank A/C & IFSC (or UPI ID)', _bankCtrl, hint: 'HDFC ···4412 / name@okaxis', mono: true),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<bool>(
                initialValue: _loginEnabled,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'POS App Login Access',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: true, child: Text('Enabled (Can Login & Self Check-In)')),
                  DropdownMenuItem(value: false, child: Text('Kiosk Only (Top-Bar Name Check-In)')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _loginEnabled = v);
                },
              ),
            ],
          );
        },
      ),
      footer: [
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: _submit,
          style: FilledButton.styleFrom(backgroundColor: p.brand),
          icon: const Icon(Icons.save_rounded),
          label: const Text('Save Employee'),
        ),
      ],
    );
  }

  Widget _sectionLabel(HrPalette p, String text) => Container(
    padding: const EdgeInsets.only(top: 6),
    decoration: BoxDecoration(
      border: Border(top: BorderSide(color: p.line)),
    ),
    child: Text(
      text.toUpperCase(),
      style: GoogleFonts.inter(
        fontSize: 13,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.7,
        color: p.brand,
      ),
    ),
  );

  Widget _textField(
    String label,
    TextEditingController ctrl, {
    String? hint,
    bool mono = false,
    TextInputType? keyboard,
    TextCapitalization caps = TextCapitalization.words,
  }) => TextField(
    controller: ctrl,
    keyboardType: keyboard,
    textCapitalization: caps,
    style: mono ? GoogleFonts.jetBrainsMono(fontSize: 15) : null,
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      isDense: true,
      border: const OutlineInputBorder(),
    ),
  );

  Widget _dateField(String label, TextEditingController ctrl) => TextField(
    controller: ctrl,
    readOnly: true,
    onTap: () async {
      final initial = DateTime.tryParse(ctrl.text) ?? DateTime.now();
      final picked = await showDatePicker(
        context: context,
        initialDate: initial,
        firstDate: DateTime(2015),
        lastDate: DateTime(2035),
      );
      if (picked != null) {
        ctrl.text = isoDateToday(picked);
      }
    },
    decoration: InputDecoration(
      labelText: label,
      isDense: true,
      suffixIcon: const Icon(Icons.calendar_today_rounded, size: 16),
      border: const OutlineInputBorder(),
    ),
  );

  Widget _drop(
    String label,
    String value,
    List<String> options,
    ValueChanged<String> onChanged,
  ) => DropdownButtonFormField<String>(
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(
      labelText: label,
      isDense: true,
      border: const OutlineInputBorder(),
    ),
    items: [for (final o in options) DropdownMenuItem(value: o, child: Text(o))],
    onChanged: (v) {
      if (v != null) onChanged(v);
    },
  );

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter employee full name')),
      );
      return;
    }
    final existing = widget.existing;
    final salary = double.tryParse(_salaryCtrl.text.trim()) ??
        (_payType == EmployeePayType.daily ? 500 : 15000);
    final pan = _panCtrl.text.trim().toUpperCase();
    final aadhaar = _aadhaarCtrl.text.trim();
    final record = EmployeeRecord(
      id: existing?.id ?? 'emp_${const Uuid().v4()}',
      companyId: widget.companyId,
      code: _codeCtrl.text.trim().isEmpty
          ? 'EMP-001'
          : _codeCtrl.text.trim(),
      name: name,
      designation: _designation,
      department: _department,
      phone: _phoneCtrl.text.trim(),
      shift: _shift,
      weeklyOff: _weeklyOff,
      doj: _dojCtrl.text.trim().isEmpty ? isoDateToday() : _dojCtrl.text.trim(),
      isActive: _isActive,
      leftDate: !_isActive ? (existing?.leftDate ?? isoDateToday()) : null,
      aadhaar: aadhaar.isEmpty ? 'PENDING' : aadhaar,
      pan: pan.isEmpty ? 'PENDING' : pan,
      hasPhotoDoc: _docPhoto,
      hasAadhaarDoc: _docAadhaar,
      hasPanDoc: _docPan,
      bankOrUpi: _bankCtrl.text.trim().isEmpty
          ? 'Cash Payout'
          : _bankCtrl.text.trim(),
      emergencyContact: _emergencyCtrl.text.trim().isEmpty
          ? '—'
          : _emergencyCtrl.text.trim(),
      payType: _payType,
      salary: salary,
      pin: _pinCtrl.text.trim().isEmpty ? '1234' : _pinCtrl.text.trim(),
      loginEnabled: _loginEnabled,
      linkedUserId: existing?.linkedUserId,
      linkedUsername: _loginEnabled
          ? (existing?.linkedUsername ??
                '${name.toLowerCase().split(' ').first}.staff')
          : null,
      accentHex: existing?.accentHex ?? 0xFFEA580C,
      monthSummary: existing?.monthSummary ?? const EmployeeMonthSummary(),
    );

    await ref
        .read(employeeHrProvider(widget.companyId).notifier)
        .upsertEmployee(
          record,
          isNew: existing == null,
          actorName: widget.actorName,
        );
    if (mounted) Navigator.of(context).pop();
  }
}

class _DocChip extends StatelessWidget {
  const _DocChip({
    required this.label,
    required this.icon,
    required this.uploaded,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool uploaded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = HrPalette.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(11),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: uploaded ? p.greenSoft : p.soft,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: uploaded ? p.green : p.lineStrong),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: uploaded ? p.green : p.mute),
            const SizedBox(width: 6),
            Text(
              uploaded ? '$label (Attached)' : 'Attach $label',
              style: GoogleFonts.inter(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: uploaded ? p.green : p.ink2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── 2. EMPLOYEE KYC DETAIL DIALOG ────────────────────────────────────────────

Future<void> showEmployeeDetailDialog(
  BuildContext context, {
  required EmployeeRecord emp,
  required EmployeeLedgerStats stats,
  required VoidCallback onOpenLedger,
  required VoidCallback onEdit,
}) {
  final p = HrPalette.of(context);
  return _showResponsiveModal<void>(
    context,
    maxWidth: 680,
    child: _ModalFrame(
      title: emp.name,
      subtitle: '${emp.code} · ${emp.designation} (${emp.department}) · ${emp.isActive ? 'Active' : 'Relieved ${emp.leftDate ?? ''}'}',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (ctx, box) {
              final twoCol = box.maxWidth >= 480;
              final workCard = HrCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('WORK & POS LOGIN', style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w800, color: p.mute)),
                    const SizedBox(height: 8),
                    _kv('Shift', emp.shift),
                    _kv('Weekly Off', emp.weeklyOff),
                    _kv('Phone', emp.phone),
                    _kv('Joined', emp.doj),
                    if (!emp.isActive && emp.leftDate != null)
                      _kv('Left Date', emp.leftDate!),
                    _kv('POS Login', emp.loginEnabled ? (emp.linkedUsername ?? 'Enabled') : 'Kiosk Only'),
                    _kv('Kiosk PIN', emp.pin),
                  ],
                ),
              );
              final kycCard = HrCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('KYC, BANK & DOCS', style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w800, color: p.mute)),
                    const SizedBox(height: 8),
                    _kv('Aadhaar', emp.aadhaar),
                    _kv('PAN', emp.pan),
                    _kv('Bank / UPI', emp.bankOrUpi),
                    _kv('Emergency', emp.emergencyContact),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        HrPill(
                          label: emp.hasPhotoDoc ? 'Photo Attached' : 'Photo Missing',
                          fg: emp.hasPhotoDoc ? p.green : p.amber,
                          bg: emp.hasPhotoDoc ? p.greenSoft : p.amberSoft,
                          fontSize: 12.5,
                        ),
                        HrPill(
                          label: emp.hasAadhaarDoc ? 'Aadhaar Doc' : 'Aadhaar Missing',
                          fg: emp.hasAadhaarDoc ? p.green : p.amber,
                          bg: emp.hasAadhaarDoc ? p.greenSoft : p.amberSoft,
                          fontSize: 12.5,
                        ),
                        HrPill(
                          label: emp.hasPanDoc ? 'PAN Doc' : 'PAN Missing',
                          fg: emp.hasPanDoc ? p.green : p.amber,
                          bg: emp.hasPanDoc ? p.greenSoft : p.amberSoft,
                          fontSize: 12.5,
                        ),
                      ],
                    ),
                  ],
                ),
              );
              if (!twoCol) {
                return Column(children: [workCard, const SizedBox(height: 10), kycCard]);
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: workCard),
                  const SizedBox(width: 12),
                  Expanded(child: kycCard),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          HrCard(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('PAY SUMMARY', style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w800, color: p.mute)),
                      const SizedBox(height: 4),
                      MoneyText(
                        'Rate: ${formatSalaryRate(emp)} · Advances: ${formatRupees(stats.advances)}',
                        style: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w600, color: p.ink),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('NET BALANCE', style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w800, color: p.mute)),
                    MoneyText(
                      formatRupees(stats.netBalance),
                      style: hrMonoStyle(p, size: 22, color: p.green),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
      footer: [
        OutlinedButton(
          onPressed: () {
            Navigator.of(context).pop();
            onEdit();
          },
          child: const Text('Edit Profile'),
        ),
        FilledButton(
          onPressed: () {
            Navigator.of(context).pop();
            onOpenLedger();
          },
          style: FilledButton.styleFrom(backgroundColor: p.brand),
          child: const Text('Open Salary Ledger'),
        ),
      ],
    ),
  );
}

Widget _kv(String k, String v) => Padding(
  padding: const EdgeInsets.only(bottom: 5),
  child: RichText(
    text: TextSpan(
      style: GoogleFonts.inter(fontSize: 14, color: const Color(0xFF57534E)),
      children: [
        TextSpan(text: '$k: ', style: const TextStyle(fontWeight: FontWeight.w700)),
        TextSpan(text: v),
      ],
    ),
  ),
);

// ─── 3. REVISE / INCREASE SALARY DIALOG ───────────────────────────────────────

Future<void> showReviseSalaryDialog(
  BuildContext context, {
  required WidgetRef ref,
  required EmployeeRecord emp,
  required String actorName,
}) {
  return _showResponsiveModal<void>(
    context,
    maxWidth: 520,
    child: _ReviseSalaryModal(emp: emp, actorName: actorName),
  );
}

class _ReviseSalaryModal extends ConsumerStatefulWidget {
  const _ReviseSalaryModal({required this.emp, required this.actorName});
  final EmployeeRecord emp;
  final String actorName;

  @override
  ConsumerState<_ReviseSalaryModal> createState() => _ReviseSalaryModalState();
}

class _ReviseSalaryModalState extends ConsumerState<_ReviseSalaryModal> {
  late EmployeePayType _payType;
  late final TextEditingController _amountCtrl;
  late final TextEditingController _dateCtrl;
  final _reasonCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _payType = widget.emp.payType;
    final suggested = _payType == EmployeePayType.daily
        ? widget.emp.salary + 50
        : widget.emp.salary + 2000;
    _amountCtrl = TextEditingController(text: suggested.round().toString());
    _dateCtrl = TextEditingController(text: isoDateToday());
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _dateCtrl.dispose();
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = HrPalette.of(context);
    return _ModalFrame(
      title: 'Update / Increase Salary',
      subtitle: '${widget.emp.name} (${widget.emp.code}) · Current: ${formatSalaryRate(widget.emp)}',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<EmployeePayType>(
            initialValue: _payType,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Salary Type',
              isDense: true,
              border: OutlineInputBorder(),
            ),
            items: [
              for (final t in EmployeePayType.values)
                DropdownMenuItem(value: t, child: Text(t.label)),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _payType = v);
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _amountCtrl,
            keyboardType: TextInputType.number,
            style: hrMonoStyle(p, size: 17),
            decoration: const InputDecoration(
              labelText: 'New Rate / Salary (₹) *',
              isDense: true,
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _dateCtrl,
            readOnly: true,
            onTap: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: DateTime.tryParse(_dateCtrl.text) ?? DateTime.now(),
                firstDate: DateTime(2020),
                lastDate: DateTime(2035),
              );
              if (d != null) _dateCtrl.text = isoDateToday(d);
            },
            decoration: const InputDecoration(
              labelText: 'Effective From',
              isDense: true,
              suffixIcon: Icon(Icons.calendar_today_rounded, size: 16),
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _reasonCtrl,
            decoration: const InputDecoration(
              labelText: 'Revision Reason *',
              hintText: 'e.g. Annual increment / Promoted to Head Barista',
              isDense: true,
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: p.brandSoft,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.brand.withValues(alpha: 0.3)),
            ),
            child: Text(
              'Old vs New rate, Effective Date, and Admin Name are permanently saved in the Activity Log.',
              style: GoogleFonts.inter(fontSize: 14, color: p.ink),
            ),
          ),
        ],
      ),
      footer: [
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () async {
            final amt = double.tryParse(_amountCtrl.text.trim()) ?? 0;
            if (amt <= 0) return;
            await ref
                .read(employeeHrProvider(widget.emp.companyId).notifier)
                .reviseSalary(
                  empId: widget.emp.id,
                  newType: _payType,
                  newSalary: amt,
                  effectiveDate: _dateCtrl.text.trim(),
                  reason: _reasonCtrl.text.trim(),
                  actorName: widget.actorName,
                );
            if (context.mounted) Navigator.of(context).pop();
          },
          style: FilledButton.styleFrom(backgroundColor: p.brand),
          child: const Text('Update Salary & Log'),
        ),
      ],
    );
  }
}

// ─── 4. EDIT ATTENDANCE TIME / WEEKLY OFF / PAID LEAVE DIALOG ─────────────────

Future<void> showEditAttendanceDialog(
  BuildContext context, {
  required WidgetRef ref,
  required EmployeeRecord emp,
  required EmployeeAttendanceRecord current,
  required String actorName,
}) {
  return _showResponsiveModal<void>(
    context,
    maxWidth: 520,
    child: _EditAttendanceModal(
      emp: emp,
      current: current,
      actorName: actorName,
    ),
  );
}

class _EditAttendanceModal extends ConsumerStatefulWidget {
  const _EditAttendanceModal({
    required this.emp,
    required this.current,
    required this.actorName,
  });

  final EmployeeRecord emp;
  final EmployeeAttendanceRecord current;
  final String actorName;

  @override
  ConsumerState<_EditAttendanceModal> createState() =>
      _EditAttendanceModalState();
}

class _EditAttendanceModalState extends ConsumerState<_EditAttendanceModal> {
  late AttendanceStatus _status;
  late final TextEditingController _inCtrl;
  late final TextEditingController _outCtrl;
  late final TextEditingController _noteCtrl;

  @override
  void initState() {
    super.initState();
    _status = widget.current.status;
    _inCtrl = TextEditingController(text: widget.current.checkIn ?? '09:00 AM');
    _outCtrl = TextEditingController(text: widget.current.checkOut ?? '');
    _noteCtrl = TextEditingController(text: widget.current.note);
  }

  @override
  void dispose() {
    _inCtrl.dispose();
    _outCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = HrPalette.of(context);
    return _ModalFrame(
      title: 'Edit Punch Time / Mark Leave',
      subtitle: '${widget.emp.name} (${widget.emp.code}) · ${widget.current.dateIso}',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<AttendanceStatus>(
            initialValue: _status,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Status / Attendance Type',
              isDense: true,
              border: OutlineInputBorder(),
            ),
            items: const [
              DropdownMenuItem(value: AttendanceStatus.checkedIn, child: Text('Checked In (Still On Floor)')),
              DropdownMenuItem(value: AttendanceStatus.checkedOut, child: Text('Checked Out (Shift Complete)')),
              DropdownMenuItem(value: AttendanceStatus.weeklyOff, child: Text('Weekly Off (Paid — No Cut)')),
              DropdownMenuItem(value: AttendanceStatus.paidLeave, child: Text('Paid Leave (Approved — No Cut)')),
              DropdownMenuItem(value: AttendanceStatus.notIn, child: Text('Absent / Not Checked In')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _status = v);
            },
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _inCtrl,
                  style: hrMonoStyle(p, size: 15),
                  decoration: const InputDecoration(
                    labelText: 'Check-In Time',
                    hintText: '09:00 AM',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _outCtrl,
                  style: hrMonoStyle(p, size: 15),
                  decoration: const InputDecoration(
                    labelText: 'Check-Out Time',
                    hintText: '06:00 PM',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _noteCtrl,
            decoration: const InputDecoration(
              labelText: 'Admin Remark / Reason',
              hintText: 'e.g. Forgot to punch out yesterday / Approved weekly off',
              isDense: true,
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
      footer: [
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () async {
            await ref
                .read(employeeHrProvider(widget.emp.companyId).notifier)
                .editAttendance(
                  empId: widget.emp.id,
                  dateIso: widget.current.dateIso,
                  status: _status,
                  checkIn: _inCtrl.text,
                  checkOut: _outCtrl.text,
                  note: _noteCtrl.text,
                  actorName: widget.actorName,
                );
            if (context.mounted) Navigator.of(context).pop();
          },
          style: FilledButton.styleFrom(backgroundColor: p.brand),
          child: const Text('Save & Log Edit'),
        ),
      ],
    );
  }
}

// ─── 5. LEDGER ENTRY (ADVANCE / BONUS / DEDUCTION / PAY SALARY) DIALOG ───────

Future<void> showLedgerEntryDialog(
  BuildContext context, {
  required WidgetRef ref,
  required String companyId,
  required String initialEmpId,
  required LedgerEntryType initialType,
  required String actorName,
}) {
  return _showResponsiveModal<void>(
    context,
    maxWidth: 560,
    child: _LedgerEntryModal(
      companyId: companyId,
      initialEmpId: initialEmpId,
      initialType: initialType,
      actorName: actorName,
    ),
  );
}

class _LedgerEntryModal extends ConsumerStatefulWidget {
  const _LedgerEntryModal({
    required this.companyId,
    required this.initialEmpId,
    required this.initialType,
    required this.actorName,
  });

  final String companyId;
  final String initialEmpId;
  final LedgerEntryType initialType;
  final String actorName;

  @override
  ConsumerState<_LedgerEntryModal> createState() => _LedgerEntryModalState();
}

class _LedgerEntryModalState extends ConsumerState<_LedgerEntryModal> {
  static const _modes = [
    'Cash (Register)',
    'UPI',
    'Bank Transfer (NEFT/IMPS)',
    'Payroll Adjustment',
  ];

  late String _empId;
  late LedgerEntryType _type;
  String _mode = _modes.first;
  late final TextEditingController _amountCtrl;
  late final TextEditingController _dateCtrl;
  late final TextEditingController _noteCtrl;

  @override
  void initState() {
    super.initState();
    _empId = widget.initialEmpId;
    _type = widget.initialType;
    _dateCtrl = TextEditingController(text: isoDateToday());
    _noteCtrl = TextEditingController(
      text: _type == LedgerEntryType.salaryPaid ? 'Monthly Salary Settlement' : '',
    );
    _amountCtrl = TextEditingController(text: _suggestedAmount());
  }

  String _suggestedAmount() {
    if (_type == LedgerEntryType.bonus) return '500';
    if (_type == LedgerEntryType.advance) return '2000';
    if (_type == LedgerEntryType.deduction) return '500';
    final hr = ref.read(employeeHrProvider(widget.companyId));
    final emp = hr.employees.where((e) => e.id == _empId).firstOrNull;
    if (emp == null) return '0';
    final stats = computeEmployeeLedgerStats(
      emp,
      hr.ledgerFor(emp.id),
      hr.settings,
    );
    return stats.netBalance > 0 ? stats.netBalance.round().toString() : '0';
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _dateCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = HrPalette.of(context);
    final hr = ref.watch(employeeHrProvider(widget.companyId));
    final hint = switch (_type) {
      LedgerEntryType.advance =>
        hr.settings.autoLogCashRegister
            ? 'Cash Advances automatically create a Cash Out voucher in Cash Register.'
            : 'Cash Register auto-sync is OFF (records in Employee Ledger only).',
      LedgerEntryType.bonus =>
        'Overtime / Bonus credits (+) the employee ledger and increases Net Payable.',
      LedgerEntryType.salaryPaid =>
        'Paying Salary posts a settlement entry and clears pending salary balance.',
      _ => 'Deductions debit (-) the employee ledger with reason visible on payslip.',
    };

    return _ModalFrame(
      title: 'Record Advance / Adjustment',
      subtitle: 'Updates employee passbook ledger immediately',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _empId,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Employee',
              isDense: true,
              border: OutlineInputBorder(),
            ),
            items: [
              for (final e in hr.employees)
                DropdownMenuItem(
                  value: e.id,
                  child: Text('${e.name} (${e.designation})'),
                ),
            ],
            onChanged: (v) {
              if (v != null) {
                setState(() {
                  _empId = v;
                  if (_type == LedgerEntryType.salaryPaid) {
                    _amountCtrl.text = _suggestedAmount();
                  }
                });
              }
            },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<LedgerEntryType>(
            initialValue: _type,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Entry Type',
              isDense: true,
              border: OutlineInputBorder(),
            ),
            items: const [
              DropdownMenuItem(value: LedgerEntryType.advance, child: Text('Advance Given (Debit)')),
              DropdownMenuItem(value: LedgerEntryType.bonus, child: Text('Overtime / Bonus (Credit)')),
              DropdownMenuItem(value: LedgerEntryType.deduction, child: Text('Penalty / Deduction (Debit)')),
              DropdownMenuItem(value: LedgerEntryType.salaryPaid, child: Text('Salary Payout / Settlement (Debit)')),
            ],
            onChanged: (v) {
              if (v != null) {
                setState(() {
                  _type = v;
                  _amountCtrl.text = _suggestedAmount();
                });
              }
            },
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _amountCtrl,
                  keyboardType: TextInputType.number,
                  style: hrMonoStyle(p, size: 15.5),
                  decoration: const InputDecoration(
                    labelText: 'Amount (₹) *',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _dateCtrl,
                  readOnly: true,
                  onTap: () async {
                    final d = await showDatePicker(
                      context: context,
                      initialDate: DateTime.tryParse(_dateCtrl.text) ?? DateTime.now(),
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2035),
                    );
                    if (d != null) _dateCtrl.text = isoDateToday(d);
                  },
                  decoration: const InputDecoration(
                    labelText: 'Date',
                    isDense: true,
                    suffixIcon: Icon(Icons.calendar_today_rounded, size: 15),
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _mode,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Payment Mode',
              isDense: true,
              border: OutlineInputBorder(),
            ),
            items: [
              for (final m in _modes) DropdownMenuItem(value: m, child: Text(m)),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _mode = v);
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _noteCtrl,
            decoration: const InputDecoration(
              labelText: 'Note / Particulars',
              hintText: 'e.g. Mid-month cash advance / Overtime 4 hrs',
              isDense: true,
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: p.brandSoft,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.brand.withValues(alpha: 0.25)),
            ),
            child: Text(hint, style: GoogleFonts.inter(fontSize: 14, color: p.ink)),
          ),
        ],
      ),
      footer: [
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () async {
            final amt = double.tryParse(_amountCtrl.text.trim()) ?? 0;
            if (amt <= 0) return;
            final res = await ref
                .read(employeeHrProvider(widget.companyId).notifier)
                .postLedgerEntry(
                  empId: _empId,
                  type: _type,
                  amount: amt,
                  mode: _mode,
                  dateIso: _dateCtrl.text.trim(),
                  note: _noteCtrl.text.trim(),
                  actorName: widget.actorName,
                );
            if (context.mounted) {
              Navigator.of(context).pop();
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: MoneyText(
                    res.cashLogged
                        ? 'Posted ${formatRupees(amt)} & Cash Out #${res.voucherId} logged!'
                        : 'Posted ${formatRupees(amt)} to ledger!',
                  ),
                ),
              );
            }
          },
          style: FilledButton.styleFrom(backgroundColor: p.brand),
          child: const Text('Post to Ledger'),
        ),
      ],
    );
  }
}

// ─── 6. PRINTABLE / WHATSAPP PAYSLIP DIALOG ───────────────────────────────────

Future<void> showPayslipDialog(
  BuildContext context, {
  required EmployeeRecord emp,
  required EmployeeLedgerStats stats,
  required HrPayrollSettings settings,
  required String companyName,
}) {
  final p = HrPalette.of(context);
  final m = emp.monthSummary;
  final offCount = m.weeklyOff + m.paidLeave;
  final summaryText =
      '$companyName Payslip\n'
      'Name: ${emp.name} (${emp.code})\n'
      'Designation: ${emp.designation}\n'
      'Attendance: ${m.present}P, ${m.half}H, $offCount Off/Leave, ${m.absent}A\n'
      'Earned Salary: ${formatRupees(stats.earnedSalary)}\n'
      'Bonus / OT: ${formatRupees(stats.manualCredits)}\n'
      'Advances Deducted: -${formatRupees(stats.advanceDeducted)}\n'
      'Other Deductions: -${formatRupees(stats.deductions)}\n'
      'Already Paid: -${formatRupees(stats.paid)}\n'
      'Net Payable: ${formatRupees(stats.netBalance)}';

  return _showResponsiveModal<void>(
    context,
    maxWidth: 640,
    child: _ModalFrame(
      title: 'Monthly Salary Slip Preview',
      subtitle: 'Print PDF or copy WhatsApp-ready salary summary',
      body: HrCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(companyName, style: hrHeadingStyle(p, size: 19)),
                      Text(
                        'Salary & Advance Settlement Slip',
                        style: GoogleFonts.inter(fontSize: 14, color: p.mute),
                      ),
                    ],
                  ),
                ),
                HrPill(label: 'SLIP #${emp.code}', fg: p.brand, bg: p.brandSoft),
              ],
            ),
            const Divider(height: 22),
            Wrap(
              spacing: 18,
              runSpacing: 10,
              children: [
                _slipMeta(p, 'Employee', '${emp.name} (${emp.code})'),
                _slipMeta(p, 'Designation', '${emp.designation} · ${emp.department}'),
                _slipMeta(p, 'Bank / UPI', emp.bankOrUpi),
                _slipMeta(p, 'Pay Rate', formatSalaryRate(emp)),
                _slipMeta(p, 'Attendance', '${m.present}P · ${m.half}H · $offCount Off · ${m.absent}A'),
                _slipMeta(p, 'PAN', emp.pan),
              ],
            ),
            const SizedBox(height: 14),
            HrCard(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('EARNINGS (+)', style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w800, color: p.green)),
                  const SizedBox(height: 8),
                  _slipRow(p, 'Earned Salary (${settings.autoAttendanceSalary ? 'Attendance' : 'Fixed'})', formatRupees(stats.earnedSalary)),
                  _slipRow(p, 'Overtime & Bonus', formatRupees(stats.manualCredits)),
                  const Divider(height: 14),
                  _slipRow(p, 'Total Earnings', formatRupees(stats.credits), bold: true, valueColor: p.green),
                ],
              ),
            ),
            const SizedBox(height: 10),
            HrCard(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('RECOVERIES & PAYOUTS (-)', style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w800, color: p.red)),
                  const SizedBox(height: 8),
                  _slipRow(p, 'Advances Recovered', '-${formatRupees(stats.advanceDeducted)}'),
                  _slipRow(p, 'Penalties / Deductions', '-${formatRupees(stats.deductions)}'),
                  _slipRow(p, 'Salary Already Paid', '-${formatRupees(stats.paid)}'),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: p.brandSoft,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.brand.withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('NET PAYABLE BALANCE', style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w800, color: p.brand)),
                        Text('Verified against Employee Passbook Ledger', style: GoogleFonts.inter(fontSize: 13, color: p.mute)),
                      ],
                    ),
                  ),
                  MoneyText(formatRupees(stats.netBalance), style: hrMonoStyle(p, size: 24)),
                ],
              ),
            ),
          ],
        ),
      ),
      footer: [
        OutlinedButton.icon(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: summaryText));
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Copied WhatsApp salary slip summary!')),
              );
            }
          },
          icon: const Icon(Icons.copy_rounded),
          label: const Text('Copy Summary'),
        ),
        FilledButton.icon(
          onPressed: () async {
            await Printing.layoutPdf(
              onLayout: (format) async {
                final doc = pw.Document();
                doc.addPage(
                  pw.Page(
                    pageFormat: format,
                    build: (_) => pw.Padding(
                      padding: const pw.EdgeInsets.all(24),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(companyName, style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold)),
                          pw.Text('Salary & Advance Settlement Slip'),
                          pw.Divider(),
                          pw.SizedBox(height: 8),
                          pw.Text('Employee: ${emp.name} (${emp.code})'),
                          pw.Text('Designation: ${emp.designation} · ${emp.department}'),
                          pw.Text('Bank / UPI: ${emp.bankOrUpi}'),
                          pw.Text('Pay Rate: ${formatSalaryRate(emp)}'),
                          pw.Text('Attendance: ${m.present}P · ${m.half}H · $offCount Off · ${m.absent}A'),
                          pw.SizedBox(height: 16),
                          pw.Text('Earned Salary: ${formatRupees(stats.earnedSalary)}'),
                          pw.Text('Overtime & Bonus: ${formatRupees(stats.manualCredits)}'),
                          pw.Text('Advances Deducted: -${formatRupees(stats.advanceDeducted)}'),
                          pw.Text('Deductions: -${formatRupees(stats.deductions)}'),
                          pw.Text('Already Paid: -${formatRupees(stats.paid)}'),
                          pw.Divider(),
                          pw.Text('Net Payable: ${formatRupees(stats.netBalance)}', style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
                        ],
                      ),
                    ),
                  ),
                );
                return doc.save();
              },
            );
          },
          style: FilledButton.styleFrom(backgroundColor: p.brand),
          icon: const Icon(Icons.print_rounded),
          label: const Text('Print / PDF'),
        ),
      ],
    ),
  );
}

Widget _slipMeta(HrPalette p, String k, String v) => SizedBox(
  width: 170,
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(k.toUpperCase(), style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.mute)),
      Text(v, style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w600, color: p.ink)),
    ],
  ),
);

Widget _slipRow(
  HrPalette p,
  String label,
  String value, {
  bool bold = false,
  Color? valueColor,
}) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 2),
  child: Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Text(
        label,
        style: GoogleFonts.inter(
          fontSize: 14,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
          color: p.ink,
        ),
      ),
      Text(value, style: hrMonoStyle(p, size: 15, color: valueColor ?? p.ink)),
    ],
  ),
);
