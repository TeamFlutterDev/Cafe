import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/backend/backend.dart';
import '../../../core/utils/api_helper.dart';
import '../../../core/utils/network_check.dart' as net;
import '../../../models/models.dart';
import '../../../core/widgets/shell_menu_button.dart';
import 'widgets/admin_ui.dart';

// ─── Screen ───────────────────────────────────────────────────────────────────

class MyProfileScreen extends StatefulWidget {
  final UserProfile user;
  const MyProfileScreen({super.key, required this.user});

  @override
  State<MyProfileScreen> createState() => _MyProfileScreenState();
}

class _MyProfileScreenState extends State<MyProfileScreen> {
  bool _isLoading = false;
  UserPermission? _permissions;
  XFile? _pickedImage;
  Uint8List? _pickedImageBytes;

  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();
  final _nameFocus = FocusNode();
  final _phoneFocus = FocusNode();
  final _emailFocus = FocusNode();

  late UserProfile _profile;

  @override
  void initState() {
    super.initState();
    _profile = widget.user;
    _resetForm();
    _loadPermissions();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _nameFocus.dispose();
    _phoneFocus.dispose();
    _emailFocus.dispose();
    super.dispose();
  }

  // ─── Network ──────────────────────────────────────────────────────────────

  Future<bool> _hasNetwork() => net.hasNetwork();

  Future<bool> _checkNetworkAndWarn() async {
    if (!await _hasNetwork()) {
      _showError('No internet connection. Check your network and retry.');
      return false;
    }
    return true;
  }

  void _showError(String msg, {VoidCallback? onRetry}) {
    if (!mounted) return;
    AppFeedback.toast(context, msg, isError: true, onRetry: onRetry);
  }

  void _showSuccess(String msg) {
    if (!mounted) return;
    AppFeedback.success(context, msg);
  }

  // ─── Data ──────────────────────────────────────────────────────────────────

  Future<void> _loadPermissions() async {
    if (_isLoading) return;
    setState(() => _isLoading = true);
    try {
      if (!await _checkNetworkAndWarn()) return;
      final data = await Backend.getUserPermissions(
        _profile.id,
      ).timeout(const Duration(seconds: 10));
      if (data != null && mounted) {
        setState(() => _permissions = UserPermission.fromJson(data));
      }
    } on TimeoutException {
      _showError('Request timed out.', onRetry: _loadPermissions);
    } on SocketException {
      _showError('Network error.', onRetry: _loadPermissions);
    } catch (e) {
      _showError('Failed to load: $e', onRetry: _loadPermissions);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Fills the form from the saved profile and drops any unsaved photo.
  void _resetForm() {
    _nameController.text = _profile.fullName;
    _phoneController.text = _profile.phone ?? '';
    _emailController.text = _profile.email ?? '';
    _pickedImage = null;
    _pickedImageBytes = null;
  }

  void _discardChanges() => setState(_resetForm);

  bool get _dirty =>
      _pickedImage != null ||
      _nameController.text.trim() != _profile.fullName ||
      _phoneController.text.trim() != (_profile.phone ?? '') ||
      _emailController.text.trim() != (_profile.email ?? '');

  Future<void> _pickImage() async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 80,
    );
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    if (!mounted) return;
    setState(() {
      _pickedImage = picked;
      _pickedImageBytes = bytes;
    });
  }

  Future<void> _saveProfile() async {
    if (_isLoading) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (!await _checkNetworkAndWarn()) return;

    setState(() => _isLoading = true);
    try {
      String? newAvatarUrl = _profile.avatarUrl;

      if (_pickedImage != null && _pickedImageBytes != null) {
        final ext = _pickedImage!.name.split('.').last.toLowerCase();
        newAvatarUrl = await Backend.uploadAvatar(
          _profile.id,
          _pickedImageBytes!,
          ext,
        ).timeout(const Duration(seconds: 30));
      }

      await Backend.updateOwnProfile(
        userId: _profile.id,
        userName: _nameController.text.trim(),
        phone: _phoneController.text.trim().isEmpty
            ? null
            : _phoneController.text.trim(),
        email: _emailController.text.trim().isEmpty
            ? null
            : _emailController.text.trim(),
        avatarUrl: newAvatarUrl,
      ).timeout(const Duration(seconds: 10));

      final updated = UserProfile(
        id: _profile.id,
        companyId: _profile.companyId,
        role: _profile.role,
        fullName: _nameController.text.trim(),
        employeeCode: _profile.employeeCode,
        username: _profile.username,
        phone: _phoneController.text.trim().isEmpty
            ? null
            : _phoneController.text.trim(),
        email: _emailController.text.trim().isEmpty
            ? null
            : _emailController.text.trim(),
        avatarUrl: newAvatarUrl,
        isActive: _profile.isActive,
        lastLogin: _profile.lastLogin,
        createdAt: _profile.createdAt,
      );

      if (mounted) {
        setState(() {
          _profile = updated;
          _pickedImage = null;
          _pickedImageBytes = null;
        });
        _showSuccess('Profile updated successfully');
      }
    } on TimeoutException {
      _showError('Request timed out.', onRetry: _saveProfile);
    } on SocketException {
      _showError('Network error.', onRetry: _saveProfile);
    } catch (e) {
      _showError('Failed to save: $e', onRetry: _saveProfile);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // ─── Build ─────────────────────────────────────────────────────────────────

  static const _wideBreakpoint = 900.0;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return Scaffold(
      backgroundColor: t.bg,
      body: SafeArea(
        bottom: false,
        child: Form(
          key: _formKey,
          child: Column(
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, c) {
                    final pad = c.maxWidth >= 600 ? 32.0 : 16.0;
                    final wide = c.maxWidth >= _wideBreakpoint;
                    return ListView(
                      padding: EdgeInsets.fromLTRB(pad, 24, pad, 28),
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ShellMenuButton(color: t.text),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('ACCOUNT', style: adminLabelStyle(t)),
                                  const SizedBox(height: 4),
                                  Text(
                                    'My Profile',
                                    style: GoogleFonts.spaceGrotesk(
                                      fontSize: 30,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: -0.3,
                                      color: t.text,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Your details, login and what you can do '
                                    'in the POS.',
                                    style: GoogleFonts.inter(
                                      fontSize: 14,
                                      color: t.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        _summaryCard(),
                        const SizedBox(height: 20),
                        if (wide)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(flex: 6, child: _detailsCard()),
                              const SizedBox(width: 20),
                              Expanded(flex: 5, child: _permissionsCard()),
                            ],
                          )
                        else ...[
                          _detailsCard(),
                          const SizedBox(height: 16),
                          _permissionsCard(),
                        ],
                      ],
                    );
                  },
                ),
              ),
              AdminSaveBar(
                dirty: _dirty,
                saving: _isLoading,
                onDiscard: _discardChanges,
                onSave: _saveProfile,
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ─── Summary ───────────────────────────────────────────────────────────────

  Widget _summaryCard() {
    final (pillBg, pillFg) = _rolePillColors(_profile.role);
    final ImageProvider? image = _pickedImageBytes != null
        ? MemoryImage(_pickedImageBytes!)
        : (_profile.avatarUrl?.isNotEmpty == true
              ? NetworkImage(_profile.avatarUrl!)
              : null);
    final initials = _profile.fullName
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .take(2)
        .map((w) => w[0].toUpperCase())
        .join();
    const soft = Color(0xFFD9CFC4);

    Widget stat(String label, String value) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: GoogleFonts.inter(fontSize: 12, color: soft)),
        const SizedBox(height: 2),
        Text(
          value,
          style: GoogleFonts.spaceGrotesk(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
      ],
    );

    final p = _permissions;
    final on = p == null ? null : _permGroups(p).expand((g) => g.$2);
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1E),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Wrap(
        spacing: 24,
        runSpacing: 20,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Tooltip(
            message: 'Change photo',
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: _isLoading ? null : _pickImage,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  CircleAvatar(
                    radius: 44,
                    backgroundColor: const Color(0xFFFFE0C2),
                    backgroundImage: image,
                    child: image == null
                        ? Text(
                            initials.isEmpty ? '?' : initials,
                            style: GoogleFonts.spaceGrotesk(
                              fontSize: 32,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF8A3000),
                            ),
                          )
                        : null,
                  ),
                  Positioned(
                    right: -2,
                    bottom: -2,
                    child: Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: AdminTokens.primary,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: const Color(0xFF1C1C1E),
                          width: 3,
                        ),
                      ),
                      child: const Icon(
                        Icons.camera_alt_rounded,
                        size: 14,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 220, maxWidth: 420),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      _profile.fullName,
                      style: GoogleFonts.spaceGrotesk(
                        fontSize: 26,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: pillBg,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        _cap(_profile.role),
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: pillFg,
                        ),
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _profile.isActive
                                ? const Color(0xFF66BB6A)
                                : const Color(0xFF9E948A),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          _profile.isActive ? 'Active' : 'Inactive',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            color: _profile.isActive
                                ? const Color(0xFFA5D6A7)
                                : soft,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  [
                    _profile.employeeCode,
                    if (_profile.username?.isNotEmpty == true)
                      '@${_profile.username}',
                  ].join(' · '),
                  style: GoogleFonts.inter(fontSize: 14, color: soft),
                ),
              ],
            ),
          ),
          Wrap(
            spacing: 28,
            runSpacing: 12,
            children: [
              if (_profile.createdAt != null)
                stat('Member since', _formatDate(_profile.createdAt!)),
              if (_profile.lastLogin != null)
                stat('Last login', _formatDateTime(_profile.lastLogin!)),
              if (on != null)
                stat(
                  'Access',
                  '${on.where((x) => x.$2).length} of ${on.length} on',
                ),
            ],
          ),
        ],
      ),
    );
  }

  // ─── Details ───────────────────────────────────────────────────────────────

  Widget _detailsCard() {
    final t = AdminTokens.of(context);
    Widget readOnly(String label, String value) => AdminField(
      label: label,
      child: Container(
        height: 46,
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: t.subtle,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: t.border),
        ),
        child: Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.inter(fontSize: 14, color: t.muted),
        ),
      ),
    );

    return AdminCard(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _cardTitle('Personal details', 'You can edit these'),
          const SizedBox(height: 16),
          AdminTextField(
            label: 'Full name',
            controller: _nameController,
            focusNode: _nameFocus,
            nextFocus: _phoneFocus,
            validator: (v) =>
                v == null || v.trim().isEmpty ? 'Name is required' : null,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 14),
          _pair(
            AdminTextField(
              label: 'Phone',
              controller: _phoneController,
              focusNode: _phoneFocus,
              nextFocus: _emailFocus,
              keyboardType: TextInputType.phone,
              validator: (v) {
                if (v == null || v.trim().isEmpty) return null;
                final digits = v.replaceAll(RegExp(r'\D'), '');
                if (digits.length != 10) {
                  return 'Enter a valid 10-digit number';
                }
                return null;
              },
              onChanged: (_) => setState(() {}),
            ),
            AdminTextField(
              label: 'Email',
              controller: _emailController,
              focusNode: _emailFocus,
              keyboardType: TextInputType.emailAddress,
              validator: (v) {
                if (v == null || v.trim().isEmpty) return null;
                final emailRx = RegExp(r'^[\w.+-]+@[\w-]+\.[a-zA-Z]{2,}$');
                if (!emailRx.hasMatch(v.trim())) return 'Enter a valid email';
                return null;
              },
              onChanged: (_) => setState(() {}),
            ),
          ),
          const SizedBox(height: 18),
          Divider(height: 1, color: t.border),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Text('Login', style: adminHeadingStyle(t, size: 15)),
              ),
              Icon(Icons.lock_outline_rounded, size: 14, color: t.muted),
              const SizedBox(width: 6),
              Text(
                'Set by your admin',
                style: GoogleFonts.inter(fontSize: 12.5, color: t.muted),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _pair(
            readOnly('Employee code', _profile.employeeCode),
            readOnly(
              'Username',
              _profile.username?.isNotEmpty == true ? _profile.username! : '—',
            ),
          ),
          const SizedBox(height: 14),
          readOnly('Role', _cap(_profile.role)),
        ],
      ),
    );
  }

  Widget _pair(Widget a, Widget b) => LayoutBuilder(
    builder: (context, c) => c.maxWidth < 380
        ? Column(children: [a, const SizedBox(height: 14), b])
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: a),
              const SizedBox(width: 12),
              Expanded(child: b),
            ],
          ),
  );

  Widget _cardTitle(String title, String note) {
    final t = AdminTokens.of(context);
    return Row(
      children: [
        Expanded(child: Text(title, style: adminHeadingStyle(t, size: 18))),
        Text(note, style: GoogleFonts.inter(fontSize: 12.5, color: t.muted)),
      ],
    );
  }

  // ─── Permissions ───────────────────────────────────────────────────────────

  static List<(String, List<(String, bool)>)> _permGroups(UserPermission p) => [
    (
      'Billing',
      [
        ('Create bills / KOTs', p.canCreateBill),
        ('Edit bill items', p.canEditBill),
        ('Void items', p.canVoidItems),
        ('Cancel bills', p.canCancelBill),
        ('Apply discounts', p.canApplyDiscount),
      ],
    ),
    (
      'Access',
      [
        ('View dashboard', p.canViewDashboard),
        ('View reports', p.canViewReports),
      ],
    ),
    (
      'Administration',
      [
        ('Manage menu items', p.canManageItems),
        ('Manage tables', p.canManageTables),
        ('Manage users', p.canManageUsers),
        ('System settings', p.canManageSettings),
        ('Manage stock', p.canManageStock),
      ],
    ),
  ];

  Widget _permissionsCard() {
    final t = AdminTokens.of(context);
    final p = _permissions;
    return AdminCard(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _cardTitle('What you can do', 'Ask an admin to change'),
          const SizedBox(height: 16),
          if (p == null)
            _isLoading
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Center(child: CircularProgressIndicator()),
                  )
                : Align(
                    alignment: Alignment.centerLeft,
                    child: AdminButton(
                      label: 'Load permissions',
                      icon: Icons.refresh_rounded,
                      onPressed: _loadPermissions,
                    ),
                  )
          else
            for (final (title, items) in _permGroups(p)) ...[
              Row(
                children: [
                  Expanded(
                    child: Text(title.toUpperCase(), style: adminLabelStyle(t)),
                  ),
                  Text(
                    '${items.where((i) => i.$2).length} of ${items.length}',
                    style: GoogleFonts.inter(fontSize: 12, color: t.muted),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [for (final (l, on) in items) _permChip(l, on)],
              ),
              const SizedBox(height: 16),
            ],
        ],
      ),
    );
  }

  Widget _permChip(String label, bool on) {
    final t = AdminTokens.of(context);
    final fg = on
        ? (t.isDark ? const Color(0xFFA5D6A7) : const Color(0xFF1B5E20))
        : t.muted;
    return Container(
      height: 34,
      padding: const EdgeInsets.fromLTRB(6, 0, 12, 0),
      decoration: BoxDecoration(
        color: on
            ? AdminTokens.success.withValues(alpha: t.isDark ? 0.18 : 0.07)
            : t.surface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: on ? AdminTokens.success.withValues(alpha: 0.3) : t.border,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: on ? AdminTokens.success : t.subtle,
            ),
            child: Icon(
              on ? Icons.check_rounded : Icons.remove_rounded,
              size: 14,
              color: on ? Colors.white : t.muted,
            ),
          ),
          const SizedBox(width: 7),
          Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }

  // ─── Helpers ───────────────────────────────────────────────────────────────

  static String _cap(String s) =>
      s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1).toLowerCase()}';

  /// Role pill colours tuned for the dark summary card.
  static (Color, Color) _rolePillColors(String role) {
    final c = switch (role.toLowerCase()) {
      'admin' => const Color(0xFFB39DDB),
      'manager' => const Color(0xFF9FA8DA),
      'cashier' => const Color(0xFF90CAF9),
      'waiter' => const Color(0xFF80CBC4),
      'kitchen' => const Color(0xFFFFCC80),
      _ => const Color(0xFFD9CFC4),
    };
    return (c.withValues(alpha: 0.18), c);
  }

  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  String _formatDate(DateTime dt) =>
      '${dt.day} ${_months[dt.month - 1]} ${dt.year}';

  String _formatDateTime(DateTime dt) {
    final local = dt.toLocal();
    final now = DateTime.now();
    final h = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final m = local.minute.toString().padLeft(2, '0');
    final ampm = local.hour < 12 ? 'AM' : 'PM';
    final sameDay =
        local.year == now.year &&
        local.month == now.month &&
        local.day == now.day;
    return sameDay
        ? 'Today, $h:$m $ampm'
        : '${local.day} ${_months[local.month - 1]}, $h:$m $ampm';
  }
}
