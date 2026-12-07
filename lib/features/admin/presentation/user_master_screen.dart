import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/backend/backend.dart';
import '../../../core/utils/api_helper.dart';
import '../../../core/utils/network_check.dart' as net;
import '../../../models/models.dart';
import '../../../models/waiter.dart';
import '../../../providers/providers.dart';
import 'widgets/admin_ui.dart';

// ─── Role meta ───────────────────────────────────────────────────────────────

const _roles = ['admin', 'manager', 'cashier', 'waiter', 'kitchen'];

/// (background, foreground) for a role pill/avatar; readable in both themes.
(Color, Color) _rolePalette(String role, bool isDark) {
  final (Color light, Color dark) = switch (role.toLowerCase()) {
    'admin' => (const Color(0xFF4527A0), const Color(0xFFB39DDB)),
    'manager' => (const Color(0xFF283593), const Color(0xFF9FA8DA)),
    'cashier' => (const Color(0xFF0D47A1), const Color(0xFF90CAF9)),
    'waiter' => (const Color(0xFF00695C), const Color(0xFF80CBC4)),
    'kitchen' => (const Color(0xFF8A3000), const Color(0xFFFFCC80)),
    _ => (const Color(0xFF4A4540), const Color(0xFFD9CFC4)),
  };
  return isDark
      ? (dark.withValues(alpha: 0.16), dark)
      : (light.withValues(alpha: 0.10), light);
}

IconData _roleIcon(String role) => switch (role.toLowerCase()) {
  'admin' => Icons.admin_panel_settings_rounded,
  'manager' => Icons.manage_accounts_rounded,
  'cashier' => Icons.point_of_sale_rounded,
  'waiter' => Icons.room_service_rounded,
  'kitchen' => Icons.restaurant_rounded,
  _ => Icons.person_rounded,
};

// ─── Screen ──────────────────────────────────────────────────────────────────

class UserMasterScreen extends ConsumerStatefulWidget {
  const UserMasterScreen({super.key});

  @override
  ConsumerState<UserMasterScreen> createState() => _UserMasterScreenState();
}

class _UserMasterScreenState extends ConsumerState<UserMasterScreen> {
  bool _isLoading = false;
  List<UserProfile> _users = [];
  bool _isEditing = false;
  UserProfile? _selectedUser;
  UserPermission? _selectedPermissions;

  // Form
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _codeController = TextEditingController();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();

  // Focus chain: name → code → username → password → phone → email
  final _nameFocus = FocusNode();
  final _codeFocus = FocusNode();
  final _usernameFocus = FocusNode();
  final _passwordFocus = FocusNode();
  final _phoneFocus = FocusNode();
  final _emailFocus = FocusNode();

  String _selectedRole = 'cashier';
  bool _isActive = true;
  bool _isWaiterEligible = false;
  int? _colorSlot;
  bool _showPassword = false;
  XFile? _pickedImage;
  Uint8List? _pickedImageBytes;
  String? _avatarUrl;
  int _selectedTab = 0;

  @override
  void initState() {
    super.initState();
    _loadUsers();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _codeController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _nameFocus.dispose();
    _codeFocus.dispose();
    _usernameFocus.dispose();
    _passwordFocus.dispose();
    _phoneFocus.dispose();
    _emailFocus.dispose();
    super.dispose();
  }

  // ─── Network ───────────────────────────────────────────────────────────────

  Future<bool> _hasNetwork() => net.hasNetwork();

  Future<bool> _checkNetworkAndWarn() async {
    if (!await _hasNetwork()) {
      _showError('No internet connection. Check your network and retry.');
      return false;
    }
    return true;
  }

  // ─── Data ──────────────────────────────────────────────────────────────────

  // No `_isLoading` guard: _saveUser reloads while it is still true.
  Future<void> _loadUsers() async {
    if (!await _checkNetworkAndWarn()) return;
    setState(() => _isLoading = true);
    try {
      final user = ref.read(authStateProvider).value;
      if (user == null) return;
      final data = await Backend.getUsersForCompany(
        user.companyId,
      ).timeout(const Duration(seconds: 15));
      if (mounted) {
        setState(
          () => _users = data.map((e) => UserProfile.fromJson(e)).toList(),
        );
      }
    } on TimeoutException {
      _showError(
        'Request timed out. Check your connection.',
        onRetry: _loadUsers,
      );
    } on SocketException {
      _showError('Network error. Check your connection.', onRetry: _loadUsers);
    } catch (e) {
      _showError('Failed to load users: $e', onRetry: _loadUsers);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _startCreate() {
    setState(() {
      _isEditing = true;
      _selectedTab = 0;
      _selectedUser = null;
      _selectedPermissions = UserPermission(userId: const Uuid().v4());
      _clearForm();
    });
  }

  Future<void> _startEdit(UserProfile user) async {
    if (_isLoading) return;
    if (!await _checkNetworkAndWarn()) return;
    setState(() => _isLoading = true);
    try {
      final permsData = await Backend.getUserPermissions(
        user.id,
      ).timeout(const Duration(seconds: 15));
      if (!mounted) return;
      setState(() {
        _isEditing = true;
        _selectedTab = 0;
        _selectedUser = user;
        _selectedPermissions = permsData != null
            ? UserPermission.fromJson(permsData)
            : UserPermission(userId: user.id);
        _nameController.text = user.fullName;
        _codeController.text = user.employeeCode;
        _usernameController.text = user.username ?? '';
        _passwordController.text = '';
        _phoneController.text = user.phone ?? '';
        _emailController.text = user.email ?? '';
        _selectedRole = user.role;
        _isActive = user.isActive;
        _isWaiterEligible = user.isWaiterEligible;
        _colorSlot = user.colorSlot;
        _avatarUrl = user.avatarUrl;
        _pickedImage = null;
        _pickedImageBytes = null;
        _showPassword = false;
      });
    } on TimeoutException {
      _showError('Request timed out.', onRetry: () => _startEdit(user));
    } on SocketException {
      _showError(
        'Network error. Check your connection.',
        onRetry: () => _startEdit(user),
      );
    } catch (e) {
      _showError('Failed to load user: $e', onRetry: () => _startEdit(user));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _clearForm() {
    _nameController.clear();
    _codeController.clear();
    _usernameController.clear();
    _passwordController.clear();
    _phoneController.clear();
    _emailController.clear();
    _selectedRole = 'cashier';
    _isActive = true;
    _isWaiterEligible = false;
    _colorSlot = null;
    _avatarUrl = null;
    _pickedImage = null;
    _pickedImageBytes = null;
    _showPassword = false;
  }

  Future<void> _pickImage() async {
    final image = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 50,
    );
    if (image == null) return;
    final bytes = await image.readAsBytes();
    if (!mounted) return;
    setState(() {
      _pickedImage = image;
      _pickedImageBytes = bytes;
    });
  }

  Future<void> _saveUser() async {
    if (_isLoading) return;
    if (!_formKey.currentState!.validate()) return;
    if (!await _checkNetworkAndWarn()) return;

    setState(() => _isLoading = true);
    try {
      final authUser = ref.read(authStateProvider).value!;
      final userId = _selectedUser?.id ?? const Uuid().v4();

      String? currentAvatarUrl = _avatarUrl;
      if (_pickedImage != null && _pickedImageBytes != null) {
        final ext = _pickedImage!.name.split('.').last;
        currentAvatarUrl = await Backend.uploadAvatar(
          userId,
          _pickedImageBytes!,
          ext,
        ).timeout(const Duration(seconds: 30));
      }

      final isWaiter = _isWaiterEligible || _selectedRole == 'waiter';
      final resolvedSlot = isWaiter
          ? (_colorSlot ?? nextWaiterColorSlot(_users, excludeUserId: userId))
          : null;

      final userData = {
        'id': userId,
        'company_id': authUser.companyId,
        'user_name': _nameController.text.trim(),
        'employee_code': _codeController.text.trim(),
        'username': _usernameController.text.trim(),
        'user_role': _selectedRole,
        'mob_number': _phoneController.text.trim(),
        'user_email': _emailController.text.trim(),
        'user_active': _isActive,
        'is_waiter': isWaiter,
        'color_slot': resolvedSlot,
        'avatar_url': currentAvatarUrl,
      };

      if (_passwordController.text.isNotEmpty) {
        userData['password'] = _passwordController.text;
      } else if (_selectedUser == null) {
        throw 'Password is required for new users';
      }

      final permissions = _selectedPermissions!.toJson();
      permissions['user_id'] = userId;

      await Backend.upsertUserWithPermissions(
        userData: userData,
        permissionData: permissions,
        isNew: _selectedUser == null,
      ).timeout(const Duration(seconds: 20));

      if (mounted) {
        _showSuccess(
          _selectedUser == null
              ? 'User created successfully.'
              : 'User updated successfully.',
        );
        setState(() => _isEditing = false);
        // Stock screens keep their own cached staff list.
        ref.invalidate(companyUsersProvider(authUser.companyId));
        _loadUsers();
      }
    } on TimeoutException {
      _showError(
        'Request timed out. Check your connection.',
        onRetry: _saveUser,
      );
    } on SocketException {
      _showError('Network error. Check your connection.', onRetry: _saveUser);
    } catch (e) {
      _showError('Failed to save: $e', onRetry: _saveUser);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // ─── Force logout ──────────────────────────────────────────────────────────

  Future<void> _forceLogoutUser(UserProfile user) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.error.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                Icons.logout_rounded,
                color: AppColors.error,
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            Text(
              'Force Logout',
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        content: RichText(
          text: TextSpan(
            style: GoogleFonts.inter(
              fontSize: 13,
              color: Theme.of(ctx).textTheme.bodyMedium?.color,
            ),
            children: [
              const TextSpan(text: 'Deactivate '),
              TextSpan(
                text: user.fullName,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const TextSpan(
                text:
                    '? They will be unable to login until reactivated by an admin.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              'Cancel',
              style: GoogleFonts.inter(
                color: Theme.of(ctx).textTheme.bodySmall?.color,
              ),
            ),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            icon: const Icon(Icons.logout_rounded, size: 16),
            label: Text(
              'Force Logout',
              style: GoogleFonts.inter(fontWeight: FontWeight.w700),
            ),
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    if (!await _checkNetworkAndWarn()) return;

    setState(() => _isLoading = true);
    try {
      await Backend.forceLogoutUser(
        user.id,
      ).timeout(const Duration(seconds: 10));

      _showSuccess('${user.fullName} has been logged out and deactivated.');
      _loadUsers();
    } on TimeoutException {
      _showError('Request timed out.', onRetry: () => _forceLogoutUser(user));
    } on SocketException {
      _showError('Network error.', onRetry: () => _forceLogoutUser(user));
    } catch (e) {
      _showError('Failed: $e', onRetry: () => _forceLogoutUser(user));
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

  /// Role chip filter; null = all roles.
  String? _roleFilter;
  String _query = '';

  static const _wideBreakpoint = 1100.0;

  List<UserProfile> get _visibleUsers {
    final q = _query.trim().toLowerCase();
    return _users.where((u) {
      if (_roleFilter != null && u.role.toLowerCase() != _roleFilter) {
        return false;
      }
      if (q.isEmpty) return true;
      return '${u.fullName} ${u.employeeCode} ${u.username ?? ''}'
          .toLowerCase()
          .contains(q);
    }).toList();
  }

  void _closeEditor() => setState(() => _isEditing = false);

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return Scaffold(
      backgroundColor: t.bg,
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, c) {
            final wide = c.maxWidth >= _wideBreakpoint;
            if (!wide && _isEditing) {
              return Container(color: t.surface, child: _editorPanel());
            }
            final list = _listArea(c.maxWidth >= 600 ? 36 : 16, wide);
            if (!wide) return list;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: list),
                Padding(
                  padding: const EdgeInsets.fromLTRB(0, 24, 36, 24),
                  child: SizedBox(
                    width: 420,
                    child: Container(
                      decoration: BoxDecoration(
                        color: t.surface,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: t.border),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: _isEditing ? _editorPanel() : _emptyPanel(),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  // ─── List ──────────────────────────────────────────────────────────────────

  Widget _listArea(double pad, bool wide) {
    final users = _visibleUsers;
    return RefreshIndicator(
      onRefresh: _loadUsers,
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          pad,
          24,
          wide ? 22 : pad,
          32 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          AdminPageHeader(
            title: 'User Master',
            subtitle: 'Staff logins, roles and access to the POS.',
            actions: [
              AdminButton(
                label: 'Refresh',
                icon: Icons.refresh_rounded,
                onPressed: _isLoading ? null : _loadUsers,
              ),
              AdminButton(
                label: 'New user',
                icon: Icons.person_add_alt_1_rounded,
                primary: true,
                onPressed: _startCreate,
              ),
            ],
          ),
          const SizedBox(height: 20),
          if (_isLoading && _users.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 80),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_users.isEmpty)
            _emptyList()
          else ...[
            _filters(),
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (context, c) => c.maxWidth >= 720
                  ? _userTable(users)
                  : Column(children: [for (final u in users) _userCard(u)]),
            ),
            if (users.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 24),
                child: Center(
                  child: Text(
                    'No users match this filter.',
                    style: GoogleFonts.inter(
                      color: AdminTokens.of(context).muted,
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _filters() {
    final t = AdminTokens.of(context);
    Widget chip(String label, String? value) {
      final selected = _roleFilter == value;
      return ChoiceChip(
        label: Text(label),
        selected: selected,
        showCheckmark: false,
        onSelected: (_) => setState(() => _roleFilter = value),
        labelStyle: GoogleFonts.inter(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: selected ? Colors.white : t.text,
        ),
        selectedColor: const Color(0xFF1C1C1E),
        backgroundColor: t.surface,
        side: BorderSide(color: selected ? Colors.transparent : t.inputBorder),
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      );
    }

    final counts = <String, int>{};
    for (final u in _users) {
      counts.update(u.role.toLowerCase(), (n) => n + 1, ifAbsent: () => 1);
    }
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        chip('All · ${_users.length}', null),
        for (final r in _roles)
          if (counts.containsKey(r)) chip('${_cap(r)} · ${counts[r]}', r),
        SizedBox(
          width: 260,
          child: TextField(
            onChanged: (v) => setState(() => _query = v),
            style: GoogleFonts.inter(fontSize: 14, color: t.text),
            decoration: adminInputDecoration(
              t,
              hint: 'Search name, code or username',
            ).copyWith(prefixIcon: Icon(Icons.search_rounded, color: t.muted)),
          ),
        ),
      ],
    );
  }

  Widget _userTable(List<UserProfile> users) {
    final t = AdminTokens.of(context);
    TextStyle head = adminLabelStyle(t);
    Widget headCell(String s, {int flex = 2}) => Expanded(
      flex: flex,
      child: Text(s.toUpperCase(), style: head),
    );
    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: t.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Container(
            color: t.isDark ? AppColors.darkCard : const Color(0xFFFBF9F6),
            padding: const EdgeInsets.fromLTRB(20, 14, 12, 14),
            child: Row(
              children: [
                headCell('Name', flex: 4),
                headCell('Code'),
                headCell('Username'),
                headCell('Role'),
                headCell('Status'),
                const SizedBox(width: 40),
              ],
            ),
          ),
          for (final u in users) _userRow(u),
        ],
      ),
    );
  }

  Widget _userRow(UserProfile u) {
    final t = AdminTokens.of(context);
    final selected = _isEditing && _selectedUser?.id == u.id;
    final body = GoogleFonts.inter(
      fontSize: 14,
      color: u.isActive ? t.muted : t.muted.withValues(alpha: 0.7),
    );
    return Material(
      color: selected ? t.selectedTint : Colors.transparent,
      child: InkWell(
        onTap: () => _startEdit(u),
        child: Container(
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: t.border),
              left: BorderSide(
                color: selected ? AdminTokens.primary : Colors.transparent,
                width: 3,
              ),
            ),
          ),
          padding: const EdgeInsets.fromLTRB(17, 12, 12, 12),
          child: Row(
            children: [
              Expanded(
                flex: 4,
                child: Row(
                  children: [
                    _avatar(u, size: 38),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            u.fullName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: u.isActive ? t.text : t.muted,
                            ),
                          ),
                          if ((u.email ?? '').isNotEmpty)
                            Text(
                              u.email!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 12.5,
                                color: t.muted,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                flex: 2,
                child: Text(
                  u.employeeCode,
                  style: GoogleFonts.spaceGrotesk(
                    fontSize: 14,
                    color: body.color,
                  ),
                ),
              ),
              Expanded(
                flex: 2,
                child: Text(
                  u.username ?? '—',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: body,
                ),
              ),
              Expanded(
                flex: 2,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _roleAndWaiterPills(u),
                ),
              ),
              Expanded(flex: 2, child: _statusDot(u.isActive)),
              _rowMenu(u),
            ],
          ),
        ),
      ),
    );
  }

  Widget _userCard(UserProfile u) {
    final t = AdminTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: t.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: t.border),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _startEdit(u),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
            child: Row(
              children: [
                _avatar(u, size: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        u.fullName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: u.isActive ? t.text : t.muted,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        u.username != null
                            ? '${u.employeeCode} · @${u.username}'
                            : u.employeeCode,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          color: t.muted,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          _roleAndWaiterPills(u),
                          const SizedBox(width: 10),
                          _statusDot(u.isActive),
                        ],
                      ),
                    ],
                  ),
                ),
                _rowMenu(u),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _rowMenu(UserProfile u) {
    final t = AdminTokens.of(context);
    return PopupMenuButton<String>(
      tooltip: 'More',
      icon: Icon(Icons.more_vert_rounded, color: t.muted, size: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      onSelected: (v) {
        if (v == 'edit') _startEdit(u);
        if (v == 'logout') _forceLogoutUser(u);
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 'edit',
          child: Text(
            u.isActive ? 'Edit user' : 'Reactivate',
            style: GoogleFonts.inter(fontSize: 13),
          ),
        ),
        if (u.isActive)
          PopupMenuItem(
            value: 'logout',
            child: Text(
              'Force logout',
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AdminTokens.danger,
              ),
            ),
          ),
      ],
    );
  }

  Widget _emptyList() {
    final t = AdminTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 60),
      child: Column(
        children: [
          Icon(Icons.people_outline_rounded, size: 48, color: t.muted),
          const SizedBox(height: 14),
          Text('No users yet', style: adminHeadingStyle(t)),
          const SizedBox(height: 12),
          AdminButton(
            label: 'Add first user',
            icon: Icons.person_add_alt_1_rounded,
            primary: true,
            onPressed: _startCreate,
          ),
        ],
      ),
    );
  }

  Widget _emptyPanel() {
    final t = AdminTokens.of(context);
    return Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.badge_outlined, size: 40, color: t.muted),
          const SizedBox(height: 12),
          Text('No user selected', style: adminHeadingStyle(t, size: 16)),
          const SizedBox(height: 6),
          Text(
            'Pick someone on the left to edit their details and access, '
            'or add a new user.',
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(fontSize: 13, color: t.muted),
          ),
          const SizedBox(height: 16),
          AdminButton(
            label: 'New user',
            icon: Icons.person_add_alt_1_rounded,
            primary: true,
            onPressed: _startCreate,
          ),
        ],
      ),
    );
  }

  // ─── Small pieces ──────────────────────────────────────────────────────────

  static String _cap(String s) =>
      s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1).toLowerCase()}';

  Widget _avatar(UserProfile u, {double size = 38}) {
    final (bg, fg) = _rolePalette(u.role, AdminTokens.of(context).isDark);
    if (u.avatarUrl != null && u.avatarUrl!.isNotEmpty) {
      return CircleAvatar(
        radius: size / 2,
        backgroundColor: bg,
        backgroundImage: NetworkImage(u.avatarUrl!),
      );
    }
    final initials = u.fullName
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .take(2)
        .map((w) => w[0].toUpperCase())
        .join();
    return CircleAvatar(
      radius: size / 2,
      backgroundColor: bg,
      child: Text(
        initials.isEmpty ? '?' : initials,
        style: GoogleFonts.spaceGrotesk(
          fontSize: size * 0.34,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }

  Widget _roleAndWaiterPills(UserProfile u) {
    final orderedWaiters = activeWaitersFrom(_users);
    final waiterColor = u.canBeAllocatedAsWaiter
        ? effectiveWaiterColor(u, orderedWaiters)
        : null;
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _rolePill(u.role),
        if (waiterColor != null)
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: waiterColor,
              shape: BoxShape.circle,
            ),
          ),
      ],
    );
  }

  Widget _rolePill(String role) {
    final (bg, fg) = _rolePalette(role, AdminTokens.of(context).isDark);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        _cap(role),
        style: GoogleFonts.inter(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }

  Widget _statusDot(bool active) {
    final t = AdminTokens.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: active ? AdminTokens.success : const Color(0xFF9E948A),
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 7),
        Text(
          active ? 'Active' : 'Inactive',
          style: GoogleFonts.inter(fontSize: 13, color: t.muted),
        ),
      ],
    );
  }

  // ─── Editor panel ──────────────────────────────────────────────────────────

  Widget _editorPanel() {
    final t = AdminTokens.of(context);
    return Form(
      key: _formKey,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 12, 12),
            child: _editorHeader(),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: _editorTabs(),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Both tabs stay mounted so the details form validates
                  // even while Permissions is showing.
                  Visibility(
                    visible: _selectedTab == 0,
                    maintainState: true,
                    child: _detailsTab(),
                  ),
                  Visibility(
                    visible: _selectedTab == 1,
                    maintainState: true,
                    child: _permissionsTab(),
                  ),
                ],
              ),
            ),
          ),
          Container(
            padding: EdgeInsets.fromLTRB(
              20,
              12,
              20,
              12 + MediaQuery.paddingOf(context).bottom,
            ),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: t.border)),
            ),
            child: Row(
              children: [
                AdminButton(label: 'Cancel', onPressed: _closeEditor),
                const SizedBox(width: 10),
                Expanded(
                  child: AdminButton(
                    label: _selectedUser == null ? 'Create user' : 'Save user',
                    primary: true,
                    loading: _isLoading,
                    onPressed: _saveUser,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _editorHeader() {
    final t = AdminTokens.of(context);
    final (bg, fg) = _rolePalette(_selectedRole, t.isDark);
    final name = _nameController.text.trim();
    ImageProvider? image = _pickedImageBytes != null
        ? MemoryImage(_pickedImageBytes!)
        : (_avatarUrl != null && _avatarUrl!.isNotEmpty)
        ? NetworkImage(_avatarUrl!)
        : null;
    return Row(
      children: [
        Tooltip(
          message: 'Change photo',
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: _pickImage,
            child: Stack(
              children: [
                CircleAvatar(
                  radius: 28,
                  backgroundColor: bg,
                  backgroundImage: image,
                  child: image == null
                      ? Icon(Icons.person_rounded, color: fg, size: 28)
                      : null,
                ),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: AdminTokens.primary,
                      shape: BoxShape.circle,
                      border: Border.all(color: t.surface, width: 2),
                    ),
                    child: const Icon(
                      Icons.camera_alt_rounded,
                      size: 11,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _selectedUser == null ? 'NEW USER' : 'EDITING',
                style: adminLabelStyle(t),
              ),
              Text(
                name.isEmpty
                    ? (_selectedUser == null ? 'New user' : 'Edit user')
                    : name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: adminHeadingStyle(t, size: 18),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Close',
          onPressed: _closeEditor,
          icon: Icon(Icons.close_rounded, color: t.muted),
        ),
      ],
    );
  }

  Widget _editorTabs() {
    final t = AdminTokens.of(context);
    Widget tab(int idx, String label) {
      final selected = _selectedTab == idx;
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: () => setState(() => _selectedTab = idx),
          child: Container(
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? t.surface : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
              boxShadow: selected
                  ? const [BoxShadow(color: Color(0x1F000000), blurRadius: 3)]
                  : null,
            ),
            child: Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: selected ? t.text : t.muted,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: t.isDark ? AppColors.darkCard : const Color(0xFFF3ECE4),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(children: [tab(0, 'Details'), tab(1, 'Permissions')]),
    );
  }

  Widget _detailsTab() {
    final t = AdminTokens.of(context);
    Widget pair(Widget a, Widget b) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: a),
        const SizedBox(width: 12),
        Expanded(child: b),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdminTextField(
          label: 'Full name',
          controller: _nameController,
          focusNode: _nameFocus,
          nextFocus: _codeFocus,
          validator: (v) => v!.trim().isEmpty ? 'Required' : null,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 14),
        pair(
          AdminTextField(
            label: 'Employee code',
            controller: _codeController,
            focusNode: _codeFocus,
            nextFocus: _usernameFocus,
            validator: (v) => v!.trim().isEmpty ? 'Required' : null,
            formatters: [UpperCaseTextFormatter()],
          ),
          AdminTextField(
            label: 'Username',
            controller: _usernameController,
            focusNode: _usernameFocus,
            nextFocus: _passwordFocus,
            validator: (v) => v!.trim().isEmpty ? 'Required' : null,
            formatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9_.]')),
            ],
          ),
        ),
        const SizedBox(height: 14),
        AdminField(
          label: 'Password',
          child: TextFormField(
            controller: _passwordController,
            focusNode: _passwordFocus,
            obscureText: !_showPassword,
            textInputAction: TextInputAction.next,
            onFieldSubmitted: (_) =>
                FocusScope.of(context).requestFocus(_phoneFocus),
            validator: (v) =>
                (_selectedUser == null && (v == null || v.isEmpty))
                ? 'Required'
                : null,
            style: GoogleFonts.inter(fontSize: 14, color: t.text),
            decoration:
                adminInputDecoration(
                  t,
                  hint: _selectedUser != null
                      ? 'Leave blank to keep current'
                      : null,
                ).copyWith(
                  suffixIcon: IconButton(
                    tooltip: _showPassword ? 'Hide' : 'Show',
                    icon: Icon(
                      _showPassword
                          ? Icons.visibility_off_rounded
                          : Icons.visibility_rounded,
                      size: 18,
                      color: t.muted,
                    ),
                    onPressed: () =>
                        setState(() => _showPassword = !_showPassword),
                  ),
                ),
          ),
        ),
        const SizedBox(height: 14),
        pair(
          AdminTextField(
            label: 'Phone',
            controller: _phoneController,
            focusNode: _phoneFocus,
            nextFocus: _emailFocus,
            keyboardType: TextInputType.phone,
            maxLength: 10,
            formatters: [FilteringTextInputFormatter.digitsOnly],
            validator: (v) {
              if (v == null || v.trim().isEmpty) return null;
              if (v.trim().length != 10) return '10 digits required';
              return null;
            },
          ),
          AdminTextField(
            label: 'Email',
            controller: _emailController,
            focusNode: _emailFocus,
            keyboardType: TextInputType.emailAddress,
            validator: (v) =>
                v!.isNotEmpty && !v.contains('@') ? 'Invalid email' : null,
          ),
        ),
        const SizedBox(height: 16),
        Text('ROLE', style: adminLabelStyle(t)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [for (final r in _roles) _roleOption(r)],
        ),
        const SizedBox(height: 16),
        AdminSwitchTile(
          title: 'Is waiter',
          subtitle:
              'Shows in waiter lists, table allocation and waiter reports',
          value: _isWaiterEligible || _selectedRole == 'waiter',
          onChanged: (v) {
            if (_selectedRole == 'waiter' && !v) return;
            setState(() {
              _isWaiterEligible = v;
              if (v && _colorSlot == null) {
                _colorSlot = nextWaiterColorSlot(
                  _users,
                  excludeUserId: _selectedUser?.id,
                );
              }
            });
          },
        ),
        if (_isWaiterEligible || _selectedRole == 'waiter') ...[
          const SizedBox(height: 10),
          _waiterColorPicker(t),
        ],
        const SizedBox(height: 14),
        AdminSwitchTile(
          title: 'Active',
          subtitle: 'Allow this user to log in and work',
          value: _isActive,
          onChanged: (v) => setState(() => _isActive = v),
        ),
      ],
    );
  }

  Widget _waiterColorPicker(AdminTokens t) {
    final selectedSlot =
        _colorSlot ??
        nextWaiterColorSlot(_users, excludeUserId: _selectedUser?.id);
    final initial = _nameController.text.trim().isEmpty
        ? 'W'
        : _nameController.text.trim()[0].toUpperCase();
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      decoration: BoxDecoration(
        color: t.subtle,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('WAITER COLOUR', style: adminLabelStyle(t)),
          const SizedBox(height: 4),
          Text(
            'Same colour across table tiles, chips and waiter reports.',
            style: GoogleFonts.inter(fontSize: 12, color: t.muted),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < kWaiterPalette.length; i++)
                Semantics(
                  label: 'Waiter colour ${i + 1}',
                  selected: selectedSlot == i + 1,
                  button: true,
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => setState(() => _colorSlot = i + 1),
                    child: Container(
                      width: 28,
                      height: 28,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: kWaiterPalette[i],
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: selectedSlot == i + 1
                              ? t.text
                              : Colors.transparent,
                          width: 2.5,
                        ),
                      ),
                      child: selectedSlot == i + 1
                          ? Text(
                              initial,
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            )
                          : null,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _roleOption(String role) {
    final t = AdminTokens.of(context);
    final selected = _selectedRole.toLowerCase() == role;
    final (bg, fg) = _rolePalette(role, t.isDark);
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => setState(() {
        _selectedRole = role;
        if (role == 'waiter') {
          _isWaiterEligible = true;
          _colorSlot ??= nextWaiterColorSlot(
            _users,
            excludeUserId: _selectedUser?.id,
          );
        }
      }),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? bg : t.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? fg : t.inputBorder,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(_roleIcon(role), size: 15, color: selected ? fg : t.muted),
            const SizedBox(width: 6),
            Text(
              _cap(role),
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: selected ? fg : t.text,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _permissionsTab() {
    final t = AdminTokens.of(context);
    final p = _selectedPermissions;
    if (p == null) return const SizedBox.shrink();
    _PermItem item(String title, bool value, String key) => _PermItem(
      title,
      value,
      (v) =>
          _updatePerm((p) => UserPermission.fromJson({...p.toJson(), key: v})),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: AdminButton(
                label: 'Grant all',
                icon: Icons.done_all_rounded,
                onPressed: () => _setAllPerms(true),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: AdminButton(
                label: 'Revoke all',
                icon: Icons.remove_done_rounded,
                foreground: AdminTokens.danger,
                onPressed: () => _setAllPerms(false),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        AdminButton(
          label: "Apply ${_cap(_selectedRole)} defaults",
          icon: Icons.auto_fix_high_rounded,
          foreground: t.accentText,
          onPressed: _applyRolePreset,
        ),
        const SizedBox(height: 16),
        _PermGroup(
          title: 'Billing',
          items: [
            item('Create bills / KOTs', p.canCreateBill, 'can_create_bill'),
            item('Edit bill items', p.canEditBill, 'can_edit_bill'),
            item('Void items', p.canVoidItems, 'can_void_items'),
            item('Cancel bills', p.canCancelBill, 'can_cancel_bill'),
            item('Apply discounts', p.canApplyDiscount, 'can_apply_discount'),
          ],
        ),
        const SizedBox(height: 12),
        _PermGroup(
          title: 'Counter & waiter actions',
          items: [
            item(
              'Can change waiter on a table',
              p.canChangeWaiter,
              'can_change_waiter',
            ),
            item('Can give discount', p.canGiveDiscount, 'can_give_discount'),
            item(
              'Can cancel sent items',
              p.canCancelItems,
              'can_cancel_items',
            ),
            item('Can reprint bills', p.canReprint, 'can_reprint'),
          ],
        ),
        const SizedBox(height: 12),
        _PermGroup(
          title: 'Access',
          items: [
            item('View dashboard', p.canViewDashboard, 'can_view_dashboard'),
            item('View reports', p.canViewReports, 'can_view_reports'),
          ],
        ),
        const SizedBox(height: 12),
        _PermGroup(
          title: 'Administration',
          items: [
            item('Manage menu items', p.canManageItems, 'can_manage_items'),
            item('Manage tables', p.canManageTables, 'can_manage_tables'),
            item('Manage users', p.canManageUsers, 'can_manage_users'),
            item('System settings', p.canManageSettings, 'can_manage_settings'),
          ],
        ),
        const SizedBox(height: 12),
        _PermGroup(
          title: 'Inventory',
          items: [
            item(
              'Manage stock / inventory',
              p.canManageStock,
              'can_manage_stock',
            ),
          ],
        ),
      ],
    );
  }

  void _setAllPerms(bool value) {
    setState(() {
      _selectedPermissions = UserPermission(
        userId: _selectedPermissions!.userId,
        canViewDashboard: value,
        canCreateBill: value,
        canEditBill: value,
        canCancelBill: value,
        canApplyDiscount: value,
        canManageItems: value,
        canManageTables: value,
        canViewReports: value,
        canManageUsers: value,
        canManageSettings: value,
        canVoidItems: value,
        canManageStock: value,
        canChangeWaiter: value,
        canGiveDiscount: value,
        canCancelItems: value,
        canReprint: value,
      );
    });
  }

  /// Applies the sensible default access for the currently selected role.
  void _applyRolePreset() {
    setState(() {
      _selectedPermissions = UserPermission.forRole(
        _selectedPermissions!.userId,
        _selectedRole,
      );
    });
  }

  void _updatePerm(UserPermission Function(UserPermission) updater) {
    setState(() => _selectedPermissions = updater(_selectedPermissions!));
  }
}

// ─── Permission group ─────────────────────────────────────────────────────────

class _PermItem {
  final String title;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _PermItem(this.title, this.value, this.onChanged);
}

class _PermGroup extends StatelessWidget {
  const _PermGroup({required this.title, required this.items});

  final String title;
  final List<_PermItem> items;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final on = items.where((i) => i.value).length;
    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(title, style: adminHeadingStyle(t, size: 15)),
                ),
                Text(
                  '$on of ${items.length} on',
                  style: GoogleFonts.inter(fontSize: 12, color: t.muted),
                ),
              ],
            ),
          ),
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0)
              Divider(height: 1, indent: 14, endIndent: 14, color: t.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 2, 6, 2),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      items[i].title,
                      style: GoogleFonts.inter(fontSize: 13.5, color: t.text),
                    ),
                  ),
                  Switch(
                    value: items[i].value,
                    onChanged: items[i].onChanged,
                    activeThumbColor: Colors.white,
                    activeTrackColor: AdminTokens.success,
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 6),
        ],
      ),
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
