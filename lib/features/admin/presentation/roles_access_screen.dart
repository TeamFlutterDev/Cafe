/// Admin → Roles & Access: minimal-scroll Windows desktop cockpit for role
/// capabilities, per-user overrides with live "What they see" preview, and
/// role comparison matrix (with responsive fallback on narrow/mobile windows).
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/access/access_guard.dart';
import '../../../core/access/access_store.dart';
import '../../../core/utils/api_helper.dart';
import '../../../core/utils/first_letter_caps_formatter.dart';
import '../../../core/widgets/shell_menu_button.dart';
import '../../../models/access.dart';
import '../../../models/models.dart';
import '../../../providers/providers.dart';
import 'widgets/access_editor.dart';
import 'widgets/access_matrix_view.dart';
import 'widgets/admin_ui.dart';

export '../../../core/access/access_store.dart';

enum _WorkspaceTab {
  roles('Roles', Icons.admin_panel_settings_outlined),
  users('User access', Icons.manage_accounts_outlined),
  sees('What they see', Icons.visibility_outlined),
  matrix('Compare matrix', Icons.grid_on_rounded);

  const _WorkspaceTab(this.label, this.icon);
  final String label;
  final IconData icon;
}

enum _ScreenFilter { all, billing, admin, active }

class RolesAccessScreen extends ConsumerStatefulWidget {
  const RolesAccessScreen({super.key, required this.companyId});
  final String companyId;

  @override
  ConsumerState<RolesAccessScreen> createState() => _RolesAccessScreenState();
}

class _RolesAccessScreenState extends ConsumerState<RolesAccessScreen> {
  _WorkspaceTab _tab = _WorkspaceTab.roles;
  List<AccessRole> _savedRoles = mergeRoles(const []);
  late Map<String, AccessRole> _roleDrafts = {
    for (final r in _savedRoles) r.key: r,
  };
  String _selectedRoleKey = 'admin';
  static final AccessScreen _defaultScreen = kAccessScreens.firstWhere(
    (s) => s.name == 'Tables & KOT',
  );
  AccessScreen _selectedScreen = _defaultScreen;
  _ScreenFilter _screenFilter = _ScreenFilter.all;

  UserProfile? _user;
  String? _loadedUserRoleKey;
  Map<String, AccessLevel> _loadedOverrides = const {};
  String? _userRoleKey;
  Map<String, AccessLevel> _overrides = {};
  AccessScreen _userScreen = _defaultScreen;
  bool _userOverridesOnly = false;
  String _staffFilter = 'all';

  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  String _searchQuery = '';
  String? _loadError;

  /// Assigned roles by user id, for the staff list.
  Map<String, String> _userRoleKeys = const {};
  bool _saving = false;

  AccessStore get _store => ref.read(accessStoreProvider);

  @override
  void initState() {
    super.initState();
    _selectedRoleKey = _savedRoles.first.key;
    _loadRoles();
    _loadUserRoleKeys();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  List<AccessRole> get _roles => [
    for (final r in _savedRoles) _roleDrafts[r.key] ?? r,
  ];

  AccessRole _roleByKey(String? key) => _roles.firstWhere(
    (r) => r.key == key,
    orElse: () => _roles.first,
  );

  bool _isRoleDirty(AccessRole role) {
    if (role.isAdmin) return false;
    final orig = _savedRoles.where((r) => r.key == role.key).firstOrNull;
    if (orig == null) return true;
    for (final s in kAccessScreens) {
      for (final a in s.actions) {
        final cur = role.levels[a.key] ?? AccessLevel.deny;
        final prev = orig.levels[a.key] ?? AccessLevel.deny;
        if (cur != prev) return true;
      }
    }
    return false;
  }

  int get _dirtyRoleCount => _roles.where(_isRoleDirty).length;

  bool get _isUserDirty {
    if (_user == null || _user!.isAdmin) return false;
    return _userRoleKey != _loadedUserRoleKey ||
        !mapEquals(_overrides, _loadedOverrides);
  }

  bool get _hasAnyDirty => _dirtyRoleCount > 0 || _isUserDirty;

  Future<void> _loadRoles() async {
    try {
      final saved = await _store.roles(widget.companyId);
      if (!mounted) return;
      final merged = mergeRoles(saved);
      setState(() {
        _savedRoles = merged;
        _roleDrafts = {for (final r in merged) r.key: r};
        if (!_roleDrafts.containsKey(_selectedRoleKey)) {
          _selectedRoleKey = merged.first.key;
        }
        _loadError = null;
      });
    } catch (e) {
      if (mounted) setState(() => _loadError = friendlyApiError(e));
    }
  }

  Future<void> _loadUserRoleKeys() async {
    try {
      final users = await ref.read(
        companyUsersProvider(widget.companyId).future,
      );
      final keys = await _store.roleKeys([for (final u in users) u.id]);
      if (mounted) setState(() => _userRoleKeys = keys);
    } catch (e) {
      if (mounted) setState(() => _loadError = friendlyApiError(e));
    }
  }

  String? _roleKeyOf(UserProfile u) =>
      u.id == _user?.id ? _userRoleKey : _userRoleKeys[u.id];

  String _roleNameOf(UserProfile u) => roleNameFor(
    userRole: u.role,
    roleKey: _roleKeyOf(u),
    roles: _roles,
  );

  /// Badge colours of the role the user is really on.
  (Color, Color) _userBadge(UserProfile u, AdminTokens t) =>
      AccessPalette.roleBadge(
        effectiveRoleKey(u.role, _roleKeyOf(u)),
        t.isDark,
      );

  Future<void> _selectUser(UserProfile user) async {
    try {
      final saved = await _store.userAccess(user.id);
      if (!mounted) return;
      setState(() {
        _user = user;
        _loadedUserRoleKey = saved.roleKey;
        _loadedOverrides = {...saved.overrides};
        _userRoleKey = saved.roleKey;
        _overrides = {...saved.overrides};
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _user = user;
        _loadedUserRoleKey = null;
        _loadedOverrides = const {};
        _userRoleKey = null;
        _overrides = {};
        _loadError = friendlyApiError(e);
      });
    }
  }

  void _say(String message, {bool isError = false}) =>
      AppFeedback.toast(context, message, isError: isError);

  Future<bool> _runSave(Future<void> Function() write, String done) async {
    if (_saving) return false;
    setState(() => _saving = true);
    try {
      if (!await ensureAccess(context, 'usr.access') || !mounted) return false;
      await safeApiCall(write, timeout: const Duration(seconds: 20));
      if (mounted) _say(done);
      return true;
    } catch (e) {
      if (mounted) {
        _say(
          'Could not save. Has the roles database update been run? '
          '${friendlyApiError(e)}',
          isError: true,
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveCurrentContext() async {
    if (_tab == _WorkspaceTab.users || _tab == _WorkspaceTab.sees) {
      final user = _user;
      if (user == null || _isUserLocked(user)) return;
      final ok = await _runSave(
        () => _store.saveUserAccess(user.id, _userRoleKey, _overrides),
        'Saved. It applies to ${user.fullName} within a minute.',
      );
      if (ok && mounted) {
        setState(() {
          _loadedUserRoleKey = _userRoleKey;
          _loadedOverrides = {..._overrides};
          _userRoleKeys = {
            for (final e in _userRoleKeys.entries)
              if (e.key != user.id) e.key: e.value,
            user.id: ?_userRoleKey,
          };
        });
      }
      return;
    }

    final dirtyRoles = _roles.where(_isRoleDirty).toList();
    final selected = _roleByKey(_selectedRoleKey);
    final targets = dirtyRoles.isNotEmpty
        ? dirtyRoles
        : (!selected.isAdmin ? [selected] : <AccessRole>[]);
    if (targets.isEmpty) return;

    final ok = await _runSave(() async {
      for (final r in targets) {
        await _store.saveRole(widget.companyId, r);
      }
    }, targets.length == 1 ? 'Role saved.' : '${targets.length} roles saved.');
    if (ok) await _loadRoles();
  }

  void _discardChanges() {
    setState(() {
      _roleDrafts = {for (final r in _savedRoles) r.key: r};
      if (_user != null) {
        _userRoleKey = _loadedUserRoleKey;
        _overrides = {..._loadedOverrides};
      }
    });
    _say('Unsaved changes discarded.');
  }

  /// A new role starts with no access, or with a one-time copy of the selected
  /// role's switches when [copySelected].
  Future<void> _newRole({bool copySelected = false}) async {
    final source = _roleByKey(_selectedRoleKey);
    final result = await showDialog<NewRoleResult>(
      context: context,
      builder: (_) => NewRoleDialog(
        roles: _roles,
        initialSourceKey: source.key,
        startWithCopy: copySelected,
      ),
    );
    if (result == null || result.name.isEmpty || !mounted) return;
    final sourceKey = result.sourceKey;
    final role = AccessRole(
      key: newRoleKey(result.name, {for (final r in _roles) r.key}),
      name: result.name,
      note: result.note,
      baseRole: kCustomRolePlaceholder,
      levels: sourceKey == null ? const {} : {..._roleByKey(sourceKey).levels},
    );
    if (await _runSave(
      () => _store.saveRole(widget.companyId, role),
      'Role ${role.name} created.',
    )) {
      _selectedRoleKey = role.key;
      await _loadRoles();
    }
  }

  bool _isUserLocked(UserProfile user) {
    final me = ref.read(authStateProvider).value;
    final ownAccess =
        me?.id == user.id && !ref.read(currentAccessProvider).isAdmin;
    return user.isAdmin || ownAccess;
  }

  Access _accessFor(UserProfile user) => resolveAccess(
    userRole: user.role,
    roleKey: _userRoleKey,
    overrides: _overrides,
    roles: _roles,
  );

  void _updateRoleLevel(String roleKey, String actionKey, AccessLevel level) {
    final role = _roleByKey(roleKey);
    if (role.isAdmin) return;
    setState(() {
      _roleDrafts[roleKey] = role.withLevel(actionKey, level);
    });
  }

  void _applyRoleScreenPreset(AccessScreen screen, String preset) {
    final role = _roleByKey(_selectedRoleKey);
    if (role.isAdmin) return;
    final nextLevels = {...role.levels};
    for (var i = 0; i < screen.actions.length; i++) {
      final a = screen.actions[i];
      nextLevels[a.key] = switch (preset) {
        'all' => AccessLevel.allow,
        'view' => i == 0 ? AccessLevel.allow : AccessLevel.deny,
        _ => AccessLevel.deny,
      };
    }
    setState(() {
      _roleDrafts[role.key] = AccessRole(
        key: role.key,
        name: role.name,
        note: role.note,
        baseRole: role.baseRole,
        levels: nextLevels,
      );
    });
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() => _searchQuery = '');
  }

  @override
  Widget build(BuildContext context) {
    final users =
        ref.watch(companyUsersProvider(widget.companyId)).value ??
        const <UserProfile>[];
    final t = AdminTokens.of(context);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true):
            _saveCurrentContext,
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true):
            _saveCurrentContext,
        const SingleActivator(LogicalKeyboardKey.slash): () =>
            _searchFocus.requestFocus(),
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_searchQuery.isNotEmpty) _clearSearch();
        },
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: t.bg,
          body: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final isDesktop3Pane = width >= 1020;
              final isCompact = width < 760;

              // On wide Windows desktop, "What they see" lives directly
              // inside User Access as the 3rd live pane.
              final effectiveTab =
                  isDesktop3Pane && _tab == _WorkspaceTab.sees
                      ? _WorkspaceTab.users
                      : _tab;

              if (isCompact) {
                return _buildCompactLayout(t, users, effectiveTab);
              }
              return _buildDesktopLayout(
                t,
                users,
                effectiveTab,
                isDesktop3Pane: isDesktop3Pane,
              );
            },
          ),
        ),
      ),
    );
  }

  // ─── Desktop / Windows Zero-Scroll Cockpit ───────────────────────────────

  Widget _buildDesktopLayout(
    AdminTokens t,
    List<UserProfile> users,
    _WorkspaceTab effectiveTab, {
    required bool isDesktop3Pane,
  }) {
    final tabs = [
      _WorkspaceTab.roles,
      _WorkspaceTab.users,
      if (!isDesktop3Pane) _WorkspaceTab.sees,
      _WorkspaceTab.matrix,
    ];
    final selectedRole = _roleByKey(_selectedRoleKey);
    final showSave = switch (effectiveTab) {
      _WorkspaceTab.roles || _WorkspaceTab.matrix =>
        !selectedRole.isAdmin || _dirtyRoleCount > 0,
      _WorkspaceTab.users || _WorkspaceTab.sees =>
        _user != null && !_isUserLocked(_user!),
    };

    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          _buildTopCommandBar(t, tabs, effectiveTab, showSave),
          if (_loadError != null) ...[
            const SizedBox(height: 8),
            AccessBanner(
              text: 'Saved roles could not be read. $_loadError',
              tone: AccessBannerTone.warning,
            ),
          ],
          const SizedBox(height: 10),
          Expanded(
            child: switch (effectiveTab) {
              _WorkspaceTab.roles => _buildRolesDesktop(
                t,
                is3Pane: isDesktop3Pane,
              ),
              _WorkspaceTab.users => _buildUsersDesktop(
                t,
                users,
                showLivePreview: isDesktop3Pane,
              ),
              _WorkspaceTab.sees => _buildSeesDesktop(t, users),
              _WorkspaceTab.matrix => AccessMatrixView(
                roles: _roles,
                searchQuery: _searchQuery,
                onJumpToRoleScreen: (roleKey, screen) {
                  _clearSearch();
                  setState(() {
                    _selectedRoleKey = roleKey;
                    _selectedScreen = screen;
                    _tab = _WorkspaceTab.roles;
                  });
                },
                onCycleAction: (roleKey, action) {
                  final role = _roleByKey(roleKey);
                  if (role.isAdmin) return;
                  final order = action.canAsk
                      ? [AccessLevel.allow, AccessLevel.ask, AccessLevel.deny]
                      : [AccessLevel.allow, AccessLevel.deny];
                  final cur = role.levels[action.key] ?? AccessLevel.deny;
                  final next = order[(order.indexOf(cur) + 1) % order.length];
                  _updateRoleLevel(roleKey, action.key, next);
                },
              ),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildTopCommandBar(
    AdminTokens t,
    List<_WorkspaceTab> tabs,
    _WorkspaceTab activeTab,
    bool showSave,
  ) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    decoration: BoxDecoration(
      color: t.surface,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: t.border),
    ),
    child: LayoutBuilder(
      builder: (context, c) {
        final compactHeader = c.maxWidth < 1140;
        final titlePart = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ShellMenuButton(color: t.text),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'ADMIN MASTERS',
                  style: adminLabelStyle(t).copyWith(fontSize: 9.5),
                ),
                Text('Roles & Access', style: adminHeadingStyle(t, size: 18)),
              ],
            ),
            if (!compactHeader) ...[
              const SizedBox(width: 10),
              _pillBadge(
                '${_roles.length} Roles · ${kAccessScreens.length} Screens',
                t.muted,
                t.subtle,
              ),
            ],
          ],
        );

        final tabsPart = Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: t.subtle,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: t.border),
          ),
          child: Wrap(
            spacing: 2,
            runSpacing: 2,
            children: [
              for (final tab in tabs)
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => setState(() => _tab = tab),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: activeTab == tab ? t.surface : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          tab.icon,
                          size: 14,
                          color: activeTab == tab
                              ? AdminTokens.primary
                              : t.muted,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          tab.label,
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: activeTab == tab
                                ? AdminTokens.primary
                                : t.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );

        final actionsPart = Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: compactHeader ? 156 : 185,
              height: 34,
              child: TextField(
                controller: _searchController,
                focusNode: _searchFocus,
                textCapitalization: TextCapitalization.sentences,
                inputFormatters: const [FirstLetterCapsFormatter()],
                onChanged: (v) => setState(() => _searchQuery = v.trim()),
                style: GoogleFonts.inter(fontSize: 12, color: t.text),
                decoration: InputDecoration(
                  hintText: 'Filter actions or staff...',
                  hintStyle: GoogleFonts.inter(fontSize: 12, color: t.muted),
                  isDense: true,
                  filled: true,
                  fillColor: t.subtle,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    size: 16,
                    color: t.muted,
                  ),
                  prefixIconConstraints: const BoxConstraints(minWidth: 30),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          onPressed: _clearSearch,
                          icon: Icon(
                            Icons.close_rounded,
                            size: 15,
                            color: t.muted,
                          ),
                          padding: EdgeInsets.zero,
                          tooltip: 'Clear search',
                        )
                      : null,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(9),
                    borderSide: BorderSide(color: t.inputBorder),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(9),
                    borderSide: BorderSide(color: t.inputBorder),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(9),
                    borderSide: const BorderSide(
                      color: AdminTokens.primary,
                      width: 1.5,
                    ),
                  ),
                ),
              ),
            ),
            if (_hasAnyDirty)
              OutlinedButton(
                onPressed: _saving ? null : _discardChanges,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 34),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  side: BorderSide(color: t.inputBorder),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(9),
                  ),
                  textStyle: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                child: const Text('Discard'),
              ),
            if (showSave)
              FilledButton(
                onPressed: _saving ? null : _saveCurrentContext,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 34),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  backgroundColor: AdminTokens.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(9),
                  ),
                  textStyle: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                child: _saving
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('Save'),
              ),
          ],
        );

        return Wrap(
          spacing: 12,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [titlePart, tabsPart, actionsPart],
        );
      },
    ),
  );

  // ─── Mode 1: Roles 3-Pane Cockpit ────────────────────────────────────────

  Widget _buildRolesDesktop(AdminTokens t, {required bool is3Pane}) {
    final role = _roleByKey(_selectedRoleKey);
    final totalActions = kAccessScreens.fold<int>(
      0,
      (sum, s) => sum + s.actions.length,
    );

    return Row(
      children: [
        // Col 1: Roles Rail
        SizedBox(
          width: is3Pane ? 206 : 190,
          child: _paneCard(
            t,
            title: 'ROLES',
            trailing: _miniHeaderAction(
              label: '+ New role',
              onTap: _saving ? null : _newRole,
              t: t,
            ),
            body: ListView(
              padding: const EdgeInsets.all(8),
              children: [
                for (final r in _roles)
                  _roleRailTile(r, totalActions, t),
              ],
            ),
            footer: Row(
              children: [
                Expanded(
                  child: Text(
                    'Click a role to inspect',
                    style: GoogleFonts.inter(fontSize: 11, color: t.muted),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                OutlinedButton(
                  onPressed: _saving
                      ? null
                      : () => _newRole(copySelected: true),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    side: BorderSide(color: t.inputBorder),
                    textStyle: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  child: const Text('Copy selected'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 10),

        // Col 2: All 15 Screens Index (visible at once on 3-pane)
        if (is3Pane) ...[
          SizedBox(
            width: 234,
            child: _build14ScreenIndexPane(role, t),
          ),
          const SizedBox(width: 10),
        ],

        // Col 3: Action Inspector
        Expanded(
          child: _buildRoleActionInspector(
            role,
            t,
            showInlineScreenStrip: !is3Pane,
          ),
        ),
      ],
    );
  }

  Widget _roleRailTile(AccessRole r, int totalActions, AdminTokens t) {
    final p = AccessPalette.of(context);
    final selected = r.key == _selectedRoleKey;
    final (fg, bg) = AccessPalette.roleBadge(r.key, t.isDark);
    var allow = 0;
    var ask = 0;
    for (final s in kAccessScreens) {
      for (final a in s.actions) {
        final l = r.isAdmin
            ? AccessLevel.allow
            : r.levels[a.key] ?? AccessLevel.deny;
        if (l == AccessLevel.allow) allow++;
        if (l == AccessLevel.ask) ask++;
      }
    }
    final dirty = _isRoleDirty(r);

    return InkWell(
      key: ValueKey('role-${r.key}'),
      borderRadius: BorderRadius.circular(11),
      onTap: () => setState(() => _selectedRoleKey = r.key),
      child: Container(
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: selected ? t.selectedTint : Colors.transparent,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: selected ? AdminTokens.primary : Colors.transparent,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(9),
              ),
              alignment: Alignment.center,
              child: Text(
                r.isAdmin ? '★' : r.name[0].toUpperCase(),
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: fg,
                ),
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          r.name,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: t.text,
                          ),
                        ),
                      ),
                      if (r.isAdmin) ...[
                        const SizedBox(width: 4),
                        Icon(
                          Icons.lock_outline_rounded,
                          size: 12,
                          color: t.muted,
                        ),
                      ] else if (dirty) ...[
                        const SizedBox(width: 5),
                        Container(
                          width: 6,
                          height: 6,
                          decoration: const BoxDecoration(
                            color: AdminTokens.primary,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (r.note.isNotEmpty)
                    Text(
                      r.note,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(fontSize: 10.5, color: t.muted),
                    ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: SizedBox(
                            height: 4,
                            child: Row(
                              children: [
                                if (allow > 0)
                                  Expanded(
                                    flex: allow,
                                    child: Container(color: p.allowFg),
                                  ),
                                if (ask > 0)
                                  Expanded(
                                    flex: ask,
                                    child: Container(color: p.askFg),
                                  ),
                                if (totalActions - allow - ask > 0)
                                  Expanded(
                                    flex: totalActions - allow - ask,
                                    child: Container(color: t.subtle),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${allow + ask}/$totalActions',
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: t.muted,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _build14ScreenIndexPane(AccessRole role, AdminTokens t) {
    final p = AccessPalette.of(context);
    AccessLevel levelOf(String k) =>
        role.isAdmin ? AccessLevel.allow : role.levels[k] ?? AccessLevel.deny;

    final openScreens = kAccessScreens
        .where((s) => levelOf(s.viewKey) != AccessLevel.deny)
        .length;

    List<AccessScreen> filtered(String group) => kAccessScreens
        .where((s) => s.group == group)
        .where((s) {
          if (_screenFilter == _ScreenFilter.billing && s.group != 'BILLING') {
            return false;
          }
          if (_screenFilter == _ScreenFilter.admin && s.group != 'ADMIN') {
            return false;
          }
          if (_screenFilter == _ScreenFilter.active) {
            return AccessScreenStats.compute(s, levelOf).active > 0;
          }
          return true;
        })
        .toList();

    final billing = _screenFilter == _ScreenFilter.admin
        ? const <AccessScreen>[]
        : filtered('BILLING');
    final admin = _screenFilter == _ScreenFilter.billing
        ? const <AccessScreen>[]
        : filtered('ADMIN');

    return _paneCard(
      t,
      title: 'MODULES (${kAccessScreens.length})',
      trailing: Text(
        '$openScreens/${kAccessScreens.length} visible',
        style: GoogleFonts.jetBrainsMono(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: t.muted,
        ),
      ),
      subHeader: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: t.subtle,
          border: Border(bottom: BorderSide(color: t.border)),
        ),
        child: Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            _filterChip('All (${kAccessScreens.length})', _ScreenFilter.all, t),
            _filterChip('Billing', _ScreenFilter.billing, t),
            _filterChip('Admin', _ScreenFilter.admin, t),
            _filterChip('Active', _ScreenFilter.active, t),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        children: [
          if (billing.isNotEmpty) ...[
            _groupHeading('BILLING', billing.length, t),
            for (final s in billing) _screenIndexTile(s, levelOf, t, p),
          ],
          if (admin.isNotEmpty) ...[
            _groupHeading('ADMIN', admin.length, t),
            for (final s in admin) _screenIndexTile(s, levelOf, t, p),
          ],
          if (billing.isEmpty && admin.isEmpty)
            Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                'No screens match this filter.',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(fontSize: 12, color: t.muted),
              ),
            ),
        ],
      ),
    );
  }

  Widget _filterChip(String label, _ScreenFilter filter, AdminTokens t) {
    final active = _screenFilter == filter;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: () => setState(() => _screenFilter = filter),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: active ? t.text : t.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: active ? t.text : t.border),
        ),
        child: Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            color: active ? t.surface : t.muted,
          ),
        ),
      ),
    );
  }

  Widget _groupHeading(String title, int count, AdminTokens t) => Padding(
    padding: const EdgeInsets.fromLTRB(6, 5, 6, 2),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(title, style: adminLabelStyle(t).copyWith(fontSize: 9.5)),
        Text('$count', style: adminLabelStyle(t).copyWith(fontSize: 9.5)),
      ],
    ),
  );

  Widget _screenIndexTile(
    AccessScreen screen,
    AccessLevel Function(String) levelOf,
    AdminTokens t,
    AccessPalette p,
  ) {
    final selected =
        _searchQuery.isEmpty && _selectedScreen.name == screen.name;
    final st = AccessScreenStats.compute(screen, levelOf);
    final (Color dotColor, Color pillFg, Color pillBg) = switch (st.status) {
      AccessScreenStatus.full => (p.allowFg, p.allowFg, p.allowBg),
      AccessScreenStatus.partial => (p.askFg, p.askFg, p.askBg),
      AccessScreenStatus.off => (t.inputBorder, t.muted, t.subtle),
    };

    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () {
        if (_searchQuery.isNotEmpty) _clearSearch();
        setState(() => _selectedScreen = screen);
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 1.5),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? t.selectedTint : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? AdminTokens.primary : Colors.transparent,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                screen.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  color: st.active == 0 ? t.muted : t.text,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: pillBg,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                st.badgeText,
                style: GoogleFonts.jetBrainsMono(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: pillFg,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRoleActionInspector(
    AccessRole role,
    AdminTokens t, {
    required bool showInlineScreenStrip,
  }) {
    AccessLevel levelOf(String k) =>
        role.isAdmin ? AccessLevel.allow : role.levels[k] ?? AccessLevel.deny;
    final q = _searchQuery.toLowerCase();
    final isSearching = q.isNotEmpty;

    final items = isSearching
        ? [
            for (final s in kAccessScreens)
              for (final a in s.actions)
                if (a.label.toLowerCase().contains(q) ||
                    s.name.toLowerCase().contains(q) ||
                    a.key.toLowerCase().contains(q))
                  AccessActionRowItem(
                    screen: s,
                    action: a,
                    isView: a.key == s.viewKey,
                  ),
          ]
        : [
            for (final a in _selectedScreen.actions)
              AccessActionRowItem(
                screen: _selectedScreen,
                action: a,
                isView: a.key == _selectedScreen.viewKey,
              ),
          ];

    final st = AccessScreenStats.compute(_selectedScreen, levelOf);
    final openScreens = kAccessScreens
        .where((s) => levelOf(s.viewKey) != AccessLevel.deny)
        .length;

    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: t.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: t.border)),
            ),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isSearching
                          ? '${role.name} → Search "$_searchQuery"'
                          : '${role.name} — ${_selectedScreen.name}',
                      style: adminHeadingStyle(t, size: 16),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isSearching
                          ? '${items.length} matching actions across all ${kAccessScreens.length} screens'
                          : '${_selectedScreen.group} module · ${st.allow} Allow · '
                                '${st.ask} Ask manager · ${st.total - st.active} Blocked',
                      style: GoogleFonts.inter(fontSize: 11.5, color: t.muted),
                    ),
                  ],
                ),
                if (isSearching)
                  OutlinedButton(
                    onPressed: _clearSearch,
                    style: _compactOutBtn(t),
                    child: Text('Back to ${_selectedScreen.name}'),
                  )
                else if (role.isAdmin)
                  OutlinedButton(
                    onPressed: _saving
                        ? null
                        : () => _newRole(copySelected: true),
                    style: _compactOutBtn(t),
                    child: const Text('Copy Admin to New Role'),
                  )
                else
                  Wrap(
                    spacing: 5,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Quick set:',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: t.muted,
                        ),
                      ),
                      _presetBtn(
                        'Allow all',
                        () => _applyRoleScreenPreset(_selectedScreen, 'all'),
                        t,
                      ),
                      _presetBtn(
                        'View only',
                        () => _applyRoleScreenPreset(_selectedScreen, 'view'),
                        t,
                      ),
                      _presetBtn(
                        'Deny all',
                        () => _applyRoleScreenPreset(_selectedScreen, 'deny'),
                        t,
                      ),
                    ],
                  ),
              ],
            ),
          ),
          if (showInlineScreenStrip && !isSearching)
            _buildScreenPillBar(
              t,
              activeScreen: _selectedScreen,
              onSelect: (s) => setState(() => _selectedScreen = s),
              statusOf: (s) => AccessScreenStats.compute(s, levelOf).status,
            ),
          if (role.isAdmin)
            const Padding(
              padding: EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: AccessBanner(
                text:
                    'Admin always has full access, so nobody can lock the '
                    'restaurant out.',
                tone: AccessBannerTone.lock,
              ),
            )
          else if (_hasNoAccess(role))
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: _noAccessBanner(role),
            )
          else if (!isSearching && !st.viewOpen && st.active > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: AccessBanner(
                text:
                    'Open screen is set to No — ${role.name} will not see '
                    '${_selectedScreen.name} in the menu until Open screen '
                    'is enabled.',
                tone: AccessBannerTone.warning,
                actionLabel: 'Enable Open screen',
                onAction: () => _updateRoleLevel(
                  role.key,
                  _selectedScreen.viewKey,
                  AccessLevel.allow,
                ),
              ),
            ),
          Expanded(
            child: AccessActionTable(
              items: items,
              levelOf: levelOf,
              showScreenBadge: isSearching,
              onChanged: role.isAdmin
                  ? null
                  : (k, lv) => _updateRoleLevel(role.key, k, lv!),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: t.subtle,
              border: Border(top: BorderSide(color: t.border)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${role.name} sees $openScreens of ${kAccessScreens.length} '
                    'sidebar screens',
                    style: GoogleFonts.inter(fontSize: 11.5, color: t.muted),
                  ),
                ),
                OutlinedButton(
                  onPressed: () => setState(() => _tab = _WorkspaceTab.matrix),
                  style: _compactOutBtn(t),
                  child: const Text('Compare across roles →'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  bool _hasNoAccess(AccessRole role) =>
      !role.isAdmin && role.levels.values.every((l) => l == AccessLevel.deny);

  Widget _noAccessBanner(AccessRole role) => AccessBanner(
    text:
        '${role.name} has no access yet. Turn on what this role needs, then '
        'save.',
    tone: AccessBannerTone.warning,
  );

  // ─── Mode 2: User Access + Live "What They See" ──────────────────────────

  Widget _buildUsersDesktop(
    AdminTokens t,
    List<UserProfile> users, {
    required bool showLivePreview,
  }) {
    final user = _user;
    return Row(
      children: [
        SizedBox(
          width: showLivePreview ? 214 : 220,
          child: _buildStaffRosterPane(users, t),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: user == null
              ? _buildEmptyUserPane(t)
              : _buildUserOverridePane(user, t),
        ),
        if (showLivePreview) ...[
          const SizedBox(width: 10),
          SizedBox(
            width: 282,
            child: Container(
              decoration: BoxDecoration(
                color: t.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: t.border),
              ),
              clipBehavior: Clip.antiAlias,
              child: user == null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          'Select a user to preview their live menu & screen buttons.',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.inter(fontSize: 12.5, color: t.muted),
                        ),
                      ),
                    )
                  : AccessLivePreviewPanel(
                      name: user.fullName,
                      access: _accessFor(user),
                      focusedScreen: _userScreen,
                    ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSeesDesktop(AdminTokens t, List<UserProfile> users) {
    final user = _user;
    return Row(
      children: [
        SizedBox(width: 224, child: _buildStaffRosterPane(users, t)),
        const SizedBox(width: 10),
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: t.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: user == null
                ? Center(
                    child: Text(
                      'Choose a user.',
                      style: GoogleFonts.inter(fontSize: 13, color: t.muted),
                    ),
                  )
                : AccessLivePreviewPanel(
                    name: user.fullName,
                    access: _accessFor(user),
                    focusedScreen: _userScreen,
                  ),
          ),
        ),
      ],
    );
  }

  List<UserProfile> _filteredUsers(List<UserProfile> users) {
    final q = _searchQuery.toLowerCase();
    bool matchesQuery(UserProfile u) =>
        u.fullName.toLowerCase().contains(q) ||
        u.employeeCode.toLowerCase().contains(q) ||
        _roleNameOf(u).toLowerCase().contains(q);
    final hasStaffMatch = q.isNotEmpty && users.any(matchesQuery);
    return users.where((u) {
      if (_staffFilter != 'all' &&
          effectiveRoleKey(u.role, _roleKeyOf(u)) != _staffFilter) {
        return false;
      }
      if (hasStaffMatch && !matchesQuery(u)) return false;
      return true;
    }).toList();
  }

  Widget _buildStaffRosterPane(List<UserProfile> users, AdminTokens t) {
    final list = _filteredUsers(users);
    return _paneCard(
      t,
      title: 'STAFF ROSTER',
      trailing: Text(
        '${list.length} users',
        style: GoogleFonts.jetBrainsMono(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: t.muted,
        ),
      ),
      subHeader: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: t.subtle,
          border: Border(bottom: BorderSide(color: t.border)),
        ),
        child: Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final f in const [
              ('all', 'All'),
              ('waiter', 'Waiter'),
              ('cashier', 'Cashier'),
              ('manager', 'Manager'),
            ])
              InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () => setState(() => _staffFilter = f.$1),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: _staffFilter == f.$1 ? t.text : t.surface,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: _staffFilter == f.$1 ? t.text : t.border,
                    ),
                  ),
                  child: Text(
                    f.$2,
                    style: GoogleFonts.inter(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: _staffFilter == f.$1 ? t.surface : t.muted,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(8),
        children: [
          for (final u in list) _staffTile(u, t),
          if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                'No staff found.',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(fontSize: 12, color: t.muted),
              ),
            ),
        ],
      ),
    );
  }

  Widget _staffTile(UserProfile u, AdminTokens t) {
    final selected = u.id == _user?.id;
    final displayRole = _roleNameOf(u);
    final (fg, bg) = _userBadge(u, t);
    final initials = u.fullName
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .take(2)
        .map((p) => p[0].toUpperCase())
        .join();
    final ovCount = selected ? _overrides.length : 0;

    return InkWell(
      key: ValueKey('user-${u.id}'),
      borderRadius: BorderRadius.circular(11),
      onTap: () => _selectUser(u),
      child: Container(
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: selected ? t.selectedTint : Colors.transparent,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: selected ? AdminTokens.primary : Colors.transparent,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(9),
              ),
              alignment: Alignment.center,
              child: Text(
                initials.isEmpty ? '?' : initials,
                style: GoogleFonts.inter(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: fg,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          u.fullName,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: t.text,
                          ),
                        ),
                      ),
                      if (u.isAdmin) ...[
                        const SizedBox(width: 4),
                        Icon(
                          Icons.lock_outline_rounded,
                          size: 12,
                          color: t.muted,
                        ),
                      ],
                    ],
                  ),
                  Text(
                    u.employeeCode.isEmpty
                        ? displayRole
                        : '${u.employeeCode} · $displayRole',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(fontSize: 10.5, color: t.muted),
                  ),
                ],
              ),
            ),
            if (ovCount > 0)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                decoration: BoxDecoration(
                  color: t.accentTint,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$ovCount',
                  style: GoogleFonts.inter(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: t.accentText,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyUserPane(AdminTokens t) => Container(
    decoration: BoxDecoration(
      color: t.surface,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: t.border),
    ),
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.person_search_rounded, size: 36, color: t.muted),
          const SizedBox(height: 10),
          Text(
            'Choose a user',
            style: adminHeadingStyle(t, size: 16),
          ),
          const SizedBox(height: 4),
          Text(
            'Select a staff member on the left to inspect or customize their access.',
            style: GoogleFonts.inter(fontSize: 12.5, color: t.muted),
          ),
        ],
      ),
    ),
  );

  Widget _buildUserOverridePane(UserProfile user, AdminTokens t) {
    final me = ref.read(authStateProvider).value;
    final ownAccess =
        me?.id == user.id && !ref.read(currentAccessProvider).isAdmin;
    final locked = user.isAdmin || ownAccess;
    final access = _accessFor(user);
    final roleKey = effectiveRoleKey(user.role, _userRoleKey);
    // Null when the role no longer exists, so none is shown as chosen.
    final currentRoleKey = _roles.any((r) => !r.isAdmin && r.key == roleKey)
        ? roleKey
        : null;
    final roleName = _roleNameOf(user);

    final q = _searchQuery.toLowerCase();
    final actionSearchActive =
        q.isNotEmpty &&
        kAccessScreens.any(
          (s) =>
              s.name.toLowerCase().contains(q) ||
              s.actions.any(
                (a) =>
                    a.label.toLowerCase().contains(q) ||
                    a.key.toLowerCase().contains(q),
              ),
        );

    final items = actionSearchActive
        ? [
            for (final s in kAccessScreens)
              for (final a in s.actions)
                if (s.name.toLowerCase().contains(q) ||
                    a.label.toLowerCase().contains(q) ||
                    a.key.toLowerCase().contains(q))
                  AccessActionRowItem(
                    screen: s,
                    action: a,
                    isView: a.key == s.viewKey,
                  ),
          ]
        : _userOverridesOnly
        ? [
            for (final s in kAccessScreens)
              for (final a in s.actions)
                if (_overrides.containsKey(a.key))
                  AccessActionRowItem(
                    screen: s,
                    action: a,
                    isView: a.key == s.viewKey,
                  ),
          ]
        : [
            for (final a in _userScreen.actions)
              AccessActionRowItem(
                screen: _userScreen,
                action: a,
                isView: a.key == _userScreen.viewKey,
              ),
          ];

    final (fg, bg) = _userBadge(user, t);
    final initials = user.fullName
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .take(2)
        .map((p) => p[0].toUpperCase())
        .join();

    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: t.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: t.border)),
            ),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        initials.isEmpty ? '?' : initials,
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: fg,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user.fullName,
                          style: adminHeadingStyle(t, size: 15.5),
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          user.isAdmin
                              ? 'Full Admin access'
                              : 'Follows $roleName'
                                    '${_overrides.isEmpty ? ' (no overrides)' : ' + ${_overrides.length} custom override${_overrides.length == 1 ? '' : 's'}'}',
                          style: GoogleFonts.inter(fontSize: 11.5, color: t.muted),
                        ),
                      ],
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (!user.isAdmin) ...[
                      Text(
                        'Role:',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: t.muted,
                        ),
                      ),
                      DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: currentRoleKey,
                          hint: Text(roleName),
                          isDense: true,
                          borderRadius: BorderRadius.circular(10),
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: t.text,
                          ),
                          items: [
                            for (final r in _roles)
                              if (!r.isAdmin)
                                DropdownMenuItem(
                                  value: r.key,
                                  child: Text(r.name),
                                ),
                          ],
                          onChanged: locked
                              ? null
                              : (v) => setState(
                                  () => _userRoleKey =
                                      v == user.role.toLowerCase() ? null : v,
                                ),
                        ),
                      ),
                    ],
                    if (!locked && _overrides.isNotEmpty)
                      OutlinedButton(
                        onPressed: () => setState(() => _overrides = {}),
                        style: _compactOutBtn(t),
                        child: Text('Reset to role (${_overrides.length})'),
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (user.isAdmin)
            const Padding(
              padding: EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: AccessBanner(
                text: 'Admin users have everything; changes here do not apply.',
                tone: AccessBannerTone.lock,
              ),
            )
          else if (ownAccess)
            const Padding(
              padding: EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: AccessBanner(
                text: 'You cannot change your own access.',
                tone: AccessBannerTone.warning,
              ),
            ),
          _buildScreenPillBar(
            t,
            activeScreen: _userOverridesOnly ? null : _userScreen,
            showOverridesPill: true,
            overridesCount: _overrides.length,
            overridesActive: _userOverridesOnly,
            onToggleOverrides: () =>
                setState(() => _userOverridesOnly = true),
            hasOverrideInScreen: (s) =>
                s.actions.any((a) => _overrides.containsKey(a.key)),
            statusOf: (s) =>
                AccessScreenStats.compute(s, access.level).status,
            onSelect: (s) => setState(() {
              _userOverridesOnly = false;
              _userScreen = s;
            }),
          ),
          Expanded(
            child: AccessActionTable(
              items: items,
              levelOf: access.level,
              ownOf: (k) => _overrides[k],
              followsRole: true,
              showScreenBadge: actionSearchActive || _userOverridesOnly,
              emptyMessage: _userOverridesOnly
                  ? 'No custom overrides for ${user.fullName}. Every action follows $roleName.'
                  : 'No actions match this filter.',
              onChanged: locked
                  ? null
                  : (k, lv) => setState(() {
                      _overrides = {..._overrides};
                      if (lv == null) {
                        _overrides.remove(k);
                      } else {
                        _overrides[k] = lv;
                      }
                    }),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: t.subtle,
              border: Border(top: BorderSide(color: t.border)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '"Role" follows $roleName. Allow or No wins only for ${user.fullName}.',
                    style: GoogleFonts.inter(fontSize: 11.5, color: t.muted),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(
                  '${_overrides.length} overrides',
                  style: GoogleFonts.jetBrainsMono(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: t.muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildScreenPillBar(
    AdminTokens t, {
    required AccessScreen? activeScreen,
    required AccessScreenStatus Function(AccessScreen) statusOf,
    required ValueChanged<AccessScreen> onSelect,
    bool showOverridesPill = false,
    int overridesCount = 0,
    bool overridesActive = false,
    VoidCallback? onToggleOverrides,
    bool Function(AccessScreen)? hasOverrideInScreen,
  }) {
    final p = AccessPalette.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: t.subtle,
        border: Border(bottom: BorderSide(color: t.border)),
      ),
      child: Wrap(
        spacing: 5,
        runSpacing: 5,
        children: [
          if (showOverridesPill && onToggleOverrides != null)
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: onToggleOverrides,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: overridesActive ? AdminTokens.primary : t.surface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AdminTokens.primary),
                ),
                child: Text(
                  'Overrides only ($overridesCount)',
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: overridesActive ? Colors.white : t.accentText,
                  ),
                ),
              ),
            ),
          for (final s in kAccessScreens)
            Builder(
              builder: (context) {
                final isAct = activeScreen?.name == s.name;
                final st = statusOf(s);
                final dot = switch (st) {
                  AccessScreenStatus.full => p.allowFg,
                  AccessScreenStatus.partial => p.askFg,
                  AccessScreenStatus.off => t.inputBorder,
                };
                final hasOv = hasOverrideInScreen?.call(s) ?? false;
                final label = s.name
                    .replaceAll(' & Item Variant', '')
                    .replaceAll('Categories & Sections', 'Categories');
                return InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => onSelect(s),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: isAct ? t.selectedTint : t.surface,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isAct ? AdminTokens.primary : t.border,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: dot,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          label,
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: isAct ? FontWeight.w700 : FontWeight.w600,
                            color: isAct ? t.accentText : t.text,
                          ),
                        ),
                        if (hasOv) ...[
                          const SizedBox(width: 5),
                          Container(
                            width: 6,
                            height: 6,
                            decoration: const BoxDecoration(
                              color: AdminTokens.primary,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  // ─── Compact / Mobile Layout (< 760 px) ──────────────────────────────────

  Widget _buildCompactLayout(
    AdminTokens t,
    List<UserProfile> users,
    _WorkspaceTab effectiveTab,
  ) {
    final selectedRole = _roleByKey(_selectedRoleKey);
    final showSave = switch (effectiveTab) {
      _WorkspaceTab.roles || _WorkspaceTab.matrix =>
        !selectedRole.isAdmin || _dirtyRoleCount > 0,
      _WorkspaceTab.users || _WorkspaceTab.sees =>
        _user != null && !_isUserLocked(_user!),
    };
    return Column(
      children: [
        AppBar(
          leading: const ShellMenuButton(),
          title: const Text('Roles & Access'),
          actions: [
            if (showSave)
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: FilledButton(
                  onPressed: _saving ? null : _saveCurrentContext,
                  child: const Text('Save'),
                ),
              ),
          ],
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final tab in _WorkspaceTab.values)
                      ChoiceChip(
                        label: Text(tab.label),
                        selected: _tab == tab,
                        showCheckmark: false,
                        onSelected: (_) => setState(() => _tab = tab),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                if (_loadError != null) ...[
                  AccessBanner(
                    text: 'Saved roles could not be read. $_loadError',
                    tone: AccessBannerTone.warning,
                  ),
                  const SizedBox(height: 10),
                ],
                switch (_tab) {
                  _WorkspaceTab.roles => _buildCompactRoles(t),
                  _WorkspaceTab.users => _buildCompactUsers(t, users),
                  _WorkspaceTab.sees => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _compactUserPicker(users, t),
                      const SizedBox(height: 10),
                      if (_user == null)
                        const AccessBanner(text: 'Choose a user.')
                      else
                        AccessLivePreviewPanel(
                          name: _user!.fullName,
                          access: _accessFor(_user!),
                          focusedScreen: _userScreen,
                          embedInPane: false,
                        ),
                    ],
                  ),
                  _WorkspaceTab.matrix => SizedBox(
                    height: 540,
                    child: AccessMatrixView(
                      roles: _roles,
                      searchQuery: _searchQuery,
                      onJumpToRoleScreen: (roleKey, screen) => setState(() {
                        _selectedRoleKey = roleKey;
                        _selectedScreen = screen;
                        _tab = _WorkspaceTab.roles;
                      }),
                      onCycleAction: (roleKey, action) {
                        final role = _roleByKey(roleKey);
                        if (role.isAdmin) return;
                        final order = action.canAsk
                            ? [
                                AccessLevel.allow,
                                AccessLevel.ask,
                                AccessLevel.deny,
                              ]
                            : [AccessLevel.allow, AccessLevel.deny];
                        final cur = role.levels[action.key] ?? AccessLevel.deny;
                        _updateRoleLevel(
                          roleKey,
                          action.key,
                          order[(order.indexOf(cur) + 1) % order.length],
                        );
                      },
                    ),
                  ),
                },
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCompactRoles(AdminTokens t) {
    final role = _roleByKey(_selectedRoleKey);
    AccessLevel levelOf(String k) =>
        role.isAdmin ? AccessLevel.allow : role.levels[k] ?? AccessLevel.deny;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final r in _roles)
              ChoiceChip(
                key: ValueKey('role-${r.key}'),
                label: Text(r.name),
                selected: r.key == _selectedRoleKey,
                onSelected: (_) => setState(() => _selectedRoleKey = r.key),
              ),
            OutlinedButton.icon(
              onPressed: _saving ? null : _newRole,
              icon: const Icon(Icons.add_rounded, size: 16),
              label: const Text('New role'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _buildScreenPillBar(
          t,
          activeScreen: _selectedScreen,
          statusOf: (s) => AccessScreenStats.compute(s, levelOf).status,
          onSelect: (s) => setState(() => _selectedScreen = s),
        ),
        const SizedBox(height: 10),
        if (role.isAdmin) ...[
          const AccessBanner(
            text:
                'Admin always has full access, so nobody can lock the '
                'restaurant out.',
            tone: AccessBannerTone.lock,
          ),
          const SizedBox(height: 8),
        ] else if (_hasNoAccess(role)) ...[
          _noAccessBanner(role),
          const SizedBox(height: 8),
        ],
        AccessActionTable(
          compactCards: true,
          items: [
            for (final a in _selectedScreen.actions)
              AccessActionRowItem(
                screen: _selectedScreen,
                action: a,
                isView: a.key == _selectedScreen.viewKey,
              ),
          ],
          levelOf: levelOf,
          onChanged: role.isAdmin
              ? null
              : (k, lv) => _updateRoleLevel(role.key, k, lv!),
        ),
      ],
    );
  }

  Widget _compactUserPicker(List<UserProfile> users, AdminTokens t) => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      for (final u in users)
        ChoiceChip(
          key: ValueKey('user-${u.id}'),
          label: Text('${u.fullName} (${_roleNameOf(u)})'),
          selected: u.id == _user?.id,
          onSelected: (_) => _selectUser(u),
        ),
    ],
  );

  Widget _buildCompactUsers(AdminTokens t, List<UserProfile> users) {
    final user = _user;
    if (user == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _compactUserPicker(users, t),
          const SizedBox(height: 10),
          const AccessBanner(text: 'Choose a user.'),
        ],
      );
    }
    final locked = _isUserLocked(user);
    final access = _accessFor(user);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _compactUserPicker(users, t),
        const SizedBox(height: 10),
        _buildScreenPillBar(
          t,
          activeScreen: _userScreen,
          statusOf: (s) => AccessScreenStats.compute(s, access.level).status,
          onSelect: (s) => setState(() => _userScreen = s),
        ),
        const SizedBox(height: 10),
        AccessActionTable(
          compactCards: true,
          followsRole: true,
          items: [
            for (final a in _userScreen.actions)
              AccessActionRowItem(
                screen: _userScreen,
                action: a,
                isView: a.key == _userScreen.viewKey,
              ),
          ],
          levelOf: access.level,
          ownOf: (k) => _overrides[k],
          onChanged: locked
              ? null
              : (k, lv) => setState(() {
                  _overrides = {..._overrides};
                  if (lv == null) {
                    _overrides.remove(k);
                  } else {
                    _overrides[k] = lv;
                  }
                }),
        ),
      ],
    );
  }

  // ─── Shared Card & Button Helpers ────────────────────────────────────────

  Widget _paneCard(
    AdminTokens t, {
    required String title,
    Widget? trailing,
    Widget? subHeader,
    required Widget body,
    Widget? footer,
  }) => Container(
    decoration: BoxDecoration(
      color: t.surface,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: t.border),
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: t.border)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: adminLabelStyle(t).copyWith(fontSize: 10.5),
                ),
              ),
              if (trailing != null) trailing,
            ],
          ),
        ),
        if (subHeader != null) subHeader,
        Expanded(child: body),
        if (footer != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: t.subtle,
              border: Border(top: BorderSide(color: t.border)),
            ),
            child: footer,
          ),
      ],
    ),
  );

  Widget _miniHeaderAction({
    required String label,
    required VoidCallback? onTap,
    required AdminTokens t,
  }) => OutlinedButton(
    onPressed: onTap,
    style: _compactOutBtn(t),
    child: Text(label),
  );

  Widget _presetBtn(String label, VoidCallback onTap, AdminTokens t) =>
      OutlinedButton(
        onPressed: onTap,
        style: _compactOutBtn(t),
        child: Text(label),
      );

  ButtonStyle _compactOutBtn(AdminTokens t) => OutlinedButton.styleFrom(
    visualDensity: VisualDensity.compact,
    minimumSize: const Size(0, 28),
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    side: BorderSide(color: t.inputBorder),
    foregroundColor: t.text,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
    textStyle: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700),
  );

  Widget _pillBadge(String text, Color fg, Color bg) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      text,
      style: GoogleFonts.inter(
        fontSize: 11,
        fontWeight: FontWeight.w600,
        color: fg,
      ),
    ),
  );
}
