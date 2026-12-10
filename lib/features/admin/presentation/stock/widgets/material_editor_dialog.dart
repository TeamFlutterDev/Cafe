import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';
import '../../../../../core/utils/api_helper.dart';
import '../../../../../core/utils/first_letter_caps_formatter.dart';
import '../../../../../models/inventory_models.dart';
import '../stock_style.dart';

/// Adaptive modal dialog / sheet for adding or editing a [RawMaterial] with
/// dual-unit pack conversions, storage zone, par level, and vendor defaults.
class MaterialEditorDialog extends StatefulWidget {
  const MaterialEditorDialog({
    super.key,
    required this.companyId,
    this.existing,
    required this.onSave,
    this.onDeactivate,
  });

  final String companyId;
  final RawMaterial? existing;
  final Future<void> Function(RawMaterial material) onSave;
  final Future<void> Function(RawMaterial material)? onDeactivate;

  @override
  State<MaterialEditorDialog> createState() => _MaterialEditorDialogState();
}

class _MaterialEditorDialogState extends State<MaterialEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _openingCtrl;
  late final TextEditingController _reorderCtrl;
  late final TextEditingController _parCtrl;
  late final TextEditingController _costCtrl;
  late final TextEditingController _packUnitCtrl;
  late final TextEditingController _packSizeCtrl;
  late final TextEditingController _supplierCtrl;
  late final TextEditingController _expiryCtrl;

  late String _unit;
  late String _category;
  late String _zone;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _openingCtrl = TextEditingController(text: e != null ? _fmt(e.openingStock) : '0');
    _reorderCtrl = TextEditingController(text: e != null ? _fmt(e.reorderLevel) : '0');
    _parCtrl = TextEditingController(text: e != null ? _fmt(e.effectiveParLevel) : '0');
    _costCtrl = TextEditingController(text: e != null ? _fmt(e.costPerUnit) : '0');
    _packUnitCtrl = TextEditingController(text: e?.packUnit ?? '1 L Pack');
    _packSizeCtrl = TextEditingController(text: e != null ? _fmt(e.effectivePackSize) : '1000');
    _supplierCtrl = TextEditingController(text: e?.supplierName ?? '');
    _expiryCtrl = TextEditingController(text: e?.expiryDays?.toString() ?? '');

    _unit = kUnits.contains(e?.unit) ? e!.unit : 'ml';
    _category = kMaterialCategories.contains(e?.category)
        ? e!.category
        : kMaterialCategories.first;
    _zone = kStorageZones.contains(e?.storageZone)
        ? e!.storageZone
        : kStorageZones.first;
  }

  static String _fmt(double v) =>
      v.truncateToDouble() == v ? v.toStringAsFixed(0) : v.toString();

  @override
  void dispose() {
    _nameCtrl.dispose();
    _openingCtrl.dispose();
    _reorderCtrl.dispose();
    _parCtrl.dispose();
    _costCtrl.dispose();
    _packUnitCtrl.dispose();
    _packSizeCtrl.dispose();
    _supplierCtrl.dispose();
    _expiryCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final packSize = (double.tryParse(_packSizeCtrl.text.trim()) ?? 1)
          .clamp(0.001, 1000000.0);
      final reorder = double.tryParse(_reorderCtrl.text.trim()) ?? 0;
      final parRaw = double.tryParse(_parCtrl.text.trim()) ?? 0;
      final mat = RawMaterial(
        id: widget.existing?.id ?? const Uuid().v4(),
        companyId: widget.companyId,
        name: _nameCtrl.text.trim(),
        unit: _unit,
        openingStock: double.tryParse(_openingCtrl.text.trim()) ?? 0,
        reorderLevel: reorder,
        costPerUnit: double.tryParse(_costCtrl.text.trim()) ?? 0,
        isActive: widget.existing?.isActive ?? true,
        category: _category,
        storageZone: _zone,
        packUnit: _packUnitCtrl.text.trim().isEmpty
            ? _unit
            : _packUnitCtrl.text.trim(),
        packSize: packSize,
        parLevel: parRaw > 0 ? parRaw : reorder * 2.5,
        supplierName: _supplierCtrl.text.trim().isEmpty
            ? null
            : _supplierCtrl.text.trim(),
        expiryDays: int.tryParse(_expiryCtrl.text.trim()),
      );
      await widget.onSave(mat);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyApiError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deactivate() async {
    final onDeactivate = widget.onDeactivate;
    final existing = widget.existing;
    if (_saving || onDeactivate == null || existing == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await onDeactivate(existing);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyApiError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = StockTokens.of(context);
    final isWide = MediaQuery.sizeOf(context).width >= 600;

    return PopScope(
      canPop: !_saving,
      child: Dialog(
        backgroundColor: t.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: t.border),
        ),
        insetPadding: EdgeInsets.symmetric(
          horizontal: isWide ? 32 : 14,
          vertical: 20,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              StockCardHeader(
                title: widget.existing == null
                    ? 'New Raw Material (Dual-Unit Master)'
                    : 'Edit ${widget.existing!.name}',
                subtitle:
                    'Define recipe base unit, purchase pack conversion, par & reorder targets',
                trailing: IconButton(
                  onPressed: _saving ? null : () => Navigator.of(context).pop(false),
                  icon: Icon(Icons.close_rounded, color: t.muted),
                ),
              ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(18),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextFormField(
                        controller: _nameCtrl,
                        textCapitalization: TextCapitalization.sentences,
                        inputFormatters: const [FirstLetterCapsFormatter()],
                        style: t.body(13),
                        validator: (v) =>
                            v == null || v.trim().isEmpty ? 'Required' : null,
                        decoration: t.inputDecoration(
                          label: 'Material Name *',
                          hint: 'e.g. Full Cream Milk',
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              initialValue: _category,
                              isExpanded: true,
                              items: kMaterialCategories
                                  .map(
                                    (c) => DropdownMenuItem(
                                      value: c,
                                      child: Text(c, style: t.body(13)),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (v) =>
                                  setState(() => _category = v ?? _category),
                              decoration: t.inputDecoration(label: 'Category'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              initialValue: _zone,
                              isExpanded: true,
                              items: kStorageZones
                                  .map(
                                    (z) => DropdownMenuItem(
                                      value: z,
                                      child: Text(z, style: t.body(13)),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (v) =>
                                  setState(() => _zone = v ?? _zone),
                              decoration:
                                  t.inputDecoration(label: 'Storage Zone'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              initialValue: _unit,
                              isExpanded: true,
                              items: kUnits
                                  .map(
                                    (u) => DropdownMenuItem(
                                      value: u,
                                      child: Text(u, style: t.body(13)),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (v) =>
                                  setState(() => _unit = v ?? _unit),
                              decoration:
                                  t.inputDecoration(label: 'Base Recipe Unit'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextFormField(
                              controller: _packUnitCtrl,
                              textCapitalization: TextCapitalization.sentences,
                              inputFormatters: const [
                                FirstLetterCapsFormatter(),
                              ],
                              style: t.body(13),
                              decoration: t.inputDecoration(
                                label: 'Purchase Pack Name',
                                hint: '1 L Pack / 1 kg Bag',
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextFormField(
                              controller: _packSizeCtrl,
                              style: t.mono(13),
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                  RegExp(r'^\d*\.?\d{0,3}'),
                                ),
                              ],
                              decoration: t.inputDecoration(
                                label: 'Base / Pack',
                                suffixText: _unit,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _openingCtrl,
                              style: t.mono(13),
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                  RegExp(r'^\d*\.?\d{0,3}'),
                                ),
                              ],
                              decoration: t.inputDecoration(
                                label: 'Opening Stock',
                                suffixText: _unit,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextFormField(
                              controller: _reorderCtrl,
                              style: t.mono(13),
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                  RegExp(r'^\d*\.?\d{0,3}'),
                                ),
                              ],
                              decoration: t.inputDecoration(
                                label: 'Reorder Threshold',
                                suffixText: _unit,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextFormField(
                              controller: _parCtrl,
                              style: t.mono(13),
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                  RegExp(r'^\d*\.?\d{0,3}'),
                                ),
                              ],
                              decoration: t.inputDecoration(
                                label: 'Par Target',
                                suffixText: _unit,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _costCtrl,
                              style: t.mono(13),
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                  RegExp(r'^\d*\.?\d{0,4}'),
                                ),
                              ],
                              decoration: t.inputDecoration(
                                label: 'Cost / $_unit (₹)',
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: TextFormField(
                              controller: _supplierCtrl,
                              textCapitalization: TextCapitalization.sentences,
                              inputFormatters: const [
                                FirstLetterCapsFormatter(),
                              ],
                              style: t.body(13),
                              decoration: t.inputDecoration(
                                label: 'Preferred Supplier',
                                hint: 'e.g. Nandini Dairy Distributors',
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          SizedBox(
                            width: 96,
                            child: TextFormField(
                              controller: _expiryCtrl,
                              style: t.mono(13),
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              decoration: t.inputDecoration(
                                label: 'Shelf Life',
                                suffixText: 'd',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              decoration: BoxDecoration(
                color: t.elevated,
                border: Border(top: BorderSide(color: t.border)),
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(20),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_error != null) ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(
                        _error!,
                        style: t.body(
                          12.5,
                          weight: FontWeight.w600,
                          color: t.danger,
                        ),
                      ),
                    ),
                  ],
                  Row(
                    children: [
                      if (widget.existing != null && widget.onDeactivate != null)
                        StockButton(
                          label: _saving ? 'Working…' : 'Deactivate',
                          icon: Icons.delete_outline_rounded,
                          variant: StockButtonVariant.dangerSoft,
                          onPressed: _saving ? null : _deactivate,
                        ),
                      const Spacer(),
                      StockButton(
                        label: 'Cancel',
                        onPressed:
                            _saving ? null : () => Navigator.of(context).pop(false),
                      ),
                      const SizedBox(width: 8),
                      StockButton(
                        label: _saving ? 'Saving…' : 'Save Material',
                        icon: Icons.check_rounded,
                        variant: StockButtonVariant.primary,
                        onPressed: _saving ? null : _submit,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
    );
  }
}
