/// Admin → Roles & Access (locked preview
/// `permissions_rbac_ubac_preview.html`): role access, per-user changes, and a
/// preview of what a user sees.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/access/access_guard.dart';
import '../../../core/access/access_store.dart';
import '../../../core/utils/api_helper.dart';
import '../../../core/widgets/shell_menu_button.dart';
import '../../../models/access.dart';
import '../../../models/models.dart';
import '../../../providers/providers.dart';
import 'widgets/access_editor.dart';

export '../../../core/access/access_store.dart';

enum _Tab {
  roles('Roles'),
  users('User access'),
  sees('What they see');

  const _Tab(this.label);
  final String label;
}

class RolesAccessScreen extends ConsumerStatefulWidget {
  const RolesAccessScreen({super.key, required this.companyId});
  final String companyId;

  @override
  ConsumerState<RolesAccessScreen> createState() => _RolesAccessScreenState();
}

class _RolesAccessScreenState extends ConsumerState<RolesAccessScreen> {
  _Tab _tab = _Tab.roles;
  List<AccessRole> _roles = mergeRoles(const []);

  /// Why saved roles could not be read (usually the SQL has not been run).
  String? _loadError;

  AccessRole? _roleDraft;
  UserProfile? _user;
  String? _userRoleKey;
  Map<String, AccessLevel> _overrides = {};
  bool _saving = false;

  AccessStore get _store => ref.read(accessStoreProvider);

  @override
  void initState() {
    super.initState();
    _roleDraft = _roles.first;
    _loadRoles();
  }

  Future<void> _loadRoles() async {
    try {
      final saved = await _store.roles(widget.companyId);
      if (!mounted) return;
      setState(() {
        _roles = mergeRoles(saved);
        _roleDraft = _role(_roleDraft?.key) ?? _roles.first;
        _loadError = null;
      });
    } catch (e) {
      if (mounted) setState(() => _loadError = friendlyApiError(e));
    }
  }

  AccessRole? _role(String? key) {
    for (final r in _roles) {
      if (r.key == key) return r;
    }
    return null;
  }

  Future<void> _selectUser(UserProfile user) async {
    try {
      final saved = await _store.userAccess(user.id);
      if (!mounted) return;
      setState(() {
        _user = user;
        _userRoleKey = saved.roleKey;
        _overrides = {...saved.overrides};
      });
    } catch (e) {
      if (!mounted) return;
      // Still show the user, with what the role gives.
      setState(() {
        _user = user;
        _userRoleKey = null;
        _overrides = {};
        _loadError = friendlyApiError(e);
      });
    }
  }

  void _say(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  Future<bool> _save(Future<void> Function() write, String done) async {
    if (!await ensureAccess(context, 'usr.access') || !mounted) return false;
    setState(() => _saving = true);
    try {
      await write();
      if (mounted) _say(done);
      return true;
    } catch (e) {
      if (mounted) {
        _say('Could not save. Has the roles database update been run? '
            '${friendlyApiError(e)}');
      }
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _newRole() async {
    final source = _roleDraft!;
    final name = await showDialog<String>(
      context: context,
      builder: (_) => NewRoleDialog(copyOf: source.name),
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    final role = AccessRole(
      key: newRoleKey(name, {for (final r in _roles) r.key}),
      name: name.trim(),
      note: 'Copied from ${source.name}',
      // A copy of Admin is a manager-level user with every switch on.
      baseRole: source.isAdmin ? 'manager' : source.baseRole,
      levels: {...source.levels},
    );
    if (await _save(
      () => _store.saveRole(widget.companyId, role),
      'Role ${role.name} created.',
    )) {
      _roleDraft = role;
      await _loadRoles();
    }
  }

  @override
  Widget build(BuildContext context) {
    final users =
        ref.watch(companyUsersProvider(widget.companyId)).value ??
        const <UserProfile>[];
    return Scaffold(
      appBar: AppBar(
        leading: const ShellMenuButton(),
        title: const Text('Roles & Access'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in _Tab.values)
                  ChoiceChip(
                    label: Text(t.label),
                    selected: _tab == t,
                    onSelected: (_) => setState(() => _tab = t),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (_loadError != null)
              AccessNote('Saved roles could not be read. $_loadError'),
            LayoutBuilder(
              builder: (context, c) {
                final list = _tab == _Tab.roles
                    ? _roleList()
                    : _userList(users);
                final detail = switch (_tab) {
                  _Tab.roles => _roleEditor(),
                  _Tab.users => _userEditor(),
                  _Tab.sees => _seen(),
                };
                if (c.maxWidth < 760) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [list, const SizedBox(height: 12), detail],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: 240, child: list),
                    const SizedBox(width: 16),
                    Expanded(child: detail),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _roleList() => Card(
    child: Column(
      children: [
        for (final r in _roles)
          ListTile(
            key: ValueKey('role-${r.key}'),
            selected: r.key == _roleDraft?.key,
            title: Text(r.name),
            subtitle: r.note.isEmpty ? null : Text(r.note),
            onTap: () => setState(() => _roleDraft = r),
          ),
        Padding(
          padding: const EdgeInsets.all(8),
          child: OutlinedButton.icon(
            onPressed: _saving ? null : _newRole,
            icon: const Icon(Icons.add_rounded),
            label: const Text('New role'),
          ),
        ),
      ],
    ),
  );

  Widget _userList(List<UserProfile> users) => Card(
    child: Column(
      children: [
        for (final u in users)
          ListTile(
            key: ValueKey('user-${u.id}'),
            selected: u.id == _user?.id,
            title: Text(u.fullName),
            subtitle: Text(u.role),
            onTap: () => _selectUser(u),
          ),
      ],
    ),
  );

  Widget _header(String title, List<Widget> actions) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Wrap(
      spacing: 12,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        ...actions,
      ],
    ),
  );

  Widget _roleEditor() {
    final role = _roleDraft!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _header('${role.name} — role access', [
          if (!role.isAdmin)
            FilledButton(
              onPressed: _saving
                  ? null
                  : () async {
                      if (await _save(
                        () => _store.saveRole(widget.companyId, role),
                        'Role saved.',
                      )) {
                        await _loadRoles();
                      }
                    },
              child: const Text('Save'),
            ),
        ]),
        if (role.isAdmin)
          const AccessNote(
            'Admin always has full access, so nobody can lock the restaurant '
            'out.',
          ),
        AccessEditor(
          levelOf: (key) => role.isAdmin
              ? AccessLevel.allow
              : role.levels[key] ?? AccessLevel.deny,
          onChanged: role.isAdmin
              ? null
              : (key, level) => setState(
                  () => _roleDraft = role.withLevel(key, level!),
                ),
        ),
      ],
    );
  }

  Access _accessFor(UserProfile user) => resolveAccess(
    userRole: user.role,
    roleKey: _userRoleKey,
    overrides: _overrides,
    roles: _roles,
  );

  Widget _userEditor() {
    final user = _user;
    if (user == null) return const AccessNote('Choose a user.');
    final me = ref.read(authStateProvider).value;
    final ownAccess =
        me?.id == user.id && !ref.read(currentAccessProvider).isAdmin;
    final locked = user.isAdmin || ownAccess;
    final access = _accessFor(user);
    final roleKey = _role(_userRoleKey)?.key ?? _role(user.role)?.key;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _header(user.fullName, [
          if (!user.isAdmin)
            DropdownButton<String>(
              value: roleKey,
              hint: const Text('Role'),
              items: [
                for (final r in _roles)
                  if (!r.isAdmin)
                    DropdownMenuItem(value: r.key, child: Text(r.name)),
              ],
              onChanged: locked
                  ? null
                  : (v) => setState(
                      () => _userRoleKey = v == user.role ? null : v,
                    ),
            ),
          if (!locked)
            OutlinedButton(
              onPressed: () => setState(() => _overrides = {}),
              child: const Text('Reset to role'),
            ),
          if (!locked)
            FilledButton(
              onPressed: _saving
                  ? null
                  : () => _save(
                      () => _store.saveUserAccess(
                        user.id,
                        _userRoleKey,
                        _overrides,
                      ),
                      'Saved. It applies to ${user.fullName} within a minute.',
                    ),
              child: const Text('Save'),
            ),
        ]),
        AccessNote(
          user.isAdmin
              ? 'Admin users have everything; changes here do not apply.'
              : ownAccess
              ? 'You cannot change your own access.'
              : '"Role" follows the role. Allow or No here applies only to this '
                    'user and wins over the role.',
        ),
        AccessEditor(
          levelOf: access.level,
          ownOf: (key) => _overrides[key],
          followsRole: true,
          onChanged: locked
              ? null
              : (key, level) => setState(() {
                  _overrides = {..._overrides};
                  if (level == null) {
                    _overrides.remove(key);
                  } else {
                    _overrides[key] = level;
                  }
                }),
        ),
      ],
    );
  }

  Widget _seen() {
    final user = _user;
    if (user == null) return const AccessNote('Choose a user.');
    return AccessPreview(name: user.fullName, access: _accessFor(user));
  }
}
