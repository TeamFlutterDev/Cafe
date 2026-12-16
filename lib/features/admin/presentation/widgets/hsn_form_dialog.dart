import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/backend/backend.dart';
import 'admin_ui.dart';

/// GST slabs offered as one-tap choices; any other rate can be typed.
const hsnRateSlabs = <num>[0, 5, 18, 40];

final _codeRegex = RegExp(r'^\d{4,8}$');

typedef HsnSaver = Future<void> Function(Map<String, dynamic> row);

/// "5" for 5.0, "2.5" for 2.5.
String formatRate(num rate) =>
    rate == rate.roundToDouble() ? '${rate.toInt()}' : '$rate';

/// A `company_hsn` row with CGST / SGST / IGST worked out from the GST rate.
Map<String, dynamic> buildHsnRow({
  required String companyId,
  required String code,
  required String description,
  required double rate,
  bool isActive = true,
  String? id,
}) => {
  'id': id ?? const Uuid().v4(),
  'company_id': companyId,
  'hsn_code': code.trim(),
  'description': description.trim(),
  'gst_rate': rate,
  'cgst_rate': rate / 2,
  'sgst_rate': rate / 2,
  'igst_rate': rate,
  'is_active': isActive,
};

/// Add or edit one HSN / GST code. Returns the saved row, or null if cancelled.
Future<Map<String, dynamic>?> showHsnDialog(
  BuildContext context, {
  required String companyId,
  required List<Map<String, dynamic>> others,
  Map<String, dynamic>? existing,
  HsnSaver? save,
}) => showDialog<Map<String, dynamic>>(
  context: context,
  builder: (_) => _HsnDialog(
    companyId: companyId,
    others: others,
    existing: existing,
    save: save ?? Backend.saveCompanyHsn,
  ),
);

class _HsnDialog extends StatefulWidget {
  const _HsnDialog({
    required this.companyId,
    required this.others,
    required this.save,
    this.existing,
  });

  final String companyId;
  final List<Map<String, dynamic>> others;
  final Map<String, dynamic>? existing;
  final HsnSaver save;

  @override
  State<_HsnDialog> createState() => _HsnDialogState();
}

class _HsnDialogState extends State<_HsnDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _code = TextEditingController(
    text: widget.existing?['hsn_code'] as String? ?? '',
  );
  late final _description = TextEditingController(
    text: widget.existing?['description'] as String? ?? '',
  );
  late final _rate = TextEditingController(
    text: widget.existing == null
        ? ''
        : formatRate(widget.existing?['gst_rate'] as num? ?? 0),
  );
  late bool _active = widget.existing?['is_active'] as bool? ?? true;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    _description.dispose();
    _rate.dispose();
    super.dispose();
  }

  String? _validateCode(String? value) {
    final code = (value ?? '').trim();
    if (!_codeRegex.hasMatch(code)) return 'Enter 4 to 8 digits';
    final taken = widget.others.any(
      (h) => h['hsn_code'] == code && h['id'] != widget.existing?['id'],
    );
    return taken ? 'This code already exists' : null;
  }

  String? _validateRate(String? value) {
    final rate = double.tryParse((value ?? '').trim());
    if (rate == null || rate < 0 || rate > 100) {
      return 'Choose a GST rate between 0 and 100';
    }
    return null;
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final row = buildHsnRow(
      id: widget.existing?['id'] as String?,
      companyId: widget.companyId,
      code: _code.text,
      description: _description.text,
      rate: double.parse(_rate.text.trim()),
      isActive: _active,
    );
    try {
      await widget.save(row).timeout(const Duration(seconds: 15));
      if (mounted) Navigator.of(context).pop(row);
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not save: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final rate = double.tryParse(_rate.text.trim());
    String part(double? v) => v == null ? '–' : '${formatRate(v)}%';

    return AlertDialog(
      title: Text(
        widget.existing == null ? 'Add HSN code' : 'Edit HSN code',
        style: adminHeadingStyle(t),
      ),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AdminTextField(
                  label: 'HSN / SAC code *',
                  controller: _code,
                  hint: '996331',
                  keyboardType: TextInputType.number,
                  formatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(8),
                  ],
                  validator: _validateCode,
                ),
                const SizedBox(height: 12),
                AdminTextField(
                  label: 'Description',
                  controller: _description,
                  hint: 'Restaurant food service',
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final slab in hsnRateSlabs)
                      ExcludeFocus(child: ChoiceChip(
                        label: Text('${formatRate(slab)}%'),
                        selected: rate == slab.toDouble(),
                        onSelected: (_) =>
                            setState(() => _rate.text = formatRate(slab)),
                      )),
                  ],
                ),
                const SizedBox(height: 12),
                AdminTextField(
                  label: 'GST rate % *',
                  controller: _rate,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  formatters: [
                    FilteringTextInputFormatter.allow(
                      RegExp(r'^\d*\.?\d{0,2}'),
                    ),
                  ],
                  validator: _validateRate,
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 10),
                Text(
                  'CGST ${part(rate == null ? null : rate / 2)}  ·  '
                  'SGST ${part(rate == null ? null : rate / 2)}  ·  '
                  'IGST ${part(rate)}',
                  style: GoogleFonts.inter(fontSize: 13, color: t.muted),
                ),
                const SizedBox(height: 12),
                AdminSwitchTile(
                  title: 'Active',
                  subtitle: 'Shown in item dropdowns',
                  value: _active,
                  onChanged: (v) => setState(() => _active = v),
                ),
                if (_error case final error?) ...[
                  const SizedBox(height: 10),
                  Text(
                    error,
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        AdminButton(
          label: 'Cancel',
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
        ),
        AdminButton(
          label: 'Save',
          primary: true,
          loading: _saving,
          onPressed: _submit,
        ),
      ],
    );
  }
}
