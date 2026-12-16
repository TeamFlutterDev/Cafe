import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/backend/backend.dart';
import '../../../core/local/onboarding_store.dart';
import '../../../core/utils/api_helper.dart';
import '../../../core/utils/india_data.dart';
import '../../../core/widgets/shell_menu_button.dart';
import '../../../providers/providers.dart';
import '../../../models/models.dart';
import 'widgets/admin_ui.dart';
import '../../../core/access/access_guard.dart';
import 'package:cafe/core/widgets/money_text.dart';

// ─── Validators ─────────────────────────────────────────────────────────────

final _panRegex = RegExp(r'^[A-Z]{5}[0-9]{4}[A-Z]{1}$');
final _gstinRegex = RegExp(
  r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z]{1}[1-9A-Z]{1}Z[0-9A-Z]{1}$',
);

String? _validatePan(String? v) {
  if (v == null || v.trim().isEmpty) return null;
  if (!_panRegex.hasMatch(v.trim())) return 'Invalid PAN (e.g. ABCDE1234F)';
  return null;
}

String? _validateGstin(String? v) {
  if (v == null || v.trim().isEmpty) return null;
  if (!_gstinRegex.hasMatch(v.trim())) return 'Invalid GSTIN (15 chars)';
  return null;
}

String? _validatePhone(String? v) {
  if (v == null || v.trim().isEmpty) return null;
  final digits = v.trim().replaceAll(RegExp(r'\D'), '');
  if (digits.length != 10) return 'Enter a valid 10-digit number';
  return null;
}

// ─── Screen ──────────────────────────────────────────────────────────────────

class CompanyMasterScreen extends ConsumerStatefulWidget {
  const CompanyMasterScreen({
    super.key,
    this.loadCompany,
    this.saveCompany,
  });

  final Future<Map<String, dynamic>?> Function(String companyId)? loadCompany;
  final Future<void> Function(String companyId, Map<String, dynamic> data)?
  saveCompany;

  @override
  ConsumerState<CompanyMasterScreen> createState() =>
      _CompanyMasterScreenState();
}

class _CompanyMasterScreenState extends ConsumerState<CompanyMasterScreen> {
  final _formKey = GlobalKey<FormState>();
  bool _isLoading = false;
  Company? _company;

  /// True once the user edits anything since the last load/save — drives the
  /// save bar's "unsaved changes" state.
  bool _dirty = false;

  // Controllers
  late final TextEditingController _nameController;
  late final TextEditingController _codeController;
  late final TextEditingController _emailController;
  late final TextEditingController _phoneController;
  late final TextEditingController _addressController;
  late final TextEditingController _cityController;
  late final TextEditingController _gstinController;
  late final TextEditingController _panController;

  // Focus nodes — chain with textInputAction: TextInputAction.next
  final _nameFocus = FocusNode();
  final _codeFocus = FocusNode();
  final _emailFocus = FocusNode();
  final _phoneFocus = FocusNode();
  final _addressFocus = FocusNode();
  final _gstinFocus = FocusNode();
  final _panFocus = FocusNode();

  String _selectedCountry = 'India';
  String? _selectedState;
  String? _selectedDistrict;
  bool _hasGst = false;
  bool _hasTableManagement = true;
  bool _hasItemVariants = false;
  bool _showItemImages = true;
  bool _hasBuffetMaster = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController();
    _codeController = TextEditingController();
    _emailController = TextEditingController();
    _phoneController = TextEditingController();
    _addressController = TextEditingController();
    _cityController = TextEditingController();
    _gstinController = TextEditingController();
    _panController = TextEditingController();
    _loadCompanyData();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _codeController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    _cityController.dispose();
    _gstinController.dispose();
    _panController.dispose();
    _nameFocus.dispose();
    _codeFocus.dispose();
    _emailFocus.dispose();
    _phoneFocus.dispose();
    _addressFocus.dispose();
    _gstinFocus.dispose();
    _panFocus.dispose();
    super.dispose();
  }

  // ─── Data ──────────────────────────────────────────────────────────────────

  Future<void> _loadCompanyData() async {
    if (_isLoading) return;
    setState(() => _isLoading = true);
    try {
      final user = ref.read(authStateProvider).value;
      if (user == null) return;
      final fetch = widget.loadCompany ?? Backend.getCompany;
      final data = await fetch(
        user.companyId,
      ).timeout(const Duration(seconds: 15));
      if (data != null && mounted) {
        _company = Company.fromJson(data);
        _nameController.text = _company!.companyName;
        _codeController.text = _company!.companyCode;
        _emailController.text = data['email'] ?? '';
        _phoneController.text = data['phone'] ?? '';
        _addressController.text = data['address'] ?? '';
        _cityController.text = data['city'] ?? '';
        _gstinController.text = data['gstin'] ?? '';
        _panController.text = data['pan_number'] ?? '';
        _hasGst = data['has_gst'] ?? false;
        _hasTableManagement = data['has_table_management'] ?? true;
        _hasItemVariants = data['has_item_variants'] ?? false;
        _showItemImages = data['show_item_images'] ?? true;
        _hasBuffetMaster =
            data['has_buffet_master'] == true || data['has_buffet_master'] == 1;
        _selectedCountry = data['country'] ?? 'India';
        _selectedState = data['state'];
        _selectedDistrict = data['city'];
        // Setting the controllers above fires the Form's onChanged; this is
        // freshly loaded data, not a user edit.
        setState(() => _dirty = false);
      } else if (mounted) {
        _showError('Company data not found.', onRetry: _loadCompanyData);
      }
    } on TimeoutException {
      if (mounted) {
        _showError('Connection timed out.', onRetry: _loadCompanyData);
      }
    } catch (e) {
      if (mounted) _showError('Failed to load: $e', onRetry: _loadCompanyData);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _saveChanges() async {
    if (!await ensureAccess(context, 'com.edit') || !mounted) return;
    if (_isLoading) return;
    if (_company == null) {
      _showError('Company data not loaded. Please wait.');
      return;
    }
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);
    final updatedData = {
      'company_name': _nameController.text.trim(),
      'company_code': _codeController.text.trim(),
      'email': _emailController.text.trim(),
      'phone': _phoneController.text.trim(),
      'address': _addressController.text.trim(),
      'city': _selectedDistrict ?? _cityController.text.trim(),
      'state': _selectedState,
      'country': _selectedCountry,
      'has_gst': _hasGst,
      'gstin': _gstinController.text.trim(),
      'pan_number': _panController.text.trim(),
      'has_table_management': _hasTableManagement,
      'has_item_variants': _hasItemVariants,
      'show_item_images': _showItemImages,
      'has_buffet_master': _hasBuffetMaster,
    };
    try {
      final update = widget.saveCompany ?? Backend.updateCompany;
      await update(
        _company!.id,
        updatedData,
      ).timeout(const Duration(seconds: 15));
      // Refresh the cached company so screens (e.g. POS image toggle) update.
      ref.invalidate(companyProvider(_company!.id));
      unawaited(
        OnboardingStore.markCompanyProfileCompleted(
          _company!.id,
        ).catchError((Object _) {}),
      );
      if (mounted) {
        setState(() => _dirty = false);
        _showSuccess('Company details updated successfully.');
      }
    } on TimeoutException {
      if (mounted) {
        _showError(
          'Request timed out. Check your connection.',
          onRetry: _saveChanges,
        );
      }
    } catch (e) {
      if (mounted) _showError('Failed to update: $e', onRetry: _saveChanges);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // ─── Feedback ──────────────────────────────────────────────────────────────

  void _showSuccess(String msg) {
    if (!mounted) return;
    AppFeedback.success(context, msg);
  }

  void _showError(String msg, {VoidCallback? onRetry}) {
    if (!mounted) return;
    AppFeedback.toast(context, msg, isError: true, onRetry: onRetry);
  }

  // ─── Build ─────────────────────────────────────────────────────────────────

  void _markDirty() => setState(() => _dirty = true);

  void _setFlag(void Function() change) => setState(() {
    change();
    _dirty = true;
  });

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return Scaffold(
      backgroundColor: t.bg,
      body: SafeArea(
        bottom: false,
        child: _isLoading && _company == null
            ? const Center(child: CircularProgressIndicator())
            : Form(
                key: _formKey,
                // Any text/dropdown edit marks the form dirty and rebuilds,
                // which also refreshes the live bill preview.
                onChanged: _markDirty,
                child: Column(
                  children: [
                    Expanded(child: _buildBody(t)),
                    AdminSaveBar(
                      dirty: _dirty,
                      saving: _isLoading,
                      onDiscard: _loadCompanyData,
                      onSave: _saveChanges,
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _buildBody(AdminTokens t) {
    return LayoutBuilder(
      builder: (context, c) {
        final widePreview = c.maxWidth >= 840;
        final isCompact = c.maxWidth < 600;
        final hPad = c.maxWidth >= 1080
            ? 28.0
            : (isCompact ? 14.0 : 20.0);

        if (widePreview) {
          final previewWidth = c.maxWidth >= 1080 ? 292.0 : 264.0;
          return Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(hPad, 10, hPad, 8),
                child: _buildHeader(
                  t,
                  isCompact: false,
                  showPreviewBtn: false,
                  showIdentityPill: true,
                ),
              ),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, leftC) => ListView(
                          padding: EdgeInsets.fromLTRB(hPad, 0, 16, 10),
                          children: _formCards(
                            maxWidth: leftC.maxWidth - hPad - 16,
                            isCompact: false,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: previewWidth,
                      child: SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(0, 0, hPad, 10),
                        child: _billPreview(),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        }

        return ListView(
          padding: EdgeInsets.fromLTRB(hPad, isCompact ? 10 : 14, hPad, 16),
          children: [
            _buildHeader(
              t,
              isCompact: isCompact,
              showPreviewBtn: true,
              showIdentityPill: c.maxWidth >= 740,
            ),
            SizedBox(height: isCompact ? 10 : 12),
            ..._formCards(
              maxWidth: c.maxWidth - hPad * 2,
              isCompact: isCompact,
            ),
          ],
        );
      },
    );
  }

  Widget _buildHeader(
    AdminTokens t, {
    required bool isCompact,
    required bool showPreviewBtn,
    required bool showIdentityPill,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        ShellMenuButton(color: t.text),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('ADMIN MASTERS', style: adminLabelStyle(t)),
              Text(
                'Company Master',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.spaceGrotesk(
                  fontSize: isCompact ? 22 : 25,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.3,
                  color: t.text,
                ),
              ),
              if (!isCompact)
                Text(
                  'Business details printed on bills, KOT slips and GST reports.',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(fontSize: 13, color: t.muted),
                ),
            ],
          ),
        ),
        if (showIdentityPill) ...[
          const SizedBox(width: 12),
          _identityPill(t),
        ],
        if (showPreviewBtn) ...[
          const SizedBox(width: 10),
          _previewButton(t, isCompact: isCompact),
        ],
      ],
    );
  }

  Widget _previewButton(AdminTokens t, {required bool isCompact}) {
    return Material(
      color: t.surface,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _openBillPreviewModal(isCompact),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: isCompact ? 10 : 12,
            vertical: 8,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: t.inputBorder),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: const BoxDecoration(
                  color: AdminTokens.success,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Icon(Icons.receipt_long_rounded, size: 16, color: t.text),
              const SizedBox(width: 5),
              Text(
                isCompact ? 'Preview' : 'Bill Preview',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: t.text,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openBillPreviewModal(bool isCompact) {
    final t = AdminTokens.of(context);
    if (isCompact) {
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: t.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (ctx) => Padding(
          padding: EdgeInsets.fromLTRB(
            18,
            14,
            18,
            18 + MediaQuery.paddingOf(ctx).bottom,
          ),
          child: SingleChildScrollView(
            child: _billPreview(onClose: () => Navigator.of(ctx).pop()),
          ),
        ),
      );
      return;
    }

    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: t.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: _billPreview(onClose: () => Navigator.of(ctx).pop()),
          ),
        ),
      ),
    );
  }

  List<Widget> _formCards({
    required double maxWidth,
    required bool isCompact,
  }) {
    final cardPad = isCompact
        ? const EdgeInsets.fromLTRB(14, 11, 14, 11)
        : const EdgeInsets.fromLTRB(18, 12, 18, 12);
    final cardGap = isCompact ? 9.0 : 10.0;

    return [
      _businessAndAddressCard(
        maxWidth: maxWidth,
        isCompact: isCompact,
        padding: cardPad,
      ),
      SizedBox(height: cardGap),
      if (maxWidth >= 600)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 11,
              child: _taxCard(
                padding: cardPad,
                inlineRow: false,
                splitTaxFields: true,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 9,
              child: _operationsCard(padding: cardPad, columns: 1),
            ),
          ],
        )
      else if (maxWidth >= 480) ...[
        _taxCard(padding: cardPad, inlineRow: true, splitTaxFields: false),
        SizedBox(height: cardGap),
        _operationsCard(padding: cardPad, columns: 2),
      ] else
        _combinedTaxAndOpsCard(
          maxWidth: maxWidth,
          padding: cardPad,
        ),
    ];
  }

  String get _location => [
    _selectedDistrict,
    _selectedState,
  ].whereType<String>().where((s) => s.isNotEmpty).join(', ');

  Widget _identityPill(AdminTokens t) {
    final name = _nameController.text.trim();
    final initials = name.isEmpty
        ? '?'
        : name
              .split(RegExp(r'\s+'))
              .where((w) => w.isNotEmpty)
              .take(2)
              .map((w) => w[0].toUpperCase())
              .join();
    final meta = [
      if (_codeController.text.trim().isNotEmpty)
        _codeController.text.trim(),
      if (_hasGst && _gstinController.text.trim().isNotEmpty)
        'GSTIN ${_gstinController.text.trim()}'
      else if (_hasGst)
        'GST ON',
      if (_location.isNotEmpty) _location,
    ].join(' · ');

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 280),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 7, 12, 7),
        decoration: BoxDecoration(
          color: const Color(0xFF1C1C1E),
          borderRadius: BorderRadius.circular(12),
          border: t.isDark ? Border.all(color: t.border) : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFFFFB74D),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Text(
                initials,
                style: GoogleFonts.spaceGrotesk(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF1C1C1E),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    name.isEmpty ? 'Your Company' : name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.spaceGrotesk(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                  if (meta.isNotEmpty)
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        color: const Color(0xFFC9C2BA),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(String title, {Widget? trailing}) {
    final t = AdminTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Flexible(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: adminHeadingStyle(t, size: 15.5),
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing],
        ],
      ),
    );
  }

  Widget _flexRow(List<(Widget child, int flex)> items, {double gap = 12}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) SizedBox(width: gap),
          Expanded(flex: items[i].$2, child: items[i].$1),
        ],
      ],
    );
  }

  Widget _businessAndAddressCard({
    required double maxWidth,
    required bool isCompact,
    required EdgeInsetsGeometry padding,
  }) {
    final vGap = isCompact ? 7.0 : 8.0;
    final hGap = isCompact ? 10.0 : 12.0;
    final wideFields = !isCompact && maxWidth >= 500;

    final nameField = AdminTextField(
      label: 'Company name',
      controller: _nameController,
      focusNode: _nameFocus,
      nextFocus: _codeFocus,
      compact: true,
      validator: (v) => v!.trim().isEmpty ? 'Required' : null,
    );
    final codeField = AdminTextField(
      label: 'Company code',
      controller: _codeController,
      focusNode: _codeFocus,
      nextFocus: wideFields ? _emailFocus : _phoneFocus,
      compact: true,
      validator: (v) => v!.trim().isEmpty ? 'Required' : null,
      formatters: [UpperCaseTextFormatter()],
    );
    final emailField = AdminTextField(
      label: 'Email address',
      controller: _emailController,
      focusNode: _emailFocus,
      nextFocus: wideFields ? _phoneFocus : _addressFocus,
      compact: true,
      keyboardType: TextInputType.emailAddress,
      validator: (v) =>
          v!.isNotEmpty && !v.contains('@') ? 'Invalid email' : null,
    );
    final phoneField = AdminTextField(
      label: 'Phone number',
      controller: _phoneController,
      focusNode: _phoneFocus,
      nextFocus: wideFields ? _addressFocus : _emailFocus,
      compact: true,
      keyboardType: TextInputType.phone,
      maxLength: 10,
      validator: _validatePhone,
      formatters: [FilteringTextInputFormatter.digitsOnly],
      hint: '10-digit mobile',
    );
    final addressField = AdminTextField(
      label: 'Full address',
      controller: _addressController,
      focusNode: _addressFocus,
      compact: true,
      minLines: 1,
      maxLines: 2,
    );
    final countryDropdown = AdminDropdown(
      label: 'Country',
      value: _selectedCountry,
      items: const ['India', 'Other'],
      compact: true,
      onChanged: (v) => setState(() {
        _selectedCountry = v!;
        _dirty = true;
      }),
    );
    final stateDropdown = AdminDropdown(
      label: 'State',
      value: _selectedState,
      items: IndiaData.states,
      hint: 'Select state',
      compact: true,
      onChanged: (v) => setState(() {
        _selectedState = v;
        _selectedDistrict = null;
        _dirty = true;
      }),
    );
    final districtDropdown = AdminDropdown(
      label: 'District',
      value: _selectedDistrict,
      items: _selectedState == null
          ? const []
          : IndiaData.getDistricts(_selectedState!),
      hint: _selectedState == null ? 'State first' : 'Select district',
      compact: true,
      onChanged: (v) => setState(() {
        _selectedDistrict = v;
        _dirty = true;
      }),
    );

    return AdminCard(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('Business identity & address'),
          if (wideFields) ...[
            _flexRow([(nameField, 5), (codeField, 2)], gap: hGap),
            SizedBox(height: vGap),
            _flexRow([(emailField, 3), (phoneField, 2)], gap: hGap),
            SizedBox(height: vGap),
            addressField,
            SizedBox(height: vGap),
            _flexRow([
              (countryDropdown, 2),
              (stateDropdown, 3),
              (districtDropdown, 3),
            ], gap: hGap),
          ] else ...[
            nameField,
            SizedBox(height: vGap),
            _flexRow([(codeField, 2), (phoneField, 3)], gap: hGap),
            SizedBox(height: vGap),
            emailField,
            SizedBox(height: vGap),
            addressField,
            SizedBox(height: vGap),
            if (maxWidth >= 430)
              _flexRow([
                (countryDropdown, 2),
                (stateDropdown, 3),
                (districtDropdown, 3),
              ], gap: hGap)
            else ...[
              _flexRow([(countryDropdown, 2), (stateDropdown, 3)], gap: hGap),
              SizedBox(height: vGap),
              districtDropdown,
            ],
          ],
        ],
      ),
    );
  }

  Widget? _missingTaxBadge(AdminTokens t) {
    final gstinMissing = _hasGst && _gstinController.text.trim().isEmpty;
    final panMissing = _panController.text.trim().isEmpty;
    final missing = (gstinMissing ? 1 : 0) + (panMissing ? 1 : 0);
    if (missing == 0) return null;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: t.accentTint,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '$missing missing',
        style: GoogleFonts.inter(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: t.accentText,
        ),
      ),
    );
  }

  Widget _gstinField() {
    final gstinMissing = _hasGst && _gstinController.text.trim().isEmpty;
    return AdminTextField(
      label: 'GSTIN',
      controller: _gstinController,
      focusNode: _gstinFocus,
      nextFocus: _panFocus,
      compact: true,
      maxLength: 15,
      validator: _validateGstin,
      formatters: [UpperCaseTextFormatter()],
      hint: '29ABCDE1234F1Z5',
      highlight: gstinMissing,
    );
  }

  Widget _panField() {
    final panMissing = _panController.text.trim().isEmpty;
    return AdminTextField(
      label: 'PAN number',
      controller: _panController,
      focusNode: _panFocus,
      compact: true,
      maxLength: 10,
      validator: _validatePan,
      formatters: [UpperCaseTextFormatter()],
      hint: 'ABCDE1234F',
      highlight: panMissing,
    );
  }

  Widget _taxCard({
    required EdgeInsetsGeometry padding,
    required bool inlineRow,
    required bool splitTaxFields,
  }) {
    final t = AdminTokens.of(context);
    final gstToggle = _CompactSwitchTile(
      title: 'Enable GST',
      subtitle: inlineRow ? 'CGST & SGST' : 'Calculate CGST & SGST on bills',
      value: _hasGst,
      onChanged: (v) => _setFlag(() => _hasGst = v),
    );

    return AdminCard(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('Tax details', trailing: _missingTaxBadge(t)),
          if (inlineRow)
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(flex: 4, child: gstToggle),
                if (_hasGst) ...[
                  const SizedBox(width: 10),
                  Expanded(flex: 4, child: _gstinField()),
                ],
                const SizedBox(width: 10),
                Expanded(flex: 3, child: _panField()),
              ],
            )
          else ...[
            gstToggle,
            const SizedBox(height: 10),
            if (_hasGst && splitTaxFields)
              _flexRow([(_gstinField(), 3), (_panField(), 2)], gap: 10)
            else if (_hasGst) ...[
              _gstinField(),
              const SizedBox(height: 8),
              _panField(),
            ] else
              _panField(),
          ],
        ],
      ),
    );
  }

  List<Widget> _operationSwitches() => [
    _CompactSwitchTile(
      title: 'Table management',
      subtitle: 'Floor plan & table sessions',
      value: _hasTableManagement,
      onChanged: (v) => _setFlag(() => _hasTableManagement = v),
    ),
    _CompactSwitchTile(
      title: 'Item variants',
      subtitle: 'Sizes or portions per item',
      value: _hasItemVariants,
      onChanged: (v) => _setFlag(() => _hasItemVariants = v),
    ),
    _CompactSwitchTile(
      title: 'Show item images',
      subtitle: 'Compact menu when off',
      value: _showItemImages,
      onChanged: (v) => _setFlag(() => _showItemImages = v),
    ),
    _CompactSwitchTile(
      title: 'Buffet master',
      subtitle: 'Session-wise per-person rates',
      value: _hasBuffetMaster,
      onChanged: (v) => _setFlag(() => _hasBuffetMaster = v),
    ),
  ];

  Widget _operationsCard({
    required EdgeInsetsGeometry padding,
    required int columns,
  }) {
    final switches = _operationSwitches();
    return AdminCard(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('Operational settings'),
          if (columns == 2) ...[
            _flexRow([(switches[0], 1), (switches[1], 1)], gap: 8),
            const SizedBox(height: 8),
            _flexRow([(switches[2], 1), (switches[3], 1)], gap: 8),
          ] else
            for (var i = 0; i < switches.length; i++) ...[
              if (i > 0) const SizedBox(height: 3),
              switches[i],
            ],
        ],
      ),
    );
  }

  Widget _combinedTaxAndOpsCard({
    required double maxWidth,
    required EdgeInsetsGeometry padding,
  }) {
    final t = AdminTokens.of(context);
    final switches = _operationSwitches();
    final canSplitTax = _hasGst && (maxWidth - 28) >= 290;

    return AdminCard(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('Tax details', trailing: _missingTaxBadge(t)),
          _CompactSwitchTile(
            title: 'Enable GST',
            subtitle: 'Calculate CGST & SGST on bills',
            value: _hasGst,
            onChanged: (v) => _setFlag(() => _hasGst = v),
          ),
          const SizedBox(height: 8),
          if (canSplitTax)
            _flexRow([(_gstinField(), 3), (_panField(), 2)], gap: 10)
          else if (_hasGst) ...[
            _gstinField(),
            const SizedBox(height: 8),
            _panField(),
          ] else
            _panField(),
          Divider(height: 20, color: t.border),
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text('OPERATIONAL SETTINGS', style: adminLabelStyle(t)),
          ),
          for (var i = 0; i < switches.length; i++) ...[
            if (i > 0) const SizedBox(height: 6),
            switches[i],
          ],
        ],
      ),
    );
  }

  Widget _billPreview({VoidCallback? onClose}) {
    return _BillPreview(
      name: _nameController.text.trim(),
      address: _addressController.text.trim(),
      location: _location,
      phone: _phoneController.text.trim(),
      gstin: _hasGst ? _gstinController.text.trim() : '',
      hasGst: _hasGst,
      onClose: onClose,
    );
  }
}

// ─── Compact switch tile ─────────────────────────────────────────────────────

class _CompactSwitchTile extends StatelessWidget {
  const _CompactSwitchTile({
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
    final t = AdminTokens.of(context);
    return Material(
      color: t.subtle,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => onChanged(!value),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 2, 6, 2),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: t.text,
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(fontSize: 11, color: t.muted),
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: 28,
                child: Transform.scale(
                  scale: 0.78,
                  alignment: Alignment.centerRight,
                  child: Switch(
                    value: value,
                    onChanged: onChanged,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    activeThumbColor: Colors.white,
                    activeTrackColor: AdminTokens.success,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Live bill preview ───────────────────────────────────────────────────────

/// A sample receipt showing how the company details print on a bill. Uses
/// fixed sample items; only the header (company details) and the GST lines
/// follow the form.
class _BillPreview extends StatelessWidget {
  const _BillPreview({
    required this.name,
    required this.address,
    required this.location,
    required this.phone,
    required this.gstin,
    required this.hasGst,
    this.onClose,
  });

  final String name;
  final String address;
  final String location;
  final String phone;
  final String gstin;
  final bool hasGst;
  final VoidCallback? onClose;

  static const _items = [('Cappuccino', 2, 140.0), ('Veg Sandwich', 1, 150.0)];
  static const _gstRate = 0.025;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final subtotal = _items.fold<double>(0, (s, i) => s + i.$2 * i.$3);
    final halfTax = hasGst ? subtotal * _gstRate : 0.0;
    final total = subtotal + halfTax * 2;
    final mono = GoogleFonts.jetBrainsMono(
      fontSize: 11.5,
      height: 1.45,
      color: const Color(0xFF1C1C1E),
    );

    Widget center(String s, {bool bold = false}) => Text(
      s,
      textAlign: TextAlign.center,
      style: bold
          ? mono.copyWith(fontSize: 13.5, fontWeight: FontWeight.w700)
          : mono,
    );
    Widget line(String l, String r, {bool bold = false}) {
      final st = bold
          ? mono.copyWith(fontSize: 13, fontWeight: FontWeight.w700)
          : mono;
      return Row(
        children: [
          Expanded(child: Text(l, style: st)),
          MoneyText(r, style: st),
        ],
      );
    }

    const dash = Padding(
      padding: EdgeInsets.symmetric(vertical: 6),
      child: _DashedLine(),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('LIVE BILL PREVIEW', style: adminLabelStyle(t)),
            ),
            Container(
              width: 7,
              height: 7,
              decoration: const BoxDecoration(
                color: AdminTokens.success,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              'Live',
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AdminTokens.success,
              ),
            ),
            if (onClose != null) ...[
              const SizedBox(width: 6),
              IconButton(
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                tooltip: 'Close preview',
                onPressed: onClose,
                icon: Icon(Icons.close_rounded, size: 18, color: t.muted),
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
          decoration: BoxDecoration(
            color: t.isDark ? const Color(0xFF2A2420) : const Color(0xFFF3ECE4),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Transform.rotate(
            angle: -0.015,
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(4),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x2E3C2814),
                    blurRadius: 28,
                    offset: Offset(0, 12),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  center(
                    name.isEmpty ? 'YOUR COMPANY' : name.toUpperCase(),
                    bold: true,
                  ),
                  if (address.isNotEmpty) center(address),
                  if (location.isNotEmpty) center(location),
                  if (phone.isNotEmpty) center('Ph: $phone'),
                  if (gstin.isNotEmpty) center('GSTIN: $gstin'),
                  dash,
                  line('Bill #1042', 'T4'),
                  dash,
                  for (final i in _items)
                    line('${i.$2} x ${i.$1}', (i.$2 * i.$3).toStringAsFixed(2)),
                  if (hasGst) ...[
                    line('CGST 2.5%', halfTax.toStringAsFixed(2)),
                    line('SGST 2.5%', halfTax.toStringAsFixed(2)),
                  ],
                  dash,
                  line('TOTAL', '₹${total.toStringAsFixed(2)}', bold: true),
                  const SizedBox(height: 8),
                  center('Thank you! Visit again'),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Updates as you type, matching customer bills.',
          style: GoogleFonts.inter(fontSize: 12, color: t.muted),
        ),
      ],
    );
  }
}

class _DashedLine extends StatelessWidget {
  const _DashedLine();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final count = (c.maxWidth / 6).floor();
        return Row(
          children: List.generate(
            count,
            (_) => Expanded(
              child: Container(
                height: 1,
                margin: const EdgeInsets.symmetric(horizontal: 1.5),
                color: const Color(0xFF8A817A),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ─── Formatters ───────────────────────────────────────────────────────────────

class UpperCaseTextFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) => newValue.copyWith(text: newValue.text.toUpperCase());
}
